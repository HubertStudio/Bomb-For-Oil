--!nonstrict

--[=[
	The barrels sold onto the train, standing on its sell platform's slots (the
	user, 12-02: "i want that the barrels sold, to be stacked on the TrainSell
	taged model ... when night comes, the train goes away with all that
	barrels and when day comes, the train comes free load") -- and, the same
	way, the sacks of bones sold onto the last train's BonesSell platform
	(the user, 12-02: "use the actual grinding machine animations and the new
	stacking system for barrels to sell bones"): two kinds of cargo (Cargo),
	each its own platform, count (TrainCargo, TrainBoneCargo) and look.

	How many there are is the server's, one count for everybody (TrainCargo on
	workspace, TrainService; none again as each day's train sets off): the
	first sold on the first slot, and so on. This draws them on the platform
	of the train drawn (trainSell), welded to the train's root part -- the one
	TrainController moves -- so they leave with it at night.

	The slots (slotsOf), in turn: the platform's parts with "slot" in their
	name; else a set of see-through parts alike in it, or in the train over
	it -- the red cubes the user placed; else laid out on its deck, as many
	as fit along and across, ten high (the user's picture: ten along, three
	across, ten high; the first try found no slot parts in the user's
	platform, Tanker2 -- its frame, lights and bogies -- 12-02). Slot parts
	are hidden. Filled a layer at a time from the bottom up, each from the
	middle of the wagon outward. A barrel stands upright in the middle of
	its slot, square to the train, no bigger than fits a slot part. More
	sold than there are slots: those are not drawn.

	A barrel a sale brings is drawn by the sale (BarrelSell) and handed over
	as it lands; one the server says is there with nothing bringing it --
	sold out of sight, a player joining -- is put straight on its slot.

	  TrainCargoController:Catch(player, carried, first)
	      `player`'s barrels in hand sold: thrown onto the slots from
	      `first` on (BarrelSoldTo, from the server)
	  TrainCargoController:Rise(player, models, first, layers?)
	      the stacker's sold (StackSoldTo): down into the ground, up into the
	      slots from `first` on -- top layer first, a layer at a time, given
	      the layer each stood on
	  Both take the models over and return true; false, leaving them alone,
	  when there is no free slot for each.
	  TrainCargoController:SackTarget(place)
	      what the local player's sack is thrown onto (BoneGrind.windUp's
	      `onto`): the next slot until the server says `place()`
	  TrainCargoController:HoldSack(place)
	      that slot kept for it until it lands
	  TrainCargoController:BonesFloor() -> (CFrame?, Vector2?, BasePart?)
	      the floor the sacks stand on the middle of -- for the board over
	      it (BonesBoardController)
	A sack someone else sells is thrown by them onto its slot here, as the
	grinder throws one (BoneGrind.play), when they stand near enough.

	Built once the train has stopped growing: a level-up's new train grows in
	from nothing (playUpgradeSwap), and its slots are measured at full size.
]=]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BarrelSell = shared("BarrelSell")
local BoneGrind = shared("BoneGrind")
local Observers = shared("Observers")
local trainSell = shared("trainSell")

local LocalPlayer = Players.LocalPlayer

