--!nonstrict

--[=[
	The ground the barracks' levels have bought (the user, 11-16: each level
	"gives you 3 more lines on the grid (scale Placeble primary part with 15
	studs towards +X axis and scale down ZombiePart primary part with 15 studs
	in the same direction)"; then, the same day, the base's sand scaled "as
	much as you scale the placeble primary part" and the Transition moved
	"towards the scaling position").

	  growBarracksGround(cells)  -> how many lines the defence grid has along
	                                the way it grows, now (nil with no grid)

	`cells` is everything bought so far, not one level's. Everything is set
	from how the map had it, so asking twice for the same total changes
	nothing, and 0 leaves the map as it was.

	The defence grid's pad (the PrimaryPart of each model tagged Placeble)
	grows `cells` cells on its own +X side; its -X side stays where it is. It
	grows by whole cells off a fixed edge, so the grid keeps every cell where
	it was: the margin PlacementGrid.getBounds leaves at each edge comes out
	the same. The defences on it keep their cells, and the new lines come in
	past them.

	The base's sand (the PrimaryPart of each model tagged BaseSand) grows as
	many studs the same way, its far edge staying where it is. The model
	called Transition, the strip that blends that sand into the desert's at
	its edge, is moved as many studs that way, so it stays at that edge.

	The zombies' pad (the PrimaryPart of each model tagged ZombiePart) gives
	up as many studs on the same side. Its edge that faces back along the
	grid's +X moves that way, and its far edge stays where it is. The pad is
	turned in the map (its own X runs along the world's Z), so it is measured
	along whichever of its own axes runs the grid's way. It always keeps at
	least one cell's length, whatever the config asks.

	All of it is changed on the server and replicated. NPCService picks each
	spawn point off the zombie pad as it is at that moment, and the grid is
	measured off its pad wherever it is used (PlacementGrid.getSurfaceFrame).
]=]

local CollectionService = game:GetService("CollectionService")

local PlacementGrid = shared("PlacementGrid")

local ZOMBIE_TAG = "ZombiePart"
local SAND_TAG = "BaseSand"

-- The strip at the base's sand's edge (Workspace.Map.Transition), found by
-- its name: nothing else in the place is called that
local TRANSITION_NAME = "Transition"

-- The least the zombies' pad keeps along the way the grid grows, in studs
local MIN_ZOMBIE_LENGTH = PlacementGrid.CELL_SIZE

