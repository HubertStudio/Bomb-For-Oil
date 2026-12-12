--!nonstrict

--[=[
	The oil in the tank, written on its glass (the user, 12-03: "a 3d
	representation of teh amount of oil the tank has ... on the Glass part of
	the model, something similar of you what you have done in petrol pockets,
	but this one should be static, centered in the front (the part where the
	upgrade panel is) and somewhere in the middle").

	The pockets' label (pocketLabel): the oil's drop and the units after it,
	in their gold with its dark paint edge -- here on nothing, so only the
	writing shows on the glass. It is painted onto a thin strip of mesh bent
	round the glass a hair off it, so it lies on the glass as the pockets'
	lies on their oil, but stands still: no waves, no turning to the eye.

	Where: round the glass's middle, centred on its front -- the way the
	tank's upgrade board (its UpgradePanel part, ModelUpgradePanel) faces --
	reaching HALF_ANGLE round either side, as tall as the texture's shape
	makes that. The strip follows the glass's own bulge, read off its mesh
	(as TankLiquid reads the oil's); where the mesh cannot be read, a plain
	cylinder as wide as the glass. Each level's tank is a model of its own,
	so each one built (PetrolController.onTankBuilt) gets its strip, sized
	to its glass, and it goes with its model.

	Painted again as the tank's oil (workspace TankPetrol) reads otherwise,
	at most every REPAINT_EVERY seconds. Every strip wears a texture of its
	own (labels).

	Each strip wears a copy of the user's own attachment, DRESSING
	(ReplicatedStorage.Assets.Primitives; the user, 12-04: "i have in
	ReplicatedStorage.Assets.Primitives i have an attachment called
	ForOilLabel, you should parent it to each Petrol Tank OIl on the
	OilLabel Part that you've created, when is coming to the map"), at the
	strip's own CFrame ("put also the CFrame of the OilLabel"): the middle of
	its box, turned the same way at every level (stripFrame), then
	DRESSING_OFFSET along its axes. On a tank still growing in from a level-up (playUpgradeSwap's
	GrowingTo) only once it has grown: whatever is in it would grow with the
	tank, a hundredfold from the speck.

	  tankOilLabel.attach(model)   the label on this tank's glass
]=]

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local pocketLabel = shared("pocketLabel")
local surfaceFaces = shared("surfaceFaces")

-- How far round the glass the label reaches either side of its middle: its
-- width; its height is what the texture's shape makes of that
local HALF_ANGLE = math.rad(45)
-- The strip cut this many times round the curve, and up it: enough to bend
-- with the glass both ways
local COLUMNS = 24
local ROWS = 6
-- Studs off the glass: on it, never in it
local GAP = 0.03
-- Not painted again sooner than this after the last time, seconds: pumping,
-- the count goes up many times a second
local REPAINT_EVERY = 0.1
-- The strip's own see-through: just over none. A part not see-through at all
-- is drawn as solid, its texture's see-through pixels and all -- a script-made
-- texture is taken for solid -- so around the writing it showed as a black
-- box (the user, 12-03: "the oil label the black one, please make it
-- transparent"). Any at all, and the texture's own see-through counts
local STRIP_TRANSPARENCY = 0.02

local PART_OPTIONS = {
	CollisionFidelity = Enum.CollisionFidelity.Box,
	RenderFidelity = Enum.RenderFidelity.Precise,
}

-- The user's attachment each strip wears (see the top), in
-- ReplicatedStorage.Assets.Primitives; how long it is waited for, seconds
local DRESSING_NAME = "ForOilLabel"
local DRESSING_WAIT = 10
-- Where it sits from the OilLabel's own CFrame, in studs along the strip's
-- axes -- its Position (the user, 12-04: "put -2 on X axis for ForOilLabel").
-- The strip's X points into the tank at every level (stripFrame), so this is
-- 2 studs out in front of the label
local DRESSING_OFFSET = Vector3.new(-2, 0, 0)
-- Set on a tank while it grows in from a level-up: the scale it grows to
-- (playUpgradeSwap)
local GROWING_TO_ATTRIBUTE = "GrowingTo"

--[=[
	Every strip's texture, its own, as every pocket's label has its own
	(PocketLiquidController): one texture shared by every tank's strip showed
	on the first tank and not on the next, built after a level-up and worn
	with nothing painted on it since (the user, 12-04: "its there, but it is
	like its invisible"). So each strip gets a texture of its own, painted
	once the strip wears it and again as the oil reads otherwise, and goes
	with the strip. [strip] = its texture, its pixels, and what it last said.
]=]
type Label = {
	image: EditableImage,
	pixels: buffer,
	painted: string?,
}
local labels: { [BasePart]: Label } = {}
-- When they were last painted, and whether a paint is waiting on that
local paintedAt = -math.huge
local repaintWaiting = false
local labelWarned = false

-- A texture for a strip, or nil where the engine will not make one (said once)
local function newLabel(): Label?
	local made, image = pcall(AssetService.CreateEditableImage, AssetService, { Size = pocketLabel.SIZE })
	if not (made and image) then
		if not labelWarned then
			labelWarned = true
			warn("[tankOilLabel] the tank's oil could not be written on it:", image)
		end
		return nil
	end
	return { image = image, pixels = pocketLabel.newBuffer(), painted = nil }
end

-- `label` painted with `units`
local function paint(label: Label, units: number)
	label.painted = pocketLabel.render(units, label.pixels, true)
	label.image:WritePixelsBuffer(Vector2.zero, pocketLabel.SIZE, label.pixels)
end

-- The tank's oil, as it reads now, painted on every strip that says otherwise
-- -- or a moment from now, if they were painted only just now
local function repaint()
	local units = tonumber(workspace:GetAttribute("TankPetrol")) or 0
	local text = pocketLabel.textOf(units)
	local stale = false
	for _, label in labels do
		if label.painted ~= text then
			stale = true
			break
		end
	end
	if not stale then
		return
	end
	local wait = paintedAt + REPAINT_EVERY - os.clock()
	if wait > 0 then
		if not repaintWaiting then
			repaintWaiting = true
			task.delay(wait, function()
				repaintWaiting = false
				repaint()
			end)
		end
		return
	end
	paintedAt = os.clock()
	for _, label in labels do
		if label.painted ~= text then
			paint(label, units)
		end
	end
end

local watching = false
local function watch()
	if watching then
		return
	end
	watching = true
	workspace:GetAttributeChangedSignal("TankPetrol"):Connect(repaint)
end

-- How far from the middle the ring `ring` -- its points in order round it,
-- { angle, x, z } -- reaches going `way` (flat): to the edge between the two
-- points either side of that way, where the glass's surface is
local function ringReach(ring, way: Vector3): number
	local angle = math.atan2(way.Z, way.X)
	local count = #ring
	for i = 1, count do
		local a, b = ring[i], ring[i % count + 1]
		local from, to = a.angle, b.angle
		if i == count then
			to += 2 * math.pi
		end
		local at = angle
		if at < from then
			at += 2 * math.pi
		end
		if at >= from and at <= to then
			-- Where the line from the middle going `way` crosses a..b
			local ex, ez = b.x - a.x, b.z - a.z
			local across = way.X * ez - way.Z * ex
			if math.abs(across) > 1e-9 then
				local reach = (a.x * ez - a.z * ex) / across
				if reach > 0 then
					return reach
				end
			end
			return math.max(math.sqrt(a.x * a.x + a.z * a.z), math.sqrt(b.x * b.x + b.z * b.z))
		end
	end
	return ring[1] and math.sqrt(ring[1].x ^ 2 + ring[1].z ^ 2) or 0
end

--[=[
	How far out from its upright middle `glass` reaches, at a height (studs up
	from its middle, in its own frame) going a way (flat, in that frame): read
	off its mesh, stretched to `size` -- at each height its points stand at,
	the ring round them, to its edge that way; in a straight line between
	heights. Else as wide as the part all round and all the way up, and why.
	Yields, reading the mesh.
]=]
local function reachOf(glass: BasePart, size: Vector3): ((number, Vector3) -> number, string?)
	local plain = math.min(size.X, size.Z) / 2
	local function cylinder()
		return plain
	end
	if not glass:IsA("MeshPart") then
		return cylinder, nil
	end
	local read, mesh = pcall(AssetService.CreateEditableMeshAsync, AssetService, glass.MeshContent, { FixedSize = true })
	if not (read and mesh) then
		return cylinder, tostring(mesh)
	end
	local points, low, high = {}, nil, nil
	for _, vertex in mesh:GetVertices() do
		local point = mesh:GetPosition(vertex)
		low = if low then low:Min(point) else point
		high = if high then high:Max(point) else point
		table.insert(points, point)
	end
	mesh:Destroy()
	if not (low and high) then
		return cylinder, "its mesh has no points"
	end
	local span = high - low
	if span.X < 1e-4 or span.Y < 1e-4 or span.Z < 1e-4 then
		return cylinder, "its mesh is flat"
	end

	-- The mesh as the part draws it: its middle on the part's, stretched to
	-- its size. Its points by height, and at each height the outermost one
	-- each way round (inner walls and lids' middles left out): the ring
	local middle = (low + high) / 2
	local byHeight = {}
	for _, point in points do
		local x = (point.X - middle.X) / span.X * size.X
		local y = (point.Y - middle.Y) / span.Y * size.Y
		local z = (point.Z - middle.Z) / span.Z * size.Z
		local out = math.sqrt(x * x + z * z)
		if out > 1e-3 then
			local key = math.round(y * 1000)
			local around = byHeight[key]
			if not around then
				around = {}
				byHeight[key] = around
			end
			local angle = math.atan2(z, x)
			local turn = math.round(angle * 1000)
			local was = around[turn]
			if not was or out > was.out then
				around[turn] = { angle = angle, x = x, z = z, out = out }
			end
		end
	end
	local rings = {}
	for key, around in byHeight do
		local ring = {}
		for _, point in around do
			table.insert(ring, point)
		end
		if #ring >= 3 then
			table.sort(ring, function(a, b)
				return a.angle < b.angle
			end)
			table.insert(rings, { y = key / 1000, ring = ring })
		end
	end
	if #rings < 2 then
		return cylinder, "its mesh has no rings round it"
	end
	table.sort(rings, function(a, b)
		return a.y < b.y
	end)

	return function(y: number, way: Vector3): number
		if y <= rings[1].y then
			return ringReach(rings[1].ring, way)
		end
		for i = 2, #rings do
			local below, above = rings[i - 1], rings[i]
			if y <= above.y then
				local t = (y - below.y) / math.max(above.y - below.y, 1e-6)
				local from = ringReach(below.ring, way)
				return from + (ringReach(above.ring, way) - from) * t
			end
		end
		return ringReach(rings[#rings].ring, way)
	end, nil
end

--[=[
	The tank's front, flat and in the world: the way its upgrade board faces
	-- of the board's faces (surfaceFaces), the one turned from the glass --
	else the glass's own front, and that it was.
]=]
local function frontOf(model: Model, glass: BasePart): (Vector3, boolean)
	local panel = model:FindFirstChild("UpgradePanel", true)
	if panel and panel:IsA("BasePart") then
		local away = panel.Position - glass.Position
		local best, bestAway = nil, -math.huge
		for _, face in surfaceFaces.of(panel) do
			local normal = panel.CFrame:VectorToWorldSpace(Vector3.FromNormalId(face))
			local flat = Vector3.new(normal.X, 0, normal.Z)
			if flat.Magnitude > 0.1 then
				local how = flat.Unit:Dot(away)
				if how > bestAway then
					best, bestAway = flat.Unit, how
				end
			end
		end
		if best then
			return best, true
		end
	end
	local look = glass.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	return if flat.Magnitude > 0.1 then flat.Unit else Vector3.zAxis, false
end

--[=[
	The strip, made in the glass's own frame: COLUMNS by ROWS round its middle,
	centred on `front` (flat, in that frame), each point as far out as the
	glass reaches there (`reach`) and GAP more; the texture across it, its left on the left as seen
	from the front and its top up. Kept turned as `frame` (a turn in the
	glass's frame, see stripFrame), about the middle of its own box, as a
	MeshPart draws its mesh -- `middle` is where that is in the glass's frame.
	Nil, and why, where the engine will not make it.
]=]
local function buildStrip(reach: (number, Vector3) -> number, front: Vector3, height: number, frame: CFrame)
	local made, mesh = pcall(AssetService.CreateEditableMesh, AssetService)
	if not made or not mesh then
		return nil, mesh
	end
	-- Seen from the front, the eye's right: up crossed with the front
	local right = Vector3.new(front.Z, 0, -front.X)

	local points, outs = {}, {}
	local low, high = nil, nil
	for row = 0, ROWS do
		local y = height * (row / ROWS - 0.5)
		for column = 0, COLUMNS do
			local angle = HALF_ANGLE * (2 * column / COLUMNS - 1)
			local way = front * math.cos(angle) + right * math.sin(angle)
			local point = way * (reach(y, way) + GAP) + Vector3.yAxis * y
			table.insert(points, point)
			table.insert(outs, way)
			-- Its box as it is turned (frame)
			local turned = frame:PointToObjectSpace(point)
			low = if low then low:Min(turned) else turned
			high = if high then high:Max(turned) else turned
		end
	end
	local middle = (low + high) / 2

	local built, problem = pcall(function()
		local vertices, normals, uvs = {}, {}, {}
		for i, point in points do
			local row, column = (i - 1) // (COLUMNS + 1), (i - 1) % (COLUMNS + 1)
			vertices[i] = mesh:AddVertex(frame:PointToObjectSpace(point) - middle)
			normals[i] = mesh:AddNormal(frame:VectorToObjectSpace(outs[i]))
			uvs[i] = mesh:AddUV(Vector2.new(column / COLUMNS, 1 - row / ROWS))
		end
		local function at(row: number, column: number): number
			return row * (COLUMNS + 1) + column + 1
		end
		local function triangle(a: number, b: number, c: number)
			-- Counter-clockwise seen from outside: the side that is drawn
			if (points[b] - points[a]):Cross(points[c] - points[a]):Dot(outs[a]) < 0 then
				b, c = c, b
			end
			local face = mesh:AddTriangle(vertices[a], vertices[b], vertices[c])
			mesh:SetFaceNormals(face, { normals[a], normals[b], normals[c] })
			mesh:SetFaceUVs(face, { uvs[a], uvs[b], uvs[c] })
		end
		for row = 0, ROWS - 1 do
			for column = 0, COLUMNS - 1 do
				local a, b = at(row, column), at(row, column + 1)
				local c, d = at(row + 1, column + 1), at(row + 1, column)
				triangle(a, b, c)
				triangle(a, c, d)
			end
		end
	end)
	if not built then
		mesh:Destroy()
		return nil, problem
	end
	return { mesh = mesh, middle = frame:PointToWorldSpace(middle) }
end

--[=[
	How the strip is turned, in the glass's frame: its X pointing in from its
	`front` (into the tank), its Y up. As the first tank's glass is turned
	(Assets.Tank.0, measured in the 12-02 copy and in game) -- the glass of
	every tank after it (Tank.1 to Tank.4) is modelled the other way round, so
	a strip turned as its glass turned with it, and the user's attachment
	(DRESSING_OFFSET, along the strip's X) went from 2 studs out in front of
	the label on the first tank to 2 studs inside the tank on every one after
	(the user, 12-04: "each time you upgrade the oil tank, ForOilLabel should
	go to OilLabel CFrame and then -2 studs on X axis"). Turned this way the
	strip's axes are the same at every level, and the first tank's as they were.
]=]
local function stripFrame(front: Vector3): CFrame
	return CFrame.fromMatrix(Vector3.zero, -front, Vector3.yAxis)
end

-- The user's attachment (DRESSING_NAME), once it is there; said once if not
local dressingMissing = false
local function dressingTemplate(): Attachment?
	local assets = ReplicatedStorage:WaitForChild("Assets", DRESSING_WAIT)
	local primitives = assets and assets:WaitForChild("Primitives", DRESSING_WAIT)
	local found = primitives and primitives:WaitForChild(DRESSING_NAME, DRESSING_WAIT)
	if found and found:IsA("Attachment") then
		return found
	end
	if not dressingMissing then
		dressingMissing = true
		warn(("[tankOilLabel] no Attachment ReplicatedStorage.Assets.Primitives.%s to put on the tank's oil label"):format(DRESSING_NAME))
	end
	return nil
end

--[=[
	Runs `fn` once `model` is not growing in from a level-up (playUpgradeSwap's
	GrowingTo): looked at a moment from now, because a level-up marks the tank
	only after the code that built it -- and asked for its label -- is done.
]=]
local function whenGrown(model: Model, fn: () -> ())
	task.defer(function()
		if model:GetAttribute(GROWING_TO_ATTRIBUTE) == nil then
			fn()
			return
		end
		local grown
		grown = model:GetAttributeChangedSignal(GROWING_TO_ATTRIBUTE):Connect(function()
			if model:GetAttribute(GROWING_TO_ATTRIBUTE) == nil then
				grown:Disconnect()
				fn()
			end
		end)
	end)
end

--[=[
	A copy of the user's attachment on the strip `part` of `model`'s tank, at
	the strip's own CFrame -- at once, or on a tank growing in from a
	level-up, once it has grown (see the top).
]=]
local function dress(part: BasePart, model: Model)
	local template = dressingTemplate()
	if not template then
		return
	end
	whenGrown(model, function()
		if not part:IsDescendantOf(workspace) or part:FindFirstChild(DRESSING_NAME) then
			return
		end
		local attachment = template:Clone()
		-- At the OilLabel's own CFrame (the user, 12-04: "put also the CFrame
		-- of the OilLabel"), moved DRESSING_OFFSET along its axes
		attachment.CFrame = CFrame.new(DRESSING_OFFSET)
		attachment.Parent = part
	end)
end

-- The tank's glass: the one straight in its model, as PetrolController finds
-- it, else the first anywhere in it
local function glassOf(model: Model): BasePart?
	local glass = model:FindFirstChild("Glass") or model:FindFirstChild("Glass", true)
	return if glass and glass:IsA("BasePart") then glass else nil
end

--[=[
	The strip made and put on `model`'s `glass`, measured as they stand now:
	at their full size, the tank done growing (whenGrown). Dropped, made or
	not, should the tank be gone by the time it is.
]=]
local function build(model: Model, glass: BasePart)
	local size = glass.Size
	local scale = model:GetScale()
	local frontWorld, fromPanel = frontOf(model, glass)
	if not fromPanel then
		warn("[tankOilLabel] the tank has no UpgradePanel part: its oil is written on the glass's own front")
	end
	local front = glass.CFrame:VectorToObjectSpace(frontWorld)
	front = Vector3.new(front.X, 0, front.Z).Unit

	task.spawn(function()
		local reach, why = reachOf(glass, size)
		if why then
			warn("[tankOilLabel] the glass's mesh could not be read, the label is bent round a plain cylinder:", why)
		end
		local height = reach(0, front) * 2 * HALF_ANGLE * pocketLabel.SIZE.Y / pocketLabel.SIZE.X
		local frame = stripFrame(front)
		local strip, problem = buildStrip(reach, front, height, frame)
		if not strip then
			warn("[tankOilLabel] the strip for the tank's oil could not be made:", problem)
			return
		end
		local made, part = pcall(AssetService.CreateMeshPartAsync, AssetService, Content.fromObject(strip.mesh), PART_OPTIONS)
		if not made then
			made, part = pcall(AssetService.CreateMeshPartAsync, AssetService, Content.fromObject(strip.mesh))
		end
		if not made or not glass:IsDescendantOf(workspace) then
			if not made then
				warn("[tankOilLabel] the strip for the tank's oil could not be made:", part)
			elseif part then
				part:Destroy()
			end
			strip.mesh:Destroy()
			return
		end
		-- Its own texture to wear (labels)
		local label = newLabel()
		if not label then
			part:Destroy()
			strip.mesh:Destroy()
			return
		end

		part.Name = "OilLabel"
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.CastShadow = false
		part.Material = Enum.Material.SmoothPlastic
		part.Reflectance = 0
		part.Color = Color3.new(1, 1, 1)
		part.Transparency = STRIP_TRANSPARENCY
		part.TextureContent = Content.fromObject(label.image)
		-- As big as its tank is now, mid-level-up or not: from here its model's
		-- scaling carries it
		local k = model:GetScale() / scale
		part.Size *= k
		part.CFrame = glass.CFrame * CFrame.new(strip.middle * k) * frame
		part.Destroying:Connect(function()
			labels[part] = nil
			strip.mesh:Destroy()
			label.image:Destroy()
		end)
		part.Parent = model
		-- Painted now it wears it, with the oil as it reads now
		labels[part] = label
		paint(label, tonumber(workspace:GetAttribute("TankPetrol")) or 0)

		-- The user's attachment on it, at its CFrame (dress)
		dress(part, model)
	end)
end

local tankOilLabel = {}

function tankOilLabel.attach(model: Model)
	watch()
	local glass = glassOf(model)
	if not glass then
		warn("[tankOilLabel] the tank model has no Glass: its oil is not written on it")
		return
	end

	-- Made once it stands at its full size: a level-up builds it, then shrinks
	-- it to nothing and grows it back (playUpgradeSwap) -- made meanwhile, the
	-- strip was measured off one size and stood on another
	whenGrown(model, function()
		if glass:IsDescendantOf(workspace) then
			build(model, glass)
		end
	end)
end

return tankOilLabel
