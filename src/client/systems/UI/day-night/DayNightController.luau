--!nonstrict

--[=[
	The world bar (GameHud.World), and the START NIGHT button.

	  Day            the day's clock (the user, 12-11: the 60-second fight's
	                 timer, used for the day too): an hourglass, "NIGHT IN" and
	                 the time left big, "2:47", the bar gold and draining --
	                 red, the time beating each second, for its last
	                 HURRY_SECONDS. The night comes by itself when it runs out
	                 (GameplayService: NightAt), or sooner by START NIGHT.
	                 While the tutorial holds the night back there is no
	                 clock: "DAY", the bar full
	  Transitioning  "DUSK" or "DAWN", the bar going out over the server's fade
	  Night          "NIGHT 2", and its waves as milestones along the bar (the
	                 user, 12-11: "each night is 5 waves. and the top ui should
	                 show it as milestone for each wave"): the bar fills through
	                 the night, each wave's stretch as its zombies are killed;
	                 each wave's node is ticked once it is behind, the one on
	                 the field ringed in gold, the last the sun -- Day comes by
	                 itself once it is wiped out -- and a boss's a skull. Over
	                 the bar what is left of the wave, "Wave 7 · 12 left", or
	                 the wait for the next, "Wave 8 in 4s". The tutorial's
	                 night is 3 waves, the ones after it 5 (NPCService)

	The cutscene's fight is a clock as well: SURVIVE FOR and the time left,
	then YOU HELD THE LINE! (_refreshWave).

	Under the bar by day, one button and the N key: START NIGHT (wood), which
	brings the night now rather than when the day's clock runs out (the user,
	12-11: "i want to let the user to be able to start night tho earlier"). By
	night there is none: the night is its waves, and Day follows the last.
	Through the fade between the two there is no button, and the key does
	nothing. The key works from first person too, where the mouse is held in
	the middle of the screen.

	AUTO-SKIP, the switch at the foot of the buttons, flipped by a click or the
	L key, presses SKIP WAVE for this player whenever
	it would say SKIP WAVE -- the wave all out, its cooldown up, not too many
	alive, the boss not in the way, not the night's last -- and only then, at
	most once every AUTO_SKIP_EVERY seconds, without a word should the server
	say no. Off to begin with (the user, 11-12: the mock's AUTO-SKIP, "make it
	work"). While it is on, a line under it counts down to the wave it will
	bring, "Next wave in 5s" (the user, 11-16), and says nothing while it will
	not bring one on its own (autoSkipAt).

	SKIP WAVE (and the K key) shows by night once the wave is all out and
	WaveConfig.SkipCooldown seconds have gone by since it started: the next
	wave comes then and there, on top of what is left of this one. Never on
	the night's last wave (the user, 12-11: "you can still skip wave, but not
	the last one"): Day comes after that one. With the boss alive it still
	skips, up to the wave that would bring the next boss: there the button
	stays, asking for this one dead first.

	All of it is read off what the server keeps on the workspace -- DayNight,
	NightAt, Wave, NightFirstWave, NightLastWave, NextWave, WaveState,
	WaveSize, ZombiesLeft, NextWaveAt, SkipWaveAt, BossAlive -- so a player
	joining mid-night sees the night as it is.
]=]

local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local GameHud = shared("GameHud")
local UiDraw = shared("UiDraw")
local Meteor = shared("Meteor")
local Net = shared("Net")
local DayNightConfig = shared("DayNightConfig")
local WaveConfig = shared("WaveConfig")
local notifyError = shared("notifyError")
local isLocalPlayerDead = shared("isLocalPlayerDead")
local InstantSound = shared("InstantSound")
local OnboardingPhase = shared("OnboardingPhase")

local ns = Net.Client("Gameplay")
local stateChanged = ns:Event("StateChanged")
local requestSwitch = ns:Rpc("RequestDayNight")
local requestSkip = ns:Rpc("SkipWave")