local CARGO_ATTRIBUTE = "TrainCargo"
-- The bones: the last train's platform, how many sacks are on it, and who
-- sold the newest (TrainService)
local BONES_TAG = "BonesSell"
local BONE_CARGO_ATTRIBUTE = "TrainBoneCargo"
local BONE_SELLER_ATTRIBUTE = "BoneCargoBy"
-- Someone else's sack is seen thrown from no further than this from its slot,
-- in studs (the platform's Sell prompt reaches 60); further, it is only there
local BONE_THROW_REACH = 80

-- What a slot part (or the model or folder holding it) has in its name
local SLOT_WORD = "slot"
-- Slots whose middles are this close in height are one layer
local LAYER_TOLERANCE = 0.5

-- See-through, as the user's red slot cubes are (12-02): a set of at least
-- MARKERS_MIN parts this see-through and the same size -- to SIZE_STEP --
-- none of them more than MARKER_MAX_BARRELS barrels across, marks the slots
local SEE_THROUGH_MIN, SEE_THROUGH_MAX = 0.05, 0.95
local MARKERS_MIN = 4
local SIZE_STEP = 0.1
local MARKER_MAX_BARRELS = 2.5
-- Looked for in the train over the platform, this far past its edges
local OVER_MARGIN = 2

-- With no slot parts at all: laid out on the platform's deck, a barrel's
-- width and DECK_GAP apart, as many as fit along and across it, DECK_LAYERS
-- high -- the user's picture (12-02): three across, ten high, a gap between
-- each. Never out at its ends: a barrel's edge is kept END_MARGIN from each
-- end of the wagon, SIDE_MARGIN from its sides -- once the middle of a layer
-- is full, the next goes on top (the user, 12-02: "you should starting to
-- stack on top of the already placed barrels, when this happens (the next
-- barrel is at the margin of the TrainSell)"). On Tanker2 (44 x 13.8 studs,
-- measured off the place; a barrel 3.17 across) that is eight along by
-- three across: the ten first laid out, less the two at its ends.
local DECK_GAP = 1.2
local DECK_LAYERS = 10
local END_MARGIN = 3
local SIDE_MARGIN = 0.5
-- The bones' platform takes only SACK_ROWS rows of SACK_PER_ROW sacks, each
-- row across it, in its middle -- stacked up from there, DECK_LAYERS high
-- (the user, 12-02: "i want to have only 2 rows (of 3 sacks) in the middle
-- of it so this never happens": the first sack had gone to its far end,
-- against the next wagon's tank)
local SACK_ROWS = 2
local SACK_PER_ROW = 3
-- Their middle is the middle of its floor -- what is seen of the BonesSell
-- model to stand things on -- not of all its model reaches: that measured 84
-- studs long (12-02), and its middle was not the platform's (the user: "bro
-- in the middle of the BonesSell taged model"). The floor is the biggest
-- stretch at one height, facing up, that rays dropped FLOOR_STEP apart find
-- on it -- thin strips along it (a rim, a stripe) not counted.
local FLOOR_STEP = 1
local FLOOR_UP = 0.9
local FLOOR_TOLERANCE = 0.3

-- A barrel the server says is on the train, with nothing bringing it, is put
-- straight on its slot this long after: time for the sale to start
local SPAWN_GRACE = 0.4
-- A slot a sale is bringing a barrel to is held for it this long at most
local INCOMING_HOLD = 6

-- The train steady once its size has not changed for this many frames; built
-- after this long at the most whatever it is doing
local STEADY_FRAMES = 5
local STEADY_WAIT = 6

-- The barrel as players carry it (PetrolController)
local function barrelTemplate(): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Barrel")
	local template = folder and folder:FindFirstChild("Barrel")
	return if template and template:IsA("Model") then template else nil
end

-- Whether `part` is one of `platform`'s slots: "slot" in its name, or in the
-- name of what holds it inside the platform
local function isSlot(part: Instance, platform: Instance): boolean
	local node: Instance? = part
	while node and node ~= platform do
		if string.find(string.lower(node.Name), SLOT_WORD, 1, true) then
			return true
		end
		node = node.Parent
	end
	return false
end

-- The train drawn that `platform` is on: the model TrainController marks
local function trainOf(platform: Instance): Model?
	local node: Instance? = platform
	while node and node ~= workspace do
		if node:IsA("Model") and node:GetAttribute(trainSell.LIVE_ATTRIBUTE) == true then
			return node
		end
		node = node.Parent
	end
	return nil
end

-- The part the train moves by: TrainController's visual part, found the same
-- way
local function rootOf(train: Model): BasePart?
	return train.PrimaryPart or train:FindFirstChildWhichIsA("BasePart")
end

-- Waits for `train` to stop growing or shrinking, while `alive()`
local function waitSteady(train: Model, alive: () -> boolean)
	local last, same, since = train:GetScale(), 0, os.clock()
	while alive() and same < STEADY_FRAMES and os.clock() - since < STEADY_WAIT do
		RunService.Heartbeat:Wait()
		local scale = train:GetScale()
		if scale == last then
			same += 1
		else
			same, last = 0, scale
		end
	end
end

--[=[
	The train's own axes, level: at its root, facing the way the root faces
	turned flat. Barrels stand upright in it, square to the train, and its
	length is along its X or Z. (The root itself may lie any way round: a
	mesh brought in on its side.)
]=]
local function levelFrame(root: BasePart): CFrame
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-3 then
		local right = root.CFrame.RightVector
		flat = Vector3.new(right.X, 0, right.Z)
	end
	return CFrame.lookAt(root.Position, root.Position + flat.Unit)
end

-- The box `parts` fill, in `frame`'s axes: its lowest and highest corners
local function boxIn(frame: CFrame, parts: { BasePart }): (Vector3, Vector3)
	local lowX, lowY, lowZ = math.huge, math.huge, math.huge
	local highX, highY, highZ = -math.huge, -math.huge, -math.huge
	for _, part in parts do
		local half = part.Size * 0.5
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local corner = part.CFrame:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz))
					local at = frame:PointToObjectSpace(corner)
					lowX, lowY, lowZ = math.min(lowX, at.X), math.min(lowY, at.Y), math.min(lowZ, at.Z)
					highX, highY, highZ = math.max(highX, at.X), math.max(highY, at.Y), math.max(highZ, at.Z)
				end
			end
		end
	end
	return Vector3.new(lowX, lowY, lowZ), Vector3.new(highX, highY, highZ)
