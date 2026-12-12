--!nonstrict
--[=[
	The game's music: a playlist per mood, crossfaded as the mood changes --
	but for day into night, where the day's dies away, a wolf howls, and the
	night's comes in after it (_dusk); and into the day, whose music waits a
	few seconds before it comes in (_dawn).

	  Day    MusicDay, the day tracks, over the day's ambience
	         (AmbienceController)
	  Night  MusicNight, the night tracks
	  Boss   MusicBoss, while a boss is on the field

	None of it under the spawn intro, which has music of its own
	(SpawnIntroController): once the player is handed the game, AFTER_SPAWN
	plays, and the mood's playlist fades in as it dies away.

	In the Cutscene place the cutscene's night comes first (OnboardingPhase):
	nothing till the cutscene is over -- everything is silent till then
	(CutsceneController) -- then the night's playlist, with nothing played
	ahead of it; all of it out again under the black as the cutscene gives
	way to the tutorial, whose spawn intro plays as above.

	The mood is read off what the server keeps on the workspace: DayNight, with
	DayNightNext during the fade between the two, and BossAlive (NPCService).
	During that fade the music already goes where the lighting is heading, so
	the two change together.

	A playlist plays shuffled: every track once, in a random order, before any
	comes round again -- and never the same one twice in a row across the
	reshuffle. Each track crossfades into the next TRACK_FADE seconds before it
	ends. A playlist of one track loops it instead.

	The tracks are SoundCatalog's (audio/catalog.json), each at its own Volume,
	played through SoundController's Music SoundGroup.

	Under the music, the horde far off (NightHorde, in the Ambient group),
	while there are more than HORDE_MIN zombies to kill (ZombiesLeft: alive,
	plus still to come out of the wave), faded in and out as it crosses that.
]=]

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local DayNightConfig = shared("DayNightConfig")
local SoundCatalog = shared("SoundCatalog")
local SoundController = shared("SoundController")
local SpawnIntroController = shared("SpawnIntroController")
local preloadAudio = shared("preloadAudio")
local OnboardingPhase = shared("OnboardingPhase")

local LocalPlayer = Players.LocalPlayer

-- On the player: false once the cutscene is over (CutsceneController); and
-- true while the screen is black for the switch to the tutorial
-- (CutsceneService), which the music fades out under, over SWITCH_FADE
local CUTSCENE_ATTRIBUTE = "CutsceneRunning"
local SWITCH_ATTRIBUTE = "TutorialSwitch"
local SWITCH_FADE = 0.6

-- The catalog keys each mood plays: all their variants together are its
-- playlist
local PLAYLISTS = {
	Day = { "MusicDay" },
	Night = { "MusicNight" },
	Boss = { "MusicBoss" },
}
-- [mood] = the share of each track's own volume its playlist plays at: the
-- day's at half, under the day's ambience. One not listed plays at its own.
local PLAYLIST_VOLUME = {
	Day = 0.5,
}

-- Once, as the spawn intro hands the player the game, fetched ahead so it
-- comes on the moment the intro ends. Its tune is over 5.5 s in -- 20 dB
-- down by 6 s, only its tail after that -- and the night's music fades in
-- from there, over MOOD_FADE. By day it is the order and pace the spawn has
-- every time: this, the day's first sound 1.1 s on (AmbienceController), and
-- the day's music AFTER_SPAWN_DAY after this started -- coming up slowly,
-- over AFTER_SPAWN_DAY_FADE.
local AFTER_SPAWN = "AfterSpawnMusic"
local AFTER_SPAWN_HANDOVER = 5.5
local AFTER_SPAWN_DAY = 10.8
local AFTER_SPAWN_DAY_FADE = 10

-- Under the music while the zombies are many: the horde, far off, looping
local HORDE_KEY = "NightHorde"
-- Heard only with more zombies left than this
local HORDE_MIN = 10

-- Seconds one mood's music takes to crossfade into another's
local MOOD_FADE = 3
-- ...and into the boss's, quicker: it should hit as the boss walks on
local BOSS_FADE = 1.5
-- Over that crossfade, a hit as the boss arrives -- once, for a boss that
-- dies and another that comes straight after
local BOSS_STINGER = "BossStinger"
local BOSS_STINGER_GAP = 10
--[=[
	Day into night (_dusk), one thing after another: the day's music dies away
	slowly, over DUSK_FADE; a wolf howls far off (DUSK_HOWL) once the horn for
	the night's first wave is over -- night falls DayNightConfig.transitionTime
	into the fade, the wave with it, and its horn (WaveStart, AlertsController)
	runs 3.2 s -- and the night's music comes in as the howl dies away,
	DUSK_NIGHT_AFTER seconds after it starts (it is at its loudest for its
	first 2.75 s), over MOOD_FADE.
]=]
-- Into the day -- after the spawn's music, or as the night ends -- whatever
-- was playing fades out, and the day's music only comes in DAY_WAIT after,
-- over MOOD_FADE (_dawn)
local DAY_WAIT = 6

