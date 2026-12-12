--!nonstrict

--[=[
	The Cutscene place: the cutscene, then the tutorial, on the one server
	(OnboardingPhase). Each new player comes here alone, on a server reserved
	for them by the Lobby.

	The cutscene (OnboardingPhase "Cutscene") is this game run without the
	tycoon. Every building -- the tank, the drill, the pipes, the train, the
	grinder -- is bought up to its top level as the server starts, before
	anyone is in (_maxOut), paid for with dollars given for it, so the run's
	dollars are left as they were. The barracks are shown at their top level
	(BarracksService:ShowLevel), nothing of them bought, on the grid the map
	gives them: the cutscene was made over those three rows. And defences
	are put on the grid, all level 1: a full line of fences along its edge
	nearest where the zombies spawn, for them to break through on their way
	in, and behind it an archer tower at each end with two machine guns, two
	canons and a mortar between them (_defenceLine). The zombies come out
	where the Cutscene place had them (the CutsceneZombieSpawn strip,
	NPCService), nearer the base than the tutorial's own spawn.

	All of it is only props, there to be seen: there is no day in the
	cutscene, so nothing of the day's game -- no prompts on the client
	(CutsceneController), no pads (TutorialService holds them all), no bombs
	or totems handed out, the train parked at the station (Park). The gun is
	all a player has: the cutscene's own (ServerStorage.CutsceneGun), put in
	their hand as they spawn and kept there, with no hotbar to put it away
	(_arm). As the cutscene ends, the first zombies are standing at the spawn
	already (WaveConfig.CutsceneStart of the cheapest, NPCService:SpawnStart)
	-- out a few seconds before, held there out of its shots, and let go under
	its black (_letOutStart) -- and the night comes and stays
	(AwaitPlaceholder, GameplayService): zombies after them, slowly more of
	them, and dearer ones as they go (NPCService's cost ladder).

	It ends when they die or the tank falls (GameplayService), never a
	respawn, and the tutorial follows on this same server (ToTutorial): their
	save's CutsceneDone and TutorialDone set together, in the one save (the
	user, 12-09) -- so the Lobby never sends them here again, though one who
	quits before the end comes back -- the screen going
	black (the TutorialSwitch attribute, ReplicatedFirst.Cutscene), and under
	it the world put back as a fresh run's (_resetWorld): the zombies gone,
	every building at its first level, the grid cleared and the barracks at
	their own level, the cutscene's own props out (CUTSCENE_PROPS) and the
	wave sign, kept out of the cutscene, back (HELD_BACK_TAGS). Then the
	tutorial: the phase moved on, a new run from the day (GameplayService,
	through SetRunRestart), the tutorial's first step (TutorialService:
	Activate) and a new character, on whom the tutorial's opening plays
	(SpawnIntroController). From there it is the Tutorial place's game:
	dying, or the tank falling, sends them on to the Lobby.

	  CutsceneService:AwaitPlaceholder()       -- yields; from GameplayService
	  CutsceneService:ToTutorial(player, pause) -- yields; from GameplayService
	  CutsceneService:SetRunRestart(fn)        -- from GameplayService
]=]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Net = shared("Net")
local Data = shared("Data")
local OnboardingPhase = shared("OnboardingPhase")
local DollarsService = shared("DollarsService")
local PetrolService = shared("PetrolService")
local TrainService = shared("TrainService")
local GrindingMachineService = shared("GrindingMachineService")
local BarracksService = shared("BarracksService")
local BarrackConfig = shared("BarrackConfig")
local NPCService = shared("NPCService")
local KillsService = shared("KillsService")
local TutorialService = shared("TutorialService")
local WaveConfig = shared("WaveConfig")
local PlacementGrid = shared("PlacementGrid")
local modelYawCorrection = shared("modelYawCorrection")

