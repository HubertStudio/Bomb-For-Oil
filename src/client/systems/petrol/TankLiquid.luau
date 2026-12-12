--!nonstrict

--[=[
	The petrol in the tank, as a liquid: in place of the Petrol part's flat top,
	a surface that never quite settles. It sways all the time -- tipping up at
	one wall as the other goes down, round the tank as much as back and forth,
	its middle rising against its walls -- with ripples running across it,
	busier while oil is pouring in or out; and it sloshes harder when the level
	shifts or the tank takes a hit, dying away over a few seconds.

	How much it moves goes with how full the tank is (fillMotion): the most
	half full, not at all empty or full -- flat, and left as it is -- and in
	between a straight line to and from the most.

	The level is still the Petrol part's, sprung to the tank's fill as ever
	(PetrolController): the liquid follows it every frame, and the part itself
	is only hidden, on this client. Its shape seen from above is the part's
	own (outlineOf): read off the top of its mesh, so a round tank's petrol is
	round and a square one's square. On an EditableMesh: a floor, walls
	standing up round that outline to the surface, and the surface a web of
	points -- rings out from its middle -- moved every frame the tank is on
	screen. In the part's own colour, material and see-through. Where the
	engine will not make the mesh, the Petrol part stays as it was.
]=]

local AssetService = game:GetService("AssetService")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")
local worldClock = shared("worldClock")

local TankLiquid = {}

-- The surface cut into SECTORS directions round its middle at the least --
-- the outline's own corners are cut along as well -- and RINGS rings out
local SECTORS = 64
local RINGS = 12

-- How much of the mesh's height, down from its top, its outline is read from:
-- the top of it, where the surface is, below any rounding off of its rim
local TOP_BAND = 0.1

-- Where the mesh cannot be read, how high up the part its collision shape is
-- cast at from all round instead: in shares of its height up from its middle,
-- through that same top of it
local CAST_HEIGHTS = { 0.4, 0.3, 0.2 }

--[=[
	Ripples always running across the surface: half full, each `height` of the
	tank's width high, a wave every `length` of its width, going at `speed`
	studs a second, each its own way.
]=]
local RIPPLES = {
	{ height = 0.006, length = 0.6, speed = 1.35 },
	{ height = 0.0042, length = 0.42, speed = 1.65 },
	{ height = 0.0027, length = 0.3, speed = 1.95 },
}

--[=[
	The sway: the slosh that never stops. Half full, the surface tips SWAY_TIP
	of the tank's width up at one wall as the other goes down, once every
	SWAY_PERIOD seconds -- round the tank as much as back and forth, the way
	liquid swirls in a round tank (SWAY_SWIRL: 0 only rocks, 1 goes round in a
	circle) -- the way it tips wandering round at about SWAY_WANDER radians a
	second, and swelling and easing by SWAY_BREATHE of itself, so that no two
	turns are alike. Its middle rises against its walls SWAY_SWELL as much
	again, a little faster.
]=]
local SWAY_TIP = 0.04
local SWAY_PERIOD = 2.6
local SWAY_SWIRL = 0.55
local SWAY_WANDER = 0.12
local SWAY_BREATHE = 0.2
local SWAY_SWELL = 0.35

-- How much the surface moves with the tank `fill` full (0 to 1): nothing
-- empty or full, all of it half full, and in between a straight line to and
-- from that -- a quarter or three quarters full, half of it
local function fillMotion(fill: number): number
	return math.clamp(1 - math.abs(2 * fill - 1), 0, 1)
end

-- Ripples busier while the level moves: AGITATION times as high again for
-- every stud a second it rises or falls, at most AGITATION_MAX times --
-- growing into it over about AGITATION_RISE seconds, settling back over about
-- AGITATION_SETTLE
local AGITATION = 4
local AGITATION_MAX = 2.2
local AGITATION_RISE = 0.35
local AGITATION_SETTLE = 0.9

--[=[
	The slosh: each way across the tank, the surface tipping -- one end up as
	the other goes down -- SLOSH_FREQUENCY times a second, and its middle
	rising against its ends SECOND_MODE times as fast. Each a spring, dying
	away by SLOSH_DAMPING.
]=]
local SLOSH_FREQUENCY = 0.4
local SECOND_MODE = 1.7
local SLOSH_DAMPING = 0.12