local DUSK_FADE = 5
local DUSK_HOWL = "NightWolf"
-- Louder than the catalog plays it, by ear
local DUSK_HOWL_VOLUME = 1.5
local DUSK_HOWL_AT = DayNightConfig.transitionTime + 3.4
local DUSK_NIGHT_AFTER = 2.5
--[=[
	A wave wiped out: the jingle that says so (WAVE_JINGLE) at once, the moment
	the server has it -- it is loud a tenth of a second in -- and the playlist
	fading smoothly down to DUCK_LEVEL under it over DUCK_OUT, coming back up
	over DUCK_IN from DUCK_BACK into the jingle: it is loud to 4.5 s, still
	clear to 5.5 s and gone by 6. Through
	its own group (PLAYLIST_GROUP), so what plays in it and any crossfade under
	way go on as they were.

	The jingle is one Sound, made once, fetched ahead and played again every
	wave, as EquipSoundsController plays its own: a new copy for every play --
	what SoundController makes -- is a moment loading before it is heard.
]=]
local DUCK_OUT = 1.2
local DUCK_LEVEL = 0.5
local WAVE_JINGLE = "WaveCleared"
local DUCK_BACK = 5.25
local DUCK_IN = 2.5
local PLAYLIST_GROUP = "Playlist"
-- Seconds before a track ends that the next one starts fading in over it
local TRACK_FADE = 4
-- A track not loaded after this long is skipped -- an asset still in
-- moderation, or gone. Once every track of a mood has been skipped in a row,
-- that mood stays quiet until the mood changes.
local LOAD_TIMEOUT = 10
-- How often the playing track is looked at for nearing its end
local POLL = 0.25

local FADE_STYLE = Enum.EasingStyle.Sine
local FADE_DIRECTION = Enum.EasingDirection.InOut

local MusicController = {
	-- Whether the moods' music may play: not until the spawn intro is over and
	-- AFTER_SPAWN has had its moment (_afterSpawn)
	_started = false,
	-- Day, Night or Boss
	_mood = nil,
	-- Counts every change of mood, for steps waiting on a delay (_dusk) to
	-- tell they have been overtaken
	_generation = 0,
	-- Counts every duck, so only the latest brings the playlist back (_duck)
	_ducks = 0,
	-- The wave's jingle, made once (_jingle)
	_jingleSound = nil,
	-- The track playing: { sound, track, started }
	_current = nil,
	-- [mood] = the tracks still to play before that playlist is reshuffled
	_queues = {},
	-- [mood] = the Id of the last track it played
	_last = {},
	-- Tracks skipped in a row for not loading
	_failed = 0,
	-- The horde ambience while it plays (_setHorde)
	_horde = nil,
}

-- Every track of a mood: the variants of each of its catalog keys
local function tracksOf(mood: string)
	local tracks = {}
	for _, key in PLAYLISTS[mood] do
		local entry = SoundCatalog[key]
		if entry then
			for _, variant in entry.Variants do
				table.insert(tracks, variant)
			end
		end
	end
	return tracks
end

local function currentMood(): string
	if workspace:GetAttribute("BossAlive") then
		return "Boss"
	end
	local state = workspace:GetAttribute("DayNight")
	if state == "Transitioning" then
		state = workspace:GetAttribute("DayNightNext")
	end
	return if state == "Night" then "Night" else "Day"
end

-- Tweens a sound's volume, or a sound group's; `andThen` once it gets there. A
-- newer fade on the same one takes over from this one.
local function fade(target: Sound | SoundGroup, volume: number, seconds: number, andThen: (() -> ())?)
	local tween = TweenService:Create(target, TweenInfo.new(seconds, FADE_STYLE, FADE_DIRECTION), { Volume = volume })
	if andThen then
		tween.Completed:Once(andThen)
	end
	tween:Play()
end

-- What the playlists play through: a group of their own inside the Music
-- group, which multiplies it -- so ducking them (_duck) leaves the music
-- volume the player sets, and every other Music sound, as they are
local function playlistGroup(): SoundGroup
	local music = SoundController:GetGroup("Music")
	local group = music:FindFirstChild(PLAYLIST_GROUP)
	if not (group and group:IsA("SoundGroup")) then
		group = Instance.new("SoundGroup")
		group.Name = PLAYLIST_GROUP
		group.Volume = 1
		group.Parent = music
	end
	return group :: SoundGroup
end