--[=[
	[pad] = { size, cframe } as the map had it, taken the first time it is seen,
	and [model] = its pivot as the map had it, the same.

	Held strongly, and written on the part itself too (ORIGINAL_*), read back
	from there before anything is taken. These were weak tables once: the
	collector can take a part's Lua reference while the part still stands, and
	the table forgets it -- so the pad already grown was taken for the map's
	own, and every level grew it again from there, the grid running away (the
	user, 11-20: "i had a huge grid ... i want to be sure that this wont ever
	happen again"). Read off the part, what the map built is never lost, even
	by a map that is a copy of one already grown.
]=]
local original = {}
local originalPivot = {}
local ORIGINAL_SIZE = "GroundOriginalSize"
local ORIGINAL_CFRAME = "GroundOriginalCFrame"
local ORIGINAL_PIVOT = "GroundOriginalPivot"

-- The Transition once it is found. It is looked for until then; the first
-- look is at the server's start, when the map is all the workspace holds
local transition: PVInstance? = nil
local warnedTransition = false

local function padOf(instance: Instance): BasePart?
	if instance:IsA("BasePart") then
		return instance
	end
	if instance:IsA("Model") then
		return instance.PrimaryPart
	end
	return nil
end

local function remember(pad: BasePart)
	local saved = original[pad]
	if saved then
		return saved
	end
	local size, cframe = pad:GetAttribute(ORIGINAL_SIZE), pad:GetAttribute(ORIGINAL_CFRAME)
	if typeof(size) ~= "Vector3" or typeof(cframe) ~= "CFrame" then
		size, cframe = pad.Size, pad.CFrame
		pad:SetAttribute(ORIGINAL_SIZE, size)
		pad:SetAttribute(ORIGINAL_CFRAME, cframe)
	end
	saved = { size = size, cframe = cframe }
	original[pad] = saved
	-- Let go of with the part (a map put back), so the table never grows
	pad.Destroying:Once(function()
		original[pad] = nil
	end)
	return saved
end

-- The strip's pivot as the map had it, kept as the pads' sizes are (remember)
local function rememberPivot(strip: PVInstance): CFrame
	local pivot = originalPivot[strip]
	if pivot then
		return pivot
	end
	local written = strip:GetAttribute(ORIGINAL_PIVOT)
	if typeof(written) == "CFrame" then
		pivot = written
	else
		pivot = strip:GetPivot()
		strip:SetAttribute(ORIGINAL_PIVOT, pivot)
	end
	originalPivot[strip] = pivot
	strip.Destroying:Once(function()
		originalPivot[strip] = nil
	end)
	return pivot
end

--[=[
	Which of `cframe`'s own axes runs closest to `direction` (1 X, 2 Y, 3 Z),
	and that axis in the world, turned to point `direction`'s way.
]=]
local function axisAlong(cframe: CFrame, direction: Vector3): (number, Vector3)
	local axes = { cframe.XVector, cframe.YVector, cframe.ZVector }
	local best, bestDot = 1, 0
	for index, axis in axes do
		local dot = axis:Dot(direction)
		if math.abs(dot) > math.abs(bestDot) then
			best, bestDot = index, dot
		end
	end
	return best, if bestDot < 0 then -axes[best] else axes[best]
end

-- `studs` along one of a part's own axes, as a size
local function along(index: number, studs: number): Vector3
	return Vector3.new(
		if index == 1 then studs else 0,
		if index == 2 then studs else 0,
		if index == 3 then studs else 0
	)
end

local function lengthAlong(size: Vector3, index: number): number
	return if index == 1 then size.X elseif index == 2 then size.Y else size.Z
end

-- Resized first and placed after: the CFrame set last is where it ends up,
-- whatever resizing did to it
local function set(pad: BasePart, size: Vector3, cframe: CFrame)
	if pad.Size ~= size then
		pad.Size = size
	end
	if pad.CFrame ~= cframe then
		pad.CFrame = cframe
	end
end

local function findTransition(): PVInstance?
	if not transition then
		local found = workspace:FindFirstChild(TRANSITION_NAME, true)
		if found and found:IsA("PVInstance") then
			transition = found
		elseif not warnedTransition then
			warnedTransition = true
			warn("growBarracksGround: nothing called " .. TRANSITION_NAME .. " in the workspace to move")
		end
	end
	return transition
end

return function(cells: number): number?
	local studs = math.max(0, math.floor(tonumber(cells) or 0)) * PlacementGrid.CELL_SIZE

	-- The way the grid grows, in the world: its pad's own +X
	local direction = nil
	local lines = nil
	for _, instance in CollectionService:GetTagged(PlacementGrid.TAG) do
		local pad = padOf(instance)
		if not pad then
			continue
		end
		local saved = remember(pad)
		set(pad, saved.size + Vector3.new(studs, 0, 0), saved.cframe + saved.cframe.XVector * (studs / 2))

		if not direction then
			direction = saved.cframe.XVector
			-- Counted the way the players' grid is: off the whole model's box
			local _, surfaceSize = PlacementGrid.getSurfaceFrame(instance)
			lines = if surfaceSize then (PlacementGrid.getBounds(surfaceSize)) else nil
		end
	end
	if not direction then
		warn("growBarracksGround: nothing tagged " .. PlacementGrid.TAG .. " to grow")
		direction = Vector3.xAxis
	end

	-- The base's sand, as far as the grid and the same way
	local sands = CollectionService:GetTagged(SAND_TAG)
	if #sands == 0 then
		warn("growBarracksGround: nothing tagged " .. SAND_TAG .. " to grow")
	end
	for _, instance in sands do
		local pad = padOf(instance)
		if not pad then
			continue
		end
		local saved = remember(pad)
		local index, axis = axisAlong(saved.cframe, direction)
		set(pad, saved.size + along(index, studs), saved.cframe + axis * (studs / 2))
	end

	-- The strip at the sand's edge, along with that edge
	local strip = findTransition()
	if strip then
		local moved = rememberPivot(strip) + direction * studs
		if strip:GetPivot() ~= moved then
			strip:PivotTo(moved)
		end
	end

	for _, instance in CollectionService:GetTagged(ZOMBIE_TAG) do
		local pad = padOf(instance)
		if not pad then
			continue
		end
		local saved = remember(pad)
		local index, axis = axisAlong(saved.cframe, direction)
		local taken = math.min(studs, math.max(lengthAlong(saved.size, index) - MIN_ZOMBIE_LENGTH, 0))
		if taken < studs then
			warn(
				("growBarracksGround: %s is too short to give up %d studs, so it gives up %d"):format(
					instance:GetFullName(),
					studs,
					taken
				)
			)
		end
		set(pad, saved.size - along(index, taken), saved.cframe + axis * (taken / 2))
	end

	return lines
end
