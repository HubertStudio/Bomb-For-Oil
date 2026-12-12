--!nonstrict

--[=[
	The lobby guide's path (GuideController): the tutorial's own -- the tutorial
	branch's TutorialController, its path without the mine -- glowing gold
	arrowheads along the way from the player to a place, flowing towards it,
	with a bigger one bobbing over it, pointing down at it.

	  guidePath.start()          made once: the arrows, and the work every frame
	  guidePath.set(target?)     where the path goes: target(from) gives the
	                             place, looked up again every UPDATE_INTERVAL --
	                             { centre, marker?, foot }: where it is (the path
	                             ends there), where the bobbing arrow goes over it,
	                             and where walking there ends -- or nil, nowhere
	                             for now. nil for target puts the path away.
	  guidePath.ground(position) the ground under `position`, for a target to be
	                             put on (nil for none near under it)

	THE WAY runs from the player to the place.

	  Straight, whenever that can be seen from the player's eyes: one ray,
	  which goes through anything see-through.

	  Around, only when it cannot be seen -- and not just for a moment, walking
	  past a post (OUT_OF_SIGHT): PathfindingService's way there on foot, asked
	  for its corners and nothing else, lifted to the height the path runs at,
	  and pulled tight, from each corner straight on to the furthest one in
	  sight and to the place as soon as it is. Never more often than
	  PLAN_COOLDOWN, and on a thread of its own. The corners are rounded off as
	  it is drawn.

	  Kept up as the player goes: a corner dropped as soon as the one after it
	  is in sight, and straight to the place as soon as that is. Only found
	  again once the corner ahead is lost from sight, or the place has moved.

	THE LOOK: the arrows are a fixed set, made once and moved together every
	frame (BulkMoveTo), each turned to the camera as far as it can be while it
	points the way, and measured back from the place, so they stay where they
	are as the player walks. Near the place, only the bobbing arrow over it.
	With none of the path on screen for a moment, the compass comes up instead
	(guideCompass), pointing the way.
]=]

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local guideCompass = shared("guideCompass")

local LocalPlayer = Players.LocalPlayer

-- ── the look ─────────────────────────────────────────────────────────

-- Glowing arrowheads along the way, pointing on towards the place, this far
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
-- Studs a second they flow towards the place
local PATH_FLOW_SPEED = 6
-- Where the path starts, from the middle of the character, and how far along
-- its first arrow is; and how far short of the place its last
local START_DROP = Vector3.new(0, -0.5, 0)
-- Where the eyes are from the middle of the character, should it have no Head
local EYE_RISE = Vector3.new(0, 1.5, 0)
local START_AHEAD = 2.5
local END_SHORT = 2
-- With none of the path on screen for this long, the compass comes up,
-- pointing at where the path is this far along from the player. On screen is
-- this share of the short side inside its edges.
local COMPASS_AFTER = 0.35
local COMPASS_AHEAD = 6
local SCREEN_INSET = 0.05
-- Shorter than this, only the arrow over the place shows
local NEAR = 5
-- Where an arrow waits while it is not needed: far over the map
local HIDDEN = CFrame.new(0, 10000, 0)

-- Over the place, a bigger arrowhead pointing down at it, bobbing this far
-- this often
local MARKER_LENGTH = 1.4
local MARKER_WIDTH = 1.8
local MARKER_THICKNESS = 0.1
local MARKER_BOB = 0.5
local MARKER_BOB_SPEED = 1.2

-- ── the way ──────────────────────────────────────────────────────────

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
-- A place that has moved this far since its way was found is found again
local GOAL_MOVE = 5
-- Corners are rounded off to at most this radius, and at most this share of
-- either side of them, a point every this much of the turn
local ROUND_RADIUS = 3
local ROUND_SHARE = 0.45
local ROUND_STEP = math.rad(15)
-- Every how many seconds the place is looked up and the way kept up
local UPDATE_INTERVAL = 0.15
-- Where the ground is looked for: down this far under the point looked from
local MAX_DROP = 6

-- What hides one thing from another: whatever is solid and not see-through
local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Exclude
sightParams.RespectCanCollide = true

-- What is stood on
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.RespectCanCollide = true

local guidePath = {}

