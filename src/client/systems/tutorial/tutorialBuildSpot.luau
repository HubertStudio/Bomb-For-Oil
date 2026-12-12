--!nonstrict

--[=[
	Where, and how, the tutorial's first fences go down: blueprints of them
	standing on the grid, the aim drawn onto them, and the screen showing what
	to do -- so a big grid seen for the first time is no puzzle.

	THE SQUARES. A line of TutorialConfig.WallFences squares on the grid --
	the first fence's, clicked down, at its left end, and the wall's going on
	to the right of it -- picked once, the first time they are asked for, kept
	for the rest of the run, and told to the server (TutorialService's
	BuildLine), which holds the fences to them:

	  The map's own, if it has one: the part tagged TutorialBuildSpot, on the
	  grid -- the first square under it, the line on along its front
	  (LookVector), squared to the grid.

	  Otherwise in front of the player, from where they are as the first fence
	  is to go down: on the Placeble surface nearest them, running across
	  their view, left to right as they see it, so the drag is sideways --
	  its middle in front of them, in the nearest row far enough off for the
	  whole of it to be seen at once (awayFor), and never under their feet.
	  Slid along it, and further in, past anything already standing there; cut
	  short where something stands, should nowhere be clear.

	THE BLUEPRINTS. On every square still to be built on, the fence that goes
	there: the very model the player carries, turned to stand long along the
	line, so the line is a wall -- drawn as a gold hologram (ForceField), a
	light scanning up through it and a glow on the ground under it; and over
	the one to build next, a pillar of light to find it by from anywhere. One
	goes out while the fence being placed stands on it (the preview takes its
	place) and while one is on its way down there, and for good once a fence
	lands on it: sparks, words popping up over it -- NICE!, 2/3, WALL BUILT!
	-- and a chime.

	THE ASSIST. While they are up the fences go nowhere else, and in order
	(placementPreview's assist, strict): the aim is drawn onto the next of
	them only -- aimed anywhere near it, the fence goes there, turned as its
	blueprint is -- and dragged from it, the line lays on along the rest as
	far as the drag goes. Aimed anywhere else there is nothing to place, and a
	click says where to go (REFUSALS). The server holds to the same.

	THE GUIDE, once the step's words are out -- or from its start, as the step
	has it (TutorialConfig's GuideAtOnce) -- and while a fence is in hand
	(tutorialBuildAim, tutorialGesture): a reticle round the blueprint to
	build next, dots flowing to it from the aim and the gesture under it,
	AIM HERE. Locked on -- the reticle green and tight, a tick -- CLICK; or,
	for a line, HOLD & DRAG, chevrons along the rest; LET GO at its end.
	Stopped short of the end, KEEP GOING pops up over where it was left off,
	and the guide takes it on from there. A touch screen has no aim to bring
	over -- a finger on the square places there (placementPreview) -- so no
	dots and no AIM HERE: TAP, or HOLD & DRAG, on it from the start.

	  tutorialBuildSpot.show(kind, from, guide)  "One": the line's first
	                         square; "Line": every one of it still free.
	                         The guide too, with `guide`.
	  tutorialBuildSpot.hide()
	  tutorialBuildSpot.isUp()     shown, with a fence in hand: the step being
	                               shown, for its slow motion
	  tutorialBuildSpot.target(kind, from)   the square the path goes to --
	                         { surface, centre, top } -- or nil with no grid
	  tutorialBuildSpot.reset()    forgets the squares (the run over)
]=]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local InstantSound = shared("InstantSound")
local Net = shared("Net")
local PlacedDefenceController = shared("PlacedDefenceController")
local PlacementGrid = shared("PlacementGrid")
local TutorialConfig = shared("TutorialConfig")
local isThirdPerson = shared("isThirdPerson")
local modelYawCorrection = shared("modelYawCorrection")
local placementPreview = shared("placementPreview")
local stableAim = shared("stableAim")
local tutorialBuildAim = shared("tutorialBuildAim")
local tutorialGesture = shared("tutorialGesture")

local LocalPlayer = Players.LocalPlayer

-- The server told where the fences go: (surface, { x1, z1, x2, z2, ... })
local buildLine = Net.Client("Tutorial"):Event("BuildLine")

-- The map's own first square, and the way the line goes from it
local SPOT_TAG = "TutorialBuildSpot"
-- A placed defence's server part (BarracksService), its placer's UserId on
-- it as Owner: where one is down, and whose
local PLACED_TAG = "PlacedDefence"
-- What a defence may stand inside (placementPreview): not in the way
local IGNORE_TAG = "IgnoreBlocker"
-- On the player while a defence is carried (BarracksService): its name and level
local DEFENCE_ATTRIBUTE = "Defence"
local LEVEL_ATTRIBUTE = "DefenceLevel"
-- What the blueprints show, should there be nothing in hand to go by
local DEFAULT_DEFENCE = "Fence"

local CELL = PlacementGrid.CELL_SIZE
local SQUARES = math.max(TutorialConfig.WallFences or 3, 1)

-- Picking them: the nearest row far enough off for the whole line to be seen
-- at once -- its ends no more than VIEW_HALF degrees off straight ahead, seen
-- from CAMERA_BACK studs behind the player, as the camera mostly is -- and
-- never nearer than MIN_AWAY (across the ground, to a square's middle); then
-- slid up to SLIDE squares either way along it, and up to DEEPER rows further
-- in, past anything in the way -- a box BLOCK_HEIGHT tall over each square,
-- BLOCK_INSET in from its sides
local MIN_AWAY = 8
local VIEW_HALF = 40
local CAMERA_BACK = 12
local SLIDE = 5
local DEEPER = 5
local BLOCK_HEIGHT = 4
local BLOCK_INSET = 0.3

-- The blueprints, in gold as the path is (TutorialController): shimmering
-- holograms of the fence. Under each a glow INSET in from the cell's sides,
-- THICK thin, LIFT over the surface -- over the grid's own lines (gridOverlay)
-- -- breathing between its two see-throughs every GLOW_PULSE seconds; a light
-- SCAN_MARGIN wider than the fence scanning up through it every SCAN_TIME.
local GOLD = Color3.fromRGB(255, 206, 92)
local INSET = 0.35
local THICK = 0.05
local LIFT = 0.1
local GLOW_FAINT, GLOW_STRONG = 0.82, 0.55
local GLOW_PULSE = 0.9
local SCAN_MARGIN = 0.5
local SCAN_TIME = 1.6
local SCAN_TRANSPARENCY = 0.3
local GLOW_INFO = TweenInfo.new(GLOW_PULSE, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
local SCAN_INFO = TweenInfo.new(SCAN_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, -1)
-- With no fence to copy: a panel this big
local FALLBACK_SIZE = Vector3.new(CELL - 0.4, 4, 0.8)

-- The pillar over the next to build, to find it by from far off: this tall;
-- a soft beam this wide at its foot and its head round a core this wide, each
-- this see-through at its foot, gone by its head. Only from afar: gone with
-- the camera nearer it than PILLAR_NEAR -- the blueprint and the guide are
-- plain to see by then, and a beam that close washes over the screen -- and
-- fading in out to PILLAR_FAR, in PILLAR_STEPS steps.
local PILLAR_HEIGHT = 34
local PILLAR_WIDTH = { 2.4, 0.8 }
local PILLAR_TRANSPARENCY = 0.82
local CORE_WIDTH = { 0.7, 0.2 }
local CORE_TRANSPARENCY = 0.5
local PILLAR_NEAR = 40
local PILLAR_FAR = 75
local PILLAR_STEPS = 10

-- The aim drawn onto a square from this far off (studs, the aim's ray from
-- the middle of the fence standing there): placementPreview's assist
local ASSIST_REACH = 6
-- A placed defence this near a square's middle, across the surface, and no
-- further over it than ON_SQUARE_HEIGHT, is on it
local ON_SQUARE = 1
local ON_SQUARE_HEIGHT = 20

-- A fence of the player's landing on a square: its sparks and words this long
-- after the server has it there -- about when it comes down from its throw
-- (playThrow, playPlacement) -- this many sparks
local LAND_DELAY = 0.6
local SPARKS = 34
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local SPARK_LIFT = 0.6

-- The gesture under the reticle: this far below the blueprint's box (over
-- it, with no room below), and kept this far in from the screen's edges --
-- design pixels (tutorialBuildAim.scale)
local GESTURE_GAP = 28
local EDGE_GAP = 8

-- Heard (SoundCatalog): the aim locking on, a fence landing on one, the last
local LOCK_SOUND = "ProximitySelect"
local LAND_SOUND = "RewardCollect"
local DONE_SOUND = "Achievement"
local LOCK_GAP = 0.12

-- What a click anywhere but the next square says (placementPreview's assist)
local REFUSALS = {
	One = "Build it on the glowing fence!",
	Line = "Carry on from the fence in the light!",
}
-- A drag let go of short of the end of the line: KEEP GOING popping up over
-- where it was left off, this long after -- once what it laid is on its way
local RESUME_WORDS = "KEEP GOING!"
local RESUME_DELAY = 0.25

local tutorialBuildSpot = {}

local folder: Folder? = nil
-- The squares picked, or nil: { surface, frame, size, turns, blueprint,
-- squares } -- each square { cell = { x, z, taken }, cframe, centre, mid,
-- top, corners, localX, localZ, holder, tweens, visible }
local spot = nil
-- What is being shown ("One", "Line", nil); whether the guide is too
local mode: string? = nil
local guideOn = false
local connection: RBXScriptConnection? = nil
local placedConnection: RBXScriptConnection? = nil
local unplacedConnection: RBXScriptConnection? = nil
-- The pillar, and the square it stands on
local pillar: Part? = nil
local pillarAt = nil
-- Its beams, each with how see-through its foot is at full strength, and the
-- strength they were last drawn at (setPillarFade)
local pillarBeams = {}
local pillarFade = -1
-- The sparks: their part, and what throws them
local sparkPart: Part? = nil
local sparkEmitter: ParticleEmitter? = nil
-- Whether the guide was locked on last frame; whether the gesture is this
-- one's to put away
local wasLocked = false
local gestureMine = false
-- Whether a drag along the squares was under way last frame, and which KEEP
-- GOING is being waited on (resumeLater)
local wasDragging = false
local resumeToken = 0

local function sign(value: number): number
	return if value < 0 then -1 else 1
end

local function getFolder(): Folder
	if not folder or not folder.Parent then
		local made = Instance.new("Folder")
		made.Name = "TutorialBuildSpot"
		made.Parent = workspace
		folder = made
	end
	return folder :: Folder
end

-- A part nothing hits, finds or aims at: the aim goes straight through to the
-- grid (placementPreview)
local function makePart(name: string, size: Vector3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = GOLD
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

-- ── picking them ─────────────────────────────────────────────────────

-- The point of a surface's top nearest `from`, in the surface's own space
local function nearestOn(frame: CFrame, size: Vector3, from: Vector3): Vector3
	local point = frame:PointToObjectSpace(from)
	return Vector3.new(
		math.clamp(point.X, -size.X / 2, size.X / 2),
		size.Y / 2,
		math.clamp(point.Z, -size.Z / 2, size.Z / 2)
	)
end

-- The Placeble surface nearest `from` with a square on it at all, and its frame
local function nearestSurface(from: Vector3): (Instance?, CFrame?, Vector3?)
	local best, bestFrame, bestSize, bestAway = nil, nil, nil, math.huge
	for _, surface in CollectionService:GetTagged(PlacementGrid.TAG) do
		if not surface:IsDescendantOf(workspace) then
			continue
		end
		local frame, size = PlacementGrid.getSurfaceFrame(surface)
		if not frame then
			continue
		end
		local countX, countZ = PlacementGrid.getBounds(size)
		if countX < 1 or countZ < 1 then
			continue
		end
		local away = (frame:PointToWorldSpace(nearestOn(frame, size, from)) - from).Magnitude
		if away < bestAway then
			best, bestFrame, bestSize, bestAway = surface, frame, size, away
		end
	end
	return best, bestFrame, bestSize
end

--[=[
	`length` squares from (x, z) on, (ax, az) apart -- one of them 1 or -1, the
	other 0 -- slid back onto the grid where they would run off it: each
	{ x, z, cframe }, the cframe its middle on the surface's top. Nil when they
	still do not fit.
]=]
local function lineFrom(frame: CFrame, size: Vector3, x: number, z: number, ax: number, az: number, length: number)
	local countX, countZ = PlacementGrid.getBounds(size)
	local count = if ax ~= 0 then countX else countZ
	local start = if ax ~= 0 then x else z
	local step = if ax ~= 0 then ax else az
	local low = math.min(start, start + step * (length - 1))
	local high = low + length - 1
	local shift = if low < 0 then -low elseif high > count - 1 then count - 1 - high else 0
	if ax ~= 0 then
		x += shift
	else
		z += shift
	end

	local cells = {}
	for index = 0, length - 1 do
		local cellX, cellZ = x + ax * index, z + az * index
		local cframe = PlacementGrid.toWorld(frame, size, cellX, cellZ, 1, 1)
		if not cframe then
			return nil
		end
		table.insert(cells, { x = cellX, z = cellZ, cframe = cframe })
	end
	return cells
end

-- What is not in the way of a square: the surface itself, everyone, and what
-- a defence may stand inside
local function blockFilter(surface: Instance): { Instance }
	local filter = { surface }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(filter, player.Character)
		end
	end
	for _, instance in CollectionService:GetTagged(IGNORE_TAG) do
		table.insert(filter, instance)
	end
	return filter
end

local overlapParams = OverlapParams.new()
overlapParams.FilterType = Enum.RaycastFilterType.Exclude

-- How many of `cells`, from the first on, have nothing standing on them
local function freeFromStart(cells, filter: { Instance }): number
	overlapParams.FilterDescendantsInstances = filter
	local boxSize = Vector3.new(CELL - BLOCK_INSET * 2, BLOCK_HEIGHT, CELL - BLOCK_INSET * 2)
	for index, cell in cells do
		local box = cell.cframe * CFrame.new(0, BLOCK_HEIGHT / 2 + 0.1, 0)
		if #workspace:GetPartBoundsInBox(box, boxSize, overlapParams) > 0 then
			return index - 1
		end
	end
	return #cells
end

-- How far off the player a line of `length` squares, its middle in front of
-- them, is seen whole: its ends VIEW_HALF off straight ahead from CAMERA_BACK
-- behind them -- and never nearer than MIN_AWAY
local function awayFor(length: number): number
	local half = (length - 1) * CELL / 2
	return math.max(MIN_AWAY, half / math.tan(math.rad(VIEW_HALF)) - CAMERA_BACK)
end

-- The map's own (SPOT_TAG): the first square under the tagged part, the line
-- along its front. Its surface, frame, cells, and the step between them.
local function pickMapped()
	for _, mark in CollectionService:GetTagged(SPOT_TAG) do
		if not mark:IsA("BasePart") or not mark:IsDescendantOf(workspace) then
			continue
		end
		local surface, frame, size = nearestSurface(mark.Position)
		if not surface then
			continue
		end
		local look = frame:VectorToObjectSpace(mark.CFrame.LookVector)
		local ax, az = 0, 0
		if math.abs(look.X) >= math.abs(look.Z) then
			ax = sign(look.X)
		else
			az = sign(look.Z)
		end
		local countX, countZ = PlacementGrid.getBounds(size)
		local x, z = PlacementGrid.toCell(frame, size, mark.Position, 1, 1)
		x, z = math.clamp(x, 0, countX - 1), math.clamp(z, 0, countZ - 1)
		local length = math.min(SQUARES, if ax ~= 0 then countX else countZ)
		local cells = lineFrom(frame, size, x, z, ax, az, length)
		if cells then
			return surface, frame, size, cells, ax, az
		end
	end
	return nil
end

-- In front of the player at `from` (see the top)
local function pickInFront(from: Vector3)
	local surface, frame, size = nearestSurface(from)
	if not surface then
		return nil
	end
	local countX, countZ = PlacementGrid.getBounds(size)

	-- Ahead: from the player onto the surface -- or, on it already, the way
	-- the camera looks -- and to the right of that, across the view
	local nearest = frame:PointToWorldSpace(nearestOn(frame, size, from))
	local ahead = (nearest - from) * Vector3.new(1, 0, 1)
	if ahead.Magnitude < 1 then
		local camera = workspace.CurrentCamera
		ahead = (if camera then camera.CFrame.LookVector else -Vector3.zAxis) * Vector3.new(1, 0, 1)
		if ahead.Magnitude < 1e-3 then
			ahead = -Vector3.zAxis
		end
	end
	ahead = ahead.Unit
	local right = ahead:Cross(Vector3.yAxis)

	-- On the grid's own axes: the line along whichever is nearer across the
	-- view, left to right; further in along the other
	local localRight = frame:VectorToObjectSpace(right)
	local localAhead = frame:VectorToObjectSpace(ahead)
	local ax, az, dx, dz = 0, 0, 0, 0
	if math.abs(localRight.X) >= math.abs(localRight.Z) then
		ax, dz = sign(localRight.X), sign(localAhead.Z)
	else
		az, dx = sign(localRight.Z), sign(localAhead.X)
	end
	local length = math.min(SQUARES, if ax ~= 0 then countX else countZ)

	-- The square nearest the player, then on in until it is far enough off for
	-- the whole line to be seen (awayFor) -- or the grid ends
	local away = awayFor(length)
	local x, z = PlacementGrid.toCell(frame, size, nearest, 1, 1)
	x, z = math.clamp(x, 0, countX - 1), math.clamp(z, 0, countZ - 1)
	for _ = 1, countX + countZ do
		local cframe = PlacementGrid.toWorld(frame, size, x, z, 1, 1)
		if not cframe or ((cframe.Position - from) * Vector3.new(1, 0, 1)).Magnitude >= away then
			break
		end
		if not PlacementGrid.toWorld(frame, size, x + dx, z + dz, 1, 1) then
			break
		end
		x += dx
		z += dz
	end

	-- The line with that square in its middle: its first, the first fence's,
	-- at its left end
	local back = math.floor((length - 1) / 2)
	x -= ax * back
	z -= az * back

	-- Along, and further in, till one has nothing in the way. Should none, the
	-- one with the most clear from its first on, cut short there: the fences
	-- going on in order, a square something stands on would be the end of them
	local filter = blockFilter(surface)
	local best, bestFree = nil, 0
	for deeper = 0, DEEPER do
		for slide = 0, SLIDE * 2 do
			-- 0, 1, -1, 2, -2, ...
			local along = if slide % 2 == 1 then (slide + 1) / 2 else -slide / 2
			local cells =
				lineFrom(frame, size, x + ax * along + dx * deeper, z + az * along + dz * deeper, ax, az, length)
			if cells then
				local free = freeFromStart(cells, filter)
				if free == #cells then
					return surface, frame, size, cells, ax, az
				end
				if not best or free > bestFree then
					best, bestFree = cells, free
				end
			end
		end
	end
	if best and bestFree > 0 then
		return surface, frame, size, table.move(best, 1, bestFree, 1, {}), ax, az
	end
	return if best then surface else nil, frame, size, best, ax, az
end

-- ── the blueprints ───────────────────────────────────────────────────

-- What a blueprint keeps nothing of: what draws, sounds, runs or is used
local function strippable(instance: Instance): boolean
	return instance:IsA("Decal")
		or instance:IsA("SurfaceAppearance")
		or instance:IsA("ParticleEmitter")
		or instance:IsA("Light")
		or instance:IsA("Sound")
		or instance:IsA("ProximityPrompt")
		or instance:IsA("ClickDetector")
		or instance:IsA("LuaSourceContainer")
		or instance:IsA("Beam")
		or instance:IsA("Trail")
		or instance:IsA("Fire")
		or instance:IsA("Smoke")
		or instance:IsA("Sparkles")
		or instance:IsA("LayerCollector")
		or instance:IsA("Highlight")
end

-- What is in hand to copy: the fence carried, at its level -- or the
-- default's first
local function templateNow(): Model?
	local name = LocalPlayer:GetAttribute(DEFENCE_ATTRIBUTE)
	local level = LocalPlayer:GetAttribute(LEVEL_ATTRIBUTE)
	local template = nil
	if type(name) == "string" then
		template = PlacedDefenceController:GetTemplate(name, if type(level) == "number" then level else 1)
	end
	return template or PlacedDefenceController:GetTemplate(DEFAULT_DEFENCE, 1)
end

-- A plain panel, for when there is no fence to copy
local function fallbackTemplate(): Model
	local model = Instance.new("Model")
	model.Name = DEFAULT_DEFENCE
	local panel = Instance.new("Part")
	panel.Name = "Panel"
	panel.Size = FALLBACK_SIZE
	panel.Parent = model
	model.PrimaryPart = panel
	return model
end

--[=[
	The blueprint of `template`, standing nowhere yet: its parts gold and
	shimmering, nothing else of it, and no tag on any of it -- nothing that
	hits, finds, aims at or picks it up, and no stand to be taken for -- with
	what standing it on a square takes, measured as placing the real one
	measures it (placementPreview, PlacedDefenceController's alignToPart):
	the box the grid stands it in, how the model sits on its box, its own
	turn (modelYawCorrection), and its footprint and which way that is long,
	unturned on the grid.
]=]
local function blueprintOf(template: Model)
	local model = template:Clone()
	local doomed = {}
	for _, instance in model:GetDescendants() do
		for _, tag in instance:GetTags() do
			instance:RemoveTag(tag)
		end
		if instance:IsA("BasePart") then
			instance.Anchored = true
			instance.CanCollide = false
			instance.CanQuery = false
			instance.CanTouch = false
			instance.CastShadow = false
			-- One meant not to be seen -- a hitbox -- stays unseen
			if instance.Transparency < 0.95 then
				instance.Material = Enum.Material.ForceField
				instance.Color = GOLD
				instance.Transparency = 0
				-- Its own picture off, so the shimmer is the whole of it
				if instance:IsA("MeshPart") then
					pcall(function()
						instance.TextureID = ""
					end)
				end
			end
		elseif strippable(instance) then
			table.insert(doomed, instance)
		end
	end
	for _, tag in model:GetTags() do
		model:RemoveTag(tag)
	end
	for _, instance in doomed do
		instance:Destroy()
	end

	local boxCFrame, boxSize = model:GetBoundingBox()
	local correction = modelYawCorrection(model)
	local _, yaw = correction:ToEulerAnglesYXZ()
	local cos, sin = math.abs(math.cos(yaw)), math.abs(math.sin(yaw))
	local acrossX = cos * boxSize.X + sin * boxSize.Z
	local acrossZ = sin * boxSize.X + cos * boxSize.Z

	return {
		model = model,
		size = PlacementGrid.occupiedSize(template.Name, boxSize.Y),
		correction = correction,
		boxRelative = model:GetPivot():Inverse() * boxCFrame,
		footprint = Vector2.new(acrossX, acrossZ),
		longX = acrossX >= acrossZ,
	}
end

-- A square of the line, its blueprint standing on it -- `cell` one of the
-- picked: { x, z, cframe } -- turned `turns` on the grid
local function newSquare(blueprint, cell, turns: number)
	local holder = Instance.new("Model")
	holder.Name = "Blueprint"

	-- The fence, as the real one will stand
	local volume = PlacementGrid.volumeCFrame(cell.cframe, turns, blueprint.size)
	local model = blueprint.model:Clone()
	model:PivotTo(volume * blueprint.correction * blueprint.boxRelative:Inverse())
	model.Parent = holder

	-- Its box, for where it is on the screen
	local boxCFrame, boxSize = model:GetBoundingBox()
	local corners = {}
	for _, x in { -0.5, 0.5 } do
		for _, y in { -0.5, 0.5 } do
			for _, z in { -0.5, 0.5 } do
				table.insert(corners, boxCFrame * (boxSize * Vector3.new(x, y, z)))
			end
		end
	end

	-- The glow under it
	local glow = makePart("Glow", Vector3.new(CELL - INSET * 2, THICK, CELL - INSET * 2))
	glow.CFrame = cell.cframe * CFrame.new(0, LIFT + THICK / 2, 0)
	glow.Transparency = GLOW_FAINT
	glow.Parent = holder

	-- The light scanning up through it: its footprint, unturned in the
	-- volume's own turned frame, a little wider
	local height = blueprint.size.Y
	local scan =
		makePart("Scan", Vector3.new(blueprint.footprint.X + SCAN_MARGIN, THICK, blueprint.footprint.Y + SCAN_MARGIN))
	scan.CFrame = volume * CFrame.new(0, -height / 2 + LIFT + THICK, 0)
	scan.Transparency = SCAN_TRANSPARENCY
	scan.Parent = holder

	local tweens = {
		TweenService:Create(glow, GLOW_INFO, { Transparency = GLOW_STRONG }),
		TweenService:Create(scan, SCAN_INFO, { CFrame = volume * CFrame.new(0, height / 2, 0), Transparency = 1 }),
	}
	for _, tween in tweens do
		tween:Play()
	end

	return {
		cell = { x = cell.x, z = cell.z, taken = false },
		cframe = cell.cframe,
		centre = cell.cframe.Position,
		mid = volume.Position,
		top = (volume * CFrame.new(0, height / 2, 0)).Position,
		corners = corners,
		holder = holder,
		tweens = tweens,
		visible = false,
	}
end

local function setVisible(square, visible: boolean)
	if square.visible == visible then
		return
	end
	square.visible = visible
	square.holder.Parent = if visible then getFolder() else nil
end

-- Whether `kind` shows the `index`th square: the first, for One; every one
-- still free, for Line
local function wanted(kind: string?, square, index: number): boolean
	return not square.cell.taken and (kind == "Line" or index == 1)
end

-- The pillar of light: two beams from foot to head, the soft one round the
-- core, standing on whatever square it is put on
local function getPillar(): Part
	if pillar then
		return pillar
	end
	local part = makePart("Pillar", Vector3.new(0.2, 0.2, 0.2))
	part.Transparency = 1
	local foot = Instance.new("Attachment")
	foot.Position = Vector3.new(0, LIFT, 0)
	foot.Parent = part
	local head = Instance.new("Attachment")
	head.Position = Vector3.new(0, PILLAR_HEIGHT, 0)
	head.Parent = part
	for _, look in { { PILLAR_WIDTH, PILLAR_TRANSPARENCY }, { CORE_WIDTH, CORE_TRANSPARENCY } } do
		local beam = Instance.new("Beam")
		beam.Attachment0 = foot
		beam.Attachment1 = head
		beam.Width0, beam.Width1 = look[1][1], look[1][2]
		beam.Color = ColorSequence.new(GOLD)
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.FaceCamera = true
		beam.Segments = 1
		beam.Parent = part
		table.insert(pillarBeams, { beam = beam, foot = look[2] })
	end
	pillar = part
	pillarFade = -1
	return part
end

-- The pillar at `strength` (0 to 1) of itself, in PILLAR_STEPS steps: its
-- beams drawn again only when the step changes
local function setPillarFade(strength: number)
	local stepped = math.round(strength * PILLAR_STEPS) / PILLAR_STEPS
	if stepped == pillarFade then
		return
	end
	pillarFade = stepped
	for _, entry in pillarBeams do
		local foot = 1 - (1 - entry.foot) * stepped
		entry.beam.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, foot),
			NumberSequenceKeypoint.new(0.55, (foot + 1) / 2),
			NumberSequenceKeypoint.new(1, 1),
		})
	end
end

-- The sparks a fence landing throws up: gold, out of the ground and falling
local function getSparks(): ParticleEmitter
	if sparkEmitter then
		return sparkEmitter
	end
	local part = makePart("Sparks", Vector3.new(0.2, 0.2, 0.2))
	part.Transparency = 1
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = SPARK_TEXTURE
	emitter.Color = ColorSequence.new(Color3.fromRGB(255, 244, 196), GOLD)
	emitter.LightEmission = 1
	emitter.LightInfluence = 0
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.1),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.7, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = NumberRange.new(0.5, 0.95)
	emitter.Speed = NumberRange.new(10, 20)
	emitter.SpreadAngle = Vector2.new(60, 60)
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Acceleration = Vector3.new(0, -36, 0)
	emitter.Drag = 1.5
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-200, 200)
	emitter.Rate = 0
	emitter.Parent = part
	sparkPart = part
	sparkEmitter = emitter
	return emitter
end

-- ── a fence landing ──────────────────────────────────────────────────

-- The `index`th square of `current` built on by the player: sparks, words
-- over it and a chime -- WALL BUILT! and a fanfare for the last of a line
local function landed(current, index: number)
	if spot ~= current then
		return
	end
	local square = current.squares[index]

	local emitter = getSparks()
	local part = sparkPart :: Part
	part.CFrame = CFrame.new(square.centre + current.frame.UpVector * SPARK_LIFT)
	part.Parent = getFolder()
	emitter:Emit(SPARKS)

	local filled = 0
	for _, other in current.squares do
		if other.cell.taken then
			filled += 1
		end
	end
	local total = #current.squares
	local done = total > 1 and filled >= total
	local text = if done then "WALL BUILT!" elseif filled <= 1 then "NICE!" else ("%d/%d"):format(filled, total)
	local camera = workspace.CurrentCamera
	if camera then
		local point = camera:WorldToViewportPoint(square.top)
		if point.Z > 0 then
			tutorialBuildAim.pop(text, Vector2.new(point.X, point.Y), done)
		end
	end
	InstantSound.play(if done then DONE_SOUND else LAND_SOUND)
end

-- A defence placed: the square it stands on, if any, taken -- and, the
-- player's own, landed on (LAND_DELAY on), unless `quiet`
local function onPlaced(part: Instance, quiet: boolean?)
	local current = spot
	if not current or not part:IsA("BasePart") then
		return
	end
	local point = current.frame:PointToObjectSpace(part.Position)
	local top = current.size.Y / 2
	if point.Y < top or point.Y - top > ON_SQUARE_HEIGHT then
		return
	end
	for index, square in current.squares do
		if
			not square.cell.taken
			and math.abs(point.X - square.localX) < ON_SQUARE
			and math.abs(point.Z - square.localZ) < ON_SQUARE
		then
			square.cell.taken = true
			square.takenBy = part
			setVisible(square, false)
			if not quiet and part:GetAttribute("Owner") == LocalPlayer.UserId then
				task.delay(LAND_DELAY, landed, current, index)
			end
			return
		end
	end
end

-- A defence gone off the grid -- lifted, sold, broken: the square it stood on
-- free again, as the server has it (TutorialService's next square)
local function onUnplaced(part: Instance)
	local current = spot
	if not current then
		return
	end
	for _, square in current.squares do
		if square.takenBy == part then
			square.takenBy = nil
			square.cell.taken = false
			return
		end
	end
end

-- Picked, if they are not yet -- again, should their surface be gone
local function ensure(from: Vector3?): boolean
	if spot and not spot.surface:IsDescendantOf(workspace) then
		tutorialBuildSpot.reset()
	end
	if spot or not from then
		return spot ~= nil
	end

	local surface, frame, size, cells, ax = pickMapped()
	if not cells then
		surface, frame, size, cells, ax = pickInFront(from)
	end
	if not cells or #cells == 0 then
		return false
	end

	local template = templateNow()
	local blueprint = blueprintOf(template or fallbackTemplate())
	-- Stood long along the line, so the line is a wall
	local alongX = ax ~= 0
	local turns = if alongX == blueprint.longX then 0 else 1

	spot = { surface = surface, frame = frame, size = size, turns = turns, blueprint = blueprint, squares = {} }
	for _, cell in cells do
		local square = newSquare(blueprint, cell, turns)
		local point = frame:PointToObjectSpace(cell.cframe.Position)
		square.localX, square.localZ = point.X, point.Z
		table.insert(spot.squares, square)
	end

	-- Any already built on, taken; and every one built on from here on
	for _, part in CollectionService:GetTagged(PLACED_TAG) do
		onPlaced(part, true)
	end
	placedConnection = CollectionService:GetInstanceAddedSignal(PLACED_TAG):Connect(onPlaced)
	unplacedConnection = CollectionService:GetInstanceRemovedSignal(PLACED_TAG):Connect(onUnplaced)
	InstantSound.preload({ LOCK_SOUND, LAND_SOUND, DONE_SOUND })

	-- The server told, so it holds the fences to them as well
	local flat = {}
	for _, square in spot.squares do
		table.insert(flat, square.cell.x)
		table.insert(flat, square.cell.z)
	end
	buildLine:Fire(surface, flat)
	return true
end

-- The aim drawn onto the squares `mode` shows, and kept to them, in order
-- (see the assist)
local function setAssist()
	local current = spot
	local cells = {}
	for index, square in current.squares do
		if mode == "Line" or index == 1 then
			table.insert(cells, square.cell)
		end
	end
	placementPreview.setAssist({
		surface = current.surface,
		cells = cells,
		turns = current.turns,
		reach = ASSIST_REACH,
		height = current.blueprint.size.Y / 2,
		strict = true,
		refusal = REFUSALS[mode] or REFUSALS.One,
	})
end

-- ── the guide ────────────────────────────────────────────────────────

-- A touch screen with no mouse: no aim to bring onto a square -- a finger on
-- it is what places there (placementPreview)
local function touchOnly(): boolean
	return UserInputService.TouchEnabled and not UserInputService.MouseEnabled
end

-- Where the aim is on the screen, as the dot shows it (DotController): on the
-- mouse in third person, else in the middle -- or on the steadied aim
local function aimPoint(camera: Camera): Vector2
	if isThirdPerson() and UserInputService.MouseEnabled then
		return UserInputService:GetMouseLocation()
	end
	return stableAim.screenPoint(camera) or camera.ViewportSize / 2
end

-- The box round a square's blueprint on the screen, or nil for one not on it
local function screenRect(camera: Camera, square): (Vector2?, Vector2?)
	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	for _, corner in square.corners do
		local point = camera:WorldToViewportPoint(corner)
		if point.Z <= 0 then
			return nil, nil
		end
		minX, maxX = math.min(minX, point.X), math.max(maxX, point.X)
		minY, maxY = math.min(minY, point.Y), math.max(maxY, point.Y)
	end
	local view = camera.ViewportSize
	if maxX < 0 or maxY < 0 or minX > view.X or minY > view.Y then
		return nil, nil
	end
	return Vector2.new(minX, minY), Vector2.new(maxX, maxY)
end

local function screenPoint(camera: Camera, world: Vector3): Vector2?
	local point = camera:WorldToViewportPoint(world)
	if point.Z <= 0 then
		return nil
	end
	return Vector2.new(point.X, point.Y)
end

-- The squares either side of the `index`th that a drag from it can still go
-- over -- shown, and none on its way down: the first and the last of them
local function runOf(current, index: number, pending): (number, number)
	local squares = current.squares
	local first, last = index, index
	while squares[first - 1] and wanted(mode, squares[first - 1], first - 1) and not pending[first - 1] do
		first -= 1
	end
	while squares[last + 1] and wanted(mode, squares[last + 1], last + 1) and not pending[last + 1] do
		last += 1
	end
	return first, last
end

local function hideGuide()
	tutorialBuildAim.hide()
	wasLocked = false
	if gestureMine then
		gestureMine = false
		tutorialGesture.hide()
	end
end

--[=[
	Where on the screen the line runs to, from the `from`th square toward the
	`to`th: the furthest of them along it in front of the camera -- on the
	screen, or off its edge, the way to go -- as the end of a long line can be
	behind it. Nil with none but the first.
]=]
local function lineEnd(camera: Camera, current, from: number, to: number): Vector2?
	local way = if to >= from then 1 else -1
	for index = to, from + way, -way do
		local point = screenPoint(camera, current.squares[index].mid)
		if point then
			return point
		end
	end
	return nil
end

-- The guide round `on`'s blueprint for a frame: locked on or not, dots from
-- the aim while not, chevrons along the line from the `lineFrom`th square
-- toward the `lineTo`th, the gesture `gesture` under it
local function guide(
	camera: Camera,
	on,
	isLocked: boolean,
	blocked: boolean,
	gesture: string,
	lineFrom: number?,
	lineTo: number?
)
	local min, max = screenRect(camera, on)
	if not min then
		hideGuide()
		return
	end
	local fromPoint, toPoint = nil, nil
	if lineFrom and lineTo then
		fromPoint = screenPoint(camera, spot.squares[lineFrom].mid)
		toPoint = fromPoint and lineEnd(camera, spot, lineFrom, lineTo)
		if not toPoint then
			fromPoint = nil
		end
	end
	-- Dots from the aim while it is off -- none on a touch screen, which has
	-- no aim to bring over (touchOnly)
	local aim = if isLocked or touchOnly() then nil else aimPoint(camera)
	tutorialBuildAim.draw(min, max, isLocked, blocked, aim, fromPoint, toPoint)

	if isLocked and not wasLocked then
		InstantSound.play(LOCK_SOUND, { gap = LOCK_GAP })
	end
	wasLocked = isLocked

	-- The gesture under it -- or over it, with no room below -- kept on the
	-- screen
	tutorialGesture.show(gesture)
	gestureMine = true
	local k = tutorialBuildAim.scale()
	local size = tutorialGesture.SIZE * k
	local view = camera.ViewportSize
	local edge = EDGE_GAP * k
	local x =
		math.clamp((min.X + max.X) / 2, size.X / 2 + edge, math.max(size.X / 2 + edge, view.X - size.X / 2 - edge))
	local below = max.Y + GESTURE_GAP * k
	if below + size.Y <= view.Y - edge then
		tutorialGesture.at(Vector2.new(x, below), false)
	else
		tutorialGesture.at(Vector2.new(x, min.Y - GESTURE_GAP * k), true)
	end
end

--[=[
	A drag along the line let go of: once what it laid is on its way
	(RESUME_DELAY), KEEP GOING popping up over the next square to build --
	should one be left, the wall have begun (something past the first
	fence's square laid), and no drag be under way again by then.
]=]
local function resumeLater()
	resumeToken += 1
	local token, current = resumeToken, spot
	task.delay(RESUME_DELAY, function()
		if token ~= resumeToken or spot ~= current or mode ~= "Line" then
			return
		end
		local state = placementPreview.assistState()
		if state.from then
			return
		end
		for index, square in current.squares do
			if wanted(mode, square, index) and not state.pending[index] then
				local camera = workspace.CurrentCamera
				local point = index > 2 and camera and screenPoint(camera, square.top)
				if point then
					tutorialBuildAim.pop(RESUME_WORDS, point, false)
				end
				return
			end
		end
	end)
end

-- ── every frame ──────────────────────────────────────────────────────

local function step()
	local current = spot
	if not current or not mode then
		return
	end
	local state = placementPreview.assistState()
	local pending = state.pending
	local carrying = LocalPlayer:GetAttribute(DEFENCE_ATTRIBUTE) ~= nil
	local dragFrom, dragTo = state.from, state.to
	local low, high = nil, nil
	if dragFrom and dragTo then
		low, high = math.min(dragFrom, dragTo), math.max(dragFrom, dragTo)
	end

	-- A drag along them let go of: KEEP GOING, should it have stopped short
	local dragging = dragFrom ~= nil
	if wasDragging and not dragging and mode == "Line" then
		resumeLater()
	end
	wasDragging = dragging

	-- The blueprints: out on every square shown, but where the fence being
	-- placed stands -- aimed there, or dragged over it -- or one is on its
	-- way down; the next to build, the first of them not on its way
	local squares = current.squares
	local active = nil
	for index, square in squares do
		local shown = wanted(mode, square, index) and not pending[index]
		local covered = state.aimed == index or (low ~= nil and index >= low and index <= high)
		setVisible(square, shown and not covered)
		if shown and not active then
			active = index
		end
	end

	-- The pillar over the next -- seen from afar only, faded in with the
	-- camera's distance from it
	local camera = workspace.CurrentCamera
	local upNext = if active then squares[active] else nil
	local strength = 0
	if upNext and camera then
		local away = (camera.CFrame.Position - upNext.centre).Magnitude
		strength = math.clamp((away - PILLAR_NEAR) / (PILLAR_FAR - PILLAR_NEAR), 0, 1)
	end
	local beam = getPillar()
	setPillarFade(strength)
	local parent = if upNext and pillarFade > 0 then getFolder() else nil
	if upNext and pillarAt ~= upNext then
		beam.CFrame = upNext.cframe
	end
	pillarAt = upNext
	if beam.Parent ~= parent then
		beam.Parent = parent
	end

	if not guideOn or not carrying or not camera or not (active or low) then
		hideGuide()
		return
	end

	if dragFrom and dragTo and squares[dragTo] then
		-- Dragging along them: on how far it has got, chevrons on to the end
		-- of the run, LET GO once there -- or, with only the one to go down,
		-- a click still being made
		local first, last = runOf(current, dragFrom, pending)
		local goal = if dragTo >= dragFrom then last else first
		local reached = squares[dragTo]
		if first == last then
			guide(camera, reached, true, false, "Click", nil, nil)
		elseif dragTo == goal then
			guide(camera, reached, true, false, "Release", nil, nil)
		else
			guide(camera, reached, true, false, "Drag", dragTo, goal)
		end
	elseif state.aimed and squares[state.aimed] then
		-- Locked on: CLICK -- or, more of the line to go along from here,
		-- HOLD & DRAG, chevrons along it
		local on = squares[state.aimed]
		local first, last = runOf(current, state.aimed, pending)
		local blocked = state.blocked == true
		if mode == "Line" and last > state.aimed then
			guide(camera, on, true, blocked, "Drag", state.aimed, last)
		elseif mode == "Line" and first < state.aimed then
			guide(camera, on, true, blocked, "Drag", state.aimed, first)
		else
			guide(camera, on, true, blocked, "Click", nil, nil)
		end
	elseif active then
		-- Off it: AIM HERE -- or, the wall begun and left off, KEEP GOING
		-- from the next
		local resuming = mode == "Line" and active > 2
		if resuming or not touchOnly() then
			guide(camera, squares[active], false, false, if resuming then "Resume" else "Aim", nil, nil)
		else
			-- A touch screen: no aim to bring onto it (touchOnly), so what to
			-- do on it straight away -- TAP, or HOLD & DRAG along the rest,
			-- chevrons along it
			local first, last = runOf(current, active, pending)
			if mode == "Line" and last > active then
				guide(camera, squares[active], false, false, "Drag", active, last)
			elseif mode == "Line" and first < active then
				guide(camera, squares[active], false, false, "Drag", active, first)
			else
				guide(camera, squares[active], false, false, "Click", nil, nil)
			end
		end
	else
		hideGuide()
	end
end

-- ── the rest ─────────────────────────────────────────────────────────

function tutorialBuildSpot.show(kind: string, from: Vector3?, withGuide: boolean?)
	if not ensure(from) then
		tutorialBuildSpot.hide()
		return
	end
	if kind ~= mode then
		mode = kind
		setAssist()
	end
	guideOn = withGuide == true
	if not connection then
		connection = RunService.RenderStepped:Connect(step)
	end
end

function tutorialBuildSpot.hide()
	if connection then
		connection:Disconnect()
		connection = nil
	end
	if mode then
		mode = nil
		placementPreview.setAssist(nil)
	end
	guideOn = false
	if spot then
		for _, square in spot.squares do
			setVisible(square, false)
		end
	end
	if pillar and pillar.Parent then
		pillar.Parent = nil
	end
	pillarAt = nil
	wasDragging = false
	hideGuide()
end

function tutorialBuildSpot.isUp(): boolean
	return mode ~= nil and LocalPlayer:GetAttribute(DEFENCE_ATTRIBUTE) ~= nil
end

function tutorialBuildSpot.target(kind: string, from: Vector3?)
	if not ensure(from) then
		return nil
	end
	local squares = spot.squares
	local pending = placementPreview.assistState().pending
	local goal = nil
	for index, square in squares do
		if wanted(kind, square, index) and not pending[index] then
			goal = square
			break
		end
	end
	goal = goal or squares[if kind == "Line" then #squares else 1]
	return { surface = spot.surface, centre = goal.centre, top = goal.top }
end

function tutorialBuildSpot.reset()
	tutorialBuildSpot.hide()
	if unplacedConnection then
		unplacedConnection:Disconnect()
		unplacedConnection = nil
	end
	if placedConnection then
		placedConnection:Disconnect()
		placedConnection = nil
	end
	if spot then
		for _, square in spot.squares do
			for _, tween in square.tweens do
				tween:Cancel()
			end
			square.holder:Destroy()
		end
		spot.blueprint.model:Destroy()
		spot = nil
	end
end

return tutorialBuildSpot
