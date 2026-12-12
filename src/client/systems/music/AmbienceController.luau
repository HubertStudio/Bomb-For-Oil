--!nonstrict
--[=[
	The world around the map, under the music.

	By night, a wind that never stops, and now and then something out in the
	dark: thunder, a creak of metal, a wolf, an owl.

	By day, something far off most of the time, one after another with short
	gaps: crows and ravens, someone hammering a long way away -- and, rarely,
	a bell. And over all of it, on their own and every
	few seconds, flies: a quiet moment of their buzzing out of anywhere in the
	take, swelling in and dying away again, like one going past.

	Night is the same as the music's (MusicController): DayNight is Night, or
	is fading toward it (Transitioning, with DayNightNext Night), or a boss is
	out (BossAlive). Anything else is Day -- before the game starts too.

	The wind fades in and out over WIND_FADE as night comes and goes. A mood's
	sounds stop being started the moment it ends -- one still playing is left
	to finish -- so a night one never starts by day nor the other way round.
	All in the Ambient group; the horde under the music is MusicController's
	own. None of it starts before the spawn intro is over: muted under it, a
	sound would only come up part way through as the intro ended. A day the
	intro ends into opens with DAY_OPENING, the first thing heard after it.
]=]

local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local SoundCatalog = shared("SoundCatalog")
local SoundController = shared("SoundController")
local SpawnIntroController = shared("SpawnIntroController")
local preloadAudio = shared("preloadAudio")
local OnboardingPhase = shared("OnboardingPhase")

local LocalPlayer = Players.LocalPlayer

-- On the player: false once the cutscene is over (CutsceneController); and
-- true while the screen is black for the switch to the tutorial
-- (CutsceneService)
local CUTSCENE_ATTRIBUTE = "CutsceneRunning"
local SWITCH_ATTRIBUTE = "TutorialSwitch"

-- A seamless loop, heard all night
local WIND_KEY = "NightWind"
-- Seconds it takes to fade in as night comes, and out as it goes
local WIND_FADE = 3

-- Out in the dark now and then: each picked by its weight, never the same one
-- twice in a row, every NIGHT_EVERY seconds (at random in the range), at
-- NIGHT_VOLUME of its own volume (at random in the range) -- times a `volume`
-- of its own, if it has one: the thunder, lost under the music at the rest's
local NIGHT_SOUNDS = {
	{ key = "NightThunder", weight = 3, volume = 2 },
	{ key = "NightCreak", weight = 3 },
	{ key = "NightWolf", weight = 2 },
	{ key = "NightOwl", weight = 2 },
}
local NIGHT_EVERY = NumberRange.new(25, 70)
local NIGHT_VOLUME = NumberRange.new(0.6, 0.9)

