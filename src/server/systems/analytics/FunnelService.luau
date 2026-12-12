--!nonstrict

--[=[
	What the Cutscene place's analytics watch for (Funnels): who joins and
	from what, the fight, the first kill, the cutscene's end, the tutorial's
	steps and the time on each, the nights, deaths, defences placed, and who
	leaves -- how, and the furthest they got.

	What only the client knows comes in through the one event here (Track,
	FunnelClient's), each kind checked and only in its own part of the place:
	  Loaded <device>                     the first step, with the device
	  CinematicStarted, CinematicFinished in the cutscene
	  WakeStarted, WakeDone               the blinking, once in the tutorial
	  Button ToBase | Grid2D              the HUD's buttons the server never hears of
	At most TRACK_BURST a player in TRACK_WINDOW seconds.
]=]

local Players = game:GetService("Players")

local Net = shared("Net")
local Data = shared("Data")
local toPlayer = shared("toPlayer")
local Funnels = shared("Funnels")
local OnboardingPhase = shared("OnboardingPhase")
local NPCService = shared("NPCService")
local PetrolService = shared("PetrolService")
local BarracksService = shared("BarracksService")
local GameplayService = shared("GameplayService")

local trackEvent = Net.Server("Funnels"):Event("Track")

-- Seconds a player's client has to say it is in, before they are counted
-- as joined anyway (Device - Unknown)
local JOIN_WAIT = 30
-- Seconds the first step waits for the player's save, for Visit (a
-- playtest's took longer than 3)
local DATA_WAIT = 8
-- Seconds a client step waits for the first one to have gone out
local JOINED_WAIT = DATA_WAIT + 4
-- Seconds the tutorial's steps wait for the wake-up to be over before they
-- go out anyway (they are set as it starts, under its black)
local WAKE_WAIT = 30
-- Longest onStart waits for a service's signal to be there, in seconds
local SYSTEM_WAIT = 10
local TRACK_BURST = 20
local TRACK_WINDOW = 10

local DEVICES = { Touch = true, Gamepad = true, Computer = true }
local CLIENT_BUTTONS = { ToBase = true, Grid2D = true }

local STEP_ATTRIBUTE = "TutorialStep"
local LEAVING_ATTRIBUTE = "TeleportingOut"
-- The tutorial's last steps: gone from those, it is over
local LAST_STEPS = { BuyGunTier = true, Done = true }

local FunnelService = {
	-- [Player] = true once Joined is under way / out
	_joining = setmetatable({}, { __mode = "k" }),
	_joined = setmetatable({}, { __mode = "k" }),
	-- [Player] = { count, since }: what they have sent this window
	_budget = setmetatable({}, { __mode = "k" }),
	_closing = false,
	-- [Player] = the tutorial's steps as they go: { current, since, awake,
	-- pending = steps reached before the wake-up was over }
	_steps = setmetatable({}, { __mode = "k" }),
	-- Nights since the tutorial started, and the last one come through
	_night = 0,
	_survived = 0,
}

-- Waits up to `timeout` for `get` to give something back
local function waitFor(get, timeout: number)
	local deadline = os.clock() + timeout
	local value = get()
	while not value and os.clock() < deadline do
		task.wait(0.2)
		value = get()
	end
	return value
end

function FunnelService:_spend(player: Player): boolean
	local now = os.clock()
	local budget = self._budget[player]
	if not budget or now - budget.since > TRACK_WINDOW then
		budget = { count = 0, since = now }
		self._budget[player] = budget
	end
	budget.count += 1
	return budget.count <= TRACK_BURST
end

--[=[
	The Journey's first step for `player`, once: split by their device,
	whether their save has the cutscene done already, and alone or not.
]=]
function FunnelService:_join(player: Player, device: string)
	if self._joining[player] then
		return
	end
	self._joining[player] = true
	local user = waitFor(function()
		local ok, user = pcall(Data.get, Data, player.UserId)
		return ok and user or nil
	end, DATA_WAIT)
	local visit = "Unknown"
	if user then
		local ok, done = pcall(user.get, user, "CutsceneDone")
		if ok then
			visit = if done then "Again" else "First"
		end
	end
	local party = if #Players:GetPlayers() > 1 then "Group" else "Solo"
	Funnels.journey(player, "Joined", { "Device - " .. device, "Visit - " .. visit, "Party - " .. party })
	self._joined[player] = true
