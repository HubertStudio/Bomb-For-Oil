--!nonstrict

--[=[
	The world bar (GameHud.World), and the button that switches between day
	and night.

	  Day            the sun, "DAY", the bar full and gold, and the wave the
	                 next night starts at, "Next Wave: 6"
	  Transitioning  the moon or sun coming, "DUSK" or "DAWN", the bar going
	                 out over the server's fade
	  Night          the moon, and the wave:
	                   coming out, or fighting -- what is left of it to kill,
	                   "WAVE 3", "42 zombies left", the bar red and draining
	                   wiped out -- the wait for the next one, "WAVE 4",
	                   "Next wave in 7s", the bar filling blue

	Under the bar, one button and the N key: by day START NIGHT (wood), which
	starts the night; by night START DAY (gold), which calls Day -- it comes
	once the wave on the field is wiped out -- and, Day called, CANCEL DAY
	(red), which takes it back (the user, 11-12: "cancel this decision and
	stay night"; the server takes a second press as that). Only through the
	fade between the two is there no button, and the key does nothing. The
	key works from first person too, where the mouse is held in the middle of
	the screen.

	Day called (DayRequested: by this player or another) puts SKIP WAVE away
	-- the night is ending, not moving on -- and AUTO-SKIP off with it; and
	AUTO-SKIP put on calls Day off again, as CANCEL DAY would (the user,
	11-12): the two never stand together.

	AUTO-SKIP, the switch at the foot of the buttons, flipped by a click or the
	L key, presses SKIP WAVE for this player whenever
	it would say SKIP WAVE -- the wave all out, its cooldown up, not too many
	alive, the boss not in the way -- and only then, at most once every
	AUTO_SKIP_EVERY seconds, without a word should the server say no. Off to
	begin with (the user, 11-12: the mock's AUTO-SKIP, "make it work"). While
	it is on, a line under it counts down to the wave it will bring, "Next wave
	in 5s" (the user, 11-16), and says nothing while it will not bring one on
	its own (autoSkipAt).

	SKIP WAVE (and the K key) shows by night once the wave is all out and
	WaveConfig.SkipCooldown seconds have gone by since it started: the next
	wave comes then and there, on top of what is left of this one. With the
	boss alive it still skips, up to the wave that would bring the next boss:
	there the button stays, asking for this one dead first.

	All of it is read off what the server keeps on the workspace -- DayNight,
	Wave, WaveState, WaveSize, ZombiesLeft, NextWaveAt, SkipWaveAt, BossAlive,
	DayRequested -- so a player joining mid-night sees the night as it is.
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

-- The least time between two skips AUTO-SKIP asks for, seconds
local AUTO_SKIP_EVERY = 2
-- Longest a skip asked for holds the button, seconds: it is settled by
-- whichever comes first -- the wave moving on (it went through), the
-- server's answer, or this. The answer does not always arrive, and waiting
-- out the whole of the request's own timeout left every press in between,
-- and AUTO-SKIP's, doing nothing (the user, 11-17: "i just click on it and
-- nothing happens, it also breaks autoskip").
local SKIP_SETTLE = 3

-- Seconds the day bar takes to fill in as Day comes
local DAY_FILL_TIME = 1
-- How often the countdown to the next wave is written, in seconds. Silent:
-- the wait is five seconds, and its last ones ticking out loud landed on the
-- wave-cleared jingle (AlertsController)
local COUNTDOWN_TICK = 0.2
-- The button pulled, heard by whoever pulled it the moment they do
-- (InstantSound, fetched ahead in onStart), and how soon it may be again
local LEVER_SOUND = "Lever"
local LEVER_SOUND_GAP = 0.3

local C = UiDraw.Colors
local BAR = GameHud.BarColors

local DayNightController = {}

-- Whether the button is between its two sides: the fade (or no day or
-- night yet at all)
local function between(): boolean
	local state = workspace:GetAttribute("DayNight")
	return state ~= "Day" and state ~= "Night"
end

--[=[
	The button under the bar: what it says and does, as the state is now. By
	day START NIGHT, in wood; by night START DAY, in gold -- or CANCEL DAY, in
	red, once Day is called, to take it back. Through the fade, none.
]=]
function DayNightController:_refreshButtons()
	local main = self._hud.World.Main
	local state = workspace:GetAttribute("DayNight")

	if state == nil or between() then
		self._buttonFor = nil
		main.setVisible(false)
		return
	end
	if state == "Day" then
		main.setText("START NIGHT")
		main.setStyle("Dark")
		main.setIcon("moon")
	elseif workspace:GetAttribute("DayRequested") == true then
		-- Day called, and waited for: the same button calls it off
		main.setText("CANCEL DAY")
		main.setStyle("Red")
		main.setIcon("moon")
	else
		main.setText("START DAY")
		main.setStyle("Gold")
		main.setIcon("sun")
	end
	self._buttonFor = state
	main.setVisible(true)
end

--[=[
	Presses the button: one request at a time, and never from the respawn
	screen, before the game is under way, or through the fade (no button
	there, so no key either). `from` is the state the pressed button belongs
	to -- START NIGHT works by day, START DAY and CANCEL DAY by night -- and
	nil for the key, which works in either.

	By day the button goes the moment it is pressed rather than when the
	server's answer has come round -- the fade follows -- back only if the
	server says no. By night it stays, turning to CANCEL DAY or back to START
	DAY as the server's DayRequested does.
]=]
function DayNightController:_press(from: string?)
	if self._pressing or isLocalPlayerDead() then
		return
	end
	local state = workspace:GetAttribute("DayNight")
	if state ~= "Day" and state ~= "Night" then
		return
	end
	if between() then
		return
	end
	if from and from ~= state then
		return
	end
	-- Calling Day ends the skipping: AUTO-SKIP goes off now, not once the
	-- server has said so (and stays off when Day is called off again)
	if state == "Night" and workspace:GetAttribute("DayRequested") ~= true then
		self:_setAutoSkip(false)
	end

	self._pressing = true
	if state == "Day" then
		self._buttonFor = nil
		self._hud.World.Main.setVisible(false)
	end
	InstantSound.play(LEVER_SOUND, { gap = LEVER_SOUND_GAP })
	requestSwitch
		:Request()
		:andThen(function(ok)
			self._pressing = false
			if not ok then
				notifyError("You can't switch between day and night right now!")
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
-- night, all of it out, and its cooldown up. Too many zombies alive still
-- stops it (MAX_ALIVE_FOR_SKIP).
local function skippable(): boolean
	if workspace:GetAttribute("DayNight") ~= "Night" then
		return false
	end
	-- Day called: the night is ending, not moving on to its next wave
	if workspace:GetAttribute("DayRequested") == true then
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
	is sooner. Nil while it will not bring one on its own: by day, with Day
	called, dead, too many alive, or the boss in the way.
]=]
local function autoSkipAt(): number?
	if workspace:GetAttribute("DayNight") ~= "Night" or workspace:GetAttribute("DayRequested") == true then
		return nil
	end
	if isLocalPlayerDead() then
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
	The bar, the title and the status by the wave: what is left of it to kill
	while it is out, or the wait for the next one once it is wiped out.
	Nothing to do by day or mid-fade, which _refreshState covers.
]=]
function DayNightController:_refreshWave()
	if workspace:GetAttribute("DayNight") ~= "Night" then
		self._countdownAt = nil
		return
	end

	local world = self._hud.World
	local wave = tonumber(workspace:GetAttribute("Wave")) or 0
	local boss = workspace:GetAttribute("BossAlive") == true

	if workspace:GetAttribute("WaveState") == "Waiting" then
		local at = tonumber(workspace:GetAttribute("NextWaveAt"))
		if not at then
			return
		end

		-- The bar fills over the wait, once from where it was; only a new wait
		-- starts it over
		if self._countdownAt ~= at then
			self._countdownAt = at
			local remaining = math.max(at - workspace:GetServerTimeNow(), 0)
			world.setTitle(("WAVE %d"):format(wave + 1))
			world.setProgressColors(BAR.Wait)
			world.setProgress(0, true)
			world.setProgress(1, false, remaining)

			-- Ticks the status down to the wave. Day asked for in the wait comes
			-- at once, so there is never a "then Day" to add here.
			task.spawn(function()
				while self._countdownAt == at do
					local left = math.max(math.ceil(at - workspace:GetServerTimeNow()), 0)
					world.setStatus(("Next wave in %ds"):format(left), C.Blue)
					task.wait(COUNTDOWN_TICK)
				end
			end)
		end
		return
	end

	-- Out, or coming out: the bar is what is left of it to kill
	self._countdownAt = nil
	local size = tonumber(workspace:GetAttribute("WaveSize")) or 0
	local left = tonumber(workspace:GetAttribute("ZombiesLeft")) or 0
	local share = if size > 0 then math.clamp(left / size, 0, 1) else 0
	world.setProgressColors(BAR.Night)
	world.setProgress(share)

	if wave > 0 then
		world.setTitle(("WAVE %d"):format(wave))
		local dayNext = workspace:GetAttribute("DayRequested") == true
		local words = if left == 1 then "1 zombie left" else ("%d zombies left"):format(left)
		-- Short enough for the bar with the boss or Day on the way too
		if boss or dayNext then
			words = ("%d left"):format(left)
		end
		if boss then
			words = "Boss! " .. words
		end
		if dayNext then
			words ..= " · Day next"
		end
		world.setStatus(words, if boss then C.Red else C.Body)
	else
		world.setTitle("NIGHT")
		world.setStatus("They are coming...", C.Muted)
	end
end

--[=[
	By day, the line over the bar: the wave the next night starts at, the one
	after where the last night was left (the user, 11-20: "write wave on
	daytime ui ... so the player knows at which wave he left the night ... of
	next wave or something") -- the server carries the count on through the
	day (NPCService: Wave stays the last there was). The first day, before any
	night, as it was.

	Which wave that is comes from the server too (NextWave): after a Rebuild
	it is the one the tank fell to, again (the user, 11-21: "wave 2 killed my
	tank ... i shouldve been wave 2 again"), which the last wave alone cannot
	tell from one beaten.
]=]
function DayNightController:_refreshDayStatus()
	if workspace:GetAttribute("DayNight") ~= "Day" then
		return
	end
	local world = self._hud.World
	local wave = tonumber(workspace:GetAttribute("Wave")) or 0
	if wave > 0 then
		-- (the user, 11-20: "Next Wave:X instead of next night:wave x")
		local nextWave = tonumber(workspace:GetAttribute("NextWave")) or wave + 1
		world.setStatus(("Next Wave: %d"):format(nextWave), C.Body)
	else
		world.setStatus("Prepare for the night", C.Muted)
	end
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
		local next = workspace:GetAttribute("DayNightNext")
		world.setTitle(if next == "Night" then "DUSK" else "DAWN")
		world.setStatus(if next == "Night" then "Night is falling..." else "The sun is rising...", C.Muted)
		world.setProgressColors(BAR.Dusk)
		world.setProgress(0, false, DayNightConfig.transitionTime)
		self:_refreshButtons()
		return
	end

	if state == "Day" then
		-- Here for as long as the players want it: full, not counting down
		world.setTitle("DAY")
		self:_refreshDayStatus()
		world.setProgressColors(BAR.Day)
		world.setProgress(0, true)
		world.setProgress(1, false, DAY_FILL_TIME)
	elseif state == "Night" then
		self:_refreshWave()
	end
	self:_refreshButtons()
end

function DayNightController:onStart()
	InstantSound.preload({ LEVER_SOUND })

	self._hud = GameHud.get()
	local world = self._hud.World

	-- START NIGHT by day, START DAY by night: whichever it says now
	world.Main.Button.Activated:Connect(function()
		self:_press(self._buttonFor)
	end)
	world.Skip.Button.Activated:Connect(function()
		self:_skip()
	end)
	-- AUTO-SKIP: off to begin with; flipped, and if a skip can be had now, had.
	-- Off again whenever Day is called, by anyone; and put on while Day is
	-- called, it calls Day off (CANCEL DAY's press), so the night goes on.
	self:_setAutoSkip(false)
	world.AutoSkip.onToggle(function()
		local on = not self._autoSkip
		self:_setAutoSkip(on)
		if on and workspace:GetAttribute("DayNight") == "Night" and workspace:GetAttribute("DayRequested") == true then
			self:_press("Night")
		end
	end)
	workspace:GetAttributeChangedSignal("DayRequested"):Connect(function()
		if workspace:GetAttribute("DayRequested") == true then
			self:_setAutoSkip(false)
		end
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

	for _, attribute in { "DayNight", "WaveState", "SkipWaveAt", "ZombiesLeft", "BossAlive", "Wave", "DayRequested" } do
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
	for _, attribute in { "Wave", "WaveState", "WaveSize", "ZombiesLeft", "NextWaveAt", "BossAlive" } do
		workspace:GetAttributeChangedSignal(attribute):Connect(function()
			self:_refreshWave()
		end)
	end
	workspace:GetAttributeChangedSignal("DayRequested"):Connect(function()
		self:_refreshWave()
		self:_refreshButtons()
	end)
	-- The day's line follows the count, should it be written after the day came
	for _, attribute in { "Wave", "NextWave" } do
		workspace:GetAttributeChangedSignal(attribute):Connect(function()
			self:_refreshDayStatus()
		end)
	end

	self:_refreshState()
	self:_refreshButtons()
end

return DayNightController