end

local function partsIn(instance: Instance): { BasePart }
	local parts = {}
	for _, part in instance:GetDescendants() do
		if part:IsA("BasePart") then
			table.insert(parts, part)
		end
	end
	return parts
end

-- A size as a key, to SIZE_STEP, the same whichever way round across
local function sizeKey(size: Vector3): string
	local across, along = math.min(size.X, size.Z), math.max(size.X, size.Z)
	return ("%d,%d,%d"):format(
		math.round(across / SIZE_STEP),
		math.round(size.Y / SIZE_STEP),
		math.round(along / SIZE_STEP)
	)
end

local function seeThrough(part: BasePart): boolean
	return part.Transparency >= SEE_THROUGH_MIN and part.Transparency <= SEE_THROUGH_MAX
end

--[=[
	The biggest set of slot markers among `parts`: at least MARKERS_MIN
	see-through parts the same size, none more than MARKER_MAX_BARRELS
	barrels across -- the user's red cubes. Nil with none.
]=]
local function markersIn(parts: { BasePart }, barrelSize: Vector3): { BasePart }?
	local biggest = math.max(barrelSize.X, barrelSize.Y, barrelSize.Z) * MARKER_MAX_BARRELS
	local groups = {}
	for _, part in parts do
		local size = part.Size
		if seeThrough(part) and math.max(size.X, size.Y, size.Z) <= biggest then
			local key = sizeKey(size)
			groups[key] = groups[key] or {}
			table.insert(groups[key], part)
		end
	end
	local best = nil
	for _, group in groups do
		if #group >= MARKERS_MIN and (best == nil or #group > #best) then
			best = group
		end
	end
	return best
end

--[=[
	`spots` ({ at = where, in the level frame, and `layer` when laid out on
	a deck }) put in the order they fill: a layer at a time from the bottom;
	in each, from the middle of the train's length outward, then from the
	middle across -- so a few barrels sit in the middle of the wagon, and the
	pile grows from there.
	A layer laid out on a deck is how far up its pile a spot is -- never its
	height, by which a lower patch of the deck, at its far end, filled first
	(12-02); slot parts and markers have none, and a layer is every one within
	LAYER_TOLERANCE of its lowest.
]=]
local function order(spots, middle: Vector3, alongZ: boolean)
	table.sort(spots, function(a, b)
		return a.at.Y < b.at.Y
	end)
	local layer, layerFrom = 0, -math.huge
	for _, spot in spots do
		if spot.layer == nil then
			if spot.at.Y - layerFrom > LAYER_TOLERANCE then
				layer += 1
				layerFrom = spot.at.Y
			end
			spot.layer = layer
		end
		local along = if alongZ then spot.at.Z - middle.Z else spot.at.X - middle.X
		local across = if alongZ then spot.at.X - middle.X else spot.at.Z - middle.Z
		spot.alongKey = math.round(math.abs(along) / LAYER_TOLERANCE)
		spot.acrossKey = math.round(math.abs(across) / LAYER_TOLERANCE)
		spot.along, spot.across = along, across
	end
	table.sort(spots, function(a, b)
		if a.layer ~= b.layer then
			return a.layer < b.layer
		end
		if a.alongKey ~= b.alongKey then
			return a.alongKey < b.alongKey
		end
		if a.acrossKey ~= b.acrossKey then
			return a.acrossKey < b.acrossKey
		end
		if a.along ~= b.along then
			return a.along < b.along
		end
		return a.across < b.across
	end)
end

