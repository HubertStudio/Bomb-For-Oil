--!nonstrict

--[=[
	The tutorial: a new player's first run, played for real and guided step by
	step (TutorialConfig.Steps).

	THREE STEPS, each with a mission (the user, 12-10: "It will work in 3
	steps, Step A,B and C, each one has a mission that the player has to
	complete"):

	  A  the oil: a bomb, the pocket found and connected -- guided a step at
	     a time, the HUD put away, every button held. They wake with the
	     bomb in hand (equipBomb), and the first bomb down the mine opens the
	     oil (_openOilAt). Connected, A is over and the night is next (the
	     user, 12-11: "remove the sell oil phase after the connect oil
	     pocket, start directly the night"), the whole HUD back, every button
	     let go (FullHud). Its old mission, a second pocket connected
	     (SecondPocket, MorePipes, BackToOil), is gone to only from free
	     play: one more pipe free to tutorial players all along
	     (FREE_PIPE_ATTRIBUTE), shown them after the tutorial when wanted
	     (UpgradePipes).
	  B  the night: Start Night, the gun, then the mission, wave 5 reached
	     and cleared. Waves of 3, 5, 7, 10 and 10 (TutorialConfig.Waves);
	     wave 1 pays Gun Tier 2 in bones, bought on the NEXT GUN card once it
	     is cleared (UpgradeGun), the next wave held till then. SKIP WAVE
	     only through waves 1 to 4, AUTO-SKIP not at all. The night is those
	     5 waves (NPCService:SetNextNightWaves): wave 5 is its last, with no
	     skip, and Day comes by itself once it is all down -- B done then.
	     Started in the middle of A -- START NIGHT is held through A, so only
	     should that change -- B goes first (jump), and A comes back after it.
	  the sale, once the night is over: back to base, a barrel filled at the
	     tank and sold at the train, the arrows on each (the user, 12-11:
	     "teach him directly with the arrows how to sell it after the
	     night"), START NIGHT and the stacker held till it is sold
	     (SELL_HOLDS). Passed by should they have sold a barrel already.
	  free play, the run the player's own -- with a goal on the panel, the
	     money for C: the grid's first upgrade, the fence's unlock and a full
	     row of fences ("Earn $240 by selling oil", "$80 / $240"; the user,
	     12-10: half the players left here with nothing on screen to do).
	     Arrows to the tank, or with a barrel in hand the train, should they
	     have no barrel 10 s in (TutorialConfig's Barrel and TargetAfter).
	  C  on the barracks map: the grid upgraded, the fence unlocked, and the
	     mission, a full row of the grid built with fences. Then Done: the
	     Tickets (MarkDone), and the tutorial over.

	A mission's count goes out as TutorialProgress on the Player (Oil
	pockets 1 / 2, Wave 2 / 3, Killed 8 / 20, Fences 5 / 14), the panel's line
	under its words (TutorialController).

	Dying, or the tank falling, marks the tutorial done -- TutorialDone and
	its Tickets -- and sends the player to the Lobby (GameplayService), whose
	rooms all go to the game. Roblox's Reset stays held all the way through.

	Only in the Tutorial place, in the Cutscene place once its cutscene is over
	(OnboardingPhase), or in Studio with a TestTutorial attribute ticked on the
	workspace.

	IN THE CUTSCENE PLACE the tutorial follows the cutscene on the same server
	(CutsceneService). Through the cutscene the locks are on and every pad is
	off the map, as at the tutorial's start -- nothing of the day's game is
	the cutscene's -- but nothing else of it runs: no waves of its own, no
	steps. As the cutscene hands over, the world put back as a new run's,
	Activate takes the player through it from the first step -- their save's
	TutorialDone set already, with CutsceneDone, in the one save as the
	cutscene ended (CutsceneService; the user, 12-09: "make sure that the
	player has both cutscene and tutorial entries checked at the same
	time"), its tickets still given as it ends (OweReward, MarkDone).
]=]

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")

local Data = shared("Data")
local Net = shared("Net")
local toPlayer = shared("toPlayer")
local Onboarding = shared("Onboarding")
local TutorialConfig = shared("TutorialConfig")
local GunTierConfig = shared("GunTierConfig")
local MiningService = shared("MiningService")
local PetrolService = shared("PetrolService")
local BarrelService = shared("BarrelService")
local BarracksService = shared("BarracksService")
local NPCService = shared("NPCService")
local BonesService = shared("BonesService")
local RewardsService = shared("RewardsService")
local DollarsService = shared("DollarsService")
local ClassService = shared("ClassService")
local FenceConfig = shared("FenceConfig")
local BarrackConfig = shared("BarrackConfig")
local PipesConfig = shared("PipesConfig")
local PlacementGrid = shared("PlacementGrid")

local OnboardingPhase = shared("OnboardingPhase")

local ACTIVE = (Onboarding.TUTORIAL ~= 0 and game.PlaceId == Onboarding.TUTORIAL)
	or OnboardingPhase.get() ~= nil
	or (RunService:IsStudio() and workspace:GetAttribute("TestTutorial") == true)

-- Whether the tutorial waits for the cutscene to be over first (Activate)
local function waitsForCutscene(): boolean
	return OnboardingPhase.isCutscene()
end

-- On the Player: the Id of the step they are on, nil once it is over
local STEP_ATTRIBUTE = "TutorialStep"
-- On the player: the step whose goal was just met, "<Id>#<count>#<dollars
-- made>", set just before the step after it (_tellWin) -- a small win on
-- their panel (TutorialController)
local WIN_ATTRIBUTE = "TutorialWin"
-- On the workspace: where the tutorial's pocket is, for the client's path
local POCKET_ATTRIBUTE = "TutorialPocket"
-- The step after the tutorial: the barracks' next level, once it can be
-- bought (TutorialConfig's After; _watchGridUpgrade)
local GRID_STEP = "UpgradeGrid"
-- The steps after the tutorial for one more pipe, once the one there is
-- turns out to be on oil already (_watchPipes): the way to the hose
-- machine's board from wherever the player is (the user, 12-09: "remove the
-- go base step, just show him directly the arrows"), and back to the oil
-- with the new one
local UPGRADE_PIPES_STEP = "UpgradePipes"
local CONNECT_PIPE_STEP = "ConnectPipe"
-- On the player while the way back is up: the pocket they held on, by its
-- name, for the path to go to (TutorialController)
local PIPE_POCKET_ATTRIBUTE = "TutorialPipePocket"
-- On the player while the way to one more pipe is up: the first is theirs
-- for nothing then (PetrolService's _pipePrice, TycoonController's
-- _priceOf; the user, 12-09: "you should make the first update of the hoses
-- when showing it to you, free")
local FREE_PIPE_ATTRIBUTE = "TutorialFreePipe"
-- Seconds the way back to the oil stays up with the new pipe not put on
-- yet; and every how many seconds the pipes are looked at again, for one
-- come free
local CONNECT_WAIT = 90
local PIPES_CHECK = 0.5
-- The steps after the tutorial, one on the screen at a time (_wantAfter):
-- of those wanted, the first here, the rest waiting their turn (the user,
-- 12-09: "this should not interact at the same time with upgrading
-- barracks tutorial thing (the grid enlargement update)"). The pipes
-- first: the player's own try at the oil asks for them, there and then.
local AFTER_ORDER = { "Pipes", "Grid" }

local BUTTON_TAG = "TycoonButton"
local POCKET_TAG = "TutorialPocket"
local SPAWN_TAG = "TutorialZombieSpawn"

-- What is held back, each by a TutorialLock<name> attribute: the buttons till
-- the steps reach them, and Roblox's Reset (tutorialReset), taking the hose
-- off (PetrolService, MiningController), the barracks' defence map
-- (BarracksController, BarracksViewController) and putting barrels on the
-- stacker (BarrelService, StackerController) all the way through, as no
-- step lets go of those -- the map only once the tutorial is finished (the
-- user, 11-22)
-- AUTO-SKIP's switch too (DayNightController), hidden while held
local LOCKS = { "Night", "Skip", "Reset", "Hose", "Map", "Stack", "AutoSkip" }

-- Every how many seconds it is all looked at again anyway: for what changes
-- with nothing to say so, like how long the bones have been waited on
local CHECK_INTERVAL = 1

-- Seconds the bones step waits on bones still lying about before it hands
-- over what is short anyway: none of them ever goes (RewardsService:KeepDrops),
-- and one may lie where it cannot be got at
local BONES_WAIT = 45

-- What each fence costs: its first level's price, the only one the
-- tutorial's fences come at -- and what unlocking it costs, the barracks'
-- price for it, as its upgrade panel charges (defenceLevelPrice)
local FENCE_PRICE = FenceConfig.Capacity[1].price
local UNLOCK_PRICE = shared("defenceLevelPrice").of("Fence", FenceConfig, 1) or FENCE_PRICE

-- Seconds the oil-again step waits on an empty tank, with nothing in hand to
-- sell, before it hands over what the fence still needs:
-- the pocket run dry, and no oil left to earn it with
local DRY_WAIT = 20

-- Seconds the hands stay empty before there is taken to be nothing to drop:
-- longer than a rebuy takes to fill them after a placing
local DROP_SETTLE = 1

-- The client saying the step's words are all out (TutorialController), and
-- how long a step waits for that before it starts anyway: long enough for the
-- spawn intro the first step's words wait behind, and any slow typing
local stepRead = Net.Server("Tutorial"):Event("StepRead")
local READ_TIMEOUT = 45

-- The client saying a SlowMotion step is being shown, or no longer is
-- (TutorialController), and how fast the world runs meanwhile, on the
-- workspace: what everything slowed goes by (worldClock)
local slowMotion = Net.Server("Tutorial"):Event("SlowMotion")
-- The client saying where the first fences are to go (tutorialBuildSpot): a
-- line of squares on one Placeble surface, the first fence's first and the
-- wall on along the rest, as (surface, { x1, z1, x2, z2, ... })
local buildLine = Net.Server("Tutorial"):Event("BuildLine")
-- The steps that build on that line: through them, nowhere else (_mayPlace)
local BUILD_STEPS = { PlaceDefence = true, BuildWall = true }
local TIME_SCALE_ATTRIBUTE = "TimeScale"
local TIME_SCALE_SNAP_ATTRIBUTE = "TimeScaleSnap"

-- What Gun Tier 2 costs: the bones the tutorial makes sure of
local BONES_GOAL = GunTierConfig.Capacity[1].price
-- What every tutorial zombie drops: enough that the first wave alone pays
local BONES_EACH = math.ceil(BONES_GOAL / math.max(#TutorialConfig.Waves[1], 1))

local function nightState(): string?
	-- Where the sky is going, while it fades
	local state = workspace:GetAttribute("DayNight")
	if state == "Transitioning" then
		return workspace:GetAttribute("DayNightNext")
	end
	return state
end

local function bones(player: Player): number
	return tonumber(player:GetAttribute("Bones")) or 0
end

-- A barrel in `run`'s player's hands
local function carrying(run): boolean
	return run.player:GetAttribute("Barrel") == true
end

-- Up at the base, out of the mine (TutorialConfig.BaseAbove)
local function atBase(run): boolean
	local character = run.player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root ~= nil and root.Position.Y >= TutorialConfig.BaseAbove
end

-- The wave on the field (NPCService), 0 before the first
local function wave(): number
	return tonumber(workspace:GetAttribute("Wave")) or 0
end

-- How many zombies are still to kill, out or still to come (NPCService); nil
-- with no wave on
local function zombiesLeft(): number?
	return tonumber(workspace:GetAttribute("ZombiesLeft"))
end

-- The night down to its last zombie, or none, past the skip -- or over
local function lastOneLeft(): boolean
	local left = zombiesLeft()
	return nightState() == "Day" or (wave() >= 2 and left ~= nil and left <= 1)
end

local function gunTier(player: Player): number
	return tonumber(player:GetAttribute("GunTier")) or GunTierConfig.Init
end

local function isBomb(tool: Tool): boolean
	return tool:GetAttribute("IsBomb") == true
end

-- One of the player's guns: one GunsService handed out, or the Tesla gun
local function isGun(tool: Tool): boolean
	return tool:GetAttribute("IsEquippedGun") == true or tool.Name == "TeslaGun"
end

-- Whether `player` has in hand a tool `isIt` says yes to
local function holding(player: Player, isIt: (Tool) -> boolean): boolean
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	return tool ~= nil and isIt(tool)
end

-- Seconds EquipGun waits for the gun to be drawn before drawing it for them
-- (the user, 12-10: "if he doesnt press the button to equip, equip it
-- automatically after 10 seconds")
local GUN_AUTO_EQUIP = 10

-- Seconds BuildRow waits after the first fence is down before it is done
-- anyway, the row full or not
local ROW_GIVE_UP = 10

-- The gun drawn for the player once GUN_AUTO_EQUIP seconds of EquipGun have
-- gone by without it -- their own gun first, else the Tesla. With no gun in
-- the backpack at all, the step goes on without one (run.noGun): never
-- stuck on a gun that is not there.
local function autoEquipGun(run)
	local player = run.player
	if holding(player, isGun) or os.clock() - (run.startedAt or os.clock()) < GUN_AUTO_EQUIP then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	local best = nil
	for _, tool in if backpack then backpack:GetChildren() else {} do
		if tool:IsA("Tool") and isGun(tool) and (best == nil or tool:GetAttribute("IsEquippedGun") == true) then
			best = tool
		end
	end
	if best then
		humanoid:EquipTool(best)
	else
		run.noGun = true
	end
end

-- The bomb put in the player's hand as the first step gets under way, its
-- words out -- they wake up to it, "Equip your bomb" passed by unseen (the
-- user, 12-11: players were leaving on that step). Once: put away after
-- that, it is theirs to take out again.
--
-- Only a bomb that has been in the backpack BOMB_SETTLE seconds: the bomb's
-- own script (its _code) waits on its animations and the character before it
-- listens for being taken out, and one put in the hand the moment it was
-- given -- the new character's, as the tutorial starts -- missed it: held,
-- but no throw on a click and no THROW button (the user, 12-11: "now i dont
-- have the bomb"). Checked again every CHECK_INTERVAL meanwhile.
local BOMB_SETTLE = 1.5
local bombSeenAt = setmetatable({}, { __mode = "k" })
local function equipBomb(run)
	if run.bombDrawn or run.blasted then
		return
	end
	local player = run.player
	if holding(player, isBomb) then
		run.bombDrawn = true
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not humanoid or humanoid.Health <= 0 or not backpack then
		return
	end
	for _, tool in backpack:GetChildren() do
		if tool:IsA("Tool") and isBomb(tool) then
			local seenAt = bombSeenAt[tool]
			if not seenAt then
				bombSeenAt[tool] = os.clock()
				return
			end
			if os.clock() - seenAt < BOMB_SETTLE then
				return
			end
			humanoid:EquipTool(tool)
			run.bombDrawn = true
			return
		end
	end
end

-- Whether a blast at `position` went off in the mine: inside the pit's
-- footprint (ReplicatedStorage.MineState, as MiningService publishes it) and
-- no higher than its top, give or take MINE_TOP_SLACK -- not on the ground
-- round it
local MINE_TOP_SLACK = 1.5
local function inMine(position: Vector3): boolean
	local state = game:GetService("ReplicatedStorage"):FindFirstChild("MineState")
	local top = state and state:GetAttribute("TopStartPos")
	local sizeX = state and tonumber(state:GetAttribute("SizeX"))
	local sizeZ = state and tonumber(state:GetAttribute("SizeZ"))
	if typeof(top) ~= "Vector3" or not sizeX or not sizeZ then
		return false
	end
	return math.abs(position.X - top.X) <= sizeX / 2
		and math.abs(position.Z - top.Z) <= sizeZ / 2
		and position.Y <= top.Y + MINE_TOP_SLACK
end

-- How far above the bottom of its crater the moved pocket's middle sits
-- (_openOilAt), in studs: low in the hole, resting on its floor
local OPEN_OIL_LIFT = 1.5

-- Short of the bones for the gun with none left lying about -- spent on
-- another perk -- or once the step has been under way BONES_WAIT seconds,
-- the difference is handed over: the tutorial never leaves them stuck on a
-- step they cannot finish
local function topUpBones(run)
	local player = run.player
	local short = BONES_GOAL - bones(player)
	local waited = os.clock() - (run.startedAt or os.clock())
	if short > 0 and (RewardsService:GetDropCount() == 0 or waited >= BONES_WAIT) then
		BonesService:AddBones(player, short)
	end
end

--[=[
	The line the client picked for the first fences (BuildLine) -- on
	`surface`, the squares `flat` lists -- as { surface, cells = { { x, z } } };
	nil for anything else than a line of squares on a Placeble surface, each
	next to the one before, no longer than TutorialConfig.WallFences.
]=]
local function readLine(surface: any, flat: any)
	if
		typeof(surface) ~= "Instance"
		or not surface:IsDescendantOf(workspace)
		or not CollectionService:HasTag(surface, PlacementGrid.TAG)
		or type(flat) ~= "table"
	then
		return nil
	end
	local count = math.floor(#flat / 2)
	if count < 1 or count > TutorialConfig.WallFences or #flat ~= count * 2 then
		return nil
	end
	local frame, size = PlacementGrid.getSurfaceFrame(surface)
	if not frame then
		return nil
	end

	local cells = {}
	for index = 1, count do
		local x, z = flat[index * 2 - 1], flat[index * 2]
		if type(x) ~= "number" or type(z) ~= "number" or x ~= math.floor(x) or z ~= math.floor(z) then
			return nil
		end
		if not PlacementGrid.toWorld(frame, size, x, z, 1, 1) then
			return nil
		end
		local before = cells[index - 1]
		if before and math.abs(x - before.x) + math.abs(z - before.z) ~= 1 then
			return nil
		end
		table.insert(cells, { x = x, z = z })
	end
	return { surface = surface, cells = cells }
end

-- How many fences the wall takes: as many as the line the client picked for
-- it has squares (BuildLine), or TutorialConfig.WallFences till it has said
local function wallSize(run): number
	return if run.buildLine then #run.buildLine.cells else TutorialConfig.WallFences
end

-- Whether every square of the line has a fence on it
local function lineBuilt(run): boolean
	local line = run.buildLine
	for _, cell in line.cells do
		if not BarracksService:IsBuiltOn(line.surface, cell.x, cell.z) then
			return false
		end
	end
	return true
end

-- What the fences still cost from here: unlocking the fence, till it is, and
-- each one still to get but the one in hand and the free ones
-- (TutorialConfig.FreeFences) -- those still to lay for the wall, and the one
-- bought again as the last of them goes down, to be dropped (DropDefence) --
-- at the class's price, as BarracksService sells them
local function fencesCost(run): number
	local player = run.player
	-- The fence's own level: unlocking a defence no longer moves the barracks,
	-- which are bought on their own now (BarracksService:UpgradeBarracks)
	local unlocked = (tonumber(workspace:GetAttribute("FenceLevel")) or 0) >= 1
	local inHand = if player:GetAttribute("Defence") ~= nil then 1 else 0
	local toLay = math.max(wallSize(run) + 1 - (run.placedCount or 0) - inHand, 0)
	local toBuy = math.max(toLay - BarracksService:GetFree("Fence"), 0)
	return (if unlocked then 0 else UNLOCK_PRICE)
		+ toBuy * FENCE_PRICE * ClassService:GetMultiplier(player, "DefencePrice")
end

-- Short of the money for the fences laid once the fence is unlocked -- the
-- one bought again past the free ones -- the difference is handed over, as
-- the bones are. Never for the unlock: that is earned (affordsFence).
local function topUpDollars(run)
	local short = fencesCost(run) - DollarsService:GetDollars()
	if short > 0 then
		DollarsService:AddDollars(math.ceil(short))
	end
end

-- Whether the fence is unlocked, or there is the money to unlock it
local function affordsFence(): boolean
	return (tonumber(workspace:GetAttribute("FenceLevel")) or 0) >= 1 or DollarsService:GetDollars() >= UNLOCK_PRICE
end

-- The tank empty, with nothing in hand to sell, for DRY_WAIT: the difference
-- for the fence handed over after all, as the bones are -- the tutorial never
-- leaves them stuck on a step they cannot finish
local function topUpIfDry(run)
	local dry = (tonumber(workspace:GetAttribute("TankPetrol")) or 0) <= 0 and not carrying(run)
	if not dry then
		run.dryAt = nil
		return
	end
	run.dryAt = run.dryAt or os.clock()
	local short = UNLOCK_PRICE - DollarsService:GetDollars()
	if os.clock() - run.dryAt >= DRY_WAIT and short > 0 then
		DollarsService:AddDollars(math.ceil(short))
	end
end

-- ── Steps A, B and C (the user, 12-10) ─────────────────────────────────

-- On the Player: the line under a mission's words (TutorialConfig's Progress
-- "Mission", TutorialController), nil with none
local PROGRESS_ATTRIBUTE = "TutorialProgress"
-- On the Player: the dollars free play's goal asks for, put in its words ("Earn $240 by
-- selling oil": TutorialConfig's {Goal}, TutorialController), nil on any other step
local GOAL_ATTRIBUTE = "TutorialGoal"

-- Oil pockets connected for Step A's mission: the tutorial's own, and one more
local POCKETS_GOAL = 2
-- The wave Step B's mission ends with, once it is all down: 5 (the user,
-- 12-11: "even in the tutorial should be up to wave 5 the night, not wave
-- 3"). The steps keep their names, ReachWave3 and ClearWave3 -- the
-- funnels' keys -- though the wave they wait for is this one.
local WAVES_GOAL = 5

-- What a FullHud step holds back, the rest let go (_gate): Step A's mission
-- AUTO-SKIP; Step B's, till its last wave, AUTO-SKIP, and on the last wave
-- AUTO-SKIP and SKIP WAVE (the user, 12-10, when the last was wave 3: "until
-- wave 3 is reached, the autoskip should not be visible, only skip wave
-- button, and on wave 3 this shouldnt be visible as well") -- the night's
-- last, with no skip anyway: the tutorial's night is waves 1 to 5
-- (SetNextNightWaves), and Day comes by itself once wave 5 is down.
-- Roblox's Reset is held through every step.
local A_HOLDS = { AutoSkip = true }
local B_HOLDS = { AutoSkip = true }
local LAST_WAVE_HOLDS = { AutoSkip = true, Skip = true }
-- The sale after the night (GoToBase, FillBarrel, SellBarrel): AUTO-SKIP,
-- START NIGHT -- the day's clock standing still till it is sold -- and the
-- stacker, the barrel straight onto the train
local SELL_HOLDS = { AutoSkip = true, Night = true, Stack = true }

local okFunnels, Funnels = pcall(shared, "Funnels")
if not okFunnels then
	Funnels = nil
end
-- A Cutscene_Journey2 step that is no TutorialStep (Funnels)
local function journey(player: Player, id: string)
	if Funnels then
		pcall(Funnels.journey, player, id)
	end
end

local function pocketCount(run): number
	local count = 0
	for _ in run.pockets do
		count += 1
	end
	return count
end

local function missionADone(run): boolean
	return pocketCount(run) >= POCKETS_GOAL
end

-- More pipes than the one the run starts with
local function morePipes(): boolean
	return PetrolService:GetNumberOfHoses() > PipesConfig.Init
end

-- A pipe free to put on oil
local function pipeFree(): boolean
	return PetrolService:HosesInUse() < PetrolService:GetNumberOfHoses()
end

-- What Step C costs from here (below)
local missionCCost: (any) -> number

-- The money for Step C in hand: the selling over
local function moneyForC(run): boolean
	return DollarsService:GetDollars() >= missionCCost(run)
end

-- A barrel sold since this round of the selling began (run.roundSales)
local function soldThisRound(run): boolean
	return (run.sales or 0) > (run.roundSales or 0)
end

-- On to Step C, the money in hand: past free play (its skip), its row in the
-- funnel counted on the way
local function toStepC(run): string
	journey(run.player, "FreePlay")
	return "FreePlay"
end

-- Where the run goes once the night is over and A done: the oil sold, the
-- arrows on each step (GoToBase), and again -- Fill a barrel, Sell oil at the
-- train -- till there is the money for Step C (the user, 12-11: "show again
-- the player the tank oil to start filling a barrel again and go to the train
-- to sell it until he makes 250$" ... "not to show the pipes and the second
-- petrol pockets"). Straight on to C with that money in hand already.
local function afterNight(run): string
	if moneyForC(run) then
		return toStepC(run)
	end
	run.roundSales = run.sales or 0
	return "GoToBase"
end

-- Where Step A goes once its oil is connected: on to Step B, the night (the
-- user, 12-11: "remove the sell oil phase after the connect oil pocket,
-- start directly the night") -- or, the night over already, past it
local function afterA(run): string
	if not run.aDone then
		run.aDone = true
		journey(run.player, "MissionA")
	end
	if run.player.Parent then
		run.player:SetAttribute(PIPE_POCKET_ATTRIBUTE, nil)
	end
	return if run.bDone then afterNight(run) else "StartNight"
end

-- Where Step B goes once its last wave is down: the sale (afterNight) -- or
-- back to A, should it be unfinished (the user, 12-10: "ignore the first
-- mission and get back to it once the second mission is done"), at the step
-- it stood at. START NIGHT is held through A, so only should that change.
-- The waves the ordinary ones' way from here: no more held between them.
local function afterB(run): string
	if not run.bDone then
		run.bDone = true
		journey(run.player, "MissionB")
	end
	NPCService:SetHoldWaves(false)
	if run.aDone then
		return afterNight(run)
	end
	if run.connected then
		return afterA(run)
	end
	return if run.found then "ConnectHose" elseif run.blasted then "FindOil" else "ThrowBomb"
end

local function barrackLevel(): number
	return tonumber(workspace:GetAttribute("BarrackLevel")) or 0
end

local function fenceLevel(): number
	return tonumber(workspace:GetAttribute("FenceLevel")) or 0
end

-- The barracks' grid
local function gridSurface(): Instance?
	for _, surface in CollectionService:GetTagged(PlacementGrid.TAG) do
		if surface:IsDescendantOf(workspace) then
			return surface
		end
	end
	return nil
end

--[=[
	The most cells built on along one row of the grid -- a line along the
	zombies' side, every cell at one X: the barracks' levels grow the grid
	in X, toward them -- and how many cells a row is.
]=]
local function bestRow(): (number, number)
	local surface = gridSurface()
	local size = nil
	if surface then
		local _, measured = PlacementGrid.getSurfaceFrame(surface)
		size = measured
	end
	if not (surface and size) then
		return 0, TutorialConfig.WallFences
	end
	local countX, countZ = PlacementGrid.getBounds(size)
	local best = 0
	for x = 0, countX - 1 do
		local built = 0
		for z = 0, countZ - 1 do
			if BarracksService:IsBuiltOn(surface, x, z) then
				built += 1
			end
		end
		best = math.max(best, built)
	end
	return best, countZ
end

-- What Step C costs from here: the grid's first upgrade and the fence's
-- unlock, each while not had yet, and the fences a full row still wants
-- (the user, 12-10: "you show this step only after the player has enough
-- money to buy an upgrade of the grid, to unlock fence, and buy a full row
-- of it")
missionCCost = function(run): number
	local grid = 0
	if barrackLevel() < 1 then
		local tier = BarrackConfig.Capacity[1]
		grid = tier and tonumber(tier.price) or 0
	end
	local unlock = if fenceLevel() >= 1 then 0 else UNLOCK_PRICE
	local built, length = bestRow()
	local fence = FENCE_PRICE * ClassService:GetMultiplier(run.player, "DefencePrice")
	return grid + unlock + math.max(length - built, 0) * fence
end

-- The line under a mission's words, for step `id` (PROGRESS_ATTRIBUTE)
local function missionProgress(run, id: string): string?
	if id == "SecondPocket" or id == "MorePipes" or id == "BackToOil" then
		return ("Oil pockets: %d / %d"):format(math.min(pocketCount(run), POCKETS_GOAL), POCKETS_GOAL)
	elseif id == "ClearWave1" or id == "ReachWave3" then
		return ("Wave %d / %d"):format(math.clamp(wave(), 1, WAVES_GOAL), WAVES_GOAL)
	elseif id == "CallDay" or id == "ClearWave3" then
		local left = zombiesLeft()
		-- Short enough for the panel's chip: those down of the wave's size
		local size = tonumber(workspace:GetAttribute("WaveSize"))
		if left and size and size > 0 and not run.cleared[WAVES_GOAL] then
			return ("Killed: %d / %d"):format(math.clamp(size - left, 0, size), size)
		end
		return ("Wave %d / %d"):format(WAVES_GOAL, WAVES_GOAL)
	elseif id == "BuildRow" then
		local built, length = bestRow()
		return ("Fences: %d / %d"):format(math.min(built, length), length)
	elseif id == "FreePlay" or id == "FillBarrel" or id == "SellBarrel" then
		-- The dollars against what Step C costs, under each round's words too (the panel's money bag and green bar for a
		-- count in $)
		local cost = math.ceil(missionCCost(run))
		local dollars = math.floor(tonumber(DollarsService:GetDollars()) or 0)
		return ("$%d / $%d"):format(math.clamp(dollars, 0, cost), cost)
	end
	return nil
end

--[=[
	What finishes each step, by Id, read off `run`: the player, and what they
	have done so far -- blasted, found, connected, sold, the pockets
	connected, the waves cleared. `next`, done, names the step to go to --
	the step after it otherwise -- and `back` sends it a step back, or,
	naming one by Id, to that one; `jump`, true, has the run go to it from
	any step before it (_jumpAhead). `unlocks` names the buttons a guided
	step lets go of, `holds` those a FullHud step keeps held (_gate), and
	`pads` the pads a guided step puts on the map. `tick` runs at every look
	while it is the step, and `enter` once on reaching it. `skip`, true as
	the run gets to it, has it passed by unseen -- its words never shown --
	for the next (_go).
]=]
local STEPS = {
	-- ── A: the oil ──
	-- Passed by: the bomb is in their hand as they wake (ThrowBomb's
	-- equipBomb; the user, 12-11)
	EquipBomb = {
		skip = function()
			return true
		end,
		done = function(run)
			return run.blasted or holding(run.player, isBomb)
		end,
	},
	ThrowBomb = {
		enter = function(service)
			equipBomb(service._run)
		end,
		tick = equipBomb,
		done = function(run)
			return run.blasted
		end,
	},
	-- Passed by when the first bomb down the mine opened the oil, as it does
	-- (_openOilAt): only a bomb gone off outside the mine leaves digging to do
	FindOil = {
		skip = function(run)
			return run.found == true or run.connected == true
		end,
		done = function(run)
			return run.found or run.connected
		end,
	},
	-- Connected: A over, the night next (afterA)
	ConnectHose = {
		done = function(run)
			return run.connected
		end,
		next = afterA,
	},
	-- A's mission: a second pocket connected. Held on oil with the only pipe
	-- on other oil already: the way to one more (MorePipes).
	SecondPocket = {
		holds = A_HOLDS,
		done = missionADone,
		next = afterA,
		back = function(run)
			return if run.refused and not morePipes() and not pipeFree() then "MorePipes" else nil
		end,
	},
	-- Free to tutorial players (FREE_PIPE_ATTRIBUTE). A pipe come free first --
	-- its pocket dry, or taken off -- back to looking for oil, or, A over
	-- (gone to from free play: FreePlay's back), to free play.
	MorePipes = {
		holds = A_HOLDS,
		done = function(run)
			return morePipes() or missionADone(run)
		end,
		back = function(run)
			if pipeFree() then
				run.refused = false
				return if run.aDone then "FreePlay" else "SecondPocket"
			end
			return nil
		end,
	},
	-- Back to the oil held on for want of a pipe (PIPE_POCKET_ATTRIBUTE)
	BackToOil = {
		holds = A_HOLDS,
		enter = function(service)
			local run = service._run
			if run.player.Parent then
				run.player:SetAttribute(PIPE_POCKET_ATTRIBUTE, run.refusedPocket)
			end
		end,
		-- Or, from free play, CONNECT_WAIT under way without it: back to free
		-- play, never held on it
		done = function(run)
			return missionADone(run)
				or (run.aDone == true and os.clock() - (run.startedAt or os.clock()) >= CONNECT_WAIT)
		end,
		next = afterA,
	},
	-- ── B: the night ──
	StartNight = {
		holds = B_HOLDS,
		done = function()
			return nightState() == "Night"
		end,
	},
	-- Gone to from anywhere in A's mission the moment the player starts the
	-- night themselves (the user, 12-10: "if the player starts second
	-- mission, ignore the first mission")
	EquipGun = {
		holds = B_HOLDS,
		jump = function(run)
			return not run.bDone and nightState() == "Night"
		end,
		tick = autoEquipGun,
		done = function(run)
			return holding(run.player, isGun) or run.noGun == true
		end,
	},
	ClearWave1 = {
		holds = B_HOLDS,
		done = function(run)
			return run.cleared[1] == true or wave() >= 2
		end,
	},
	-- Wave 1's bones are Gun Tier 2's price, on the NEXT GUN card once they
	-- are all in (GunUnlockController); wave 2 held till it is bought. Short
	-- once none lie about, or after BONES_WAIT, the difference handed over.
	UpgradeGun = {
		holds = B_HOLDS,
		skip = function(run)
			return gunTier(run.player) >= 2
		end,
		tick = topUpBones,
		done = function(run)
			return gunTier(run.player) >= 2
		end,
	},
	ReachWave3 = {
		holds = B_HOLDS,
		enter = function()
			NPCService:SetHoldWaves(false)
		end,
		done = function()
			return wave() >= WAVES_GOAL
		end,
	},
	-- Wave 3 was ended by START DAY (the user, 12-10). There is no such
	-- button now: the tutorial's night is waves 1 to 5 (SetNextNightWaves),
	-- and Day comes by itself once wave 5 is down (the user, 12-11: "after
	-- the last one day should come automatically") -- so never gone to
	CallDay = {
		holds = LAST_WAVE_HOLDS,
		skip = function()
			return true
		end,
		done = function()
			return nightState() == "Day"
		end,
	},
	-- Every zombie of the night's last wave down, wave 5 now (the user,
	-- 12-10, of wave 3 then: "the mission is done once he cleared out all the
	-- zombies of wave 3"), and the day come by itself after it: mission A is
	-- not gone back to before it (the user, 12-10: "dont revert to the first
	-- mission until the player starts day once he finishes wave 3")
	ClearWave3 = {
		holds = LAST_WAVE_HOLDS,
		done = function(run)
			return run.cleared[WAVES_GOAL] == true and nightState() == "Day"
		end,
		next = afterB,
	},
	-- ── the sale, once the night is over (afterNight) ──
	-- Taught with the arrows (the user, 12-11: "teach him directly with the
	-- arrows how to sell it after the night"), the whole HUD there (FullHud)
	-- but START NIGHT and the stacker held (SELL_HOLDS).
	-- Up out of the mine first: by the Base button or the mouse wheel -- or
	-- walked out. Passed by when up there already, as after the night they
	-- mostly are, or with a barrel in hand. No jump to it any more: it would
	-- skip the night.
	GoToBase = {
		holds = SELL_HOLDS,
		skip = function(run)
			return atBase(run) or carrying(run)
		end,
		done = atBase,
	},
	-- Passed by with a barrel in hand already
	FillBarrel = {
		holds = SELL_HOLDS,
		skip = carrying,
		done = function(run)
			return soldThisRound(run) or carrying(run)
		end,
	},
	-- Straight onto the train, sold at its platform (TrainSell). Put down at
	-- the tank instead: filled again. Sold: on to Step C with its money --
	-- else Fill a barrel again, another round (afterNight)
	SellBarrel = {
		holds = SELL_HOLDS,
		done = soldThisRound,
		next = function(run)
			if moneyForC(run) then
				return toStepC(run)
			end
			run.roundSales = run.sales or 0
			return "FillBarrel"
		end,
		back = function(run)
			return not carrying(run)
		end,
	},
	-- ── the money for C: passed by, the selling rounds having made it ──
	-- Never the pipes or a second pocket from here (the user, 12-11: "not to
	-- show the pipes and the second petrol pockets"): short of the money, the
	-- selling rounds again instead
	FreePlay = {
		holds = {},
		skip = moneyForC,
		enter = function(service)
			NPCService:SetHoldWaves(false)
			journey(service._run.player, "FreePlay")
		end,
		done = moneyForC,
		back = function(run)
			run.roundSales = run.sales or 0
			return "FillBarrel"
		end,
	},
	-- ── C: the wall, on the barracks map ──
	UpgradeGrid = {
		holds = {},
		skip = function()
			return barrackLevel() >= 1
		end,
		done = function()
			return barrackLevel() >= 1
		end,
	},
	UnlockFence = {
		holds = {},
		skip = function()
			return fenceLevel() >= 1
		end,
		done = function()
			return fenceLevel() >= 1
		end,
	},
	-- Done with the row full -- or ROW_GIVE_UP seconds after the first fence
	-- is down, full or not, so no one is held on it (the user, 12-10: "after
	-- 10 seconds from the first defence placed, remove the make a row part of
	-- the tutorial so the player doesnt get stuck")
	BuildRow = {
		holds = {},
		tick = function(run)
			if not run.firstFenceAt and bestRow() > 0 then
				run.firstFenceAt = os.clock()
			end
		end,
		done = function(run)
			local built, length = bestRow()
			return built >= length
				or (run.firstFenceAt ~= nil and os.clock() - run.firstFenceAt >= ROW_GIVE_UP)
		end,
	},
	-- The tutorial done: its Tickets now (MarkDone), whatever happens next
	Done = {
		holds = {},
		enter = function(service)
			service:MarkDone(service._run.player)
			task.delay(TutorialConfig.DoneSeconds, function()
				service:_finish()
			end)
		end,
	},
}

-- [step Id] = its place in TutorialConfig.Steps: where a `back` naming one
-- goes
local STEP_INDEX = {}
for index, entry in TutorialConfig.Steps do
	STEP_INDEX[entry.Id] = index
end

local TutorialService = {
	-- The player being taken through, and what they have done so far. Nil
	-- until their data is ready.
	_run = nil,
	-- Which of TutorialConfig.Steps they are on, whether its words have been
	-- read and it is under way, and how many steps have been gone to, so a
	-- timer left over from an earlier visit to the same step is told apart
	_index = nil,
	_started = false,
	_visit = 0,
	-- Goals met so far, each told to the player in turn (_tellWin)
	_wins = 0,
	_finished = false,
	_checkQueued = false,

	-- Pads taken off the map, to be put back: [button] = true
	_heldPads = {},
	-- The pads the step is about, by name, left on the map
	_allowedPads = {},

	-- The pads the tutorial waves come out of; nil for the ordinary ones
	_spawnPads = nil,

	-- [player] = { [flow] = the step after the tutorial it wants } (_wantAfter)
	_afterWanted = setmetatable({}, { __mode = "k" }),
}

-- A look at where the run stands, once, after whatever else changes in the
-- same moment: a sale takes the barrel off and pays in one go, and seen half
-- done it would be a barrel put down
function TutorialService:_queueCheck()
	if self._checkQueued or self._finished or not self._run then
		return
	end
	self._checkQueued = true
	task.defer(function()
		self._checkQueued = false
		self:_jumpAhead()
		self:_check()
	end)
end

--[=[
	A step further on that will not wait to be got to: one whose `jump`
	(STEPS) the run has met, gone to at once from any step before it -- the
	one on screen skipped, its words still coming out or not.
]=]
function TutorialService:_jumpAhead()
	if self._finished or not self._index then
		return
	end
	for index = #TutorialConfig.Steps, self._index + 1, -1 do
		local step = STEPS[TutorialConfig.Steps[index].Id]
		if step and step.jump and step.jump(self._run) then
			self:_go(index)
			return
		end
	end
end

-- As far forward as what has been done takes the run, or a step back -- each
-- step only once its words have been read
function TutorialService:_check()
	if self._finished or not self._index then
		return
	end
	local run = self._run
	self:_refreshProgress()

	while not self._finished and self._started do
		local step = STEPS[TutorialConfig.Steps[self._index].Id] or {}
		if step.tick then
			step.tick(run)
		end

		if step.done and step.done(run) then
			-- The one it names (`next`), or the one after it
			local nextId = step.next and step.next(run)
			self:_go(if nextId and STEP_INDEX[nextId] then STEP_INDEX[nextId] else self._index + 1)
		else
			-- A step back, or back to the one it names
			local back = step.back and step.back(run)
			if back then
				self:_go(if type(back) == "string" and STEP_INDEX[back] then STEP_INDEX[back] else self._index - 1)
			end
			return
		end
	end
end

-- Every pad, for a FullHud step (_setPads)
local ALL_PADS = {}

--[=[
	The buttons and the pads for `step`, the STEPS entry of TutorialConfig's
	`entry`. A guided step: every button held but those it lets go of
	(unlocks), every pad off the map but its own (pads) -- everything held
	with no step. A FullHud step (Step A's mission on): every button let go
	but those it holds (holds) and Roblox's Reset, every pad on the map.
]=]
function TutorialService:_gate(step, entry)
	local full = entry ~= nil and entry.FullHud == true
	for _, name in LOCKS do
		local open
		if full then
			open = name ~= "Reset" and not (step and step.holds and step.holds[name])
		else
			open = step and step.unlocks and step.unlocks[name]
		end
		workspace:SetAttribute("TutorialLock" .. name, if open then nil else true)
	end
	self:_setPads(if full then ALL_PADS else step and step.pads)
end

--[=[
	Whether `player` may put a defence down on cell (cellX, cellZ) of
	`surface` (BarracksService's gate): anywhere -- but through the steps that
	build the first fences (BUILD_STEPS), with the line they go on told
	(BuildLine), only on the next square of it, in order: the first with
	nothing on it yet. The first fence on its first square; the wall on, from
	the one after it to the end, from wherever it was left off.
]=]
function TutorialService:_mayPlace(player: Player, surface: Instance, cellX: number, cellZ: number): boolean
	local run = self._run
	if self._finished or not run or player ~= run.player or not run.buildLine then
		return true
	end
	local entry = self._index and TutorialConfig.Steps[self._index]
	if not entry or not BUILD_STEPS[entry.Id] then
		return true
	end

	local line = run.buildLine
	if surface ~= line.surface then
		return false
	end
	for _, cell in line.cells do
		if not BarracksService:IsBuiltOn(surface, cell.x, cell.z) then
			return cell.x == cellX and cell.z == cellZ
		end
	end
	return false
end

--[=[
	A goal met, told to `player` (WIN_ATTRIBUTE) before the step after it is
	put up: step `id`, and `cash` the dollars it made. The count keeps the
	same goal met again a change. Their panel shows it as a small win -- a
	tick, or for a step whose Win is "Cash" the dollars -- and only then the
	next goal (the user, 12-10: "make each goal feel like a win").
]=]
function TutorialService:_tellWin(player: Player, id: string, cash: number?)
	if not player.Parent then
		return
	end
	self._wins += 1
	player:SetAttribute(WIN_ATTRIBUTE, ("%s#%d#%d"):format(id, self._wins, math.max(0, math.floor(cash or 0))))
end

-- The step on screen, left with its goal met -- done, or jumped on from by
-- what met it -- told (_tellWin); never one gone back from, nor one left
-- with its goal not met (a night started in the middle of A's mission)
function TutorialService:_tellWinIfMet()
	local run = self._run
	local entry = self._index and TutorialConfig.Steps[self._index]
	if self._finished or not (run and entry) or entry.Hidden then
		return
	end
	local step = STEPS[entry.Id]
	if not (step and step.done and step.done(run)) then
		return
	end
	local cash = if entry.Win == "Cash" and run.dollarsAt
		then (tonumber(DollarsService:GetDollars()) or 0) - run.dollarsAt
		else 0
	self:_tellWin(run.player, entry.Id, cash)
end

--[=[
	On to step `index`, the player told -- held, everything, while they read
	its words. It starts when the client says they are read (_start), or after
	READ_TIMEOUT whatever it says.
]=]
function TutorialService:_go(index: number)
	-- The step being left: its win first, should its goal be met
	self:_tellWinIfMet()
	-- Past any the run has made needless before getting to them (`skip`),
	-- going on: unseen, their words never shown
	local entry = TutorialConfig.Steps[index]
	while entry and index > (self._index or 0) do
		local step = STEPS[entry.Id]
		if not (step and step.skip and step.skip(self._run)) then
			break
		end
		index += 1
		entry = TutorialConfig.Steps[index]
	end
	-- Past the last: over. A step for after it is none of the run's.
	if not entry or entry.After then
		self:_finish()
		return
	end

	self._index = index
	self._started = false
	self._visit += 1
	local visit = self._visit
	-- The dollars as it comes: what it makes, for a Win of "Cash"
	self._run.dollarsAt = tonumber(DollarsService:GetDollars())
	-- Held while its words come out -- but a FullHud step's buttons, the
	-- HUD all there, as they will be, rather than gone for a moment
	self:_gate(if entry.FullHud then STEPS[entry.Id] or {} else nil, entry)
	-- Slowed this very moment, for a step that is shown slowed -- its words are
	-- coming out -- not a round trip to the client later; from then on as
	-- the client has it. Full speed again for one that is not.
	if entry.SlowMotion then
		self:_setSlowMotion(true, entry.SlowMotionInstant)
	else
		self:_setSlowMotion(false)
	end

	-- None on the player's screen for a Hidden one (free play): no panel,
	-- the run their own, and nothing to read -- started at once
	local player = self._run.player
	if player.Parent then
		player:SetAttribute(STEP_ATTRIBUTE, if entry.Hidden then nil else entry.Id)
	end
	self:_refreshProgress()
	if entry.Hidden then
		task.defer(function()
			if self._visit == visit then
				self:_start(entry.Id)
			end
		end)
		return
	end

	task.delay(READ_TIMEOUT, function()
		if self._visit == visit then
			self:_start(entry.Id)
		end
	end)
end

-- Step `id` under way, its words read: its buttons and pads let go, and what
-- finishes it looked for. Only the step the player is on.
function TutorialService:_start(id: string)
	if self._finished or not self._index or self._started then
		return
	end
	local entry = TutorialConfig.Steps[self._index]
	if entry.Id ~= id then
		return
	end

	self._started = true
	-- When it got under way: what the bones step's wait is counted from
	self._run.startedAt = os.clock()
	local step = STEPS[entry.Id] or {}
	self:_gate(step, entry)
	if step.enter then
		step.enter(self)
	end
	self:_queueCheck()
end

-- The mission's line under the step's words onto the player, on a change
function TutorialService:_refreshProgress()
	local run = self._run
	local entry = self._index and TutorialConfig.Steps[self._index]
	local text = if run and entry and not self._finished then missionProgress(run, entry.Id) else nil
	local player = run and run.player
	if player and player.Parent and player:GetAttribute(PROGRESS_ATTRIBUTE) ~= text then
		player:SetAttribute(PROGRESS_ATTRIBUTE, text)
	end
	-- Free play's goal, in dollars, for its words
	local goal = if run and entry and not self._finished and entry.Id == "FreePlay"
		then math.ceil(missionCCost(run))
		else nil
	if player and player.Parent and player:GetAttribute(GOAL_ATTRIBUTE) ~= goal then
		player:SetAttribute(GOAL_ATTRIBUTE, goal)
	end
end

-- The run is the player's own from here: everything let go
function TutorialService:_finish()
	if self._finished then
		return
	end
	self._finished = true
	self._index = nil
	self:_setSlowMotion(false)

	for _, name in LOCKS do
		workspace:SetAttribute("TutorialLock" .. name, nil)
	end
	self:_setPads(nil)
	NPCService:SetWavePlanner(nil)
	NPCService:SetHoldWaves(false)
	NPCService:SetNextNightWaves(nil)
	RewardsService:KeepDrops(false)

	local player = self._run and self._run.player
	if player and player.Parent then
		player:SetAttribute(STEP_ATTRIBUTE, nil)
		player:SetAttribute(PROGRESS_ATTRIBUTE, nil)
		player:SetAttribute(GOAL_ATTRIBUTE, nil)
		-- One more pipe, should they still have only the one: free, and the
		-- way to it shown, as through A's mission
		self:_watchPipes(player)
	end
end

--[=[
	The step after the tutorial (GRID_STEP): `player` put on it whenever there
	is the money for the barracks' next level -- the price their panel and
	the map charge (BarracksService:UpgradeBarracks) -- and off it while there
	is not. Over for good once the barracks are a level up on where they were
	as the tutorial ended, or at their last level already, or the player gone.
	Waiting its turn while the pipes' steps are up (_wantAfter).
]=]
function TutorialService:_watchGridUpgrade(player: Player)
	local startLevel = tonumber(workspace:GetAttribute("BarrackLevel")) or 0
	local connections: { RBXScriptConnection } = {}

	local function stop()
		for _, connection in connections do
			connection:Disconnect()
		end
		table.clear(connections)
		self:_wantAfter(player, "Grid", nil)
	end

	local function refresh()
		if not player.Parent then
			stop()
			return
		end
		local level = tonumber(workspace:GetAttribute("BarrackLevel")) or 0
		local tier = BarrackConfig.Capacity[level + 1]
		local price = tier and tonumber(tier.price)
		if level > startLevel or level >= BarrackConfig.MaxLevel or not price then
			stop()
			return
		end
		local affordable = DollarsService:GetDollars() >= price
		self:_wantAfter(player, "Grid", if affordable then GRID_STEP else nil)
	end

	table.insert(connections, workspace:GetAttributeChangedSignal("Dollars"):Connect(refresh))
	table.insert(connections, workspace:GetAttributeChangedSignal("BarrackLevel"):Connect(refresh))
	table.insert(connections, player.AncestryChanged:Connect(refresh))
	refresh()
end

--[=[
	`player`'s step after the tutorial from `flow` (AFTER_ORDER): `id`, or
	none for nil. On the screen, the first of AFTER_ORDER with one wanted --
	never two at once, the other waiting its turn. Once the tutorial is over,
	only this writes their step.
]=]
function TutorialService:_wantAfter(player: Player, flow: string, id: string?)
	local wanted = self._afterWanted[player]
	if not wanted then
		wanted = {}
		self._afterWanted[player] = wanted
	end
	wanted[flow] = id
	if not player.Parent then
		return
	end
	local shown = nil
	for _, name in AFTER_ORDER do
		if wanted[name] then
			shown = wanted[name]
			break
		end
	end
	if player:GetAttribute(STEP_ATTRIBUTE) ~= shown then
		player:SetAttribute(STEP_ATTRIBUTE, shown)
	end
end

--[=[
	The pipes after the tutorial (the user, 12-09: "an extra step for the
	player to upgrade the hoses, so it get an extra pipe, and i want to do
	this when the player tries to connect a petrol pocket and he has only 1
	pipe (that is in use)"). `player` held on a pocket with the one pipe they
	start with on another (PetrolService.ConnectRefused): shown the way to
	one more for as long as none is free -- the path straight to the hose
	machine's board from wherever they are (UPGRADE_PIPES_STEP), that one
	theirs for nothing meanwhile (FREE_PIPE_ATTRIBUTE) -- and let go should
	one come free first, a pocket
	run dry or the pipe taken off, till the next try. Bought, the way back to
	the pocket they held on (CONNECT_PIPE_STEP), till a pipe goes on one or
	CONNECT_WAIT is up. Over for good then -- or as soon as more pipes are
	bought before any try, or the player is gone.
]=]
function TutorialService:_watchPipes(player: Player)
	local connections = {}
	local over = false
	-- Held on a pocket with no pipe free, and which pocket
	local refused = false
	local pocket: string? = nil
	-- When the pipe was bought after a try: the way back to the oil since
	local boughtAt: number? = nil

	local function stop()
		over = true
		for _, connection in connections do
			connection:Disconnect()
		end
		table.clear(connections)
		if player.Parent then
			player:SetAttribute(PIPE_POCKET_ATTRIBUTE, nil)
			player:SetAttribute(FREE_PIPE_ATTRIBUTE, nil)
		end
		self:_wantAfter(player, "Pipes", nil)
	end

	-- The first pipe free to them, or not any more (FREE_PIPE_ATTRIBUTE)
	local function setFree(free: boolean)
		local value = if free then true else nil
		if player.Parent and player:GetAttribute(FREE_PIPE_ATTRIBUTE) ~= value then
			player:SetAttribute(FREE_PIPE_ATTRIBUTE, value)
		end
	end

	local function refresh()
		if over then
			return
		end
		if not player.Parent then
			stop()
			return
		end
		-- More pipes: after a try, the way back to the oil they were for;
		-- before any, nothing to show, ever
		if not boughtAt and PetrolService:GetNumberOfHoses() > PipesConfig.Init then
			if not refused then
				stop()
				return
			end
			boughtAt = os.clock()
			-- The pipe got: the goal the way to it was
			self:_tellWin(player, UPGRADE_PIPES_STEP)
		end
		if boughtAt then
			if os.clock() - boughtAt >= CONNECT_WAIT then
				stop()
				return
			end
			setFree(false)
			player:SetAttribute(PIPE_POCKET_ATTRIBUTE, pocket)
			self:_wantAfter(player, "Pipes", CONNECT_PIPE_STEP)
			return
		end
		-- A pipe come free since the try: not out of them any more
		if refused and PetrolService:HosesInUse() < PetrolService:GetNumberOfHoses() then
			refused = false
		end
		-- Free while the way to it is up
		setFree(refused)
		self:_wantAfter(player, "Pipes", if refused then UPGRADE_PIPES_STEP else nil)
	end

	table.insert(
		connections,
		PetrolService.ConnectRefused:Connect(function(who, id)
			if who == player and not boughtAt and PetrolService:GetNumberOfHoses() <= PipesConfig.Init then
				refused = true
				pocket = if type(id) == "string" then id else nil
				refresh()
			end
		end)
	)
	-- A pipe put on, the new one bought: done
	table.insert(
		connections,
		PetrolService.PocketConnected:Connect(function(who)
			if who == player and boughtAt then
				-- On the oil: its goal met, told before the step goes
				self:_tellWin(player, CONNECT_PIPE_STEP)
				stop()
			end
		end)
	)
	table.insert(connections, workspace:GetAttributeChangedSignal("NumberOfPipes"):Connect(refresh))
	table.insert(connections, player.AncestryChanged:Connect(refresh))
	task.spawn(function()
		while not over do
			task.wait(PIPES_CHECK)
			refresh()
		end
	end)
	refresh()
end

--[=[
	`player` marked as been through the tutorial -- their save's TutorialDone --
	and paid its Tickets (TutorialConfig.DoneTickets), and it saved there and
	then, so a quit before the next autosave loses neither. Once only;
	nothing when their data never loaded (in Studio without data store
	access, say). From the last step (STEPS.BuyGunTier), and as they die or
	the tank falls (GameplayService). (From Step C's end: STEPS.Done.)
]=]
function TutorialService:MarkDone(player: Player)
	local user = Data:get(player.UserId)
	if not user then
		return
	end
	-- After the cutscene, TutorialDone was set as it ended, with CutsceneDone
	-- (CutsceneService, OweReward): only its reward is still to come, once
	if self._startedFor[player] then
		self._startedFor[player] = nil
		user:add("Tickets", TutorialConfig.DoneTickets)
		user:save()
		return
	end
	if user:get("TutorialDone") then
		return
	end
	-- CutsceneDone with it, as the cutscene sets the two together (the user,
	-- 12-09) -- should their data have been missing as it ended
	user:set("CutsceneDone", true)
	user:set("TutorialDone", true)
	-- Its reward, however it ended, in the same save (TutorialConfig's
	-- DoneTickets): once, as TutorialDone is
	user:add("Tickets", TutorialConfig.DoneTickets)
	user:save()
end

--[=[
	`player` to be paid the tutorial's Tickets as it ends (MarkDone): their
	save's TutorialDone set already, with CutsceneDone, as the cutscene
	handed over to the tutorial (CutsceneService) -- from then on the Lobby
	sends them through neither again, even should they quit part way. Not
	for anyone who had been through the tutorial before, whose flag was set
	already.
]=]
function TutorialService:OweReward(player: Player)
	self._startedFor[player] = true
end

-- The world in slow motion, or at full speed again (TutorialConfig
-- SlowMotionScale)
-- The world in slow motion, or at full speed again (TutorialConfig
-- SlowMotionScale) -- `instant`, dropped into it all at once, with no spring
-- on the way (worldClock's TimeScaleSnap)
function TutorialService:_setSlowMotion(on: boolean, instant: boolean?)
	workspace:SetAttribute(TIME_SCALE_SNAP_ATTRIBUTE, if on and instant then true else nil)
	workspace:SetAttribute(TIME_SCALE_ATTRIBUTE, if on then TutorialConfig.SlowMotionScale else nil)
end

-- Takes `button` off the map, unless the step is about it or it is all over
function TutorialService:_holdPad(button: Instance)
	if self._finished or self._allPads or self._allowedPads[button.Name] or not button:IsDescendantOf(workspace) then
		return
	end
	self._heldPads[button] = true
	CollectionService:RemoveTag(button, BUTTON_TAG)
end

-- Every pad off the map but those named in `allowed`; all back once it is over
function TutorialService:_setPads(allowed: { [string]: boolean }?)
	self._allPads = allowed == ALL_PADS
	self._allowedPads = allowed or {}

	for button in self._heldPads do
		if self._finished or self._allPads or self._allowedPads[button.Name] then
			self._heldPads[button] = nil
			if button.Parent then
				CollectionService:AddTag(button, BUTTON_TAG)
			end
		end
	end

	for _, button in CollectionService:GetTagged(BUTTON_TAG) do
		self:_holdPad(button)
	end
end

-- The tutorial's pocket, near the top of the mine where the path can show it
function TutorialService:_spawnPocket()
	local config = TutorialConfig.Pocket
	local position = config.Position

	-- Only a marker: taken out, so nothing of it is left standing in the mine
	local marker = CollectionService:GetTagged(POCKET_TAG)[1]
	if marker then
		position = if marker:IsA("Model") then marker:GetPivot().Position else marker.Position
		marker:Destroy()
	end

	-- Kept whatever: any of the mine's pockets it would overlap goes instead.
	-- Kept hold of too, to be swapped for one where the first bomb lands
	-- (_openOilAt).
	self._tutorialPocket = PetrolService:SpawnPocket(position, config.Size, config.Volume, true)
	-- Where the client's path goes while no pocket has reached it yet; once
	-- they have, to whichever is nearest the player (TutorialController)
	workspace:SetAttribute(POCKET_ATTRIBUTE, position)
end

--[=[
	The first bomb down the mine opens oil (the user, 12-11: a lot of players
	left while they dug for it): the tutorial's own pocket swapped for one at
	the bottom of its crater, low in the hole -- once, while no oil is on a
	pipe. Whether it was. Whatever pocket that bomb came near: one only
	reached, still in the rock, left them digging on (the user, 12-11: "they
	should not keep digging, bring the petrol pocket on their first bomb throw
	crater").

	A new pocket, not the old one moved: every client keeps the box it clicks
	a pocket by where the pocket first stood -- "a pocket never moves"
	(PocketLiquidController's Hitbox) -- so a moved one showed in the crater
	with nothing there to click (the user, 12-11: "the highlighted petrol
	pocked is not interactable").
]=]
function TutorialService:_openOilAt(position: Vector3, radius: number): boolean
	local run = self._run
	local pocket = self._tutorialPocket
	local model = pocket and pocket._model
	if not run or run.connected or run.oilOpened then
		return false
	end
	if not (model and model.Parent) or not inMine(position) then
		return false
	end
	run.oilOpened = true
	local depth = math.max((tonumber(radius) or 6) - OPEN_OIL_LIFT, 1)
	local at = position - Vector3.new(0, depth, 0)
	local volume = pocket:GetVolume()
	PetrolService:DepleteAPocket(pocket:GetId())
	-- Kept whatever, as the first was: any pocket it would overlap goes
	local fresh = PetrolService:SpawnPocket(at, TutorialConfig.Pocket.Size, volume, true)
	self._tutorialPocket = fresh
	model = fresh and fresh._model
	if not model then
		return false
	end
	-- The path to it from here, and it the pocket lit and led to, whatever
	-- else is nearer the hoses (TutorialController's _pocketModel: till a
	-- pipe goes on it; afterA clears it)
	workspace:SetAttribute(POCKET_ATTRIBUTE, at)
	if run.player.Parent then
		run.player:SetAttribute(PIPE_POCKET_ATTRIBUTE, model.Name)
	end
	return true
end

--[=[
	The tutorial's waves, in place of WaveConfig's (NPCService:SetWavePlanner):
	TutorialConfig.Waves, each zombie a copy of its enemy dropping BONES_EACH
	bones for certain, out of the tutorial's spawn. Nil past them.
]=]
function TutorialService:_planWave(wave: number, enemyConfig)
	local names = TutorialConfig.Waves[wave]
	if not names then
		return nil
	end

	local spawns = {}
	for _, name in names do
		local config = enemyConfig[name]
		if not config then
			warn(("[Tutorial] no enemy called '%s' in ServerStorage.Enemies -- left out"):format(name))
			continue
		end
		local copy = config
		-- Wave 1 alone pays Gun Tier 2, exactly (the user, 12-10: "Make sure
		-- on first wave reaches enough bones for tier 2 gun"); the rest drop
		-- as they would
		if wave == 1 then
			copy = table.clone(config)
			copy.Reward = NumberRange.new(BONES_EACH)
			copy.ChanceReward = 100
		end
		-- The game's own zombies, made soft (the user, 12-10: "should be damn
		-- easy to kill them and very little damage"): TutorialConfig's
		-- ZombieHealth and ZombieDamage times theirs
		table.insert(spawns, {
			name = name,
			config = copy,
			canDoTasks = true,
			pads = self._spawnPads,
			healthMult = TutorialConfig.ZombieHealth or 1,
			damageMult = TutorialConfig.ZombieDamage or 1,
		})
	end
	return spawns
end


-- Takes `player` through it, from the first step
function TutorialService:_begin(player: Player)
	local run = { player = player }
	self._run = run

	local function check()
		self:_queueCheck()
	end

	MiningService.Blasted:Connect(function(who, position, radius)
		if who ~= player then
			return
		end
		run.blasted = true
		-- The tutorial's own pocket brought to the bottom of the first crater
		-- in the mine, whatever it came near (_openOilAt); after that, any
		-- pocket a bomb reaches is oil found -- the path goes to whichever is
		-- nearest the player, not only the tutorial's own (TutorialController)
		if self:_openOilAt(position, radius) or PetrolService:IsPocketNear(position, radius) then
			run.found = true
		end
		check()
	end)
	-- Every pocket a pipe went on, by its id: A's mission counts them
	run.pockets = {}
	run.cleared = {}
	PetrolService.PocketConnected:Connect(function(who, id)
		if who == player then
			run.connected = true
			local key = if id ~= nil then tostring(id) else ("#" .. (pocketCount(run) + 1))
			run.pockets[key] = true
			check()
		end
	end)
	-- Held on oil with no pipe free (MorePipes), and which oil (BackToOil)
	PetrolService.ConnectRefused:Connect(function(who, id)
		if who == player and not morePipes() then
			run.refused = true
			run.refusedPocket = if type(id) == "string" then id else nil
			check()
		end
	end)
	NPCService.WaveCleared:Connect(function(cleared)
		if type(cleared) == "number" then
			run.cleared[cleared] = true
			check()
		end
	end)
	-- One more pipe free all along (the user, 12-10: "all the time the hoses
	-- second update should be free"): PetrolService's _pipePrice
	player:SetAttribute(FREE_PIPE_ATTRIBUTE, true)
	-- A sale at the train (soldThisRound)
	BarrelService.Sold:Connect(function(who)
		if who == player then
			run.sold = true
			-- And how many: a round of the selling done (soldThisRound)
			run.sales = (run.sales or 0) + 1
			check()
		end
	end)
	BarracksService.Dropped:Connect(function(who)
		if who == player then
			run.dropped = true
			check()
		end
	end)
	-- When the hands last went empty, nil while something is in them
	player:GetAttributeChangedSignal("Defence"):Connect(function()
		run.carryLostAt = if player:GetAttribute("Defence") == nil then os.clock() else nil
	end)
	BarracksService.Placed:Connect(function(who)
		if who == player then
			run.placed = true
			run.placedCount = (run.placedCount or 0) + 1
			check()
		end
	end)

	-- Every zombie down this night: what ZombiesLeft has gone down by -- never
	-- what it went up by, a wave coming
	local left = zombiesLeft()
	workspace:GetAttributeChangedSignal("ZombiesLeft"):Connect(function()
		local now = zombiesLeft()
		if now and left and now < left then
			run.kills = (run.kills or 0) + (left - now)
		end
		left = now
		check()
	end)

	for _, attribute in { "Barrel", "Defence", "Bones", "GunTier" } do
		player:GetAttributeChangedSignal(attribute):Connect(check)
	end
	for _, attribute in { "DayNight", "DayNightNext", "Wave", "WaveSize", "BarrackLevel", "FenceLevel" } do
		workspace:GetAttributeChangedSignal(attribute):Connect(check)
	end

	-- A bomb taken into the hand
	local function watchCharacter(character: Model)
		character.ChildAdded:Connect(check)
		check()
	end
	player.CharacterAdded:Connect(watchCharacter)
	if player.Character then
		watchCharacter(player.Character)
	end

	task.spawn(function()
		while not self._finished and player.Parent do
			task.wait(CHECK_INTERVAL)
			check()
		end
	end)

	self:_go(1)
	check()
end

--[=[
	The run made the tutorial's: its own waves, held for the Skip; the bones
	lying where they fall; the first fences for nothing. At the start of the
	server -- or, after the cutscene, as the tutorial starts (Activate).
]=]
function TutorialService:_setUpRun()
	NPCService:SetWavePlanner(function(wave, enemyConfig)
		return self:_planWave(wave, enemyConfig)
	end)
	NPCService:SetHoldWaves(true)
	-- Its night is Step B's mission, waves 1 to WAVES_GOAL: Day comes by
	-- itself once the last of them is down (NPCService, GameplayService)
	NPCService:SetNextNightWaves(WAVES_GOAL)
	-- The bones lie where they fall till picked up: the bones step waits on them
	RewardsService:KeepDrops(true)
	-- The first fences for nothing, theirs to keep past the tutorial too
	if (TutorialConfig.FreeFences or 0) > 0 then
		BarracksService:GiveFree("Fence", TutorialConfig.FreeFences)
	end
end

--[=[
	The tutorial after the cutscene, for `player` (CutsceneService, under its
	black, once the world is put back as a new run's): the run made the
	tutorial's (_setUpRun), and the first step. Once only. Their
	TutorialDone was saved already, with CutsceneDone, as the cutscene ended
	(CutsceneService).
]=]
function TutorialService:Activate(player: Player)
	if not ACTIVE or self._run then
		return
	end
	self:_setUpRun()
	self:_begin(player)
end

function TutorialService:onInit()
	self._startedFor = setmetatable({}, { __mode = "k" })
	if not ACTIVE then
		return
	end

	-- Held from the very start, before anything can press them -- through the
	-- cutscene too, which has nothing of the day's game
	for _, name in LOCKS do
		workspace:SetAttribute("TutorialLock" .. name, true)
	end

	-- After the cutscene, as the tutorial starts (Activate)
	if waitsForCutscene() then
		return
	end
	self:_setUpRun()
end

function TutorialService:onStart()
	if ACTIVE then
		-- Every pad off the map until a step is about it, including those put
		-- out later -- the next defence's, as one is unlocked
		CollectionService:GetInstanceAddedSignal(BUTTON_TAG):Connect(function(button)
			self:_holdPad(button)
		end)
		self:_setPads(nil)

		local pads = {}
		for _, pad in CollectionService:GetTagged(SPAWN_TAG) do
			pads[pad] = true
		end
		self._spawnPads = if next(pads) then pads else nil

		self:_spawnPocket()

		-- The step's words all out on the player's screen: it starts
		stepRead:On(function(user, id)
			local player = toPlayer(user)
			if self._run and player == self._run.player and type(id) == "string" then
				self:_start(id)
			end
		end)

		-- A step being shown slowed, or done being shown: slowed only through a
		-- step that asks for it, in any of its ways (TutorialConfig)
		-- Only for the step it is about: one the server has already gone on from
		-- would otherwise undo the slow motion the next one starts in (_go)
		slowMotion:On(function(user, on, stepId)
			local player = toPlayer(user)
			local entry = self._index and TutorialConfig.Steps[self._index]
			if self._run and player == self._run.player and entry and entry.Id == stepId then
				local slowStep = entry.SlowMotion ~= nil and entry.SlowMotion ~= false
				self:_setSlowMotion(on == true and slowStep, entry.SlowMotionInstant)
			end
		end)

		-- Where the first fences go, as the client picked it: kept to from here
		-- (_mayPlace), and the wall done once it is all built on. A new one in
		-- place of the last, should it pick again; one that is no line of
		-- squares changes nothing.
		buildLine:On(function(user, surface, flat)
			local player = toPlayer(user)
			if not self._run or player ~= self._run.player or self._finished then
				return
			end
			local line = readLine(surface, flat)
			if line then
				self._run.buildLine = line
				self:_queueCheck()
			end
		end)
		BarracksService:SetPlacementGate(function(player, surface, cellX, cellZ)
			return self:_mayPlace(player, surface, cellX, cellZ)
		end)
	end

	-- In Studio only: a way in for testing the steps from the command bar or
	-- a test run, ServerStorage.TutorialDebug:Invoke(command, value) --
	-- "state", "go" a step Id, "dollars" and "bones" an amount to add,
	-- "kill" every zombie on the field
	if RunService:IsStudio() and ACTIVE then
		local hook = Instance.new("BindableFunction")
		hook.Name = "TutorialDebug"
		hook.OnInvoke = function(command, value)
			local run = self._run
			if command == "go" and run and STEP_INDEX[value] then
				self:_go(STEP_INDEX[value])
			elseif command == "dollars" then
				DollarsService:AddDollars(tonumber(value) or 0)
			elseif command == "bones" and run then
				BonesService:AddBones(run.player, tonumber(value) or 0)
			elseif command == "kill" and NPCService._activeSystem then
				NPCService._activeSystem:DamageAll(1e9)
			elseif command == "pocket" and run then
				-- A pocket by the player, as a blast would find one
				local root = run.player.Character and run.player.Character:FindFirstChild("HumanoidRootPart")
				local at = if typeof(value) == "Vector3" then value
					elseif root then root.Position + Vector3.new(math.random(-40, 40), -6, math.random(-40, 40))
					else Vector3.zero
				local pocket = PetrolService:SpawnPocket(at, 1, 500, true)
				return pocket and pocket._model and pocket._model.Name
			elseif command == "connect" and run then
				-- As the client's connectPipe request goes (PetrolService)
				local hose = PetrolService:ConnectPocket(value)
				if hose then
					PetrolService.PocketConnected:Fire(run.player, value)
				else
					PetrolService.ConnectRefused:Fire(run.player, value)
				end
				return hose or "refused"
			elseif command == "npcs" and NPCService._activeSystem then
				-- The zombies on the field: "name max/hp dmg" each, the first 12
				local system = NPCService._activeSystem
				local seen = {}
				for _, entity in system._entityByNetId do
					local data = system._world:contains(entity) and system._world:get(entity, system._components.NPCData)
					if data and not data.isDead and #seen < 12 then
						table.insert(seen, ("%s %s/%s dmg %s"):format(tostring(data.name or data.enemyType), tostring(data.maxHealth), tostring(data.health), tostring(data.damage)))
					end
				end
				return table.concat(seen, "; ")
			elseif command == "immune" then
				-- The tank out of the zombies' reach for a test of the waves
				PetrolService:RebuildTank(tonumber(value) or 3600)
			elseif command == "pipes" and run then
				return PetrolService:_upgradePipes(run.player)
			end
			local entry = self._index and TutorialConfig.Steps[self._index]
			return {
				step = entry and entry.Id,
				started = self._started,
				finished = self._finished,
				aDone = run and run.aDone,
				bDone = run and run.bDone,
				pockets = run and run.pockets and pocketCount(run),
				refused = run and run.refused,
				dollars = DollarsService:GetDollars(),
				cCost = run and missionCCost(run),
				progress = run and run.player:GetAttribute(PROGRESS_ATTRIBUTE),
			}
		end
		hook.Parent = game:GetService("ServerStorage")
	end

	Data:onReady(function(user)
		-- One player to a tutorial server: the first one in is the one taken
		-- through it -- after the cutscene, once it is over (Activate)
		if ACTIVE and not self._run and not waitsForCutscene() then
			self:_begin(user:getInstance())
		end
	end)
end

return TutorialService