-- The defences standing on the grid from the start (_defenceLine), all at
-- LINE_LEVEL: a line of LINE_DEFENCE along the edge nearest where the zombies
-- come from (NPCService's spawn pads), and behind it an archer tower at each
-- end (LINE_ENDS) with LINE_BETWEEN spread out between the two, in that order
-- from one end to the other
local LINE_DEFENCE = "Fence"
local LINE_LEVEL = 1
local LINE_ENDS = "ArcherTower"
local LINE_BETWEEN = { "MachineGun", "Canon", "Mortar", "Canon", "MachineGun" }
local ZOMBIE_SPAWN_TAG = "ZombiePart"
-- The strip the cutscene's zombies come out on instead, where the Cutscene
-- place's own map had its ZombiePart (NPCService)
local CUTSCENE_SPAWN_TAG = "CutsceneZombieSpawn"
-- Where each one's model is under ReplicatedStorage.Assets, at each level (as
-- PlacedDefenceController finds them), to measure it
local DEFENCE_ASSETS = {
	Fence = { folder = "Fences", model = "FenceModel" },
	ArcherTower = { folder = "ArcherTowers", model = "ArcherModel" },
	MachineGun = { folder = "MachineGuns", model = "MachineGunModel" },
	Canon = { folder = "Canons", model = "CanonModel" },
	Mortar = { folder = "Mortars", model = "MortarModel" },
}
-- The longest the defences that shoot wait for the zombies' system to be up:
-- each holds on to it from the moment it stands (Turret), and NPCService only
-- makes it as it starts
local NPC_SYSTEM_WAIT = 15

-- The cutscene's gun: the one Tool in this folder (it was the Cutscene
-- place's StarterPack's, moved here so the tutorial's characters never get
-- it). Kept in the hand (_arm): looked at this often, and a copy given again
-- should the one given go missing, GUN_WAIT after the last
local GUN_FOLDER = "CutsceneGun"
local GUN_CHECK = 0.5
local GUN_WAIT = 5
-- The player carrying something (BarracksService, BarrelService): no gun put
-- back in the hand then (as uiCurtain takes none out)
local CARRYING = { "Carry", "Defence", "Barrel" }
-- [character] = true while _arm keeps its gun in hand
local arming: { [Model]: boolean } = {}

-- The client's word (CutsceneController) that the cutscene is about to end: the
-- first zombies may come out, held where they stand; that it is ending, under
-- its black: they may go; and that it is over: the night -- and the longest the
-- night waits for that. The cutscene runs about 26 seconds, after the map along
-- its camera path has streamed in (up to 6), so this leaves it well enough
-- room: it is only for a client that never says.
local placeholderEnding = Net.Server("Cutscene"):Event("PlaceholderEnding")
local placeholderStarted = Net.Server("Cutscene"):Event("PlaceholderStarted")
local placeholderDone = Net.Server("Cutscene"):Event("PlaceholderDone")
local PLACEHOLDER_WAIT = 90