--[=[
	The floor of a platform made of `parts`: rays dropped FLOOR_STEP apart
	over its box (`low`..`high`, in `level`'s axes); of what they find facing
	up, the biggest stretch at one height -- less its edges, so a thin strip
	running off it (a rim, a stripe along a wagon) is not part of it. Its
	middle, at its height, and how big it is along X and Z. Nil when nothing
	is found facing up.
]=]
local NEIGHBOURS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local function floorOf(level: CFrame, parts: { BasePart }, low: Vector3, high: Vector3): (Vector3?, Vector3?)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = parts
	local drop = Vector3.new(0, -(high.Y - low.Y + 4), 0)
	local columns = math.max(1, math.ceil((high.X - low.X) / FLOOR_STEP))
	local rows = math.max(1, math.ceil((high.Z - low.Z) / FLOOR_STEP))
	local stepX, stepZ = (high.X - low.X) / columns, (high.Z - low.Z) / rows

	-- What each ray finds facing up, and how many find each height
	local heights: { [number]: { [number]: number } } = {}
	local counts: { [number]: number } = {}
	for i = 1, columns do
		heights[i] = {}
		for j = 1, rows do
			local from =
				level:PointToWorldSpace(Vector3.new(low.X + (i - 0.5) * stepX, high.Y + 2, low.Z + (j - 0.5) * stepZ))
			local hit = workspace:Raycast(from, drop, params)
			if hit and hit.Normal.Y >= FLOOR_UP then
				local y = level:PointToObjectSpace(hit.Position).Y
				heights[i][j] = y
				local bin = math.round(y / FLOOR_TOLERANCE)
				counts[bin] = (counts[bin] or 0) + 1
			end
		end
	end

	-- The height most of it is at
	local best, bestCount = nil, 0
	for bin, count in counts do
		local around = count + (counts[bin - 1] or 0) + (counts[bin + 1] or 0)
		if around > bestCount then
			best, bestCount = bin, around
		end
	end
	if not best then
		return nil, nil
	end
	local level0 = best * FLOOR_TOLERANCE
	local function onFloor(i: number, j: number): boolean
		local column = heights[i]
		local y = column and column[j]
		return y ~= nil and math.abs(y - level0) <= FLOOR_TOLERANCE * 1.5
	end
	-- Its edges off: a cell with floor all round it
	local function inside(i: number, j: number): boolean
		return onFloor(i, j) and onFloor(i - 1, j) and onFloor(i + 1, j) and onFloor(i, j - 1) and onFloor(i, j + 1)
	end

	-- The biggest stretch of it, joined up
	local visited: { [number]: boolean } = {}
	local most, box, sumY = 0, nil, 0
	for i = 1, columns do
		for j = 1, rows do
			local key = i * (rows + 1) + j
			if not visited[key] and inside(i, j) then
				visited[key] = true
				local stack = { { i, j } }
				local cells, total = 0, 0
				local minI, maxI, minJ, maxJ = i, i, j, j
				while #stack > 0 do
					local at = table.remove(stack) :: { number }
					local ci, cj = at[1], at[2]
					cells += 1
					total += heights[ci][cj]
					minI, maxI = math.min(minI, ci), math.max(maxI, ci)
					minJ, maxJ = math.min(minJ, cj), math.max(maxJ, cj)
					for _, step in NEIGHBOURS do
						local ni, nj = ci + step[1], cj + step[2]
						local nextKey = ni * (rows + 1) + nj
						if
							ni >= 1
							and ni <= columns
							and nj >= 1
							and nj <= rows
							and not visited[nextKey]
							and inside(ni, nj)
						then
							visited[nextKey] = true
							table.insert(stack, { ni, nj })
						end
					end
				end
				if cells > most then
					most, box, sumY = cells, { minI, maxI, minJ, maxJ }, total
				end
			end
		end
	end
	if not box then
		return nil, nil
	end

	-- Its middle (the edges taken off are as wide each side), and its size
	-- with them
	local minI, maxI, minJ, maxJ = box[1], box[2], box[3], box[4]
	local middle =
		Vector3.new(low.X + (minI + maxI - 1) * 0.5 * stepX, sumY / most, low.Z + (minJ + maxJ - 1) * 0.5 * stepZ)
	return middle, Vector3.new((maxI - minI + 3) * stepX, 0, (maxJ - minJ + 3) * stepZ)
end

--[=[
	Where barrels go on `platform`, on the train `train` moved by `root`, in
	the order they fill: each { frame, scale } -- a barrel's middle, from the
	root, upright and square to the train; and how big it is there (no
	bigger than 1, to fit a slot part). In turn:
	  - its parts with "slot" in their name (or in that of what holds them
	    inside it);
	  - else a set of slot markers (markersIn) in it, or anywhere in the
	    train over it;
	  - else laid out on its deck: a barrel's width and DECK_GAP apart, as
	    many as fit along and across it, DECK_LAYERS high, each column on
	    the deck under it (a ray dropped onto the platform) -- or, given
	    `only`, that many along and across, on the middle of its floor
	    (floorOf), DECK_LAYERS high.
	Slot parts and markers are hidden: they only say where. Its middle and
	its deck are its parts that are seen: an invisible one (a hitbox) is
	neither where it is nor what they stand on.
]=]
local function slotsOf(
	platform: Instance,
	train: Model,
	root: BasePart,
	barrelSize: Vector3,
	only: { along: number, across: number }?
)
	local level = levelFrame(root)
	local width = math.max(barrelSize.X, barrelSize.Z)
	local own = partsIn(platform)
	local seen = {}
	for _, part in own do
		if part.Transparency < 1 then
			table.insert(seen, part)
		end
	end
	if #seen == 0 then
		seen = own
	end
	local low, high = boxIn(level, seen)
	local middle = (low + high) * 0.5
	local alongZ = high.Z - low.Z >= high.X - low.X

	local function finish(spots, sized: boolean): { any }
		order(spots, middle, alongZ)
		local slots = {}
		for _, spot in spots do
			local scale = 1
			local part = spot.part
			if sized and part then
				scale = math.min(
					1,
					math.min(part.Size.X, part.Size.Z) / math.max(width, 1e-3),
					part.Size.Y / math.max(barrelSize.Y, 1e-3)
				)
			end
			table.insert(slots, {
				frame = root.CFrame:ToObjectSpace(level * CFrame.new(spot.at)),
				scale = scale,
			})
			if part then
				part.Transparency = 1
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
			end
		end
		return slots
	end

	local function spotsOf(parts: { BasePart }): { any }
		local spots = {}
		for _, part in parts do
			table.insert(spots, { part = part, at = level:PointToObjectSpace(part.Position) })
		end
		return spots
	end

	-- Named
	local named = {}
	for _, part in own do
		if isSlot(part, platform) then
			table.insert(named, part)
		end
	end
	if #named > 0 then
		return finish(spotsOf(named), true)
	end

	-- Marked: in it, or in the train over it
	local markers = markersIn(own, barrelSize)
	if not markers then
		local over = {}
		for _, part in partsIn(train) do
			if not part:IsDescendantOf(platform) then
				local at = level:PointToObjectSpace(part.Position)
				if
					at.X >= low.X - OVER_MARGIN
					and at.X <= high.X + OVER_MARGIN
					and at.Z >= low.Z - OVER_MARGIN
					and at.Z <= high.Z + OVER_MARGIN
					and at.Y >= low.Y - OVER_MARGIN
				then
					table.insert(over, part)
				end
			end
		end
		markers = markersIn(over, barrelSize)
	end
	if markers then
		return finish(spotsOf(markers), true)
	end

	-- Laid out on its deck, clear of its ends and sides -- or only so many,
	-- on the middle of its floor, all at the floor's height
	local cell = width + DECK_GAP
	local lengthAlong = if alongZ then high.Z - low.Z else high.X - low.X
	local lengthAcross = if alongZ then high.X - low.X else high.Z - low.Z
	local fitAlong = math.max(1, math.floor((lengthAlong - 2 * END_MARGIN + DECK_GAP) / cell))
	local fitAcross = math.max(1, math.floor((lengthAcross - 2 * SIDE_MARGIN + DECK_GAP) / cell))
	local countAlong = if only then only.along else fitAlong
	local countAcross = if only then only.across else fitAcross
	local floorY, floorSize = nil, nil
	if only then
		local found, size = floorOf(level, seen, low, high)
		if found then
			middle = Vector3.new(found.X, middle.Y, found.Z)
			floorY, floorSize = found.Y, size
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = seen
	local drop = high.Y - low.Y + 4
	local spots = {}
	for i = 1, countAlong do
		for j = 1, countAcross do
			local along = (i - (countAlong + 1) * 0.5) * cell
			local across = (j - (countAcross + 1) * 0.5) * cell
			local x = middle.X + (if alongZ then across else along)
			local z = middle.Z + (if alongZ then along else across)
			local deck = floorY
			if not deck then
				local from = level:PointToWorldSpace(Vector3.new(x, high.Y + 2, z))
				local hit = workspace:Raycast(from, Vector3.new(0, -drop, 0), params)
				deck = if hit then level:PointToObjectSpace(hit.Position).Y else high.Y
			end
			for k = 0, DECK_LAYERS - 1 do
				table.insert(spots, { at = Vector3.new(x, deck + (k + 0.5) * barrelSize.Y, z), layer = k + 1 })
			end
		end
	end
	-- Laid out on the middle of its floor: that floor, for what stands over it
	-- (the bones' board, BonesFloor) -- its middle at its height, level, and
	-- how far it reaches along and across
	local floor = nil
	if only then
		local deckY = floorY or (if spots[1] then spots[1].at.Y - barrelSize.Y * 0.5 else high.Y)
		floor = {
			frame = level * CFrame.new(middle.X, deckY, middle.Z),
			size = if floorSize
				then Vector2.new(
					if alongZ then floorSize.Z else floorSize.X,
					if alongZ then floorSize.X else floorSize.Z
				)
				else Vector2.new(lengthAlong, lengthAcross),
		}
	end
	return finish(spots, false), floor
end

--[=[
	One kind of cargo on the train, from `spec`:
	  label      what one is called, for what is printed ("barrel")
	  tag        its platform's tag on the train drawn (TrainSell, BonesSell)
	  attribute  how many there are, on workspace (the server's count)
	  newItem    () -> Model?: a fresh one to stand on a slot
	  onAdded    (previous, count)?: told when the count goes up, before any
	             is put there -- what a sale brings is claimed then
	  deck       { along, across }?: laid out on its deck, only that many
	             along and across, in its middle (slotsOf's `only`)
	Its platform, its slots (slotsOf), what stands on them, and what a sale is
	still bringing.
]=]
local Cargo = {}
Cargo.__index = Cargo

function Cargo.new(spec)
	return setmetatable({
		spec = spec,
		-- The platform drawn on, the train's root part they are welded to and
		-- the slots are measured from, and the folder they stand in
		_platform = nil :: Instance?,
		_root = nil :: BasePart?,
		_folder = nil :: Folder?,
		-- In the order they fill: { frame = from the root, scale }
		_slots = nil,
		-- The floor they are laid out on the middle of, when they are (deck):
		-- { offset = its middle from the root, size = along and across }
		_floor = nil,
		-- One's pivot from its middle, upright (a fresh one's)
		_toPivot = CFrame.identity,
		-- [place] = what stands there
		_shown = {} :: { [number]: Model },
		-- [place] = os.clock() a sale set off for it
		_incoming = {} :: { [number]: number },
		-- How many are on the train, as the server last said
		_count = 0,
	}, Cargo)
end

--[=[
	`model` stood on `place`: sized to its slot, its middle on the slot's,
	and welded to the train's root, so it goes where the train goes. Never in
	anyone's way: no collisions, rays or touches.
]=]
function Cargo:_stand(place: number, model: Model)
	local slot, root, folder = self._slots[place], self._root, self._folder
	if math.abs(model:GetScale() - slot.scale) > 1e-3 then
		model:ScaleTo(slot.scale)
	end
	local toPivot = self._toPivot
	model:PivotTo(root.CFrame * slot.frame * CFrame.new(toPivot.Position * slot.scale) * toPivot.Rotation)

	local parts = {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Massless = true
			part.LocalTransparencyModifier = 0
			table.insert(parts, part)
		end
	end
	model.Parent = folder
	-- Welded where it stands, then let go of: the train carries it from here
	for _, part in parts do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = part
		weld.Parent = part
	end
	for _, part in parts do
		part.Anchored = false
	end
end

-- Every slot the server says has one, drawn -- unless a sale is still
-- bringing it there
function Cargo:_fill()
	local slots, folder = self._slots, self._folder
	if not (slots and folder and folder.Parent and self._root and self._root.Parent) then
		return
	end
	local now = os.clock()
	for place = 1, math.min(self._count, #slots) do
		local since = self._incoming[place]
		if since and now - since > INCOMING_HOLD then
			self._incoming[place] = nil
			since = nil
		end
		if not self._shown[place] and not since then
			local model = self.spec.newItem()
			if model then
				self:_stand(place, model)
				self._shown[place] = model
			end
		end
	end
end

-- One sold, down on `place`: it stays there -- unless the place is taken, or
-- the train it was going to has gone
function Cargo:land(place: number, model: Model)
	self._incoming[place] = nil
	local folder = self._folder
	if
		not (folder and folder.Parent and self._slots and self._slots[place] and self._root and self._root.Parent)
		or self._shown[place]
	then
		model:Destroy()
		return
	end
	self:_stand(place, model)
	self._shown[place] = model
end

-- The count as the server has it now: fewer, the train unloaded (a new
-- day's); more, drawn once a sale has had its moment to claim them
function Cargo:_sync()
	local count = tonumber(workspace:GetAttribute(self.spec.attribute)) or 0
	local previous = self._count
	self._count = count

	if count < previous then
		for place, model in self._shown do
			if place > count then
				model:Destroy()
				self._shown[place] = nil
			end
		end
		for place in self._incoming do
			if place > count then
				self._incoming[place] = nil
			end
		end
	elseif count > previous then
		if self.spec.onAdded then
			local ok, problem = pcall(self.spec.onAdded, previous, count)
			if not ok then
				warn("TrainCargoController:", problem)
			end
		end
		task.delay(SPAWN_GRACE, function()
			self:_fill()
		end)
	end
end

-- Where slot `place` is out in the world, and how big one is there -- nil when
-- there is no such slot, or one is drawn there already
function Cargo:slot(place: number): (CFrame?, number?)
	local slots, root = self._slots, self._root
	if not (slots and root and root.Parent and self._folder and self._folder.Parent) then
		return nil, nil
	end
	local spot = slots[place]
	if not spot or self._shown[place] then
		return nil, nil
	end
	return root.CFrame * spot.frame, spot.scale
end

--[=[
	Where `count` go from slot `first` on, out in the world, and how big each
	is there -- nil when any of them has no free slot (more sold than there
	are, or one drawn there already).
]=]
function Cargo:targets(first: number, count: number): ({ CFrame }?, { number }?)
	if count <= 0 then
		return nil, nil
	end
	local targets, scales = {}, {}
	for index = 1, count do
		local frame, scale = self:slot(first + index - 1)
		if not frame then
			return nil, nil
		end
		targets[index] = frame
		scales[index] = scale
	end
	return targets, scales
end

-- The slots from `first` on held for a sale bringing `count`, or let go again
-- -- `longer`: seconds more than INCOMING_HOLD the sale may take to bring the
-- last of them (a big stack, rising a layer at a time)
function Cargo:hold(first: number, count: number, on: boolean, longer: number?)
	local extra = longer or 0
	local since = os.clock() + extra
	for index = 1, count do
		self._incoming[first + index - 1] = if on then since else nil
	end
	if on then
		-- One the sale never brings is put there anyway, once held long enough
		task.delay(INCOMING_HOLD + extra + 0.1, function()
			self:_fill()
		end)
	end
end

-- The next slot a sale fills: the one after those the server counts
function Cargo:nextPlace(): number
	return self._count + 1
end

-- The train its platform stands on, while there is one
function Cargo:train(): Model?
	return if self._platform then trainOf(self._platform) else nil
end

function Cargo:_teardown()
	if self._folder then
		self._folder:Destroy()
		self._folder = nil
	end
	table.clear(self._shown)
	table.clear(self._incoming)
	self._platform = nil
	self._root = nil
	self._floor = nil
	self._slots = nil
end

-- Set up on `platform`, on the train drawn: its slots, and what the server
-- says is on it
function Cargo:_build(platform: Instance, train: Model)
	self:_teardown()

	local spec = self.spec
	local sample = spec.newItem()
	local root = rootOf(train)
	if not (sample and root) then
		if sample then
			sample:Destroy()
		end
		warn(("TrainCargoController: nothing to draw a %s with, or a train with no parts"):format(spec.label))
		return
	end
	local box, size = sample:GetBoundingBox()
	self._toPivot = box:ToObjectSpace(sample:GetPivot())
	sample:Destroy()

	local slots, floor = slotsOf(platform, train, root, size, spec.deck)

	local folder = Instance.new("Folder")
	folder.Name = "Cargo"
	folder.Parent = platform

	self._platform = platform
	self._root = root
	self._slots = slots
	self._floor = if floor then { offset = root.CFrame:ToObjectSpace(floor.frame), size = floor.size } else nil
	self._folder = folder
	self:_fill()
end

-- Kept up with the server's count, and built on its platform on the train
-- drawn -- once the train stands at its full size, let go of with it (a
-- level-up's new train brings its own)
function Cargo:start()
	Observers.observeAttribute(workspace, self.spec.attribute, function()
		self:_sync()
		return function() end
	end)

	Observers.observeTag(self.spec.tag, function(platform: Instance)
		if not trainSell.isLive(platform) then
			return nil
		end
		local train = trainOf(platform)
		if not train then
			return nil
		end
		local alive = true
		task.spawn(function()
			waitSteady(train, function()
				return alive
			end)
			if alive and platform:IsDescendantOf(workspace) then
				self:_build(platform, train)
			end
		end)
		return function()
			alive = false
			if self._platform == platform then
				self:_teardown()
			end
		end
	end, { workspace })
end

-- ---------------------------------------------------------------------------- the two

-- A barrel to stand on the train: the carried one's look
local function newBarrel(): Model?
	local template = barrelTemplate()
	return if template then template:Clone() else nil
end

-- The grinder machine a sack thrown onto the train is not thrown into
local function noMachine(): Instance?
	return nil
end

local barrels = Cargo.new({
	label = "barrel",
	tag = trainSell.TAG,
	attribute = CARGO_ATTRIBUTE,
	newItem = newBarrel,
})

local sacks
--[=[
	Someone else's bones sold onto the train (the count up, and BoneCargoBy
	saying whose): their sack thrown from where they stand onto the newest
	slot, as the grinder throws it (BoneGrind.play) -- if they are near enough
	the train to be seen doing it. The local player's own is thrown already,
	from their prompt (TrainController): its slot only kept for it here.
]=]
local function bonesAdded(_previous: number, count: number)
	local seller = Players:GetPlayerByUserId(tonumber(workspace:GetAttribute(BONE_SELLER_ATTRIBUTE)) or 0)
	-- The local player's own: their prompt holds its slot, if their throw is
	-- playing (TrainController, HoldSack) -- the answer comes long before the
	-- count's SPAWN_GRACE is up
	if not seller or seller == LocalPlayer then
		return
	end
	local frame = sacks:slot(count)
	local character = seller.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if
		not (frame and root and root:IsA("BasePart"))
		or (root.Position - frame.Position).Magnitude > BONE_THROW_REACH
	then
		return
	end
	sacks:hold(count, 1, true)
	local played = BoneGrind.play(seller, noMachine, {
		slot = function()
			return sacks:slot(count)
		end,
		onLanded = function(model: Model)
			sacks:land(count, model)
		end,
	})
	if not played then
		sacks:hold(count, 1, false)
	end
end

sacks = Cargo.new({
	label = "sack of bones",
	tag = BONES_TAG,
	attribute = BONE_CARGO_ATTRIBUTE,
	newItem = BoneGrind.newSack,
	onAdded = bonesAdded,
	deck = { along = SACK_ROWS, across = SACK_PER_ROW },
})

local TrainCargoController = {}

-- ---------------------------------------------------------------------------- barrels

function TrainCargoController:Catch(player: Player, carried: { Model }, first: number): boolean
	local targets, scales = barrels:targets(first, #carried)
	if not targets then
		return false
	end
	barrels:hold(first, #carried, true)
	local ok = BarrelSell.sellOnto(player, carried, targets, function(index, model)
		barrels:land(first + index - 1, model)
	end, scales)
	if not ok then
		barrels:hold(first, #carried, false)
	end
	return ok
end

function TrainCargoController:Rise(player: Player?, models: { Model }, first: number, layers: { number }?): boolean
	local targets, scales = barrels:targets(first, #models)
	if not targets then
		return false
	end
	-- Up from under the ground at the train: below its lowest point, a
	-- barrel's height under it
	local riseFrom = nil
	local train = barrels:train()
	if train then
		local box, size = train:GetBoundingBox()
		local template = barrelTemplate()
		local height = if template then template:GetExtentsSize().Y else 3.6
		riseFrom = box.Y - size.Y * 0.5 - height
	end
	-- Held as long as the last of a big stack may take to come up: a layer at
	-- a time, each spread over a few seconds (BarrelSell's LAYER_SPREAD)
	local layerCount = 0
	local seen = {}
	for _, layer in layers or {} do
		if not seen[layer] then
			seen[layer] = true
			layerCount += 1
		end
	end
	barrels:hold(first, #models, true, math.max(layerCount, 1) * 3 + #models * 0.05)
	local ok = BarrelSell.riseOnto(player, models, targets, function(index, model)
		barrels:land(first + index - 1, model)
	end, riseFrom, scales, layers)
	if not ok then
		barrels:hold(first, #models, false)
	end
	return ok
end

-- ---------------------------------------------------------------------------- sacks of bones

--[=[
	The local player selling their bones at the BonesSell platform
	(TrainController's prompt): what BoneGrind.windUp is to throw their sack
	onto -- the next slot until the server says which (`place()`), then that
	one, where it is handed over as it lands.
]=]
function TrainCargoController:SackTarget(place: () -> number?)
	return {
		slot = function()
			return sacks:slot(place() or sacks:nextPlace())
		end,
		onLanded = function(model: Model)
			local at = place()
			if at then
				sacks:land(at, model)
			else
				model:Destroy()
			end
		end,
	}
end

--[=[
	The floor of the bones' platform the sacks stand on the middle of, out in
	the world: its middle at its height (level), how far it reaches along the
	train and across it, and the part it moves with (the train's root) -- for
	the board just over it (BonesBoardController). Nil until the platform is
	set up on the train drawn.
]=]
function TrainCargoController:BonesFloor(): (CFrame?, Vector2?, BasePart?)
	local floor, root = sacks._floor, sacks._root
	if not (floor and root and root.Parent) then
		return nil, nil, nil
	end
	return root.CFrame * floor.offset, floor.size, root
end

-- The slot the server put the local player's sack on, kept for it until it
-- lands there
function TrainCargoController:HoldSack(place: number)
	sacks:hold(place, 1, true)
end

function TrainCargoController:onStart()
	barrels:start()
	sacks:start()
end

return TrainCargoController
