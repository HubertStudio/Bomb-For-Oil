--!nonstrict

--[=[
	The world bar (GameHud.World), and the START NIGHT button.

	  Day            the day's clock (the user, 12-11: the cutscene place's
	                 60-second timer, used here): an hourglass, "NIGHT IN"
	                 and the time left big, "2:47", the bar gold and draining
	                 -- red, the time beating each second, for its last
	                 HURRY_SECONDS. The night comes by itself when it runs out
	                 (GameplayService: NightAt), or sooner by START NIGHT
	  Transitioning  "DUSK" or "DAWN", the bar going out over the server's fade
	  Night          "NIGHT 2", and its waves as milestones along the bar (the
	                 user, 12-11: "each night is 5 waves. and the top ui should
	                 show it as milestone for each wave"): the bar fills through
	                 the night, each wave's stretch as its zombies are killed;
	                 each wave's node is ticked once it is behind, the one on
	                 the field ringed in gold, the last the sun -- Day comes by
	                 itself once it is wiped out -- and a boss's a skull. Over
	                 the bar what is left of the wave, "Wave 7 · 12 left", or
	                 the wait for the next, "Wave 8 in 4s".

	Under the bar by day, one button and the N key: START NIGHT (wood), which
	brings the night now rather than when the day's clock runs out (the user,
	12-11: "i want to let the user to be able to start night tho earlier"). By
	night there is none: the night is its waves, and Day follows the last.
	Through the fade between the two there is no button, and the key does
	nothing. The key works from first person too, where the mouse is held in
	the middle of the screen.

	AUTO-SKIP, the switch at the foot of the buttons, flipped by a click or the
	L key, is one switch for the whole server (the user, 12-07: "replicate the
	state of the auto skip button to all clients, they all see the same
	thing"): whoever flips it flips it for everyone, and every player's shows
	the server's AutoSkip. While it is on the server brings the next wave
	whenever SKIP WAVE would -- the wave all out, its cooldown up, not too many
	alive, the boss not in the way, not the night's last -- for as long as
	anyone is alive. Off to begin with (the user, 11-12: the mock's AUTO-SKIP,
	"make it work"). While it is on, a line under it counts down to the wave it
	will bring, "Next wave in 5s" (the user, 11-16), and says nothing while it
	will not bring one on its own (autoSkipAt).

	SKIP WAVE (and the K key) shows by night once the wave is all out and
	WaveConfig.SkipCooldown seconds have gone by since it started: the next
	wave comes then and there, on top of what is left of this one. Never on
	the night's last wave (the user, 12-11: "you can still skip wave, but not
	the last one"): Day comes after that one. With the boss alive it still
	skips, up to the wave that would bring the next boss: there the button
	stays, asking for this one dead first.

	All of it is read off what the server keeps on the workspace -- DayNight,
	NightAt, Wave, NightLastWave, NextWave, WaveState, WaveSize, ZombiesLeft,
	NextWaveAt, SkipWaveAt, BossAlive, AutoSkip -- so a player joining mid-night
	sees the night as it is.
]=]

local UserInputService = game:GetService("UserInputService")

local GameHud = shared("GameHud")
local UiDraw = shared("UiDraw")
local Meteor = shared("Meteor")
local Net = shared("Net")
local DayNightConfig = shared("DayNightConfig")
local WaveConfig = shared("WaveConfig")
local notifyError = shared("notifyError")
local isLocalPlayerDead = shared("isLocalPlayerDead")
local InstantSound = shared("InstantSound")

local ns = Net.Client("Gameplay")
local stateChanged = ns:Event("StateChanged")
local requestSwitch = ns:Rpc("RequestDayNight")
local requestSkip = ns:Rpc("SkipWave")
local requestAutoSkip = ns:Rpc("SetAutoSkip")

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

-- Longest a skip asked for holds the button, seconds: it is settled by
-- whichever comes first -- the wave moving on (it went through), the
-- server's answer, or this. The answer does not always arrive, and waiting
-- out the whole of the request's own timeout left every press in between,
-- and AUTO-SKIP's, doing nothing (the user, 11-17: "i just click on it and
-- nothing happens, it also breaks autoskip").
local SKIP_SETTLE = 3

