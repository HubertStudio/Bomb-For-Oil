--!nonstrict

--[=[
	Grid maths for placing defences on Placeble surfaces.

	Shared because the client previews a placement and the server validates it,
	and the two must agree exactly -- if they compute cells differently, a
	placement lands somewhere other than where it was shown.

	Cells are worked out in the surface's own space, so a rotated or moved
	surface keeps a stable grid rather than one aligned to the world axes.
]=]

local PlacementGrid = {}

-- Five studs. Most defences take one cell; the ones in LARGE_DEFENCES take more.
PlacementGrid.CELL_SIZE = 5

-- Defences wider than one cell, as cells along each side. A 2 takes 2x2 cells
-- and stands on the point where those four meet. Anything not listed takes 1.
PlacementGrid.LARGE_DEFENCES = {
	ArcherTower = 2,
	TeslaTower = 2,
}

-- Other names the same defences go by: pickup models are named after their asset
-- ("ArcherModel", "TeslaTowerModel") as well as after the defence
local DEFENCE_ALIASES = {
	Archer = "ArcherTower",
}

--[=[
	How many cells along each side the defence called `name` takes. Shared, so the
	preview and the server book the same cells.
]=]
function PlacementGrid.footprintFor(name: string?): number
	if type(name) ~= "string" then
		return 1
	end

	local bare = name:match("^(.*)Model$") or name
	local key = DEFENCE_ALIASES[bare] or bare
	return PlacementGrid.LARGE_DEFENCES[key] or 1
end

--[=[
	The size a defence called `name` occupies: its footprint on the ground, in
	whole cells, with the height the model measured.
]=]
function PlacementGrid.occupiedSize(name: string?, height: number): Vector3
	local side = PlacementGrid.footprintFor(name) * PlacementGrid.CELL_SIZE
	return Vector3.new(side, height, side)
end
PlacementGrid.TAG = "Placeble"

-- Rotation is quarter turns about the surface's up axis, so a defence always
-- lands square to the grid. Sent as a turn count rather than an angle: an
-- integer 0-3 is trivial for the server to check, an arbitrary CFrame is not.
PlacementGrid.TURNS = 4

-- No defence is bigger than this on any axis. The size is measured on the
-- client -- the models exist nowhere else -- so it is bounded here rather than
-- taken at face value, or one client could claim a volume the size of the map.
PlacementGrid.MAX_SIZE = 64

-- How far from the player a defence can be placed, in studs. Shared because the
-- preview has to refuse at exactly the distance the server does: a preview that
-- still looks placeable past the limit is a click that silently does nothing.
--
-- Measured from the character's root to the cell, not to the aim point.
PlacementGrid.PLACE_RANGE = 500

-- Reused across calls: getSurfaceFrame runs every frame while a defence is being
-- aimed, and a fresh RaycastParams per frame is pure garbage.
local wedgeParams = RaycastParams.new()
wedgeParams.FilterType = Enum.RaycastFilterType.Include
wedgeParams.IgnoreWater = true

--[=[
	The frame a surface's grid is measured against, as a CFrame and a size.

	A tagged Model is measured by its whole bounding box rather than by one part
	of it, so the grid covers the entire platform and the top face is the top of
	the model, not of whichever part happened to be first.

	That box is aligned to the model's pivot, which follows the PrimaryPart -- so
	a turned platform gets a turned grid. With no PrimaryPart the pivot is world
	aligned, the rotation is lost, and the defence goes down square to the world
	on a platform that is not. That case warns rather than guessing.

	A model built on a wedge is measured by the wedge's slope instead, since the
	box around a wedge is a plane floating above the ramp it is meant to be.
]=]
--[=[
	The frame of a wedge's sloped face, or nil if it cannot be found.

	A wedge is the one shape whose usable surface is not its bounding box. Taking
	instance.CFrame and instance.Size gives a flat plane at the top of the box,
	which touches the wedge along one edge and floats above it everywhere else --
	so the grid hovers over the ramp and a defence is placed in mid-air.

	The face is found by dropping a ray onto the part rather than by working out
	which way a WedgePart leans in its own axes. The plane is what matters and a
	ray reports it directly: no assumption about which end of Z is the tall one,
	and it stays right for a wedge rotated any way at all.

	The size comes back with a Y of zero. toWorld puts a cell half the surface's
	height above the frame, and this frame is already on the face -- so zero is
	what keeps the grid on the slope rather than a hand-tuned lift.
]=]
local function getWedgeFrame(part: BasePart): (CFrame?, Vector3?)
	local size = part.Size

	-- Long enough to clear the part whichever way it is turned, from a point
	-- that is certainly outside it
	local reach = size.Magnitude

	wedgeParams.FilterDescendantsInstances = { part }

	local from = part.Position + Vector3.new(0, reach, 0)
	local hit = workspace:Raycast(from, Vector3.new(0, -reach * 2, 0), wedgeParams)

	if not hit then
		return nil, nil
	end

	local up = hit.Normal

	-- The wedge tilts about its own X, so that axis survives the slope and is
	-- what keeps the grid square to the part rather than to the world. Squared
	-- against the face normal first, since the two are only exactly
	-- perpendicular for a wedge that has not been scaled oddly.
	local right = part.CFrame.RightVector
	right = right - up * right:Dot(up)

	if right.Magnitude < 1e-4 then
		return nil, nil
	end

	right = right.Unit

	-- The sloped face is longer than the box it fits in: it spans the hypotenuse
	-- of the height and depth, measured in the part's own frame so it holds
	-- however the part is rotated in the world.
	local slopeLength = math.sqrt(size.Y * size.Y + size.Z * size.Z)

	return CFrame.fromMatrix(hit.Position, right, up), Vector3.new(size.X, 0, slopeLength)
