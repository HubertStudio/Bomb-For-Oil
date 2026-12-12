--!nonstrict

--[=[
	The Cutscene place's analytics (the user, 12-09: "i need a strong
	analytics system inside it (Funnels) to know what players do during the
	game ... i want to know that this funnels are from cutscene"): Roblox's own
	(AnalyticsService), seen in the Creator Dashboard under Analytics.

	EVERY NAME STARTS WITH PREFIX -- "Cutscene_" -- so what the gameplay place
	sends later (its own prefix) never mixes with this.

	Two funnels, each run once per visit (one funnelSessionId a visit; the
	user, 12-11: "create the analitics for this with a new funnel, so you can
	remove the other funnels (all except the cutscene_minutes)"):
	  Cutscene_Minutes   how long they stay -- Joined, then Minute 1 to
	                     Minute 25, each as that minute comes round since they
	                     joined this server (minute)
	  Cutscene_Journey3  where a player gets to: joined, the cinematic, the
	                     fight, the cutscene over, the blinking (waking up),
	                     then the tutorial's steps as they come now -- the oil
	                     connected, the night, the oil sold after it, free
	                     play, the wall -- and the tutorial done
	Cutscene_Journey, Cutscene_Journey2, Cutscene_Tutorial and Cutscene_Nights
	are sent no more: their history stays on the dashboard.
	And custom events (EVENTS), each sliced by up to 3 fields:
	  Cutscene_Button, Cutscene_TycoonUpgrade, Cutscene_DefenceUpgrade,
	  Cutscene_DefencePlaced, Cutscene_Death, Cutscene_Leave, Cutscene_StepTime

	Every funnel step goes out once a visit (Roblox ignores repeats, but they
	still count against its rate limit). Server only. Nothing reaches the
	dashboard from Studio: tick FunnelDebug on the workspace to see each one
	printed to the Output instead.

	Fed by FunnelService (what it watches), by the client through it (what
	only the client knows: FunnelController), and by a line here and there:
	GameplayService's buttons, TycoonService's upgrades, BarracksService's
	defence upgrades.

	  Funnels.start(player)
	  Funnels.journey(player, id)              -- a Cutscene_Journey3 step, by its id
	  Funnels.night(player, n, survived)       -- nothing now: Cutscene_Nights retired
	  Funnels.button(user, name)
	  Funnels.tycoonUpgrade(user, id)
	  Funnels.defenceUpgrade(user, kind, level)
	  Funnels.event(player, name, value, fields)
	  Funnels.phase(player) / Funnels.where(player)
	  Funnels.leave(player, how)
]=]

local AnalyticsService = game:GetService("AnalyticsService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local OnboardingPhase = shared("OnboardingPhase")
local toPlayer = shared("toPlayer")

assert(RunService:IsServer(), "Funnels is server-only")

-- This place's: on every funnel and event name
local PREFIX = "Cutscene_"

-- On the workspace: print every event to the Output (Studio sends nothing)
local DEBUG_ATTRIBUTE = "FunnelDebug"

-- Cutscene_Journey3, in order (the user, 12-11): { id, the name the
-- dashboard shows -- no comma or quote in it: Roblox refuses those }. The
-- numbers are the steps': never reorder, only add at the end, or the
-- dashboard's history stops lining up. The tutorial's are its step Ids
-- (TutorialConfig), in the order they come now: the oil connected, the
-- night, the oil sold after it. A step's row counts those shown it, so the
-- drop to the next row is the players lost in it. Steps the tutorial always
-- passes by (EquipBomb, CallDay) have no row; one it passes by now and then
-- (FindOil, GoToBase) reads as passed when it is, as Roblox fills in a step
-- not sent. The second pocket's detour and the pipes after the tutorial,
-- that not everyone goes to, have none either: a row for them would read as
-- players lost, and coming out of order they would fill in whole rows.
-- Roblox allows 10 funnels a game: this and Cutscene_Minutes are this
-- place's.
local JOURNEY3 = PREFIX .. "Journey3"
local JOURNEY3_STEPS = {
	{ "Joined", "Joined" },
	{ "CinematicStarted", "Cinematic started" },
	{ "CinematicFinished", "Cinematic finished" },
	{ "FightStarted", "Fight started" },
	{ "FirstKill", "First zombie killed" },
	{ "CutsceneOver", "Cutscene finished" },
	{ "WakeStarted", "Blinking (waking up)" },
	{ "WakeDone", "Woke up - has control" },
	{ "ThrowBomb", "A: throw the bomb" },
	{ "FindOil", "A: keep digging - if needed" },
	{ "ConnectHose", "A: click the oil" },
	{ "MissionA", "A done - oil connected" },
	{ "StartNight", "B: start the night" },
	{ "EquipGun", "B: equip the gun" },
	{ "ClearWave1", "B: clear wave 1" },
	{ "UpgradeGun", "B: upgrade the gun" },
	{ "ReachWave3", "B: reach wave 5" },
	{ "ClearWave3", "B: clear the last wave" },
	{ "MissionB", "B done - day came" },
	{ "GoToBase", "Sell: back to base - if needed" },
	{ "FillBarrel", "Sell: fill a barrel" },
	{ "SellBarrel", "Sell: sell at the train" },
	{ "FreePlay", "Free play" },
	{ "UpgradeGrid", "C: upgrade the grid" },
	{ "UnlockFence", "C: unlock the fence" },
	{ "BuildRow", "C: build a row" },
	{ "Done", "Tutorial done" },
}
local JOURNEY3_INDEX = {}
for index, step in JOURNEY3_STEPS do
	JOURNEY3_INDEX[step[1]] = index
end

-- Cutscene_Minutes (the user, 12-10: "a funnel for each minute for the first
-- 25 minutes of the game. i want to see how many players got to the next
-- minute"): step 1 Joined, then step n + 1 "Minute n" once they have been on
-- this server n minutes -- up to MAX_MINUTES. Time on this server only: one
-- sent to the Lobby stops here, playing on or not.
local MINUTES = PREFIX .. "Minutes"
local MAX_MINUTES = 25

-- The custom events' names, all of them (100 at most in the whole game)
local EVENTS = {
	Button = PREFIX .. "Button",
	TycoonUpgrade = PREFIX .. "TycoonUpgrade",
	DefenceUpgrade = PREFIX .. "DefenceUpgrade",
	DefencePlaced = PREFIX .. "DefencePlaced",
	Death = PREFIX .. "Death",
	Leave = PREFIX .. "Leave",
	StepTime = PREFIX .. "StepTime",
	-- A tutorial step finished: the seconds played so far (stepDone)
	StepDone = PREFIX .. "StepDone",
	-- The cutscene's fight (the user, 12-10: "tell me what is the problem
	-- there, why i loose so many players there"): how it ended for one who saw
	-- it through -- its seconds, how, their kills, their device (fightEnd) --
	-- and for one who quit in it, its seconds then, their kills, their health
	-- (leave)
	FightEnd = PREFIX .. "FightEnd",
	FightQuit = PREFIX .. "FightQuit",
}

local FIELD_KEYS = {
	Enum.AnalyticsCustomFieldKeys.CustomField01.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField02.Name,
	Enum.AnalyticsCustomFieldKeys.CustomField03.Name,
}

local Funnels = {
	PREFIX = PREFIX,
	MAX_MINUTES = MAX_MINUTES,
	-- Set by FunnelService: the tutorial's last step is over (its player's)
	tutorialOver = false,
	-- Set by FunnelService: the night the run is on, counted from the
	-- tutorial's start (0 before its first)
	nightCount = 0,
	-- Set by FunnelService: when the cutscene's fight started (os.clock), and
	-- each player's kills in it
	fightStartedAt = nil :: number?,
	fightKills = setmetatable({}, { __mode = "k" }) :: { [Player]: number },
}

-- [Player] = this visit's: { session, joinedAt, logged = { [key] = true },
-- reached = the furthest Cutscene_Journey3 step, left = true once Leave went out }
local visits = setmetatable({}, { __mode = "k" })

local function debugOn(): boolean
	return workspace:GetAttribute(DEBUG_ATTRIBUTE) == true
end

local function asPlayer(user): Player?
	local ok, player = pcall(toPlayer, user)
	if ok and typeof(player) == "Instance" and player:IsA("Player") then
		return player
	end
	return nil
end

-- { "Key - Value", ... } as Roblox's custom fields (the first 3)
local function customFields(fields: { string }?)
	if not fields or #fields == 0 then
		return nil
	end
	local out = {}
	for i = 1, math.min(#fields, #FIELD_KEYS) do
		out[FIELD_KEYS[i]] = fields[i]
	end
	return out
end

local function visitOf(player: Player)
	local visit = visits[player]
	if not visit then
		visit = {
			session = HttpService:GenerateGUID(false),
			joinedAt = os.clock(),
			logged = {},
			reached = 0,
			left = false,
		}
		visits[player] = visit
	end
	return visit
end

local function funnelStep(player: Player, funnel: string, step: number, name: string, fields: { string }?)
	local visit = visitOf(player)
	if debugOn() then
		print(("[Funnels] %s %s step %d '%s' %s"):format(player.Name, funnel, step, name, table.concat(fields or {}, " | ")))
	end
	local ok, problem = pcall(
		AnalyticsService.LogFunnelStepEvent,
		AnalyticsService,
		player,
		funnel,
		visit.session,
		step,
		name,
		customFields(fields)
	)
	if not ok then
		warn("[Funnels] " .. funnel .. " step not logged: " .. tostring(problem))
	end
end

--[=[
	Cutscene_Minutes' step for minute `n` of `player`'s visit -- 0, Joined,
	with Joined's split (device, visit, party) -- once a visit. Joined goes
	first, should a minute somehow come before it.
]=]
function Funnels.minute(user, n: number)
	local player = asPlayer(user)
	if not player or n < 0 or n > MAX_MINUTES then
		return
	end
	local visit = visitOf(player)
	if visit.left then
		return
	end
	if n > 0 and not visit.logged.M0 then
		Funnels.minute(player, 0)
	end
	local key = "M" .. n
	if visit.logged[key] then
		return
	end
	visit.logged[key] = true
	if n == 0 then
		funnelStep(player, MINUTES, 1, "Joined", visit.joinFields)
	else
		funnelStep(player, MINUTES, n + 1, ("Minute %d"):format(n))
	end
end

-- A visit starting: its own session for every funnel, and its minutes
-- counted from now (Cutscene_Minutes) while they stay
function Funnels.start(player: Player)
	local visit = visitOf(player)
	if visit.minutesCounted then
		return
	end
	visit.minutesCounted = true
	task.spawn(function()
		for n = 1, MAX_MINUTES do
			local due = visit.joinedAt + n * 60
			while os.clock() < due do
				task.wait(due - os.clock())
			end
			if not player:IsDescendantOf(game:GetService("Players")) or visit.left then
				return
			end
			Funnels.minute(player, n)
		end
	end)
end

-- Seconds since `player` joined
function Funnels.seconds(player: Player): number
	return math.floor(os.clock() - visitOf(player).joinedAt + 0.5)
end

-- Whether the Cutscene_Journey3 step `id` went out already for `player`
function Funnels.reached(player: Player, id: string): boolean
	return visitOf(player).logged["J" .. id] == true
end

--[=[
	The Cutscene_Journey3 step `id` for `player`, once a visit -- nothing for
	an id it has no step for. `fields` only mean something on the first step,
	Joined: the dashboard splits the funnel by them, and Cutscene_Minutes too.
]=]
function Funnels.journey(user, id: string, fields: { string }?)
	local player = asPlayer(user)
	if not player then
		return
	end
	local visit = visitOf(player)
	if visit.left then
		return
	end
	-- Joined's split, kept for the funnels' first steps
	if id == "Joined" and fields then
		visit.joinFields = fields
	end
	-- And Cutscene_Minutes' first step, split the same way
	if id == "Joined" then
		Funnels.minute(player, 0)
	end
	local index = JOURNEY3_INDEX[id]
	local key = "J" .. id
	if index and not visit.logged[key] then
		visit.logged[key] = true
		if index > visit.reached then
			visit.reached = index
		end
		funnelStep(player, JOURNEY3, index, JOURNEY3_STEPS[index][2], if index == 1 then visit.joinFields else nil)
	end
end

-- Night `n` started, or survived: nothing now -- Cutscene_Nights is sent no
-- more (the user, 12-11: "remove the other funnels (all except the
-- cutscene_minutes)"). Kept for FunnelService, which still calls it.
function Funnels.night(_user, _n: number, _survived: boolean)
	return
end

-- Which part of the place `player` is in: Cutscene, Tutorial or FreePlay
function Funnels.phase(player: Player): string
	if OnboardingPhase.isCutscene() then
		return "Cutscene"
	end
	if Funnels.tutorialOver or Funnels.reached(player, "Done") then
		return "FreePlay"
	end
	return "Tutorial"
end

-- A number of seconds as a span to slice by: "0-15s" .. "120s+"
local SPANS = { 15, 30, 45, 60, 90, 120 }
local function span(seconds: number): string
	local from = 0
	for _, to in SPANS do
		if seconds < to then
			return ("%d-%ds"):format(from, to)
		end
		from = to
	end
	return ("%ds+"):format(from)
end

-- A count to slice by: 0, 1-4, 5-9, 10-19, 20+
local function countBand(n: number): string
	if n <= 0 then
		return "0"
	elseif n < 5 then
		return "1-4"
	elseif n < 10 then
		return "5-9"
	elseif n < 20 then
		return "10-19"
	end
	return "20+"
end

-- Seconds into the cutscene's fight, nil before it
function Funnels.fightSeconds(): number?
	local at = Funnels.fightStartedAt
	return if at then math.floor(os.clock() - at + 0.5) else nil
end

-- `player`'s device as Joined has it: "Device - Mobile"...
function Funnels.device(player: Player): string
	local visit = visits[player]
	local fields = visit and visit.joinFields
	return fields and fields[1] or "Device - Unknown"
end

-- Where in it: the tutorial step they are on, else the night or day it is --
-- in the cutscene, how far into its fight
function Funnels.where(player: Player): string
	if OnboardingPhase.isCutscene() then
		local seconds = Funnels.fightSeconds()
		return if seconds then "Fight " .. span(seconds) else "Cutscene"
	end
	local step = player:GetAttribute("TutorialStep")
	if type(step) == "string" then
		return "Step " .. step
	end
	local night = Funnels.nightCount
	local state = workspace:GetAttribute("DayNight")
	if state == "Night" then
		return ("Night %d"):format(night)
	end
	return ("Day %d"):format(night + 1)
end

--[=[
	The custom event EVENTS[`name`]: `value` its number (nil counts it once),
	`fields` up to 3 "Key - Value" strings to slice it by.
]=]
function Funnels.event(user, name: string, value: number?, fields: { string }?)
	local player = asPlayer(user)
	local eventName = EVENTS[name]
	if not player or not eventName then
		return
	end
	if debugOn() then
		print(("[Funnels] %s %s %s %s"):format(player.Name, eventName, tostring(value), table.concat(fields or {}, " | ")))
	end
	local ok, problem = pcall(AnalyticsService.LogCustomEvent, AnalyticsService, player, eventName, value or 1, customFields(fields))
	if not ok then
		warn("[Funnels] " .. eventName .. " not logged: " .. tostring(problem))
	end
end

--[=[
	The tutorial step `id` finished by `player`, once a visit: Cutscene_StepDone,
	its value the seconds played since they joined -- its Average value on the
	dashboard, broken down by Step, the time players take to get that far (the
	user, 12-10: "the average playtime when players finished each tutorial
	step"). The step named as in Cutscene_Journey3, its number first so they
	sort in order; then Joined's device and visit, to compare by.
]=]
function Funnels.stepDone(user, id: string)
	local player = asPlayer(user)
	if not player or type(id) ~= "string" then
		return
	end
	local visit = visitOf(player)
	local key = "D" .. id
	if visit.left or visit.logged[key] then
		return
	end
	visit.logged[key] = true
	local index = JOURNEY3_INDEX[id]
	local step = if index then ("%02d %s"):format(index, JOURNEY3_STEPS[index][2]) else id
	local joined = visit.joinFields or {}
	Funnels.event(player, "StepDone", Funnels.seconds(player), {
		"Step - " .. step,
		joined[1] or "Device - Unknown",
		joined[2] or "Visit - Unknown",
	})
end

--[=[
	The cutscene's fight over for `player`, seen through -- `how`: Survived (the 60 s held), Died or
	TankFell -- once: Cutscene_FightEnd, its value the fight's seconds.
]=]
function Funnels.fightEnd(user, how: string)
	local player = asPlayer(user)
	local seconds = Funnels.fightSeconds()
	if not player or not seconds then
		return
	end
	local visit = visitOf(player)
	if visit.left or visit.logged.FightEnd then
		return
	end
	visit.logged.FightEnd = true
	Funnels.event(player, "FightEnd", seconds, {
		"End - " .. how,
		"Kills - " .. countBand(Funnels.fightKills[player] or 0),
		Funnels.device(player),
	})
end

-- One of the HUD's buttons pressed (and done): StartNight, StartDay,
-- CancelDay, SkipWave, ToBase, Grid2D -- and AutoDay, START DAY pressed
-- for the player by the tutorial (wave 3 down, 20 s gone)
function Funnels.button(user, button: string)
	local player = asPlayer(user)
	if not player then
		return
	end
	Funnels.event(player, "Button", nil, {
		"Button - " .. button,
		"Phase - " .. Funnels.phase(player),
		"Where - " .. Funnels.where(player),
	})
end

-- [upgrade id] = times bought this server, for each purchase's number
local bought = {}

-- A tycoon pad's upgrade bought (TycoonService): `id` as SwitchConfig has
-- it -- UpgradeDrill1, UpgradeBarracks, UpgradeFence...
function Funnels.tycoonUpgrade(user, id: string)
	local player = asPlayer(user)
	if not player or type(id) ~= "string" then
		return
	end
	bought[id] = (bought[id] or 0) + 1
	local name = id:gsub("^Upgrade", "")
	Funnels.event(player, "TycoonUpgrade", bought[id], {
		"Upgrade - " .. name,
		("Buy - %d"):format(bought[id]),
		"Phase - " .. Funnels.phase(player),
	})
end

-- A defence on the grid upgraded (BarracksService): its kind, its new level
function Funnels.defenceUpgrade(user, kind: string, level: number?)
	local player = asPlayer(user)
	if not player then
		return
	end
	Funnels.event(player, "DefenceUpgrade", level, {
		"Defence - " .. tostring(kind),
		"Level - " .. tostring(level or "?"),
		"Phase - " .. Funnels.phase(player),
	})
end

-- The Cutscene_Journey3 step's name `player` got furthest to
function Funnels.stage(player: Player): string
	local reached = visitOf(player).reached
	return if reached > 0 then JOURNEY3_STEPS[reached][2] else "Not loaded"
end

--[=[
	`player` leaving -- `how`: Quit, ToLobby or ServerClosed -- with how long
	they played and the furthest they got. Once.
]=]
function Funnels.leave(player: Player, how: string)
	local visit = visits[player]
	if not visit or visit.left then
		return
	end
	local stage = Funnels.stage(player)
	local seconds = Funnels.seconds(player)
	local where = Funnels.where(player)
	-- Quit in the cutscene's fight, before it was over for them: how far in,
	-- how many they had killed, how much health they had left
	local fight = Funnels.fightSeconds()
	if fight and OnboardingPhase.isCutscene() and not visit.logged.FightEnd and how == "Quit" then
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local health = if humanoid and humanoid.MaxHealth > 0 then humanoid.Health / humanoid.MaxHealth else 0
		local band = if health >= 0.75 then "75-100%" elseif health >= 0.5 then "50-75%" elseif health >= 0.25 then "25-50%" else "0-25%"
		Funnels.event(player, "FightQuit", fight, {
			"Kills - " .. countBand(Funnels.fightKills[player] or 0),
			"Health - " .. band,
			Funnels.device(player),
		})
	end
	Funnels.event(player, "Leave", seconds, {
		"Stage - " .. stage,
		"How - " .. how,
		"Where - " .. where,
	})
	visit.left = true
end

return Funnels