-- Seconds the day bar takes to fill in as Day comes, when there is no day's
-- clock to count down (the run lost)
local DAY_FILL_TIME = 1
-- How often the countdown to the next wave is written, in seconds. Silent:
-- the wait is five seconds, and its last ones ticking out loud landed on the
-- wave-cleared jingle (AlertsController)
local COUNTDOWN_TICK = 0.2
-- The day's clock: written this often, and red, beating each second, for its
-- last this many seconds
local CLOCK_TICK = 0.1
local HURRY_SECONDS = 10
-- The button pulled, heard by whoever pulled it the moment they do
-- (InstantSound, fetched ahead in onStart), and how soon it may be again
local LEVER_SOUND = "Lever"
local LEVER_SOUND_GAP = 0.3

local C = UiDraw.Colors
local BAR = GameHud.BarColors

local DayNightController = {}

-- The night a wave belongs to: night 1 is waves 1 to WAVES_PER_NIGHT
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
	The night's waves, its first and its last: the last the server's
	(NightLastWave), or -- before that has come through for a new night -- the
	end of the block of WAVES_PER_NIGHT the wave on the field is in.
]=]
local function nightWaves(): (number, number)
	local wave = tonumber(workspace:GetAttribute("Wave")) or 0
	local last = tonumber(workspace:GetAttribute("NightLastWave"))
	if not last or wave > last then
		last = nightOf(wave) * WAVES_PER_NIGHT
	end
	return last - WAVES_PER_NIGHT + 1, last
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
	night is its waves) or through the fade.
]=]
function DayNightController:_refreshButtons()
	local main = self._hud.World.Main
	if workspace:GetAttribute("DayNight") ~= "Day" then
		main.setVisible(false)
		return
	end
	main.setText("START NIGHT")
	main.setStyle("Dark")
	main.setIcon("moon")
	main.setVisible(true)
end

--[=[
	Presses START NIGHT: one request at a time, and only by day -- never from
	the respawn screen, before the game is under way, by night or through the
	fade. The button goes the moment it is pressed rather than when the
	server's answer has come round -- the fade follows -- back only if the
	server says no.
]=]
function DayNightController:_press()
	if self._pressing or isLocalPlayerDead() then
		return
	end
	if workspace:GetAttribute("DayNight") ~= "Day" then
		return
	end

	self._pressing = true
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
-- night, not the night's last, all of it out, and its cooldown up. Too many
-- zombies alive still stops it (MAX_ALIVE_FOR_SKIP).
local function skippable(): boolean
	if workspace:GetAttribute("DayNight") ~= "Night" then
		return false
	end
	-- The night's last wave: nothing after it to skip to (the server has no
	-- SkipWaveAt for it either)
	if lastWave() then
		return false
	end
	local state = workspace:GetAttribute("WaveState")
	if state ~= "Fighting" and state ~= "Waiting" then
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
	night's last wave, too many alive, or the boss in the way. The same for
	every player, dead or alive: the server brings it, for as long as anyone
	is alive.
]=]
local function autoSkipAt(): number?
	if workspace:GetAttribute("DayNight") ~= "Night" or lastWave() then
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
	if state == "Spawning" then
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
	AUTO-SKIP as the switch shows it: the server's, the same for everyone
	(AutoSkip), with the countdown under it while it is on.
]=]
function DayNightController:_showAutoSkip()
	local on = workspace:GetAttribute("AutoSkip") == true
	if self._autoSkip == on then
		return
	end
	self._autoSkip = on
	self._hud.World.AutoSkip.setOn(on)
	self:_runAutoSkipCountdown()
end

--[=[
	Flips AUTO-SKIP, for everyone: asks the server for the other side of what
	the switch shows, and the switch turns once the server's AutoSkip does,
	on every player's screen at once. Never from the respawn screen, as the
	other buttons; told should the server say no.
]=]
function DayNightController:_flipAutoSkip()
	if isLocalPlayerDead() then
		return
	end
	requestAutoSkip
		:Request(not self._autoSkip)
		:andThen(function(ok)
			if not ok then
				notifyError("You can't change auto-skip right now!")
			end
		end)
		:catch(function(problem)
			warn(("[DayNight] AUTO-SKIP not flipped: %s"):format(tostring(problem)))
		end)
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
			task.wait(COUNTDOWN_TICK)
		end
	end)
end