local state = {
	-- What gives the place (guidePath.set), and the place as last looked up:
	-- { centre, marker, foot }, nil for none
	source = nil,
	target = nil,
	-- The corners the path goes round on its way, at the height it runs at;
	-- none when the place is in sight
	corners = {},
	-- How many looks in a row the place has been out of sight
	outOfSight = 0,
	-- Where the place was when the corners were found
	routedTo = nil,
	-- A way being found on its thread, and when the last one was asked for
	planning = false,
	plannedAt = -math.huge,
	-- Bumped whenever the path is sent somewhere else, so a way found for
	-- where it went before is dropped
	token = 0,
	-- How far the arrows have flowed, in studs
	flow = 0,
	-- Seconds none of the path has been on screen for (the compass)
	unseenFor = 0,

	folder = nil,
	-- Every arrow there is, { left, right } halves each
	arrows = {},
	-- The arrows out on the path, and which frame each was last out in
	shownSlots = {},
	spareSlots = {},
	shownIn = {},
	frame = 0,
	-- Worked in every frame, cleared rather than made again: the path's points,
	-- how far along it each is, and what BulkMoveTo is handed
	points = {},
	along = {},
	moveParts = {},
	moveCFrames = {},
	-- What the casts leave out, filled again every update
	exclude = {},
	-- The arrowhead over the place, { left, right } halves
	marker = nil,
	agent = nil,
}

-- The ground under `position`, looked for from `up` studs over it; nil for
-- none within MAX_DROP under it
local function groundUnder(position: Vector3, up: number): Vector3?
	local hit = workspace:Raycast(position + Vector3.new(0, up, 0), Vector3.new(0, -(up + MAX_DROP), 0), groundParams)
	return hit and hit.Position
end

function guidePath.ground(position: Vector3): Vector3?
	return groundUnder(position, 4)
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

-- Whether the place can be seen from `from`: where it is, or the arrow over it
local function seesTarget(from: Vector3, target): boolean
	return sees(from, target.centre) or (target.marker ~= nil and sees(from, target.marker))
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

-- What the casts leave out: the path itself and everyone's characters
local function refreshFilters(root: BasePart)
	local exclude = state.exclude
	table.clear(exclude)
	table.insert(exclude, state.folder)
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(exclude, player.Character)
		end
	end
	groundParams.FilterDescendantsInstances = exclude
	sightParams.FilterDescendantsInstances = exclude
	groundParams.CollisionGroup = root.CollisionGroup
	sightParams.CollisionGroup = root.CollisionGroup
end

local function liveRoot(): BasePart?
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (root and humanoid) or humanoid.Health <= 0 then
		return nil
	end
	return root
end

-- ── the way ──────────────────────────────────────────────────────────

