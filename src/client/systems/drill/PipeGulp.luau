--!nonstrict

--[=[
	Oil gulping along a pipe while the drills pump: a gulp swells the pipe on
	its way through once a pump tick, the way the barrel's fill pipe swells
	with each surge (BarrelFill), timed to land on the pump's beat
	(PetrolController:PumpBeat -- on its own clock until the beat is known).

	Two pipes carry it, one after the other:

	  forPart  the drill's pipe -- its PrimaryPart, laid along its own X from
	           the hose machine to the tank (DrillController's fit) -- each
	           gulp going down into the tank as the tank's oil rises
	  forPath  a petrol pocket's pipe (PocketGulpController), laid through
	           its lengths and the corners of its bends, each gulp coming up
	           out of the pocket and into the hose machine just as the drill
	           pipe's sets off from there (intoTank) -- one flow, the pocket
	           to the tank

	A gulp is a short row of ellipsoids down the middle of the pipe, in its
	colour and material and with its own cross-section, swelling to the middle
	of the row and tapering off to nothing at either end -- so it reads as the
	pipe itself bulging, not a thing riding along it. One no wider than the
	pipe is inside it, and hidden. None reaches past either end.

	Client only, and kept cheap for late on, when up to 16 pockets' pipes
	(PipesConfig) gulp on the same beat:

	  - a gulp is drawn only while it is in the camera's view and within FAR,
	    and a pipe with none of it in view costs next to nothing
	  - a pipe's line is measured once (a pocket's never changes): each
	    length's way, and the turn a piece lying along it takes
	  - each gulp on its way keeps a row of pieces of its own, so their sizes
	    are written only while it swells in or out at the ends
	  - the pieces are cloned, at most a row's worth a frame across every
	    pipe -- a gulp whose row is not all made yet waits a frame or two
	    rather than showing with holes
	  - they move in one BulkMoveTo a pipe

	  PipeGulp.forPart(pipe, tank)                          the drill's pipe
	  PipeGulp.forPath(points, width, look, parent, early)  a pocket's pipe
	  gulp:step(pumping)                                    every frame
	  gulp:destroy()
]=]

local RunService = game:GetService("RunService")

local PetrolController = shared("PetrolController")