--[=[
	Presses SkipWave: one request at a time, and only while it is showing.

	Settled by whichever comes first (SKIP_SETTLE): the wave moving on -- it
	went through, whatever became of the answer -- the answer, or the time
	running out, which frees the button again and says nothing. One the
	server refused, or that failed on the way, is never silent: told to the
	player who pressed it, and written to the output once a wave, with the
	wave as it stood -- what to go on, should a press still go nowhere.
]=]
function DayNightController:_skip()
	if self._skipping or isLocalPlayerDead() or not skippable() then
		return
	end
	if bossBlocksSkip() then
		notifyError("Kill the boss before skipping!")
		return
	end
	if alive() >= MAX_ALIVE_FOR_SKIP then
		notifyError("Too many zombies on the map! Kill some before skipping.")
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
		if told then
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
	next. Nothing to do by day or mid-fade, which _refreshState covers.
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
	local size = tonumber(workspace:GetAttribute("WaveSize")) or 0
	local left = tonumber(workspace:GetAttribute("ZombiesLeft")) or 0
	local first, last = nightWaves()

	world.setTimer(nil)
	world.setTitle(("NIGHT %d"):format(nightOf(last)))

	-- Where the night is: the wave on the field's node, whether it is wiped
	-- out (waiting for the next, or the night's last with none left), and the
	-- share of it killed. ZombiesLeft counts those still to come out too, so
	-- the share grows from the wave's start.
	local index = math.clamp(wave - first + 1, 1, WAVES_PER_NIGHT)
	local cleared = wave >= first and (state == "Waiting" or (state == "Fighting" and left <= 0))
	local killed = 0
	if cleared then
		killed = 1
	elseif wave >= first and size > 0 and (state == "Spawning" or state == "Fighting") then
		killed = math.clamp(1 - left / size, 0, 1)
	end
	local bosses = {}
	for k = 1, WAVES_PER_NIGHT do
		if (first + k - 1) % BOSS_EVERY == 0 then
			bosses[k] = true
		end
	end
	world.setProgressColors(BAR.Night)
	world.setProgress((index - 1 + killed) / WAVES_PER_NIGHT)
	-- Between waves the one coming is ringed, its wait over the bar
	world.setMilestones({
		first = first,
		count = WAVES_PER_NIGHT,
		current = if cleared then math.min(index + 1, WAVES_PER_NIGHT) else index,
		done = if cleared then index else index - 1,
		bosses = bosses,
	})

	if state == "Waiting" then
		local at = tonumber(workspace:GetAttribute("NextWaveAt"))
		if at and self._countdownAt ~= at then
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
	comes by itself (NightAt, the server's), big at the right of the tile with
	an hourglass and "NIGHT IN" (no number: the user, 12-11) -- 2:47; the bar
	gold, draining to the night; red, the time beating each second, for its
	last HURRY_SECONDS. A touch screen's plate the same, in the middle of the
	top (the user, 12-11). Held at 0:00 until the server brings the night. Without
	a clock -- the run lost -- the day as it was: DAY, the next night's first
	wave, the bar full.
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
	-- world bar takes over from the waiting banner
	world.show(true)
	self._hud.Waiting.show(false)

	if state == "Transitioning" then
		self._countdownAt = nil
		self._dayTicket = (self._dayTicket or 0) + 1
		world.setTimer(nil)
		local next = workspace:GetAttribute("DayNightNext")
		if next == "Day" and nightWon() then
			-- The night's last wave wiped out: every milestone ticked and the
			-- bar full, in gold, as the sun comes up
			local first = nightWaves()
			world.setTitle("DAWN")
			world.setStatus("Night survived!", C.Gold)
			world.setProgressColors(BAR.Gold)
			world.setProgress(1)
			world.setMilestones({
				first = first,
				count = WAVES_PER_NIGHT,
				current = WAVES_PER_NIGHT,
				done = WAVES_PER_NIGHT,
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
	-- AUTO-SKIP: the server's, one switch for everyone (AutoSkip). Off to
	-- begin with. Flipped here, it is asked for, and shows once the server
	-- has it.
	self:_showAutoSkip()
	world.AutoSkip.onToggle(function()
		self:_flipAutoSkip()
	end)
	workspace:GetAttributeChangedSignal("AutoSkip"):Connect(function()
		self:_showAutoSkip()
	end)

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

	for _, attribute in { "DayNight", "WaveState", "SkipWaveAt", "ZombiesLeft", "BossAlive", "Wave", "NightLastWave" } do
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
	for _, attribute in { "Wave", "WaveState", "WaveSize", "ZombiesLeft", "NextWaveAt", "BossAlive", "NightLastWave" } do
		workspace:GetAttributeChangedSignal(attribute):Connect(function()
			self:_refreshWave()
		end)
	end
	-- The day's clock, as the server starts it over (a Rebuild by day) or puts
	-- it away (the run lost); and the day's line without one follows the count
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
end

return DayNightController