-- The next track of a mood's shuffle, reshuffling once all of it has played
function MusicController:_nextTrack(mood: string)
	local queue = self._queues[mood]
	if not queue or #queue == 0 then
		queue = tracksOf(mood)
		for i = #queue, 2, -1 do
			local j = math.random(i)
			queue[i], queue[j] = queue[j], queue[i]
		end
		-- Taken from the end: not the one that has only just played, first
		-- again in the new round
		if #queue > 1 and queue[#queue].Id == self._last[mood] then
			queue[1], queue[#queue] = queue[#queue], queue[1]
		end
		self._queues[mood] = queue
	end

	local track = table.remove(queue)
	if track then
		self._last[mood] = track.Id
	end
	return track
end

-- Fades out what is playing, over `seconds`
function MusicController:_stop(seconds: number)
	local old = self._current
	self._current = nil
	if old then
		fade(old.sound, 0, seconds, function()
			old.sound:Destroy()
		end)
	end
end

-- Fades out what is playing and fades the mood's next track in, over `seconds`
-- -- `track`, when it has been picked already (_dawn)
function MusicController:_play(mood: string, seconds: number, track: any?)
	self:_stop(seconds)

	track = track or self:_nextTrack(mood)
	if not track then
		return
	end

	local sound = Instance.new("Sound")
	sound.Name = "Music" .. mood
	sound.SoundId = track.Id
	sound.Volume = 0
	sound.Looped = #tracksOf(mood) == 1
	sound.SoundGroup = playlistGroup()
	sound.Parent = SoundService
	sound:Play()
	fade(sound, track.Volume * (PLAYLIST_VOLUME[mood] or 1), seconds)

	self._current = { sound = sound, track = track, started = os.clock() }
end

-- The horde under the music by night (HORDE_KEY), faded in and out with it
function MusicController:_setHorde(on: boolean, seconds: number)
	local horde = self._horde
	if on and not horde then
		local entry = SoundCatalog[HORDE_KEY]
		if not entry then
			return
		end
		local variant = entry.Variants[1]
		local sound = Instance.new("Sound")
		sound.Name = HORDE_KEY
		sound.SoundId = variant.Id
		sound.Volume = 0
		sound.Looped = true
		sound.SoundGroup = SoundController:GetGroup(entry.Category)
		sound.Parent = SoundService
		sound:Play()
		fade(sound, variant.Volume, seconds)
		self._horde = sound
	elseif not on and horde then
		self._horde = nil
		fade(horde, 0, seconds, function()
			horde:Destroy()
		end)
	end
end

function MusicController:_refresh()
	if not self._started then
		return
	end
	local mood = currentMood()
	if mood == self._mood then
		return
	end
	local was = self._mood
	self._mood = mood
	self._failed = 0
	self._generation += 1
	if mood == "Boss" then
		SoundController:Play(BOSS_STINGER, nil, { gap = BOSS_STINGER_GAP })
	end
	if was == "Day" and mood == "Night" then
		self:_dusk()
		return
	end
	if mood == "Day" then
		-- Nothing before it: the spawn's, the handover AFTER_SPAWN_HANDOVER in
		if was == nil then
			self:_dawn(AFTER_SPAWN_DAY - AFTER_SPAWN_HANDOVER, AFTER_SPAWN_DAY_FADE)
		else
			self:_dawn(DAY_WAIT, MOOD_FADE)
		end
		return
	end
	local seconds = if mood == "Boss" then BOSS_FADE else MOOD_FADE
	self:_play(mood, seconds)
end

-- Day into night (DUSK_FADE and on): each step only if the mood has not
-- moved on again since
function MusicController:_dusk()
	local generation = self._generation
	self:_stop(DUSK_FADE)
	task.delay(DUSK_HOWL_AT, function()
		if self._generation ~= generation then
			return
		end
		SoundController:Play(DUSK_HOWL, nil, { volume = DUSK_HOWL_VOLUME })
		task.delay(DUSK_NIGHT_AFTER, function()
			if self._generation == generation then
				self:_play("Night", MOOD_FADE)
			end
		end)
	end)
end

-- Into the day: the day's music `wait` seconds on (DAY_WAIT, AFTER_SPAWN_DAY),
-- fading in over `fadeIn`, only if the mood is still the day by then. Its
-- first track picked now and fetched meanwhile, so it comes in on time.
function MusicController:_dawn(wait: number, fadeIn: number)
	local generation = self._generation
	self:_stop(MOOD_FADE)
	local track = self:_nextTrack("Day")
	if track then
		-- Only fetched, not kept loaded: a whole track, one of many
		task.spawn(preloadAudio, { track.Id }, true)
	end
	task.delay(wait, function()
		if self._generation == generation then
			self:_play("Day", fadeIn, track)
		end
	end)
end

-- The wave's jingle, its one Sound made the first time it is asked for
function MusicController:_jingle(): Sound?
	if self._jingleSound then
		return self._jingleSound
	end
	local entry = SoundCatalog[WAVE_JINGLE]
	if not entry then
		return nil
	end
	local variant = entry.Variants[1]
	local sound = Instance.new("Sound")
	sound.Name = WAVE_JINGLE
	sound.SoundId = variant.Id
	sound.Volume = variant.Volume
	sound.SoundGroup = SoundController:GetGroup(entry.Category)
	sound.Parent = SoundService
	self._jingleSound = sound
	return sound
end

-- A wave's jingle, the playlist out of its way, and the playlist back
-- (DUCK_OUT and on)
function MusicController:_duck()
	self._ducks += 1
	local duck = self._ducks
	local group = playlistGroup()
	fade(group, DUCK_LEVEL, DUCK_OUT)
	local jingle = self:_jingle()
	if jingle then
		jingle.TimePosition = 0
		jingle:Play()
	end
	task.delay(DUCK_BACK, function()
		if self._ducks == duck then
			fade(group, 1, DUCK_IN)
		end
	end)
end

--[=[
	AFTER_SPAWN, then the moods' music as it dies away: AFTER_SPAWN_HANDOVER
	seconds into it -- or as soon as it is plain it will not get there: not
	played, over, or not loaded within LOAD_TIMEOUT.
]=]
function MusicController:_afterSpawn()
	local sound = SoundController:Play(AFTER_SPAWN, nil)
	local since = os.clock()
	while sound and sound.Parent and sound.TimePosition < AFTER_SPAWN_HANDOVER do
		if not sound.IsLoaded and os.clock() - since >= LOAD_TIMEOUT then
			break
		end
		task.wait(POLL)
	end
	self._started = true
	self:_refresh()
end

--[=[
	The cutscene's night, before the spawn intro has played: the moods' music
	from the moment the cutscene is over, and none of it from the switch to
	the tutorial on -- the spawn intro's end starts it again (_afterSpawn).
]=]
function MusicController:_followCutscene()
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
		self:_stop(SWITCH_FADE)
		self:_setHorde(false, SWITCH_FADE)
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

-- The horde in with more than HORDE_MIN zombies left, out at that or fewer
function MusicController:_refreshHorde()
	local left = tonumber(workspace:GetAttribute("ZombiesLeft")) or 0
	self:_setHorde(left > HORDE_MIN, MOOD_FADE)
end

-- The next track over the end of this one, or past one that never loads
function MusicController:_tick()
	local current = self._current
	if not current then
		return
	end
	local sound = current.sound

	if not sound.IsLoaded then
		if os.clock() - current.started < LOAD_TIMEOUT then
			return
		end
		warn(("MusicController: %s did not load, skipped"):format(current.track.Id))
		self._failed += 1
		if self._failed >= #tracksOf(self._mood) then
			self._current = nil
			sound:Destroy()
			return
		end
		self:_play(self._mood, TRACK_FADE)
		return
	end
	self._failed = 0

	if sound.Looped then
		return
	end
	local length = sound.TimeLength
	if length > 0 and sound.TimePosition >= length - TRACK_FADE then
		self:_play(self._mood, TRACK_FADE)
	end
end

function MusicController:onStart()
	for _, attribute in { "DayNight", "DayNightNext", "BossAlive" } do
		workspace:GetAttributeChangedSignal(attribute):Connect(function()
			self:_refresh()
		end)
	end
	task.spawn(function()
		local entry = SoundCatalog[AFTER_SPAWN]
		local ids = {}
		for _, variant in if entry then entry.Variants else {} do
			table.insert(ids, variant.Id)
		end
		preloadAudio(ids)
	end)
	-- Made and fetched ahead, so even the first wave's comes at once
	local jingle = self:_jingle()
	if jingle then
		task.spawn(ContentProvider.PreloadAsync, ContentProvider, { jingle })
	end
	SpawnIntroController:OnDone(function()
		self:_afterSpawn()
	end)
	if OnboardingPhase.isCutscene() then
		self:_followCutscene()
	end

	-- Waiting: a wave just wiped out -- the music out of the way of its jingle
	workspace:GetAttributeChangedSignal("WaveState"):Connect(function()
		if workspace:GetAttribute("WaveState") == "Waiting" then
			self:_duck()
		end
	end)

	workspace:GetAttributeChangedSignal("ZombiesLeft"):Connect(function()
		self:_refreshHorde()
	end)
	self:_refreshHorde()

	task.spawn(function()
		while true do
			task.wait(POLL)
			self:_tick()
		end
	end)
end

return MusicController