--[=[
	The corners of a way around to the place from the ground at `ground`:
	PathfindingService's, lifted by `lift` to the height the path runs at,
	pulled tight. None when there is no way to be found -- straight it is,
	then. Yields; nil when the path was sent elsewhere meanwhile.
]=]
local function route(ground: Vector3, lift: Vector3, target, token: number): { Vector3 }?
	local agent = state.agent
	local ok = pcall(agent.ComputeAsync, agent, ground, target.foot)
	if token ~= state.token then
		return nil
	end
	if not ok or agent.Status ~= Enum.PathStatus.Success then
		-- Not asked again for a while: it will not have changed its mind
		state.plannedAt = os.clock() + PLAN_FAILED_WAIT
		return {}
	end

	local points = { ground + lift }
	for _, waypoint in agent:GetWaypoints() do
		local point = waypoint.Position + lift
		if (point - points[#points]).Magnitude > 0.5 then
			table.insert(points, point)
		end
	end

	-- Pulled tight: from each corner, straight to the place once it is in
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
			if token ~= state.token then
				return nil
			end
		end
	end
	return corners
end

-- A way around found, on a thread of its own: never more often than
-- PLAN_COOLDOWN, and not from mid-air
local function plan(root: BasePart, start: Vector3, target)
	if state.planning or os.clock() - state.plannedAt < PLAN_COOLDOWN then
		return
	end
	local ground = groundUnder(root.Position, 0)
	if not ground then
		return
	end
	state.planning = true
	state.plannedAt = os.clock()

	local token = state.token
	local centre = target.centre
	task.spawn(function()
		local corners = route(ground, start - ground, target, token)
		state.planning = false
		-- Dropped if the path was sent elsewhere, or the place came into sight
		-- meanwhile
		if corners and token == state.token and state.outOfSight > 0 then
			state.corners = corners
			state.routedTo = centre
		end
	end)
end

-- The place looked up again, and the way kept up with the player and it
local function update()
	local root = liveRoot()
	if not state.source or not root then
		state.target = nil
		return
	end

	refreshFilters(root)
	local target = state.source(root.Position)
	state.target = target
	if not target then
		return
	end

	local start = root.Position + START_DROP
	-- Seen as the player sees it, from their eyes -- not from where the path
	-- starts, down at the waist, where every ledge on the way hides things
	local head = root.Parent and root.Parent:FindFirstChild("Head")
	local eye = if head and head:IsA("BasePart") then head.Position else root.Position + EYE_RISE

	-- In sight: straight there
	if seesTarget(eye, target) then
		table.clear(state.corners)
		state.outOfSight = 0
		return
	end
	state.outOfSight += 1

	local corners = state.corners
	if #corners == 0 then
		if state.outOfSight >= OUT_OF_SIGHT then
			plan(root, start, target)
		end
		return
	end

	-- A corner left out as soon as the one after it is in sight
	if #corners >= 2 and sees(eye, corners[2]) then
		table.remove(corners, 1)
	end

	-- The corner ahead lost from sight -- the player went another way -- or
	-- the place moved off: a way around found again
	if not sees(eye, corners[1]) or (target.centre - state.routedTo).Magnitude > GOAL_MOVE then
		plan(root, start, target)
	end
end

-- ── the drawing ──────────────────────────────────────────────────────

--[=[
	Where the two halves of an arrowhead go: a triangle at `at`, its tip
	along `forward` (a unit) and its back `width` across, turned as far
	towards `eye` as it can be while it points along `forward` -- full on from
	the side, and from behind, following it, a ^ leading on ahead.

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

-- The compass away, and its wait started over
local function hideCompass()
	state.unseenFor = 0
	guideCompass.hide()
end

-- Every arrow back out of sight
local function hideArrows()
	local shown = state.shownSlots
	if #shown == 0 then
		return
	end
	local parts, cframes = state.moveParts, state.moveCFrames
	table.clear(parts)
	table.clear(cframes)
	for _, slot in shown do
		local arrow = state.arrows[slot]
		table.insert(parts, arrow.left)
		table.insert(cframes, HIDDEN)
		table.insert(parts, arrow.right)
		table.insert(cframes, HIDDEN)
	end
	workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	table.clear(shown)
end

local function showMarker(shown: boolean)
	local parent = if shown then state.folder else nil
	if state.marker.left.Parent ~= parent then
		state.marker.left.Parent = parent
		state.marker.right.Parent = parent
	end
end

local function render(dt: number)
	local target = state.target
	local root = liveRoot()
	if not state.source or not target or not root then
		showMarker(false)
		hideArrows()
		hideCompass()
		return
	end

	local centre, marker = target.centre, target.marker
	local camera = workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else root.Position
	-- Whether any of the path is on screen this frame: the arrow over the
	-- place, or one of the arrows along the way (the compass otherwise)
	local seen = camera == nil

	-- The arrowhead over the place, pointing down at it, bobbing
	if marker then
		local bob = MARKER_BOB * math.sin(os.clock() * MARKER_BOB_SPEED * math.pi * 2)
		local at = marker + Vector3.new(0, bob, 0)
		local left, right = arrowhead(at, -Vector3.yAxis, eye, MARKER_WIDTH)
		state.marker.left.CFrame = left
		state.marker.right.CFrame = right
		showMarker(true)
		seen = seen or onScreen(camera, at)
	else
		showMarker(false)
		seen = seen or onScreen(camera, centre)
	end

	-- From the player round the corners, rounded off, to the place
	local start = root.Position + START_DROP
	local corners = state.corners
	local points = state.points
	table.clear(points)
	table.insert(points, start)
	for index, corner in corners do
		addRounded(points, if index == 1 then start else corners[index - 1], corner, corners[index + 1] or centre)
	end
	table.insert(points, centre)

	local along = state.along
	table.clear(along)
	table.insert(along, 0)
	local count = #points
	for index = 2, count do
		table.insert(along, along[index - 1] + (points[index] - points[index - 1]).Magnitude)
	end
	local total = along[count]
	-- Near enough: nothing more to draw than the arrow over it
	if total < NEAR then
		hideArrows()
		hideCompass()
		return
	end

	state.flow += dt * PATH_FLOW_SPEED
	local flow = state.flow
	-- The j-th arrow is j * ARROW_SPACING - flow short of the end: measured
	-- back from the place, so it stays put as the player walks, and comes
	-- nearer the place as the flow goes on. Those from START_AHEAD in front of
	-- the player to END_SHORT before the end show, as many as there are
	-- arrows, the nearest the player first.
	local nearest = math.floor((total - START_AHEAD + flow) / ARROW_SPACING)
	local furthest = math.max(math.ceil((END_SHORT + flow) / ARROW_SPACING), nearest - POOL + 1)

	local frame = state.frame + 1
	state.frame = frame
	local parts, cframes = state.moveParts, state.moveCFrames
	table.clear(parts)
	table.clear(cframes)
	local shown = state.spareSlots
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
			seen = seen or onScreen(camera, position)
			local left, right = arrowhead(position, forward, eye, ARROW_WIDTH)
			local slot = j % POOL + 1
			local arrow = state.arrows[slot]
			state.shownIn[slot] = frame
			table.insert(shown, slot)
			table.insert(parts, arrow.left)
			table.insert(cframes, left)
			table.insert(parts, arrow.right)
			table.insert(cframes, right)
		end
	end

	-- Those out last frame and not now: back out of sight
	for _, slot in state.shownSlots do
		if state.shownIn[slot] ~= frame then
			local arrow = state.arrows[slot]
			table.insert(parts, arrow.left)
			table.insert(cframes, HIDDEN)
			table.insert(parts, arrow.right)
			table.insert(cframes, HIDDEN)
		end
	end
	state.spareSlots, state.shownSlots = state.shownSlots, shown

	if #parts > 0 then
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end

	-- None of it in view for a moment -- not a glance away -- and the compass
	-- points along it from the player, a little way on
	if seen then
		hideCompass()
		return
	end
	state.unseenFor += dt
	local heading = headingTo(camera, root.Position, pointAlong(points, along, math.min(COMPASS_AHEAD, total)))
	if heading and state.unseenFor >= COMPASS_AFTER then
		guideCompass.point(heading)
	elseif not heading then
		guideCompass.hide()
	end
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

function guidePath.set(target)
	if target == state.source then
		return
	end
	state.source = target
	-- Somewhere else, or nowhere: whatever way was being found is dropped as it
	-- comes in (its thread runs on to the end: one way at a time is found)
	state.token += 1
	state.target = nil
	table.clear(state.corners)
	state.outOfSight = 0
	state.plannedAt = -math.huge
	if target then
		update()
	end
end

function guidePath.start()
	if state.folder then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "GuidePath"
	folder.Parent = workspace
	state.folder = folder

	-- All the arrows there will ever be, made once
	for slot = 1, POOL do
		local arrow = {
			left = makeHalf("ArrowLeft", ARROW_LENGTH, ARROW_WIDTH, ARROW_THICKNESS),
			right = makeHalf("ArrowRight", ARROW_LENGTH, ARROW_WIDTH, ARROW_THICKNESS),
		}
		arrow.left.Parent = folder
		arrow.right.Parent = folder
		state.arrows[slot] = arrow
	end
	state.marker = {
		left = makeHalf("MarkerLeft", MARKER_LENGTH, MARKER_WIDTH, MARKER_THICKNESS),
		right = makeHalf("MarkerRight", MARKER_LENGTH, MARKER_WIDTH, MARKER_THICKNESS),
	}
	state.agent = PathfindingService:CreatePath(AGENT)

	RunService.RenderStepped:Connect(render)
	task.spawn(function()
		while true do
			task.wait(UPDATE_INTERVAL)
			if state.source then
				update()
			end
		end
	end)
end

return guidePath