-- A gulp a pump tick (PetrolService's Clock)
local EVERY = 1

-- Along the pipe at the fill pipe's pace (BarrelFill: a stud in 1/36 s), the
-- whole way taking no less than TRAVEL_MIN, and no more than the pipe's own
-- most: the drill's TRAVEL_MAX, a pocket's -- which can be a long way out --
-- TRAVEL_MAX_LONG, quickening to keep within it
local SPEED = 36
local TRAVEL_MIN = 0.5
local TRAVEL_MAX = 0.9
local TRAVEL_MAX_LONG = 2.5

-- The swelling's shape: how many ellipsoids make it, how far apart along the
-- pipe and how wide its hump is (both in pipe widths), how much wider than
-- the pipe it gets at the top -- half again, as the fill pipe's -- and how far
-- in from either end (in pipe widths) it takes to swell fully
local BALLS = 11
local SPACING = 0.2
local SPREAD = 0.7
local PEAK = 0.5
local FADE = 1

-- Each ellipsoid's length along the pipe, in spacings: overlapping well, so
-- the row is one smooth swelling on a pipe this fat rather than a string of
-- beads. None reaches past either end of the pipe.
local BALL_LENGTH = 5

-- Past this far from the camera it is not drawn
local FAR = 250

-- A size changed by less than this share is not written again
local RESIZE = 0.01

-- At most this many pieces are made a frame, across every pipe: a row's
-- worth. Made all at once, as gulps came into view, they were a hitch (one
-- 4.4 ms frame on 2026-11-18, with only a few pockets pumping)
local MAKE_EACH_FRAME = BALLS

-- A little further than a row reaches, in studs, before its gulp counts as
-- out of view
local VIEW_SLACK = 0.5

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- A direction across `along`, upward where it can be
local function upAcross(along: Vector3, up: Vector3?): Vector3
	if up then
		local flat = up - along * up:Dot(along)
		if flat.Magnitude > 1e-3 then
			return flat.Unit
		end
	end
	local side = along:Cross(Vector3.yAxis)
	if side.Magnitude < 1e-3 then
		side = along:Cross(Vector3.xAxis)
	end
	return side:Cross(along).Unit
end

-- Pieces made this frame (MAKE_EACH_FRAME), and whether the camera's view
-- wants working out again: both afresh each frame, before anything steps
local made = 0
local viewStale = true
RunService.PreSimulation:Connect(function()
	made = 0
	viewStale = true
end)

-- The camera's view this frame (viewOf): where it is, how it is turned, how
-- wide it sees each way, and what a ball's radius widens that by
local view = {
	frame = CFrame.identity,
	eye = Vector3.zero,
	tanX = 1,
	tanY = 1,
	slopeX = math.sqrt(2),
	slopeY = math.sqrt(2),
}

local function viewOf(camera: Camera)
	if not viewStale then
		return
	end
	viewStale = false
	local frame = camera.CFrame
	local size = camera.ViewportSize
	local tanY = math.tan(math.rad(camera.FieldOfView) / 2)
	local tanX = if size.Y > 0 then tanY * size.X / size.Y else tanY
	view.frame = frame
	view.eye = frame.Position
	view.tanX, view.tanY = tanX, tanY
	view.slopeX = math.sqrt(1 + tanX * tanX)
	view.slopeY = math.sqrt(1 + tanY * tanY)
end

-- Whether anything within `radius` of `point` can be seen: within FAR, and
-- inside the camera's view as viewOf last found it
local function inView(point: Vector3, radius: number): boolean
	if (point - view.eye).Magnitude > FAR + radius then
		return false
	end
	local spot = view.frame:PointToObjectSpace(point)
	local ahead = -spot.Z
	return ahead > -radius
		and math.abs(spot.X) <= ahead * view.tanX + radius * view.slopeX
		and math.abs(spot.Y) <= ahead * view.tanY + radius * view.slopeY
end

-- Every piece is a clone of this one, made the first time one is wanted
local template: BasePart? = nil

local function newPiece(color: Color3, material: Enum.Material, parent: Instance): BasePart
	if not template then
		local part = Instance.new("Part")
		part.Name = "Gulp"
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Transparency = 1
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = part
		template = part
	end
	local piece = (template :: BasePart):Clone()
	piece.Color = color
	piece.Material = material
	piece.Parent = parent
	return piece
end

local PipeGulp = {}
PipeGulp.__index = PipeGulp

-- How long the drill pipe's gulps take down into the tank, as its last step
-- found: a pocket's land in the hose machine that long before the beat
PipeGulp.intoTank = nil :: number?

--[=[
	The gulps along a pipe. `options`:

	  route      () -> (points, height, depth, up?): the pipe's line this frame,
	             oil first, and its thickness across -- `height` along `up`,
	             `depth` across that -- or nil while there is none. No `up`:
	             a round pipe, turned whichever way. The same `points` table
	             each frame is a line that has not changed.
	  parent     where the swelling's pieces go
	  color, material
	  travelMax  the longest a gulp takes along it (TRAVEL_MAX)
	  landEarly  () -> number: how long before the beat a gulp lands (0)
	  intoTank   true for the drill's pipe, whose travel the pockets land by
]=]
function PipeGulp.new(options)
	local travelMax = options.travelMax or TRAVEL_MAX
	return setmetatable({
		route = options.route,
		parent = options.parent,
		color = options.color,
		material = options.material,
		travelMax = travelMax,
		atOnce = math.ceil(travelMax / EVERY) + 1,
		landEarly = options.landEarly,
		intoTank = options.intoTank == true,
		-- { launch, travel, row, segment, drawn } for each gulp on its way:
		-- the row of pieces it holds, the length its row starts in and whether
		-- any of the row is showing
		gulps = {},
		nextLaunch = nil :: number?,
		-- [row] = true while a gulp on its way holds it
		taken = {},
		-- The pieces, BALLS to a row and a row made whole before it is drawn;
		-- for each whether it is showing, and the swell its size was last
		-- written at
		pieces = {},
		ready = {},
		lit = {},
		swells = {},
		-- The cross-section as last shaped (_shape), and the line as last
		-- measured (_measure)
		height = nil :: number?,
		depth = nil :: number?,
		points = nil,
		up = nil :: Vector3?,
		total = 0,
		travel = TRAVEL_MIN,
		lengths = {},
		alongs = {},
		turns = {},
		center = Vector3.zero,
		radius = 0,
		offsets = {},
		bumps = {},
		-- The frame's moves, reused each frame
		moveParts = {},
		moveFrames = {},
	}, PipeGulp)
end

--[=[
	The drill's pipe: `pipe`, laid along its X from the hose machine to the
	tank (`tank()`, or nil -- then toward its +X), oval as it is built.
]=]
function PipeGulp.forPart(pipe: BasePart, tank: () -> Model?)
	return PipeGulp.new({
		parent = pipe.Parent or pipe,
		color = pipe.Color,
		material = pipe.Material,
		intoTank = true,
		route = function()
			if not pipe.Parent then
				return nil
			end
			local frame, size = pipe.CFrame, pipe.Size
			local axis = frame.RightVector
			local model = tank()
			local toward = 1
			if model and model.Parent and (model:GetPivot().Position - frame.Position):Dot(axis) < 0 then
				toward = -1
			end
			local half = axis * (size.X / 2 * toward)
			return { frame.Position - half, frame.Position + half }, size.Y, size.Z, frame.UpVector
		end,
	})
end

--[=[
	A petrol pocket's pipe: through `points`, oil first, round and `width`
	across, in `look`'s colour and material (one of its lengths); the pieces
	in `parent`. `landEarly()` says how long before the beat a gulp lands.
]=]
function PipeGulp.forPath(
	points: { Vector3 },
	width: number,
	look: BasePart,
	parent: Instance,
	landEarly: (() -> number)?
)
	return PipeGulp.new({
		parent = parent,
		color = look.Color,
		material = look.Material,
		travelMax = TRAVEL_MAX_LONG,
		landEarly = landEarly,
		route = function()
			return points, width, width, nil
		end,
	})
end

--[=[
	The row's shape on a pipe `height` by `depth` across: where each piece
	sits from the middle of the row, how much it swells at the full of a
	gulp, how long it is and how far in from either end it has to be, and how
	far the whole row reaches. Sizes written for another cross-section are
	written again.
]=]
function PipeGulp:_shape(height: number, depth: number)
	self.height, self.depth = height, depth
	local width = math.min(height, depth)
	local spacing = width * SPACING
	local spread = width * SPREAD
	local half = (BALLS - 1) / 2
	for j = 1, BALLS do
		local x = (j - 1 - half) * spacing
		self.offsets[j] = x
		self.bumps[j] = math.exp(-(x / spread) ^ 2)
	end
	self.pieceLength = spacing * BALL_LENGTH
	self.reach = spacing * BALL_LENGTH / 2
	self.fade = width * FADE
	self.back = half * spacing
	self.rowReach = half * spacing + self.reach + math.max(height, depth) * (1 + PEAK) / 2 + VIEW_SLACK
	table.clear(self.swells)
end

--[=[
	The line `points` measured: how far along it each point is, each length's
	way and the turn a piece lying along it takes, how long a gulp takes the
	whole way, and a ball about it all. A pocket's line is the same table
	every frame, so this runs once for it; the drill's is made afresh each
	frame, and is one length.
]=]
function PipeGulp:_measure(points: { Vector3 }, up: Vector3?)
	self.points, self.up = points, up
	local lengths, alongs, turns = self.lengths, self.alongs, self.turns
	table.clear(lengths)
	table.clear(alongs)
	table.clear(turns)
	lengths[1] = 0
	local total = 0
	local low, high = points[1], points[1]
	for index = 2, #points do
		local from, to = points[index - 1], points[index]
		total += (to - from).Magnitude
		lengths[index] = total
		local span = lengths[index] - lengths[index - 1]
		local along = if span > 1e-6 then (to - from) / span else Vector3.xAxis
		alongs[index - 1] = along
		turns[index - 1] = CFrame.fromMatrix(Vector3.zero, along, upAcross(along, up))
		low, high = low:Min(to), high:Max(to)
	end
	self.total = total
	self.travel = math.clamp(total / SPEED, TRAVEL_MIN, self.travelMax)

	local center = (low + high) / 2
	local radius = 0
	for _, point in points do
		radius = math.max(radius, (point - center).Magnitude)
	end
	self.center, self.radius = center, radius

	-- Each gulp's row found again from the start of the new line
	for _, gulp in self.gulps do
		gulp.segment = 1
	end
end

-- The first row no gulp on its way holds, now held
function PipeGulp:_takeRow(): number
	local row = 1
	while self.taken[row] do
		row += 1
	end
	self.taken[row] = true
	return row
end

-- Whether all of row `row`'s pieces are made, making what this frame still
-- may (MAKE_EACH_FRAME)
function PipeGulp:_rowReady(row: number): boolean
	if self.ready[row] then
		return true
	end
	local base = (row - 1) * BALLS
	for j = 1, BALLS do
		local index = base + j
		if not self.pieces[index] then
			if made >= MAKE_EACH_FRAME then
				return false
			end
			made += 1
			self.pieces[index] = newPiece(self.color, self.material, self.parent)
		end
	end
	self.ready[row] = true
	return true
end

-- A gulp's row put out of sight
function PipeGulp:_hideRow(gulp)
	if not gulp.drawn then
		return
	end
	gulp.drawn = false
	local pieces, lit = self.pieces, self.lit
	local base = (gulp.row - 1) * BALLS
	for j = 1, BALLS do
		local index = base + j
		if lit[index] then
			pieces[index].Transparency = 1
			lit[index] = false
		end
	end
end

function PipeGulp:_hideAll()
	for _, gulp in self.gulps do
		self:_hideRow(gulp)
	end
end

-- When the gulp after one setting off now should set off: landing `early`
-- before the pump's beat, the first such landing at least half a tick after
-- this one's -- or a tick on, while the beat is not known
function PipeGulp:_nextLaunch(now: number, travel: number, early: number): number
	local beat = PetrolController:PumpBeat()
	if beat then
		local landing = beat - early
		local arrival = landing + math.ceil((now + travel + EVERY * 0.5 - landing) / EVERY) * EVERY
		return arrival - travel
	end
	return now + EVERY
end

-- This frame: a gulp set off on the beat while `pumping`, and every one on
-- its way that can be seen drawn where it has got to
function PipeGulp:step(pumping: boolean)
	local now = os.clock()
	local points, height, depth, up = self.route()
	if not points or #points < 2 then
		self:_hideAll()
		return
	end
	if height ~= self.height or depth ~= self.depth then
		self:_shape(height, depth)
	end
	if points ~= self.points or up ~= self.up then
		self:_measure(points, up)
	end
	local total = self.total
	if total < 1e-3 then
		self:_hideAll()
		return
	end

	local travel = self.travel
	if self.intoTank then
		PipeGulp.intoTank = travel
	end

	if pumping then
		self.nextLaunch = self.nextLaunch or now
		if now >= self.nextLaunch then
			if #self.gulps < self.atOnce then
				table.insert(
					self.gulps,
					{ launch = now, travel = travel, row = self:_takeRow(), segment = 1, drawn = false }
				)
			end
			local early = if self.landEarly then self.landEarly() or 0 else 0
			self.nextLaunch = self:_nextLaunch(now, travel, early)
		end
	else
		self.nextLaunch = nil
	end

	for index = #self.gulps, 1, -1 do
		local gulp = self.gulps[index]
		if now - gulp.launch >= gulp.travel then
			self:_hideRow(gulp)
			self.taken[gulp.row] = nil
			table.remove(self.gulps, index)
		end
	end
	if #self.gulps == 0 then
		-- Nothing on its way -- just built, or the tank full: the rows its
		-- gulps will want made ahead, as each frame's making allows, so none
		-- waits for its pieces when they set off -- every pipe's on the same
		-- beat. One more than the gulps a whole way takes, for the first one
		-- after a stop, which can set off as little as half a tick later.
		for row = 1, math.min(self.atOnce, math.ceil(travel / EVERY) + 1) do
			if not (self.ready[row] or self:_rowReady(row)) then
				break
			end
		end
		return
	end

	-- None of the pipe in view, or all of it too far off to see
	local camera = workspace.CurrentCamera
	if camera then
		viewOf(camera)
		if not inView(self.center, self.radius + self.rowReach) then
			self:_hideAll()
			return
		end
	end

	local lengths, alongs, turns = self.lengths, self.alongs, self.turns
	local offsets, bumps = self.offsets, self.bumps
	local pieces, ready, lit, swells = self.pieces, self.ready, self.lit, self.swells
	local last = #points - 1
	local reach, fade, back, rowReach = self.reach, self.fade, self.back, self.rowReach
	local pieceLength = self.pieceLength
	local moveParts, moveFrames = self.moveParts, self.moveFrames
	table.clear(moveParts)
	table.clear(moveFrames)
	local count = 0

	for _, gulp in self.gulps do
		local s = (now - gulp.launch) / gulp.travel * total

		-- The length its row starts in, on from where it started last frame
		local segment = gulp.segment
		local first = s - back
		while segment < last and lengths[segment + 1] < first do
			segment += 1
		end
		gulp.segment = segment

		-- Where it has got to out of view, or its row not all made yet: not
		-- drawn this frame
		local showing = true
		if camera then
			local middle = segment
			while middle < last and lengths[middle + 1] < s do
				middle += 1
			end
			showing = inView(points[middle] + alongs[middle] * (s - lengths[middle]), rowReach)
		end
		if not (showing and (ready[gulp.row] or self:_rowReady(gulp.row))) then
			self:_hideRow(gulp)
			continue
		end

		local amount = smoothstep(math.min(s, total - s) / fade)
		local base = (gulp.row - 1) * BALLS
		local drawn = false
		for j = 1, BALLS do
			local index = base + j
			local at = s + offsets[j]
			local swell = 1 + PEAK * amount * bumps[j]
			if at > reach and at < total - reach and swell > 1.02 then
				-- Where along the line it is: the length it falls in, from the
				-- last one found on, as the row runs forward
				while segment < last and lengths[segment + 1] < at do
					segment += 1
				end
				local piece = pieces[index]
				local written = swells[index]
				if not written or math.abs(written - swell) > swell * RESIZE then
					piece.Size = Vector3.new(pieceLength, height * swell, depth * swell)
					swells[index] = swell
				end
				count += 1
				moveParts[count] = piece
				moveFrames[count] = turns[segment] + (points[segment] + alongs[segment] * (at - lengths[segment]))
				if not lit[index] then
					piece.Transparency = 0
					lit[index] = true
				end
				drawn = true
			elseif lit[index] then
				pieces[index].Transparency = 1
				lit[index] = false
			end
		end
		gulp.drawn = drawn
	end

	if count > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function PipeGulp:destroy()
	for _, piece in self.pieces do
		piece:Destroy()
	end
	table.clear(self.pieces)
	table.clear(self.ready)
	table.clear(self.lit)
	table.clear(self.swells)
	table.clear(self.taken)
	table.clear(self.gulps)
end

return PipeGulp