-- The key that presses the button
local SWITCH_KEY = Enum.KeyCode.N
-- The key that presses SkipWave
local SKIP_KEY = Enum.KeyCode.K
-- The key that flips AUTO-SKIP (its cap says so: GameHud's AUTO_SKIP_KEY)
local AUTO_SKIP_KEY = Enum.KeyCode.L
-- At this many zombies alive the wave cannot be skipped
local MAX_ALIVE_FOR_SKIP = WaveConfig.MaxAliveForSkip or math.huge
-- Every how many waves the boss comes (NPCService)
local BOSS_EVERY = math.max(1, math.floor(WaveConfig.BossEvery or 1))
-- How long a wave takes to come out, and how long after it starts it can be
-- skipped (NPCService)
local SPAWN_SECONDS = math.max(1, math.floor(WaveConfig.SpawnSeconds or 10))
local SKIP_COOLDOWN = math.max(0, WaveConfig.SkipCooldown or 15)
-- How many waves a night is, and how long a day lasts: the server's own
-- (DayNightConfig)
local WAVES_PER_NIGHT = math.max(1, math.floor(DayNightConfig.wavesPerNight or 5))
local DAY_LENGTH = math.max(1, DayNightConfig.dayLength or 180)

-- Whether the tutorial is holding `button` -- "Night" or "Skip" -- back
-- until its step: hidden, and not pressed by its key either. The server
-- refuses it on the same attribute (GameplayService).
local function locked(button: string): boolean
	return workspace:GetAttribute("TutorialLock" .. button) == true
end

-- The least time between two skips AUTO-SKIP asks for, seconds
local AUTO_SKIP_EVERY = 2
-- Longest a skip asked for holds the button, seconds: it is settled by
-- whichever comes first -- the wave moving on (it went through), the
-- server's answer, or this. The answer does not always arrive, and waiting
-- out the whole of the request's own timeout left every press in between,
-- and AUTO-SKIP's, doing nothing (the user, 11-17: "i just click on it and
-- nothing happens, it also breaks autoskip").
local SKIP_SETTLE = 3

-- Seconds the day bar takes to fill in as Day comes, when there is no day's
-- clock to count down (the tutorial holding the night back, or the run lost)
local DAY_FILL_TIME = 1
-- How often the countdown to the next wave is written, in seconds. Silent:
-- the wait is five seconds, and its last ones ticking out loud landed on the
-- wave-cleared jingle (AlertsController)
local COUNTDOWN_TICK = 0.2
-- The fight's clock's last seconds, red, and what it counts down to (_refreshWave)
local FIGHT_HURRY = 10
local FIGHT_HEADING = "SURVIVE FOR"
-- The day's clock: written this often, and red, beating each second, for its
-- last this many seconds
local CLOCK_TICK = 0.1
local HURRY_SECONDS = 10
-- The button pulled, heard by whoever pulled it the moment they do
-- (InstantSound, fetched ahead in onStart), and how soon it may be again
local LEVER_SOUND = "Lever"
local LEVER_SOUND_GAP = 0.3

-- In the tutorial, START NIGHT wiggles so a new player finds it (the user,
-- 12-09: "i want once every minute that is day to shake a bit (in the
-- tutorial phase) the make night button so the player can see it"; then "do
-- it every 30 seconds, and keep it working for like 2 seconds for the first
-- 10 mins"; the 10 minutes from the button's first showing, their choice;
-- then "i cannot see at all any wombling of the start night button"): the
-- first time NUDGE_FIRST seconds after it comes up each day, so it is seen
-- before it is pressed, then every NUDGE_EVERY seconds it stays -- tipped
-- NUDGE_DEGREES one way and the other for NUDGE_LENGTH seconds, NUDGE_SWING
-- seconds a swing, the last few dying away. The time counts only while the
-- button is on the screen, and starts again with each day; and all of it
-- only through the NUDGE_FOR seconds after the button first came up (it is
-- held back till the tutorial's StartNight step).
local NUDGE_FIRST = 3
local NUDGE_EVERY = 30
local NUDGE_FOR = 10 * 60
local NUDGE_LENGTH = 2
local NUDGE_DEGREES = 12
local NUDGE_SWING = 0.12
-- The same wiggle for the X key's To Base button, not only in the tutorial
-- (the user, 12-09: "when in mine once every 10 seconds do the wibbling thing
-- that you have done it on Start Night"): BASE_ACTION, MiningController's,
-- there while down in the mine, every BASE_NUDGE_EVERY seconds it is on the
-- screen, with no end -- the first time NUDGE_FIRST seconds after it comes up
-- (_watchWiggles). START DAY had one too, till there was no START DAY (the
-- user, 12-11).
local BASE_NUDGE_EVERY = 10
local BASE_ACTION = "GoToBase"

local C = UiDraw.Colors
local BAR = GameHud.BarColors

local DayNightController = {}

-- The night a wave belongs to: night 1 is waves 1 to WAVES_PER_NIGHT -- or
-- the tutorial's, 1 to 3: a first night no longer than WAVES_PER_NIGHT keeps
-- the count right for every night after it
local function nightOf(wave: number): number
	return math.max(1, math.ceil(wave / WAVES_PER_NIGHT))
end

-- The wave the next night starts with (NPCService: NextWave), after a Rebuild
-- the one the tank fell to, again
local function nextWave(): number
	local wave = tonumber(workspace:GetAttribute("Wave")) or 0
	return tonumber(workspace:GetAttribute("NextWave")) or wave + 1
end

--[=[
	The night's waves, its first and its last: the server's (NightFirstWave,
	NightLastWave) -- the tutorial's night waves 1 to 3, the ones after it
	WAVES_PER_NIGHT from where they start -- or, should those not fit the
	wave on the field yet, the block of WAVES_PER_NIGHT it is in.
]=]
local function nightWaves(): (number, number)
	local wave = tonumber(workspace:GetAttribute("Wave")) or 0
	local first = tonumber(workspace:GetAttribute("NightFirstWave"))
	local last = tonumber(workspace:GetAttribute("NightLastWave"))
	if first and last and first <= last and wave <= last then
		return first, last
	end
	local blockLast = nightOf(wave) * WAVES_PER_NIGHT
	return blockLast - WAVES_PER_NIGHT + 1, blockLast
end

-- Whether the wave on the field is the night's last: no skipping it, and Day
-- comes once it is wiped out
local function lastWave(): boolean
	local wave = tonumber(workspace:GetAttribute("Wave")) or 0
	local _, last = nightWaves()
	return wave >= last
end

-- Whether the night was won: its last wave on the field and wiped out (the
-- server leaves it Fighting, none left, until the sun is up). A night lost
-- has had its wave put away (NPCService:StopNight) before any Rebuild.
local function nightWon(): boolean
	return lastWave()
		and workspace:GetAttribute("WaveState") == "Fighting"
		and tonumber(workspace:GetAttribute("ZombiesLeft")) == 0
end

-- A time left as the clock shows it, "2:47"
local function clock(seconds: number): string
	local whole = math.max(0, math.ceil(seconds))
	return ("%d:%02d"):format(whole // 60, whole % 60)
end

--[=[
	The button under the bar: START NIGHT, in wood, by day; none by night (the
	night is its waves), through the fade, or while the tutorial holds the
	night back (TutorialLockNight).
]=]
function DayNightController:_refreshButtons()
	local main = self._hud.World.Main
	if workspace:GetAttribute("DayNight") ~= "Day" or locked("Night") then
		self._buttonFor = nil
		main.setVisible(false)
		return
	end
	main.setText("START NIGHT")
	main.setStyle("Dark")
	main.setIcon("moon")
	self._buttonFor = "Day"
	main.setVisible(true)
end

--[=[
	Presses START NIGHT: one request at a time, and only by day -- never from
	the respawn screen, before the game is under way, by night, through the
	fade, or while the tutorial holds the night back. The button goes the
	moment it is pressed rather than when the server's answer has come round
	-- the fade follows -- back only if the server says no.
]=]
function DayNightController:_press()
	if self._pressing or isLocalPlayerDead() then
		return
	end
	if workspace:GetAttribute("DayNight") ~= "Day" or locked("Night") then
		return
	end

	self._pressing = true
	self._buttonFor = nil
	self._hud.World.Main.setVisible(false)
	InstantSound.play(LEVER_SOUND, { gap = LEVER_SOUND_GAP })
	requestSwitch
		:Request()
		:andThen(function(ok)
			self._pressing = false
			if not ok then
				notifyError("You can't start the night right now!")
				self:_refreshButtons()
			end
		end)
		:catch(function()
			self._pressing = false
			self:_refreshButtons()
		end)
end

-- How many zombies are alive on the map: ZombiesLeft, once the wave is all out
local function alive(): number
	return tonumber(workspace:GetAttribute("ZombiesLeft")) or 0
end

-- Whether a skip now would put a second boss on the field: one is still alive,
-- and the next wave brings another. The waves before that one can be skipped
-- with it alive, the same as the server allows (NPCService:SkipWave).
local function bossBlocksSkip(): boolean
	if workspace:GetAttribute("BossAlive") ~= true then
		return false
	end
	local wave = tonumber(workspace:GetAttribute("Wave")) or 0
	return (wave + 1) % BOSS_EVERY == 0
end

-- Whether the wave on the field can be skipped, as far as its timing goes: by
-- night, not the night's last, all of it out -- or opened to a skip already
-- (SkipOpen: the tutorial's, NPCService) -- and its cooldown up. Too many
-- zombies alive still stops it (MAX_ALIVE_FOR_SKIP).
local function skippable(): boolean
	if workspace:GetAttribute("DayNight") ~= "Night" or locked("Skip") then
		return false
	end
	-- The night's last wave: nothing after it to skip to (the server has no
	-- SkipWaveAt for it either)
	if lastWave() then
		return false
	end
	local state = workspace:GetAttribute("WaveState")
	if state ~= "Fighting" and state ~= "Waiting" and workspace:GetAttribute("SkipOpen") ~= true then
		return false
	end
	local at = tonumber(workspace:GetAttribute("SkipWaveAt"))
	return at ~= nil and workspace:GetServerTimeNow() >= at
end

--[=[
	When AUTO-SKIP will bring the next wave, on the server's clock: the moment
	SKIP WAVE would show for it. A wave coming out cannot be skipped until all
	of it is out -- its last share comes out SPAWN_SECONDS - 1 seconds after it
	started, which was SKIP_COOLDOWN before its skip opened (NPCService) -- and
	in the wait after one is wiped out, the wait's own end comes first if it
	is sooner. Nil while it will not bring one on its own: by day, on the
	night's last wave, dead, too many alive, or the boss in the way.
]=]
local function autoSkipAt(): number?
	if workspace:GetAttribute("DayNight") ~= "Night" or lastWave() then
		return nil
	end
	if isLocalPlayerDead() then
		return nil
	end
	-- Held back by the tutorial (TutorialLockSkip): no skip, so no wave from one
	if locked("Skip") then
		return nil
	end
	local skipAt = tonumber(workspace:GetAttribute("SkipWaveAt"))
	local state = workspace:GetAttribute("WaveState")
	if state == "Waiting" then
		local nextAt = tonumber(workspace:GetAttribute("NextWaveAt"))
		if skipAt and nextAt then
			return math.min(skipAt, nextAt)
		end
		return skipAt or nextAt
	end
	if not skipAt or (state ~= "Spawning" and state ~= "Fighting") then
		return nil
	end
	if bossBlocksSkip() or alive() >= MAX_ALIVE_FOR_SKIP then
		return nil
	end
	-- Opened to a skip by the tutorial (SkipOpen): no waiting for the wave to
	-- be all out first
	if state == "Spawning" and workspace:GetAttribute("SkipOpen") ~= true then
		return math.max(skipAt, skipAt - SKIP_COOLDOWN + SPAWN_SECONDS - 1)
	end
	return skipAt
end

--[=[
	SKIP WAVE: shown while the wave can be skipped, and brought out the
	moment its cooldown runs out. Over the ceiling, or with the boss in the
	way, it says what has to happen first and goes dark.
]=]
function DayNightController:_refreshSkip()
	local skip = self._hud.World.Skip
	local can = skippable()
	skip.setVisible(can)
	if can then
		local over = alive() - MAX_ALIVE_FOR_SKIP + 1
		if bossBlocksSkip() then
			skip.setText("KILL THE BOSS")
			skip.setStyle("Dark")
			skip.setIcon("g_skull")
		elseif over > 0 then
			skip.setText(("KILL %d MORE"):format(over))
			skip.setStyle("Dark")
			skip.setIcon("g_skull")
		else
			skip.setText("SKIP WAVE")
			skip.setStyle("Teal")
			skip.setIcon("g_play")
			self:_autoSkipNow()
		end
		return
	end

	local at = tonumber(workspace:GetAttribute("SkipWaveAt"))
	local now = workspace:GetServerTimeNow()
	if at and at > now and self._skipTimerAt ~= at then
		self._skipTimerAt = at
		task.delay(at - now + 0.05, function()
			if self._skipTimerAt == at then
				self._skipTimerAt = nil
				self:_refreshSkip()
			end
		end)
	end
end

--[=[
	AUTO-SKIP's press, for the player, now SKIP WAVE would say so -- at most
	once every AUTO_SKIP_EVERY, and never over one still being asked for.
	Tried as the button is redrawn, and on the countdown's own clock as well:
	one that went nowhere is tried again even with nothing on the field
	changing to redraw it (the last zombies walking in, the wait between
	waves).
]=]
function DayNightController:_autoSkipNow()
	if not self._autoSkip or self._skipping then
		return
	end
	if not skippable() or bossBlocksSkip() or alive() >= MAX_ALIVE_FOR_SKIP then
		return
	end
	if os.clock() - (self._autoSkippedAt or -math.huge) < AUTO_SKIP_EVERY then
		return
	end
	self._autoSkippedAt = os.clock()
	self:_skip(true)
end

-- AUTO-SKIP on or off, and the switch showing it; a skip had at once if on
function DayNightController:_setAutoSkip(on: boolean)
	self._autoSkip = on
	self._autoSkippedAt = nil
	self._hud.World.AutoSkip.setOn(on)
	self:_runAutoSkipCountdown()
	if on then
		self:_refreshSkip()
	end
end

--[=[
	The line under AUTO-SKIP, for as long as it is on: "Next wave in 5s", down
	to the wave it will bring (autoSkipAt), written every COUNTDOWN_TICK; and
	nothing while it will not bring one, or once it is off.
]=]
function DayNightController:_runAutoSkipCountdown()
	self._countdownTicket = (self._countdownTicket or 0) + 1
	local ticket = self._countdownTicket
	local autoSkip = self._hud.World.AutoSkip
	if not self._autoSkip then
		autoSkip.setCountdown(nil)
		return
	end
	task.spawn(function()
		while self._autoSkip and self._countdownTicket == ticket do
			local at = autoSkipAt()
			local left = if at then math.ceil(at - workspace:GetServerTimeNow()) else 0
			autoSkip.setCountdown(if left > 0 then ("Next wave in %ds"):format(left) else nil)
			self:_autoSkipNow()
			task.wait(COUNTDOWN_TICK)
		end
	end)
end

--[=[
	Presses SkipWave: one request at a time, and only while it is showing.
	`quiet` for AUTO-SKIP's: nothing said when it cannot be.

	Settled by whichever comes first (SKIP_SETTLE): the wave moving on -- it
	went through, whatever became of the answer -- the answer, or the time
	running out, which frees the button again and says nothing. One the
	server refused, or that failed on the way, is never silent: told to the
	player who pressed it, and written to the output once a wave, with the
	wave as it stood -- what to go on, should a press still go nowhere.
]=]
function DayNightController:_skip(quiet: boolean?)
	if self._skipping or isLocalPlayerDead() or not skippable() then
		return
	end
	if bossBlocksSkip() then
		if not quiet then
			notifyError("Kill the boss before skipping!")
		end
		return
	end
	if alive() >= MAX_ALIVE_FOR_SKIP then
		if not quiet then
			notifyError("Too many zombies on the map! Kill some before skipping.")
		end
		return
	end

	local ticket = {}
	self._skipping = ticket
	local moved: RBXScriptConnection? = nil
	local function settle(problem: string?, told: boolean?)
		if self._skipping ~= ticket then
			return
		end
		self._skipping = nil
		if moved then
			moved:Disconnect()
			moved = nil
		end
		if not problem then
			return
		end
		local wave = workspace:GetAttribute("Wave")
		if self._skipWarnedWave ~= wave then
			self._skipWarnedWave = wave
			warn(
				("[DayNight] wave %s not skipped: %s -- state %s, skippable from %.1f, now %.1f, left %s, boss %s"):format(
					tostring(wave),
					problem,
					tostring(workspace:GetAttribute("WaveState")),
					tonumber(workspace:GetAttribute("SkipWaveAt")) or -1,
					workspace:GetServerTimeNow(),
					tostring(workspace:GetAttribute("ZombiesLeft")),
					tostring(workspace:GetAttribute("BossAlive"))
				)
			)
		end
		if told and not quiet then
			notifyError("You can't skip this wave right now!")
		end
	end

	-- The wave moved on: the skip went through, whatever became of the answer
	moved = workspace:GetAttributeChangedSignal("SkipWaveAt"):Connect(function()
		settle(nil)
	end)
	task.delay(SKIP_SETTLE, function()
		settle("no answer in time")
	end)
	requestSkip
		:Request()
		:andThen(function(ok)
			settle(if ok then nil else "the server said no", true)
		end)
		:catch(function(problem)
			settle(tostring(problem), true)
		end)
end

--[=[
	By night: "NIGHT 2", its waves as milestones along the bar -- the bar full
	as far as the waves behind, and as much of the wave on the field as is
	killed -- and over the bar what is left of the wave, or the wait for the
	next. The cutscene's fight a clock instead, then its win. Nothing to do by
	day or mid-fade, which _refreshState covers.
]=]
function DayNightController:_refreshWave()
	if workspace:GetAttribute("DayNight") ~= "Night" then
		self._countdownAt = nil
		return
	end

	local world = self._hud.World
	local wave = tonumber(workspace:GetAttribute("Wave")) or 0
	local state = workspace:GetAttribute("WaveState")
	local boss = workspace:GetAttribute("BossAlive") == true

	-- The cutscene's stream, not waves (NPCService)
	if state == "Streaming" then
		world.setMilestones(nil)
		-- The cutscene's fight: a goal and a clock, not a count (the user, 12-10:
		-- "instead of the ui showing the numbers of the zombies, show them
		-- resist 60 seconds and be a timer", "it doesnt look like a timer") --
		-- the plate turned into one (world.setTimer): SURVIVE FOR, the time left
		-- big, the bar gold and draining with it (NPCService's FightEndsAt), red
		-- for the last FIGHT_HURRY seconds; then, reached, the win (FightWon)
		local endsAt = tonumber(workspace:GetAttribute("FightEndsAt"))
		if workspace:GetAttribute("FightWon") == true then
			if self._countdownAt ~= "won" then
				self._countdownAt = "won"
				world.setTimer(nil)
				world.setTitle("YOU HELD THE LINE!")
				world.setProgressColors(BAR.Gold)
				world.setProgress(1, true)
				world.setStatus("Well done!", C.Gold)
			end
			return
		end
		if endsAt then
			if self._countdownAt ~= endsAt then
				self._countdownAt = endsAt
				local total = 60
				local remaining = math.max(endsAt - workspace:GetServerTimeNow(), 0)
				world.setTitle("SURVIVE")
				world.setProgressColors(BAR.Gold)
				world.setProgress(math.clamp(remaining / total, 0, 1), true)
				world.setProgress(0, false, remaining)
				task.spawn(function()
					local red = false
					while self._countdownAt == endsAt do
						local left = math.max(math.ceil(endsAt - workspace:GetServerTimeNow()), 0)
						local hurry = left <= FIGHT_HURRY
						world.setTimer(("%d:%02d"):format(left // 60, left % 60), hurry, FIGHT_HEADING)
						if hurry ~= red then
							red = hurry
							world.setProgressColors(if hurry then BAR.Health else BAR.Gold)
						end
						task.wait(COUNTDOWN_TICK)
					end
				end)
			end
			return
		end
		self._countdownAt = nil
		world.setTitle("SURVIVE")
		world.setProgressColors(BAR.Gold)
		world.setProgress(1, true)
		world.setTimer("1:00", false, FIGHT_HEADING)
		return
	end
	-- Not the fight: the plate as it was
	world.setTimer(nil)

	local size = tonumber(workspace:GetAttribute("WaveSize")) or 0
	local left = tonumber(workspace:GetAttribute("ZombiesLeft")) or 0
	local first, last = nightWaves()
	local count = last - first + 1
	world.setTitle(("NIGHT %d"):format(nightOf(last)))

	-- Where the night is: the wave on the field's node, whether it is wiped
	-- out (waiting for the next, or the night's last with none left), and the
	-- share of it killed. ZombiesLeft counts those still to come out too, so
	-- the share grows from the wave's start.
	local index = math.clamp(wave - first + 1, 1, count)
	local cleared = wave >= first and (state == "Waiting" or (state == "Fighting" and left <= 0))
	local killed = 0
	if cleared then
		killed = 1
	elseif wave >= first and size > 0 and (state == "Spawning" or state == "Fighting") then
		killed = math.clamp(1 - left / size, 0, 1)
	end
	local bosses = {}
	for k = 1, count do
		if (first + k - 1) % BOSS_EVERY == 0 then
			bosses[k] = true
		end
	end
	world.setProgressColors(BAR.Night)
	world.setProgress((index - 1 + killed) / count)
	-- Between waves the one coming is ringed, its wait over the bar
	world.setMilestones({
		first = first,
		count = count,
		current = if cleared then math.min(index + 1, count) else index,
		done = if cleared then index else index - 1,
		bosses = bosses,
	})

	if state == "Waiting" then
		local at = tonumber(workspace:GetAttribute("NextWaveAt"))
		if not at then
			-- Held by the tutorial (NPCService:SetHoldWaves): no countdown, the
			-- next wave waiting on a step -- the wave just beaten
			self._countdownAt = "held"
			world.setStatus(("Wave %d cleared!"):format(wave), C.Blue)
			return
		end
		if self._countdownAt ~= at then
			self._countdownAt = at
			-- Ticks the status down to the next wave
			task.spawn(function()
				while self._countdownAt == at do
					local seconds = math.max(math.ceil(at - workspace:GetServerTimeNow()), 0)
					world.setStatus(("Wave %d in %ds"):format(wave + 1, seconds), C.Blue)
					task.wait(COUNTDOWN_TICK)
				end
			end)
		end
		return
	end
	self._countdownAt = nil

	if wave < first or state == nil then
		world.setStatus("They are coming...", C.Muted)
	elseif cleared and wave >= last then
		-- The night's last wiped out: Day is on its way
		world.setStatus("Night survived!", C.Gold)
	elseif boss then
		world.setStatus(("Boss! %d left"):format(left), C.Red)
	else
		world.setStatus(("Wave %d · %d left"):format(wave, left), C.Body)
	end
end

--[=[
	By day, the day's clock (the user, 12-11): the time left until the night
	comes by itself (NightAt, the server's), big at the right of the plate
	with an hourglass and "NIGHT IN" -- 2:47; the bar gold, draining to the
	night; red, the time beating each second, for its last HURRY_SECONDS.
	Held at 0:00 until the server brings the night. Without a clock -- the
	tutorial holding the night back, or the run lost -- the day as it was:
	DAY, the wave the next night starts at (the user, 11-20: "write wave on
	daytime ui ... so the player knows at which wave he left the night"), the
	bar full.
]=]
function DayNightController:_refreshDay()
	self._dayTicket = (self._dayTicket or 0) + 1
	local ticket = self._dayTicket
	if workspace:GetAttribute("DayNight") ~= "Day" then
		return
	end
	local world = self._hud.World
	world.setMilestones(nil)

	local at = tonumber(workspace:GetAttribute("NightAt"))
	if not at then
		world.setTimer(nil)
		world.setTitle("DAY")
		local wave = tonumber(workspace:GetAttribute("Wave")) or 0
		if wave > 0 then
			world.setStatus(("Next Wave: %d"):format(nextWave()), C.Body)
		else
			world.setStatus("Prepare for the night", C.Muted)
		end
		world.setProgressColors(BAR.Day)
		world.setProgress(0, true)
		world.setProgress(1, false, DAY_FILL_TIME)
		return
	end

	local remaining = at - workspace:GetServerTimeNow()
	local hurried = remaining <= HURRY_SECONDS
	world.setProgressColors(if hurried then BAR.Night else BAR.Day)
	world.setProgress(math.clamp(remaining / DAY_LENGTH, 0, 1), true)
	world.setProgress(0, false, math.max(remaining, 0))
	task.spawn(function()
		while self._dayTicket == ticket do
			local left = at - workspace:GetServerTimeNow()
			local hurry = left <= HURRY_SECONDS
			if hurry and not hurried then
				hurried = true
				world.setProgressColors(BAR.Night)
			end
			world.setTimer(clock(left), hurry, "NIGHT IN")
			if left <= 0 then
				return
			end
			task.wait(CLOCK_TICK)
		end
	end)
end

--[=[
	The world bar up -- once the game is under way (StartGameplay), in the waiting banner's
	place -- but in the cutscene only as the fight's clock (the user, 12-10: "you still have night
	is falling on that UI when the cutscene is ending, i should only have the timer ui"): from
	the fight's start (WaveState Streaming) to its win, not the dusk before it.
]=]
function DayNightController:_showTile()
	local world = self._hud.World
	if workspace:GetAttribute("DayNight") == nil then
		return
	end
	if OnboardingPhase.isCutscene() then
		world.show(
			workspace:GetAttribute("DayNight") == "Night" and workspace:GetAttribute("WaveState") == "Streaming"
		)
	else
		world.show(true)
	end
	self._hud.Waiting.show(false)
end

--[=[
	Day, Night or the fade between them, from the DayNight attribute: the
	fade drains the bar over the server's own fade, and the state it settles
	into takes the bar over.
]=]
function DayNightController:_refreshState()
	local state = workspace:GetAttribute("DayNight")
	if state == nil then
		return
	end
	local world = self._hud.World
	-- Day and night only exist once the game is under way (StartGameplay): the
	-- world bar takes over from the waiting banner (_showTile)
	self:_showTile()

	if state == "Transitioning" then
		self._countdownAt = nil
		self._dayTicket = (self._dayTicket or 0) + 1
		world.setTimer(nil)
		local next = workspace:GetAttribute("DayNightNext")
		if next == "Day" and nightWon() then
			-- The night's last wave wiped out: every milestone ticked and the
			-- bar full, in gold, as the sun comes up
			local first, last = nightWaves()
			local count = last - first + 1
			world.setTitle("DAWN")
			world.setStatus("Night survived!", C.Gold)
			world.setProgressColors(BAR.Gold)
			world.setProgress(1)
			world.setMilestones({
				first = first,
				count = count,
				current = count,
				done = count,
				bosses = {},
			})
			self:_refreshButtons()
			return
		end
		world.setMilestones(nil)
		world.setTitle(if next == "Night" then "DUSK" else "DAWN")
		world.setStatus(if next == "Night" then "Night is falling..." else "The sun is rising...", C.Muted)
		world.setProgressColors(BAR.Dusk)
		world.setProgress(0, false, DayNightConfig.transitionTime)
		self:_refreshButtons()
		return
	end

	if state == "Day" then
		self:_refreshDay()
	elseif state == "Night" then
		self._dayTicket = (self._dayTicket or 0) + 1
		self:_refreshWave()
	end
	self:_refreshButtons()
end

-- One wiggle of a button under the bar -- the day's, or the To Base one --
-- unless one of its own is still going: tipped one way, then the other, the
-- last swings dying away, level again at the end (NUDGE_*). Its Cap and
-- Base turn, not the button itself: the button stands in the column's list,
-- and what a UIListLayout places is drawn level whatever its own Rotation --
-- the button had turned all along, and nobody saw it (the user, 12-09: "i
-- cannot see at all any wombling of the start night button"). The Base,
-- under the Cap, is carried round the button's middle as it turns, so the
-- two stay one piece; the Cap's own middle is near enough the button's that
-- it only turns (its Position is the press spring's: UiButton).
local nudging: { [GuiObject]: boolean } = {}
local function nudge(button: GuiObject)
	local cap = button:FindFirstChild("Cap") :: GuiObject?
	local base = button:FindFirstChild("Base") :: GuiObject?
	if nudging[button] or not cap then
		return
	end
	nudging[button] = true
	-- The Base's middle from the button's, in pixels, and how far it has been
	-- moved for the turn so far: added to its Position and taken off again,
	-- so a change made to it meanwhile is kept -- in whole pixels, as a
	-- UDim2's offset holds no fractions: steps rounded one at a time left the
	-- Base 5 pixels astray after a wiggle
	local fromMiddle = Vector2.zero
	if base then
		fromMiddle = (base.AbsolutePosition + base.AbsoluteSize / 2)
			- (button.AbsolutePosition + button.AbsoluteSize / 2)
	end
	local moved = Vector2.zero
	local function turn(degrees: number)
		cap.Rotation = degrees
		if base then
			base.Rotation = degrees
			local angle = math.rad(degrees)
			local cos, sin = math.cos(angle), math.sin(angle)
			local turned = Vector2.new(fromMiddle.X * cos - fromMiddle.Y * sin, fromMiddle.X * sin + fromMiddle.Y * cos)
			local shift = turned - fromMiddle
			local want = Vector2.new(math.round(shift.X), math.round(shift.Y))
			local step = want - moved
			base.Position += UDim2.fromOffset(step.X, step.Y)
			moved = want
		end
	end
	local angle = Instance.new("NumberValue")
	angle.Changed:Connect(turn)
	task.spawn(function()
		local swings = math.max(2, math.round(NUDGE_LENGTH / NUDGE_SWING))
		for index = 1, swings do
			-- Full swings, then the last four dying away to level
			local share = math.min(1, (swings - index) / 4)
			local side = if index % 2 == 1 then 1 else -1
			local swing = TweenService:Create(
				angle,
				TweenInfo.new(NUDGE_SWING, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
				{ Value = NUDGE_DEGREES * share * side }
			)
			swing:Play()
			swing.Completed:Wait()
		end
		angle:Destroy()
		turn(0)
		nudging[button] = nil
	end)
end

-- At or under this a UIScale has the piece shrunk away to nothing: how the
-- tutorial and the intros put the HUD away (tutorialScreens' AWAY)
local SHRUNK = 0.05

-- Whether `object` is on the screen: it and everything it is in shown, none
-- of it shrunk away (SHRUNK), in a ScreenGui that is on
local function onScreen(object: GuiObject): boolean
	local at: Instance? = object
	while at and not at:IsA("ScreenGui") do
		if at:IsA("GuiObject") then
			if not at.Visible then
				return false
			end
			local scale = at:FindFirstChildOfClass("UIScale")
			if scale and scale.Scale <= SHRUNK then
				return false
			end
		end
		at = at.Parent
	end
	if not (at and at.Enabled) then
		return false
	end
	local scale = at:FindFirstChildOfClass("UIScale")
	return not (scale and scale.Scale <= SHRUNK)
end

--[=[
	The tutorial's clock for START NIGHT: it runs while the button is on the
	screen saying START NIGHT -- by day, in the tutorial, the player alive --
	and the button wiggles (nudge) each time it fills: NUDGE_FIRST seconds in,
	then every NUDGE_EVERY. Night, or the fade, sets it back to the start.
	Only through the NUDGE_FOR seconds after the button was first up, by the
	clock, nights and all. Not by the world tile's Visible: a touch screen
	has its words in the tile's place, the tile hidden, and never had one.
]=]
function DayNightController:_watchNudge()
	local button = self._hud.World.Main.Button
	-- Where the clock starts each day: the first nudge NUDGE_FIRST seconds in
	local start = NUDGE_EVERY - NUDGE_FIRST
	local shown = start
	-- When START NIGHT was first up for this player in the tutorial
	local firstShown: number? = nil
	while true do
		local step = task.wait(1)
		if firstShown and os.clock() - firstShown >= NUDGE_FOR then
			-- Its first minutes over: no more nudges
			return
		end
		if workspace:GetAttribute("DayNight") ~= "Day" or not OnboardingPhase.isTutorial() then
			shown = start
		elseif self._buttonFor == "Day" and onScreen(button) and not isLocalPlayerDead() then
			firstShown = firstShown or os.clock()
			shown += step
			if shown >= NUDGE_EVERY then
				shown = 0
				nudge(button)
			end
		end
	end
end

--[=[
	The other wiggle under the bar (BASE_NUDGE_EVERY): the To Base button
	while it shows, down in the mine. Its clock runs while the button is on
	the screen with the player alive, and goes back to the start whenever it
	is not, so the first wiggle comes NUDGE_FIRST seconds after the button
	does. It has no end, and is not only in the tutorial, as START NIGHT's is
	(_watchNudge).
]=]
function DayNightController:_watchWiggles()
	local world = self._hud.World
	local wiggles = {
		{
			every = BASE_NUDGE_EVERY,
			lasts = math.huge,
			firstAt = nil :: number?,
			shown = 0,
			button = function(): GuiObject?
				local action = world.action(BASE_ACTION)
				return action and action.Button
			end,
		},
	}
	-- Each clock at its start: the first wiggle NUDGE_FIRST seconds in
	for _, wiggle in wiggles do
		wiggle.shown = wiggle.every - NUDGE_FIRST
	end
	while true do
		local step = task.wait(1)
		local living = not isLocalPlayerDead()
		for _, wiggle in wiggles do
			-- Its time up: no more of it
			local firstAt = wiggle.firstAt
			if firstAt and os.clock() - firstAt >= wiggle.lasts then
				continue
			end
			local button = wiggle.button()
			if living and button and onScreen(button) then
				wiggle.shown += step
				if wiggle.shown >= wiggle.every then
					wiggle.shown = 0
					wiggle.firstAt = firstAt or os.clock()
					nudge(button)
				end
			else
				wiggle.shown = wiggle.every - NUDGE_FIRST
			end
		end
	end
end

function DayNightController:onStart()
	InstantSound.preload({ LEVER_SOUND })

	self._hud = GameHud.get()
	local world = self._hud.World

	-- START NIGHT, by day
	world.Main.Button.Activated:Connect(function()
		self:_press()
	end)
	world.Skip.Button.Activated:Connect(function()
		self:_skip()
	end)
	-- AUTO-SKIP: this player's, off to begin with; flipped, and if a skip can
	-- be had now, had
	self:_setAutoSkip(false)
	world.AutoSkip.onToggle(function()
		-- Held back by the tutorial: hidden, and never flipped on
		if locked("AutoSkip") then
			return
		end
		self:_setAutoSkip(not self._autoSkip)
	end)
	-- Held back by the tutorial (TutorialLockAutoSkip; the user, 12-10: "until
	-- wave 3 is reached, the autoskip should not be visible"): the switch
	-- hidden, and off
	local autoSkipSwitch = world.AutoSkip.Button.Parent
	local function refreshAutoSkipShown()
		local held = locked("AutoSkip")
		if autoSkipSwitch and autoSkipSwitch:IsA("GuiObject") then
			autoSkipSwitch.Visible = not held
		end
		if held and self._autoSkip then
			self:_setAutoSkip(false)
		end
	end
	workspace:GetAttributeChangedSignal("TutorialLockAutoSkip"):Connect(refreshAutoSkipShown)
	refreshAutoSkipShown()

	UserInputService.InputBegan:Connect(function(input, processed)
		-- Not while typing in the chat
		if processed then
			return
		end
		if input.KeyCode == SWITCH_KEY then
			if world.Main.Button.Visible and world.Frame.Visible then
				world.Main.Press()
			end
			self:_press()
		elseif input.KeyCode == SKIP_KEY then
			if world.Skip.Button.Visible and world.Frame.Visible then
				world.Skip.Press()
			end
			self:_skip()
		elseif input.KeyCode == AUTO_SKIP_KEY then
			-- Only while the switch is there to see it flip
			if world.Frame.Visible then
				world.AutoSkip.press()
			end
		end
	end)

	for _, attribute in {
		"DayNight",
		"WaveState",
		"SkipWaveAt",
		"SkipOpen",
		"ZombiesLeft",
		"BossAlive",
		"Wave",
		"TutorialLockSkip",
		"NightFirstWave",
		"NightLastWave",
	} do
		workspace:GetAttributeChangedSignal(attribute):Connect(function()
			self:_refreshSkip()
		end)
	end
	self:_refreshSkip()

	-- Passed on for anything else that follows day and night (the alerts): a
	-- Net event keeps one listener, and this is it. The hud itself goes by the
	-- attributes, which a player joining later has too.
	stateChanged:On(function(state, nextState)
		Meteor:Fire("DayNightChanged", state, nextState)
	end)

	workspace:GetAttributeChangedSignal("DayNight"):Connect(function()
		self:_refreshState()
	end)
	for _, attribute in {
		"Wave",
		"WaveState",
		"WaveSize",
		"ZombiesLeft",
		"NextWaveAt",
		"BossAlive",
		"FightEndsAt",
		"FightWon",
		"NightFirstWave",
		"NightLastWave",
	} do
		workspace:GetAttributeChangedSignal(attribute):Connect(function()
			self:_refreshWave()
		end)
	end
	-- The cutscene's tile: up with the fight, and back as usual once the tutorial is on (_showTile)
	workspace:GetAttributeChangedSignal("WaveState"):Connect(function()
		self:_showTile()
	end)
	OnboardingPhase.changed(function()
		self:_showTile()
	end)
	workspace:GetAttributeChangedSignal("TutorialLockNight"):Connect(function()
		self:_refreshButtons()
	end)
	-- The day's clock, as the server starts it over (a Rebuild by day, the
	-- tutorial letting the night go) or puts it away (the run lost, the
	-- tutorial holding the night back); and the day's line without one
	-- follows the count
	workspace:GetAttributeChangedSignal("NightAt"):Connect(function()
		self:_refreshDay()
	end)
	for _, attribute in { "Wave", "NextWave" } do
		workspace:GetAttributeChangedSignal(attribute):Connect(function()
			if workspace:GetAttribute("DayNight") == "Day" and workspace:GetAttribute("NightAt") == nil then
				self:_refreshDay()
			end
		end)
	end

	self:_refreshState()
	self:_refreshButtons()

	-- The tutorial's nudge toward the night (_watchNudge), and the To Base
	-- button's wiggle (_watchWiggles)
	task.spawn(self._watchNudge, self)
	task.spawn(self._watchWiggles, self)
end

return DayNightController