-- On each player while the screen is black for the switch to the tutorial
-- (ReplicatedFirst.Cutscene fades it in on this, and keeps it up until the
-- tutorial's opening has its own black up), and the seconds it takes to come
-- in (the client's, with a little more)
local SWITCH_ATTRIBUTE = "TutorialSwitch"
-- Short: the screen is black already at the cutscene's death (the user, 12-10: "the black
-- screen is too long"); 0.7 before
local SWITCH_FADE = 0.3

-- The tutorial's character spawned for sure: tried again SPAWN_RETRY later,
-- SPAWN_TRIES times in all, should a LoadCharacter throw or leave them
-- without a new one (as GameplayService spawns them on joining)
local SPAWN_TRIES = 10
local SPAWN_RETRY = 2

-- The cutscene's own props in the map, taken out for the tutorial, found by
-- name anywhere in the workspace: the lid over the mine (the cutscene has no
-- mine to show, and the tutorial's opens under it), the strip its zombies
-- come out on (CUTSCENE_SPAWN_TAG), and the invisible walls that kept the
-- train out of reach in the Cutscene place, over the selling platform's edge
-- and its trench (the user, 12-09: "i want this unreachable by the player
-- during cutscene like it was before (having an invisible wall), and when
-- tutorial starts, that wall should be removed")
local CUTSCENE_PROPS = { "MineCover", "CutsceneZombieSpawn", "CutsceneTrainWall" }

-- The other way round: the map's own pieces kept out of the cutscene, found
-- by tag -- taken out of the workspace as it starts (_holdBack) and put back
-- for the tutorial (_resetWorld). The wave sign (WaveGuiController; the
-- user, 12-08: "the wavegui appears during cutscene, remove it").
local HELD_BACK_TAGS = { "WaveGui" }
-- Where they wait meanwhile, in ServerStorage
local HELD_BACK_FOLDER = "CutsceneHeldBack"

--[=[
	What the tycoon sells that the cutscene shows at its top: the service
	selling each, the upgrade id its button calls, and the config holding its
	levels. The buildings only: the defences are not bought (the tutorial
	unlocks them as it goes), and the barracks are only shown at the top
	(BarracksService:ShowLevel).
]=]
local UPGRADES = {
	{ service = PetrolService, id = "UpgradeStorage", config = shared("TankStorageConfig") },
	{ service = PetrolService, id = "UpgradeDrill1", config = shared("DrillConfig") },
	{ service = PetrolService, id = "UpgradePipes1", config = shared("PipesConfig") },
	{ service = TrainService, id = "UpgradeTrain", config = shared("TrainConfig") },
	{ service = GrindingMachineService, id = "UpgradeGrindingMachine", config = shared("GrindingMachineConfig") },
}

local CutsceneService = {
	-- Whether the placeholder is over, and the threads waiting for it to be
	_placeholderOver = false,
	_waiting = {},
	-- Whether the first zombies have been let out
	_startOut = false,
	-- Whether the switch to the tutorial has begun: once, for everyone here
	_switching = false,
	-- GameplayService's new run from the day (SetRunRestart)
	_runRestart = nil :: (() -> ())?,
}

--[=[
	Every upgrade in UPGRADES bought up to its top level, through the same
	handler its button calls -- so the levels, and what each publishes, all
	come out as if they had been bought one by one. Every level's price is
	given first, and whatever is left over taken back after.
]=]
function CutsceneService:_maxOut()
	local before = DollarsService:GetDollars()
	local budget = 0
	for _, upgrade in UPGRADES do
		for _, tier in upgrade.config.Capacity do
			budget += tier.price or 0
		end
	end
	DollarsService:AddDollars(budget)

	for _, upgrade in UPGRADES do
		local service = upgrade.service
		local reached = nil
		-- Refused once it is at the top; never more tries than it has levels
		for _ = 1, upgrade.config.MaxLevel do
			local level = service[upgrade.id](service)
			if not level then
				break
			end
			reached = level
		end
		if reached ~= upgrade.config.MaxLevel then
			warn(("[Cutscene] %s stopped at level %s of %d"):format(upgrade.id, tostring(reached), upgrade.config.MaxLevel))
		end
	end

	local left = DollarsService:GetDollars() - before
	if left > 0 then
		DollarsService:SpendDollars(left)
	end
end

-- The parts the cutscene's zombies spawn on, as NPCService picks them: its
-- own strip (CUTSCENE_SPAWN_TAG), or with none, the ZombiePart pads -- each
-- tagged part, or a tagged model's PrimaryPart (its parts, should it have none)
local function spawnPads(): { BasePart }
	local pads = {}
	local tag = if #CollectionService:GetTagged(CUTSCENE_SPAWN_TAG) > 0 then CUTSCENE_SPAWN_TAG else ZOMBIE_SPAWN_TAG
	for _, tagged in CollectionService:GetTagged(tag) do
		if tagged:IsA("BasePart") then
			table.insert(pads, tagged)
		elseif tagged:IsA("Model") and tagged.PrimaryPart then
			table.insert(pads, tagged.PrimaryPart)
		else
			for _, d in tagged:GetDescendants() do
				if d:IsA("BasePart") then
					table.insert(pads, d)
				end
			end
		end
	end
	return pads
end

-- How far `point` is, across the ground, from the nearest bit of any of `pads`
local function distanceToPads(point: Vector3, pads: { BasePart }): number
	local best = math.huge
	for _, pad in pads do
		local relative = pad.CFrame:PointToObjectSpace(point)
		local half = pad.Size / 2
		local nearest = pad.CFrame:PointToWorldSpace(Vector3.new(
			math.clamp(relative.X, -half.X, half.X),
			math.clamp(relative.Y, -half.Y, half.Y),
			math.clamp(relative.Z, -half.Z, half.Z)
		))
		local offset = point - nearest
		best = math.min(best, Vector3.new(offset.X, 0, offset.Z).Magnitude)
	end
	return best
end

--[=[
	The model of defence `name` at LINE_LEVEL (DEFENCE_ASSETS), measured as a
	client measures one to place it (placementPreview): how tall it stands,
	and -- turned the way its asset says (modelYawCorrection), in the frame of
	the part it stands in -- the way its length runs and the way its front
	faces. Nil without the model.
]=]
local function measureModel(name: string): (number?, Vector3?, Vector3?)
	local asset = DEFENCE_ASSETS[name]
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = asset and assets and assets:FindFirstChild(asset.folder)
	local holder = folder and folder:FindFirstChild(tostring(LINE_LEVEL))
	local model = holder and holder:FindFirstChild(asset.model)
	if not (model and model:IsA("Model")) then
		warn(("[Cutscene] no model for a level %d %s under ReplicatedStorage.Assets: not put on the grid"):format(
			LINE_LEVEL,
			name
		))
		return nil, nil, nil
	end
	local _, size = model:GetBoundingBox()
	local correction = modelYawCorrection(model)
	local length = if size.X >= size.Z then Vector3.xAxis else Vector3.zAxis
	return size.Y, correction:VectorToWorldSpace(length), correction:VectorToWorldSpace(-Vector3.zAxis)
end

--[=[
	The edge of the grid nearest where the zombies spawn: of each Placeble
	surface's four edges -- a full row of cells down each side of its grid --
	the one whose cells are on average closest to the spawn pads. Its surface;
	its cells in order down it ({ { x, z } }); how many rows deep the grid
	is from it (rows); which axis it runs down
	(alongZ), the row or column it is (at) and which way is in from it
	(inward, +1 or -1); and, in the surface's own space, the way it runs and
	the way out of the grid towards the zombies. Nil with no grid.
]=]
local function nearestEdge(pads: { BasePart })
	local best = nil
	for _, surface in CollectionService:GetTagged(PlacementGrid.TAG) do
		local frame, size = PlacementGrid.getSurfaceFrame(surface)
		if not frame then
			continue
		end
		local countX, countZ = PlacementGrid.getBounds(size)
		if countX < 1 or countZ < 1 then
			continue
		end
		local edges = {
			{ alongZ = true, at = 0, inward = 1, runs = Vector3.zAxis, out = -Vector3.xAxis },
			{ alongZ = true, at = countX - 1, inward = -1, runs = Vector3.zAxis, out = Vector3.xAxis },
			{ alongZ = false, at = 0, inward = 1, runs = Vector3.xAxis, out = -Vector3.zAxis },
			{ alongZ = false, at = countZ - 1, inward = -1, runs = Vector3.xAxis, out = Vector3.zAxis },
		}
		for _, edge in edges do
			local cells, total = {}, 0
			for i = 0, (if edge.alongZ then countZ else countX) - 1 do
				local x = if edge.alongZ then edge.at else i
				local z = if edge.alongZ then i else edge.at
				local cellFrame = PlacementGrid.toWorld(frame, size, x, z)
				if cellFrame then
					table.insert(cells, { x, z })
					total += distanceToPads(cellFrame.Position, pads)
				end
			end
			local average = if #cells > 0 then total / #cells else math.huge
			if not best or average < best.distance then
				edge.surface = surface
				edge.cells = cells
				edge.distance = average
				edge.rows = if edge.alongZ then countX else countZ
				best = edge
			end
		end
	end
	return best
end

-- The low-corner cell of a `span` by `span` block `along` cells down `edge`
-- (0 its first) and `depth` cells in from it (0 on it), as PlaceDefence takes it
local function blockAt(edge, along: number, depth: number, span: number): (number, number)
	local lowX, lowZ = math.huge, math.huge
	for a = along, along + span - 1 do
		for d = depth, depth + span - 1 do
			local across = edge.at + edge.inward * d
			lowX = math.min(lowX, if edge.alongZ then across else a)
			lowZ = math.min(lowZ, if edge.alongZ then a else across)
		end
	end
	return lowX, lowZ
end

-- The quarter turns that face a model's front (`front`) out towards the
-- zombies (`out`) -- and first, for one with a length (`length`) to lay along
-- the line (`runs`), that lay it lengthwise
local function turnsFor(front: Vector3, out: Vector3, length: Vector3?, runs: Vector3?): number
	local bestTurns, bestScore = 0, -math.huge
	for turns = 0, PlacementGrid.TURNS - 1 do
		local turn = PlacementGrid.turnCFrame(turns)
		local score = turn:VectorToWorldSpace(front):Dot(out)
		if length and runs then
			score += math.abs(turn:VectorToWorldSpace(length):Dot(runs)) * 10
		end
		if score > bestScore then
			bestTurns, bestScore = turns, score
		end
	end
	return bestTurns
end

-- Defence `name` put down at LINE_LEVEL with its low corner on `cellX`,
-- `cellZ` of `edge`'s surface, its front out towards the zombies (or laid along
-- the line, `lengthwise`); whatever stops it, said
local function putDown(edge, name: string, cellX: number, cellZ: number, lengthwise: boolean?)
	local height, length, front = measureModel(name)
	if not (height and length and front) then
		return
	end
	local turns = if lengthwise
		then turnsFor(front, edge.out, length, edge.runs)
		else turnsFor(front, edge.out)
	local part, why = BarracksService:PlaceDefence(name, LINE_LEVEL, edge.surface, cellX, cellZ, turns, height)
	if not part then
		warn(("[Cutscene] %s not put on the grid: %s"):format(name, tostring(why)))
	end
end

--[=[
	Yields until the zombies' system is up (NPCService makes it as it starts),
	or NPC_SYSTEM_WAIT has gone by. Whether it is.
]=]
local function awaitNpcSystem(): boolean
	local deadline = os.clock() + NPC_SYSTEM_WAIT
	while os.clock() < deadline do
		local system = NPCService:GetSystem()
		if system and system.QueryNearestFlat then
			return true
		end
		task.wait()
	end
	return false
end

--[=[
	The defences on the grid from the start, all at LINE_LEVEL and all the
	game's own, free and nobody's (BarracksService:PlaceDefence):

	  * A full line of fences (LINE_DEFENCE) on every cell of the edge nearest
	    where the zombies spawn (nearestEdge), each laid along the line, so the
	    zombies meet a wall on their way in. Broken the way any fence is: a
	    zombie that walks into one stops and hits it till it comes down
	    (Chase), and it goes at no hitpoints left (BarracksService).
	  * Behind it, an archer tower (LINE_ENDS) at each end of the line, and
	    LINE_BETWEEN spread evenly between the two, one row back from the
	    fences -- each facing out towards the zombies. One that cannot hit
	    anything near it (a mortar's dead range) is set further back, until the
	    zombies at the fences are beyond it -- or, on a grid too shallow for
	    that, in its back row. The map's grid is three rows deep and a
	    mortar's dead range wants a fourth, so it stands in the third, the
	    zombies right at the fences a little inside its dead range. Asked for
	    the fourth, it was off the grid and not put down at all (12-07).

	The fences go down there and then; the rest, which shoot, once the zombies'
	system is up (awaitNpcSystem), since each holds on to it from the moment it
	stands -- a second or so into the server's start, still before anyone is in.
	Every one of them goes with the cutscene (BarracksService:ResetForTutorial).
]=]
function CutsceneService:_defenceLine()
	local pads = spawnPads()
	if #pads == 0 then
		warn(("[Cutscene] nothing tagged %s: no zombie spawn to put the defences in front of"):format(ZOMBIE_SPAWN_TAG))
		return
	end
	local edge = nearestEdge(pads)
	if not edge then
		warn(("[Cutscene] no %s grid to put the defences on"):format(PlacementGrid.TAG))
		return
	end

	for _, cell in edge.cells do
		putDown(edge, LINE_DEFENCE, cell[1], cell[2], true)
	end

	task.spawn(function()
		if not awaitNpcSystem() then
			warn("[Cutscene] the zombies' system never came up: no towers behind the fences")
			return
		end
		-- Over before the zombies' system came up: nothing more for a cutscene
		-- that has gone
		if not OnboardingPhase.isCutscene() then
			return
		end

		local length = #edge.cells
		local cell = PlacementGrid.CELL_SIZE

		-- An archer tower at each end, one row back
		local span = PlacementGrid.footprintFor(LINE_ENDS)
		for _, along in { 0, length - span } do
			local x, z = blockAt(edge, along, 1, span)
			putDown(edge, LINE_ENDS, x, z)
		end

		-- The rest evenly between them, with equal gaps between each and the
		-- towers either side
		local first, last = span, length - span - 1
		local room = last - first + 1
		for index, name in LINE_BETWEEN do
			local along = first + math.round(index * (room + 1) / (#LINE_BETWEEN + 1)) - 1
			local config = shared(name .. "Config")
			local capacity = config and config.Capacity[LINE_LEVEL]
			local deadRange = capacity and capacity.deadrange or 0
			local footprint = PlacementGrid.footprintFor(name)
			-- Far enough back that the zombies at the fences' outer face are past
			-- its dead range -- but no further than the grid's back row
			local depth = math.max(1, math.ceil((deadRange - cell / 2) / cell))
			depth = math.max(1, math.min(depth, edge.rows - footprint))
			local x, z = blockAt(edge, along, depth, footprint)
			putDown(edge, name, x, z)
		end
	end)
end

-- The cutscene's gun (GUN_FOLDER), or nil, said once
local warnedNoGun = false
local function gunTemplate(): Tool?
	local folder = ServerStorage:FindFirstChild(GUN_FOLDER)
	local gun = folder and folder:FindFirstChildOfClass("Tool")
	if not gun and not warnedNoGun then
		warnedNoGun = true
		warn(("[Cutscene] no Tool in ServerStorage.%s: the cutscene has no gun to give"):format(GUN_FOLDER))
	end
	return gun
end

--[=[
	The cutscene's gun (GUN_FOLDER) in `player`'s hand, and kept there for as
	long as `character` lives and the cutscene lasts: there is no hotbar to
	take it out again (CutsceneController), so whenever it is not in the hand
	while they are alive it is put back -- looked at as anything leaves the
	hand, and every GUN_CHECK besides (the user, 12-07: "make sure that the
	gun always loads"). A copy is given into the Backpack at once, and again
	should it go missing, GUN_WAIT after the last. It cannot be dropped either.
]=]
function CutsceneService:_arm(player: Player, character: Model)
	if arming[character] or not OnboardingPhase.isCutscene() then
		return
	end
	arming[character] = true

	local givenAt = -math.huge
	local gave = false
	local warned: { [string]: boolean } = {}
	local function warnOnce(key: string, message: string)
		if not warned[key] then
			warned[key] = true
			warn(message)
		end
	end

	local function check()
		if not OnboardingPhase.isCutscene() then
			return
		end
		if player.Character ~= character or not character.Parent then
			return
		end
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			return
		end
		for _, attribute in CARRYING do
			if player:GetAttribute(attribute) then
				return
			end
		end

		local template = gunTemplate()
		if not template then
			return
		end
		local backpack = player:FindFirstChildOfClass("Backpack")
		local function isGun(tool: Instance): boolean
			return tool:IsA("Tool") and tool.Name == template.Name
		end

		local held = character:FindFirstChildOfClass("Tool")
		if held then
			if isGun(held) then
				held.CanBeDropped = false
				-- One gun is enough: any other copy in the Backpack goes
				if backpack then
					for _, extra in backpack:GetChildren() do
						if isGun(extra) then
							extra:Destroy()
						end
					end
				end
			end
			return
		end

		local gun: Tool? = nil
		if backpack then
			for _, tool in backpack:GetChildren() do
				if isGun(tool) then
					gun = tool :: Tool
					break
				end
			end
		end
		if not gun then
			local now = os.clock()
			if not backpack or now - givenAt < GUN_WAIT then
				return
			end
			if gave then
				warnOnce("again", ("[Cutscene] %s's gun went missing: given another"):format(player.Name))
			end
			local copy = template:Clone()
			copy.Parent = backpack
			gun = copy
			gave, givenAt = true, now
		end
		if gun then
			gun.CanBeDropped = false
			humanoid:EquipTool(gun)
		end
	end
	local function tryCheck()
		local ok, problem = pcall(check)
		if not ok then
			warnOnce("failed", ("[Cutscene] keeping %s's gun in hand failed: %s"):format(player.Name, tostring(problem)))
		end
	end

	-- As anything leaves the hand: once it has settled where it went -- not on
	-- the way out with a dead or departed character
	local removed = character.ChildRemoved:Connect(function(child)
		if child:IsA("Tool") then
			task.defer(tryCheck)
		end
	end)
	while player.Parent and player.Character == character and OnboardingPhase.isCutscene() do
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health <= 0 then
			break
		end
		tryCheck()
		task.wait(GUN_CHECK)
	end
	removed:Disconnect()
	arming[character] = nil
end

--[=[
	The first zombies, once, standing at the spawn already. `held`, a few
	seconds before the cutscene ends (PlaceholderEnding): out then, but held
	where they stand -- not walking, nothing shooting at them -- and on the
	client lifted out of its shots with the props (propLift), until they are
	dropped in under its black and let go (PlaceholderStarted). Out and
	walking there and then, should they not be out by that.
]=]
function CutsceneService:_letOutStart(held: boolean?)
	-- Not once the switch to the tutorial is under way: a cutscene cut short by
	-- it says it is over too (CutsceneClient)
	if self._switching or not OnboardingPhase.isCutscene() then
		return
	end
	if self._startOut then
		if not held then
			NPCService:ReleaseStart()
		end
		return
	end
	self._startOut = true
	local count = WaveConfig.CutsceneStart or 0
	if count > 0 then
		NPCService:SpawnStart(count, held)
	end
end

function CutsceneService:_placeholderEnded()
	if self._placeholderOver then
		return
	end
	self._placeholderOver = true
	-- The first zombies go with the night at the latest, before it counts them
	self:_letOutStart(false)
	for _, thread in self._waiting do
		task.spawn(thread)
	end
	table.clear(self._waiting)
end

--[=[
	Yields until the cutscene's placeholder is over -- the client says so
	(CutsceneController) -- or PLACEHOLDER_WAIT has gone by without a word.
	At once, every time after.
]=]
function CutsceneService:AwaitPlaceholder()
	if self._placeholderOver then
		return
	end
	table.insert(self._waiting, coroutine.running())
	task.delay(PLACEHOLDER_WAIT, self._placeholderEnded, self)
	coroutine.yield()
end

--[=[
	`fn`, GameplayService's: a new run from the day, called as the tutorial
	starts (ToTutorial). Handed over rather than required: GameplayService
	requires this.
]=]
function CutsceneService:SetRunRestart(fn: () -> ())
	self._runRestart = fn
end

--[=[
	`player` marked as been through the cutscene and the tutorial both, at the
	same time -- their save's CutsceneDone and TutorialDone, set together and
	saved there and then, in the one save (the user, 12-09: "make sure that
	the player has both cutscene and tutorial entries checked at the same
	time"): a player who quits before the next autosave would otherwise be
	sent through the cutscene again. Whoever's TutorialDone this sets is
	still paid the tutorial's Tickets as it ends (TutorialService:OweReward,
	then MarkDone). Nothing when their data never loaded (in Studio without
	data store access, say).
]=]
local function markOnboarded(player: Player)
	local user = Data:get(player.UserId)
	if not user then
		return
	end
	local tutorialNew = not user:get("TutorialDone")
	if user:get("CutsceneDone") and not tutorialNew then
		return
	end
	user:set("CutsceneDone", true)
	user:set("TutorialDone", true)
	if tutorialNew then
		TutorialService:OweReward(player)
	end
	user:save()
end

-- The cutscene's own props taken out of the map (CUTSCENE_PROPS)
local function removeCutsceneProps()
	for _, name in CUTSCENE_PROPS do
		local prop = workspace:FindFirstChild(name, true)
		while prop do
			prop:Destroy()
			prop = workspace:FindFirstChild(name, true)
		end
	end
end

-- The map's pieces kept out of the cutscene (HELD_BACK_TAGS) taken out of the
-- workspace, each to go back where it was (_putBack)
function CutsceneService:_holdBack()
	local folder = ServerStorage:FindFirstChild(HELD_BACK_FOLDER)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = HELD_BACK_FOLDER
		folder.Parent = ServerStorage
	end
	self._heldBack = self._heldBack or {}
	for _, tag in HELD_BACK_TAGS do
		for _, piece in CollectionService:GetTagged(tag) do
			if piece:IsDescendantOf(workspace) then
				table.insert(self._heldBack, { piece = piece, parent = piece.Parent })
				piece.Parent = folder
			end
		end
	end
end

-- Every piece held back put back where it was -- or in the workspace, should
-- that be gone
function CutsceneService:_putBack()
	local heldBack = self._heldBack
	self._heldBack = nil
	for _, held in heldBack or {} do
		local parent = held.parent
		held.piece.Parent = if parent and parent:IsDescendantOf(workspace) then parent else workspace
	end
end

--[=[
	The world put back as a fresh run's, for the tutorial, under the black:
	every zombie gone and the waves back to none (NPCService), the grid
	cleared and the barracks at their own level (BarracksService), the tank,
	drill and pipes (PetrolService), the train (TrainService) and the grinder
	(GrindingMachineService) at their first levels, the cutscene's own props
	out and the map's pieces kept out of it back (_putBack). Each on its own,
	so one failing leaves the rest done.
]=]
function CutsceneService:_resetWorld()
	local steps = {
		{ "zombies", NPCService, "ResetForTutorial" },
		{ "barracks", BarracksService, "ResetForTutorial" },
		{ "petrol", PetrolService, "ResetForTutorial" },
		{ "train", TrainService, "ResetForTutorial" },
		{ "grinder", GrindingMachineService, "ResetForTutorial" },
	}
	for _, step in steps do
		local name, service, method = step[1], step[2], step[3]
		local ok, problem = pcall(service[method], service)
		if not ok then
			warn(("[Cutscene] putting the %s back for the tutorial failed: %s"):format(name, tostring(problem)))
		end
	end
	local ok, problem = pcall(removeCutsceneProps)
	if not ok then
		warn("[Cutscene] taking the cutscene's props out failed: " .. tostring(problem))
	end
	local putBack, notBack = pcall(self._putBack, self)
	if not putBack then
		warn("[Cutscene] putting the map's held-back pieces back failed: " .. tostring(notBack))
	end
end

--[=[
	A new character for `player`, the tutorial's: tried again SPAWN_RETRY
	later, SPAWN_TRIES times in all, until one other than the cutscene's is
	in.
]=]
local function spawnFresh(player: Player)
	local old = player.Character
	for try = 1, SPAWN_TRIES do
		if not player:IsDescendantOf(Players) then
			return
		end
		local ok, problem = pcall(player.LoadCharacter, player)
		if player.Character and player.Character ~= old then
			return
		end
		warn(
			("[Cutscene] %s's tutorial character did not spawn (try %d of %d): %s"):format(
				player.Name,
				try,
				SPAWN_TRIES,
				if ok then "no character" else tostring(problem)
			)
		)
		task.wait(SPAWN_RETRY)
	end
end

--[=[
	The cutscene over -- `player` died, or the tank fell -- and the tutorial
	after it, on this same server, for everyone here: each marked as through
	the cutscene and the tutorial both, in the one save, there and then
	(markOnboarded); `pause` seconds later the screen
	going black (SWITCH_ATTRIBUTE); under it the world put back (_resetWorld),
	the phase moved on, a new run from the day (SetRunRestart's), the
	tutorial's first step for the first of them (TutorialService:Activate),
	and everyone a new character, on whom the tutorial's opening plays
	(SpawnIntroController) --
	its own black taking over from this one. Their kills in the cutscene stay
	theirs for the leaderboard but pay no Tickets (KillsService), as the
	cutscene never did. Once only, and never a respawn in the cutscene.
]=]
function CutsceneService:ToTutorial(player: Player, pause: number)
	if self._switching or not OnboardingPhase.isCutscene() then
		return
	end
	self._switching = true

	for _, each in Players:GetPlayers() do
		markOnboarded(each)
	end

	-- What ended it seen for `pause`, then the black fading in
	task.wait(pause)
	for _, each in Players:GetPlayers() do
		each:SetAttribute(SWITCH_ATTRIBUTE, true)
	end
	task.wait(SWITCH_FADE)

	self:_resetWorld()
	OnboardingPhase.set(OnboardingPhase.TUTORIAL)
	if self._runRestart then
		local ok, problem = pcall(self._runRestart)
		if not ok then
			warn("[Cutscene] the tutorial's run did not start: " .. tostring(problem))
		end
	else
		warn("[Cutscene] no run to start for the tutorial (GameplayService never set one)")
	end

	-- The one taken through it: whoever ended the cutscene, if still here,
	-- else the first in
	local everyone = Players:GetPlayers()
	local first = if player:IsDescendantOf(Players) then player else everyone[1]
	for _, each in everyone do
		KillsService:ClearGameKills(each.UserId)
	end
	if first then
		local ok, problem = pcall(TutorialService.Activate, TutorialService, first)
		if not ok then
			warn("[Cutscene] the tutorial did not start: " .. tostring(problem))
		end
	end

	-- A frame for the phase to reach the clients ahead of the characters
	task.wait()
	for _, each in everyone do
		task.spawn(function()
			spawnFresh(each)
			each:SetAttribute(SWITCH_ATTRIBUTE, nil)
		end)
	end
end

function CutsceneService:onInit() end

function CutsceneService:onStart()
	-- Only the cutscene's: a server starting in the tutorial (Studio's
	-- StartPhase) has none of it, nor its props
	if not OnboardingPhase.isCutscene() then
		removeCutsceneProps()
		return
	end

	-- The wave sign out of it, before anyone is in
	self:_holdBack()
	self:_maxOut()
	-- The barracks model at their top, on the grid as the map gives it
	BarracksService:ShowLevel(BarrackConfig.MaxLevel)

	-- On the grid before anyone is in: the fences the zombies meet first, and
	-- the towers behind them
	self:_defenceLine()

	task.spawn(TrainService.Park, TrainService)

	-- Every character spawned in the cutscene with its gun in hand
	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character)
			task.spawn(self._arm, self, player, character)
		end)
		if player.Character then
			task.spawn(self._arm, self, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		task.spawn(watch, player)
	end

	placeholderEnding:On(function()
		self:_letOutStart(true)
	end)
	placeholderStarted:On(function()
		self:_letOutStart(false)
	end)
	placeholderDone:On(function()
		self:_placeholderEnded()
	end)
end

return CutsceneService
