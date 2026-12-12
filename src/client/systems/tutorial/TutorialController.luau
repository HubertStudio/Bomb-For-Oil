--!nonstrict

--[=[
	The tutorial on the player's screen: the panel saying what to do, and the
	dotted path from the player to where (the steps are TutorialService's).

	THE STEP is the TutorialStep attribute on the LocalPlayer, an Id from
	TutorialConfig.Steps; nil is no tutorial, or one that is over. Nothing
	shows until the spawn intro is over (SpawnIntroController:OnDone).

	THE PANEL is TutorialPanel's: the GuiObject with a UI_TAG of "Tutorial"
	(UIController), and a TextLabel in it the step's goal is written on --
	the one named Body, or else the first one there is -- a letter at a time
	(_typeOut): one goal, five words at most, the arrow to it this module's
	(the user, 12-10). A Title and a Progress label are filled too, should it
	have them. It shows while there is a step. A goal met (WIN_ATTRIBUTE, the
	server's) is a small win on it -- the panel's Win, a tick or the dollars
	made, with its sound -- for WIN_HOLD before the next goal (_showWin).

	THE PATH runs from the player to the middle of what the step is about --
	for an oil pocket buried in the rock, to the open air over it, on top of
	whatever covers it: never into the rock, nor through it -- and from
	outside the mine, through its way in on the way there (MINE_ENTRANCE_TAG).

	  Straight, whenever that can be seen from where the player is: one ray,
	  which goes through anything see-through, and anything that moves.

	  Around, only when it cannot be seen -- and not just for a moment, walking
	  past a post (OUT_OF_SIGHT): PathfindingService's way there on foot, asked
	  for its corners and nothing else, lifted to the height the path runs at,
	  and pulled tight, from each corner straight on to the furthest one in
	  sight and to the target as soon as it is. Never more often than
	  PLAN_COOLDOWN, and on a thread of its own. The corners are rounded off
	  as it is drawn.

	  Kept up as the player goes: a corner dropped as soon as the one after it
	  is in sight, and straight to the target as soon as that is. Only found
	  again once the corner ahead is lost from sight, or the target has moved.

	It is drawn as glowing gold arrowheads flowing towards the target, each one
	turned to the camera as far as it can be while it points the way
	(arrowhead), with a bigger one over the target pointing down at it. The
	arrows are a fixed set, made once and moved together every frame
	(BulkMoveTo), and measured back from the target, so they stay where they
	are as the player walks.

	It only goes once the thing is being dealt with: outlined for its prompt
	(PromptHighlightController), or a prompt being held. An arrow between the
	player and a pocket can hide the pocket's prompt -- Roblox wants a clear
	line of sight to it -- and a hold would be lost half way.
]=]

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Net = shared("Net")
local UIController = shared("UIController")
local GameHud = shared("GameHud")
local tutorialSpotlight = shared("tutorialSpotlight")
local tutorialScreens = shared("tutorialScreens")
local tutorialSlowMotion = shared("tutorialSlowMotion")
local tutorialGesture = shared("tutorialGesture")
local tutorialReset = shared("tutorialReset")
local tutorialCompass = shared("tutorialCompass")
local tutorialBuildSpot = shared("tutorialBuildSpot")
local tutorialRowGuide = shared("tutorialRowGuide")
local tutorialZone = shared("tutorialZone")
local gridOverlay = shared("gridOverlay")
local UiTouchButton = shared("UiTouchButton")
local viewportOrigin = shared("viewportOrigin")
local NotificationController = shared("NotificationController")
local worldClock = shared("worldClock")
-- The upgrade tree's service, required when a perk's button is first looked
-- for (perkButton), never at load. It lays the whole tree out the moment it
-- is first required, from the perk list as it is then -- and this module
-- loads before UpgradeTreeController, which changes that list first (Bullet
-- Power after Gun Tier II, no Close node, Health under the middle, no Bomb
-- Tier past the mine's last layer): required here at load, none of it took.
local function perkTreeService()
	return require(ReplicatedStorage.PerkTree.PerkTreeService)
end
local SpawnIntroController = shared("SpawnIntroController")
local PromptHighlightController = shared("PromptHighlightController")
local trainSell = shared("trainSell")
local TutorialConfig = shared("TutorialConfig")
local GunTierConfig = shared("GunTierConfig")
local PipesConfig = shared("PipesConfig")
local PlacementGrid = shared("PlacementGrid")
local isLocalPlayerDead = shared("isLocalPlayerDead")

local LocalPlayer = Players.LocalPlayer

local STEP_ATTRIBUTE = "TutorialStep"
-- On the player: the step whose goal was just met, the server's, as
-- "<Id>#<count>#<dollars made>" -- set before the step after it is
-- (TutorialService:_tellWin)
local WIN_ATTRIBUTE = "TutorialWin"
-- Seconds a goal met shows its tick, or its dollars, before the next goal
local WIN_HOLD = 0.8
local UI_TAG = "Tutorial"
-- Told the server once a step's words are all out: the step starts then
-- (TutorialService)
local stepRead = Net.Client("Tutorial"):Event("StepRead")
-- Told the server when a SlowMotion step starts and stops being shown: the
-- world is slowed meanwhile (TutorialService)
local slowMotion = Net.Client("Tutorial"):Event("SlowMotion")
-- On the player while aim is held with a blaster out (BlasterController)
local AIM_HELD_ATTRIBUTE = "AimHeld"
-- On the workspace: how many zombies are still to kill, out or to come
-- (NPCService) -- going down only as they die
local ZOMBIES_LEFT_ATTRIBUTE = "ZombiesLeft"
-- The world bar's button back up out of the mine (MiningController's action
-- in GameHud.World's row)
local BASE_BUTTON = "GoToBase"
-- On the player while a OneAtATime step is on: no line dragged along the
-- grid, one defence at a time (placementPreview)
local ONE_AT_A_TIME_ATTRIBUTE = "PlaceOneAtATime"
-- On the player while a defence is carried (BarracksService)
local DEFENCE_ATTRIBUTE = "Defence"
-- The button that drops a carried defence, selling it back: DefenceController's
-- action in the world bar's row (GameHud.World)
local DROP_BUTTON = "DropDefence"
-- On the player, local: the Drop button held back, and its X key, till the
-- step that teaches it -- no fence sold off before the wall is up
-- (DefenceController)
local DROP_HELD_ATTRIBUTE = "DefenceDropHeld"
-- On the workspace, where the tutorial's own pocket is: gone to while no
-- pocket has come in yet (_pocketTarget)
local POCKET_ATTRIBUTE = "TutorialPocket"
local POCKET_TAG = "PetrolPocket"
-- On what a step's Zone names, on this client: the box it opens in -- the
-- Calculator's, the upgrade tree's (UpgradeTreeController)
local ZONE_CFRAME_ATTRIBUTE = "TreeZoneCFrame"
local ZONE_SIZE_ATTRIBUTE = "TreeZoneSize"

-- What Gun Tier 2 costs: the bones the Bones progress counts up to
local BONES_GOAL = GunTierConfig.Capacity[1].price

-- The hose machine on its marker (MiningController), and its boards
-- (ModelUpgradePanel): the parts named so in it, each drawn on its face
-- turned out of the machine, by a SurfaceGui named so (PipesBoard)
local HOSES_TAG = "Hoses"
-- How much a pocket's distance off the hoses' Z counts against it, beside
-- the walk to it, in picking the one to point at (_pocketModel)
local HOSE_Z_WEIGHT = 3
local BOARD_PART = "UpgradePanel"
local BOARD_GUI = "UpgradePanelGui"
-- On the player while the way back to the oil is up, one more pipe bought
-- (TutorialService's ConnectPipe): the pocket they held on, by its name --
-- the path goes to it rather than the nearest
local PIPE_POCKET_ATTRIBUTE = "TutorialPipePocket"
-- On the player while the first more pipe is free to them (TutorialService)
local FREE_PIPE_ATTRIBUTE = "TutorialFreePipe"

--[=[
	What one more pipe costs -- the pipes' next level, as the hose machine's
	board sells it (PipesConfig, NumberOfPipes; nothing for the first while it
	is free to the player, FREE_PIPE_ATTRIBUTE) -- and the dollars there are.
	No price at the last level.
]=]
local function pipePrice(): (number?, number)
	local pipes = tonumber(workspace:GetAttribute("NumberOfPipes")) or PipesConfig.Init
	local tier = PipesConfig.Capacity[pipes - PipesConfig.Init + 1]
	local price = tier and tonumber(tier.price)
	if price and pipes <= PipesConfig.Init and LocalPlayer:GetAttribute(FREE_PIPE_ATTRIBUTE) == true then
		price = 0
	end
	return price, tonumber(workspace:GetAttribute("Dollars")) or 0
end

-- Satchel's screen and its hotbar, which is inside it (BackpackGui.Backpack.
-- Hotbar): each slot a button with the tool's name on its ToolName label and
-- its key on its Number label (HotbarViewportController)
local SATCHEL_GUI = "BackpackGui"
local HOTBAR = "Hotbar"
-- The hud the Day/Night and SkipWave buttons are in (DayNightController), and
-- the aim dot (DotController)
local DAY_NIGHT_UI = "DayNight"
-- The Day/Night button: one, START NIGHT by day and START DAY by night
-- (GameHud.World.Main)
local DAY_NIGHT_BUTTON = "DayNightButton"
local DOT_UI = "Dot"
-- Where the messages come up (NotificationController)
local NOTIFICATIONS_UI = "NotificationFrame"
-- The wallet, the player's dollars and bones side by side on tiles of their
-- own, Cash and Bones (GameHud; DollarsController, GrindingMachineController).
-- The oil is on the oil tank card under it (STATS_UI: PetrolController).
local PETROL_DOLLARS_UI = "PetrolDollars"
local STATS_UI = "Stats"
-- The player card, armour on it with health (HealthController, ArmourController)
local PLAYER_UI = "Health"
-- How long the panel is waited for: the old screen it may be built in comes in
-- with the character, and the HUD keeps it from there (GameHud)
local PANEL_WAIT = 20
-- The screen with the line under the dot -- the prompt's action, "Sell" -- and
-- the hold ring on it (PromptHighlightController), and the least the round
-- hole round the dot is across when a hold is to be made: the ring, and room
local PROMPT_SCREEN = "PromptMessage"
local HOLD_HOLE = 64
-- A step with the ThrowHelp spotlight (ThrowBomb): this long into it with the
-- bomb still in hand, how to throw it is shown -- the THROW button lit on a
-- touch screen, the aim dot on a mouse (the user, 12-10: "show them how to
-- throw bombs"; one in twelve were leaving there)
local THROW_HELP_AFTER = 12
-- How long the world stays slowed after a SlowMotion step stops being shown:
-- over the moment between its words being out and its spotlight coming up
local SLOW_LINGER = 0.75
-- Said once in the output, should what a spotlight is for not turn up in this
-- long
local MISSING_WARN = 5
-- Holding something a step's target cannot be used with is pointed out from
-- this near the target on: about where its prompt can be used from
local HANDS_REACH = shared("PromptConfig").MaxDistance + 10

-- ── the look ─────────────────────────────────────────────────────────

-- Glowing arrowheads along the way, pointing on towards the target, this far
-- apart: each this long from its back to its tip, this wide across its back
-- and this thin
local ARROW_SPACING = 2.4
local ARROW_LENGTH = 0.9
local ARROW_WIDTH = 1
local ARROW_THICKNESS = 0.05
local ARROW_COLOR = Color3.fromRGB(255, 214, 102)
local ARROW_TRANSPARENCY = 0.15
-- How many there are: past that, only the part of the path nearest the
-- player is drawn
local POOL = 64
-- Studs a second they flow towards the target
local PATH_FLOW_SPEED = 6
-- Where the path starts, from the middle of the character, and how far along
-- its first arrow is; and how far short of the middle of the thing its last
local START_DROP = Vector3.new(0, -0.5, 0)
-- Where the eyes are from the middle of the character, should it have no Head
local EYE_RISE = Vector3.new(0, 1.5, 0)
local START_AHEAD = 2.5
local END_SHORT = 2
-- With none of the path on screen for this long, the compass comes up
-- (tutorialCompass), pointing at where the path is this far along from the
-- player. On screen is this share of the short side inside its edges.
local COMPASS_AFTER = 0.35
local COMPASS_AHEAD = 6
local SCREEN_INSET = 0.05
-- Shorter than this, only the marker shows
local NEAR = 5
-- Where a bar waits while it is not needed: far over the map (under it, past
-- FallenPartsDestroyHeight, is no place to keep anything)
local HIDDEN = CFrame.new(0, 10000, 0)

-- Over the target, a bigger arrowhead pointing down at it, bobbing this far
-- this often
local MARKER_LENGTH = 1.4
local MARKER_WIDTH = 1.8
local MARKER_THICKNESS = 0.1
local MARKER_BOB = 0.5
local MARKER_BOB_SPEED = 1.2
-- How far over the top of what it points at
local MARKER_LIFT = 2
-- A pocket's path ends in the open air, never in the rock: this far over the
-- top of whatever covers it (_coverOf) -- the mine's rock as dug so far, its
-- walls, or the pocket itself once uncovered -- the ball this far over that.
-- Looked for straight down from this far over the top of the mine.
local COVER_PATH_LIFT = 1.5
local COVER_MARKER_LIFT = 3
local COVER_PROBE = 40
-- What can cover a pocket: the mine's layers (MineGenerator's _MINE), and its
-- walls and floor (GeneratedMine)
local COVER_FOLDERS = { "_MINE", "GeneratedMine" }
-- A blueprint on the grid (BuildSpot) has its pillar of light instead
-- (tutorialBuildSpot), and the arrows give way to the guide on the screen once
-- it is on the screen and nearer than this along the path
local BUILD_PATH_UNTIL = 25
-- While a step's blueprints are up (BuildSpot), the grid is only a small pool
-- this many cells across each way round the aimed square, with no deck under
-- it (gridOverlay's pool) -- not the whole platform and its lines
local BUILD_GRID_POOL = 3.5

-- The pocket the path goes to, lit up through the rock it is buried in: its
-- fill breathing between these two transparencies this many times a second,
-- the outline full on
local POCKET_FILL_FAINT = 0.85
local POCKET_FILL_STRONG = 0.45
local POCKET_GLOW_SPEED = 0.8
-- The hose machine lit up the same while the path goes to its board
-- (PipesBoard), till the player is this near the board: read and pressed
-- through the glow otherwise
local GLOW_NEAR = 14

-- ── the way ──────────────────────────────────────────────────────────

-- Looked through as if they were not there: what moves. Not the mine's rock:
-- a pocket's path ends over it in the open air (_pocketTarget), and no path
-- runs through it -- one that would goes round instead
local SEE_THROUGH_FOLDERS = { "Zombies", "BoneRewards" }
-- Nothing to stand on in these either
local NOT_GROUND_FOLDERS = { "Zombies", "BoneRewards" }
-- At least this see-through, a part does not hide what is behind it; one
-- look goes through at most this many of them
local SEE_THROUGH = 0.9
local MAX_SEE_THROUGH = 4
-- Out of sight this many looks in a row before a way around is found
local OUT_OF_SIGHT = 2
-- PathfindingService: a player-sized walker, and only the corners of its way
local AGENT = {
	AgentRadius = 2,
	AgentHeight = 5,
	AgentCanJump = true,
	WaypointSpacing = math.huge,
}
-- Never more often than this, in seconds, and this much later again after one
-- that found no way at all
local PLAN_COOLDOWN = 0.75
local PLAN_FAILED_WAIT = 2.5
-- Pulling a found way tight looks this many corners ahead of each, and lets a
-- frame go by every this many looks
local PULL_AHEAD = 6
local PULL_BUDGET = 16
-- A target that has moved this far since its way was found is found again
local GOAL_MOVE = 5
-- Corners are rounded off to at most this radius, and at most this share of
-- either side of them, a point every this much of the turn
local ROUND_RADIUS = 3
local ROUND_SHARE = 0.45
local ROUND_STEP = math.rad(15)
-- Every how many seconds the target is looked up and the way kept up
local UPDATE_INTERVAL = 0.15
-- Where the ground is looked for: down this far under the point looked from
local MAX_DROP = 6
-- How far out from the side of a thing the walking there ends, beside it
local CLEARANCE = 3
-- The mine's rim stands higher than its rock: looked for from this far up
local RIM_PROBE_UP = 30
-- The pocket the path goes to is kept till another is this many studs nearer
-- (_pocketModel): two about as near do not have it flick between them
local POCKET_SWITCH = 10
--[=[
	The way into the mine (the user, 11-17: "the arrow tutorial should always
	go through the mine"): a part in the map tagged MINE_ENTRANCE_TAG filling
	the gate's passage -- its front (LookVector) facing into the mine, its
	middle at about the character's middle, see-through and not collidable.
	A path to a pocket from outside goes in at its back face and out at its
	front, then on to the pocket (_gateWay). Inside -- past its front, no
	further than GATE_SIDE_SLACK out to either side of it, or within
	MINE_RIM_MARGIN of the mine's pit -- it goes as it always has.
]=]
local MINE_ENTRANCE_TAG = "TutorialMineEntrance"
local GATE_SIDE_SLACK = 12
local MINE_RIM_MARGIN = 20

-- What hides one thing from another: whatever is solid and not see-through
local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude
sightParams.RespectCanCollide = true

-- What is stood on
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.RespectCanCollide = true

local function sign(value: number): number
	return if value < 0 then -1 else 1
end

-- The ground under `position`, looked for from `up` studs over it; nil for
-- none within MAX_DROP under it
local function groundUnder(position: Vector3, up: number): Vector3?
	local hit = workspace:Raycast(position + Vector3.new(0, up, 0), Vector3.new(0, -(up + MAX_DROP), 0), groundParams)
	return hit and hit.Position
end

-- Whether `b` can be seen from `a`
local function sees(a: Vector3, b: Vector3): boolean
	local from = a
	for _ = 1, MAX_SEE_THROUGH do
		local span = b - from
		if span.Magnitude < 0.05 then
			return true
		end
		local hit = workspace:Raycast(from, span, sightParams)
		if not hit then
			return true
		end
		if hit.Instance.Transparency < SEE_THROUGH then
			return false
		end
		-- Through it, and on from just inside
		from = hit.Position + span.Unit * 0.05
	end
	return false
end

-- `corner`, between `before` and `after`, onto `out`, rounded off: a curve from
-- a little before it to a little after it, the corner pulling it round
local function addRounded(out: { Vector3 }, before: Vector3, corner: Vector3, after: Vector3)
	local inSpan, outSpan = corner - before, after - corner
	local inLength, outLength = inSpan.Magnitude, outSpan.Magnitude
	local turn = 0
	if inLength > 1e-3 and outLength > 1e-3 then
		turn = math.acos(math.clamp(inSpan:Dot(outSpan) / (inLength * outLength), -1, 1))
	end
	if turn < ROUND_STEP then
		table.insert(out, corner)
		return
	end

	local radius = math.min(ROUND_RADIUS, inLength * ROUND_SHARE, outLength * ROUND_SHARE)
	local from = corner - inSpan * (radius / inLength)
	local to = corner + outSpan * (radius / outLength)
	local steps = math.ceil(turn / ROUND_STEP)
	for step = 0, steps do
		local t = step / steps
		local u = 1 - t
		table.insert(out, from * (u * u) + corner * (2 * u * t) + to * (t * t))
	end
end

local function boundsOf(instance: Instance): (CFrame?, Vector3?)
	if instance:IsA("Model") then
		return instance:GetBoundingBox()
	elseif instance:IsA("BasePart") then
		return instance.CFrame, instance.Size
	end
	return nil, nil
end

-- The stand drawn on a defence's spot -- the model placeDefenceStand marks
-- with its pickup reach -- or else the spot's own part, while none is
-- drawn on it yet (FenceStand)
local function standOn(spot: Instance): Instance?
	for _, child in spot:GetChildren() do
		if child:IsA("Model") and child:GetAttribute("PickupReach") ~= nil then
			return child
		end
	end
	return spot:FindFirstChild("Part")
end

local function firstTagged(tag: string): Instance?
	for _, instance in CollectionService:GetTagged(tag) do
		if instance:IsDescendantOf(workspace) then
			return instance
		end
	end
	return nil
end

-- Whatever in workspace[folderName] is nearest `from`
local function nearestIn(folderName: string, from: Vector3): Instance?
	local folder = workspace:FindFirstChild(folderName)
	if not folder then
		return nil
	end

	local best, bestDistance = nil, math.huge
	for _, child in folder:GetChildren() do
		if child:IsA("Model") or child:IsA("BasePart") then
			local distance = (child:GetPivot().Position - from).Magnitude
			if distance < bestDistance then
				best, bestDistance = child, distance
			end
		end
	end
	return best
end

local TutorialController = {
	-- The step on screen, from TutorialConfig.Steps; nil for none
	_step = nil,
	-- The Studio-built panel, and its labels
	_panel = nil,
	_title = nil,
	_body = nil,
	_progress = nil,
	-- Bumped for every step's words, so the last step's typing stops
	_typing = 0,
	-- The step's words are all out: no path and no spotlight before
	_ready = false,
	-- The hud the Day/Night and SkipWave buttons are in, and the aim dot: kept
	-- on screen while the rest of the HUD is put away -- and the messages, for
	-- the errors
	_dayNightHud = nil,
	_dot = nil,
	-- Over the step's target where it is on the screen, unseen, for the Hold
	-- spotlight on a touch screen in third person, which has no dot (_holdMark)
	_mark = nil,
	_notifications = nil,
	-- Which of SPOTLIGHTS is up, nil for none
	_spotlightKind = nil,
	-- A hold has gone through on the step's target: no more saying to hold
	_heldOnce = false,
	-- Whether the server was last told the world is to be slowed, and when a
	-- SlowMotion step was last seen being shown
	_slowMotion = false,
	_shownAt = -math.huge,
	-- How many zombies were left as this step came (NPCService's ZombiesLeft):
	-- fewer since, and one has gone down through it
	_leftAtStep = nil,
	-- How far into TutorialConfig.Steps the player has come: what the steps up
	-- to there bring back of the HUD (Reveal) stays, should one send them back
	_reached = 0,

	-- What the step points at, looked up every UPDATE_INTERVAL: { object,
	-- centre, marker, foot, live } -- the thing, its middle, where the ball
	-- goes, and where it is walked to; live for what moves, followed every
	-- frame. Nil for nothing.
	_target = nil,
	-- The corners the path goes round on its way, at the height it runs at;
	-- none when the target is in sight
	_corners = {},
	-- How many looks in a row the target has been out of sight
	_outOfSight = 0,
	-- Where the target's middle was when the corners were found
	_routedTo = nil,
	-- The points of the way into the mine the path goes through after its
	-- corners (_gateWay), or nil; the corners and those together, for the
	-- drawing; and whether it has been said that no way in is marked
	_via = nil,
	_waypoints = {},
	_warnedGate = false,

	-- A way being found on its thread, and when the last one was asked for
	_planning = false,
	_plannedAt = -math.huge,
	-- Bumped with every step, so a way found for the last one is dropped
	_token = 0,

	-- How far the arrows have flowed, in studs
	_flow = 0,
	-- Seconds none of the path has been on screen for (the compass)
	_unseenFor = 0,
	-- The pocket the path goes to (_pocketModel), and what lights it up
	-- (_lightPocket)
	_pocket = nil,
	_pocketHighlight = nil,

	_folder = nil,
	-- Every arrow there is, { left, right } bars each
	_arrows = {},
	-- The arrows out on the path, and which frame each was last out in
	_shownSlots = {},
	_spareSlots = {},
	_shownIn = {},
	_frame = 0,
	-- Worked in every frame, cleared rather than made again: the path's
	-- points, how far along it each is, and what BulkMoveTo is handed
	_points = {},
	_along = {},
	_moveParts = {},
	_moveCFrames = {},
	-- What the casts leave out, filled again every update
	_groundExclude = {},
	_sightExclude = {},
	-- The arrowhead over the target, { left, right } halves
	_marker = nil,
	_agent = nil,
}

-- ── the target ───────────────────────────────────────────────────────

--[=[
	What the casts leave out. Under foot: nobody's character, nothing moving,
	none of the path. In the way of the eye: none of that either, nor the
	mine -- and, once it is known (_seeInto), the thing the path goes to.
]=]
function TutorialController:_refreshFilters(root: BasePart)
	local ground = self._groundExclude
	table.clear(ground)
	table.insert(ground, self._folder)
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ground, player.Character)
		end
	end
	for _, name in NOT_GROUND_FOLDERS do
		local folder = workspace:FindFirstChild(name)
		if folder then
			table.insert(ground, folder)
		end
	end

	local sight = self._sightExclude
	table.clear(sight)
	table.move(ground, 1, #ground, 1, sight)
	for _, name in SEE_THROUGH_FOLDERS do
		local folder = workspace:FindFirstChild(name)
		if folder then
			table.insert(sight, folder)
		end
	end

	groundParams.FilterDescendantsInstances = ground
	sightParams.FilterDescendantsInstances = sight
	groundParams.CollisionGroup = root.CollisionGroup
	sightParams.CollisionGroup = root.CollisionGroup
end

-- The thing the path goes to, looked into rather than at: the path ends
-- inside it
function TutorialController:_seeInto(object: Instance?)
	if object then
		table.insert(self._sightExclude, object)
		sightParams.FilterDescendantsInstances = self._sightExclude
	end
end

--[=[
	The ground at the foot of `cframe`/`size` nearest `from`, where walking
	there ends: just outside it, beside it -- or, "edge", the nearest of it
	that is still on it, for what is walked onto (a pad, the grid, the ground
	barrels are sold on, a bone).
]=]
local function footOf(cframe: CFrame, size: Vector3, from: Vector3, how: string?): Vector3
	local half = size / 2
	local localFrom = cframe:PointToObjectSpace(from)
	local x = math.clamp(localFrom.X, -half.X, half.X)
	local z = math.clamp(localFrom.Z, -half.Z, half.Z)

	if how ~= "edge" then
		-- Out of the side the player is coming from, clear of it
		local away = Vector3.new(localFrom.X - x, 0, localFrom.Z - z)
		if away.Magnitude < 0.01 then
			-- Already over it: out of its nearest side
			if half.X - math.abs(x) < half.Z - math.abs(z) then
				x = sign(x) * half.X
				away = Vector3.new(sign(x), 0, 0)
			else
				z = sign(z) * half.Z
				away = Vector3.new(0, 0, sign(z))
			end
		end
		local out = away.Unit * CLEARANCE
		x += out.X
		z += out.Z
	end

	local foot = cframe:PointToWorldSpace(Vector3.new(x, -half.Y, z))
	return groundUnder(foot, 2.5) or foot
end

--[=[
	How deep this player's bombs dig: the bottom of the deepest layer they
	break (BombTier, MiningService), off the mine's spec (MineState) -- the
	layers laid down from the top of the pit, each its ThicknessY under the
	last. Nil with no spec to read it off.
]=]
local function diggableFloor(): number?
	local state = ReplicatedStorage:FindFirstChild("MineState")
	local top = state and state:GetAttribute("TopStartPos")
	local layers = state and state:FindFirstChild("Layers")
	if typeof(top) ~= "Vector3" or not layers then
		return nil
	end
	local floor = top.Y
	for index = 1, tonumber(LocalPlayer:GetAttribute("BombTier")) or 1 do
		local layer = layers:FindFirstChild(tostring(index))
		if not layer then
			break
		end
		floor -= tonumber(layer:GetAttribute("ThicknessY")) or 0
	end
	return floor
end

-- Whether `point` is within `margin` studs of the mine's pit, walls and all,
-- across the ground. False with no spec to go by.
local function nearPit(point: Vector3, margin: number): boolean
	local state = ReplicatedStorage:FindFirstChild("MineState")
	local top = state and state:GetAttribute("TopStartPos")
	if typeof(top) ~= "Vector3" then
		return false
	end
	local wall = tonumber(state:GetAttribute("WallThickness")) or 0
	local halfX = (tonumber(state:GetAttribute("SizeX")) or 0) / 2 + wall + margin
	local halfZ = (tonumber(state:GetAttribute("SizeZ")) or 0) / 2 + wall + margin
	return math.abs(point.X - top.X) <= halfX and math.abs(point.Z - top.Z) <= halfZ
end

-- [pocket] = half its widest side, measured the first time it is looked at:
-- one not on a hose is never drained, so never shrinks
local pocketRadius = setmetatable({}, { __mode = "k" })

--[=[
	Whether `point` is over the mine's pit, walls and all (MineState): a
	pocket's middle, to tell one in the mine from anything else that carries
	the tag. True with no spec to go by.
]=]
local function overPit(point: Vector3): boolean
	local state = ReplicatedStorage:FindFirstChild("MineState")
	local top = state and state:GetAttribute("TopStartPos")
	if typeof(top) ~= "Vector3" then
		return true
	end
	local wall = tonumber(state:GetAttribute("WallThickness")) or 0
	local halfX = (tonumber(state:GetAttribute("SizeX")) or 0) / 2 + wall
	local halfZ = (tonumber(state:GetAttribute("SizeZ")) or 0) / 2 + wall
	return math.abs(point.X - top.X) <= halfX and math.abs(point.Z - top.Z) <= halfZ
end

-- Whether the player stands over the mine, its walls and all: where the bomb's throw is shown
-- (the user, 12-10: "the throw bomb click thing, should be visible only when he reaches the mine")
local function atTheMine(): boolean
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root ~= nil and overPit(root.Position)
end

--[=[
	The pocket the path goes to: the one nearest `from` -- to its face, not its
	middle -- of those not on a hose yet whose middle the player's bombs can dig
	down to (diggableFloor), the tutorial's own near the top of the mine among
	them. Only pockets in the mine: the tag is on the pocket template too
	(ReplicatedStorage.Assets.Petrol), every pocket a copy of it, and the
	template stands wherever it was built. Kept while no other is
	POCKET_SWITCH studs nearer. The one held on for want of a pipe first,
	while the way back to it is up (PIPE_POCKET_ATTRIBUTE).
]=]
function TutorialController:_pocketModel(from: Vector3): Instance?
	-- Still there, with no pipe on it
	local wanted = LocalPlayer:GetAttribute(PIPE_POCKET_ATTRIBUTE)
	if type(wanted) == "string" then
		for _, model in CollectionService:GetTagged(POCKET_TAG) do
			if
				model.Name == wanted
				and model:IsA("Model")
				and model:IsDescendantOf(workspace)
				and model:GetAttribute("Hose") == nil
			then
				self._pocket = model
				return model
			end
		end
	end

	local floor = diggableFloor()
	-- The hoses' line: the hose machine's Z, for pockets along it first
	local hoses = firstTagged(HOSES_TAG)
	local hoseZ = if hoses and hoses:IsA("Model") then hoses:GetPivot().Position.Z
		elseif hoses and hoses:IsA("BasePart") then hoses.Position.Z
		else nil
	local nearest, nearestAway = nil, math.huge
	local keptAway = math.huge
	for _, model in CollectionService:GetTagged(POCKET_TAG) do
		if not model:IsA("Model") or not model:IsDescendantOf(workspace) or model:GetAttribute("Hose") ~= nil then
			continue
		end
		local middle = model:GetPivot().Position
		if (floor and middle.Y < floor) or not overPit(middle) then
			continue
		end
		local radius = pocketRadius[model]
		if not radius then
			local extents = model:GetExtentsSize()
			radius = math.max(extents.X, extents.Y, extents.Z) / 2
			pocketRadius[model] = radius
		end
		local away = math.max((middle - from).Magnitude - radius, 0)
		-- As close to the hoses' Z as can be (the user, 12-10: "the petrol
		-- pockets in the tutorial should also consider to be as close as
		-- possible to the Hoses Z axis"): every stud off it counts
		-- HOSE_Z_WEIGHT studs of the walk
		if hoseZ then
			away += HOSE_Z_WEIGHT * math.abs(middle.Z - hoseZ)
		end
		if away < nearestAway then
			nearest, nearestAway = model, away
		end
		if model == self._pocket then
			keptAway = away
		end
	end

	if keptAway - nearestAway >= POCKET_SWITCH or keptAway == math.huge then
		self._pocket = nearest
	end
	return self._pocket
end

-- What covers a pocket, and the pocket itself: all that is looked down at
local coverParams = RaycastParams.new()
coverParams.FilterType = Enum.RaycastFilterType.Include

--[=[
	The top of whatever covers the pocket `model`, whose middle is `middle`:
	the mine's rock over it as dug so far -- or its walls, or the pocket
	itself once it is uncovered -- looked for straight down from COVER_PROBE
	over the top of the mine (`topY`). Where a bomb is to land; nil with
	nothing there.
]=]
local function coverOf(model: Instance?, middle: Vector3, topY: number): Vector3?
	local include = {}
	for _, name in COVER_FOLDERS do
		local folder = workspace:FindFirstChild(name)
		if folder then
			table.insert(include, folder)
		end
	end
	if model then
		table.insert(include, model)
	end
	if #include == 0 then
		return nil
	end
	coverParams.FilterDescendantsInstances = include
	local from = Vector3.new(middle.X, math.max(topY, middle.Y) + COVER_PROBE, middle.Z)
	local hit = workspace:Raycast(from, Vector3.new(0, middle.Y - from.Y - 1, 0), coverParams)
	return hit and hit.Position
end

--[=[
	The pocket the path goes to (_pocketModel): the open air over it, on top of
	whatever covers it (coverOf) -- the path never goes into the rock -- with
	the ball over that; and, for when that cannot be seen, walked to the rim of
	the mine beside it. The tutorial's own, by where the server put it, while
	no pocket has come in yet.
]=]
function TutorialController:_pocketTarget(from: Vector3)
	local model = self:_pocketModel(from)
	local box = model and boundsOf(model)
	local middle = if box then box.Position else workspace:GetAttribute(POCKET_ATTRIBUTE)
	if typeof(middle) ~= "Vector3" then
		return nil
	end

	local state = ReplicatedStorage:FindFirstChild("MineState")
	local top = state and state:GetAttribute("TopStartPos")
	local topY = if typeof(top) == "Vector3" then top.Y else middle.Y
	local cover = coverOf(model, middle, topY) or Vector3.new(middle.X, topY, middle.Z)
	local target = {
		object = model,
		centre = cover + Vector3.new(0, COVER_PATH_LIFT, 0),
		marker = cover + Vector3.new(0, COVER_MARKER_LIFT, 0),
	}
	if typeof(top) ~= "Vector3" then
		target.foot = groundUnder(middle, RIM_PROBE_UP) or middle
		return target
	end

	-- Out over the side of the pit the pocket is nearest
	local wall = tonumber(state:GetAttribute("WallThickness")) or 0
	local halfX = (tonumber(state:GetAttribute("SizeX")) or 0) / 2 + wall + CLEARANCE
	local halfZ = (tonumber(state:GetAttribute("SizeZ")) or 0) / 2 + wall + CLEARANCE
	local dx, dz = middle.X - top.X, middle.Z - top.Z
	local rim = if halfX - math.abs(dx) < halfZ - math.abs(dz)
		then Vector3.new(top.X + sign(dx) * halfX, top.Y, middle.Z)
		else Vector3.new(middle.X, top.Y, top.Z + sign(dz) * halfZ)

	target.foot = groundUnder(rim, RIM_PROBE_UP) or rim
	return target
end

--[=[
	The hose machine's board the path goes to (PipesBoard): of the boards
	drawn on the machine (ModelUpgradePanel -- each on its part's face turned
	out of it), the one nearest `from`. The path ends at the middle of that
	face, walked to in front of it, with the ball over the board, always: the
	board's own arrow stays down through the tutorial's steps
	(ModelUpgradePanel). The whole machine lit up,
	breathing, as a buried pocket is (glow). The machine itself while none of
	its boards is drawn.
]=]
function TutorialController:_pipesBoardTarget(from: Vector3)
	local marker = firstTagged(HOSES_TAG)
	local machine = marker and marker:FindFirstChildWhichIsA("Model")
	if not machine then
		return nil
	end

	local board, face, nearest = nil, nil, math.huge
	for _, part in machine:GetDescendants() do
		if part.Name == BOARD_PART and part:IsA("BasePart") then
			local gui = part:FindFirstChild(BOARD_GUI)
			local away = (part.Position - from).Magnitude
			if gui and gui:IsA("SurfaceGui") and gui.Enabled and away < nearest then
				board, face, nearest = part, gui.Face, away
			end
		end
	end
	if not board then
		local box, size = machine:GetBoundingBox()
		return {
			object = machine,
			glow = machine,
			centre = box.Position,
			marker = box.Position + Vector3.new(0, size.Y / 2 + MARKER_LIFT, 0),
			foot = footOf(box, size, from),
		}
	end

	local axis = Vector3.FromNormalId(face)
	local normal = board.CFrame:VectorToWorldSpace(axis)
	local middle = board.Position + normal * ((board.Size * axis).Magnitude / 2)
	local out = Vector3.new(normal.X, 0, normal.Z)
	local stand = if out.Magnitude > 1e-3 then middle + out.Unit * CLEARANCE else middle
	local cframe, size = board.CFrame, board.Size
	local rise = (
		math.abs(cframe.RightVector.Y) * size.X
		+ math.abs(cframe.UpVector.Y) * size.Y
		+ math.abs(cframe.LookVector.Y) * size.Z
	) / 2
	return {
		object = board,
		glow = machine,
		centre = middle,
		marker = board.Position + Vector3.new(0, rise + MARKER_LIFT, 0),
		foot = groundUnder(stand, 2.5) or stand,
	}
end

-- What the step's Target is, seen from `from`
function TutorialController:_resolve(step, from: Vector3)
	local target = step.Target

	-- The way to money: a barrel to fill at the tank, or, one in hand, sold on the train
	if target == "Barrel" then
		target = if LocalPlayer:GetAttribute("Barrel") == true then "Train" else "Tank"
	end

	if target == "Pocket" then
		return self:_pocketTarget(from)
	end
	if target == "PipesBoard" then
		return self:_pipesBoardTarget(from)
	end

	-- The blueprint to build next (tutorialBuildSpot), walked onto -- no ball
	-- over it, its pillar of light being that -- or the grid as a whole,
	-- should there be none to be had
	if target == "BuildSpot" then
		local square = tutorialBuildSpot.target(step.BuildSpot, from)
		if square then
			return {
				object = square.surface,
				centre = square.centre,
				foot = square.centre,
				pathUntil = BUILD_PATH_UNTIL,
			}
		end
		target = "Grid"
	end

	local instance, how, live, measured
	if target == "Tank" then
		instance = firstTagged("PetrolTankModel")
	elseif target == "Train" then
		-- The platform on the train barrels are sold at, its Sell prompt on it
		-- (TrainController) -- the one on the train drawn (trainSell.find), not
		-- the level models it is cloned from; the Stand is gone (12-02).
		-- Walked to, to its edge: it is a wagon.
		instance, how = trainSell.find(), "edge"
	elseif target == "FencePad" then
		-- Its upgrade panel's sign, its button pressed to unlock it -- named
		-- after its marker, in the UpgradePanels folder while it is out
		-- (UpgradePanel). The marker itself, on the ground, while it is not.
		local panels = workspace:FindFirstChild("UpgradePanels")
		local fenceSign = panels and panels:FindFirstChild("UpgradeFencePanel")
		local buttons = workspace:FindFirstChild("Buttons")
		local pad = buttons and buttons:FindFirstChild("UpgradeFence", true)
		instance, how = fenceSign or pad, if fenceSign then nil else "edge"
	elseif target == "FenceStand" then
		-- Measured round the stand on the fence's spot (standOn), not the
		-- spot's whole model: that holds the lamp hung high over it too
		-- (TopLighting), which put the middle and the ball up where the
		-- stand's name hangs (the user, 12-09: "its pointing to the billboard
		-- instead of the 3d model"). The spot as a whole is still the object:
		-- seen through, and the dot on any of it is on it.
		instance = firstTagged("Fence")
		measured = instance and standOn(instance)
	elseif target == "Grid" then
		instance, how = firstTagged(PlacementGrid.TAG), "edge"
	elseif target == "Calculator" then
		instance = firstTagged("Calculator")
	elseif target == "Zombie" then
		instance, live = nearestIn("Zombies", from), true
	elseif target == "Bone" then
		instance, how, live = nearestIn("BoneRewards", from), "edge", true
	end

	if not instance then
		return nil
	end
	local box, size = boundsOf(measured or instance)
	if not box then
		return nil
	end
	local centre = if live then instance:GetPivot().Position else box.Position
	local marker = box.Position + Vector3.new(0, size.Y / 2 + MARKER_LIFT, 0)
	return {
		object = instance,
		centre = centre,
		marker = marker,
		markerOffset = marker - centre,
		foot = footOf(box, size, from, how),
		live = live,
	}
end

-- Where the target's middle and its ball are now: followed every frame for
-- what moves, as last looked up for what does not
local function targetNow(target): (Vector3, Vector3?)
	local object = target.object
	if target.live and object and object.Parent then
		local centre = object:GetPivot().Position
		return centre, centre + target.markerOffset
	end
	return target.centre, target.marker
end

--[=[
	Whether the target can be seen from `from`: its middle, or the marker over
	it. A target lying flat on the ground -- the grid, a pad -- has its middle
	down at floor level, where the least lip of floor in between hides it while
	the thing itself is in plain view; the marker over it is what the player
	actually looks for.
]=]
local function seesTarget(from: Vector3, target): boolean
	local centre, marker = targetNow(target)
	return sees(from, centre) or (marker ~= nil and sees(from, marker))
end

-- ── the way ──────────────────────────────────────────────────────────

--[=[
	The corners of a way around to the target from the ground at `ground`:
	PathfindingService's, lifted by `lift` to the height the path runs at,
	pulled tight. None when there is no way to be found -- straight it is,
	then. Yields; nil when the step moved on meanwhile.
]=]
function TutorialController:_route(ground: Vector3, lift: Vector3, target, token: number): { Vector3 }?
	local agent = self._agent
	local ok = pcall(agent.ComputeAsync, agent, ground, target.foot)
	if token ~= self._token then
		return nil
	end
	if not ok or agent.Status ~= Enum.PathStatus.Success then
		-- Not asked again for a while: it will not have changed its mind
		self._plannedAt = os.clock() + PLAN_FAILED_WAIT
		return {}
	end

	local points = { ground + lift }
	for _, waypoint in agent:GetWaypoints() do
		local point = waypoint.Position + lift
		if (point - points[#points]).Magnitude > 0.5 then
			table.insert(points, point)
		end
	end

	-- Pulled tight: from each corner, straight to the target once it is in
	-- sight, or else on to the furthest of the next few that is
	local corners = {}
	local at, looks = 1, 0
	while at < #points do
		looks += 1
		if seesTarget(points[at], target) then
			break
		end
		local reach = math.min(at + PULL_AHEAD, #points)
		while reach > at + 1 do
			looks += 1
			if sees(points[at], points[reach]) then
				break
			end
			reach -= 1
		end
		table.insert(corners, points[reach])
		at = reach

		if looks >= PULL_BUDGET then
			looks = 0
			task.wait()
			if token ~= self._token then
				return nil
			end
		end
	end
	return corners
end

--[=[
	The way into the mine a path to `step`'s pocket goes through, as the
	points it passes in order (MINE_ENTRANCE_TAG): from outside, in at the
	back of the way in and out at its front; from within it, out at its
	front. Nil for any other step, with the player inside already, or with no
	way in marked -- said once.
]=]
function TutorialController:_gateWay(step, root: BasePart): { Vector3 }?
	if step.Target ~= "Pocket" then
		return nil
	end
	local gate = firstTagged(MINE_ENTRANCE_TAG)
	local cframe, size = nil, nil
	if gate then
		cframe, size = boundsOf(gate)
	end
	if not (cframe and size) then
		if not self._warnedGate then
			self._warnedGate = true
			warn(
				("[Tutorial] no part tagged %s in the mine's way in -- the path to the oil goes whichever way is shortest"):format(
					MINE_ENTRANCE_TAG
				)
			)
		end
		return nil
	end

	local position = root.Position
	if nearPit(position, MINE_RIM_MARGIN) then
		return nil
	end
	local offset = cframe:PointToObjectSpace(position)
	local halfX, halfZ = size.X / 2, size.Z / 2
	local out = cframe * Vector3.new(0, 0, -halfZ)
	-- Through it already: past its front, alongside it
	if offset.Z <= -halfZ and math.abs(offset.X) <= halfX + GATE_SIDE_SLACK then
		return nil
	end
	-- In it: out at its front
	if offset.Z < halfZ and math.abs(offset.X) <= halfX then
		return { out }
	end
	return { cframe * Vector3.new(0, 0, halfZ), out }
end

-- A way around found, on a thread of its own: never more often than
-- PLAN_COOLDOWN, and not from mid-air
function TutorialController:_plan(root: BasePart, start: Vector3, target)
	if self._planning or os.clock() - self._plannedAt < PLAN_COOLDOWN then
		return
	end
	local ground = groundUnder(root.Position, 0)
	if not ground then
		return
	end
	self._planning = true
	self._plannedAt = os.clock()

	local token = self._token
	local centre = targetNow(target)
	task.spawn(function()
		local corners = self:_route(ground, start - ground, target, token)
		self._planning = false
		-- Dropped if the step moved on, or the target came into sight meanwhile
		if corners and token == self._token and self._outOfSight > 0 then
			self._corners = corners
			self._routedTo = centre
		end
	end)
end

-- The target looked up again, and the way kept up with the player and it
function TutorialController:_update()
	local step = self._step
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not step or not step.Target or not root or isLocalPlayerDead() then
		self._target = nil
		return
	end

	-- Arrows held back TargetAfter seconds from the step's start -- and for the rest of it
	-- should the player have a barrel in hand by then: they know the way (free play; the
	-- user, 12-10: "if he doesnt get a barrel in the first 10 seconds, you also show the
	-- arrows")
	if step.TargetAfter and not self._arrowsDue then
		if not self._arrowsWithheld and self._stepAt and LocalPlayer:GetAttribute("Barrel") == true then
			self._arrowsWithheld = true
		end
		if self._arrowsWithheld or not self._stepAt or os.clock() - self._stepAt < step.TargetAfter then
			self._target = nil
			return
		end
		self._arrowsDue = true
	end

	self:_refreshFilters(root)
	local target = self:_resolve(step, root.Position)
	self._target = target
	if not target then
		return
	end
	self:_seeInto(target.object)

	-- From outside the mine, a pocket is gone to through the way in: the way
	-- is found to where the path goes into it, and runs on through it from
	-- there (_render)
	local via = self:_gateWay(step, root)
	self._via = via
	local goal = if via then { centre = via[1], foot = groundUnder(via[1], 0) or via[1] } else target

	local start = root.Position + START_DROP
	local centre = targetNow(goal)
	-- Seen as the player sees it, from their eyes -- not from where the path
	-- starts, down at the waist, where every ledge on the way hides things
	local head = character:FindFirstChild("Head")
	local eye = if head and head:IsA("BasePart") then head.Position else root.Position + EYE_RISE

	-- In sight: straight there
	if seesTarget(eye, goal) then
		table.clear(self._corners)
		self._outOfSight = 0
		return
	end
	self._outOfSight += 1

	local corners = self._corners
	if #corners == 0 then
		if self._outOfSight >= OUT_OF_SIGHT then
			self:_plan(root, start, goal)
		end
		return
	end

	-- A corner left out as soon as the one after it is in sight
	if #corners >= 2 and sees(eye, corners[2]) then
		table.remove(corners, 1)
	end

	-- The corner ahead lost from sight -- the player went another way -- or
	-- the target moved off, or the way into the mine came or went: a way
	-- around found again
	if not sees(eye, corners[1]) or (centre - self._routedTo).Magnitude > GOAL_MOVE then
		self:_plan(root, start, goal)
	end
end

-- ── the drawing ──────────────────────────────────────────────────────

-- Whether the dot is on the target: it outlined for its prompt
function TutorialController:_looking(target): boolean
	local looking = PromptHighlightController:GetLookTarget()
	local object = target.object
	if not looking or not object then
		return false
	end
	return looking == object or looking:IsDescendantOf(object) or object:IsDescendantOf(looking)
end

-- Whether the target is being dealt with: outlined for its prompt, or a
-- prompt being held. Until then the path stays, whatever the dot is on.
function TutorialController:_engaged(target): boolean
	return PromptHighlightController:IsInteracting() or self:_looking(target)
end

--[=[
	Where the two halves of an arrowhead go: a triangle at `at`, its tip
	`length` / 2 along `forward` (a unit) and its back `width` across, turned as
	far towards `eye` as it can be while it points along `forward` -- full on
	from the side, and from behind, following it, a ^ leading on ahead.

	Each half is a WedgePart, whose right angle sits where the middle of the
	back is: one leg along the arrow to the tip, the other out to its corner of
	the back. The two meet along the arrow's middle in the same plane, edge to
	edge -- one triangle, with no overlap and no gap.
]=]
local function arrowhead(at: Vector3, forward: Vector3, eye: Vector3, width: number): (CFrame, CFrame)
	local toEye = eye - at
	local facing = toEye - forward * toEye:Dot(forward)
	if facing.Magnitude < 1e-3 then
		-- Looked at straight along it: lie it flat, or upright if it points up
		facing = Vector3.yAxis - forward * forward.Y
		if facing.Magnitude < 1e-3 then
			facing = Vector3.xAxis
		end
	end
	local side = forward:Cross(facing.Unit)
	-- A wedge's right angle is at its back (+Z) and bottom (-Y): its back made
	-- the arrow's, its bottom the arrow's middle line, its X whatever makes the
	-- frame a turn rather than a mirror
	local back = -forward
	local left = CFrame.fromMatrix(at + side * (width / 4), side:Cross(back), side, back)
	local right = CFrame.fromMatrix(at - side * (width / 4), (-side):Cross(back), -side, back)
	return left, right
end

-- Whether `position` is on the screen, SCREEN_INSET inside its edges, in front
-- of the camera
local function onScreen(camera: Camera, position: Vector3): boolean
	local point, inFront = camera:WorldToViewportPoint(position)
	if not inFront then
		return false
	end
	local size = camera.ViewportSize
	local inset = math.min(size.X, size.Y) * SCREEN_INSET
	return point.X >= inset and point.X <= size.X - inset and point.Y >= inset and point.Y <= size.Y - inset
end

-- The point `distance` along `points`, whose running lengths are `along`
local function pointAlong(points: { Vector3 }, along: { number }, distance: number): Vector3
	for index = 2, #points do
		if along[index] >= distance then
			local span = along[index] - along[index - 1]
			local share = if span > 0 then (distance - along[index - 1]) / span else 1
			return points[index - 1]:Lerp(points[index], share)
		end
	end
	return points[#points]
end

--[=[
	Which way `goal` lies from `from`, across the ground, as the compass shows
	it: radians off the way the camera faces, clockwise -- 0 straight on, a
	quarter turn to the right, half a turn behind. Nil for one straight above
	or below, with no way across to it.
]=]
local function headingTo(camera: Camera, from: Vector3, goal: Vector3): number?
	local to = (goal - from) * Vector3.new(1, 0, 1)
	if to.Magnitude < 1 then
		return nil
	end
	local look = camera.CFrame.LookVector * Vector3.new(1, 0, 1)
	-- Looking straight down or up: which way is up on the screen instead
	if look.Magnitude < 1e-3 then
		look = camera.CFrame.UpVector * Vector3.new(1, 0, 1)
	end
	look = look.Unit
	local right = Vector3.new(-look.Z, 0, look.X)
	return math.atan2(to:Dot(right), to:Dot(look))
end

--[=[
	The pocket the path goes to lit up, seen through the rock it is buried in,
	breathing -- or nothing lit, for nil. Only `model` itself: a pocket, or
	the hose machine whose board the path goes to (PipesBoard's glow); a step
	whose target is something else lights nothing.
]=]
function TutorialController:_lightPocket(model: Instance?)
	local highlight = self._pocketHighlight
	if not highlight then
		return
	end
	if not model then
		if highlight.Enabled then
			highlight.Enabled = false
			if highlight.Adornee then
				highlight.Adornee:SetAttribute("TutorialLit", nil)
			end
			highlight.Adornee = nil
		end
		return
	end
	if highlight.Adornee ~= model then
		if highlight.Adornee then
			highlight.Adornee:SetAttribute("TutorialLit", nil)
		end
		highlight.Adornee = model
		-- The look's own outline kept off it (PromptHighlightController)
		model:SetAttribute("TutorialLit", true)
	end
	local glow = 0.5 + 0.5 * math.sin(worldClock.now() * POCKET_GLOW_SPEED * math.pi * 2)
	highlight.FillTransparency = POCKET_FILL_FAINT + (POCKET_FILL_STRONG - POCKET_FILL_FAINT) * glow
	highlight.Enabled = true
end

-- The compass away, and its wait started over
function TutorialController:_hideCompass()
	self._unseenFor = 0
	tutorialCompass.hide()
end

-- Every arrow back out of sight
function TutorialController:_hideArrows()
	local shown = self._shownSlots
	if #shown == 0 then
		return
	end
	local parts, cframes = self._moveParts, self._moveCFrames
	table.clear(parts)
	table.clear(cframes)
	for _, slot in shown do
		local arrow = self._arrows[slot]
		table.insert(parts, arrow.left)
		table.insert(cframes, HIDDEN)
		table.insert(parts, arrow.right)
		table.insert(cframes, HIDDEN)
	end
	workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	table.clear(shown)
end

function TutorialController:_showMarker(shown: boolean)
	local parent = if shown then self._folder else nil
	if self._marker.left.Parent ~= parent then
		self._marker.left.Parent = parent
		self._marker.right.Parent = parent
	end
end

-- The camera further than this from the head, studs: third person (_render)
local THIRD_PERSON_AWAY = 2

function TutorialController:_render(dt: number)
	local target = self._target
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")

	-- A step whose target is the pocket: the pocket lit from the step's start, whatever else
	-- goes on -- its words still coming, the dot on it, a throw being aimed -- till it is
	-- connected and the steps move on (the user, 12-10: "first petrol pocket should always have
	-- the highlight, no matter what (once it's step started on the tutorial), until the player
	-- connects it")
	local step = self._step
	local pocketLit = if target
			and not target.glow
			and step
			and step.Target == "Pocket"
			and step.Glow ~= false
		then target.object
		else nil

	-- Nothing else until the step's words are all out, nor once its target is being
	-- dealt with
	if not self._ready or not target or not root or isLocalPlayerDead() or self:_engaged(target) then
		self:_showMarker(false)
		self:_hideArrows()
		self:_hideCompass()
		self:_lightPocket(pocketLit)
		return
	end

	-- A pocket gone to, lit up where it is buried -- or what else the target
	-- has lit (glow: the hose machine), till the player is near it
	local lit = target.glow
	if lit and (root.Position - target.centre).Magnitude <= GLOW_NEAR then
		lit = nil
	elseif not lit then
		lit = pocketLit
	end
	self:_lightPocket(lit)

	local centre, marker = targetNow(target)
	local camera = workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else root.Position
	-- Whether any of the path is on screen this frame: the ball over the
	-- target, or one of the arrows (the compass otherwise). In third person
	-- the arrows at the player's own feet are nearly always in view, so there
	-- only the ball -- or the target -- counts: the compass comes up whenever
	-- that is off the screen (the user, 12-10: "show the 3d arrow pointing on
	-- the screen even if he is third person")
	local seen = camera == nil
	local head = character:FindFirstChild("Head")
	local thirdPerson = head ~= nil and head:IsA("BasePart") and (eye - head.Position).Magnitude > THIRD_PERSON_AWAY

	-- The arrowhead over the target, pointing down at it, bobbing -- the bob,
	-- and the arrows' flow below, slowed with the world in slow motion
	if marker then
		local bob = MARKER_BOB * math.sin(worldClock.now() * MARKER_BOB_SPEED * math.pi * 2)
		local at = marker + Vector3.new(0, bob, 0)
		local left, right = arrowhead(at, -Vector3.yAxis, eye, MARKER_WIDTH)
		self._marker.left.CFrame = left
		self._marker.right.CFrame = right
		self:_showMarker(true)
		seen = seen or onScreen(camera, at)
	else
		self:_showMarker(false)
		-- With no ball over it, the thing itself on the screen is seen
		seen = seen or onScreen(camera, centre)
	end

	-- From the player round the corners -- and through the way into the mine,
	-- from outside it (_gateWay) -- rounded off, into the middle of it
	local start = root.Position + START_DROP
	local corners = self._corners
	local via = self._via
	if via then
		local waypoints = self._waypoints
		table.clear(waypoints)
		table.move(corners, 1, #corners, 1, waypoints)
		table.move(via, 1, #via, #waypoints + 1, waypoints)
		corners = waypoints
	end
	local points = self._points
	table.clear(points)
	table.insert(points, start)
	for index, corner in corners do
		addRounded(points, if index == 1 then start else corners[index - 1], corner, corners[index + 1] or centre)
	end
	table.insert(points, centre)

	local along = self._along
	table.clear(along)
	table.insert(along, 0)
	local count = #points
	for index = 2, count do
		table.insert(along, along[index - 1] + (points[index] - points[index - 1]).Magnitude)
	end
	local total = along[count]
	-- Near enough, nothing more to draw -- nor, for a target with a guide of
	-- its own on the screen (pathUntil), once it is on the screen and near
	local guided = target.pathUntil ~= nil and total < target.pathUntil and camera ~= nil and onScreen(camera, centre)
	if total < NEAR or guided then
		self:_hideArrows()
		self:_hideCompass()
		return
	end

	self._flow += dt * worldClock.scale() * PATH_FLOW_SPEED
	local flow = self._flow
	-- The j-th arrow is j * ARROW_SPACING - flow short of the end: measured
	-- back from the target, so it stays put as the player walks, and comes
	-- nearer the target as the flow goes on. Those from START_AHEAD in front
	-- of the player to END_SHORT before the end show, as many as there are
	-- arrows, the nearest the player first.
	local nearest = math.floor((total - START_AHEAD + flow) / ARROW_SPACING)
	local furthest = math.max(math.ceil((END_SHORT + flow) / ARROW_SPACING), nearest - POOL + 1)

	local frame = self._frame + 1
	self._frame = frame
	local parts, cframes = self._moveParts, self._moveCFrames
	table.clear(parts)
	table.clear(cframes)
	local shown = self._spareSlots
	table.clear(shown)

	local segment = 1
	local forward = nil
	for j = nearest, furthest, -1 do
		local distance = total - (j * ARROW_SPACING - flow)
		while segment < count - 1 and along[segment + 1] < distance do
			segment += 1
			forward = nil
		end
		local from, span = along[segment], along[segment + 1] - along[segment]
		local a, b = points[segment], points[segment + 1]
		if not forward and span > 0 then
			forward = (b - a) / span
		end

		-- The j-th arrow is always the same one while it is out
		if forward then
			local position = a:Lerp(b, (distance - from) / span)
			seen = seen or (not thirdPerson and onScreen(camera, position))
			local left, right = arrowhead(position, forward, eye, ARROW_WIDTH)
			local slot = j % POOL + 1
			local arrow = self._arrows[slot]
			self._shownIn[slot] = frame
			table.insert(shown, slot)
			table.insert(parts, arrow.left)
			table.insert(cframes, left)
			table.insert(parts, arrow.right)
			table.insert(cframes, right)
		end
	end

	-- Those out last frame and not now: back out of sight
	for _, slot in self._shownSlots do
		if self._shownIn[slot] ~= frame then
			local arrow = self._arrows[slot]
			table.insert(parts, arrow.left)
			table.insert(cframes, HIDDEN)
			table.insert(parts, arrow.right)
			table.insert(cframes, HIDDEN)
		end
	end
	self._spareSlots, self._shownSlots = self._shownSlots, shown

	if #parts > 0 then
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end

	-- None of it in view for a moment -- not a glance away -- and the compass
	-- points along it from the player, a little way on
	if seen then
		self:_hideCompass()
		return
	end
	self._unseenFor += dt
	local heading = headingTo(camera, root.Position, pointAlong(points, along, math.min(COMPASS_AHEAD, total)))
	if heading and self._unseenFor >= COMPASS_AFTER then
		tutorialCompass.point(heading)
	elseif not heading then
		tutorialCompass.hide()
	end
end

-- ── the panel ────────────────────────────────────────────────────────

-- Seconds each letter of a step's words takes to come up, and how much longer
-- the reading stops at the end of a sentence, and after a comma -- all of it
-- the faster for a step's TypeSpeed (TutorialConfig)
local LETTER_DELAY = 0.015
local SENTENCE_PAUSE = 0.15
local CLAUSE_PAUSE = 0.06

-- On the player: a mission's count, the server's (Progress "Mission")
local MISSION_PROGRESS_ATTRIBUTE = "TutorialProgress"
-- On the player: the dollars a step's {Goal} stands for (TutorialService, free play)
local GOAL_ATTRIBUTE = "TutorialGoal"

local function setShown(element: Instance?, shown: boolean)
	if not element then
		return
	end
	if element:IsA("ScreenGui") then
		element.Enabled = shown
	elseif element:IsA("GuiObject") then
		element.Visible = shown
	end
end

-- The step's progress: the bones (Bones), or the dollars for one more pipe
-- while short of them (PipePrice; the panel's chip has a money bag for a
-- count in $) -- nothing for a step without one
function TutorialController:_progressText(): string?
	local step = self._step
	if not step then
		return nil
	end
	-- A mission's count, as the server has it (TutorialService's
	-- TutorialProgress): "Oil pockets: 1 / 2", "Wave 2 / 3"
	if step.Progress == "Mission" then
		local text = LocalPlayer:GetAttribute(MISSION_PROGRESS_ATTRIBUTE)
		return if type(text) == "string" and text ~= "" then text else nil
	end
	if step.Progress == "PipePrice" then
		local price, dollars = pipePrice()
		if not price or dollars >= price then
			return nil
		end
		return ("$%d / $%d"):format(math.floor(dollars), math.floor(price))
	end
	if step.Progress ~= "Bones" then
		return nil
	end
	local bones = math.floor(tonumber(LocalPlayer:GetAttribute("Bones")) or 0)
	return ("%d / %d bones"):format(math.min(bones, BONES_GOAL), BONES_GOAL)
end

-- The step's words, with the progress under them when there is no Progress
-- label to put it on
function TutorialController:_bodyText(): string
	-- A touch screen's own words, where the step has them (TouchText)
	local step = self._step
	local text = if step.TouchText and UiTouchButton.wanted() then step.TouchText else step.Text
	-- The goal's dollars, as the server has them: "Earn $240 by selling oil"
	if string.find(text, "{Goal}", 1, true) then
		local goal = tonumber(LocalPlayer:GetAttribute(GOAL_ATTRIBUTE))
		text = (string.gsub(text, "{Goal}", if goal then ("$%d"):format(math.floor(goal)) else "money"))
	end
	local progress = self:_progressText()
	if progress and not self._progress then
		return ("%s\n%s"):format(text, progress)
	end
	return text
end

--[=[
	`text` onto `label` a letter at a time, `speed` times as fast as
	LETTER_DELAY has it. All of it is written at once and shown from the first
	letter on (MaxVisibleGraphemes), so the lines are laid out as they will end
	up and do not jump about as they fill. A beat longer at the end of a
	sentence and after a comma. `done` once the last letter is out, and its
	beat over; a new step's words cut the last step's off wherever they had
	got to, and that one is never done.

	Kept to the clock rather than a wait a letter: a wait is never shorter
	than a frame, and a letter a frame was as fast as the words could go.
	Letters due quicker than that come up several to a frame.
]=]
function TutorialController:_typeOut(label: TextLabel, text: string, speed: number, done: () -> ())
	self._typing += 1
	local token = self._typing
	label.Text = text
	label.MaxVisibleGraphemes = 0

	task.spawn(function()
		local shown = 0
		local content, letters = nil, {}
		-- Seconds into the typing the next letter is due at
		local started = os.clock()
		local due = 0
		while token == self._typing do
			-- Read again should the words change on the way: the progress
			if label.ContentText ~= content then
				content = label.ContentText
				letters = {}
				for _, code in utf8.codes(content) do
					table.insert(letters, utf8.char(code))
				end
			end

			local elapsed = os.clock() - started
			while shown < #letters and due <= elapsed do
				shown += 1
				local letter = letters[shown]
				local pause = if letter == "."
						or letter == "!"
						or letter == "?"
					then SENTENCE_PAUSE
					elseif letter == "," then CLAUSE_PAUSE
					else 0
				due += (LETTER_DELAY + pause) / speed
			end
			if shown >= #letters and due <= elapsed then
				label.MaxVisibleGraphemes = -1
				done()
				return
			end
			label.MaxVisibleGraphemes = shown
			task.wait()
		end
	end)
end

-- The step's words read: the server told, so the step starts, and the path and
-- the spotlight out
function TutorialController:_read(step)
	if step ~= self._step or self._ready then
		return
	end
	self._ready = true
	-- When it started, for a spotlight that waits (ThrowHelp)
	self._stepAt = os.clock()
	stepRead:Fire(step.Id)
	self:_refreshSpotlight()
	self:_refreshGesture()
	self:_refreshBuildSpot()
	self:_refreshSlowMotion()
end

-- The gesture the step shows (TutorialConfig's Gesture), once its words are
-- out and while it is of use (_gestureWanted). Not on a step with blueprints
-- on the grid (BuildSpot): they show it themselves, by the one to build
-- (tutorialBuildSpot).
function TutorialController:_refreshGesture()
	local step = self._step
	if step and step.BuildSpot then
		return
	end
	-- From the step's start, its words still coming out, with GuideAtOnce
	local kind = step and (self._ready or step.GuideAtOnce == true) and step.Gesture
	if kind and not isLocalPlayerDead() and self:_gestureWanted(kind) then
		tutorialGesture.show(kind)
		self._gestureUp = true
	elseif self._gestureUp then
		-- Only one put up here: the cutscene's fight shows it too (CutsceneClient), with no
		-- step of the tutorial's on
		tutorialGesture.hide()
		self._gestureUp = false
	end
end

-- The blueprints on the grid the step's fences go on (TutorialConfig's
-- BuildSpot), from the step's start -- up through one step into the next,
-- with nothing blinking out between -- and the guide to them on the screen
-- once its words are out, or from its start with GuideAtOnce (the user,
-- 11-13: the drag waited on the wall's words, the world slowed, after the
-- first fence's click); the grid's lines a small pool round the aim the
-- whole step, so the blueprints are what stands out. Forgotten once the
-- tutorial is over: picked again, should it run again.
function TutorialController:_refreshBuildSpot()
	local step = self._step
	local kind = step and step.BuildSpot
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if kind and root and not isLocalPlayerDead() then
		tutorialBuildSpot.show(kind, root.Position, self._ready or step.GuideAtOnce == true)
	else
		tutorialBuildSpot.hide()
	end
	gridOverlay.setPool(if kind then BUILD_GRID_POOL else nil)
	if not step then
		tutorialBuildSpot.reset()
	end
end

--[=[
	The zone the step's target opens in, glowing in the world (TutorialConfig's
	Zone, tutorialZone), from the step's start: the box the thing tagged so
	has on it (ZONE_CFRAME_ATTRIBUTE). Out of the way while the player stands
	in it -- what it opens is open then -- and while they are dead.
]=]
function TutorialController:_refreshZone()
	local step = self._step
	local holder = step and step.Zone and firstTagged(step.Zone)
	local cframe = holder and holder:GetAttribute(ZONE_CFRAME_ATTRIBUTE)
	local size = holder and holder:GetAttribute(ZONE_SIZE_ATTRIBUTE)
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if typeof(cframe) == "CFrame" and typeof(size) == "Vector3" and root and not isLocalPlayerDead() then
		local at = cframe:PointToObjectSpace(root.Position)
		local inside = math.abs(at.X) <= size.X / 2 and math.abs(at.Y) <= size.Y / 2 and math.abs(at.Z) <= size.Z / 2
		if not inside then
			tutorialZone.show(cframe, size)
			return
		end
	end
	tutorialZone.hide()
end

-- Whether a zombie has gone down since the step came: fewer left than then
function TutorialController:_killedSinceStep(): boolean
	local left = tonumber(workspace:GetAttribute(ZOMBIES_LEFT_ATTRIBUTE))
	return left ~= nil and self._leftAtStep ~= nil and left < self._leftAtStep
end

--[=[
	The world slowed while a SlowMotion step is being shown -- its words
	coming out, or its spotlight up -- and for SLOW_LINGER after; through an
	"UntilAiming" step, from then on too for as long as the player is not
	aiming down the sights (AimHeld, BlasterController). At full speed again
	once none of that holds, or the player is dead.

	The server told on a change, for this step only -- it has slowed the
	world itself already as the step came, and an answer about the step
	before must not undo that. It slows everything (TutorialService), and
	how that looks and sounds is tutorialSlowMotion's.
]=]
function TutorialController:_refreshSlowMotion()
	local step = self._step
	local mode = step and step.SlowMotion
	local now = os.clock()
	-- An "UntilAiming" step's gesture and spotlight (the AIM button) are the
	-- aim's own: its slow motion goes by the aim alone, off the moment the
	-- sights are up
	local guiding = mode ~= "UntilAiming" and (tutorialSpotlight.isLit() or tutorialGesture.isUp())
	if mode and (not self._ready or guiding or tutorialBuildSpot.isUp()) then
		self._shownAt = now
	end

	local aiming = LocalPlayer:GetAttribute(AIM_HELD_ATTRIBUTE) == true

	-- A zombie down since the step came: the lesson is over, and the rest are
	-- fought at full speed, aiming or not
	local untilAiming = mode == "UntilAiming" and self._ready and not aiming and not self:_killedSinceStep()

	local slowed = mode ~= nil
		and mode ~= false
		and not isLocalPlayerDead()
		and (now - self._shownAt < SLOW_LINGER or untilAiming)
	if slowed ~= self._slowMotion then
		self._slowMotion = slowed
		slowMotion:Fire(slowed, step and step.Id)
	end
end

-- The step's words onto the panel, typed out, and read once they are all out
-- -- at once with nowhere to write them -- or the panel put away
function TutorialController:_showStep()
	local step = self._step
	if self._panel then
		setShown(self._panel, step ~= nil)
	end
	if not step then
		self._typing += 1
		return
	end

	if self._title then
		self._title.Text = step.Title or ""
	end
	if self._progress then
		local progress = self:_progressText()
		self._progress.Visible = progress ~= nil
		self._progress.Text = progress or ""
	end
	if self._panel and self._body then
		local speed = if type(step.TypeSpeed) == "number" and step.TypeSpeed > 0 then step.TypeSpeed else 1
		self:_typeOut(self._body, self:_bodyText(), speed, function()
			self:_read(step)
		end)
	else
		self:_read(step)
	end
end

-- The progress, as the bones come in: on its own label, or under the words
-- without typing them out all over again
function TutorialController:_refreshProgress()
	local step = self._step
	-- Not under a goal met: the count is the next step's already
	if not (self._panel and step) or self._winShowing then
		return
	end
	if self._progress then
		local progress = self:_progressText()
		self._progress.Visible = progress ~= nil
		self._progress.Text = progress or ""
	elseif self._body and step.Progress then
		self._body.Text = self:_bodyText()
	end
end

-- ── the spotlight ────────────────────────────────────────────────────

-- The HUD's buttons, in their column at the top right beside the world bar
-- (GameHud.World.Column): Start Night/Day, Skip Wave, the actions, AUTO-SKIP
local function buttonColumn(): GuiObject?
	local hud = GameHud.peek()
	local world = hud and hud.World
	return world and world.Column
end

-- `tool`'s slot in Satchel's hotbar: the slot with its name on it
local function slotOf(tool: Tool): GuiObject?
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local satchel = playerGui and playerGui:FindFirstChild(SATCHEL_GUI)
	local hotbar = satchel and satchel:FindFirstChild(HOTBAR, true)
	if not hotbar then
		return nil
	end
	for _, slot in hotbar:GetChildren() do
		local name = slot:FindFirstChild("ToolName")
		if slot:IsA("GuiObject") and name and name:IsA("TextLabel") and name.Text == tool.Name then
			return slot
		end
	end
	return nil
end

local function isBomb(tool: Tool): boolean
	return tool:GetAttribute("IsBomb") == true
end

-- One of the player's guns: one GunsService handed out, or the Tesla gun
local function isGun(tool: Tool): boolean
	return tool:GetAttribute("IsEquippedGun") == true or tool.Name == "TeslaGun"
end

-- The slot of the tool `isIt` says yes to, in hand or not
local function slotFor(isIt: (Tool) -> boolean): GuiObject?
	for _, holder in { LocalPlayer:FindFirstChildOfClass("Backpack"), LocalPlayer.Character } do
		for _, tool in if holder then holder:GetChildren() else {} do
			if tool:IsA("Tool") and isIt(tool) then
				return slotOf(tool)
			end
		end
	end
	return nil
end

-- What is in the player's hand, if anything
local function heldTool(): Tool?
	local character = LocalPlayer.Character
	return character and character:FindFirstChildOfClass("Tool")
end

-- The slot of what is in hand
local function heldSlot(): GuiObject?
	local tool = heldTool()
	return tool and slotOf(tool)
end

-- One of the Day/Night hud's buttons by name -- Night, Day, SkipWave -- in the
-- hud or anywhere else on its screen, as DayNightController finds them
function TutorialController:_hudButton(name: string): GuiObject?
	local hud = self._dayNightHud
	if not hud then
		return nil
	end
	-- In the buttons' column at the top right (GameHud.World.Column), else
	-- anywhere on the HUD's screen
	local column = buttonColumn()
	local button = column and column:FindFirstChild(name, true) or hud:FindFirstChild(name, true)
	if not (button and button:IsA("GuiButton")) then
		local screen = hud:FindFirstAncestorWhichIsA("LayerCollector")
		button = screen and screen:FindFirstChild(name, true)
	end
	return if button and button:IsA("GuiButton") then button else nil
end

-- A perk's button in the upgrade tree, nil if the tree has none for it
local function perkButton(perkId: string): GuiObject?
	local element = perkTreeService().returnElement(perkId)
	local instance = element and element._instance
	return if typeof(instance) == "Instance" and instance:IsA("GuiObject") then instance else nil
end

-- A touch screen's THROW button, out while the bomb is in hand (the bombs'
-- own, UiTouchButton's: PlayerGui.TouchActions.Buttons.Throw)
local function throwButton(): GuiObject?
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local gui = playerGui and playerGui:FindFirstChild("TouchActions")
	local buttons = gui and gui:FindFirstChild("Buttons")
	local button = buttons and buttons:FindFirstChild("Throw")
	return if button and button:IsA("GuiObject") and button.Visible then button else nil
end

-- What to do to the thing on this device: on a keyboard, the hotbar slot's own
-- number, or `key`, or a click; a tap; or the controller -- and `why`, if
-- there is more to say, after it. Five words at most, as the goals are (the
-- user, 12-10): "Click to pick the fence", no "it" before a why.
local function hintFor(key: string?, why: string?): (GuiObject) -> string
	local after = why or ""
	local it = if why then "" else " it"
	return function(thing: GuiObject): string
		if UserInputService.KeyboardEnabled then
			local number = thing:FindFirstChild("Number")
			if number and number:IsA("TextLabel") and number.Text ~= "" then
				return ("Press %s%s"):format(number.Text, after)
			end
			return (if key then ("Press %s"):format(key) else "Click" .. it) .. after
		elseif UserInputService.TouchEnabled then
			return "Tap" .. it .. after
		end
		return "Select" .. it .. after
	end
end

-- The X key, on a keyboard: what the Base and Drop buttons are, as the mine
-- and the carry have them (MiningController, DefenceController) -- and with
-- no keyboard, the button tapped
local function xKeyHint(): string
	if UserInputService.KeyboardEnabled then
		return "Press X"
	end
	return "Tap it"
end

-- Holding the click on what the dot is on -- or with no mouse, a finger
-- anywhere on the screen: it is the dot that says what is held
-- (PromptHighlightController)
local function holdHint(): string
	-- A touch screen in third person holds the thing itself: no dot there,
	-- and a finger anywhere else holds nothing (PromptHighlightController)
	if PromptHighlightController.touchThird() then
		return "Hold a finger on it"
	end
	if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
		return "Hold a finger down"
	end
	return "Hold click"
end

--[=[
	What each Hands in TutorialConfig lets the player hold and still use the
	step's target, as PromptHighlightController has it: nothing at all for
	most prompts, and for a pocket's the bomb too.
]=]
local HANDS = {
	Empty = function(tool: Tool?): boolean
		return tool == nil
	end,
	EmptyOrBomb = function(tool: Tool?): boolean
		return tool == nil or isBomb(tool)
	end,
}

--[=[
	Whether the step's Gesture `kind` is of use right now.

	  AimDown  the right button held to aim down the sights: with a gun in
	           hand, the sights not up, and no zombie down since the step
	           came -- for as long as its slow motion waits on the aim
	           (UntilAiming); back each time the aim is let go
	  Hold     the left button held on the step's target -- the pocket, for
	           its hose -- from the moment it is found, wherever the player
	           is (the user, 11-17: it waited on them coming near): with what
	           the step's Hands allows in hand, and not while a hold is
	           already going
	  any other, with a defence in hand to place
]=]
function TutorialController:_gestureWanted(kind: string): boolean
	if kind == "Throw" then
		-- The mouse clicking, THROW, with the bomb in hand on a computer; a touch screen has
		-- its THROW button lit instead (ThrowHelp)
		local tool = heldTool()
		return tool ~= nil and isBomb(tool) and not UiTouchButton.wanted() and atTheMine()
	end
	if kind == "AimDown" then
		local tool = heldTool()
		return tool ~= nil
			and isGun(tool)
			and LocalPlayer:GetAttribute(AIM_HELD_ATTRIBUTE) ~= true
			and not self:_killedSinceStep()
	end
	if kind == "Hold" then
		local step = self._step
		if not step or PromptHighlightController:IsInteracting() then
			return false
		end
		local fits = step.Hands and HANDS[step.Hands]
		return not fits or fits(heldTool())
	end
	return LocalPlayer:GetAttribute(DEFENCE_ATTRIBUTE) ~= nil
end

-- The barracks map's screen (BarracksViewScreen) while it is open, nil while
-- it is shut; and its upgrade of the barracks themselves, by its name there
local BARRACKS_MAP = "BarracksView"
local GRID_UPGRADE_BUTTON = "UpgradeBarracks"
local function barracksMap(): ScreenGui?
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local map = playerGui and playerGui:FindFirstChild(BARRACKS_MAP)
	return if map and map:IsA("ScreenGui") and map.Enabled then map else nil
end

-- Whether `gui` shows: every GuiObject up to its screen visible, and the
-- screen on
local function showing(gui: Instance?): boolean
	local at = gui
	while at and not at:IsA("LayerCollector") do
		if at:IsA("GuiObject") and not at.Visible then
			return false
		end
		at = at.Parent
	end
	return at ~= nil and (at :: LayerCollector).Enabled
end

-- The NEXT GUN card's UNLOCK, on the PC card or the touch one, while it shows
local GUN_UNLOCK_CARDS = { "GunUnlock", "GunUnlockTouch" }
local function gunUnlockButton(): GuiObject?
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return nil
	end
	for _, name in GUN_UNLOCK_CARDS do
		local cluster = playerGui:FindFirstChild(name, true)
		local button = cluster and cluster:FindFirstChild("Unlock", true)
		if button and button:IsA("GuiObject") and showing(button) then
			return button
		end
	end
	return nil
end

-- The barracks map's row for the defence `key` in its list, while the list
-- is up (BarracksViewScreen's Kinds)
local function mapKindRow(key: string): GuiObject?
	local map = barracksMap()
	local kinds = map and map:FindFirstChild("Kinds", true)
	local row = kinds and kinds:FindFirstChild(key)
	return if row and row:IsA("GuiObject") and showing(row) then row else nil
end

-- The map's own line at its foot ("Click to place - drag for a row"), and
-- its X, while the map is open (BarracksViewScreen's Chrome)
local function mapChrome(name: string): GuiObject?
	local map = barracksMap()
	local chrome = map and map:FindFirstChild("Chrome")
	local thing = chrome and chrome:FindFirstChild(name, true)
	return if thing and thing:IsA("GuiObject") and showing(thing) then thing else nil
end

-- The map's board, while the map is open: 3D (BarracksViewController's
-- BarracksViewBoard), so a frame of nothing is kept over it on the screen --
-- its corners as the camera sees them -- for a spotlight to point at
local MAP_BOARD = "BarracksViewBoard"
local boardMark: Frame? = nil
local function mapBoard(): GuiObject?
	if not barracksMap() then
		return nil
	end
	local folder = workspace:FindFirstChild(BARRACKS_MAP)
	local board = folder and folder:FindFirstChild(MAP_BOARD)
	local camera = workspace.CurrentCamera
	if not (board and board:IsA("BasePart") and camera) then
		return nil
	end
	local left, top, right, bottom = math.huge, math.huge, -math.huge, -math.huge
	for _, x in { -0.5, 0.5 } do
		for _, z in { -0.5, 0.5 } do
			local corner = board.CFrame:PointToWorldSpace(board.Size * Vector3.new(x, 0.5, z))
			local at = camera:WorldToViewportPoint(corner)
			left, right = math.min(left, at.X), math.max(right, at.X)
			top, bottom = math.min(top, at.Y), math.max(bottom, at.Y)
		end
	end
	if not boardMark or not boardMark.Parent then
		local screen = Instance.new("ScreenGui")
		screen.Name = "TutorialBoardMark"
		screen.IgnoreGuiInset = true
		screen.ResetOnSpawn = false
		local mark = Instance.new("Frame")
		mark.Name = "Board"
		mark.BackgroundTransparency = 1
		mark.Parent = screen
		screen.Parent = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		boardMark = mark
	end
	local mark = boardMark :: Frame
	mark.Position = UDim2.fromOffset(left, top)
	mark.Size = UDim2.fromOffset(right - left, bottom - top)
	return mark
end

-- The defences put down on the grid (BarracksService's PlacedDefence)
local PLACED_TAG = "PlacedDefence"

--[=[
	The row the wall goes on, while the map is open, for the row guide
	(tutorialRowGuide): its squares' CFrames on the grid's top, in the order
	going left to right on the screen, which of them are built on, the
	fence's model and size for the ghosts, the map's folder they go in, and
	the words. Nil with no map or grid. The row the most is built on already,
	the middle one before any (a row of the grid's cells along Z, as
	TutorialService's bestRow counts them).
]=]
local function mapRow()
	local map = barracksMap()
	local folder = map and workspace:FindFirstChild(BARRACKS_MAP)
	if not folder then
		return nil
	end
	local surface = nil
	for _, each in CollectionService:GetTagged(PlacementGrid.TAG) do
		if each:IsDescendantOf(workspace) then
			surface = each
			break
		end
	end
	local frame, size = nil, nil
	if surface then
		frame, size = PlacementGrid.getSurfaceFrame(surface)
	end
	if not (frame and size) then
		return nil
	end
	local countX, countZ = PlacementGrid.getBounds(size)
	if countX < 1 or countZ < 2 then
		return nil
	end
	local template = shared("PlacedDefenceController"):GetTemplate("Fence", 1)
	if not (template and template:IsA("Model")) then
		return nil
	end

	local taken = {}
	for _, part in CollectionService:GetTagged(PLACED_TAG) do
		if part:IsA("BasePart") and part:IsDescendantOf(workspace) then
			local x, z = PlacementGrid.toCell(frame, size, part.Position, 1, 1)
			taken[PlacementGrid.cellKey(x, z)] = true
		end
	end
	local middle = math.floor((countX - 1) / 2)
	local row, most = middle, -1
	for x = 0, countX - 1 do
		local count = 0
		for z = 0, countZ - 1 do
			if taken[PlacementGrid.cellKey(x, z)] then
				count += 1
			end
		end
		if count > most or (count == most and math.abs(x - middle) < math.abs(row - middle)) then
			row, most = x, count
		end
	end

	local cells, built = {}, {}
	for z = 0, countZ - 1 do
		local cell = PlacementGrid.toWorld(frame, size, row, z, 1, 1)
		if not cell then
			return nil
		end
		table.insert(cells, cell)
		table.insert(built, taken[PlacementGrid.cellKey(row, z)] == true)
	end
	-- Left to right as the map's camera looks at it
	local camera = workspace.CurrentCamera
	if camera then
		local first = camera:WorldToViewportPoint(cells[1].Position)
		local last = camera:WorldToViewportPoint(cells[#cells].Position)
		if first.X > last.X then
			local turned, turnedBuilt = {}, {}
			for index = #cells, 1, -1 do
				table.insert(turned, cells[index])
				table.insert(turnedBuilt, built[index])
			end
			cells, built = turned, turnedBuilt
		end
	end

	local progress = LocalPlayer:GetAttribute(MISSION_PROGRESS_ATTRIBUTE)
	local how = if UserInputService.TouchEnabled and not UserInputService.MouseEnabled
		then "Drag your finger along a row"
		else "Drag along a row"
	return {
		cells = cells,
		built = built,
		template = template,
		size = PlacementGrid.occupiedSize("Fence", template:GetExtentsSize().Y),
		folder = folder,
		words = if type(progress) == "string" then ("%s  -  %s"):format(how, progress) else how,
	}
end

-- The map's card's UNLOCK / UPGRADE button, while a card is up
local function mapCardUpgrade(): GuiObject?
	local map = barracksMap()
	local button = map and map:FindFirstChild("Upgrade", true)
	return if button and button:IsA("GuiObject") and showing(button) then button else nil
end

-- The AIM button of the gun drawn, a touch screen's way to aim down the
-- sights: on the gun's own touch screen (TouchInputController), one per gun,
-- on while that gun is out
local BLASTER_TOUCH_GUI = "BlasterTouchGui"
local function aimButton(): GuiObject?
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	for _, gui in if playerGui then playerGui:GetChildren() else {} do
		if gui.Name == BLASTER_TOUCH_GUI and gui:IsA("ScreenGui") and gui.Enabled then
			local buttons = gui:FindFirstChild("Buttons")
			local button = buttons and buttons:FindFirstChild("AimButton")
			if button and button:IsA("GuiObject") then
				return button
			end
		end
	end
	return nil
end

--[=[
	What each Spotlight in TutorialConfig lights up, and the words over it.
	`always` for what should be there from the step's start -- said in the
	output when it is not; the perk only exists once the tree has been opened.
	`onHud` for one on the HUD, which is otherwise put away while the tutorial
	runs (_refreshScreens): it, and the Day/Night bar, stay. The keys are
	DayNightController's: N for the Day/Night button, K for skip. `when`, for
	one lit only while the moment calls for it (_wantedSpotlight). `round` for
	a round hole at least that many pixels across, and `keepOver` for a screen
	of PlayerGui's, by name, kept over the dark with the panel.
]=]
local SPOTLIGHTS = {
	BombSlot = {
		find = function()
			return slotFor(isBomb)
		end,
		hint = hintFor(nil),
		always = true,
	},
	GunSlot = {
		find = function()
			return slotFor(isGun)
		end,
		hint = hintFor(nil),
		always = true,
	},
	NightButton = {
		find = function(self)
			return self:_hudButton(DAY_NIGHT_BUTTON)
		end,
		hint = hintFor("N"),
		always = true,
		onHud = true,
	},
	DayButton = {
		find = function(self)
			return self:_hudButton(DAY_NIGHT_BUTTON)
		end,
		hint = hintFor("N"),
		always = true,
		onHud = true,
	},
	SkipButton = {
		find = function(self)
			return self:_hudButton("SkipWave")
		end,
		hint = hintFor("K"),
		always = true,
		onHud = true,
	},
	GunTier2 = {
		find = function()
			return perkButton("GunTier2")
		end,
		hint = hintFor(nil),
	},
	-- The NEXT GUN card's UNLOCK (GunUnlockController), there once the bones
	-- for the next tier are in: Step B's gun upgrade (the user, 12-10: "you
	-- show him the ui for upgradin the gun")
	GunUnlock = {
		find = function()
			return gunUnlockButton()
		end,
		hint = hintFor(nil, " to upgrade your gun"),
		when = function()
			return gunUnlockButton() ~= nil
		end,
	},
	-- The fence's row in the barracks map's list of defences, while the list
	-- is up: its card, to unlock it and to place it
	FenceRow = {
		find = function()
			return mapKindRow("Fence")
		end,
		hint = hintFor(nil, " to pick the fence"),
		when = function()
			return mapKindRow("Fence") ~= nil
		end,
	},
	-- The row to build, once the fence is picked: nothing lit, the row guide
	-- on the board says it all (tutorialRowGuide, put up with this one:
	-- _refreshSpotlight) -- the hand drawn along one row, the map's own ghost
	-- fences coming in behind it, the words and the count over it. (The user,
	-- 12-10: "you dont know that you have to place a row of fences and how to
	-- do it, i want to represent it visually")
	FenceDrag = {
		find = function()
			return nil
		end,
		hint = function(): string
			return ""
		end,
		dim = false,
		when = function()
			return barracksMap() ~= nil and mapKindRow("Fence") == nil and mapBoard() ~= nil
		end,
	},
	-- The wall built, the map still open: its X, the panel saying so being
	-- out of sight under the map
	MapClose = {
		find = function()
			return mapChrome("Close")
		end,
		hint = hintFor(nil, " to close the map"),
		dim = false,
		when = function()
			return mapChrome("Close") ~= nil
		end,
	},
	-- A defence's card's UNLOCK, while one is up in the map
	FenceUnlock = {
		find = function()
			return mapCardUpgrade()
		end,
		hint = hintFor(nil, " to unlock it"),
		when = function()
			return mapCardUpgrade() ~= nil
		end,
	},
	-- Not a step's own: what is in hand, put up whenever a step's Hands says it
	-- is in the way (_wantedSpotlight)
	Unequip = {
		find = function()
			return heldSlot()
		end,
		hint = hintFor(nil, " to put away"),
		always = true,
	},
	-- The button that drops what is carried and sells it back, there while a
	-- defence is in the hands -- the X key does the same
	DropButton = {
		find = function(self)
			return self:_hudButton(DROP_BUTTON)
		end,
		hint = xKeyHint,
		always = true,
	},
	-- The gun's AIM button, a touch screen's way to aim down the sights (the
	-- user, 11-17): lit for as long as the aim's gesture shows -- the gun out,
	-- the sights not up, no zombie down since the step came
	AimButton = {
		find = function()
			return aimButton()
		end,
		hint = function(): string
			return "Tap to aim"
		end,
		always = true,
		when = function(self)
			return self:_gestureWanted("AimDown")
		end,
	},
	-- How to throw the bomb, once the step has gone THROW_HELP_AFTER with it
	-- still in hand: a touch screen's THROW button, else the aim dot -- lit
	-- with nothing dimmed, the words saying what to do
	ThrowHelp = {
		find = function(self)
			if UiTouchButton.wanted() then
				return throwButton()
			end
			return self._dot
		end,
		hint = function(): string
			if UiTouchButton.wanted() then
				return "Tap to throw the bomb"
			elseif UserInputService.KeyboardEnabled then
				return "Click to throw the bomb"
			end
			return "Press R2 to throw"
		end,
		round = HOLD_HOLE,
		dim = false,
		when = function(self)
			local tool = heldTool()
			-- On a touch screen from the step's start, as the fight's Shoot button is ringed
			-- (the user, 12-10: the bomb's throw shown as the shooting is)
			return tool ~= nil
				and isBomb(tool)
				and atTheMine()
				and self._stepAt ~= nil
				and (UiTouchButton.wanted() or os.clock() - self._stepAt >= THROW_HELP_AFTER)
		end,
	},
	-- The HUD's barracks button, which opens the barracks map (BarracksController):
	-- once at the top of the screen with the arrow under it pointing up (the
	-- user, 12-02); a tile left of the hotbar since 12-09 (GameHud.buildGridSlot),
	-- so the arrow is over it pointing down. Nothing dimmed: the run is the
	-- player's own by then. Only while the map is shut.
	BarracksButton = {
		find = function()
			local hud = GameHud.get()
			local button = hud and hud.BarracksButton and hud.BarracksButton.Button
			return if button and button:IsA("GuiObject") then button else nil
		end,
		hint = hintFor(nil, " to open the map"),
		always = true,
		dim = false,
		when = function()
			return not barracksMap()
		end,
	},
	-- The map's UPGRADE BARRACKS, under its board: more lines on the grid.
	-- Only while the map is open -- the HUD is out of sight then, the panel
	-- with it, so the words over it say what it does.
	GridUpgrade = {
		find = function()
			local map = barracksMap()
			local button = map and map:FindFirstChild(GRID_UPGRADE_BUTTON, true)
			return if button and button:IsA("GuiObject") then button else nil
		end,
		hint = hintFor(nil, " to upgrade"),
		when = function()
			return barracksMap() ~= nil
		end,
	},
	-- The Base button, there while down in the mine: back up to base by it, or
	-- by the X key. Lit alone of its bar (the GoToBase Reveal), with nothing
	-- dimmed (the user, 12-10: "dont blacken the screen").
	BaseButton = {
		find = function(self)
			return self:_hudButton(BASE_BUTTON)
		end,
		hint = xKeyHint,
		dim = false,
		always = true,
	},
	-- The same, lit with nothing dimmed, for a step after the tutorial: the
	-- run is the player's own by then (UpgradePipes; the user, 12-09:
	-- "eventually do some puslating on the go to base button"). Only while it
	-- is out -- down in the mine -- the path to the board on the way meanwhile.
	BaseArrow = {
		find = function(self)
			return self:_hudButton(BASE_BUTTON)
		end,
		hint = xKeyHint,
		dim = false,
		when = function(self)
			local button = self:_hudButton(BASE_BUTTON)
			return button ~= nil and tutorialSpotlight.onScreen(button)
		end,
	},
	-- Nor this: the dot, in a round hole, through a step done by holding the
	-- click on its target (Hold) -- whenever the dot is on the target, till a
	-- hold has gone through on it. Out of the way while the click is held, as
	-- the dot is: the hold ring stands in for it. The line under the dot,
	-- saying what the hold does, and the ring are kept over the dark.
	Hold = {
		find = function(self)
			local target = self._target
			if self._heldOnce or not target then
				return nil
			end
			-- No dot on a touch screen in third person: the thing itself, held
			-- by a finger on it, framed wherever it is on the screen while it
			-- is in reach (_holdMark)
			if PromptHighlightController.touchThird() then
				return self:_holdMark(target)
			end
			return if self:_looking(target) then self._dot else nil
		end,
		hint = holdHint,
		round = HOLD_HOLE,
		keepOver = PROMPT_SCREEN,
	},
}

-- Night, or the sky going dark for it (GameplayService's DayNight, and where
-- it is going while it fades)
local function isNight(): boolean
	local state = workspace:GetAttribute("DayNight")
	if state == "Transitioning" then
		state = workspace:GetAttribute("DayNightNext")
	end
	return state == "Night"
end

-- The screen the panel is on, kept over the spotlight's dark
function TutorialController:_panelScreen(): LayerCollector?
	local panel = self._panel
	if not panel then
		return nil
	end
	return if panel:IsA("LayerCollector") then panel else panel:FindFirstAncestorWhichIsA("LayerCollector")
end

-- The mark the Hold hole is laid round: as small as the dot, the hole as big
-- as ever round it (HOLD_HOLE)
local HOLD_MARK_SIZE = 8

--[=[
	The step's target for the Hold spotlight on a touch screen in third person
	-- which has no dot, the thing being held by a finger on it instead
	(PromptHighlightController): an unseen mark on the middle of the thing
	where it is on the screen this frame, the camera turning or not, for the
	same small round hole and words the dot gets, there instead of the middle
	of the screen (the user, 11-23: "i want to have the hold click where the
	interactable model is").

	The middle of what is held for its prompt while it is in reach and
	outlined (PromptHighlightController:GetReachBox) -- else of the thing
	itself, once near enough to use a prompt (HANDS_REACH). Nil out of reach,
	behind the camera, or while a hold is going -- the ring round the finger
	stands in for it then.
]=]
function TutorialController:_holdMark(target): GuiObject?
	local object = target.object
	local camera = workspace.CurrentCamera
	if not (object and camera) or PromptHighlightController:IsInteracting() then
		return nil
	end

	local middle = nil
	local box = PromptHighlightController:GetReachBox(object)
	if box then
		middle = box.cframe.Position
	else
		local cframe, size = boundsOf(object)
		local character = LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not (cframe and size and root) then
			return nil
		end
		local away = (root.Position - cframe.Position).Magnitude - math.max(size.X, size.Y, size.Z) / 2
		if away > HANDS_REACH then
			return nil
		end
		middle = cframe.Position
	end
	local point = camera:WorldToViewportPoint(middle)
	if point.Z <= 0 then
		return nil
	end

	local mark = self._mark
	if not (mark and mark.Parent) then
		local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		if not playerGui then
			return nil
		end
		local screen = Instance.new("ScreenGui")
		screen.Name = "TutorialHoldMark"
		screen.ResetOnSpawn = false
		screen.IgnoreGuiInset = true
		screen.ScreenInsets = Enum.ScreenInsets.None
		screen.Parent = playerGui
		mark = Instance.new("Frame")
		mark.Name = "HoldMark"
		mark.AnchorPoint = Vector2.new(0.5, 0.5)
		mark.Size = UDim2.fromOffset(HOLD_MARK_SIZE, HOLD_MARK_SIZE)
		mark.BackgroundTransparency = 1
		mark.BorderSizePixel = 0
		mark.Parent = screen
		self._mark = mark
	end

	local at = Vector2.new(point.X, point.Y) - viewportOrigin(mark.Parent :: ScreenGui)
	mark.Position = UDim2.fromOffset(at.X, at.Y)
	return mark
end

--[=[
	The spotlight the moment calls for. What is in hand, when the step's Hands
	says it is in the way of using the target and the player has come near
	enough to be about to try. Otherwise, through a step done by holding on
	its target, the dot -- but the step's own spotlight once what that is on
	is up, as the perk is once the Calculator stood on has opened the tree --
	and otherwise the step's own, if it has one.
]=]
function TutorialController:_wantedSpotlight(): string?
	local step = self._step
	-- Nothing while the step's words are still coming out
	if not step or not self._ready then
		return nil
	end

	local fits = step.Hands and HANDS[step.Hands]
	local tool = heldTool()
	local target = self._target
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if fits and tool and not fits(tool) and target and root then
		local centre = targetNow(target)
		if (root.Position - centre).Magnitude <= HANDS_REACH then
			return "Unequip"
		end
	end

	local named = step.Spotlight
	-- A touch screen's own, where the step has one (TouchSpotlight)
	if step.TouchSpotlight and UiTouchButton.wanted() then
		named = step.TouchSpotlight
	end
	-- Only while the moment calls for it, for one that says when -- of a list,
	-- the first whose moment it is
	local own = nil
	for _, kind in if type(named) == "table" then named else { named } do
		local spotlight = SPOTLIGHTS[kind]
		if spotlight and not (spotlight.when and not spotlight.when(self)) then
			own = kind
			break
		end
	end
	if step.Hold then
		local spotlight = own and SPOTLIGHTS[own]
		local thing = spotlight and spotlight.find(self)
		if not (thing and tutorialSpotlight.onScreen(thing)) then
			return "Hold"
		end
	end
	return own
end

-- The spotlight the moment calls for up, or none -- only on a change, so one
-- already up keeps going undisturbed
function TutorialController:_refreshSpotlight()
	local kind = self:_wantedSpotlight()
	if kind == self._spotlightKind then
		return
	end
	self._spotlightKind = kind

	-- The row to build: the finger drawn along it, with its spotlight
	if kind == "FenceDrag" then
		tutorialRowGuide.show(mapRow)
	else
		tutorialRowGuide.hide()
	end

	local spotlight = kind and SPOTLIGHTS[kind]
	if not spotlight then
		tutorialSpotlight.hide()
		self:_refreshScreens()
		return
	end

	-- Over the dark: the panel, the messages (the errors saying why something
	-- is refused -- over the dark on their own, unless it is over the aim
	-- dot's screen, which is over every other: the Hold), and whatever this
	-- one keeps there
	local above = {}
	local panelScreen = self:_panelScreen()
	if panelScreen then
		table.insert(above, panelScreen)
	end
	local messages = self._notifications and self._notifications:FindFirstAncestorWhichIsA("ScreenGui")
	if messages then
		table.insert(above, messages)
	end
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local kept = spotlight.keepOver and playerGui and playerGui:FindFirstChild(spotlight.keepOver)
	if kept and kept:IsA("LayerCollector") then
		table.insert(above, kept)
	end
	-- And the gesture, saying what to do with what is lit -- the hold, round
	-- the dot on the pocket
	table.insert(above, tutorialGesture.screen())

	local since, warned = os.clock(), false
	local function find(): GuiObject?
		local thing = spotlight.find(self)
		if not thing and spotlight.always and not warned and os.clock() - since > MISSING_WARN then
			warned = true
			warn(("[Tutorial] nothing on screen to spotlight for %s"):format(kind))
		end
		return thing
	end
	-- Never dimmed at night: it is dark enough, and the zombies have to be seen
	-- -- nor ever, for one that says so
	-- -- nor through a step with the whole HUD there (FullHud): calm, the
	-- player's own run by then
	local function dim(): boolean
		local step = self._step
		return spotlight.dim ~= false and not isNight() and not (step and step.FullHud)
	end
	tutorialSpotlight.show(
		find,
		spotlight.hint,
		{ above = above, round = spotlight.round, dim = dim, below = spotlight.below }
	)
	self:_refreshScreens()
end

-- A UI by its tag, whole
local function tagged(tag: string): () -> { GuiObject }
	return function()
		local ui = UIController:GetUI(tag)
		return if ui and ui:IsA("GuiObject") then { ui } else {}
	end
end

-- Lines of the bar with the player's oil, dollars and bones on it, by name
local function onPetrolDollars(...: string): () -> { GuiObject }
	local names = { ... }
	return function()
		local bar = UIController:GetUI(PETROL_DOLLARS_UI)
		local found = {}
		for _, name in names do
			local line = bar and bar:FindFirstChild(name)
			if line and line:IsA("GuiObject") then
				table.insert(found, line)
			end
		end
		return found
	end
end

--[=[
	What each Reveal in TutorialConfig brings back of the HUD, by the tags its
	controllers find it by. The bar the oil, dollars and bones share comes back
	a line at a time, the rest of it staying away.
]=]
-- One of the world bar's buttons alone, the rest of their column kept away
local function onDayNight(name: string): () -> { GuiObject }
	return function()
		local column = buttonColumn()
		local button = column and column:FindFirstChild(name, true)
		return if button and button:IsA("GuiObject") then { button } else {}
	end
end

-- The world bar, with its buttons' column (what of it shows is the buttons'
-- own: DayNightController's, the tutorial's locks among them)
local function dayNightBar(): { GuiObject }
	local found = {}
	local bar = UIController:GetUI(DAY_NIGHT_UI)
	if bar and bar:IsA("GuiObject") then
		table.insert(found, bar)
	end
	local column = buttonColumn()
	if column then
		table.insert(found, column)
	end
	return found
end

local REVEALS = {
	-- The oil tank card: the oil, what the tank holds, its health
	Petrol = tagged(STATS_UI),
	BarrelFill = tagged("BarrelReload"),
	Dollars = onPetrolDollars("Cash"),
	DayNight = dayNightBar,
	Health = tagged(PLAYER_UI),
	-- On the player card, with health
	Armour = tagged(PLAYER_UI),
	Informator = tagged("Informator"),
	Bones = onPetrolDollars("Bones"),
	-- The Drop button alone
	DefenceDrop = onDayNight(DROP_BUTTON),
	-- The Base button alone
	GoToBase = onDayNight(BASE_BUTTON),
}
for _, step in TutorialConfig.Steps do
	for _, name in step.Reveal or {} do
		if not REVEALS[name] then
			warn(("[Tutorial] step %s reveals %s, which is none of REVEALS"):format(step.Id, name))
		end
	end
end

--[=[
	The rest of the HUD put away while the panel is up (tutorialScreens): only
	the panel and the aim dot stay -- the hotbar, Satchel's, is not touched --
	with what the steps so far have brought back (Reveal), and what the
	spotlight is on when that is on the HUD, with the Day/Night bar it belongs
	to. The messages stay too, but only the errors: what says why something
	was refused, with nothing else on screen to say it
	(NotificationController:SetErrorsOnly). All of it back once the tutorial
	is over, and while the player is dead, for the respawn screen.
]=]
function TutorialController:_refreshScreens()
	-- A step for after the tutorial (After) leaves the HUD as it is: the run
	-- is the player's own by then -- and so does one from Step A's mission on
	-- (FullHud; the user, 12-10: "after the players sells it's first barrel,
	-- you give access to all the UI")
	if not (self._step and self._panel) or self._step.After or self._step.FullHud or isLocalPlayerDead() then
		tutorialScreens.release()
		NotificationController:SetErrorsOnly(false)
		return
	end

	NotificationController:SetErrorsOnly(true)
	local keep = { self._panel }
	if self._dot then
		table.insert(keep, self._dot)
	end
	if self._mark then
		table.insert(keep, self._mark)
	end
	if self._notifications then
		table.insert(keep, self._notifications)
	end
	-- A touch screen's buttons for what is in the hands -- a bomb's THROW
	-- (UiTouchButton). Registered with the HUD so they hide with it
	-- (TouchJumpController), they went with the rest of it here: with no
	-- click, a bomb could not be thrown at all. Each shows only while its
	-- own thing is in hand, and only on a touch screen.
	table.insert(keep, UiTouchButton.box())
	for index = 1, self._reached do
		for _, name in TutorialConfig.Steps[index].Reveal or {} do
			local reveal = REVEALS[name]
			if reveal then
				for _, gui in reveal() do
					table.insert(keep, gui)
				end
			end
		end
	end
	local spotlight = self._spotlightKind and SPOTLIGHTS[self._spotlightKind]
	if spotlight and spotlight.onHud then
		local thing = spotlight.find(self)
		if thing then
			table.insert(keep, thing)
		end
		if self._dayNightHud then
			table.insert(keep, self._dayNightHud)
		end
	end
	tutorialScreens.only(keep)
end

local STEPS_BY_ID = {}
-- [step] = its place in TutorialConfig.Steps
local ORDER = {}
for index, step in TutorialConfig.Steps do
	STEPS_BY_ID[step.Id] = step
	ORDER[step] = index
end
-- Where the step that teaches the Drop button is: it is held back till then
-- (DROP_HELD_ATTRIBUTE)
local DROP_STEP = STEPS_BY_ID.DropDefence and ORDER[STEPS_BY_ID.DropDefence]

--[=[
	A goal met (WIN_ATTRIBUTE), the step it was the goal of just left, with
	`cash` the dollars it made. On the panel, the whole of its goal with the
	tick at its end -- or the dollars, "+$40" -- and the sound (TutorialPanel's
	Win), the count put away; the next goal written only WIN_HOLD later, its
	arrows out once its words are, as ever. A step come meanwhile has its own
	way on (_setStep).
]=]
function TutorialController:_showWin(cash: number)
	local panel = self._panel
	if not panel then
		self:_showStep()
		return
	end
	-- The goal's typing stopped, the whole of it shown
	self._typing += 1
	if self._body then
		self._body.MaxVisibleGraphemes = -1
	end
	if self._progress then
		self._progress.Visible = false
	end
	self._winShowing = true
	panel:SetAttribute("Win", if cash > 0 then ("+$%d"):format(cash) else "Tick")
	local token = self._token
	task.delay(WIN_HOLD, function()
		if self._token ~= token then
			return
		end
		self._winShowing = false
		panel:SetAttribute("Win", nil)
		self:_showStep()
	end)
end

-- The step the server has the player on, onto the screen
function TutorialController:_setStep(id: string?)
	local step = id and STEPS_BY_ID[id]
	-- Nothing on screen for a Hidden one (free play)
	if step and step.Hidden then
		step = nil
	end
	if step == self._step then
		return
	end
	-- The step left with its goal met (WIN_ATTRIBUTE, told just before):
	-- its win shown first (_showWin)
	local left = self._step
	local won = self._won
	self._won = nil
	local cash = if left and won and won.id == left.Id then won.cash else nil
	-- A win still up from the step before: over, for this one
	if self._winShowing then
		self._winShowing = false
		if self._panel then
			self._panel:SetAttribute("Win", nil)
		end
	end
	self._step = step
	-- Further than ever: what it brings back of the HUD is back from now on
	if step then
		self._reached = math.max(self._reached, ORDER[step])
	end
	self._token += 1
	self._heldOnce = false
	self._leftAtStep = tonumber(workspace:GetAttribute(ZOMBIES_LEFT_ATTRIBUTE))
	self._target = nil
	self._corners = {}
	self._via = nil
	self._outOfSight = 0
	-- A step's arrows held back afresh (TargetAfter)
	self._arrowsDue = nil
	self._arrowsWithheld = nil
	-- Its words first: the last step's spotlight goes while they come out
	self._ready = false
	-- One defence at a time from the step's start, its words still coming out
	LocalPlayer:SetAttribute(ONE_AT_A_TIME_ATTRIBUTE, if step and step.OneAtATime then true else nil)
	-- No Drop button, nor selling with its key, till the step that teaches it:
	-- the whole wall laid first
	LocalPlayer:SetAttribute(
		DROP_HELD_ATTRIBUTE,
		if step and DROP_STEP and self._reached < DROP_STEP then true else nil
	)

	self:_refreshSpotlight()
	self:_refreshGesture()
	self:_refreshBuildSpot()
	self:_refreshZone()
	if cash then
		self:_showWin(cash)
	else
		self:_showStep()
	end
	self:_refreshScreens()
	self:_refreshSlowMotion()
	self:_update()
end

-- One half of a glowing arrowhead `length` long and `width` across, `thickness`
-- thin: a wedge with its right angle at the middle of the arrow's back
local function makeHalf(name: string, length: number, width: number, thickness: number): WedgePart
	local part = Instance.new("WedgePart")
	part.Name = name
	part.Size = Vector3.new(thickness, width / 2, length)
	part.Color = ARROW_COLOR
	part.Material = Enum.Material.Neon
	part.Transparency = ARROW_TRANSPARENCY
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = HIDDEN
	return part
end

function TutorialController:onStart()
	self._folder = Instance.new("Folder")
	self._folder.Name = "TutorialPath"
	self._folder.Parent = workspace

	-- All the arrows there will ever be, made once
	for slot = 1, POOL do
		local arrow = {
			left = makeHalf("ArrowLeft", ARROW_LENGTH, ARROW_WIDTH, ARROW_THICKNESS),
			right = makeHalf("ArrowRight", ARROW_LENGTH, ARROW_WIDTH, ARROW_THICKNESS),
		}
		arrow.left.Parent = self._folder
		arrow.right.Parent = self._folder
		self._arrows[slot] = arrow
	end

	self._marker = {
		left = makeHalf("MarkerLeft", MARKER_LENGTH, MARKER_WIDTH, MARKER_THICKNESS),
		right = makeHalf("MarkerRight", MARKER_LENGTH, MARKER_WIDTH, MARKER_THICKNESS),
	}

	-- Seen through the rock round it, in the path's own gold
	local highlight = Instance.new("Highlight")
	highlight.Name = "PocketHighlight"
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.FillColor = ARROW_COLOR
	highlight.OutlineColor = ARROW_COLOR
	highlight.OutlineTransparency = 0
	highlight.FillTransparency = POCKET_FILL_FAINT
	highlight.Enabled = false
	highlight.Parent = self._folder
	self._pocketHighlight = highlight

	-- How the world looks and sounds whenever it is slowed
	tutorialSlowMotion.start()
	-- No Reset in Roblox's menu while the tutorial holds it back
	tutorialReset.start()

	self._agent = PathfindingService:CreatePath(AGENT)

	task.spawn(function()
		-- Built with the HUD (GameHud, TutorialPanel): asked of it rather than
		-- of the tag, which an old Studio copy of the panel can still hold for
		-- a moment before the HUD takes the old screens out. Whatever has the
		-- tag, should the HUD not have been built.
		local hud = GameHud.get()
		local panel = hud and hud.Tutorial and hud.Tutorial.Frame
		local waitedSince = os.clock()
		while not panel and os.clock() - waitedSince < PANEL_WAIT do
			panel = UIController:GetUI(UI_TAG)
			if not panel then
				task.wait(0.1)
			end
		end
		if panel then
			self._panel = panel
			local function label(name: string): TextLabel?
				local found = panel:FindFirstChild(name, true)
				return if found and found:IsA("TextLabel") then found else nil
			end
			self._title = label("Title")
			self._progress = label("Progress")
			self._body = label("Body")
			-- No Body: the first TextLabel in it that is neither of the others
			if not self._body then
				if panel:IsA("TextLabel") then
					self._body = panel
				else
					for _, descendant in panel:GetDescendants() do
						if
							descendant:IsA("TextLabel")
							and descendant ~= self._title
							and descendant ~= self._progress
						then
							self._body = descendant
							break
						end
					end
				end
			end
			if not self._body then
				warn("[Tutorial] the UI tagged " .. UI_TAG .. " has no TextLabel to write the steps on")
			end
			setShown(panel, false)
		else
			warn("[Tutorial] no UI tagged " .. UI_TAG .. " -- the steps are not shown")
		end
		self._dayNightHud = UIController:GetUI(DAY_NIGHT_UI)
		self._dot = UIController:GetUI(DOT_UI)
		self._notifications = UIController:GetUI(NOTIFICATIONS_UI)

		-- Nothing on screen under the intro: the steps from when it is over
		SpawnIntroController:OnDone(function()
			self:_setStep(LocalPlayer:GetAttribute(STEP_ATTRIBUTE))
			LocalPlayer:GetAttributeChangedSignal(STEP_ATTRIBUTE):Connect(function()
				self:_setStep(LocalPlayer:GetAttribute(STEP_ATTRIBUTE))
			end)
			-- A goal met, told just before the step after it comes: its win
			-- shown as the step changes (_setStep)
			LocalPlayer:GetAttributeChangedSignal(WIN_ATTRIBUTE):Connect(function()
				local value = LocalPlayer:GetAttribute(WIN_ATTRIBUTE)
				local id, cash = nil, nil
				if type(value) == "string" then
					id, cash = string.match(value, "^([^#]+)#%d+#(%d+)$")
				end
				self._won = if id then { id = id, cash = tonumber(cash) or 0 } else nil
			end)
			for _, attribute in { "Bones", MISSION_PROGRESS_ATTRIBUTE } do
				LocalPlayer:GetAttributeChangedSignal(attribute):Connect(function()
					self:_refreshProgress()
				end)
			end
			-- The goal's dollars come or change: the words that say them again ({Goal})
			LocalPlayer:GetAttributeChangedSignal(GOAL_ATTRIBUTE):Connect(function()
				local step = self._step
				if step and self._body and not self._winShowing and string.find(step.Text or "", "{Goal}", 1, true) then
					self._body.Text = self:_bodyText()
				end
			end)
			-- And the dollars, against what one more pipe costs (PipePrice)
			for _, attribute in { "Dollars", "NumberOfPipes" } do
				workspace:GetAttributeChangedSignal(attribute):Connect(function()
					self:_refreshProgress()
				end)
			end
			-- A hold gone through with the dot on the step's target: the
			-- player has it, and is not told again this step
			-- Aim taken up or let go: the aim's gesture and the world's speed
			-- at once, not at the next look
			LocalPlayer:GetAttributeChangedSignal(AIM_HELD_ATTRIBUTE):Connect(function()
				self:_refreshGesture()
				self:_refreshSpotlight()
				self:_refreshSlowMotion()
			end)
			ProximityPromptService.PromptTriggered:Connect(function(prompt)
				local target = self._target
				-- Looked at, or -- a finger on it, in third person on a touch
				-- screen -- its own prompt
				local object = target and target.object
				if target and (self:_looking(target) or (object and prompt:IsDescendantOf(object))) then
					self._heldOnce = true
				end
			end)

			RunService.RenderStepped:Connect(function(dt)
				self:_render(dt)
			end)

			while true do
				task.wait(UPDATE_INTERVAL)
				self:_update()
				-- What is in hand, and how near the target is, change as the
				-- player goes: the spotlight with them
				self:_refreshSpotlight()
				-- And the HUD: a piece added since, a death, a button come out
				self:_refreshScreens()
				-- And the gesture: a defence taken into the hands or put down
				self:_refreshGesture()
				-- And the squares: one with a fence landed on it goes out
				self:_refreshBuildSpot()
				-- And the zone: walked into or out of
				self:_refreshZone()
				-- And the world's speed: a spotlight come up or gone, a death
				self:_refreshSlowMotion()
			end
		end)
	end)
end

return TutorialController
