--!nonstrict

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local Net = shared("Net")
local notifyError = shared("notifyError")
local Trove = shared("Trove")
local PlacementGrid = shared("PlacementGrid")
local gridOverlay = shared("gridOverlay")
local defenceRangeRing = shared("defenceRangeRing")
local Observers = shared("Observers")
local defencePrice = shared("defencePrice")
local modelYawCorrection = shared("modelYawCorrection")
local playThrow = shared("playThrow")
local stableAim = shared("stableAim")
local InstantSound = shared("InstantSound")
local isOnThumbstick = shared("isOnThumbstick")
local UpgradePanel = shared("UpgradePanel")

local ns = Net.Client("Defence")
local placeDefence = ns:Rpc("PlaceDefence")

local LocalPlayer = Players.LocalPlayer

-- Set on the local player while a click is the hold on something to use
-- rather than the hands' own -- a totem in hand, the dot on it
-- (PromptHighlightController's PromptClick): no placing then
local PROMPT_CLICK_ATTRIBUTE = "PromptClick"

local PREVIEW_TRANSPARENCY = 0.5

local VALID_COLOR = Color3.fromRGB(80, 200, 100)
local INVALID_COLOR = Color3.fromRGB(200, 70, 70)

-- How far the aim ray reaches: past the placing range by more than the camera
-- is ever pulled back behind the character, so a cell at the very edge of the
-- range can still be aimed at
local AIM_DISTANCE = PlacementGrid.PLACE_RANGE + 100

-- The overlap box is shrunk by this before testing. Without it the box touches
-- the surface it is resting on and whatever sits flush alongside, and every cell
-- would read as blocked.
local OVERLAP_INSET = 0.15

-- Rotation is in quarter turns about the surface's up axis, so a defence always
-- lands square to the grid rather than at an arbitrary angle.
local ROTATE_KEY = Enum.KeyCode.R

--[=[
	Scenery a defence is allowed to sit inside.

	The overlap test is against the world, because a defence really should not be
	placed inside a pillar. But a defence also rests on a deck, which rests on the
	ground, which is whatever the map is made of -- and every one of those reads
	as something in the way.

	Excusing them one class at a time did not hold: it was a part, then a wedge,
	then a union, each discovered only when a cell went inexplicably red. This tag
	is the map saying which parts are underneath rather than in front, once, where
	the part is.
]=]
local IGNORE_TAG = "IgnoreBlocker"

-- The tag on every placed defence's server part, which carries its kind as a
-- Defence attribute (BarracksService) -- how a same-kind one is told apart
local PLACED_TAG = "PlacedDefence"
local TotemConfig = shared("TotemConfig")
local PlacedDefenceController = shared("PlacedDefenceController")

-- The turret rig a defence model may carry, as Projectile turns it: the
-- barrel (MobilePart, and all inside it) turns on the base (FixPart) about
-- where its Rotate1 meets the base's Rotate2. A mortar turns its whole body.
-- Either spelling of the attachments, as Projectile accepts.
local MOBILE_PART_NAME = "MobilePart"
local BASE_PART_NAME = "FixPart"
local MOBILE_PIVOT_ATTACHMENTS = { "Rotate1", "Rotation1" }
local BASE_PIVOT_ATTACHMENTS = { "Rotate2", "Rotation2" }
local MORTAR = "Mortar"

-- The first attachment called any of `names` inside `part`
local function findNamed(part: Instance, names: { string }): Attachment?
	for _, name in names do
		local found = part:FindFirstChild(name, true)
		if found and found:IsA("Attachment") then
			return found
		end
	end
	return nil
end

-- How much bigger than the real thing the preview is drawn
local PREVIEW_SCALE = 1.02

-- Local-only player attribute: true from a placement that will be bought again
-- until that rebuy is answered (see DefenceController:_rebuy)
local AWAITING_REBUY_ATTRIBUTE = "AwaitingRebuy"
-- Local-only player attribute: true while only one may go down at a time --
-- the click's drag along the grid held to its one cell, no line (the
-- tutorial's first placing, before it shows lines; TutorialController)
local ONE_AT_A_TIME_ATTRIBUTE = "PlaceOneAtATime"


-- Longest a place click waits for an answer before it settles on what the
-- carry says, in seconds: the reply does not always arrive
local CLICK_SETTLE_TIME = 2

-- What the aim ray passes straight through on its way to the grid: everything
-- placed on it (defences and totems -- PlacedDefenceController's folder, with
-- the server's parts) and what is carried over heads (DefenceController's)
local PLACED_FOLDER_NAME = "PlacedDefences"
local AIM_THROUGH_FOLDERS = { PLACED_FOLDER_NAME, "CarriedDefences" }

--[=[
	Parts measured by their real shape rather than their bounding box.

	The blocked test is a bounding box query, which is what an arch or a rock
	fails: its box covers the gap under it, so the whole area reads as taken. A
	part tagged this, or inside a model or folder tagged this, is only in the way
	where its actual geometry is. How closely that follows the mesh is the part's
	CollisionFidelity -- PreciseConvexDecomposition for anything with openings.
]=]
local NO_BOUNDING_TAG = "NoBounding"

-- Kept live rather than asked for per frame: the blocked test runs on every
-- frame of a carry, and GetTagged allocates a fresh table on every call.
local ignored = {}
local ignoredSlot = {}

Observers.observeTag(IGNORE_TAG, function(instance)
	table.insert(ignored, instance)
	ignoredSlot[instance] = #ignored

	return function()
		local slot = ignoredSlot[instance]
		if not slot then
			return
		end

		-- Swap-remove: the order means nothing here
		local last = #ignored
		local moved = ignored[last]

		ignored[slot] = moved
		ignored[last] = nil
		ignoredSlot[instance] = nil

		if moved and moved ~= instance then
			ignoredSlot[moved] = slot
		end
	end
end)

-- Instances tagged NO_BOUNDING_TAG, as a set, kept live for the same reason
local noBounding = {}

Observers.observeTag(NO_BOUNDING_TAG, function(instance)
	noBounding[instance] = true
	return function()
		noBounding[instance] = nil
	end
end)

-- Whether `part` is to be measured by its real shape: a slope or a round part,
-- whose box is the whole block round it (PlacementGrid.isShaped), or tagged
-- itself, or inside something that is
local function usesRealShape(part: BasePart): boolean
	if PlacementGrid.isShaped(part) then
		return true
	end
	local node = part
	while node and node ~= workspace do
		if noBounding[node] then
			return true
		end
		node = node.Parent
	end
	return false
end

-- The turn each kind of defence was last left at, keyed by the model's name.
--
-- Building a row of fences means turning each of them the same way, and
-- resetting to zero every time makes the player redo that on every single one.
-- Per defence rather than one shared value, because the turn that suits a wall
-- is rarely the turn that suits the tower standing behind it.
--
-- Module scope, so it outlives the preview: a carry ends the moment a defence is
-- placed, and the next one is a fresh call into this function. The name is the
-- same across a defence's levels, so upgrading does not lose the turn.
local lastTurns = {}

--[=[
	A LINE. Held, the click drags out a line along the grid -- one row or one
	column, never diagonally, a defence's width apart -- with a ghost on every
	cell it covers. Let go, they are thrown down one after another: each bought
	as the one before lands (DefenceController's rebuy) and loaded the moment
	it is in the hands (playThrow.ready).

	The line outlives the carry: placing one ends it, and the next one bought
	picks the line up where it left off. The X key calls it off,
	while dragging or going down. A cell that can no longer be built on
	when its turn comes -- taken since, or out of reach -- is skipped; and if
	the next one never comes -- no money left, dropped, died -- the rest is let
	go.

	While it goes down the grid and the preview stay up, and clicks and drags
	go on laying more: each onto the end of the line, after what is already
	to go, its ghosts faint with the rest -- never onto a cell one of those
	will take. Between one carry and the next bought, what the last preview
	showed stays up, still, until the next takes over (leaveUp), and a drag
	under way carries on across the two (activeDrag).
]=]
-- Most defences one line lays down
local LINE_MAX = 16
-- The ghosts of those still to go down, fainter than the one being aimed
local LINE_QUEUED_TRANSPARENCY = 0.7
-- A ghost on a cell that is free but past what there is money for: amber,
-- apart from the red of one with something in the way
local UNAFFORDABLE_COLOR = Color3.fromRGB(235, 160, 60)
-- A square added to the line being dragged out, and one taken off it, heard
-- (InstantSound): one click a frame however many it moved by, and not again
-- within LINE_SOUND_GAP, so a fast sweep ticks rather than buzzes
local LINE_ADD_SOUND = "LinePlus"
local LINE_REMOVE_SOUND = "LineMinus"
local LINE_SOUND_GAP = 0.03
-- How long a cell's in-the-way test holds while dragging, in seconds: a drag
-- back and forth over the same cells need not test them on every frame
local BLOCKED_RECHECK = 0.25
-- Between carries: let go if the next one has not come in LINE_WAIT seconds,
-- or once nothing is on its way at all -- looked at every LINE_POLL, giving
-- the attributes that say so LINE_GRACE to land
local LINE_WAIT = 3
local LINE_GRACE = 0.3
local LINE_POLL = 0.1

-- The rest of the line still to go down, or nil: what it is (`key`, the
-- carried model's name), its cells with their ghosts, and the preview
-- carrying it on (`claimedBy`) while one is
local line = nil

-- The line being dragged out right now, or nil: what it is (`key`), where it
-- set out from, the cells it covers and a ghost on each (`ghosts`, by cell),
-- and what was found in the way along it (`blockedSeen`). Kept here rather
-- than in a preview, so a drag goes on across the carries a line swaps
-- between as it goes down.
local activeDrag = nil

-- Placements sent and not answered yet, by their cells: taken, as far as
-- laying out more goes
local airborne = {}

-- What a preview that ended mid-line left up for the next one bought to take
-- over from -- its trove: the grid, the ghost and the reach, still -- or nil
local leftover = nil

--[=[
	THE ASSIST, the tutorial's (tutorialBuildSpot): squares in a line on one
	surface that the aim is drawn onto. Aimed anywhere near one still free --
	the aim's ray passing within `reach` studs of the middle of the defence
	that would stand there, `height` over the square -- and the preview stands
	on that one, whatever the aim is on, turned as the assist says (R does
	nothing meanwhile). Held and dragged from one, the line keeps to the
	assist's squares, in their order: out to the one the aim is nearest, or
	as far as it has gone across the surface, and only over the free ones
	next to where it set out. Kept on a square once on it till the aim is
	ASSIST_LET_GO times as far off, so it does not flick on and off at the
	edge. Only for a defence one square across.

	`strict` keeps it to the squares, in order: the aim is drawn onto the
	next of them only -- the first neither taken nor on its way down -- and a
	drag from it goes on along the rest, never back; aimed anywhere else
	there is nothing to place, and a click says `refusal`.

	  { surface, cells = { { x, z, taken } }, turns, reach, height, strict, refusal }

	`taken` is the tutorial's to set, as fences land. Read back (assistState):
	the square the preview stands on (aimed) and whether something is in the
	way there (blocked); the first and last a drag covers (from, to); and the
	ones on their way down, thrown or still to go (pending) -- each by its
	place in `cells`.

	Nil, as it is outside the tutorial: nothing drawn anywhere.
]=]
local assist = nil
local assistNow = { aimed = nil, blocked = false, from = nil, to = nil, pending = {} }
-- How far over a square its middle is taken to be, without a height given
local ASSIST_HEIGHT = 2
local ASSIST_LET_GO = 1.5

-- The preview up now's controls, or nil: callOff (the Drop button, while
-- lining), and a touch screen's onGrid, touchPress and tapOff (touchBegan,
-- stepTouch)
local live = nil

--[=[
	A touch screen (the user, 11-17: "tap where you want it"): the defence goes
	where a finger touches the grid -- not under the dot. And the camera still
	turns from anywhere ("how do i move the camera??? when i am watching the
	grid, if i want to move the camera, i will get a defence or a row of
	defences placed").

	  a tap on the grid        let go within TAP_SLOP of where it came down,
	                           before it is a line: the one defence under it
	  a drag                   the camera, on the grid or off it -- nothing
	                           placed, and nothing shown
	  held still on the grid   LINE_HOLD with its ghost growing green out of
	                           the cell under it, from next to nothing to its
	                           whole size (GROW_FROM; the user, 11-23) -- none
	                           where it cannot go -- placing nothing yet (it may
	                           still be the camera), and then a line from there
	                           at once ("keep to 0.35s to be able to drag"),
	                           heard as its first square: dragged out along the
	                           cells as the held click drags one, and let go,
	                           it goes down. One laid one at a time follows the
	                           finger instead, to where it is let go
	  a tap off the grid       told to tap a building spot (tapOff)
	  a second finger          the camera: what the first was laying is called
	                           off, and the two turn the view and pinch the
	                           zoom

	A finger on the grid is taken from Roblox's camera as it lands -- sunk,
	through ContextActionService (TOUCH_ACTION) -- or a line laid with it would
	turn the view under it; that camera only asks whether a finger was sunk
	when it landed, so that is when it is decided. Dragged, it turns the view
	here instead, the way that camera would (turnCamera). Never taken: one on
	the screen's buttons or the thumbstick's ground, nor one down while one of
	that camera's own is (a pinch begun off the grid stays its pinch).
]=]
local TOUCH_ACTION = "PlaceDefenceTouch"
-- Below the thumbstick's (High): it looks at every finger first, and lets
-- through every one that is not its own
local TOUCH_PRIORITY = Enum.ContextActionPriority.Medium.Value
local LINE_HOLD = 0.35
-- Through that hold the ghost grows from this share of its size to all of it
local GROW_FROM = 0.05

-- The finger on the grid now, or nil -- held, as the click is, so a drag the
-- next one bought takes over goes down once it is let go. Kept here rather
-- than in a preview, as the drag is, so the finger carries on across the
-- carries a line swaps between. Where and when it came down, and how far it
-- has got (`touchPhase`):
--
--   "waiting"   held still, inside LINE_HOLD -- its ghost growing, nothing
--               placed yet
--   "pressed"   a line from it (`touchDrag`, the drag it pressed)
--   "spent"     held with no cell under it any more: nothing, till let go
local touchInput: InputObject? = nil
local touchFrom = Vector3.zero
local touchAt = 0
local touchPhase: string? = nil
local touchDrag = nil

-- The finger on the grid forgotten: down or not, it places nothing more (a
-- second finger came, its line was called off, the menu opened over it)
local function dropTouch()
	touchInput, touchPhase, touchDrag = nil, nil, nil
end

-- Where the last finger placing was let go, and when: the grid stays round
-- it for TOUCH_FOCUS_HOLD seconds with no finger down, rather than jumping
-- back to the middle of the screen between one tap and the next
local lastTouched = nil
local TOUCH_FOCUS_HOLD = 2

-- Fingers turning the camera here (turnCamera), by where each was last frame
local turningFingers: { [InputObject]: Vector2 } = {}

-- Fingers Roblox's camera has -- down off the grid, or with no preview up --
-- by where and when each came down, and whether another was down with it
-- (`multi`: a pinch, not a tap)
local cameraFingers = {}

-- One of those let go within TAP_SLOP pixels of where it came down, inside
-- TAP_TIME seconds, was a tap
local TAP_SLOP, TAP_TIME = 10, 0.35

-- Whether two footprints share a cell: on the same surface, their cells --
-- footX by footZ out from the low corner -- overlapping
local function overlap(a, b): boolean
	return a.surface == b.surface
		and a.cellX < b.cellX + b.footX
		and b.cellX < a.cellX + a.footX
		and a.cellZ < b.cellZ + b.footZ
		and b.cellZ < a.cellZ + a.footZ
end

-- Whether `cell` would go down where one already on its way will: the rest of
-- the line, or one in the air
local function claimed(cell): boolean
	if line then
		for _, queued in line.cells do
			if overlap(cell, queued) then
				return true
			end
		end
	end
	for _, thrown in airborne do
		if overlap(cell, thrown) then
			return true
		end
	end
	return false
end

-- Lets the drag under way go, with nothing laid, and its ghosts with it
local function dropDrag()
	local dragging = activeDrag
	if not dragging then
		return
	end
	activeDrag = nil
	for _, ghost in dragging.ghosts do
		ghost.model:Destroy()
	end
end

-- Takes down what the last preview left up, if it left anything
local function clearLeftover()
	local left = leftover
	if left then
		leftover = nil
		left:Destroy()
	end
end

-- Lets the line go, and its ghosts with it
local function endLine()
	local ending = line
	if not ending then
		return
	end
	line = nil
	for _, cell in ending.cells do
		if cell.ghost then
			cell.ghost:Destroy()
			cell.ghost = nil
		end
	end
end

-- A line between carries, until the next one picks it up: let go if that is
-- not coming
local function watchLine(waiting)
	local since = os.clock()
	task.spawn(function()
		while line == waiting and not waiting.claimedBy do
			local elapsed = os.clock() - since
			local coming = LocalPlayer:GetAttribute("Carry") or LocalPlayer:GetAttribute(AWAITING_REBUY_ATTRIBUTE)
			if elapsed > LINE_WAIT or (not coming and elapsed > LINE_GRACE) then
				endLine()
				return
			end
			task.wait(LINE_POLL)
		end
	end)
end

--[=[
	Keeps up what a preview ended mid-line was showing -- `trove`, the grid, the
	ghost and the reach, still -- for the next one bought to take over from
	(clearLeftover, as it starts). Taken down, and the drag under way with it,
	if that is not coming, the same way a line between carries is let go.
]=]
local function leaveUp(trove)
	clearLeftover()
	leftover = trove
	local since = os.clock()
	task.spawn(function()
		while leftover == trove do
			local elapsed = os.clock() - since
			local coming = LocalPlayer:GetAttribute("Carry") or LocalPlayer:GetAttribute(AWAITING_REBUY_ATTRIBUTE)
			if elapsed > LINE_WAIT or (not coming and elapsed > LINE_GRACE) then
				clearLeftover()
				dropDrag()
				return
			end
			task.wait(LINE_POLL)
		end
	end)
end

-- The assist's surface and its frame, or nil with none to draw onto
local function assistFrame(): (CFrame?, Vector3?)
	if not assist or not assist.surface:IsDescendantOf(workspace) then
		return nil, nil
	end
	return PlacementGrid.getSurfaceFrame(assist.surface)
end

--[=[
	The free square of the assist's nearest the aim along `ray`, by its place
	in its cells, and within reach of it -- `held`, the one it was on, within
	ASSIST_LET_GO times that; only from `first` to `last`, when given. Nil
	for none near enough.
]=]
local function assistNearest(
	ray: Ray,
	frame: CFrame,
	size: Vector3,
	held: number?,
	first: number?,
	last: number?
): number?
	local origin, direction = ray.Origin, ray.Direction.Unit
	local height = assist.height or ASSIST_HEIGHT
	local best, bestAway = nil, math.huge
	for index = first or 1, last or #assist.cells do
		local cell = assist.cells[index]
		if cell.taken then
			continue
		end
		local cframe = PlacementGrid.toWorld(frame, size, cell.x, cell.z, 1, 1)
		if not cframe then
			continue
		end
		local offset = cframe.Position + cframe.UpVector * height - origin
		local along = offset:Dot(direction)
		if along <= 0 then
			continue
		end
		local away = (offset - direction * along).Magnitude
		local reach = if index == held then assist.reach * ASSIST_LET_GO else assist.reach
		if away <= reach and away < bestAway then
			best, bestAway = index, away
		end
	end
	return best
end

-- The assist's free squares either side of the `index`th, next to it: the
-- first and the last of them
local function assistRun(index: number): (number, number)
	local cells = assist.cells
	local first, last = index, index
	while cells[first - 1] and not cells[first - 1].taken do
		first -= 1
	end
	while cells[last + 1] and not cells[last + 1].taken do
		last += 1
	end
	return first, last
end

-- The next of the assist's squares, in order: the first neither taken nor on
-- its way down (refreshPending), or nil with none left
local function assistNext(): number?
	for index, cell in assist.cells do
		if not cell.taken and not assistNow.pending[index] then
			return index
		end
	end
	return nil
end

-- Which of the assist's squares are on their way down: in the line still to
-- go, or thrown and not answered
local function refreshPending()
	local pending = assistNow.pending
	table.clear(pending)
	if not assist then
		return
	end
	for index, cell in assist.cells do
		if line then
			for _, queued in line.cells do
				if queued.surface == assist.surface and queued.cellX == cell.x and queued.cellZ == cell.z then
					pending[index] = true
				end
			end
		end
		for _, thrown in airborne do
			if thrown.surface == assist.surface and thrown.cellX == cell.x and thrown.cellZ == cell.z then
				pending[index] = true
			end
		end
	end
end


--------------------------------------------------------------------------------
-- Fingers (a touch screen: see TOUCH_ACTION)

-- Whether `input` has been let go -- or cancelled, the menu opened over it
local function lifted(input: InputObject): boolean
	local state = input.UserInputState
	return state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel
end

-- Where `input` is on the viewport, as the aim takes a point: an InputObject's
-- position leaves out the strip Roblox's bar takes across the top
local function fingerPoint(input: InputObject): Vector2
	return Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
end

-- Whether a finger at `position` came down on one of the screen's buttons,
-- which is the button's (as PromptHighlightController's pressOnButton tells)
local function onButton(position: Vector3): boolean
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return false
	end
	for _, object in playerGui:GetGuiObjectsAtPosition(position.X, position.Y) do
		if object:IsA("GuiButton") and object.Visible and object.Name ~= "MouseUnlock" then
			return true
		end
	end
	return false
end

--[=[
	Fingers turning the camera here, as Roblox's camera turns it for a finger
	of its own: their middle dragged turns the view -- at its speed, and with
	its easing as the view nears straight up or down (CameraInput's
	ROTATION_SPEED_TOUCH and adjustTouchPitchSensitivity) -- and two of them
	spread or closed pinch the zoom (its ZOOM_SPEED_TOUCH and StepZoom). Down
	to one, that one turns it alone; none, it stops.

	That camera builds each frame on the way it is looking as it starts
	(BaseCamera:GetCameraLookVector), so the turn is laid on just before it
	runs. It takes no zoom from outside, so the zoom is put where it goes by
	closing the player's zoom limits on it for a moment, as the rest of the
	game does (RealismHelper, an aim let go).
]=]
local TURN_STEP = "PlacementTouchTurn"
local TURN_SPEED = Vector2.new(1, 0.66) * math.rad(1)
local TURN_EASE_FLOOR = 0.25
local TURN_PITCH_LIMIT = math.rad(80)
local PINCH_SPEED = 0.04
local ZOOM_CURVATURE = 0.5
local FIRST_PERSON_THRESHOLD = 1
local FIRST_PERSON_ZOOM = 0.5

local turnBound = false
-- The two fingers' spread last frame, and the zoom being pinched to
local turnSpread: number? = nil
local turnZoom: number? = nil

-- `move` (pixels) with its up and down eased while it pitches the view away
-- from the horizon: the nearer straight up or down, the less
local function easePitch(move: Vector2, camera: Camera): Vector2
	local pitch = camera.CFrame:ToEulerAnglesYXZ()
	if move.Y * pitch >= 0 then
		return move
	end
	local curve = 1 - (2 * math.abs(pitch) / math.pi) ^ 0.75
	return Vector2.new(move.X, move.Y * (curve * (1 - TURN_EASE_FLOOR) + TURN_EASE_FLOOR))
end

-- Where a pinch of `delta` takes the zoom from `zoom`: further the further
-- out, and into first person under its threshold
local function pinchedZoom(zoom: number, delta: number): number
	local zoomed
	if delta > 0 then
		zoomed = math.max(zoom + delta * (1 + zoom * ZOOM_CURVATURE), FIRST_PERSON_THRESHOLD)
	else
		zoomed = math.max((zoom + delta) / (1 - delta * ZOOM_CURVATURE), FIRST_PERSON_ZOOM)
	end
	if zoomed < FIRST_PERSON_THRESHOLD then
		zoomed = FIRST_PERSON_ZOOM
	end
	return math.clamp(zoomed, LocalPlayer.CameraMinZoomDistance, LocalPlayer.CameraMaxZoomDistance)
end

-- The camera's zoom put at `distance`: its limits closed on it and opened
-- again, all at once
local function setZoom(distance: number)
	local low, high = LocalPlayer.CameraMinZoomDistance, LocalPlayer.CameraMaxZoomDistance
	LocalPlayer.CameraMinZoomDistance = distance
	LocalPlayer.CameraMaxZoomDistance = distance
	LocalPlayer.CameraMaxZoomDistance = high
	LocalPlayer.CameraMinZoomDistance = low
end

local function stopTurning()
	if turnBound then
		turnBound = false
		RunService:UnbindFromRenderStep(TURN_STEP)
	end
	turnSpread, turnZoom = nil, nil
end

local function turnCamera()
	local fingers = {}
	for input in turningFingers do
		if lifted(input) then
			turningFingers[input] = nil
		else
			table.insert(fingers, input)
		end
	end
	if #fingers == 0 then
		stopTurning()
		return
	end

	-- How far they have moved since last frame, together: their middle's move
	local move = Vector2.zero
	for _, input in fingers do
		local at = Vector2.new(input.Position.X, input.Position.Y)
		move += at - turningFingers[input]
		turningFingers[input] = at
	end
	move /= #fingers

	local spread = if #fingers == 2 then (fingers[1].Position - fingers[2].Position).Magnitude else nil
	local pinch = if spread and turnSpread then spread - turnSpread else 0
	turnSpread = spread

	local camera = workspace.CurrentCamera
	if not camera or camera.CameraType ~= Enum.CameraType.Custom then
		return
	end

	if move.X ~= 0 or move.Y ~= 0 then
		local turn = easePitch(move, camera) * TURN_SPEED
		local look = camera.CFrame.LookVector
		local pitch = math.asin(math.clamp(look.Y, -1, 1))
		local tilt = math.clamp(turn.Y, pitch - TURN_PITCH_LIMIT, pitch + TURN_PITCH_LIMIT)
		local turned = CFrame.Angles(0, -turn.X, 0) * CFrame.lookAlong(Vector3.zero, look) * CFrame.Angles(-tilt, 0, 0)
		camera.CFrame = CFrame.lookAlong(camera.CFrame.Position, turned.LookVector)
	end

	if pinch ~= 0 then
		local zoom = turnZoom or (camera.CFrame.Position - camera.Focus.Position).Magnitude
		turnZoom = pinchedZoom(zoom, -pinch * PINCH_SPEED)
		setZoom(turnZoom)
	end
end

local function startTurning()
	if not turnBound then
		turnBound = true
		-- Just before Roblox's camera, which builds on the way it is looking
		RunService:BindToRenderStep(TURN_STEP, Enum.RenderPriority.Camera.Value - 1, turnCamera)
	end
end

-- Whether a finger landing is the hold on something to use rather than a
-- press here: a totem in hand, the dot on something, or the finger
-- (PromptHighlightController:TakesTouch). Looked up as it is asked, not as
-- this loads.
local function takesTouch(input: InputObject): boolean
	local ok, controller = pcall(function()
		return shared("PromptHighlightController")
	end)
	if not ok or type(controller) ~= "table" or type(controller.TakesTouch) ~= "function" then
		return false
	end
	return controller:TakesTouch(input) == true
end

--[=[
	A finger landing while a preview is up (TOUCH_ACTION): taken from Roblox's
	camera -- sunk -- when it lands on the grid, or is one of two turning the
	camera here; let through to it otherwise.
]=]
local function touchBegan(input: InputObject): Enum.ContextActionResult
	-- Forgotten, any let go with no preview up to see it
	if touchInput and lifted(touchInput) then
		dropTouch()
	end
	for finger in turningFingers do
		if lifted(finger) then
			turningFingers[finger] = nil
		end
	end
	for finger in cameraFingers do
		if lifted(finger) then
			cameraFingers[finger] = nil
		end
	end

	local controls = live
	local position = input.Position
	if not controls or position.Y < 0 or isOnThumbstick(position) or onButton(position) then
		return Enum.ContextActionResult.Pass
	end

	-- The hold on something to use, a totem in hand: left to that
	-- (PromptHighlightController:TakesTouch), not pressed here
	if takesTouch(input) then
		return Enum.ContextActionResult.Pass
	end

	-- A second finger, with one already on the grid or turning the camera
	-- here: the camera, the two of them -- what the first was laying called off
	local first = touchInput
	if first or next(turningFingers) ~= nil then
		if first then
			if activeDrag and activeDrag == touchDrag then
				dropDrag()
			end
			dropTouch()
			turningFingers[first] = Vector2.new(first.Position.X, first.Position.Y)
		end
		turningFingers[input] = Vector2.new(position.X, position.Y)
		startTurning()
		return Enum.ContextActionResult.Sink
	end

	-- One of the camera's own down already: this one is its pinch
	if next(cameraFingers) ~= nil then
		return Enum.ContextActionResult.Pass
	end

	-- On the grid: a tap, the camera turned or a line, as it goes on from here
	-- (stepTouch, and the preview's letting go)
	if controls.onGrid(input) then
		touchInput = input
		touchFrom = position
		touchAt = os.clock()
		touchPhase = "waiting"
		touchDrag = nil
		return Enum.ContextActionResult.Sink
	end
	return Enum.ContextActionResult.Pass
end

--[=[
	The finger on the grid, each frame, until it is a line or let go: dragged
	past TAP_SLOP, it turns the camera from then on (turnCamera); held still
	LINE_HOLD, it presses where it is (touchPress) -- heard as the line's
	first square. With no preview up to press it, it waits for one.
]=]
local function stepTouch()
	local finger = touchInput
	if not finger or touchPhase ~= "waiting" or lifted(finger) then
		return
	end
	if (finger.Position - touchFrom).Magnitude > TAP_SLOP then
		dropTouch()
		turningFingers[finger] = Vector2.new(finger.Position.X, finger.Position.Y)
		startTurning()
		return
	end
	local controls = live
	if os.clock() - touchAt < LINE_HOLD or not controls then
		return
	end
	if controls.touchPress(finger) then
		touchPhase = "pressed"
		touchDrag = activeDrag
		InstantSound.play(LINE_ADD_SOUND, { gap = LINE_SOUND_GAP })
	else
		touchPhase = "spent"
	end
end
RunService.RenderStepped:Connect(stepTouch)

local function onTouchAction(_, state: Enum.UserInputState, input: InputObject)
	if state == Enum.UserInputState.Begin then
		return touchBegan(input)
	end
	-- The rest of a finger taken here stays here
	if input == touchInput or turningFingers[input] then
		return Enum.ContextActionResult.Sink
	end
	return Enum.ContextActionResult.Pass
end

-- Every finger Roblox's camera has, kept: whether one is down decides what the
-- next finger is (touchBegan), and one let go on the spot, alone, while a
-- preview is up was a tap that missed the grid -- told so (tapOff)
UserInputService.InputBegan:Connect(function(input, processed)
	if input.UserInputType ~= Enum.UserInputType.Touch or processed then
		return
	end
	if input == touchInput or turningFingers[input] or isOnThumbstick(input.Position) then
		return
	end
	local multi = next(cameraFingers) ~= nil
	for _, finger in cameraFingers do
		finger.multi = true
	end
	cameraFingers[input] = { from = input.Position, at = os.clock(), multi = multi }
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	turningFingers[input] = nil
	local finger = cameraFingers[input]
	if not finger then
		return
	end
	cameraFingers[input] = nil
	local controls = live
	if
		controls
		and not finger.multi
		and os.clock() - finger.at <= TAP_TIME
		and (input.Position - finger.from).Magnitude <= TAP_SLOP
	then
		controls.tapOff(input)
	end
end)

-- Fingers can go without ever being let go -- the menu opened over them, the
-- window left -- and Roblox's camera forgets its own then too: forgotten here
-- with them, and what one was laying with it, or a finger thought still down
-- would keep every next one from placing
local function forgetFingers()
	table.clear(cameraFingers)
	table.clear(turningFingers)
	stopTurning()
	if touchInput then
		if activeDrag and activeDrag == touchDrag then
			dropDrag()
		end
		dropTouch()
	end
end
GuiService.MenuOpened:Connect(forgetFingers)
UserInputService.WindowFocusReleased:Connect(forgetFingers)

--[=[
	Runs a snapped placement preview until it is stopped.

	`template` is the model being carried. A translucent clone of it follows the
	grid cell under the cursor, and clicking asks the server to place it there.
	`onPlaced`, if given, is called once the server has placed it.

	Returns a stop function: call it when the carry ends, however it ends.
]=]
local function start(template: Model, onPlaced: (() -> ())?)
	local trove = Trove.new()

	local preview = template:Clone()
	trove:Add(preview)

	-- A preview must not collide, block the aim ray, or read as a real pickup
	CollectionService:RemoveTag(preview, "Defence")

	local baseParts = {}
	for _, descendant in preview:GetDescendants() do
		if descendant:IsA("BasePart") then
			-- A ghost: it must not push the player around, block the aim ray, or
			-- fire touch events. It follows the cursor, so a solid one would shove
			-- the character whenever it swept past their feet.
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.Anchored = true
			descendant.Transparency = math.max(descendant.Transparency, PREVIEW_TRANSPARENCY)
			table.insert(baseParts, descendant)
		elseif descendant:IsA("ProximityPrompt") then
			descendant:Destroy()
		end
	end

	-- Tints the preview to say whether the aimed cell can be built on
	local function tint(color: Color3)
		for _, part in baseParts do
			part.Color = color
		end
	end

	-- Applied to the preview as well as to the placed model, or what is aimed is
	-- not what lands
	local yawCorrection = modelYawCorrection(preview)

	-- The volume the defence would occupy. Constant for the model, so measured
	-- once rather than every frame.
	--
	-- Measured in the model's own frame, before the Orientation correction, so it
	-- is turned by that correction here. Otherwise a fence built down the wrong
	-- axis stands turned on the grid while its footprint, its blocked test and
	-- the server's part all stay the unturned way round.
	local _, previewSize = preview:GetBoundingBox()
	do
		local _, yaw, _ = yawCorrection:ToEulerAnglesYXZ()
		local cos, sin = math.abs(math.cos(yaw)), math.abs(math.sin(yaw))

		previewSize = Vector3.new(
			cos * previewSize.X + sin * previewSize.Z,
			previewSize.Y,
			sin * previewSize.X + cos * previewSize.Z
		)
	end
	-- On the ground a defence takes whole cells, whatever its model spans: one,
	-- or 2x2 for the towers in PlacementGrid.LARGE_DEFENCES. This one size is the
	-- grid footprint, the blocked test and what the server stands its collision
	-- part in; only the height still comes from the model.
	previewSize = PlacementGrid.occupiedSize(template.Name, previewSize.Y)

	-- Shown a touch bigger than it is, once everything above has been measured
	-- off its true size: stood dead on a placed one of its kind (to replace it),
	-- a same-size ghost shares every face with it and the two flicker.
	preview:ScaleTo(preview:GetScale() * PREVIEW_SCALE)

	-- Where the model's box sits relative to its pivot -- measured after the
	-- scale, which is about the pivot. PlacedDefenceController lays the placed
	-- model with its box centred on the server's part (alignToPart); the
	-- preview is laid the same way on the same volume, so a model whose pivot
	-- is not in the middle of it still shows exactly where it will stand.
	local boxRelative = preview:GetPivot():Inverse() * preview:GetBoundingBox()

	-- Drawn smaller while a finger's hold on the grid grows it (the user,
	-- 11-23: a green ghost "with almost no size and scaling it to the defence
	-- size in that 0.3 seconds"): the share of its size it is drawn at now,
	-- the scale that is its whole size, and how tall it then is
	local grownShare = 1
	local fullScale = preview:GetScale()
	local _, fullBox = preview:GetBoundingBox()
	local fullHeight = fullBox.Y

	-- The ghost drawn at `share` of its size (1: whole)
	local function growTo(share: number)
		if share ~= grownShare then
			grownShare = share
			preview:ScaleTo(fullScale * share)
		end
	end

	-- Where the ghost stands drawn at `share` of its size on `aimed`: its box's
	-- foot on the cell's ground, as the whole one's is, grown up out of it
	-- rather than out of the middle of the air
	local function grownPlacement(aimed, share: number): CFrame
		local scaled = CFrame.new(boxRelative.Position * share) * boxRelative.Rotation
		local sunk = aimed.volume * CFrame.new(0, -(1 - share) * fullHeight / 2, 0)
		return sunk * yawCorrection * scaled:Inverse()
	end
	local overlapSize = Vector3.new(
		math.max(previewSize.X - OVERLAP_INSET * 2, 0.1),
		math.max(previewSize.Y - OVERLAP_INSET * 2, 0.1),
		math.max(previewSize.Z - OVERLAP_INSET * 2, 0.1)
	)

	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude

	-- The volume as a real part, for testing NoBounding parts against their
	-- actual geometry. Invisible, and out of every query itself, so it can never
	-- be aimed at or found in its own test.
	local shapeProbe = Instance.new("Part")
	shapeProbe.Name = "PlacementShapeProbe"
	shapeProbe.Anchored = true
	shapeProbe.CanCollide = false
	shapeProbe.CanTouch = false
	shapeProbe.CanQuery = false
	shapeProbe.Transparency = 1
	shapeProbe.Parent = workspace
	trove:Add(shapeProbe)

	local shapeParams = OverlapParams.new()
	shapeParams.FilterType = Enum.RaycastFilterType.Include

	--[=[
		Whether anything is already standing where this would go.

		The surface being built on is excluded -- the defence rests on it by
		design -- as is the player, who is necessarily standing nearby, and the
		preview itself. Everything tagged IgnoreBlocker goes with them: that is
		the map's own list of what a defence is allowed to sit inside.

		The server is the authority regardless, and refuses a placement whose
		footprint covers an occupied cell. This only exists so a refusal is
		visible before the click rather than after it.
	]=]
	-- How far a box reaches across the ground, along the world X and Z, turned
	-- as it is
	local function flatExtent(cframe: CFrame, size: Vector3): Vector2
		local x = math.abs(cframe.RightVector.X) * size.X
			+ math.abs(cframe.UpVector.X) * size.Y
			+ math.abs(cframe.LookVector.X) * size.Z
		local z = math.abs(cframe.RightVector.Z) * size.X
			+ math.abs(cframe.UpVector.Z) * size.Y
			+ math.abs(cframe.LookVector.Z) * size.Z
		return Vector2.new(x, z)
	end

	-- Whether a placed part stands on exactly the cells a footprint centred on
	-- `centre`, `extent` across, would: the same middle and the same reach.
	-- Within a fraction of a stud -- both came off the same grid.
	local LINE_UP_TOLERANCE = 0.2
	local function linesUp(part: BasePart, centre: Vector3, extent: Vector2): boolean
		local offset = part.Position - centre
		if math.abs(offset.X) > LINE_UP_TOLERANCE or math.abs(offset.Z) > LINE_UP_TOLERANCE then
			return false
		end
		local reach = flatExtent(part.CFrame, part.Size)
		return math.abs(reach.X - extent.X) <= LINE_UP_TOLERANCE
			and math.abs(reach.Y - extent.Y) <= LINE_UP_TOLERANCE
	end

	local function isBlocked(placementCFrame: CFrame, surface: Instance): boolean
		local filter = { preview, surface, LocalPlayer.Character }
		table.move(ignored, 1, #ignored, #filter + 1, filter)

		overlapParams.FilterDescendantsInstances = filter

		local parts = workspace:GetPartBoundsInBox(placementCFrame, overlapSize, overlapParams)

		-- A placed defence of the same kind as the one being carried does not
		-- block: placing over it replaces it, the server selling the old one.
		-- Only when dead on, though -- standing on exactly the cells it does,
		-- the way the server insists -- and never a totem, which the server
		-- will not replace.
		local carrying = LocalPlayer:GetAttribute("Defence")
		local canReplace = type(carrying) == "string" and TotemConfig[carrying] == nil
		local footprint = flatExtent(placementCFrame, previewSize)

		-- Split what the box test found: ordinary parts block as they are,
		-- NoBounding ones only if their real shape reaches into the volume
		local blockers, realShape = {}, {}
		for _, part in parts do
			if canReplace
				and CollectionService:HasTag(part, PLACED_TAG)
				and part:GetAttribute("Defence") == carrying
				-- Not a Robux defence (the tesla tower, given no SellPrice):
				-- the server never replaces one
				and part:GetAttribute("SellPrice") ~= nil
				and linesUp(part, placementCFrame.Position, footprint)
			then
				continue
			end
			if usesRealShape(part) then
				table.insert(realShape, part)
			else
				table.insert(blockers, part)
			end
		end

		if #realShape > 0 then
			shapeProbe.Size = overlapSize
			shapeProbe.CFrame = placementCFrame
			shapeParams.FilterDescendantsInstances = realShape

			for _, part in workspace:GetPartsInPart(shapeProbe, shapeParams) do
				table.insert(blockers, part)
			end
		end

		return #blockers > 0
	end

	-- Only what stands on the grid: the server's placed parts (their models
	-- are out of queries)
	local matchParams = OverlapParams.new()
	matchParams.FilterType = Enum.RaycastFilterType.Include

	--[=[
		A placed defence of the kind being carried under the footprint at
		`volumeCFrame` -- the one placing here would replace -- or nil. Only one
		the server would replace: never a totem, nor a Robux defence (no
		SellPrice), the same as isBlocked lets through.
	]=]
	local function standingAlike(volumeCFrame: CFrame): BasePart?
		local carrying = LocalPlayer:GetAttribute("Defence")
		if type(carrying) ~= "string" or TotemConfig[carrying] ~= nil then
			return nil
		end
		local folder = workspace:FindFirstChild(PLACED_FOLDER_NAME)
		if not folder then
			return nil
		end
		matchParams.FilterDescendantsInstances = { folder }

		for _, part in workspace:GetPartBoundsInBox(volumeCFrame, overlapSize, matchParams) do
			if
				CollectionService:HasTag(part, PLACED_TAG)
				and part:GetAttribute("Defence") == carrying
				and part:GetAttribute("SellPrice") ~= nil
			then
				return part
			end
		end
		return nil
	end

	--[=[
		The preview's turret, laid out as it rests, so its barrel can be turned
		the way the defence it would replace is aiming (Projectile turns that
		one onto what it shoots) -- the new one goes down already looking where
		the old one was. A mortar turns its whole body, as it aims.

		Every part is laid out again, from where each rests against the pivot,
		not just the barrel: whichever part the model pivots on, PivotTo then
		carries the rest along with it however it was last turned.
	]=]
	local turret = nil
	do
		local mobile = preview:FindFirstChild(MOBILE_PART_NAME, true)
		if mobile and mobile:IsA("BasePart") then
			local pivotFrame = preview:GetPivot()
			local parts, rests = {}, {}
			for _, part in baseParts do
				table.insert(parts, part)
				table.insert(rests, pivotFrame:ToObjectSpace(part.CFrame))
			end

			local turning = { [mobile] = true }
			for _, descendant in mobile:GetDescendants() do
				if descendant:IsA("BasePart") then
					turning[descendant] = true
				end
			end

			local aimAt = findNamed(mobile, MOBILE_PIVOT_ATTACHMENTS)
			local base = preview:FindFirstChild(BASE_PART_NAME, true)
			local anchor = base and findNamed(base, BASE_PIVOT_ATTACHMENTS)

			turret = {
				parts = parts,
				rests = rests,
				cframes = table.create(#parts),
				turning = turning,
				lookRel = pivotFrame:ToObjectSpace(if aimAt then aimAt.WorldCFrame else mobile.CFrame),
				mountRel = pivotFrame:PointToObjectSpace(
					if anchor then anchor.WorldPosition elseif aimAt then aimAt.WorldPosition else mobile.Position
				),
				axisRel = pivotFrame:VectorToObjectSpace(if base and base:IsA("BasePart") then base.CFrame.UpVector else Vector3.yAxis),
				turned = false,
			}
		end
	end

	-- Which way `model`'s barrel points right now, or nil for one with none
	local function aimingOf(model: Model?): Vector3?
		local mobile = model and model:FindFirstChild(MOBILE_PART_NAME, true)
		if not mobile then
			return nil
		end
		local aimAt = findNamed(mobile, MOBILE_PIVOT_ATTACHMENTS)
		if aimAt then
			return aimAt.WorldCFrame.LookVector
		end
		return if mobile:IsA("BasePart") then mobile.CFrame.LookVector else nil
	end

	--[=[
		Lays the preview's turret out at `frame` (where the preview was just
		pivoted to), its barrel pointing along `aiming` -- or resting, for nil.
		`swingBody` turns the whole of it, as a mortar aims.
	]=]
	local function poseTurret(frame: CFrame, aiming: Vector3?, swingBody: boolean)
		if not turret then
			return
		end
		-- Resting and already laid out at rest: PivotTo has carried it right
		if not aiming and not turret.turned then
			return
		end

		local yaw = 0
		local axis = frame:VectorToWorldSpace(turret.axisRel)
		if aiming then
			local from = (frame * turret.lookRel).LookVector
			from -= axis * from:Dot(axis)
			local to = aiming - axis * aiming:Dot(axis)
			if from.Magnitude > 1e-3 and to.Magnitude > 1e-3 then
				from, to = from.Unit, to.Unit
				yaw = math.atan2(from:Cross(to):Dot(axis), from:Dot(to))
			end
		end

		local mount = if swingBody then frame.Position else frame * turret.mountRel
		local turn = CFrame.new(mount) * CFrame.fromAxisAngle(axis, yaw) * CFrame.new(-mount)
		for index, part in turret.parts do
			local laid = frame * turret.rests[index]
			if yaw ~= 0 and (swingBody or turret.turning[part]) then
				laid = turn * laid
			end
			turret.cframes[index] = laid
		end
		workspace:BulkMoveTo(turret.parts, turret.cframes, Enum.BulkMoveMode.FireCFrameChanged)
		turret.turned = yaw ~= 0
	end

	local aimParams = RaycastParams.new()
	aimParams.FilterType = Enum.RaycastFilterType.Exclude
	aimParams.IgnoreWater = true

	local function hasPlacementTag(instance: Instance)
		return CollectionService:HasTag(instance, PlacementGrid.TAG)
	end

	-- Cell lines on whichever surface is being aimed at, so the snapping is
	-- visible rather than something to be inferred from where the model lands
	local overlay = gridOverlay.new()
	trove:Add(function()
		overlay:Destroy()
	end)

	-- A touch screen: no mouse, the defence put down where a finger touches
	local function onTouchScreen(): boolean
		return UserInputService.TouchEnabled and not UserInputService.MouseEnabled
	end

	--[=[
		The grid stays up for the whole carry (the user, 11-23: "on mobile keep
		the grid always on if you have a defence above your head", then "even
		for pc"), wherever the camera or the mouse looks and however far off it
		is. Where nothing aimed or touched says where, it is round the cell of
		the building spot nearest the player -- the nearest of its cells to
		them.
	]=]
	local function showNearestGrid()
		local root = LocalPlayer.Character and LocalPlayer.Character.PrimaryPart
		if not root then
			return
		end
		local best, bestDistance, bestPoint = nil, math.huge, nil
		for _, surface in CollectionService:GetTagged(PlacementGrid.TAG) do
			local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(surface)
			if surfaceCFrame and surfaceSize then
				local relative = surfaceCFrame:PointToObjectSpace(root.Position)
				local onTop = Vector3.new(
					math.clamp(relative.X, -surfaceSize.X / 2, surfaceSize.X / 2),
					surfaceSize.Y / 2,
					math.clamp(relative.Z, -surfaceSize.Z / 2, surfaceSize.Z / 2)
				)
				local nearest = surfaceCFrame:PointToWorldSpace(onTop)
				local distance = (nearest - root.Position).Magnitude
				if distance < bestDistance then
					best, bestDistance, bestPoint = surface, distance, nearest
				end
			end
		end
		if not best then
			return
		end
		local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(best)
		local countX, countZ = PlacementGrid.getBounds(surfaceSize)
		local cellX, cellZ = PlacementGrid.toCell(surfaceCFrame, surfaceSize, bestPoint)
		overlay:Update(best)
		overlay:Focus(math.clamp(cellX, 0, math.max(countX - 1, 0)), math.clamp(cellZ, 0, math.max(countZ - 1, 0)))
	end

	-- The reach of the defence being placed, as a disc on the surface under the
	-- preview (defenceRangeRing). Its radius is the carried defence's range,
	-- which the server publishes on the player as DefenceRange for the level
	-- actually bought; a defence with no reach (a fence, a totem) gets no disc.
	local rangeRing = defenceRangeRing.new("PlacementRange")
	trove:Add(rangeRing)

	-- Sits the disc on the surface at `cframe` (the footprint's centre on the
	-- surface's top face), or puts it away when there is nothing to show
	local function placeRangeRing(cframe: CFrame?)
		rangeRing:place(cframe, LocalPlayer:GetAttribute("DefenceRange"), LocalPlayer:GetAttribute("DefenceDeadRange"))
	end

	-- The cell currently aimed at, or nil when the cursor is off any surface
	local current = nil
	-- The assist's square the aim was drawn onto last frame, held a little
	-- longer than it is reached (see the assist)
	local lastAssisted = nil
	-- Why nothing is aimed at, when nothing is: "far" for a spot out of
	-- reach, "nowhere" for not aiming at a spot at all. What a click then says.
	local aimProblem = "nowhere"

	-- What this defence is called, and so what its remembered turn is filed under
	local defenceKey = template.Name

	-- Quarter turns applied to the placement, carried across cells so rotating
	-- once holds while the cursor moves -- and picked up from the last one of
	-- this kind so it holds across placements too
	local turns = lastTurns[defenceKey] or 0

	-- This preview, as the line it may be carrying on knows it (claimedBy)
	local token = {}
	-- Its carry over: from here it is only still up for the next one bought to
	-- take over from (leaveUp), and lays nothing down itself
	local stopped = false

	-- Only a defence bought again the moment it is placed can be laid in a
	-- line: anything else is gone once the first is down
	local canLine = onPlaced ~= nil

	-- A line of some other defence is not this one's to carry on; one of this
	-- one is, from here
	if line and line.key ~= defenceKey then
		endLine()
	end
	if line then
		line.claimedBy = token
	end

	--------------------------------------------------------------------------
	-- Putting one down

	-- Whether this carry has been put down and bought again already: a run of
	-- clicks can all be in flight when it goes down, and only one rebuys
	local rebought = false
	-- A placement asked for and not answered yet, and whether this carry has
	-- gone down: either way, the line waits
	local inFlight = false
	local placedHere = false

	--[=[
		How many more of this defence there is money for, past what is already
		on its way down: the one in the hands, if they are still free, the ones
		still to be had for nothing (defencePrice.free), and what the money
		buys, less what the rest of the line will take.
	]=]
	local function spare(): number
		local _, cost = defencePrice.of(defenceKey)
		if not cost or cost <= 0 then
			return math.huge
		end
		local inHands = if stopped or inFlight or placedHere then 0 else 1
		local queued = if line and line.key == defenceKey then #line.cells else 0
		return inHands
			+ defencePrice.free(defenceKey)
			+ math.floor((tonumber(workspace:GetAttribute("Dollars")) or 0) / cost)
			- queued
	end

	--[=[
		Asks for this carry to go down on `aimed` -- a cell, with its surface,
		turns and volume -- and throws it there: a click's, or the next of a
		line's.
	]=]
	local function place(aimed)
		inFlight = true
		-- Its cells taken until it is answered, so nothing more is laid on them
		table.insert(airborne, aimed)

		-- About to be bought again the moment it is down: the hands count as
		-- full through the gap between this carry ending and the next one
		-- arriving, so the Sell prompts do not flash up in it. Set on this
		-- client only; DefenceController clears it once the rebuy is answered.
		if onPlaced then
			LocalPlayer:SetAttribute(AWAITING_REBUY_ATTRIBUTE, true)
		end

		-- The throw winds up now, on the click, rather than once the server has
		-- answered: thrown when it agrees, put back if it does not
		playThrow.windUp(LocalPlayer, aimed.volume, previewSize)

		--[=[
			The click is settled by whichever comes first: the carry ending (the
			server placed it -- Carry is cleared as it places), the reply, or
			CLICK_SETTLE_TIME passing. The reply alone cannot be waited on: it does
			not always arrive, and when it went missing the placed defence was never
			bought again and AwaitingRebuy was left set for good -- the carry gone
			from over the head, and every placed defence's prompt shut off with it.

			Whether it was placed is read off the carry, never the reply: a
			placement clears Carry on the server, so still carrying means refused.
		]=]
		local settled = false
		local carryEnded: RBXScriptConnection? = nil

		local function settle()
			if settled then
				return
			end
			settled = true
			inFlight = false
			local at = table.find(airborne, aimed)
			if at then
				table.remove(airborne, at)
			end
			if carryEnded then
				carryEnded:Disconnect()
				carryEnded = nil
			end

			local placed = not LocalPlayer:GetAttribute("Carry")

			if placed then
				placedHere = true
				-- Bought again once per carry, however many clicks were in flight
				-- when it went down
				if onPlaced and not rebought then
					rebought = true
					onPlaced()
				end
			elseif not rebought then
				-- Refused: the cell is taken, or out of range. Not when another
				-- click already placed this carry: its rebuy owns AwaitingRebuy.
				tint(INVALID_COLOR)
				LocalPlayer:SetAttribute(AWAITING_REBUY_ATTRIBUTE, nil)
				playThrow.refused(LocalPlayer)
				notifyError("You can't place it there!")
			end
		end

		-- Not in the trove: the carry ending is what tears this preview down,
		-- and that must not cut the very connection that is listening for it
		carryEnded = LocalPlayer:GetAttributeChangedSignal("Carry"):Connect(function()
			if not LocalPlayer:GetAttribute("Carry") then
				settle()
			end
		end)
		task.delay(CLICK_SETTLE_TIME, function()
			settle()
		end)

		placeDefence
			-- The size goes with it because the server has no model to measure:
			-- defence models exist only on the client, and the server needs the
			-- volume to stand its collision part in.
			:Request(aimed.surface, aimed.cellX, aimed.cellZ, aimed.turns, previewSize)
			:andThen(function()
				settle()

				-- Nothing to build on approval. The server tags the part it
				-- stands there, and PlacedDefenceController builds the model
				-- from that -- on every client, not just this one. The carry
				-- ends on its own when the server clears the attribute, which
				-- tears this preview down.
			end)
			:catch(function(err)
				warn("Request failed:", err)
				settle()
			end)
	end

	--------------------------------------------------------------------------
	-- Lines (see LINE_MAX). The drag under way is activeDrag, while it is this
	-- defence's: carried on here if it was started under the carry before.

	-- The drag under way, if it is one of this defence's
	local function ownDrag()
		return if activeDrag and activeDrag.key == defenceKey then activeDrag else nil
	end

	--[=[
		A ghost for one cell of a line: the preview again, its parts kept to
		tint, and the cells under it filled the way the grid fills the aimed
		one. Each its own fill rather than one stretched under the whole line:
		a long see-through slab is drawn over the bottoms of the ghosts on it.
	]=]
	local function newGhost()
		local model = preview:Clone()
		local parts = {}
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BasePart") then
				table.insert(parts, descendant)
			end
		end

		local tile = Instance.new("Part")
		tile.Name = "Cell"
		tile.Anchored = true
		tile.CanCollide = false
		tile.CanQuery = false
		tile.CanTouch = false
		tile.CastShadow = false
		tile.Material = Enum.Material.Neon
		tile.Transparency = gridOverlay.HIGHLIGHT_TRANSPARENCY
		tile.Parent = model

		return { model = model, parts = parts, tile = tile }
	end

	-- The ghost in `color`, and its cells in `fill`
	local function tintGhost(ghost, color: Color3, fill: Color3)
		ghost.tile.Color = fill
		if ghost.color == color then
			return
		end
		ghost.color = color
		for _, part in ghost.parts do
			part.Color = color
		end
	end

	-- `ghost` stood on `cell`, and the cells under it filled
	local function placeGhost(ghost, cell)
		ghost.model:PivotTo(cell.placement)
		-- After the pivot, which carries it along with the rest
		local cellSize = PlacementGrid.CELL_SIZE
		ghost.tile.Size = Vector3.new(cell.footX * cellSize, gridOverlay.HIGHLIGHT_HEIGHT, cell.footZ * cellSize)
		ghost.tile.CFrame = cell.cframe * CFrame.new(0, gridOverlay.LIFT + gridOverlay.HIGHLIGHT_HEIGHT / 2, 0)
	end

	--[=[
		A drag set out from one of the assist's squares keeps to them (see the
		assist): the step from that square to the next one toward where the
		aim has gone (stepX, stepZ), how many squares along it has got (steps)
		and which way along the assist's cells that is (1 or -1) -- out to the
		free one the aim is nearest, or else as far as it has gone across the
		surface (dx, dz, in cells), over the free ones next to the first only.
		Nil for any other drag.
	]=]
	local function assistAlong(
		drag,
		ray: Ray,
		surfaceCFrame: CFrame,
		surfaceSize: Vector3,
		dx: number,
		dz: number,
		crossed: boolean
	)
		drag.assistTo = nil
		local start = drag.assistIndex
		if not start or not assist or drag.surface ~= assist.surface then
			return nil
		end
		local cells = assist.cells
		local from = cells[start]
		if not from or from.taken then
			return nil
		end

		local first, last = assistRun(start)
		-- Strict, on from it only, never back
		if assist.strict then
			first = start
		end
		local reached = assistNearest(ray, surfaceCFrame, surfaceSize, drag.assistReached, first, last)
		if not reached and crossed then
			-- The way from one of them to the next, on the grid
			local ax, az = 0, 0
			if cells[start + 1] then
				ax, az = cells[start + 1].x - from.x, cells[start + 1].z - from.z
			elseif cells[start - 1] then
				ax, az = from.x - cells[start - 1].x, from.z - cells[start - 1].z
			end
			reached = math.clamp(start + math.round(dx * ax + dz * az), first, last)
		elseif not reached then
			-- The aim off the surface altogether -- up at the sky -- the line
			-- stays as far as it had got
			reached = math.clamp(drag.assistReached or start, first, last)
		end
		drag.assistReached = reached

		local count = reached - start
		if count == 0 then
			return 0, 0, 0, 1
		end
		local way = if count > 0 then 1 else -1
		local toward = cells[start + way]
		return toward.x - from.x, toward.z - from.z, math.abs(count), way
	end

	--[=[
		The cells from where `drag` started to the one under the aim, along
		whichever of the grid's two ways it has gone further, a footprint apart
		-- each with what stops it going down: "blocked", something in the way
		or one already on its way down there (claimed); "unaffordable", past
		what there is money for; or "ok". Stops at the surface's edge, out of
		reach, or at LINE_MAX.
	]=]
	local function dragCells(drag, ray: Ray, surfaceCFrame: CFrame, surfaceSize: Vector3): { any }
		local footX, footZ = PlacementGrid.footprintCells(previewSize, turns)

		-- Where the drag has got to: under where the aim crosses the surface's
		-- top, wherever the cursor is -- over a defence, off the edge -- so the
		-- line keeps up with it
		local endX, endZ = drag.cellX, drag.cellZ
		-- Whether the aim crosses the surface's top at all
		local crossed = false
		local normal = surfaceCFrame.UpVector
		local facing = ray.Direction:Dot(normal)
		if math.abs(facing) > 1e-4 then
			local top = surfaceCFrame * Vector3.new(0, surfaceSize.Y / 2, 0)
			local along = (top - ray.Origin):Dot(normal) / facing
			if along > 0 then
				crossed = true
				endX, endZ = PlacementGrid.toCell(
					surfaceCFrame,
					surfaceSize,
					ray.Origin + ray.Direction * along,
					footX,
					footZ
				)
			end
		end

		-- A finger's, for a defence laid one at a time: the one cell goes where
		-- the finger goes, so it can be slid onto the cell that was meant
		if drag.finger and not canLine then
			drag.cellX, drag.cellZ = endX, endZ
		end

		-- Straight along whichever way it has gone further, never both -- or,
		-- set out from one of the assist's squares, along them (assistAlong)
		local dx, dz = endX - drag.cellX, endZ - drag.cellZ
		local stepX, stepZ, steps = 0, 0, 0
		local railX, railZ, railSteps, railWay = assistAlong(drag, ray, surfaceCFrame, surfaceSize, dx, dz, crossed)
		if railX then
			stepX, stepZ, steps = railX, railZ, railSteps
		elseif math.abs(dx) >= math.abs(dz) then
			stepX = if dx < 0 then -footX else footX
			steps = math.round(math.abs(dx) / footX)
		else
			stepZ = if dz < 0 then -footZ else footZ
			steps = math.round(math.abs(dz) / footZ)
		end
		steps = if canLine and not LocalPlayer:GetAttribute(ONE_AT_A_TIME_ATTRIBUTE)
			then math.min(steps, LINE_MAX - 1)
			else 0
		-- The last of the assist's squares that covers
		if railX then
			drag.assistTo = drag.assistIndex + railWay * steps
		end

		-- How many there is money for, past what is already on its way down
		local affordable = spare()

		local root = LocalPlayer.Character and LocalPlayer.Character.PrimaryPart
		local now = os.clock()
		local cells = {}
		local paidFor = 0
		for step = 0, steps do
			local cellX, cellZ = drag.cellX + stepX * step, drag.cellZ + stepZ * step
			local cframe = PlacementGrid.toWorld(surfaceCFrame, surfaceSize, cellX, cellZ, footX, footZ)
			if not cframe or not root or (cframe.Position - root.Position).Magnitude > PlacementGrid.PLACE_RANGE then
				break
			end

			local volume = PlacementGrid.volumeCFrame(cframe, turns, previewSize)
			local key = ("%d,%d,%d"):format(cellX, cellZ, turns)
			local seen = drag.blockedSeen[key]
			if not seen or now - seen.at > BLOCKED_RECHECK then
				seen = { blocked = isBlocked(volume, drag.surface), at = now }
				drag.blockedSeen[key] = seen
			end

			local cell = {
				surface = drag.surface,
				cellX = cellX,
				cellZ = cellZ,
				footX = footX,
				footZ = footZ,
				turns = turns,
				cframe = cframe,
				volume = volume,
				placement = volume * yawCorrection * boxRelative:Inverse(),
				key = key,
				status = "ok",
			}
			if seen.blocked or claimed(cell) then
				cell.status = "blocked"
			else
				paidFor += 1
				if paidFor > affordable then
					cell.status = "unaffordable"
				end
			end
			table.insert(cells, cell)
		end
		return cells
	end

	-- The line as `drag` has dragged it out so far: a ghost on each of its
	-- cells, the strip lit up under them, and the reach drawn round the end of it
	local function dragStep(drag, ray: Ray)
		local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(drag.surface)
		local cells = if surfaceCFrame then dragCells(drag, ray, surfaceCFrame, surfaceSize) else {}
		drag.cells = cells
		preview.Parent = nil
		local dragGhosts = drag.ghosts

		-- Grown or shrunk since last frame, heard (LINE_ADD_SOUND). Not the
		-- drag's first frame, which only sets out from the cell clicked.
		local count = #cells
		if canLine and drag.count and count ~= drag.count then
			InstantSound.play(if count > drag.count then LINE_ADD_SOUND else LINE_REMOVE_SOUND, { gap = LINE_SOUND_GAP })
		end
		drag.count = count

		for index, cell in cells do
			local ghost = dragGhosts[index]
			if not ghost then
				ghost = newGhost()
				dragGhosts[index] = ghost
			end
			if ghost.key ~= cell.key then
				ghost.key = cell.key
				placeGhost(ghost, cell)
			end
			if ghost.model.Parent ~= workspace then
				ghost.model.Parent = workspace
			end
			if cell.status == "ok" then
				tintGhost(ghost, VALID_COLOR, gridOverlay.HIGHLIGHT_COLOR)
			elseif cell.status == "blocked" then
				tintGhost(ghost, INVALID_COLOR, gridOverlay.BLOCKED_COLOR)
			else
				tintGhost(ghost, UNAFFORDABLE_COLOR, UNAFFORDABLE_COLOR)
			end
		end
		for index = #cells + 1, #dragGhosts do
			local ghost = dragGhosts[index]
			ghost.model.Parent = nil
			ghost.key = nil
		end

		local first, last = cells[1], cells[#cells]
		if not first then
			-- Nothing in the line, but the grid stays while a defence is
			-- carried (showNearestGrid)
			if drag.surface then
				overlay:Update(drag.surface)
			else
				showNearestGrid()
			end
			placeRangeRing(nil)
			return
		end
		-- The grid follows the end of the line; its cells are the ghosts' own
		overlay:Update(drag.surface)
		overlay:Focus(last.cellX, last.cellZ)

		placeRangeRing(last.cframe)
		rangeRing:setBlocked(last.status ~= "ok")
	end

	--[=[
		Let go: what of the line can go down does -- the first now, the rest
		after it, each as the one before lands. A click is a line of one.

		With the hands taken already -- a line still going down, this carry
		thrown, or `queueOnly` (it has only just come into them) -- all of it
		goes on the end of what is still to go instead, its ghosts faint with
		the rest of the line's.
	]=]
	local function commit(queueOnly: boolean?)
		local started = ownDrag()
		if not started then
			return
		end
		activeDrag = nil

		local cells = started.cells or { started.anchor }
		local queue = {}
		local refusal = nil
		for index, cell in cells do
			local ghost = started.ghosts[index]
			if cell.status == "ok" then
				-- Its ghost stays, fainter, until its turn comes
				if ghost then
					started.ghosts[index] = nil
					cell.ghost = ghost.model
					for _, part in ghost.parts do
						part.Transparency = math.max(part.Transparency, LINE_QUEUED_TRANSPARENCY)
					end
				end
				table.insert(queue, cell)
			elseif not refusal then
				refusal = cell.status
			end
		end
		for _, ghost in started.ghosts do
			ghost.model:Destroy()
		end

		if #queue == 0 then
			notifyError(if refusal == "unaffordable"
				then "Not enough money!"
				elseif refusal == "blocked" then "Something is already there! Pick a free spot."
				else "You can't place it there!")
			return
		end

		if queueOnly or stopped or inFlight or placedHere or line ~= nil then
			-- Shown waiting its turn, as the line's others are -- a click let go
			-- before a frame had dragged it has no ghost yet
			for _, cell in queue do
				if not cell.ghost then
					local ghost = newGhost()
					placeGhost(ghost, cell)
					tintGhost(ghost, VALID_COLOR, gridOverlay.HIGHLIGHT_COLOR)
					for _, part in ghost.parts do
						part.Transparency = math.max(part.Transparency, LINE_QUEUED_TRANSPARENCY)
					end
					ghost.model.Parent = workspace
					cell.ghost = ghost.model
				end
			end
			if line and line.key == defenceKey then
				table.move(queue, 1, #queue, #line.cells + 1, line.cells)
			else
				endLine()
				-- Carried on here once the hands are free -- or, this carry over,
				-- by the next one bought (watchLine)
				line = { key = defenceKey, cells = queue, claimedBy = if stopped then nil else token }
				if stopped then
					watchLine(line)
				end
			end
			return
		end

		-- The first goes now, and its ghost with it: the throw shows it from here
		local first = table.remove(queue, 1)
		if first.ghost then
			first.ghost:Destroy()
			first.ghost = nil
		end
		if #queue > 0 then
			endLine()
			line = { key = defenceKey, cells = queue, claimedBy = token }
		end
		place(first)
	end

	-- The next of the line, the hands free for it: the first of what is left
	-- that can still go down -- on the grid, in reach and not taken since. Any
	-- before it that cannot are skipped, their ghosts gone with them.
	local function continueLine()
		local root = LocalPlayer.Character and LocalPlayer.Character.PrimaryPart
		while line and #line.cells > 0 do
			local cell = table.remove(line.cells, 1)
			if cell.ghost then
				cell.ghost:Destroy()
				cell.ghost = nil
			end

			local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(cell.surface)
			local cframe = surfaceCFrame
				and PlacementGrid.toWorld(surfaceCFrame, surfaceSize, cell.cellX, cell.cellZ, cell.footX, cell.footZ)
			if
				cframe
				and root
				and (cframe.Position - root.Position).Magnitude <= PlacementGrid.PLACE_RANGE
				and not isBlocked(cell.volume, cell.surface)
			then
				if #line.cells == 0 then
					endLine()
				end
				place(cell)
				return
			end
		end
		endLine()
	end

	-- Neither the preview nor the player should block the aim ray -- nor
	-- anything already standing on the grid (placed defences and totems,
	-- server parts and visuals alike) or carried over someone's head: the
	-- ray goes through them to the surface, so a cell behind or under a
	-- defence can still be aimed at. Whether the cell is free is the
	-- blocker check's business, not the aim's.
	local function refreshAimFilter()
		local aimIgnore = { preview }
		if LocalPlayer.Character then
			table.insert(aimIgnore, LocalPlayer.Character)
		end
		for _, name in AIM_THROUGH_FOLDERS do
			local folder = workspace:FindFirstChild(name)
			if folder then
				table.insert(aimIgnore, folder)
			end
		end
		aimParams.FilterDescendantsInstances = aimIgnore
	end

	-- The aim through `point` on `camera`'s viewport, steadied against the
	-- throw's kick and lean so the cell under it holds still while the last
	-- one is thrown (stableAim), and where it meets the world
	local function aimRay(camera: Camera, point: Vector2): (Ray, RaycastResult?)
		local ray = stableAim.ray(camera, point.X, point.Y)
		return ray, workspace:Raycast(ray.Origin, ray.Direction * AIM_DISTANCE, aimParams)
	end

	--[=[
		What the aim along `ray`, meeting the world at `hit`, aims at: the
		surface to show the grid of, or nil; and the cell to place on, with
		everything a placement there needs -- or nil, and why ("far", out of
		reach; "assist", kept to the tutorial's squares and not on the next of
		them; "nowhere", off any surface or over its edge). Near enough one of
		the tutorial's squares -- `held`, the one it was on, a little further
		off (see the assist) -- that one, whatever the aim is on: which, the
		fourth thing returned.
	]=]
	local function aimFrom(ray: Ray, hit: RaycastResult?, held: number?): (Instance?, any, string, number?)
		local surface = hit and PlacementGrid.findSurface(hit.Instance, hasPlacementTag)
		local surfaceCFrame, surfaceSize = nil, nil

		-- Near enough one of the tutorial's squares, that one, whatever the aim
		-- is on (see the assist)
		local assisted = nil
		local assistCFrame, assistSize = assistFrame()
		if assistCFrame then
			local acrossX, acrossZ = PlacementGrid.footprintCells(previewSize, turns)
			if acrossX == 1 and acrossZ == 1 then
				-- Strict, the next of them only
				local only = if assist.strict then assistNext() else nil
				if only or not assist.strict then
					assisted = assistNearest(ray, assistCFrame, assistSize, held, only, only)
				end
			end
		end
		if assisted then
			surface = assist.surface
			surfaceCFrame, surfaceSize = assistCFrame, assistSize
		elseif assist and assist.strict then
			-- Kept to the tutorial's squares, and not on the next of them:
			-- nowhere to put it, no grid, and a click says where
			return nil, nil, "assist", nil
		elseif surface then
			surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(surface)
		end
		if not surfaceCFrame then
			return nil, nil, "nowhere", nil
		end

		-- How many cells the defence covers as it is currently turned. The
		-- snap works off this, not off a single cell, so a wide defence sits
		-- flush on the grid rather than straddling it.
		local footX, footZ = PlacementGrid.footprintCells(previewSize, turns)

		local cellX, cellZ
		if assisted then
			local cell = assist.cells[assisted]
			cellX, cellZ = cell.x, cell.z
		else
			cellX, cellZ = PlacementGrid.toCell(surfaceCFrame, surfaceSize, hit.Position, footX, footZ)
		end
		local cframe = PlacementGrid.toWorld(surfaceCFrame, surfaceSize, cellX, cellZ, footX, footZ)
		if not cframe then
			-- Over its edge: the grid, but nothing to place on
			return surface, nil, "nowhere", assisted
		end

		-- Out of reach is nothing to show, not something shown as refused:
		-- past the limit the grid and the preview go away entirely, the same
		-- as aiming off a surface. Measured from the cell rather than the aim
		-- point, which is what the server measures.
		local root = LocalPlayer.Character and LocalPlayer.Character.PrimaryPart
		if not root or (cframe.Position - root.Position).Magnitude > PlacementGrid.PLACE_RANGE then
			return nil, nil, "far", assisted
		end

		-- The volume the defence occupies: exactly the part the server will
		-- stand there (same maths), and what is tested for being in the way --
		-- not the pivot, which on an off-centre model is a different box.
		local volumeCFrame = PlacementGrid.volumeCFrame(cframe, turns, previewSize)

		local aimed = {
			surface = surface,
			cellX = cellX,
			cellZ = cellZ,
			cframe = cframe,
			footX = footX,
			footZ = footZ,
			assistIndex = assisted,
			-- Laid over that volume the way the placed model is laid over the
			-- server's part (PlacedDefenceController's alignToPart): its box
			-- centred on it, turned by the model's Orientation correction.
			-- Placing the pivot on the cell instead put any model whose pivot
			-- is off its middle somewhere other than where it then landed.
			placement = volumeCFrame * yawCorrection * boxRelative:Inverse(),
			-- Handed to the click with the turn, so the placement uses these
			-- rather than recomputing them and losing the rotation -- and the
			-- volume is where the throw aims before the server has said
			volume = volumeCFrame,
			turns = turns,
		}
		-- Red when something is already standing there, or one already on its
		-- way down will -- and only that. Being out of reach is handled above
		-- by showing nothing at all, so red always means the same one thing.
		-- Recorded here so the click refuses too, rather than only looking
		-- wrong.
		aimed.blocked = isBlocked(volumeCFrame, surface) or claimed(aimed)
		return surface, aimed, "nowhere", assisted
	end

	trove:Connect(RunService.RenderStepped, function()
		-- Its carry over: left as it was, for the next one bought to take over
		if stopped then
			return
		end

		-- Turned as the tutorial's squares are, while it draws the aim onto
		-- them (see the assist); and which of them are on their way down
		if assist and assist.turns then
			turns = assist.turns
		end
		refreshPending()

		-- Carrying on a line laid in one drag: the next of it the moment the
		-- hands are free -- and aimed, and laid out further, all the while
		if line and line.claimedBy == token and not inFlight and not placedHere and playThrow.ready(LocalPlayer) then
			continueLine()
		end

		refreshAimFilter()

		local camera = workspace.CurrentCamera
		if not camera then
			return
		end

		-- What aims: on a touch screen, the finger on the grid once it is a
		-- line -- and with none, there is nothing to place, only the grid to
		-- show (idle); or the mouse; with neither, the middle, where the dot
		-- stands
		local finger = touchInput
		local aiming = finger ~= nil and not lifted(finger) and touchPhase == "pressed"
		-- Held still on the grid and not a line yet (LINE_HOLD): a green ghost
		-- grows out of the cell under it for as long as the hold takes
		local growing = finger ~= nil and not lifted(finger) and touchPhase == "waiting"
		if not growing then
			growTo(1)
		end
		local idle = not aiming and not growing and onTouchScreen()
		local point = if (aiming or growing) and finger
			then fingerPoint(finger)
			elseif UserInputService.MouseEnabled then UserInputService:GetMouseLocation()
			else camera.ViewportSize / 2
		local ray, hit = aimRay(camera, point)
		-- How far off the dot's aim lands, so the dot can sit right on it -- a
		-- finger's aim is not the dot's
		if not aiming and not growing then
			stableAim.landed(ray.Origin, if hit then hit.Position else nil)
		end

		-- Holding the click: the line it is dragging out, instead of one cell
		local dragging = ownDrag()
		if dragging then
			if not idle then
				dragStep(dragging, ray)
			end
			assistNow.aimed = nil
			assistNow.from = if dragging.assistTo then dragging.assistIndex else nil
			assistNow.to = dragging.assistTo
			return
		end
		assistNow.aimed, assistNow.from, assistNow.to = nil, nil, nil

		local surface, aimed, problem, assisted = aimFrom(ray, hit, lastAssisted)
		lastAssisted = assisted
		aimProblem = problem

		-- The hold growing: the ghost, green, from next to nothing to its whole
		-- size as the hold reaches LINE_HOLD -- only where one may go down;
		-- nothing where it may not. Not placing yet: a tap still places on its
		-- own let go, and a drag is still the camera.
		if growing then
			current = nil
			placeRangeRing(nil)
			if not aimed or aimed.blocked then
				-- No ghost, but the grid stays (showNearestGrid)
				preview.Parent = nil
				if aimed then
					overlay:Update(surface)
					overlay:Focus(aimed.cellX, aimed.cellZ)
				else
					showNearestGrid()
				end
				return
			end
			overlay:Update(surface)
			overlay:Highlight(aimed.cellX, aimed.cellZ, aimed.footX, aimed.footZ)
			overlay:SetBlocked(false)
			local held = math.clamp((os.clock() - touchAt) / LINE_HOLD, 0, 1)
			local share = GROW_FROM + (1 - GROW_FROM) * held
			growTo(share)
			preview.Parent = workspace
			preview:PivotTo(grownPlacement(aimed, share))
			tint(VALID_COLOR)
			return
		end

		if idle then
			-- Nothing to place until a finger is down: only the grid, round
			-- where the last one was let go a moment ago, or round the middle
			current = nil
			preview.Parent = nil
			placeRangeRing(nil)
			local recent = lastTouched
			if recent and os.clock() - recent.at < TOUCH_FOCUS_HOLD then
				overlay:Update(recent.surface)
				overlay:Focus(recent.cellX, recent.cellZ)
			elseif aimed then
				overlay:Update(surface)
				overlay:Focus(aimed.cellX, aimed.cellZ)
			else
				-- Never gone with a defence carried: round the nearest of it
				showNearestGrid()
			end
			return
		end

		current = aimed

		-- The grid of the surface aimed at -- only rebuilt when that changes,
		-- not every frame -- and never gone while a defence is carried: aimed
		-- off every surface, or out of reach, round the nearest of it
		-- (showNearestGrid)
		if surface then
			overlay:Update(surface)
		else
			showNearestGrid()
		end

		-- The range disc follows the footprint, and goes with the preview
		placeRangeRing(if aimed then aimed.cframe else nil)

		if not aimed then
			-- Off a surface, past its edge, or out of reach
			preview.Parent = nil
			return
		end

		overlay:Highlight(aimed.cellX, aimed.cellZ, aimed.footX, aimed.footZ)

		preview.Parent = workspace
		preview:PivotTo(aimed.placement)

		-- Over one of its own kind: its barrel turned the way that one is aiming
		local alike = turret and standingAlike(aimed.volume)
		poseTurret(
			aimed.placement,
			if alike then aimingOf(PlacedDefenceController:GetModel(alike)) else nil,
			alike ~= nil and alike:GetAttribute("Defence") == MORTAR
		)

		assistNow.aimed = aimed.assistIndex
		assistNow.blocked = aimed.blocked
		tint(if aimed.blocked then INVALID_COLOR else VALID_COLOR)
		overlay:SetBlocked(aimed.blocked)
		rangeRing:setBlocked(aimed.blocked)
	end)

	-- Turned a quarter (the R key). Wrapped so it stays one of the four turns
	-- the server accepts, and remembered as it is turned rather than only on a
	-- successful place, so lining a defence up and then thinking better of it
	-- still leaves the next one facing the way that was chosen.
	local function rotate()
		-- Not while the tutorial's squares turn it (see the assist)
		if assist and assist.turns then
			return
		end
		turns = (turns + 1) % PlacementGrid.TURNS
		lastTurns[defenceKey] = turns
	end

	-- A line called off: one still being dragged out goes with nothing placed,
	-- and one going down stops where it is -- the one already in the air still
	-- lands. The defence stays in the hands (the X key, or the Drop button
	-- while there is a line: lining). A finger laying it is done with: let
	-- go, it places nothing.
	local function callOff()
		if ownDrag() then
			if activeDrag == touchDrag then
				dropTouch()
			end
			dropDrag()
		elseif line and line.claimedBy == token then
			endLine()
		end
	end

	-- Nothing to place on where it was aimed: said why ("far", or anything
	-- else), to a click or a tap
	local function refuse(problem: string?)
		local why = problem or aimProblem
		local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
		notifyError(
			if why == "far"
				then "Too far away! Walk closer to place it."
				elseif why == "assist" and assist and assist.refusal then assist.refusal
				elseif touchOnly then "You can't place it there! Tap a building spot."
				else "You can't place it there! Aim at a building spot."
		)
	end

	-- Pressed on `aimed` -- the click on the cell under the mouse, or a finger
	-- (`finger`) on the one under it: touchPress. Held, the start of a line
	-- dragged out from there; let go, it goes down (release, commit). Let go
	-- where it was pressed, it is the one cell.
	local function press(aimed, finger: boolean?)
		-- A line still going down takes more: what this lays goes on the end of
		-- it (commit)
		if not aimed then
			refuse()
			return
		end

		-- Held, the start of a line dragged out from here; let go, it goes down
		-- (commit). Released where it was pressed, it is the one cell.
		dropDrag()
		activeDrag = {
			key = defenceKey,
			surface = aimed.surface,
			cellX = aimed.cellX,
			cellZ = aimed.cellZ,
			-- Set out from one of the tutorial's squares: along them (assistAlong)
			assistIndex = aimed.assistIndex,
			-- A finger's: one laid at a time follows it (dragCells)
			finger = finger == true,
			-- What goes down if it is let go before a frame has dragged it
			anchor = {
				surface = aimed.surface,
				cellX = aimed.cellX,
				cellZ = aimed.cellZ,
				footX = aimed.footX,
				footZ = aimed.footZ,
				turns = aimed.turns,
				cframe = aimed.cframe,
				volume = aimed.volume,
				placement = aimed.placement,
				status = if aimed.blocked then "blocked" elseif spare() < 1 then "unaffordable" else "ok",
			},
			ghosts = {},
			blockedSeen = {},
		}
	end

	-- Let go: what was pressed goes down
	local function release()
		if ownDrag() then
			commit()
		end
	end

	-- What is under the finger `input`: the surface, the cell (or nil) and why
	-- not, as aimFrom tells
	local function underFinger(input: InputObject): (Instance?, any, string, number?)
		local camera = workspace.CurrentCamera
		if not camera then
			return nil, nil, "nowhere", nil
		end
		refreshAimFilter()
		local ray, hit = aimRay(camera, fingerPoint(input))
		return aimFrom(ray, hit, nil)
	end

	-- Whether a finger landing (touchBegan, with this preview up) came down on
	-- the grid: on a cell there is to place on
	local function onGrid(input: InputObject): boolean
		if stopped then
			return false
		end
		local _, aimed = underFinger(input)
		return aimed ~= nil
	end

	-- Pressed on the cell under the finger `input`, as the click is on the one
	-- under the mouse -- true; or nothing there, and false and why. Let go
	-- between this carry and the next it goes onto the line, as the click's
	-- does (commit).
	local function touchPress(input: InputObject): (boolean, string?)
		local _, aimed, problem = underFinger(input)
		if not aimed then
			return false, problem
		end
		press(aimed, true)
		return true, nil
	end

	-- A finger the camera had, let go on the spot (a tap that missed the
	-- grid): told why nothing went down
	local function tapOff(input: InputObject)
		if stopped then
			return
		end
		-- One on an upgrade panel's sign is the sign's: it presses it
		-- (UpgradePanel), and has missed nothing here
		if UpgradePanel.isTapOnSign(input.Position) then
			return
		end
		local _, aimed, problem = underFinger(input)
		if not aimed then
			refuse(problem)
		end
	end

	trove:Connect(UserInputService.InputBegan, function(input, processed)
		if processed or stopped then
			return
		end
		if input.KeyCode == ROTATE_KEY then
			rotate()
		elseif input.KeyCode == Enum.KeyCode.X then
			-- The same key is the Drop button's, which leaves the defence alone
			-- while there is a line (lining): let go a frame later, or the Drop
			-- button, hearing the key after this, would find no line and drop it
			task.defer(callOff)
		elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
			-- Not with a totem in hand and the dot on something to use: the
			-- click is the hold on that (PromptHighlightController)
			if LocalPlayer:GetAttribute(PROMPT_CLICK_ATTRIBUTE) ~= true then
				press(current)
			end
		end
	end)

	-- Let go wherever it is, over the screen's buttons too -- and between this
	-- carry ending and the next one taking over, while it is still up
	-- (leaveUp), onto the end of the line
	trove:Connect(UserInputService.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			release()
		elseif input == touchInput then
			local phase, pressed = touchPhase, touchDrag
			dropTouch()
			if phase ~= "pressed" then
				-- Not a line yet, and let go where it came down: a tap -- the one
				-- defence under it, pressed and let go on the spot
				if phase == "spent" or (input.Position - touchFrom).Magnitude > TAP_SLOP then
					return
				end
				local placed, problem = touchPress(input)
				if not placed then
					refuse(problem)
					return
				end
				pressed = activeDrag
			end
			local drag = ownDrag()
			if drag and drag == pressed then
				-- The grid stays round where it was let go, a moment (idle)
				local last = if drag.cells then drag.cells[#drag.cells] else drag.anchor
				if last then
					lastTouched = { surface = last.surface, cellX = last.cellX, cellZ = last.cellZ, at = os.clock() }
				end
				release()
			end
		end
	end)

	-- This preview's controls, while it is up: the Drop button calls a line off
	-- with it (lining), and a finger landing asks it what it landed on
	-- (touchBegan) -- every finger on a touch screen asked, from now until
	-- this is stopped (TOUCH_ACTION)
	local controls = { callOff = callOff, onGrid = onGrid, touchPress = touchPress, tapOff = tapOff }
	live = controls
	if UserInputService.TouchEnabled then
		ContextActionService:BindActionAtPriority(
			TOUCH_ACTION,
			onTouchAction,
			false,
			TOUCH_PRIORITY,
			Enum.UserInputType.Touch
		)
	end

	-- Taking over from the one bought before this, if that one ended mid-line:
	-- what it left up comes down now this is up, and a drag it had under way
	-- goes on here -- or goes onto the line now, if it was let go in between
	-- (the click, or the finger, no longer held). Queued rather than thrown:
	-- the hands have only just been filled.
	clearLeftover()
	local fingerDown = touchInput ~= nil and not lifted(touchInput)
	if activeDrag and activeDrag.key ~= defenceKey then
		dropDrag()
	elseif
		activeDrag and not (UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) or fingerDown)
	then
		commit(true)
	end

	return function()
		stopped = true
		-- Nothing aimed or dragged here any more, as the assist goes
		assistNow.aimed, assistNow.from, assistNow.to = nil, nil, nil
		if live == controls then
			live = nil
			ContextActionService:UnbindAction(TOUCH_ACTION)
		end
		-- A line this was carrying on goes on with the next one bought, if that
		-- comes (watchLine)
		if line and line.claimedBy == token then
			line.claimedBy = nil
			watchLine(line)
		end
		-- Put down with the next one already being bought: left up, still, for
		-- that one to take over -- a line going on, a drag under way and all --
		-- rather than the grid and the ghost blinking out between the two
		if canLine and LocalPlayer:GetAttribute(AWAITING_REBUY_ATTRIBUTE) then
			leaveUp(trove)
			return
		end
		-- Nothing coming after it: a drag under way goes with it
		if ownDrag() then
			dropDrag()
		end
		trove:Destroy()
	end
end

-- Called as a function to start a preview (above), and asked whether a line is
-- being dragged out or going down: the Drop button's middle click is this
-- one's to call the line off with, then (controls().callOff), and drops
-- nothing. Its squares' clicks are made and fetched ahead (preload), so even
-- the first is at once.
return setmetatable({
	lining = function(): boolean
		return activeDrag ~= nil or line ~= nil
	end,
	preload = function()
		InstantSound.preload({ LINE_ADD_SOUND, LINE_REMOVE_SOUND })
	end,
	-- The tutorial's squares the aim is drawn onto, or nil to let go of them
	-- (see the assist)
	setAssist = function(value)
		assist = value
		if not value then
			assistNow.aimed, assistNow.from, assistNow.to = nil, nil, nil
			table.clear(assistNow.pending)
		end
	end,
	-- What the preview is doing with them, this frame (see the assist)
	assistState = function()
		return assistNow
	end,
	controls = function()
		return live
	end,
}, {
	__call = function(_, template: Model, onPlaced: (() -> ())?)
		return start(template, onPlaced)
	end,
})