end

function PlacementGrid.getSurfaceFrame(instance: Instance): (CFrame?, Vector3?)
	if instance:IsA("WedgePart") then
		local cframe, size = getWedgeFrame(instance)
		if cframe then
			return cframe, size
		end

		-- Fall through to the bounding box rather than refusing to place at all.
		-- A wedge whose slope faces away from the sky is not something the grid
		-- can sit on, and a flat grid over it is a better failure than none.
	end

	if instance:IsA("BasePart") then
		return instance.CFrame, instance.Size
	end

	if instance:IsA("Model") then
		local primary = instance.PrimaryPart

		-- A platform whose deck is the ramp itself. Measured as a slope, or the
		-- grid ends up on the flat lid of the box the wedge fits inside.
		if primary and primary:IsA("WedgePart") then
			local cframe, size = getWedgeFrame(primary)
			if cframe then
				return cframe, size
			end
		end

		if not primary then
			warn(("PlacementGrid: Placeble '%s' has no PrimaryPart, so its grid is "
				.. "square to the world rather than to the platform")
				:format(instance:GetFullName()))
		end

		local ok, cframe, size = pcall(function()
			local cf, sz = instance:GetBoundingBox()
			return cf, sz
		end)

		if ok and cframe and size then
			return cframe, size
		end
	end

	return nil, nil
end

--[=[
	How many whole cells fit on a surface, and where the grid starts.

	Only whole cells are used, and the block of them is centred, so the leftover
	is split evenly as margin at the two edges. That is what makes the grid come
	out square on a platform of any size: a surface that does not divide by the
	cell size loses up to one cell of width rather than being given a row of
	clipped, half-sized ones.

	Cells are indexed from 0 at the low corner rather than signed about the
	centre, so a cell index is either on the surface or it is not.
]=]
function PlacementGrid.getBounds(surfaceSize: Vector3): (number, number, number, number)
	local cell = PlacementGrid.CELL_SIZE

	local countX = math.floor(surfaceSize.X / cell)
	local countZ = math.floor(surfaceSize.Z / cell)

	-- Low edge of cell 0, in the surface's own space
	local originX = -(countX * cell) / 2
	local originZ = -(countZ * cell) / 2

	return countX, countZ, originX, originZ
end

--[=[
	How many cells a defence of `size` covers, once turned.

	An odd number of quarter turns swaps the axes, so a 4x8 defence booked
	sideways covers 8x4 -- which is what keeps a rotated placement from
	overlapping its neighbour.

	Rounded rather than floored: a model authored at 3.98 studs is a 4 cell
	defence that lost a hair to its bounding box, not a 3 cell one.
]=]
function PlacementGrid.footprintCells(size: Vector3, turns: number): (number, number)
	local cell = PlacementGrid.CELL_SIZE

	local x = math.max(1, math.round(size.X / cell))
	local z = math.max(1, math.round(size.Z / cell))

	if math.floor(turns) % 2 == 1 then
		return z, x
	end

	return x, z
end

--[=[
	The low-corner cell of a footprint placed under `worldPosition`.

	Returns where the defence's near corner goes, not which cell the cursor is
	over: a 4 cell wide defence has to sit on 4 cells, and centring it under the
	cursor is what stops it straddling the lines. Rounding rather than flooring
	is what centres it -- the footprint slides to the nearest whole cell instead
	of always sitting down and to the left of the cursor.
]=]
function PlacementGrid.toCell(
	surfaceCFrame: CFrame,
	surfaceSize: Vector3,
	worldPosition: Vector3,
	footprintX: number?,
	footprintZ: number?
): (number, number)
	local cell = PlacementGrid.CELL_SIZE
	local _, _, originX, originZ = PlacementGrid.getBounds(surfaceSize)
	local relative = surfaceCFrame:PointToObjectSpace(worldPosition)

	local spanX = (footprintX or 1) / 2
	local spanZ = (footprintZ or 1) / 2

	return math.round((relative.X - originX) / cell - spanX),
		math.round((relative.Z - originZ) / cell - spanZ)