-- By day, one after another: each picked by its weight, never one of the
-- last DAY_NO_REPEAT played, and one with an `every` no more often than that
-- many seconds -- the bell, kept rare. With clips of about 10 s and gaps of
-- about 2.5 s, about 80% of the day has one going; the gap between them,
-- DAY_GAP_MIN to DAY_GAP_MAX seconds at random, is what sets how dense.
-- One with a `volume` of its own plays at that share of what DAY_VOLUME gives
-- the rest: the bell, kept low as well as rare. (The catalog's DayDryBrush,
-- DaySignCreak, DayTarpFlap, DayMetalRattle, DayIronChimes and
-- DayRustySqueaks are left out: they did not sound right.)
local DAY_SOUNDS = {
	{ key = "DayCrows", weight = 3 },
	{ key = "DayCrows2", weight = 3 },
	{ key = "DayRavens", weight = 3 },
	{ key = "DayDistantHammering", weight = 2 },
	{ key = "DayDistantBell", weight = 1, every = 240, volume = 0.5 },
}
-- Two, with four of them besides the bell: kept from three, only one would be
-- left each time to play, in the same order over and over
local DAY_NO_REPEAT = 2
local DAY_GAP_MIN = 1.5
local DAY_GAP_MAX = 3.5
-- The first, this many seconds after day comes (at random in the range)
local DAY_FIRST = NumberRange.new(1, 3)
-- What the day the spawn intro ends into opens with, rather than one picked
-- at random: the first thing heard once the cutscene is over, DAY_OPENING_AT
-- after it -- the sequence the spawn is to have every time, with the spawn's
-- music before it and the day's after (MusicController). Fetched ahead, so
-- nothing holds it up.
local DAY_OPENING = "DayDistantHammering"
local DAY_OPENING_AT = 1.1
-- Each at this share of its own volume (at random in the range), its pitch
-- wandering by up to DAY_PITCH either way
local DAY_VOLUME = NumberRange.new(0.55, 0.9)
local DAY_PITCH = 0.04
-- One is waited on until it ends -- or is given up on, for one that never
-- loads (an upload still in moderation) or never says it ended: not loaded
-- within DAY_LOAD_WAIT seconds, or past its length (DAY_LENGTH_UNKNOWN until
-- that is known) by DAY_OVERRUN. Looked at every DAY_POLL seconds.
local DAY_LOAD_WAIT = 5
local DAY_LENGTH_UNKNOWN = 15
local DAY_OVERRUN = 1
local DAY_POLL = 0.1
-- One that would not play (SoundController's caps): another picked this many
-- seconds later
local DAY_RETRY = 1

-- The flies, by day, apart from the rest and over whatever else is playing:
-- every FLY_EVERY seconds, FLY_PART seconds of their take from anywhere in
-- it (at random in the ranges), at FLY_VOLUME of its own volume -- kept low,
-- a fly going past rather than a swarm. Swelling in over FLY_FADE_IN of
-- that and dying away over FLY_FADE_OUT, so there is no edge to hear; no
-- more than FLY_MAX of them at once.
local FLY_KEY = "DayFlies"
local FLY_EVERY = NumberRange.new(5, 14)
local FLY_PART = NumberRange.new(1.8, 3.5)
local FLY_VOLUME = NumberRange.new(0.15, 0.3)
local FLY_PITCH = 0.08
local FLY_FADE_IN = 0.4
local FLY_FADE_OUT = 0.5
local FLY_MAX = 2

local FADE_STYLE = Enum.EasingStyle.Sine
local FADE_DIRECTION = Enum.EasingDirection.InOut

local AmbienceController = {
	-- Day or Night
	_mood = nil,
	-- The wind while it plays
	_wind = nil,
	-- Counted up as the mood changes: whatever was going on for a mood since
	-- gone finds it moved on, and starts nothing more
	_generation = 0,
	-- The night sound heard last
	_lastNight = nil,
	-- The day sounds played last, the newest at the end, DAY_NO_REPEAT of them
	_dayRecent = {},
	-- [key] = when that day sound last played (os.clock), for its `every`
	_dayPlayedAt = {},
	-- The day sound to open with (DAY_OPENING), until it has been played or
	-- the intro ended into night
	_opening = nil,
	-- Whether any of it may play: not before the spawn intro is over -- nor,
	-- in the Cutscene place, before the cutscene is, and not again from the
	-- switch to the tutorial till its spawn intro is
	_started = false,
}

local function currentMood(): string
	if workspace:GetAttribute("BossAlive") then
		return "Night"
	end
	local state = workspace:GetAttribute("DayNight")
	if state == "Transitioning" then
		state = workspace:GetAttribute("DayNightNext")
	end
	return if state == "Night" then "Night" else "Day"
end

local function randomIn(range: NumberRange): number
	return range.Min + math.random() * (range.Max - range.Min)
end

-- Tweens a sound's volume; `andThen` once it gets there
local function fade(sound: Sound, volume: number, andThen: (() -> ())?)
	local tween = TweenService:Create(sound, TweenInfo.new(WIND_FADE, FADE_STYLE, FADE_DIRECTION), { Volume = volume })
	if andThen then
		tween.Completed:Once(andThen)
	end
	tween:Play()
end

-- The wind in or out, faded
function AmbienceController:_setWind(on: boolean)
	local wind = self._wind
	if on and not wind then
		local entry = SoundCatalog[WIND_KEY]
		if not entry then
			return
		end
		local variant = entry.Variants[1]
		local sound = Instance.new("Sound")
		sound.Name = WIND_KEY
		sound.SoundId = variant.Id
		sound.Volume = 0
		sound.Looped = true
		sound.SoundGroup = SoundController:GetGroup(entry.Category)
		sound.Parent = SoundService
		sound:Play()
		fade(sound, variant.Volume)
		self._wind = sound
	elseif not on and wind then
		self._wind = nil
		fade(wind, 0, function()
			wind:Destroy()
		end)
	end
end

-- The share of NIGHT_VOLUME the night sound `key` plays at: its own `volume`,
-- if it has one
local function nightVolume(key: string): number
	for _, sound in NIGHT_SOUNDS do
		if sound.key == key then
			return sound.volume or 1
		end
	end
	return 1
end

-- One of the night's sounds by its weight, not the one heard last
function AmbienceController:_pickNight(): string
	local total = 0
	for _, sound in NIGHT_SOUNDS do
		if sound.key ~= self._lastNight then
			total += sound.weight
		end
	end
	local roll = math.random() * total
	local picked = nil
	for _, sound in NIGHT_SOUNDS do
		if sound.key ~= self._lastNight then
			picked = sound.key
			roll -= sound.weight
			if roll <= 0 then
				break
			end
		end
	end
	self._lastNight = picked
	return picked
end

-- The next sound out in the dark, a random while from now, for as long as it
-- stays night
function AmbienceController:_scheduleNight()
	local generation = self._generation
	task.delay(randomIn(NIGHT_EVERY), function()
		if self._generation ~= generation then
			return
		end
		local key = self:_pickNight()
		SoundController:Play(key, nil, { volume = randomIn(NIGHT_VOLUME) * nightVolume(key) })
		self:_scheduleNight()
	end)
end

--[=[
	The next day sound, by its weight: none of the last DAY_NO_REPEAT played,
	and none whose `every` is not up yet. Should that leave nothing, the last
	ones played are let back in -- the `every`, never. Nil if nothing may play.
]=]
function AmbienceController:_pickDay(): string?
	local now = os.clock()
	for _, fresh in { true, false } do
		local candidates, total = {}, 0
		for _, sound in DAY_SOUNDS do
			local last = self._dayPlayedAt[sound.key]
			local waiting = sound.every and last and now - last < sound.every
			if not waiting and not (fresh and table.find(self._dayRecent, sound.key)) then
				table.insert(candidates, sound)
				total += sound.weight
			end
		end
		if total > 0 then
			local roll = math.random() * total
			for _, sound in candidates do
				roll -= sound.weight
				if roll <= 0 then
					return sound.key
				end
			end
			return candidates[#candidates].key
		end
	end
	return nil
end

-- The share of DAY_VOLUME the day sound `key` plays at: its own `volume`, if
-- it has one
local function dayVolume(key: string): number
	for _, sound in DAY_SOUNDS do
		if sound.key == key then
			return sound.volume or 1
		end
	end
	return 1
end

-- `key` played: among the last ones, and its `every` started
function AmbienceController:_dayPlayed(key: string)
	table.insert(self._dayRecent, key)
	if #self._dayRecent > DAY_NO_REPEAT then
		table.remove(self._dayRecent, 1)
	end
	self._dayPlayedAt[key] = os.clock()
end

-- Waits until `sound` is over -- it ended, it is gone, or it is given up on
-- (DAY_LOAD_WAIT, DAY_LENGTH_UNKNOWN, DAY_OVERRUN) -- or until `keepWaiting`
-- says there is no more need
local function waitOut(sound: Sound, keepWaiting: () -> boolean)
	local ended = false
	local connection = sound.Ended:Once(function()
		ended = true
	end)
	local started = os.clock()
	while not ended and sound.Parent and keepWaiting() do
		local waited = os.clock() - started
		local loaded = sound.IsLoaded
		local length = if loaded and sound.TimeLength > 0
			then sound.TimeLength / math.max(sound.PlaybackSpeed, 0.01)
			else DAY_LENGTH_UNKNOWN
		if (not loaded and waited >= DAY_LOAD_WAIT) or waited >= length + DAY_OVERRUN then
			break
		end
		task.wait(DAY_POLL)
	end
	connection:Disconnect()
end

--[=[
	The day's sounds, one after another, for as long as it stays day: the
	first DAY_FIRST after it comes (the spawn's opener DAY_OPENING_AT after
	it), each waited out, then a gap of
	DAY_GAP_MIN to DAY_GAP_MAX before the next. Over the moment the mood moves
	on (`generation`), leaving the one playing to finish -- so a quick Day,
	Night, Day never has two of these running.
]=]
function AmbienceController:_runDay(generation: number)
	local function stillDay(): boolean
		return self._generation == generation
	end

	task.wait(if self._opening then DAY_OPENING_AT else randomIn(DAY_FIRST))
	while stillDay() do
		local key = self._opening or self:_pickDay()
		self._opening = nil
		local sound = if key
			then SoundController:Play(key, nil, { volume = randomIn(DAY_VOLUME) * dayVolume(key), pitch = DAY_PITCH })
			else nil
		if sound then
			self:_dayPlayed(key)
			waitOut(sound, stillDay)
			if stillDay() then
				task.wait(DAY_GAP_MIN + math.random() * (DAY_GAP_MAX - DAY_GAP_MIN))
			end
		else
			task.wait(DAY_RETRY)
		end
	end
end

-- The next fly going past, a random while from now, for as long as it stays day
function AmbienceController:_scheduleFlies()
	local generation = self._generation
	task.delay(randomIn(FLY_EVERY), function()
		if self._generation ~= generation then
			return
		end
		local part = randomIn(FLY_PART)
		SoundController:Play(FLY_KEY, nil, {
			volume = randomIn(FLY_VOLUME),
			pitch = FLY_PITCH,
			part = part,
			fadeIn = part * FLY_FADE_IN,
			fadeOut = part * FLY_FADE_OUT,
			max = FLY_MAX,
		})
		self:_scheduleFlies()
	end)
end

function AmbienceController:_refresh()
	if not self._started then
		return
	end
	local mood = currentMood()
	if mood == self._mood then
		return
	end
	self._mood = mood
	self._generation += 1
	self:_setWind(mood == "Night")
	if mood == "Night" then
		-- Only the day the intro ends into opens with it
		self._opening = nil
		self:_scheduleNight()
	else
		task.spawn(self._runDay, self, self._generation)
		self:_scheduleFlies()
	end
end

function AmbienceController:onInit() end

function AmbienceController:onStart()
	task.spawn(function()
		local entry = SoundCatalog[DAY_OPENING]
		local ids = {}
		for _, variant in if entry then entry.Variants else {} do
			table.insert(ids, variant.Id)
		end
		preloadAudio(ids)
	end)

	for _, attribute in { "DayNight", "DayNightNext", "BossAlive" } do
		workspace:GetAttributeChangedSignal(attribute):Connect(function()
			self:_refresh()
		end)
	end

	-- Once the spawn intro is over: the day's first sound DAY_OPENING_AT after
	-- it -- DAY_OPENING -- or the night's wind fading in
	SpawnIntroController:OnDone(function()
		self._started = true
		self._opening = DAY_OPENING
		self:_refresh()
	end)

	-- The Cutscene place's cutscene first: its night's from the moment it is
	-- over -- everything is silent till then (CutsceneController) -- and none
	-- of it from the switch to the tutorial on, till its spawn intro is over
	if OnboardingPhase.isCutscene() then
		task.spawn(function()
			while LocalPlayer:GetAttribute(CUTSCENE_ATTRIBUTE) ~= false and OnboardingPhase.isCutscene() do
				LocalPlayer:GetAttributeChangedSignal(CUTSCENE_ATTRIBUTE):Wait()
			end
			if OnboardingPhase.isCutscene() and not LocalPlayer:GetAttribute(SWITCH_ATTRIBUTE) then
				self._started = true
				self:_refresh()
			end
		end)
		local handedOver = false
		local function handOver()
			if handedOver then
				return
			end
			handedOver = true
			self._started = false
			self._mood = nil
			self._generation += 1
			self:_setWind(false)
		end
		LocalPlayer:GetAttributeChangedSignal(SWITCH_ATTRIBUTE):Connect(function()
			if LocalPlayer:GetAttribute(SWITCH_ATTRIBUTE) then
				handOver()
			end
		end)
		OnboardingPhase.changed(function(phase)
			if phase ~= OnboardingPhase.CUTSCENE then
				handOver()
			end
		end)
	end
end

return AmbienceController