end

-- Every player here, `fn` called for each
local function everyone(fn)
	for _, player in Players:GetPlayers() do
		task.spawn(fn, player)
	end
end

-- `how`: Died or TankFell -- the fight's end, told first (Cutscene_FightEnd)
function FunnelService:_cutsceneOver(how: string)
	if OnboardingPhase.isCutscene() then
		-- The 60 seconds held (NPCService's FightWon): the knock-out after the win is no loss
		-- (the user, 12-10: what share survived the 60 seconds, what share died in them)
		if workspace:GetAttribute("FightWon") == true then
			how = "Survived"
		end
		everyone(function(player)
			Funnels.fightEnd(player, how)
			Funnels.journey(player, "CutsceneOver")
		end)
	end
end

function FunnelService:_death(player: Player, cause: string)
	Funnels.event(player, "Death", Funnels.seconds(player), {
		"Cause - " .. cause,
		"Phase - " .. Funnels.phase(player),
		"Where - " .. Funnels.where(player),
	})
end

--[=[
	The wake-up over for `player` (WakeDone, or WAKE_WAIT gone by): the
	tutorial's steps reached under it go out now, after the blinking -- the
	tutorial sets its first step as the wake-up starts, and a step out first
	would count the blinking as passed even for someone who quit during it --
	and the first step's time starts from here.
]=]
function FunnelService:_awake(player: Player)
	local state = self._steps[player]
	if not state or state.awake then
		return
	end
	state.awake = true
	state.since = os.clock()
	for _, id in state.pending do
		Funnels.journey(player, id)
	end
	table.clear(state.pending)
end

function FunnelService:_stepReached(player: Player, state, id: string)
	if state.awake then
		Funnels.journey(player, id)
		return
	end
	table.insert(state.pending, id)
	if not state.timer then
		state.timer = true
		task.delay(WAKE_WAIT, self._awake, self, player)
	end
end

-- The tutorial's steps as `player` goes through them: each a Journey step,
-- and the time spent on each (StepTime)
function FunnelService:_watchSteps(player: Player)
	local state = { current = nil, since = os.clock(), awake = false, pending = {}, timer = false }
	self._steps[player] = state
	local function changed()
		local step = player:GetAttribute(STEP_ATTRIBUTE)
		if type(step) ~= "string" then
			step = nil
		end
		local current = state.current
		if step == current then
			return
		end
		local now = os.clock()
		if current and state.awake and not OnboardingPhase.isCutscene() then
			Funnels.event(player, "StepTime", math.floor(now - state.since + 0.5), {
				"Step - " .. current,
				"Phase - " .. Funnels.phase(player),
			})
			-- And the playtime it was finished at (Cutscene_StepDone)
			Funnels.stepDone(player, current)
		end
		state.current, state.since = step, now
		if step then
			self:_stepReached(player, state, step)
		end
		if step == "Done" or (step == nil and current and LAST_STEPS[current]) then
			self:_stepReached(player, state, "Done")
			Funnels.tutorialOver = true
		end
	end
	player:GetAttributeChangedSignal(STEP_ATTRIBUTE):Connect(changed)
	changed()
end

function FunnelService:_watchPlayer(player: Player)
	Funnels.start(player)
	task.delay(JOIN_WAIT, function()
		if player:IsDescendantOf(Players) then
			self:_join(player, "Unknown")
		end
	end)

	local function watchCharacter(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid then
			return
		end
		humanoid.Died:Connect(function()
			self:_death(player, "Died")
			self:_cutsceneOver("Died")
		end)
	end
	player.CharacterAdded:Connect(watchCharacter)
	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end

	self:_watchSteps(player)
end

-- The day and the night as they come: the cutscene's fight, and from the
-- tutorial on, each night started and come through (Cutscene_Nights)
function FunnelService:_dayNight()
	local state = workspace:GetAttribute("DayNight")
	if OnboardingPhase.isCutscene() then
		if state == "Night" then
			-- The fight's clock, for how long it lasted (Funnels.fightSeconds)
			if not Funnels.fightStartedAt then
				Funnels.fightStartedAt = os.clock()
			end
			everyone(function(player)
				Funnels.journey(player, "FightStarted")
			end)
		end
		return
	end
	if state == "Night" then
		self._night += 1
		Funnels.nightCount = self._night
		local night = self._night
		everyone(function(player)
			Funnels.night(player, night, false)
		end)
	elseif state == "Day" and self._night > self._survived then
		self._survived = self._night
		local night = self._night
		everyone(function(player)
			Funnels.night(player, night, true)
		end)
	end
end

function FunnelService:_howLeft(player: Player): string
	if self._closing then
		return "ServerClosed"
	end
	local returning = GameplayService._returning
	if player:GetAttribute(LEAVING_ATTRIBUTE) or (type(returning) == "table" and returning[player]) then
		return "ToLobby"
	end
	return "Quit"
end

-- A client step, once the Journey's first one went out (or a while passed)
function FunnelService:_fromClient(player: Player, what: string, detail: any)
	if what == "Loaded" then
		self:_join(player, if type(detail) == "string" and DEVICES[detail] then detail else "Unknown")
		return
	end
	if what == "Button" then
		if type(detail) == "string" and CLIENT_BUTTONS[detail] then
			Funnels.button(player, detail)
		end
		return
	end
	waitFor(function()
		return self._joined[player]
	end, JOINED_WAIT)
	if what == "CinematicStarted" or what == "CinematicFinished" then
		if OnboardingPhase.isCutscene() then
			Funnels.journey(player, what)
		end
	elseif what == "WakeStarted" or what == "WakeDone" then
		if OnboardingPhase.isTutorial() then
			Funnels.journey(player, what)
			if what == "WakeDone" then
				self:_awake(player)
			end
		end
	end
end

function FunnelService:onInit() end

function FunnelService:onStart()
	-- Only where there is a cutscene or a tutorial: this place's names
	if OnboardingPhase.get() == nil then
		return
	end

	trackEvent:On(function(user, what, detail)
		local player = toPlayer(user)
		if not player or type(what) ~= "string" or not self:_spend(player) then
			return
		end
		self:_fromClient(player, what, detail)
	end)

	Players.PlayerAdded:Connect(function(player)
		self:_watchPlayer(player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(self._watchPlayer, self, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		Funnels.leave(player, self:_howLeft(player))
	end)
	game:BindToClose(function()
		self._closing = true
		for _, player in Players:GetPlayers() do
			Funnels.leave(player, "ServerClosed")
		end
	end)

	workspace:GetAttributeChangedSignal("DayNight"):Connect(function()
		self:_dayNight()
	end)

	-- Defences bought and put down -- not one lifted and put back
	if BarracksService.Placed then
		BarracksService.Placed:Connect(function(player, kind, moved)
			if moved or typeof(player) ~= "Instance" or not player:IsA("Player") then
				return
			end
			Funnels.event(player, "DefencePlaced", nil, {
				"Defence - " .. tostring(kind),
				"Phase - " .. Funnels.phase(player),
				"Where - " .. Funnels.where(player),
			})
		end)
	end

	-- The tank falling: a death for everyone, and in the cutscene its end
	task.spawn(function()
		local signal = waitFor(function()
			return PetrolService.TankDestroyed
		end, SYSTEM_WAIT)
		if not signal then
			warn("[Funnels] no TankDestroyed to listen to")
			return
		end
		signal:Connect(function()
			everyone(function(player)
				self:_death(player, "TankFell")
			end)
			self:_cutsceneOver("TankFell")
		end)
	end)

	-- The first zombie a player kills in the cutscene
	task.spawn(function()
		local npcSystem = waitFor(function()
			local system = NPCService:GetSystem()
			return system and system.EnemyDefeated and system
		end, SYSTEM_WAIT)
		if not npcSystem then
			warn("[Funnels] no NPC system to listen to -- no first kill")
			return
		end
		npcSystem.EnemyDefeated:Connect(function(_netId, info)
			local killerId = info and info.KillerId
			if type(killerId) ~= "number" or not OnboardingPhase.isCutscene() then
				return
			end
			local player = Players:GetPlayerByUserId(killerId)
			if player then
				Funnels.fightKills[player] = (Funnels.fightKills[player] or 0) + 1
				Funnels.journey(player, "FirstKill")
			end
		end)
	end)
end

return FunnelService