end

--[=[
	The world CFrame at the centre of a footprint, sitting on the surface's top
	face.

	Returns nil when the footprint does not fit inside the surface's cells,
	which is what stops a placement off the edge of a platform. The test is on
	the whole footprint rather than on a point: a defence that fits is wholly on
	the surface by construction, so nothing can be placed half-hanging.

	Omitting the footprint measures a single cell, which is what the overlay
	wants when it is just drawing one.
]=]
function PlacementGrid.toWorld(
	surfaceCFrame: CFrame,
	surfaceSize: Vector3,
	cellX: number,
	cellZ: number,
	footprintX: number?,
	footprintZ: number?
): CFrame?
	local cell = PlacementGrid.CELL_SIZE
	local countX, countZ, originX, originZ = PlacementGrid.getBounds(surfaceSize)

	local spanX = footprintX or 1
	local spanZ = footprintZ or 1

	if cellX < 0 or cellZ < 0 or cellX + spanX > countX or cellZ + spanZ > countZ then
		return nil
	end

	-- Centre of the footprint, in the surface's own space. Half its span from
	-- the low corner, so an even-sized defence lands on a grid line and an
	-- odd-sized one lands on a cell centre -- either way, flush to the grid.
	local x = originX + (cellX + spanX / 2) * cell
	local z = originZ + (cellZ + spanZ / 2) * cell

	return surfaceCFrame * CFrame.new(x, surfaceSize.Y / 2, z)
end

--[=[
	The rotation for a number of quarter turns, wrapped so any integer is valid.
]=]
function PlacementGrid.turnCFrame(turns: number): CFrame
	local wrapped = math.floor(turns) % PlacementGrid.TURNS
	return CFrame.Angles(0, wrapped * (math.pi / 2), 0)
end

--[=[
	The CFrame of the volume a defence of `size` occupies on a cell.

	Centred on the cell and resting on its top face, so the box is exactly where
	the model ends up rather than where its pivot happens to be. Both sides use
	this: the client to test what is in the way, the server to build the part
	that stands there afterwards.
]=]
function PlacementGrid.volumeCFrame(cellCFrame: CFrame, turns: number, size: Vector3): CFrame
	return cellCFrame * PlacementGrid.turnCFrame(turns) * CFrame.new(0, size.Y / 2, 0)
end

--[=[
	Whether `part` is a shape its bounding box misstates: a wedge, a corner
	wedge, a ball or a cylinder. A slope's box is the whole block it is cut
	from -- the map's dirt bank along the barracks grid's foot, a wedge whose
	slope runs under the bottom row, read by its box as standing over the
	cells (the user, 11-21: "the bottom row, sometimes doesnt work to place
	defences there"). The blocked tests measure these by their real shape, as
	they do anything tagged NoBounding (placementPreview, BarracksViewPlacer).
]=]
function PlacementGrid.isShaped(part: Instance): boolean
	if part:IsA("WedgePart") or part:IsA("CornerWedgePart") then
		return true
	end
	return part:IsA("Part") and (part :: Part).Shape ~= Enum.PartType.Block
end

--[=[
	`size` as a usable volume, or nil if it is not one.

	The client measures it, so it is checked the way any other client-sent value
	is: the right type, a real number on every axis, and within MAX_SIZE.
]=]
function PlacementGrid.sanitizeSize(size: unknown): Vector3?
	if typeof(size) ~= "Vector3" then
		return nil
	end

	local max = PlacementGrid.MAX_SIZE

	for _, axis in { size.X, size.Y, size.Z } do
		-- NaN fails both comparisons, so it is rejected here too
		if not (axis > 0) or not (axis <= max) then
			return nil
		end
	end

	return size
end

--[=[
	How far above its pivot a model has to sit for its underside to rest on a
	surface, rather than being buried to its centre.
]=]
function PlacementGrid.getRestOffset(model: Model): number
	local ok, cframe, size = pcall(function()
		local cf, sz = model:GetBoundingBox()
		return cf, sz
	end)

	if not ok or not cframe or not size then
		return 0
	end

	return model:GetPivot().Position.Y - (cframe.Position.Y - size.Y / 2)
end

--[=[
	Walks up from a hit instance to the tagged surface it belongs to, or nil if
	it is not part of one.
]=]
function PlacementGrid.findSurface(instance: Instance?, hasTag: (Instance) -> boolean): Instance?
	local current = instance

	while current and current ~= workspace do
		if hasTag(current) then
			return current
		end
		current = current.Parent
	end

	return nil
end

-- A stable key for a cell, for occupancy lookups
function PlacementGrid.cellKey(cellX: number, cellZ: number): string
	return cellX .. "," .. cellZ
end

return PlacementGrid
