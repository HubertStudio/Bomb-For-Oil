--!nonstrict
--!native

--[=[
	Petrol pockets as balls of black liquid, on this client only: in place of a
	pocket's own look, a near-perfect sphere whose surface never stops moving
	-- waves running over it, the whole of it squashing and stretching a
	little the way a drop does, and the light sliding over it all -- the way
	terrain water looks, but round, which terrain on its 4-stud grid can never
	be.

	The spheres are EditableMeshes, and there are only ever POOL_SIZE of them
	however many pockets there are. Each pocket shows one of them on a MeshPart
	of its own, at its own size and turned its own way, slowly turning, so no
	two look alike. A sphere's waves only move while a pocket showing it is on
	screen within VIEW_DISTANCE, and not buried in the mine's rock (openTo) --
	one sphere at a time, turn about (SHAPE_EVERY) -- and a pocket only takes
	one on once the camera has come within DRESS_DISTANCE, the nearest first.
	A pocket looked at shows one finer ball instead (FINE_DETAIL), shaped by
	its sphere's own waves: the only one there is.
	With no pocket anywhere near, none of it runs at all.

	The server's pocket stays what it is -- its prompt, its draining, its
	shrinking as it drains, which the sphere follows -- only hidden on this
	client. What the look ray aims at stays its own look too: a Hitbox the
	size of it, which the sphere, bigger than the pocket and turning, is
	never measured into. Where the engine will not make the mesh (its memory
	budget, the experience's settings), pockets keep their own look.
]=]

local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")

local LocalPlayer = Players.LocalPlayer

local Observers = shared("Observers")
local Spring = shared("Spring")
local PromptHighlightController = shared("PromptHighlightController")
local pocketLabel = shared("pocketLabel")

local POCKET_TAG = "PetrolPocket"

-- The part PromptHighlightController's look ray measures a model by, where
-- the model has one
local HITBOX_NAME = "Hitbox"

-- How many spheres there are to share out among the pockets
local POOL_SIZE = 3

-- How finely a sphere is cut: an icosahedron's faces each an even grid this
-- many to a side (ball), 10 * DETAIL^2 + 2 points -- 642 at 8, round to the
-- eye however close
local DETAIL = 8

-- How finely the one finer ball is cut, shown in place of a looked-at
-- pocket's sphere (_fineFor): 2562 points at 16, enough of them to the wave
-- that the tall quick waves and ripples of a livened-up pocket
-- (EXCITE_HEIGHT, AGITATION) bend rather than show their facets. Only ever
-- the one, and only while a pocket is looked at: four times the work of a
-- sphere, on one ball. 1212 at 11 is half that, a little less smooth.
local FINE_DETAIL = 16

--[=[
	The waves, on a ball of radius 1. Each rings the ball about a direction of
	its own and runs along it, `height` out and in, `rings` radians of wave to
	a unit along -- the low ones a slosh from side to side, the high ones
	ripples -- at `speed` radians a second, a little off that on each sphere,
	and either way. Two broad and slow, three finer and quicker over them, all
	of it WOBBLE as much. What the ball loses on one side it gains on another:
	it never swells or shrinks as a whole.
]=]
local WAVES = {
	{ height = 0.028, rings = 2.6, speed = 1.2 },
	{ height = 0.023, rings = 3.2, speed = 0.9 },
	{ height = 0.011, rings = 5.5, speed = 2.9 },
	{ height = 0.01, rings = 6.5, speed = 3.5 },
	{ height = 0.009, rings = 7.5, speed = 4.1 },
}

--[=[
	Under the waves, the whole ball squashing and stretching the way a drop of
	liquid does: longer about an axis of its own and narrower round its middle,
	then the other way -- `height` out at its ends and half that in round its
	middle, so it never swells or shrinks either -- at `speed` radians a
	second, a little off that on each sphere. WOBBLE as much, like the waves.
]=]
local SQUASHES = {
	{ height = 0.035, speed = 1.7 },
	{ height = 0.028, speed = 2.3 },
}
local WOBBLE = 1

--[=[
	A pocket looked at -- the dot on it, ready to take a hose
	(PromptHighlightController) -- livens up, on a spring that overshoots and
	settles: EXCITE_LOOKED of it, EXCITE_HELD while the click is held on it,
	none again once looked away from. At an excitement of 1 its waves and
	squashes are EXCITE_HEIGHT taller, quick ripples of its own run over them
	(AGITATION), and the whole ball is EXCITE_POP bigger -- stretched along its
	own up by EXCITE_SQUISH for every unit a second the excitement is changing,
	and pulled in half that round its middle: the jelly of it.

	The taller waves and the ripples are on the finer ball only, which it
	shows in its sphere's place while looked at or settling back from it
	(EXCITE_FINE): its sphere is shared (POOL_SIZE), and another pocket
	showing it stays as it was. Both come to nothing as the excitement does,
	so the swap back to the sphere shows nothing. The pop and the jelly are
	each pocket's own part.
]=]
local EXCITE_LOOKED = 1
local EXCITE_HELD = 1.6
local EXCITE_SPEED = 14
local EXCITE_DAMPER = 0.35
local EXCITE_HEIGHT = 1.4
local EXCITE_POP = 0.06
local EXCITE_SQUISH = 0.012

--[=[
	The quick ripples of a livened-up pocket, on the finer ball only, as the
	waves are (WAVES) but finer and quicker, at an excitement of 1 -- a
	direction, a place in its turn and either way rolled for each, once. They
	run on a clock of their own: at nothing when the pocket is calm, they need
	not keep to its sphere's.
]=]
local AGITATION = {
	{ height = 0.012, rings = 9, speed = 6 },
	{ height = 0.01, rings = 11, speed = 7.5 },
}
-- The most the jelly ever stretches it, either way, as a share of its size
local SQUISH_MOST = 0.25
-- Looked at, or livelier than this either way, a pocket shows the finer ball
-- (FINE_DETAIL) in place of its sphere
local EXCITE_FINE = 0.01

-- Near black and smooth: nothing mirrored in it, only the light catching the
-- waves
local LIQUID_COLOR = Color3.fromRGB(14, 13, 12)
local LIQUID_MATERIAL = Enum.Material.SmoothPlastic
local LIQUID_REFLECTANCE = 0

-- How fast a pocket's sphere turns, about an axis of its own: somewhere
-- between these, radians a second
local SPIN_MIN = 0.08
local SPIN_MAX = 0.2

-- How quickly a sphere takes up its pocket's size (per second) as the server
-- shrinks the pocket draining it: a slide, not the server's steps
local SIZE_RATE = 6

--[=[
	The units a pocket holds, painted on its ball (pocketLabel) -- the user,
	11-17: "it should be like pasted on the mesh, folowing its fluctuations".
	A pocket near enough to move (_near) and on screen takes a label of its
	own -- no more than MAX_LABELS at once, each a texture of its own, which
	the engine keeps a small budget for -- and its ball turns to face the eye,
	lazily (FACE_RATE), leaning off straight on a little its own way
	(FACE_TILT) and swaying (FACE_SWAY), so the writing reads; the waves carry
	it about with them. Out of reach again, it gives the label up and turns on
	as it did.

	The units are the server's (Petrol on the pocket: PetrolService), run
	down smoothly between its drains (UNITS_SMOOTH), and painted again no more
	often than LABEL_REDRAW.

	Only a pocket that can be seen wants a label: one buried in the mine's
	rock (openTo) never does, however near -- in the mine most of them are.
	The nearest wanting one has one first: a spare, a new one, the label of a
	pocket no longer seen, or else that of the furthest one seen, if that is
	STEAL_NEARER times as far. A label moving on is painted again, never made
	again. One label's work a frame (_labelFrame) -- one given out, one
	painted again, or before the first, pocketLabel made ready a piece -- the
	rest waiting a frame or two, unseen: no hitch as pockets come into sight
	together, or as the first one does. Where the engine will not make a
	label, it is not asked again for LABEL_RETRY seconds.
]=]
local MAX_LABELS = 6
local FACE_RATE = 2.5
local FACE_TILT = math.rad(9)
local FACE_SWAY, FACE_SWAY_SPEED = math.rad(3), 0.9
local UNITS_SMOOTH = 0.9
local LABEL_REDRAW = 0.2
-- Enough that two pockets about as far off never swap a label back and forth
-- as the camera bobs; little enough that the nearest are the ones labelled
local STEAL_NEARER = 1.2
local LABEL_RETRY = 5
local PETROL_ATTRIBUTE = "Petrol"
-- The ball's own colour while it wears a label: the texture's black is the
-- oil's then, whether the engine tints a texture by the colour or not
local LABELLED_COLOR = Color3.new(1, 1, 1)

-- Studs from the camera to a pocket: within VIEW_DISTANCE of its surface and
-- on screen, its sphere moves; further off it holds still. Within
-- DRESS_DISTANCE a pocket takes one on, looked for every DRESS_EVERY seconds
-- -- liquid to look at long before it is near enough to move -- the nearest
-- first, DRESS_AT_ONCE at a time (_dressNearest): each waits on the engine to
-- make its part, and the pockets about the camera are not to wait on the
-- whole mine's.
local VIEW_DISTANCE = 50
local DRESS_DISTANCE = 240
local DRESS_EVERY = 0.5
local DRESS_AT_ONCE = 6

--[=[
	Whether a pocket near can be seen at all, or is buried in the mine's rock
	(openTo): a ray from the camera to the side of its ball facing it, and
	failing that to four points round that side, meeting no rock on the way.
	Aimed SIGHT_REACH radii out, just off its surface, so rock touching it
	does not count. Each pocket near is looked at again every OPEN_EVERY
	seconds, no more than OPEN_CHECKS of them a frame, turn about.
]=]
local OPEN_EVERY = 0.2
local OPEN_CHECKS = 2
local SIGHT_REACH = 1.05

-- The least time between two shapings of the waves -- the pool's spheres,
-- turn about, and the finer ball: a little under a frame at 60 a second, so
-- there every frame still shapes; at more, the frames between leave the
-- shape as it was. The waves are slow, and look as smooth: half the work at
-- 144 frames a second.
local SHAPE_EVERY = 1 / 75

-- With no pocket within VIEW_DISTANCE -- and NEAR_MARGIN more, so the first
-- one is caught as it comes -- nothing is moved, measured or turned at all,
-- and that is looked over again only every NEAR_EVERY seconds: up at the base
-- the pockets cost nothing
local NEAR_MARGIN = 10
local NEAR_EVERY = 0.25

-- Studs from the player's character to a pocket's surface within which the
-- finer ball is made ready for it (_prepareFine), looked over with the
-- pockets near (NEAR_EVERY). From the character, as the look's own reach is
-- measured (PromptHighlightController), not the camera, which may stand well
-- behind it: always this far less that reach to make it ready in, and never
-- made at all for a player who never comes down to one
local FINE_PREPARE_DISTANCE = 60

-- The most a sphere's waves move on at once, after it has been still a while:
-- it carries on from where it was rather than jumping ahead
local MAX_STEP = 0.25

-- How big the specks that hold a mesh's size are, on a ball of radius 1: far
-- too small to ever be seen
local SPECK = 1e-4

--[=[
	How far out the waves can ever push a ball of radius 1, every one at its
	highest at once, and as excited as it gets (EXCITE_HELD) -- the ripples
	too. Every ball's mesh, the finer one's included, is held to a box this
	big either way (two specks at its corners), so whatever the waves do the
	mesh measures the same, and its MeshPart's size always means the same
	ball.
]=]
local BOUND = 1
local MOST_GAIN = 1 + EXCITE_HEIGHT * EXCITE_HELD
for _, wave in WAVES do
	BOUND += wave.height * WOBBLE * MOST_GAIN * (1 + math.abs(math.sin(wave.rings) / wave.rings))
end
for _, squash in SQUASHES do
	BOUND += squash.height * WOBBLE * MOST_GAIN
end
for _, ripple in AGITATION do
	BOUND += ripple.height * EXCITE_HELD * (1 + math.abs(math.sin(ripple.rings) / ripple.rings))
end

local PART_OPTIONS = {
	CollisionFidelity = Enum.CollisionFidelity.Box,
	RenderFidelity = Enum.RenderFidelity.Precise,
}

local rng = Random.new()

-- Work done ahead, off the frame (_prepareFine), goes a piece a frame: this
-- many points or triangles of a mesh to the piece, and a wave's laying out
-- over a ball, and a split of a ball, a piece each
local BUILD_CHUNK = 400

-- A frame's wait, between two pieces of work done ahead
local function pause()
	task.wait()
end

--[=[
	The points of a ball of radius 1 and its triangles, each wound to face
	out: an icosahedron with each face cut into an even grid of triangles,
	`frequency` to a side -- 10 * frequency^2 + 2 points, any number of them
	rather than only every fourth as halving the triangles over and over gives
	(642, 2562). With `pausing`, a frame's wait every few faces: done ahead,
	off the frame.
]=]
local function ball(frequency: number, pausing: (() -> ())?): ({ Vector3 }, { { number } })
	local t = (1 + math.sqrt(5)) / 2
	local points = {
		Vector3.new(-1, t, 0),
		Vector3.new(1, t, 0),
		Vector3.new(-1, -t, 0),
		Vector3.new(1, -t, 0),
		Vector3.new(0, -1, t),
		Vector3.new(0, 1, t),
		Vector3.new(0, -1, -t),
		Vector3.new(0, 1, -t),
		Vector3.new(t, 0, -1),
		Vector3.new(t, 0, 1),
		Vector3.new(-t, 0, -1),
		Vector3.new(-t, 0, 1),
	}
	for i, point in points do
		points[i] = point.Unit
	end
	local triangles = {
		{ 1, 12, 6 },
		{ 1, 6, 2 },
		{ 1, 2, 8 },
		{ 1, 8, 11 },
		{ 1, 11, 12 },
		{ 2, 6, 10 },
		{ 6, 12, 5 },
		{ 12, 11, 3 },
		{ 11, 8, 7 },
		{ 8, 2, 9 },
		{ 4, 10, 5 },
		{ 4, 5, 3 },
		{ 4, 3, 7 },
		{ 4, 7, 9 },
		{ 4, 9, 10 },
		{ 5, 10, 6 },
		{ 3, 5, 12 },
		{ 7, 3, 11 },
		{ 9, 7, 8 },
		{ 10, 9, 2 },
	}

	-- Each face cut into an even grid, `frequency` to a side, its points
	-- pushed out onto the ball. A point on an edge is the same point for the
	-- two faces either side of it, found by the edge and how far along: its
	-- ends in order, `step` of `frequency` from the lower.
	local edges = {}
	local function onEdge(from: number, to: number, step: number): number
		if step == 0 then
			return from
		elseif step == frequency then
			return to
		end
		if from > to then
			from, to, step = to, from, frequency - step
		end
		local key = (from * 64 + to) * 1024 + step
		local found = edges[key]
		if not found then
			table.insert(points, (points[from]:Lerp(points[to], step / frequency)).Unit)
			found = #points
			edges[key] = found
		end
		return found
	end

	local faces = triangles
	triangles = table.create(#faces * frequency * frequency)
	for f, face in faces do
		local a, b, c = face[1], face[2], face[3]
		local corner, alongB, alongC = points[a], points[b] - points[a], points[c] - points[a]
		-- [i][j] = the point i of the way to b and j to c, in frequency-ths
		local grid = {}
		for i = 0, frequency do
			local row = {}
			for j = 0, frequency - i do
				if j == 0 then
					row[j] = onEdge(a, b, i)
				elseif i == 0 then
					row[j] = onEdge(a, c, j)
				elseif i + j == frequency then
					row[j] = onEdge(b, c, j)
				else
					table.insert(points, (corner + alongB * (i / frequency) + alongC * (j / frequency)).Unit)
					row[j] = #points
				end
			end
			grid[i] = row
		end
		for i = 0, frequency - 1 do
			for j = 0, frequency - 1 - i do
				table.insert(triangles, { grid[i][j], grid[i + 1][j], grid[i][j + 1] })
				if i + j < frequency - 1 then
					table.insert(triangles, { grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1] })
				end
			end
		end
		if pausing and f % 4 == 0 then
			pausing()
		end
	end

	-- Counter-clockwise seen from outside: the side that is drawn
	for _, triangle in triangles do
		local a, b, c = points[triangle[1]], points[triangle[2]], points[triangle[3]]
		if (b - a):Cross(c - a):Dot(a + b + c) < 0 then
			triangle[2], triangle[3] = triangle[3], triangle[2]
		end
	end
	return points, triangles
end

-- [detail] = a ball cut that finely, its points and triangles, worked out
-- once
local shapes = {}

local function shapeOf(detail: number, pausing: (() -> ())?)
	local found = shapes[detail]
	if not found then
		local points, triangles = ball(detail, pausing)
		found = { points = points, triangles = triangles }
		shapes[detail] = found
	end
	return found
end

-- Whether the engine sets a mesh's points all in one go (BatchSetValues):
-- tried on a ball half the size, and read back
local function batchWorks(mesh, vertices: { number }, points: { Vector3 }): boolean
	local half = table.create(#points)
	for i, point in points do
		half[i] = point * 0.5
	end
	local ok = pcall(function()
		mesh:BatchSetValues(vertices, half)
	end)
	if not ok then
		return false
	end
	for _, i in { 1, #vertices // 2, #vertices } do
		if (mesh:GetPosition(vertices[i]) - half[i]).Magnitude > 1e-4 then
			return false
		end
	end
	return true
end

--[=[
	A ball of radius 1 cut `detail` to a side (ball), on an EditableMesh, its points
	at rest -- with the specks at the corners of BOUND that hold its size. Nil,
	and why, where the engine will not make it. With `pausing`, a frame's wait
	every BUILD_CHUNK points and triangles: done ahead, off the frame.
]=]
local function buildBall(detail: number, pausing: (() -> ())?)
	local shape = shapeOf(detail, pausing)
	local points, triangles = shape.points, shape.triangles
	local count = #points

	local made, mesh = pcall(AssetService.CreateEditableMesh, AssetService)
	if not made or not mesh then
		return nil, mesh
	end

	local vertices = table.create(count)
	local built, problem = pcall(function()
		-- A normal of its own at each point, worked out by the engine from the
		-- triangles round it -- again every time the surface moves
		local normals = table.create(count)
		for i, point in points do
			vertices[i] = mesh:AddVertex(point)
			normals[i] = mesh:AddNormal()
			if pausing and i % BUILD_CHUNK == 0 then
				pausing()
			end
		end
		-- The label's mapping (pocketLabel): a UV of its own at each point,
		-- straight on from the front, and the texture's black edge for the
		-- back -- fixed to the points, so the writing goes where the waves
		-- push them
		local uvs = table.create(count)
		for i, point in points do
			uvs[i] = mesh:AddUV(pocketLabel.uv(point))
			if pausing and i % BUILD_CHUNK == 0 then
				pausing()
			end
		end
		local blank = mesh:AddUV(pocketLabel.blank)
		for k, triangle in triangles do
			local a, b, c = triangle[1], triangle[2], triangle[3]
			local face = mesh:AddTriangle(vertices[a], vertices[b], vertices[c])
			mesh:SetFaceNormals(face, { normals[a], normals[b], normals[c] })
			if pocketLabel.isFront(points[a], points[b], points[c]) then
				mesh:SetFaceUVs(face, { uvs[a], uvs[b], uvs[c] })
			else
				mesh:SetFaceUVs(face, { blank, blank, blank })
			end
			if pausing and k % BUILD_CHUNK == 0 then
				pausing()
			end
		end

		-- The specks, at opposite corners of the box the waves stay in
		for _, side in { 1, -1 } do
			local corner = Vector3.one * (BOUND * side)
			local face = mesh:AddTriangle(
				mesh:AddVertex(corner),
				mesh:AddVertex(corner - Vector3.xAxis * (SPECK * side)),
				mesh:AddVertex(corner - Vector3.yAxis * (SPECK * side))
			)
			mesh:SetFaceNormals(face, { mesh:AddNormal(), mesh:AddNormal(), mesh:AddNormal() })
		end
	end)
	if not built then
		mesh:Destroy()
		return nil, problem
	end

	local batch = batchWorks(mesh, vertices, points)
	for i, vertex in vertices do
		mesh:SetPosition(vertex, points[i])
		if pausing and i % BUILD_CHUNK == 0 then
			pausing()
		end
	end

	return {
		mesh = mesh,
		content = Content.fromObject(mesh),
		vertices = vertices,
		points = points,
		heights = table.create(count, 1),
		positions = table.create(count),
		batch = batch,
	}
end

--[=[
	Waves and squashes of a ball's own, as `waves` and `squashes` have them --
	`scale` times as tall -- but each running a way of its own: about a
	direction or an axis rolled for it, a little off its speed -- a wave
	either way -- from a place in its turn rolled too. A sphere's, from WAVES
	and SQUASHES; the finer ball's ripples, from AGITATION.
]=]
local function rollWaves(waves, squashes, scale: number)
	local rolled = {}
	for _, wave in waves do
		table.insert(rolled, {
			direction = rng:NextUnitVector(),
			height = wave.height * scale,
			rings = wave.rings,
			speed = wave.speed * rng:NextNumber(0.85, 1.15) * (if rng:NextNumber() < 0.5 then -1 else 1),
			phase = rng:NextNumber(0, 2 * math.pi),
		})
	end
	for _, squash in squashes do
		table.insert(rolled, {
			axis = rng:NextUnitVector(),
			height = squash.height * scale,
			speed = squash.speed * rng:NextNumber(0.85, 1.15),
			phase = rng:NextNumber(0, 2 * math.pi),
		})
	end
	return rolled
end

--[=[
	`waves` laid out over `points`: each point's share of each worked out once,
	so moving them on is only a sum -- a wave's half along its run and its half
	across, a squash all across, as it stands where a wave runs. The same
	waves laid out over a finer ball's points move it just as they move the
	sphere's own. With `pausing`, a frame's wait after each: done ahead, off
	the frame.
]=]
local function layOut(points: { Vector3 }, waves, pausing: (() -> ())?)
	local count = #points
	local sines, cosines = {}, {}
	for w, wave in waves do
		if pausing and w > 1 then
			pausing()
		end
		local along, across = table.create(count, 0), table.create(count, 0)
		if wave.direction then
			local rings = wave.rings
			-- Its average over the ball, taken back off. How far along a point
			-- is spreads evenly over a sphere, so that is sin(rings)/rings of
			-- the wave's sideways half
			local mean = math.sin(rings) / rings
			for i, point in points do
				local at = rings * point:Dot(wave.direction)
				along[i] = wave.height * math.sin(at)
				across[i] = wave.height * (math.cos(at) - mean)
			end
		else
			for i, point in points do
				local reach = point:Dot(wave.axis)
				across[i] = wave.height * (1.5 * reach * reach - 0.5)
			end
		end
		sines[w], cosines[w] = along, across
	end
	return { sines = sines, cosines = cosines }
end

--[=[
	One sphere to share: a ball cut DETAIL to a side with waves of its own
	laid out over it. Nil, and why, where the engine will not make it. With
	`pausing`, a frame's wait between pieces: done off the frame (_sphere).
]=]
local function buildSphere(pausing: (() -> ())?)
	local sphere, problem = buildBall(DETAIL, pausing)
	if not sphere then
		return nil, problem
	end
	sphere.waves = rollWaves(WAVES, SQUASHES, WOBBLE)
	sphere.layout = layOut(sphere.points, sphere.waves, pausing)
	-- How far its waves have run, and when they last moved
	sphere.clock = 0
	sphere.movedAt = nil
	-- Whether a pocket on screen shows it, this frame, and whether its waves
	-- have moved on this frame already
	sphere.wanted = false
	sphere.flowed = false
	return sphere
end

--[=[
	The one finer ball, cut FINE_DETAIL to a side, shown in place of a
	looked-at pocket's sphere (_fineFor): shaped by that sphere's own waves,
	on that sphere's own clock -- laid out over its points once for each
	sphere it stands in for -- so the swap shows only a smoother surface. Its
	own ripples over them (AGITATION), laid out once, on a clock of their own.
	Made ahead, a piece a frame (_prepareFine).
]=]
local function buildFine()
	local fine, problem = buildBall(FINE_DETAIL, pause)
	if not fine then
		return nil, problem
	end
	-- [sphere] = that sphere's waves laid out over these points
	fine.layouts = {}
	local ripples = rollWaves(AGITATION, {}, 1)
	fine.ripples = {
		waves = ripples,
		layout = layOut(fine.points, ripples, pause),
		clock = 0,
		movedAt = nil,
	}
	return fine
end

-- Puts `sphere`'s points where its waves have them
local function write(sphere)
	local mesh, vertices, positions = sphere.mesh, sphere.vertices, sphere.positions
	if sphere.batch then
		if pcall(mesh.BatchSetValues, mesh, vertices, positions) then
			return
		end
		sphere.batch = false
	end
	for i, vertex in vertices do
		mesh:SetPosition(vertex, positions[i])
	end
end

-- Moves `waves`' clock -- a sphere's, or the finer ball's ripples' -- on to
-- `now`: by however long since it last moved, but never by more than MAX_STEP
local function advance(waves, now: number)
	local step = if waves.movedAt then math.min(now - waves.movedAt, MAX_STEP) else 0
	waves.clock += step
	waves.movedAt = now
end

-- Adds `waves`, laid out over a ball's points as `layout`, onto its
-- `heights`, at their clock `clock` and `gain` times as tall
local function addWaves(heights: { number }, waves, layout, clock: number, gain: number)
	local count = #heights
	for w, wave in waves do
		local turn = wave.phase + wave.speed * clock
		local along, across = math.cos(turn) * gain, math.sin(turn) * gain
		local sines, cosines = layout.sines[w], layout.cosines[w]
		for i = 1, count do
			heights[i] += sines[i] * along + cosines[i] * across
		end
	end
end

--[=[
	Puts `into`'s points where `sphere`'s waves have them now -- laid out over
	them as `layout` -- the taller for an excitement of `excite`, with
	`ripples` over them as much (the finer ball's own). A sphere's own ball
	is never excited: the pocket that is shows the finer ball instead.
]=]
local function shapeBall(into, layout, sphere, excite: number, ripples)
	local heights = into.heights
	local count = #heights
	for i = 1, count do
		heights[i] = 1
	end
	addWaves(heights, sphere.waves, layout, sphere.clock, 1 + EXCITE_HEIGHT * excite)
	if ripples and excite > 0 then
		addWaves(heights, ripples.waves, ripples.layout, ripples.clock, excite)
	end

	local positions, points = into.positions, into.points
	for i = 1, count do
		positions[i] = points[i] * heights[i]
	end
	write(into)
end

-- `sphere`'s waves moved on to `now`, and its own ball shaped by them
local function flow(sphere, now: number)
	advance(sphere, now)
	shapeBall(sphere, sphere.layout, sphere, 0)
end

-- The pool's spheres' share of each frame (_step), on its own in the profilers
local flowTimed = Profiler.wrapInner("Petrol.PocketLiquid > waves", flow)

--[=[
	A MeshPart showing `sphere`: there to be seen and nothing else -- nothing
	stands on it, touches it or hits it. Nil, and why, if it cannot be made.
	Yields.
]=]
local function makePart(sphere)
	local made, part = pcall(AssetService.CreateMeshPartAsync, AssetService, sphere.content, PART_OPTIONS)
	if not made then
		-- Once more as it comes, in case it was the options it took against
		made, part = pcall(AssetService.CreateMeshPartAsync, AssetService, sphere.content)
	end
	if not made then
		return nil, part
	end
	part.Name = "Liquid"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.Color = LIQUID_COLOR
	part.Material = LIQUID_MATERIAL
	part.Reflectance = LIQUID_REFLECTANCE
	return part
end

--[=[
	A pocket's own look: the parts of it that show, with every decal and
	texture on it -- and the biggest of those parts, which its sphere is
	fitted to.
]=]
local function lookOf(model: Model): ({ Instance }, BasePart?)
	local looks, main, biggest = {}, nil, 0
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			if descendant.Transparency < 1 then
				table.insert(looks, descendant)
				local size = descendant.Size
				local volume = size.X * size.Y * size.Z
				if volume > biggest then
					main, biggest = descendant, volume
				end
			end
		elseif descendant:IsA("Decal") then
			table.insert(looks, descendant)
		end
	end
	return looks, main
end

-- Hides a pocket's own look on this client, or shows it again
local function setHidden(looks: { Instance }, hidden: boolean)
	local modifier = if hidden then 1 else 0
	for _, look in looks do
		look.LocalTransparencyModifier = modifier
	end
end

--[=[
	Where a pocket's sphere goes and how big it is: on the middle of its
	biggest part, half as wide as that is across, the three ways averaged --
	the narrowest way for a Ball, which is all of it that shows.
]=]
local function measure(main: BasePart): (Vector3, number)
	local size = main.Size
	if main:IsA("Part") and main.Shape == Enum.PartType.Ball then
		return main.Position, math.min(size.X, size.Y, size.Z) / 2
	end
	return main.Position, (size.X + size.Y + size.Z) / 6
end

-- How a pocket's sphere is turned at `now`, unlabelled: its own way, and
-- turning on about an axis of its own
local function spinOf(liquid, now: number): CFrame
	return CFrame.fromAxisAngle(liquid.axis, liquid.spin * now) * liquid.turn
end

--[=[
	How a labelled pocket's sphere is turned at `now`: its front -- its -Z,
	where the label is mapped (pocketLabel) -- to the eye at `eye`, upright,
	leaning off that a little its own way and swaying about it.
]=]
local function facingOf(liquid, center: Vector3, eye: Vector3, now: number): CFrame
	local toEye = eye - center
	if toEye.Magnitude < 1e-3 then
		return liquid.rot or CFrame.identity
	end
	local sway = now * FACE_SWAY_SPEED + liquid.swayPhase
	return CFrame.lookAt(Vector3.zero, toEye)
		* liquid.tilt
		* CFrame.Angles(math.sin(sway) * FACE_SWAY, math.sin(sway * 0.77 + 1.3) * FACE_SWAY, 0)
end

-- The units `liquid`'s pocket holds at `now`: run down towards the last the
-- server gave, over UNITS_SMOOTH
local function unitsOf(liquid, now: number): number
	local t = math.clamp((now - liquid.petrolSince) / UNITS_SMOOTH, 0, 1)
	return liquid.petrolFrom + (liquid.petrolTo - liquid.petrolFrom) * t
end

-- The mine's rock, which a pocket can be buried in (MineGenerator, carved by
-- Frag): the layers under _MINE, the walls and floor in GeneratedMine
local ROCK_FOLDERS = { "_MINE", "GeneratedMine" }
local rockParams = RaycastParams.new()
rockParams.FilterType = Enum.RaycastFilterType.Include
rockParams.FilterDescendantsInstances = {}
local rockFolders = 0

-- The rock's folders, looked for till all are there: the mine is built by
-- its own controller, whenever that starts. Till then nothing is buried.
local function findRock()
	if rockFolders == #ROCK_FOLDERS then
		return
	end
	local found = {}
	for _, name in ROCK_FOLDERS do
		local folder = workspace:FindFirstChild(name)
		if folder then
			table.insert(found, folder)
		end
	end
	if #found ~= rockFolders then
		rockFolders = #found
		rockParams.FilterDescendantsInstances = found
	end
end

-- Whether a ray from `eye` to `point` meets no rock on the way
local function clearTo(eye: Vector3, point: Vector3): boolean
	return workspace:Raycast(eye, point - eye, rockParams) == nil
end

--[=[
	Whether `liquid`'s pocket, as last measured, can be seen from `eye`, or is
	buried in the mine's rock: the side of its ball facing the eye in sight,
	or else one of four points round that side -- an eighth of the way round
	the ball from it, up, down and to either side as the eye sees it.
]=]
local function openTo(liquid, eye: Vector3): boolean
	local center = liquid.center
	local toEye = eye - center
	local distance = toEye.Magnitude
	local reach = liquid.radius * SIGHT_REACH
	if distance <= reach then
		return true
	end
	local front = toEye / distance
	if clearTo(eye, center + front * reach) then
		return true
	end
	local side = front:Cross(Vector3.yAxis)
	side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
	local up = side:Cross(front)
	return clearTo(eye, center + (front + up).Unit * reach)
		or clearTo(eye, center + (front - up).Unit * reach)
		or clearTo(eye, center + (front + side).Unit * reach)
		or clearTo(eye, center + (front - side).Unit * reach)
end

-- The looks for rock in the way, on their own in the profilers
local openSight = Profiler.wrapInner("Petrol.PocketLiquid > sight", openTo)

local moveParts: { BasePart } = {}
local moveFrames: { CFrame } = {}

local PocketLiquidController = {
	-- { [Model]: liquid } every pocket in the world, whether it shows a sphere
	-- yet or not
	_pockets = {},
	-- The spheres to share out, by number: each made the first time it is
	-- wanted, false if it could not be
	_spheres = {},
	-- The sphere the next pocket to take one on is given
	_nextSphere = 1,
	-- The sphere whose waves are first in line to move
	_turn = 1,
	_steppedAt = nil,
	-- When the pockets were last looked over for one the camera has come near
	_lookedAt = 0,
	-- Whether any pocket is near enough to move (NEAR_MARGIN), and when that
	-- was last looked over; those pockets, the only ones looked at every
	-- frame, as a list and as a set -- and the set from the time before
	_anyNear = false,
	_nearAt = 0,
	_near = {},
	_nearSet = {},
	_spareNearSet = {},
	_warned = false,

	-- The one finer ball (buildFine), with its part once made; the pocket it
	-- stands in for; the spheres still to be laid out over it; and whether it
	-- is being made, or could not be (_prepareFine)
	_fine = nil,
	_fineLiquid = nil,
	_fineQueue = {},
	_fineMaking = false,
	_fineFailed = false,

	-- How many labels there are (MAX_LABELS), worn or spare; the spares, to
	-- give out first and let go once no pocket is near; whether one that could
	-- not be made has been said, and when one last could not (LABEL_RETRY)
	_labelCount = 0,
	_spareLabels = {},
	_labelWarned = false,
	_labelFailedAt = -math.huge,

	-- Whether a sphere of the pool is being made (_sphere): one at a time
	_sphereMaking = false,
	-- How many pockets are being dressed (DRESS_AT_ONCE), whether one has just
	-- finished -- the next taken up the frame after -- and the pockets to
	-- dress, gathered (_dressNearest)
	_dressing = 0,
	_dressSoon = false,
	_dressList = {},
	-- Where the looks over the pockets near for rock in the way have got to
	-- (OPEN_CHECKS), and when the pool's spheres were last shaped (SHAPE_EVERY)
	_openTurn = 0,
	_flowedAt = -math.huge,
}

-- Said once: pockets are keeping their own look
function PocketLiquidController:_warn(problem)
	if self._warned then
		return
	end
	self._warned = true
	warn("[PocketLiquid] pockets keep their own look, the liquid could not be made:", problem)
end

-- `part` wearing `label`'s texture -- or none, and the oil's own colour again
local function wear(part: MeshPart?, label)
	if not part then
		return
	end
	if label then
		part.TextureContent = label.content
		part.Color = LABELLED_COLOR
	else
		part.TextureContent = Content.none
		part.Color = LIQUID_COLOR
	end
end

-- `label`'s units, `liquid`'s at `now`, whole: whether they now read
-- otherwise than it was painted (`stale`) -- written out only as they change
local function readUnits(label, liquid, now: number)
	local amount = pocketLabel.amountOf(unitsOf(liquid, now))
	if amount ~= label.amount then
		label.amount = amount
		label.stale = pocketLabel.textOf(amount) ~= label.text
	end
end

-- `label` painted with the units it counts (readUnits), at `now`
local function paint(label, now: number)
	label.text = pocketLabel.render(label.amount, label.pixels)
	label.stale = false
	label.paintedAt = now
	label.image:WritePixelsBuffer(Vector2.zero, pocketLabel.SIZE, label.pixels)
end

--[=[
	A label to give out: a spare, or a new one -- a texture of its own -- while
	fewer than MAX_LABELS are about; else nil. Where the engine would not make
	one, not asked again for LABEL_RETRY seconds: its budget for them spent.
]=]
function PocketLiquidController:_newLabel(now: number)
	local spare = table.remove(self._spareLabels)
	if spare then
		return spare
	end
	if self._labelCount >= MAX_LABELS or now - self._labelFailedAt < LABEL_RETRY then
		return nil
	end
	local made, image = pcall(AssetService.CreateEditableImage, AssetService, { Size = pocketLabel.SIZE })
	if not made or not image then
		self._labelFailedAt = now
		if not self._labelWarned then
			self._labelWarned = true
			warn("[PocketLiquid] a pocket's units could not be painted on it:", image)
		end
		return nil
	end
	self._labelCount += 1
	return {
		image = image,
		content = Content.fromObject(image),
		pixels = pocketLabel.newBuffer(),
		-- The units it counts, whole (readUnits), and as last painted; whether
		-- those read otherwise now, and when it was last painted
		amount = nil,
		text = nil,
		stale = false,
		paintedAt = -math.huge,
	}
end

-- `liquid`'s label taken off it, and handed back: its part the oil's own
-- again, and the finer ball's, standing in for it
function PocketLiquidController:_takeLabel(liquid)
	local label = liquid.label
	if not label then
		return nil
	end
	liquid.label = nil
	if liquid.part and liquid.part.Parent then
		wear(liquid.part, nil)
	end
	local fine = self._fine
	if fine and fine.wearing == label then
		wear(fine.part, nil)
		fine.wearing = nil
	end
	return label
end

-- `liquid`'s label put by, for the next pocket to want one
function PocketLiquidController:_shelveLabel(liquid)
	local label = self:_takeLabel(liquid)
	if label then
		table.insert(self._spareLabels, label)
	end
end

-- The spare labels let go: no pocket near enough to want one
function PocketLiquidController:_dropSpares()
	for _, label in self._spareLabels do
		label.image:Destroy()
		self._labelCount -= 1
	end
	table.clear(self._spareLabels)
end

-- `label` on `liquid`, painted for it at `now`: worn by its part, and by the
-- finer ball standing in for it
function PocketLiquidController:_giveLabel(liquid, label, now: number)
	liquid.label = label
	liquid.labelSeenAt = now
	label.amount = nil
	readUnits(label, liquid, now)
	paint(label, now)
	wear(liquid.part, label)
	local fine = self._fine
	if fine and fine.part and self._fineLiquid == liquid then
		wear(fine.part, label)
		fine.wearing = label
	end
end

--[=[
	The frame's one piece of work on the labels. Before the first, pocketLabel
	made ready a piece. Then a label for `wanting` -- the nearest pocket seen
	that has none, `distance` off -- a spare or new one, or the label of
	`unseen` (the labelled pocket not seen for longest), or else of `farthest`
	(the labelled one seen furthest off, `farthestAt`) if that is STEAL_NEARER
	times as far. Or if none is wanted, or none can be had, `repaint` painted
	again: the labelled pocket seen whose units read otherwise, waiting
	longest.
]=]
function PocketLiquidController:_labelFrame(wanting, distance, unseen, farthest, farthestAt, repaint, now: number)
	if not (wanting or repaint) or not pocketLabel.prepare() then
		return
	end
	if wanting then
		local label = self:_newLabel(now)
		if not label and unseen then
			label = self:_takeLabel(unseen)
		end
		if not label and farthest and farthestAt > distance * STEAL_NEARER then
			label = self:_takeLabel(farthest)
		end
		if label then
			self:_giveLabel(wanting, label, now)
			return
		end
	end
	if repaint then
		paint(repaint.label, now)
	end
end

--[=[
	Sphere `index` of the pool, made the first time it is wanted -- nil if it
	could not be. Made a piece a frame (pause), and one at a time: the first
	pockets near enough all want one together, and made at once, all of them,
	they cost a frame several milliseconds. Pockets are dressed from far off
	(DRESS_DISTANCE), so the wait does not show. Yields.
]=]
function PocketLiquidController:_sphere(index: number)
	while self._sphereMaking do
		task.wait()
	end
	local sphere = self._spheres[index]
	if sphere == nil then
		self._sphereMaking = true
		local ran, built, problem = pcall(buildSphere, pause)
		self._sphereMaking = false
		if not ran then
			built, problem = nil, built
		end
		sphere = built
		if not sphere then
			self:_warn(problem)
		end
		self._spheres[index] = sphere or false
	end
	return sphere or nil
end

--[=[
	Puts `liquid`'s pocket in a sphere: one of the pool, on a MeshPart of its
	own fitted to the pocket's own look, which is hidden. Yields, making the
	part. Left as it is if no sphere can be had -- and for now, to be tried
	again, if nothing of it shows yet to fit one to.
]=]
function PocketLiquidController:_dress(liquid)
	local _, main = lookOf(liquid.model)
	if not main then
		liquid.dressing = false
		liquid.retryAt = os.clock() + DRESS_EVERY
		return
	end

	local index = self._nextSphere
	self._nextSphere = index % POOL_SIZE + 1
	local sphere = self:_sphere(index)
	if not sphere then
		return
	end

	local part, problem = makePart(sphere)
	if not part then
		self:_warn(problem)
		return
	end

	-- Looked over again: the pocket may have changed, or gone, while the part
	-- was being made
	local looks
	looks, main = lookOf(liquid.model)
	if liquid.gone or not main then
		part:Destroy()
		liquid.dressing = liquid.gone
		liquid.retryAt = os.clock() + DRESS_EVERY
		return
	end

	-- What the look ray measures the pocket by: without a Hitbox it would be
	-- everything in it, the sphere -- bigger than the pocket, and turning --
	-- included. Sized as the pocket measured before the sphere goes in, and
	-- kept to its own look from there (_step).
	local model = liquid.model
	if not model:FindFirstChild(HITBOX_NAME, true) then
		local boxCFrame, boxSize = model:GetBoundingBox()
		local hitbox = Instance.new("Part")
		hitbox.Name = HITBOX_NAME
		hitbox.Anchored = true
		hitbox.CanCollide = false
		hitbox.CanQuery = false
		hitbox.CanTouch = false
		hitbox.CastShadow = false
		hitbox.Transparency = 1
		hitbox.Size = boxSize
		hitbox.CFrame = boxCFrame
		hitbox.Parent = model
		liquid.hitbox = hitbox
		liquid.box = {
			offset = main.CFrame:ToObjectSpace(boxCFrame),
			size = boxSize,
			-- The pocket's size it was measured at, and the one it was last
			-- fitted to
			mainSize = main.Size,
			fittedTo = main.Size,
		}
	end

	local center, radius = measure(main)
	-- Kept for the looks over every pocket now and then (_step), so those need
	-- not ask the engine
	liquid.center, liquid.radius = center, radius
	liquid.looks = looks
	liquid.main = main
	liquid.sphere = sphere
	liquid.shown = radius
	part.CastShadow = main.CastShadow
	part.Size = Vector3.one * (2 * BOUND * radius)
	liquid.rot = spinOf(liquid, os.clock())
	part.CFrame = CFrame.new(center) * liquid.rot
	part.Parent = model
	liquid.part = part
	setHidden(looks, true)
end

--[=[
	Dresses (_dress) the pockets within DRESS_DISTANCE of `eye` that have no
	sphere yet, the nearest first, while fewer than DRESS_AT_ONCE are being
	dressed: the ones about the camera are not left waiting on the engine
	making parts for the whole mine. Each one done, the next is taken up the
	frame after (_step).
]=]
function PocketLiquidController:_dressNearest(eye: Vector3, now: number)
	local room = DRESS_AT_ONCE - self._dressing
	if room <= 0 then
		return
	end
	local wanted = self._dressList
	for model, liquid in self._pockets do
		if not liquid.dressing and (liquid.retryAt or 0) <= now then
			-- Where it stands, asked of the engine once: a pocket never moves
			liquid.at = liquid.at or model:GetPivot().Position
			local distance = (liquid.at - eye).Magnitude
			if distance < DRESS_DISTANCE then
				liquid.dressDistance = distance
				table.insert(wanted, liquid)
			end
		end
	end
	if #wanted > room then
		table.sort(wanted, function(a, b)
			return a.dressDistance < b.dressDistance
		end)
	end
	for i = 1, math.min(room, #wanted) do
		local liquid = wanted[i]
		liquid.dressing = true
		self._dressing += 1
		task.spawn(function()
			-- Its place given back however it went, or none would be left
			local ran, problem = pcall(self._dress, self, liquid)
			self._dressing -= 1
			self._dressSoon = true
			if not ran then
				warn("[PocketLiquid] a pocket could not be dressed:", problem)
			end
		end)
	end
	table.clear(wanted)
end

--[=[
	The finer ball made, and `sphere`'s waves laid out over it, ahead of any
	pocket being looked at: asked for as the camera comes within
	FINE_PREPARE_DISTANCE of a pocket showing that sphere, so by the time one
	is looked at it is all there to hand, and none of it lands on that frame. Done off the frame, a piece a
	frame (pause), on one thread for it all, which takes up whatever more is
	asked for meanwhile. Given up on for good where the engine will not make
	the ball, looked-at pockets keeping their spheres.
]=]
function PocketLiquidController:_prepareFine(sphere)
	if self._fineFailed then
		return
	end
	if sphere then
		self._fineQueue[sphere] = true
	end
	if self._fineMaking then
		return
	end
	self._fineMaking = true

	task.spawn(function()
		local fine, problem = self._fine, nil
		if not fine then
			fine, problem = buildFine()
			self._fine = fine
		end
		-- Its part: made once -- and again, should the pocket it was in have
		-- gone with it (_fineFor)
		if fine and not fine.part then
			local part
			part, problem = makePart(fine)
			if part then
				part.Name = "LiquidFine"
				fine.part = part
				fine.parented = false
				-- A new part wears no label yet (_fineFor)
				fine.wearing = nil
			end
		end
		if not (fine and fine.part) then
			self._fineFailed = true
			self._fineMaking = false
			warn("[PocketLiquid] looked-at pockets keep their spheres, the finer ball could not be made:", problem)
			return
		end

		local queue = self._fineQueue
		local next_ = next(queue)
		while next_ do
			queue[next_] = nil
			if not fine.layouts[next_] then
				fine.layouts[next_] = layOut(fine.points, next_.waves, pause)
			end
			next_ = next(queue)
		end
		self._fineMaking = false
	end)
end

--[=[
	The finer ball in place of `liquid`'s sphere: at its size and where it
	stands, its own part hidden, shaped every frame by that sphere's waves. Nil,
	or another pocket than last frame: the one it stood in for gets its own
	part back, its sphere shaped as it is now, so nothing jumps. Till the finer
	ball and that sphere's waves laid out over it are ready (_prepareFine), or
	where they cannot be, that sphere itself moves on every frame instead.
]=]
function PocketLiquidController:_fineFor(liquid, now: number)
	local fine = self._fine
	-- Gone with the pocket it was in, depleted: made again when next wanted
	if fine and fine.part and fine.parented and fine.part.Parent == nil then
		fine.part = nil
		fine.parented = false
		fine.wearing = nil
	end

	local current = self._fineLiquid
	if current and current ~= liquid then
		self._fineLiquid = nil
		if not current.gone and current.part then
			current.part.Transparency = 0
			flow(current.sphere, now)
			current.sphere.flowed = true
		end
		if fine and fine.part and fine.parented then
			fine.part.Parent = nil
			fine.parented = false
		end
	end
	if not liquid then
		return
	end

	local sphere = liquid.sphere
	local part = fine and fine.part
	local layout = fine and fine.layouts[sphere]
	if not (part and layout) then
		self:_prepareFine(sphere)
		self._fineLiquid = nil
		if liquid.part.Transparency ~= 0 then
			liquid.part.Transparency = 0
		end
		flow(sphere, now)
		sphere.flowed = true
		return
	end

	-- Its sphere's waves on their own clock, as they run for every pocket
	-- showing it; the ripples and the extra height its own, as livened up as
	-- this pocket is. Shaped no more often than SHAPE_EVERY -- but at once for
	-- a pocket it has only just come to.
	if self._fineLiquid ~= liquid or now - (fine.shapedAt or -math.huge) >= SHAPE_EVERY then
		advance(sphere, now)
		advance(fine.ripples, now)
		shapeBall(fine, layout, sphere, math.clamp(liquid.excite.Position, 0, EXCITE_HELD), fine.ripples)
		fine.shapedAt = now
	end

	if part.Size ~= liquid.size then
		part.Size = liquid.size
	end
	part.CFrame = liquid.frame
	-- Wearing the label of the pocket it stands in for (_label), or none
	if fine.wearing ~= liquid.label then
		fine.wearing = liquid.label
		wear(part, liquid.label)
	end
	if part.Parent ~= liquid.model then
		part.CastShadow = liquid.part.CastShadow
		part.Parent = liquid.model
		fine.parented = true
	end
	if liquid.part.Transparency ~= 1 then
		liquid.part.Transparency = 1
	end
	self._fineLiquid = liquid
end

function PocketLiquidController:_step()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local now = os.clock()
	local dt = math.min(now - (self._steppedAt or now), MAX_STEP)
	self._steppedAt = now
	local eye = camera.CFrame.Position

	-- Now and then, and as soon as one is done: a sphere for each pocket the
	-- camera has come near, the nearest first
	if self._dressSoon or now - self._lookedAt >= DRESS_EVERY then
		self._lookedAt = now
		self._dressSoon = false
		self:_dressNearest(eye, now)
	end

	-- Now and then: which pockets are near enough to move (NEAR_MARGIN) --
	-- the only ones looked at every frame, a handful of the mine's -- and
	-- none, nothing to move until one is. And one near enough to be looked at
	-- before long: the finer ball made ready for it.
	if now - self._nearAt >= NEAR_EVERY then
		self._nearAt = now
		findRock()
		local fine = self._fine
		local character = LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local near, was, nearSet = self._near, self._nearSet, self._spareNearSet
		table.clear(near)
		table.clear(nearSet)
		for _, liquid in self._pockets do
			local main = liquid.main
			if liquid.part and main and main.Parent then
				-- As last measured, not asked of the engine again: a pocket never
				-- moves, and only shrinks being drained -- near, and measured
				-- every frame then
				local center, radius = liquid.center, liquid.radius
				if (center - eye).Magnitude - radius < VIEW_DISTANCE + NEAR_MARGIN then
					table.insert(near, liquid)
					nearSet[liquid] = true
				end
				if
					root
					and (center - root.Position).Magnitude - radius < FINE_PREPARE_DISTANCE
					and not self._fineFailed
					and not (fine and fine.part and fine.layouts[liquid.sphere])
				then
					self:_prepareFine(liquid.sphere)
				end
			end
		end
		-- Gone out of reach: out of sight, and calming down, till it comes
		-- back -- when it starts afresh, looked over for rock again first. Its
		-- label put by for another to have; and with none near at all, the
		-- spares let go.
		for liquid in was do
			if not nearSet[liquid] then
				liquid.seen = false
				liquid.goal = 0
				liquid.excite.Target = 0
				liquid.open = nil
				liquid.openAt = nil
				self:_shelveLabel(liquid)
			end
		end
		self._nearSet, self._spareNearSet = nearSet, was
		self._anyNear = #near > 0
		if not self._anyNear then
			self:_dropSpares()
		end
	end
	if not self._anyNear then
		return
	end

	-- A few of the pockets near looked over again for rock in the way, turn
	-- about: each every OPEN_EVERY, OPEN_CHECKS a frame at most. Till first
	-- looked over, one is taken as buried.
	local near = self._near
	local nearCount = #near
	local checks = 0
	for _ = 1, nearCount do
		if checks >= OPEN_CHECKS then
			break
		end
		self._openTurn = self._openTurn % nearCount + 1
		local liquid = near[self._openTurn]
		if not liquid.gone and liquid.center and now - (liquid.openAt or -math.huge) >= OPEN_EVERY then
			liquid.open = openSight(liquid, eye)
			liquid.openAt = now
			checks += 1
		end
	end

	-- The pocket the dot is on, and whether the click is held on it: livened
	-- up (EXCITE_LOOKED, EXCITE_HELD)
	local looked = PromptHighlightController:GetLookTarget()
	local holding = looked ~= nil and PromptHighlightController:IsInteracting()
	-- Which pocket the finer ball goes to this frame (_fineFor), and how far
	-- ahead of the rest it is for that
	local fineLiquid, fineRank = nil, -1

	-- The labels' doings (_labelFrame): the nearest pocket seen with none; of
	-- those with one, the one not seen for longest, the one seen furthest off,
	-- and the one seen waiting longest to be painted again
	local wanting, wantingAt = nil, math.huge
	local unseen, unseenSince = nil, math.huge
	local farthest, farthestAt = nil, -math.huge
	local repaint, repaintSince = nil, math.huge

	-- Each sphere on screen, near enough and not buried: at its pocket's size,
	-- turning on. Only those near (_near): the rest of the mine is held still,
	-- and costs nothing a frame.
	local viewport = camera.ViewportSize
	local focal = viewport.Y / 2 / math.tan(math.rad(camera.FieldOfView) / 2)
	table.clear(moveParts)
	table.clear(moveFrames)
	for _, liquid in near do
		local part, main = liquid.part, liquid.main
		if liquid.gone or not (part and main.Parent) then
			continue
		end
		local center, radius = measure(main)
		liquid.center, liquid.radius = center, radius

		-- Its Hitbox shrunk along with it as the server drains it, the whole
		-- pocket scaled at once
		local box = liquid.box
		if box and main.Size ~= box.fittedTo then
			box.fittedTo = main.Size
			local scale = main.Size.Magnitude / box.mainSize.Magnitude
			liquid.hitbox.Size = box.size * scale
			liquid.hitbox.CFrame = main.CFrame * CFrame.new(box.offset.Position * scale) * box.offset.Rotation
		end

		-- Not buried (or looked at, which it could not be if it were), near
		-- enough, and on the screen
		local away = (center - eye).Magnitude - radius
		local seen = false
		if (liquid.open or looked == liquid.model) and away < VIEW_DISTANCE then
			local point = camera:WorldToViewportPoint(center)
			if point.Z > -radius then
				-- How far round it reaches on the screen, in pixels
				local reach = radius * focal / math.max(point.Z, 1e-2)
				seen = point.X > -reach
					and point.X < viewport.X + reach
					and point.Y > -reach
					and point.Y < viewport.Y + reach
			end
		end

		-- Its spring's goal, set only as it changes: each setting works out
		-- where the spring has got to
		local excite = liquid.excite
		local goal = if looked == liquid.model then (if holding then EXCITE_HELD else EXCITE_LOOKED) else 0
		if goal ~= liquid.goal then
			liquid.goal = goal
			excite.Target = goal
		end

		if seen then
			-- Slid to its pocket's size -- or, back in sight, simply at it
			local shown = if liquid.seen
				then liquid.shown + (radius - liquid.shown) * (1 - math.exp(-SIZE_RATE * dt))
				else radius
			liquid.shown = shown

			-- Popped bigger as it livens up, and stretched along its own up
			-- while that is on the move, pulled in round its middle to match
			local amount = excite.Position
			local grow = 1 + EXCITE_POP * amount
			local squish = math.clamp(EXCITE_SQUISH * excite.Velocity, -SQUISH_MOST, SQUISH_MOST)
			local size = Vector3.new(grow - squish / 2, grow + squish, grow - squish / 2) * (2 * BOUND * shown)
			if not liquid.seen or (size - liquid.size).Magnitude > 1e-4 then
				part.Size = size
				liquid.size = size
			end

			-- Its units, painted on it, kept up (_labelFrame); or a label
			-- wanted, the nearest first
			local label = liquid.label
			if label then
				liquid.labelSeenAt = now
				readUnits(label, liquid, now)
				if label.stale and now - label.paintedAt >= LABEL_REDRAW and label.paintedAt < repaintSince then
					repaint, repaintSince = liquid, label.paintedAt
				end
				if away > farthestAt then
					farthest, farthestAt = liquid, away
				end
			elseif liquid.petrolTo ~= nil and away < wantingAt then
				wanting, wantingAt = liquid, away
			end

			-- Turned to show its label -- lazily, from however it was turned --
			-- or, with none, turning on its own way
			local target = if label then facingOf(liquid, center, eye, now) else spinOf(liquid, now)
			local rot = liquid.rot
			liquid.rot = if rot then rot:Lerp(target, 1 - math.exp(-FACE_RATE * dt)) else target
			local frame = CFrame.new(center) * liquid.rot
			liquid.frame = frame
			moveParts[#moveParts + 1] = part
			moveFrames[#moveFrames + 1] = frame
			liquid.sphere.wanted = true

			-- The one the finer ball stands in for: the one looked at, else the
			-- one still settling back from it the most
			if goal > 0 or math.abs(amount) > EXCITE_FINE then
				local rank = math.abs(amount) + (if goal > 0 then EXCITE_HELD * 2 else 0)
				if rank > fineRank then
					fineLiquid, fineRank = liquid, rank
				end
			end
		elseif liquid.label and liquid.labelSeenAt < unseenSince then
			unseen, unseenSince = liquid, liquid.labelSeenAt
		end
		liquid.seen = seen
	end
	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end

	-- The looked-at pocket, smoother: the finer ball in its sphere's place
	self:_fineFor(fineLiquid, now)

	-- One piece of work on the labels
	self:_labelFrame(wanting, wantingAt, unseen, farthest, farthestAt, repaint, now)

	-- And one sphere's waves moved on, turn about, of those a pocket on screen
	-- shows: no more often than SHAPE_EVERY
	if now - self._flowedAt >= SHAPE_EVERY then
		for k = 0, POOL_SIZE - 1 do
			local index = (self._turn + k - 1) % POOL_SIZE + 1
			local sphere = self._spheres[index]
			if sphere and sphere.wanted and not sphere.flowed then
				flowTimed(sphere, now)
				self._flowedAt = now
				self._turn = index % POOL_SIZE + 1
				break
			end
		end
	end
	for _, sphere in self._spheres do
		if sphere then
			sphere.wanted = false
			sphere.flowed = false
		end
	end
end

function PocketLiquidController:onStart()
	Observers.observeTag(POCKET_TAG, function(model: Model)
		-- How livened up it is, looked at (EXCITE_LOOKED): a spring, on the
		-- clock, that overshoots and settles
		local excite = Spring.new(0)
		excite.Speed = EXCITE_SPEED
		excite.Damper = EXCITE_DAMPER

		local liquid = {
			excite = excite,
			-- Where its spring is going (EXCITE_LOOKED, EXCITE_HELD), as last set
			goal = 0,
			-- The size its part was last given
			size = Vector3.zero,
			model = model,
			-- Turned its own way, and turning about an axis of its own
			turn = CFrame.fromAxisAngle(rng:NextUnitVector(), rng:NextNumber(0, 2 * math.pi)),
			axis = rng:NextUnitVector(),
			spin = rng:NextNumber(SPIN_MIN, SPIN_MAX),
			-- How it is turned now, eased towards how it should be (_step);
			-- labelled, how it leans off facing the eye, and where in its sway
			rot = nil :: CFrame?,
			tilt = CFrame.Angles(rng:NextNumber(-FACE_TILT, FACE_TILT), rng:NextNumber(-FACE_TILT, FACE_TILT), 0),
			swayPhase = rng:NextNumber(0, 2 * math.pi),
			-- The units it holds, as the server last gave them, and what they
			-- were run down from, since when (unitsOf); its label, while it wears
			-- one, and when it was last seen with it (_labelFrame)
			petrolFrom = 0,
			petrolTo = nil :: number?,
			petrolSince = 0,
			label = nil,
			labelSeenAt = nil :: number?,
			-- Whether it is in sight, not buried in the rock, and when that was
			-- looked over (openTo); nil, not since it came near
			open = nil :: boolean?,
			openAt = nil :: number?,
			-- Where it stands, and how far from the camera it was when the
			-- nearest were dressed first (_dressNearest); when to try again,
			-- where it had nothing to fit a sphere to yet
			at = nil :: Vector3?,
			dressDistance = 0,
			retryAt = nil :: number?,
			-- Once it shows a sphere: which one, on what part, fitted to which of
			-- its own parts and at what size, in place of what of its own look
			sphere = nil,
			part = nil :: MeshPart?,
			main = nil :: BasePart?,
			shown = 0,
			looks = {} :: { Instance },
			-- The Hitbox made for it, if it had none of its own, and how that
			-- sits against the part it is kept to
			hitbox = nil :: BasePart?,
			box = nil,
			dressing = false,
			seen = false,
			gone = false,
		}
		self._pockets[model] = liquid

		-- What it holds: run down from what was showing to each new amount
		local function readPetrol()
			local petrol = tonumber(model:GetAttribute(PETROL_ATTRIBUTE))
			if petrol == nil then
				return
			end
			local now = os.clock()
			liquid.petrolFrom = if liquid.petrolTo == nil then petrol else unitsOf(liquid, now)
			liquid.petrolTo = petrol
			liquid.petrolSince = now
		end
		local petrolChanged = model:GetAttributeChangedSignal(PETROL_ATTRIBUTE):Connect(readPetrol)
		readPetrol()

		return function()
			self._pockets[model] = nil
			liquid.gone = true
			petrolChanged:Disconnect()
			self:_shelveLabel(liquid)
			-- The finer ball goes with it, inside it: made again when next wanted
			-- (_fineFor)
			if self._fineLiquid == liquid then
				self._fineLiquid = nil
			end
			if liquid.part then
				liquid.part:Destroy()
				setHidden(liquid.looks, false)
			end
			if liquid.hitbox then
				liquid.hitbox:Destroy()
			end
		end
	end, { workspace })

	RunService.Heartbeat:Connect(Profiler.wrap("Petrol.PocketLiquid", function()
		self:_step()
	end))
end

-- The finer ball's share of each frame, and the labels', on their own in the
-- profilers (MicroProfiler included)
PocketLiquidController._fineFor = Profiler.wrapInner("Petrol.PocketLiquid > fine ball", PocketLiquidController._fineFor)
PocketLiquidController._labelFrame =
	Profiler.wrapInner("Petrol.PocketLiquid > label", PocketLiquidController._labelFrame)

return PocketLiquidController