-- Knocked into sloshing: by a hit on the tank, SLOSH_HIT studs for a hit that
-- takes all its health, and never less than SLOSH_KNOCK for any hit at all; by
-- the level shifting, SLOSH_POUR studs for every stud it moves. Never more
-- than SLOSH_MAX studs either way.
local SLOSH_HIT = 1.6
local SLOSH_KNOCK = 0.06
local SLOSH_POUR = 0.22
local SLOSH_MAX = 0.4

-- A knock taken up over about KNOCK_TIME seconds rather than all at once, so
-- the slosh swells into being; and pouring sets it sloshing along a way that
-- only wanders round slowly, at most POUR_WANDER radians a second, so it
-- rocks one way and back rather than shaking every which way
local KNOCK_TIME = 0.25
local POUR_WANDER = 0.6

-- The surface never comes lower than FILM off the floor
local FILM = 0.02

-- Only moved while on screen, within this many studs of the camera
local VIEW_DISTANCE = 50

--[=[
	Further off, or off screen, the surface still stands at the tank's level,
	flat: put down again once the level settles, or as it moves by this much of
	the tank's depth. The tank is seen from further than VIEW_DISTANCE -- the
	spawn intro's cutscene shows it from far off -- and its surface, made at
	the top, stood full there till the camera came back to the player (the
	user, 12-04: "while cutscenepath is running the oiltank is full of
	petrol").
]=]
local FAR_STEP = 0.02

-- The most one frame moves it on, in seconds: a hitch slows it down rather
-- than throwing it about
local MAX_STEP = 1 / 30

-- How big the speck that holds the mesh's size is, in studs
local SPECK = 1e-3

-- The petrol's look where the part's own comes from a texture, which the
-- liquid cannot wear: near black, smooth
local PETROL_COLOR = Color3.fromRGB(14, 13, 12)
local PETROL_MATERIAL = Enum.Material.SmoothPlastic

local EPSILON = 1e-4

local PART_OPTIONS = {
	CollisionFidelity = Enum.CollisionFidelity.Box,
	RenderFidelity = Enum.RenderFidelity.Precise,
}

local rng = Random.new()

-- The convex hull of `points`, going round (Andrew's monotone chain)
local function hullOf(points: { Vector2 }): { Vector2 }
	table.sort(points, function(a, b)
		return a.X < b.X or (a.X == b.X and a.Y < b.Y)
	end)
	local function turn(o: Vector2, a: Vector2, b: Vector2): number
		return (a.X - o.X) * (b.Y - o.Y) - (a.Y - o.Y) * (b.X - o.X)
	end
	local lower, upper = {}, {}
	for _, point in points do
		while #lower >= 2 and turn(lower[#lower - 1], lower[#lower], point) <= 0 do
			table.remove(lower)
		end
		table.insert(lower, point)
	end
	for i = #points, 1, -1 do
		local point = points[i]
		while #upper >= 2 and turn(upper[#upper - 1], upper[#upper], point) <= 0 do
			table.remove(upper)
		end
		table.insert(upper, point)
	end
	table.remove(lower)
	table.remove(upper)
	for _, point in upper do
		table.insert(lower, point)
	end
	return lower
end

--[=[
	The outline of `petrol` read off its collision shape, for a mesh that
	cannot be read itself: cast at from all round, SECTORS ways, at each of
	CAST_HEIGHTS, in its own frame -- and in studs at `size`, however big it
	stands just now (shrunk away mid level-up, say). Nil where it collides only
	as a box, which says nothing of its shape, or where nothing was hit.
]=]
local function castOutline(petrol: MeshPart, size: Vector3): { Vector2 }?
	if petrol.CollisionFidelity == Enum.CollisionFidelity.Box or not petrol:IsDescendantOf(workspace) then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { petrol }
	params.CollisionGroup = petrol.CollisionGroup

	local frame, now = petrol.CFrame, petrol.Size
	local reach = now.Magnitude
	-- Only this client's copy of the tank, and only for as long as this takes
	local queried = petrol.CanQuery
	petrol.CanQuery = true
	local hits = {}
	for _, height in CAST_HEIGHTS do
		for m = 0, SECTORS - 1 do
			local angle = 2 * math.pi * m / SECTORS
			local way = Vector3.new(math.cos(angle), 0, math.sin(angle))
			local from = frame * (way * reach + Vector3.yAxis * (now.Y * height))
			local hit = workspace:Raycast(from, frame:VectorToWorldSpace(-way * reach), params)
			if hit then
				local at = frame:PointToObjectSpace(hit.Position)
				table.insert(hits, Vector2.new(at.X / now.X * size.X, at.Z / now.Z * size.Z))
			end
		end
	end
	petrol.CanQuery = queried

	local hull = hullOf(hits)
	return if #hull >= 3 then hull else nil
end

--[=[
	The shape of `petrol` seen from above, in its own frame and studs: the
	corners round it, in order, and where they were read from. A block's own
	four; a mesh's read off the top of the mesh itself -- or, where the mesh
	cannot be read (only one the experience's owner owns can be), off its
	collision shape (castOutline) -- or failing both, an oval the size of the
	part, which stays inside whatever shape it is. Nil for anything else.
	Yields, reading a mesh.
]=]
local function outlineOf(petrol: BasePart): ({ Vector2 }?, string?)
	local size = petrol.Size
	local halfX, halfZ = size.X / 2, size.Z / 2
	if petrol:IsA("Part") then
		if petrol.Shape ~= Enum.PartType.Block then
			return nil
		end
		return {
			Vector2.new(-halfX, -halfZ),
			Vector2.new(halfX, -halfZ),
			Vector2.new(halfX, halfZ),
			Vector2.new(-halfX, halfZ),
		}, "block"
	end
	if not petrol:IsA("MeshPart") then
		return nil
	end

	local read, mesh = pcall(AssetService.CreateEditableMeshAsync, AssetService, petrol.MeshContent, { FixedSize = true })
	if read and mesh then
		local points, low, high = {}, nil, nil
		for _, vertex in mesh:GetVertices() do
			local point = mesh:GetPosition(vertex)
			low = if low then low:Min(point) else point
			high = if high then high:Max(point) else point
			table.insert(points, point)
		end
		mesh:Destroy()

		if low and high then
			-- The mesh as the part draws it: its middle on the part's, stretched to its size
			local span = high - low
			if span.X > EPSILON and span.Z > EPSILON then
				local middle = (low + high) / 2
				local band = high.Y - span.Y * TOP_BAND
				local tops = {}
				for _, point in points do
					if point.Y >= band then
						table.insert(
							tops,
							Vector2.new((point.X - middle.X) / span.X * size.X, (point.Z - middle.Z) / span.Z * size.Z)
						)
					end
				end
				local hull = hullOf(tops)
				if #hull >= 3 then
					return hull, "mesh"
				end
			end
		end
	end

	local cast = castOutline(petrol, size)
	if cast then
		return cast, "collision shape"
	end
	warn(
		"[TankLiquid] the petrol's shape could not be read, its liquid is an oval the size of it:",
		if read then "its mesh has no top" else mesh,
		if petrol.CollisionFidelity == Enum.CollisionFidelity.Box
			then "-- and it collides only as a box: give it Hull collision for its shape to be read off that"
			else ""
	)

	local oval = {}
	for m = 0, SECTORS - 1 do
		local angle = 2 * math.pi * m / SECTORS
		table.insert(oval, Vector2.new(math.cos(angle) * halfX, math.sin(angle) * halfZ))
	end
	return oval, "oval"
end

-- How far from `from`, going `direction`, the edge of the convex `outline` is
local function reachOf(outline: { Vector2 }, from: Vector2, direction: Vector2): number
	local nearest = math.huge
	for i, a in outline do
		local edge = outline[i % #outline + 1] - a
		local across = direction.X * edge.Y - direction.Y * edge.X
		if math.abs(across) > 1e-9 then
			local offset = a - from
			local t = (offset.X * edge.Y - offset.Y * edge.X) / across
			local s = (offset.X * direction.Y - offset.Y * direction.X) / across
			if t > 0 and s >= -1e-6 and s <= 1 + 1e-6 then
				nearest = math.min(nearest, t)
			end
		end
	end
	return if nearest < math.huge then nearest else 0
end

-- Whether the engine sets a mesh's points all in one go (BatchSetValues):
-- tried on the surface lowered a little, and read back
local function batchWorks(mesh, vertices: { number }, points: { Vector3 }): boolean
	local lowered = table.create(#points)
	for i, point in points do
		lowered[i] = point - Vector3.yAxis * 0.01
	end
	local ok = pcall(function()
		mesh:BatchSetValues(vertices, lowered)
	end)
	if not ok then
		return false
	end
	for _, i in { 1, #vertices // 2, #vertices } do
		if (mesh:GetPosition(vertices[i]) - lowered[i]).Magnitude > 1e-4 then
			return false
		end
	end
	return true
end

--[=[
	The liquid's mesh, standing `height` deep at the most over `outline`:

	  - its surface, a web of points to be moved -- one in the middle, and
	    RINGS rings round it out to the outline, cut along SECTORS directions
	    and every corner of the outline -- flat and in order, as `surface`;
	  - walls from the floor up to the surface's edge, with normals of their
	    own, so the rim reads as an edge;
	  - the floor;
	  - and a speck up at the top, which keeps the mesh's size the same however
	    low the surface goes.

	About the middle of the outline's box, as a MeshPart draws its mesh:
	`shift` is where that middle is, off the part's. Every triangle wound to
	face out. Nil, and why, where the engine will not make it.
]=]
local function buildMesh(outline: { Vector2 }, height: number)
	local made, mesh = pcall(AssetService.CreateEditableMesh, AssetService)
	if not made or not mesh then
		return nil, mesh
	end

	-- The outline's box, and the outline moved onto its middle
	local low, high = outline[1], outline[1]
	for _, corner in outline do
		low, high = low:Min(corner), high:Max(corner)
	end
	local shift = (low + high) / 2
	local shape = table.create(#outline)
	local middle = Vector2.zero
	for i, corner in outline do
		shape[i] = corner - shift
		middle += shape[i]
	end
	middle /= #shape

	-- Every direction the surface is cut along: evenly round, and through each corner
	local angles = {}
	for m = 0, SECTORS - 1 do
		table.insert(angles, 2 * math.pi * m / SECTORS)
	end
	for _, corner in shape do
		local towards = corner - middle
		table.insert(angles, math.atan2(towards.Y, towards.X) % (2 * math.pi))
	end
	table.sort(angles)
	local directions = {}
	for _, angle in angles do
		if #directions == 0 or angle - directions[#directions].angle > 1e-4 then
			-- Which way it points, and how far out the outline is that way
			table.insert(directions, { angle = angle, unit = Vector2.zero, reach = 0 })
		end
	end
	if 2 * math.pi - directions[#directions].angle + directions[1].angle < 1e-4 then
		table.remove(directions)
	end
	for _, direction in directions do
		direction.unit = Vector2.new(math.cos(direction.angle), math.sin(direction.angle))
		direction.reach = reachOf(shape, middle, direction.unit)
	end

	local halfH = height / 2
	local surface, points = {}, {}
	local built, problem = pcall(function()
		-- `a`, `b`, `c` each a vertex and its normal, turned to face `out`
		local function triangle(a, b, c, out: Vector3)
			local pa, pb, pc = mesh:GetPosition(a[1]), mesh:GetPosition(b[1]), mesh:GetPosition(c[1])
			if (pb - pa):Cross(pc - pa):Dot(out) < 0 then
				b, c = c, b
			end
			local face = mesh:AddTriangle(a[1], b[1], c[1])
			mesh:SetFaceNormals(face, { a[2], b[2], c[2] })
		end
		local function quad(a, b, c, d, out: Vector3)
			triangle(a, b, c, out)
			triangle(a, c, d, out)
		end
		local function point(at: Vector2, y: number): Vector3
			return Vector3.new(at.X, y, at.Y)
		end

		-- The surface, built full so the walls under it have room to stand
		local function surfacePoint(at: Vector2)
			local position = point(at, halfH)
			local vertex = mesh:AddVertex(position)
			table.insert(surface, vertex)
			table.insert(points, position)
			return { vertex, mesh:AddNormal() }
		end
		local centre = surfacePoint(middle)
		local rings = {}
		for k = 1, RINGS do
			rings[k] = {}
			for m, direction in directions do
				rings[k][m] = surfacePoint(middle + direction.unit * (direction.reach * k / RINGS))
			end
		end
		local count = #directions
		for m = 1, count do
			local n = m % count + 1
			triangle(centre, rings[1][m], rings[1][n], Vector3.yAxis)
			for k = 1, RINGS - 1 do
				quad(rings[k][m], rings[k][n], rings[k + 1][n], rings[k + 1][m], Vector3.yAxis)
			end
		end

		-- The walls, and the floor under them
		local edge = rings[RINGS]
		local floorCentre = { mesh:AddVertex(point(middle, -halfH)), mesh:AddNormal() }
		local upper, lower, floor = {}, {}, {}
		for m, corner in edge do
			local at = mesh:GetPosition(corner[1])
			upper[m] = { corner[1], mesh:AddNormal() }
			lower[m] = { mesh:AddVertex(Vector3.new(at.X, -halfH, at.Z)), mesh:AddNormal() }
			floor[m] = { lower[m][1], mesh:AddNormal() }
		end
		for m = 1, count do
			local n = m % count + 1
			-- Out from the middle, between the two directions it stands across
			quad(upper[m], upper[n], lower[n], lower[m], point(directions[m].unit + directions[n].unit, 0))
			triangle(floorCentre, floor[m], floor[n], -Vector3.yAxis)
		end

		-- The speck, up at the top over the middle
		local top = point(middle, halfH)
		local face = mesh:AddTriangle(
			mesh:AddVertex(top),
			mesh:AddVertex(top + Vector3.xAxis * SPECK),
			mesh:AddVertex(top + Vector3.zAxis * SPECK)
		)
		mesh:SetFaceNormals(face, { mesh:AddNormal(), mesh:AddNormal(), mesh:AddNormal() })
	end)
	if not built then
		mesh:Destroy()
		return nil, problem
	end

	local batch = batchWorks(mesh, surface, points)
	for i, vertex in surface do
		mesh:SetPosition(vertex, points[i])
	end
	return {
		mesh = mesh,
		content = Content.fromObject(mesh),
		surface = surface,
		points = points,
		positions = table.create(#surface),
		batch = batch,
		shift = shift,
		width = high.X - low.X,
		depth = high.Y - low.Y,
	}
end

-- Puts the surface's points where `liquid` has them
local function write(liquid)
	local mesh, surface, positions = liquid.mesh, liquid.surface, liquid.positions
	if liquid.batch then
		if pcall(mesh.BatchSetValues, mesh, surface, positions) then
			return
		end
		liquid.batch = false
	end
	for i, vertex in surface do
		mesh:SetPosition(vertex, positions[i])
	end
end

-- Whether a ball `radius` studs across about `center` is on screen, within
-- VIEW_DISTANCE of the camera
local function seen(camera: Camera, center: Vector3, radius: number): boolean
	if (center - camera.CFrame.Position).Magnitude - radius > VIEW_DISTANCE then
		return false
	end
	local point = camera:WorldToViewportPoint(center)
	if point.Z < -radius then
		return false
	end
	local viewport = camera.ViewportSize
	local reach = radius * (viewport.Y / 2) / math.tan(math.rad(camera.FieldOfView) / 2) / math.max(point.Z, 1e-2)
	return point.X > -reach and point.X < viewport.X + reach and point.Y > -reach and point.Y < viewport.Y + reach
end

-- Every liquid moving now: its state, for how much it moves (TankLiquid.motion)
local live = {}

--[=[
	How much the tank's petrol moves now, 0 to 1: fillMotion at the level its
	liquid stands at -- the most of any liquid there is (two, for a moment, as
	the tank is upgraded) -- whether it is on screen or not. Nil while there is
	none: not made yet, or the engine would not make one. What the tank's water
	sound goes by (TankSoundsController).
]=]
function TankLiquid.motion(): number?
	local most = nil
	for state in live do
		if state.motion then
			most = math.max(most or 0, state.motion)
		end
	end
	return most
end

-- The same rule, for a fill (0 to 1) given outright
TankLiquid.fillMotion = fillMotion

--[=[
	Shows `petrol` -- a tank's Petrol part, a mesh or a block -- as a liquid, up
	to `height` studs deep when the tank is full, its level followed every
	frame. The part is hidden while the liquid stands in for it. Gone, and the
	part back, by the function handed back, or by itself once the part leaves
	the world.
]=]
function TankLiquid.attach(petrol: BasePart, height: number): () -> ()
	local state = {
		alive = true,
		connections = {},
		part = nil :: MeshPart?,
		liquid = nil :: any,
		-- The part's own decals and textures, hidden along with it
		looks = {} :: { Instance },
		-- How much it moves at the level it stands at now (TankLiquid.motion)
		motion = nil :: number?,
	}

	local function detach()
		if not state.alive then
			return
		end
		state.alive = false
		live[state] = nil
		for _, connection in state.connections do
			connection:Disconnect()
		end
		if state.part then
			state.part:Destroy()
		end
		if state.liquid then
			state.liquid.mesh:Destroy()
		end
		petrol.LocalTransparencyModifier = 0
		for _, look in state.looks do
			look.LocalTransparencyModifier = 0
		end
	end

	table.insert(
		state.connections,
		petrol.AncestryChanged:Connect(function()
			if not petrol:IsDescendantOf(game) then
				detach()
			end
		end)
	)

	task.spawn(function()
		-- Its shape from above, and its size, as it stands now
		local footprint = petrol.Size
		local outline = outlineOf(petrol)
		if not (outline and state.alive) then
			return
		end
		local liquid, problem = buildMesh(outline, height)
		if not liquid then
			warn("[TankLiquid] the tank keeps its plain petrol, the liquid could not be made:", problem)
			return
		end
		state.liquid = liquid

		local made, part = pcall(AssetService.CreateMeshPartAsync, AssetService, liquid.content, PART_OPTIONS)
		if not made then
			made, part = pcall(AssetService.CreateMeshPartAsync, AssetService, liquid.content)
		end
		if not made then
			warn("[TankLiquid] the tank keeps its plain petrol, the liquid could not be made:", part)
			detach()
			return
		end
		if not state.alive then
			part:Destroy()
			return
		end
		state.part = part

		-- The Petrol part's own look, on what stands in for it -- unless that
		-- comes from a texture, which has no colour to copy
		local textured = petrol:FindFirstChildOfClass("SurfaceAppearance") ~= nil
			or (petrol:IsA("MeshPart") and petrol.TextureID ~= "")
		part.Name = "Liquid"
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.Color = if textured then PETROL_COLOR else petrol.Color
		part.Material = if textured then PETROL_MATERIAL else petrol.Material
		part.Reflectance = petrol.Reflectance
		part.Transparency = petrol.Transparency
		part.CastShadow = petrol.CastShadow

		-- Each point of the surface: where it is across the tank, its share of
		-- each way's slosh, and of each ripple
		local width, depth = liquid.width, liquid.depth
		local count = #liquid.surface
		local across, along = table.create(count), table.create(count)
		local tipX, tipZ, swellX, swellZ = table.create(count), table.create(count), table.create(count), table.create(count)
		for v, point in liquid.points do
			local u = math.clamp((point.X + width / 2) / width, 0, 1)
			local w = math.clamp((point.Z + depth / 2) / depth, 0, 1)
			across[v], along[v] = point.X, point.Z
			tipX[v], tipZ[v] = math.cos(math.pi * u), math.cos(math.pi * w)
			swellX[v], swellZ[v] = math.cos(2 * math.pi * u), math.cos(2 * math.pi * w)
		end
		local ripples = {}
		for r, ripple in RIPPLES do
			local direction = rng:NextUnitVector()
			direction = Vector3.new(direction.X, 0, direction.Z)
			direction = if direction.Magnitude > 1e-3 then direction.Unit else Vector3.xAxis
			local number = 2 * math.pi / (ripple.length * math.max(width, depth))
			local tall = ripple.height * math.max(width, depth)
			local sines, cosines = table.create(count), table.create(count)
			for v = 1, count do
				local at = number * (across[v] * direction.X + along[v] * direction.Z)
				sines[v] = tall * math.sin(at)
				cosines[v] = tall * math.cos(at)
			end
			ripples[r] = {
				sines = sines,
				cosines = cosines,
				turn = number * ripple.speed,
				phase = rng:NextNumber(0, 2 * math.pi),
				c = 1,
				s = 0,
			}
		end

		-- The slosh's springs: how far each mode stands out (studs) and how fast
		local first = 2 * math.pi * SLOSH_FREQUENCY
		local second = first * SECOND_MODE
		local modes = {
			{ spin = first, at = 0, speed = 0 }, -- tipping across X
			{ spin = first, at = 0, speed = 0 }, -- tipping across Z
			{ spin = second, at = 0, speed = 0 }, -- swelling across X
			{ spin = second, at = 0, speed = 0 }, -- swelling across Z
		}
		-- Knocks still to be taken up, by mode (see KNOCK_TIME)
		local pending = { 0, 0, 0, 0 }
		-- `amount` studs of slosh, along `angle` round the tank -- or any way
		local function knock(amount: number, angle: number?)
			if amount <= 0 then
				return
			end
			local way = angle or rng:NextNumber(0, 2 * math.pi)
			pending[1] += amount * first * math.cos(way)
			pending[2] += amount * first * math.sin(way)
			pending[3] += amount * 0.35 * second * math.cos(2 * way)
			pending[4] += amount * 0.35 * second * math.sin(2 * way)
		end
		local pourAngle = rng:NextNumber(0, 2 * math.pi)

		-- A hit on the tank: the bigger the share of its health it takes, the
		-- harder it sloshes
		local health = workspace:GetAttribute("CurrentHP")
		table.insert(
			state.connections,
			workspace:GetAttributeChangedSignal("CurrentHP"):Connect(function()
				local now = workspace:GetAttribute("CurrentHP")
				local most = workspace:GetAttribute("MaxHP")
				if type(now) == "number" and type(health) == "number" and now < health then
					local share = if type(most) == "number" and most > 0 then (health - now) / most else 0
					knock(math.clamp(share * SLOSH_HIT, SLOSH_KNOCK, SLOSH_MAX))
				end
				health = now
			end)
		)

		-- The sway's own start (SWAY_*): which way it first tips, and where in
		-- its rocking and swelling it begins, so no two tanks sway together
		local swayReach = SWAY_TIP * math.max(width, depth)
		local swayWay = rng:NextNumber(0, 2 * math.pi)
		local swayPhase = rng:NextNumber(0, 2 * math.pi)
		local swellPhase = rng:NextNumber(0, 2 * math.pi)

		local clock, agitation = 0, 1
		local level = nil
		-- The level the surface was last put down flat at, while still (fillMotion)
		local flatAt = nil
		local full = Vector3.new(width, height, depth)

		-- The surface put down flat at `now`, between a film off the floor and the top
		local function lay(now: number)
			flatAt = now
			local positions = liquid.positions
			local flat = math.clamp(now, FILM, height) - height / 2
			for v = 1, count do
				positions[v] = Vector3.new(across[v], flat, along[v])
			end
			write(liquid)
		end

		local function step(realDt: number)
			realDt = math.min(realDt, MAX_STEP)
			-- The world's time, slowed in slow motion: the ripples and the slosh
			-- with it -- but not how fast the level moves, which is the server's
			local dt = realDt * worldClock.scale()
			clock += dt
			local camera = workspace.CurrentCamera
			local size = petrol.Size
			-- Shrinking away with the tank on an upgrade: followed, the level
			-- read as it would be at full size
			local scale = size.X / footprint.X
			if not camera or scale <= 1e-3 then
				return
			end
			local now = size.Y / scale

			-- The level moving: the surface knocked about, and its ripples busier
			local moved = if level then now - level else 0
			level = now
			pourAngle += rng:NextNumber(-POUR_WANDER, POUR_WANDER) * dt
			knock(math.min(math.abs(moved) * SLOSH_POUR, SLOSH_MAX), pourAngle)
			local rate = if realDt > 0 then math.abs(moved) / realDt else 0
			local stirred = 1 + math.min(rate * AGITATION, AGITATION_MAX - 1)
			local settle = if stirred > agitation then AGITATION_RISE else AGITATION_SETTLE
			agitation += (stirred - agitation) * (1 - math.exp(-dt / settle))

			-- The knocks taken up, a little each frame
			local take = 1 - math.exp(-dt / KNOCK_TIME)
			for i, mode in modes do
				local share = pending[i] * take
				pending[i] -= share
				mode.speed += share
			end

			-- The springs moved on, and never sloshing further than SLOSH_MAX
			for _, mode in modes do
				mode.speed += (-mode.spin * mode.spin * mode.at - 2 * SLOSH_DAMPING * mode.spin * mode.speed) * dt
				mode.at += mode.speed * dt
				local reach = math.sqrt(mode.at * mode.at + (mode.speed / mode.spin) ^ 2)
				if reach > SLOSH_MAX then
					mode.at *= SLOSH_MAX / reach
					mode.speed *= SLOSH_MAX / reach
				end
			end

			-- Standing where the Petrol part stands, at its size, over its middle
			local frame = petrol.CFrame
				* CFrame.new(liquid.shift.X * scale, -size.Y / 2 + height * scale / 2, liquid.shift.Y * scale)
			if part.CFrame ~= frame then
				part.CFrame = frame
			end
			local wanted = full * scale
			if part.Size ~= wanted then
				part.Size = wanted
			end

			-- How much it all moves at this fill: nothing empty or full, the most
			-- half full (fillMotion). Kept whether it is seen or not: the tank's
			-- water is heard by it (TankLiquid.motion).
			local motion = fillMotion(now / height)
			state.motion = motion

			-- Far or off screen: nothing moving, but its level kept (FAR_STEP)
			if not seen(camera, frame.Position, full.Magnitude * scale / 2) then
				if flatAt == nil or math.abs(now - flatAt) >= FAR_STEP * height or (moved == 0 and flatAt ~= now) then
					lay(now)
				end
				return
			end

			-- Not moving, the surface is put down flat once, and left as it is
			-- till the level or the fill moves it
			local positions = liquid.positions
			if motion <= 0 then
				if flatAt ~= now then
					lay(now)
				end
				return
			end
			flatAt = nil

			-- The sway (SWAY_*): the tip going round the tank on its ellipse,
			-- the ellipse turning slowly, swelling and easing as it goes; and
			-- the middle rising and falling against the walls
			local phase = 2 * math.pi * clock / SWAY_PERIOD + swayPhase
			local way = swayWay + SWAY_WANDER * clock + 0.6 * math.sin(0.17 * clock)
			local reach = swayReach * (1 - SWAY_BREATHE / 2 + SWAY_BREATHE / 2 * math.sin(0.31 * clock + swayPhase))
			local rockX, rockZ = math.cos(phase), SWAY_SWIRL * math.sin(phase)
			local cosWay, sinWay = math.cos(way), math.sin(way)
			local swell = swayReach * SWAY_SWELL

			-- The surface: the level, then the sway, the slosh and the ripples
			-- all by how much it moves at this fill -- between a film off the
			-- floor and the top
			local ripple = motion * agitation
			for _, wave in ripples do
				local turn = wave.turn * clock + wave.phase
				wave.c, wave.s = math.cos(turn), math.sin(turn)
			end
			local a = (modes[1].at + reach * (rockX * cosWay - rockZ * sinWay)) * motion
			local b = (modes[2].at + reach * (rockX * sinWay + rockZ * cosWay)) * motion
			local c = (modes[3].at + swell * math.sin(1.7 * phase + swellPhase)) * motion
			local d = (modes[4].at + swell * math.sin(1.83 * phase + 1.3 * swellPhase)) * motion
			for v = 1, count do
				local rise = 0
				for _, wave in ripples do
					rise += wave.sines[v] * wave.c - wave.cosines[v] * wave.s
				end
				local surface = now + a * tipX[v] + b * tipZ[v] + c * swellX[v] + d * swellZ[v] + rise * ripple
				surface = math.clamp(surface, FILM, height)
				positions[v] = Vector3.new(across[v], surface - height / 2, along[v])
			end
			write(liquid)
		end

		part.Size = full
		part.CFrame = petrol.CFrame
			* CFrame.new(liquid.shift.X, -petrol.Size.Y / 2 + height / 2, liquid.shift.Y)
		part.Parent = petrol.Parent
		petrol.LocalTransparencyModifier = 1
		for _, look in petrol:GetChildren() do
			if look:IsA("Decal") then
				look.LocalTransparencyModifier = 1
				table.insert(state.looks, look)
			end
		end
		table.insert(state.connections, RunService.Heartbeat:Connect(Profiler.wrap("Petrol.TankLiquid", step)))
		live[state] = true
		step(0)
	end)

	return detach
end

return TankLiquid
