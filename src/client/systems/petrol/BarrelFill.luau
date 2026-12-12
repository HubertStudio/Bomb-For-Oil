--!nonstrict

--[=[
	A barrel filling at the tank, as every client sees it: the player holds an
	empty barrel out in front, and a pipe is built out of the tank to fill it.

	  Outlet   a valve pops out of the tank facing the player -- out of the
	           wall, or out of the roof when the tank is too short for the
	           barrel to sit below it -- with a red wheel on it.
	  Build    the pipe pushes out of the valve nozzle first, a section at a
	           time, each coupling locking on with a spark, and arches over to
	           come straight down onto the barrel.
	  Pour     the wheel spins open. A slug of oil swells the pipe on its way
	           down and pours out of the nozzle into the barrel, splashing. More
	           follows on a steady pump, each surge bulging the pipe and landing
	           with a gulp the barrel dips under, and the barrel sinks a little
	           in the hands as it gets heavier.
	  Seal     the stream cuts, the oil wells up at the top, and a cap drops on
	           and seals it with a glint. The wheel spins shut and the pipe zips
	           back into the tank, and the valve after it.
	  Lift     the full barrel is heaved overhead along with the arms and set
	           down where the barrel the server handed over stands, which then
	           takes its place.

	Only a picture. The server holds the player still for the fill and hands
	over the barrel at the end; this is timed to the same length (BarrelReload)
	and gives way to whatever actually happens. A fill that ends early cuts the
	pour where it is and lifts the barrel -- or lets it go, if no barrel came of
	it. A fill shorter than EXPRESS_BELOW (the last upgrade makes it instant) is
	not played out at all: the pipe zaps out to the barrel overhead, splashes it
	and snaps back.

	Nothing is known here about the tank's shape. Where the outlet goes is found
	by casting at the tank, and the pipe's arc is picked to suit: smooth, clear
	of the player's head, and never bent tighter than the pipe is thick.
]=]

local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local isThirdPerson = shared("isThirdPerson")

local BarrelFill = {}

--------------------------------------------------------------------------------
-- Holding the barrel

-- Where the barrel is held while it fills: out in front at chest height, in the
-- hands of arms pointing forward (CarryPoseController). From the middle of the
-- torso, forward past the chest and up toward the shoulders.
local HOLD_OFFSET = CFrame.new(0, 0.9, -2.7)

-- How see-through the barrel in hand is from first person, where it sits in
-- front of the view: on the filling player's own screen only, the same as a
-- bomb in hand (bombcodesmallbomb's HELD_TRANSPARENCY)
local FIRST_PERSON_FADE = 0.7
-- ...and on its way overhead, where the view looks up to watch it land
local LIFT_FADE = 0.15

--[=[
	The filling player's own view, in first person, is turned for them while
	it plays (stepView) -- only up and down, and steadily, so as not to make
	anyone sick. A tester felt sick with the old one (11-18): it re-aimed
	every frame at the barrel and the head as they bobbed, nodding with every
	gulp, let the mouse push it about on a spring that drifted back by
	itself, and whipped up after the barrel at over 500 degrees a second.

	Now the mouse does nothing to it meanwhile, and left and right it stays
	where the player was looking. Onto the valve as it pops out, along the
	pipe building out to the barrel and onto the barrel as it pours, it eases
	over VIEW_IN and follows on a critically damped spring of VIEW_FREQUENCY
	(radians a second): no jolt where what it watches jumps, and it watches
	where things rest -- the barrel where it is held, not where its gulps dip
	it -- seen from where the camera stood when it began, not from the head
	the animations bob. While it pours it watches this far over the barrel's
	top.

	Heaved overhead, it looks up to LOOK_UP_MAX over VIEW_UP, holds there
	VIEW_HOLD, and comes back down to where the player was looking over
	VIEW_BACK, each eased in and out: about 150 degrees a second at most. A
	zap (a fill too quick to play out) leaves the view alone.
]=]
local VIEW_IN = 0.25
local VIEW_FREQUENCY = 8
local VIEW_UP = 0.6
local VIEW_HOLD = 0.2
local VIEW_BACK = 0.75
local LOOK_UP_MAX = math.rad(76)
local VIEW_POUR_ABOVE = 0.4

-- The arms while it fills: the big bomb's hold, from Assets.Anims. Played on
-- the filling player's own character only -- the animation replicates from
-- there to everyone else -- and faded in and out over HOLD_FADE seconds.
local HOLD_ANIMATION = "BigBombHandle"
local HOLD_FADE = 0.15

-- The shoulders' height over the middle of the torso (R6). On its way overhead
-- the barrel swings about them, the same as the arms holding it.
local SHOULDER_Y = 0.5

-- Fills shorter than this, in seconds, are not played out: the pipe only zaps
-- out to the barrel overhead and back
local EXPRESS_BELOW = 0.35

-- How long past its planned end a fill is waited on, should the server never
-- say that it ended
local GIVE_UP_AFTER = 8

-- Splashes and sparks are left out for fills further than this from the camera
local DETAIL_RANGE = 140

--------------------------------------------------------------------------------
-- Sizes

-- The pipe's thickness: a share of the barrel's width, within limits. Every
-- other piece is sized off it.
local PIPE_SHARE = 0.22
local PIPE_MIN = 0.38
local PIPE_MAX = 0.6

-- How far the stream falls from the nozzle's mouth to the barrel, in studs
local STREAM_GAP = 0.85
-- The same for the zap, onto the barrel overhead
local ZAP_GAP = 0.6

-- How far the yellow ring round the nozzle's mouth stands past its end, in studs
local MOUTH_PAST = 0.03

--------------------------------------------------------------------------------
-- Look

-- Used when the drill pipes (Assets.Petrol.PipeTemplate2) have no plain colour
-- to borrow
local PIPE_COLOR = Color3.fromRGB(150, 157, 168)
local PIPE_MATERIAL = Enum.Material.Metal
-- Couplings, the valve and the nozzle: the pipe's colour, darker
local FITTING_SHADE = 0.6
-- The stripe on the valve and the nozzle's mouth
local ACCENT_COLOR = Color3.fromRGB(255, 186, 38)
local WHEEL_COLOR = Color3.fromRGB(214, 52, 44)
-- Used when the tank has no Petrol part to take the oil's look from
local OIL_COLOR = Color3.fromRGB(32, 26, 22)
local OIL_SHINE = 0.3
-- The open bung on the barrel's top
local HOLE_COLOR = Color3.fromRGB(12, 10, 9)
-- The cap is the barrel's own colour, this much darker
local CAP_SHADE = 0.7

local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local SPARK_COLOR = Color3.fromRGB(255, 206, 110)
local GLINT_COLOR = Color3.fromRGB(255, 236, 170)

local FOLDER_NAME = "BarrelFill"

--------------------------------------------------------------------------------
-- Sounds

-- The hose pushing out of the tank, heard from its end; and the pour, from the
-- moment the stream shows until it is cut (SoundFades swells it in and out)
local HOSE_SOUND = "BarrelHose"
local POUR_SOUND = "BarrelFill"
-- The hose is quickened to have pushed out by the time the oil comes down it,
-- up to this many times as fast, and faded out over HOSE_CUT seconds there if
-- it is still going
local HOSE_MAX_SPEED = 1.5
local HOSE_CUT = 0.1

--------------------------------------------------------------------------------
-- The outlet and the pipe's arc

-- Horizontal room the pipe needs between the outlet and the nozzle, and more
-- for every stud it has to climb to get over the barrel. Short of it, the
-- outlet is moved round the tank (or across the roof) until there is.
local OUTLET_ROOM = 1
local OUTLET_ROOM_PER_RISE = 0.7
local OUTLET_TURN_STEP = math.rad(8)
local OUTLET_TURN_TRIES = 11
local STRAIGHT = { 1 }
local EITHER_WAY = { 1, -1 }

-- The arc is picked from these: how far it reaches out of the outlet and how
-- high over the nozzle it comes down from (both shares of the distance
-- across), and how steeply it leaves the outlet, in degrees above level
local SHAPE_REACH = { 0.3, 0.5, 0.75, 1.05, 1.5 }
local SHAPE_DROP = { 0.3, 0.5, 0.75, 1.05, 1.4, 1.9 }
local WALL_TILTS = { -20, 0, 20, 40, 60, 90 }
local ROOF_TILTS = { 30, 45, 60, 75, 90 }
local SHAPE_SAMPLES = 16

-- The pipe has to pass this far over the head (plus the head itself), within
-- this far of the body's middle
local HEAD_CLEARANCE = 0.35
local BODY_RADIUS = 1.4

-- Points along the arc, for measuring along it
local CURVE_SAMPLES = 32
-- The tube is cut into straight sections no longer than this, nor turning more
-- than TUBE_TURN, so bends get short sections and straights long ones
local TUBE_STEP = 0.6
local TUBE_TURN = math.rad(12)
-- Each section runs this much past its ends, so the joins never show a hair
local TUBE_OVERLAP = 0.04
-- The most a section runs past a joint to close the bend, in pipe radii: a
-- right angle needs 1
local TUBE_MITRE_MAX = 1.5

-- A coupling every so often along the pipe, starting this far out of the
-- outlet and stopping short of the nozzle
local COUPLING_EVERY = 1.3
local COUPLING_FIRST = 0.55
local COUPLING_LAST_GAP = 0.45

-- The barrel moving less than this leaves the pipe where it is; further than
-- RESHAPE_AFTER from where the arc was picked, it is picked again
local PATH_SLACK = 0.03
-- Nor tipping by less than about a degree (the cosine of it)
local PATH_TIP_SLACK = math.cos(math.rad(1))
local RESHAPE_AFTER = 1.5

--------------------------------------------------------------------------------
-- Timing, in seconds, for a fill of the full length (FULL_LENGTH). A shorter
-- fill runs everything quicker, down to a quarter speed's worth of time.

local FULL_LENGTH = 3

local BARREL_POP_TIME = 0.2
local POP_TIME = 0.16
local OUTLET_TIME = 0.12
local OUTLET_STAGGER = 0.04

-- Building the pipe: longer pipes take longer
local BUILD_BASE = 0.3
local BUILD_PER_STUD = 1 / 45
local BUILD_MIN = 0.3
local BUILD_MAX = 0.75

-- The first slug of oil, from the valve to the nozzle; every surge after it
-- travels the pipe at the same speed
local SLUG_PER_STUD = 1 / 36
local SLUG_MIN = 0.1
local SLUG_MAX = 0.35
local PULSE_EVERY = 0.3
-- How much a surge swells the pipe, against the first slug's 1, and how far
-- from either end of the pipe it takes to swell fully
local PULSE_AMOUNT = 0.7
local BULGE_FADE = 0.9
-- The swelling's shape: how many balls make it, how far apart along the pipe
-- and how wide its hump is (both in pipe widths), and how much wider than the
-- pipe it gets at the top of the hump
local BULGE_BALLS = 7
local BULGE_SPACING = 0.3
local BULGE_SPREAD = 0.7
local BULGE_PEAK = 0.5

-- From the stream cutting to the server's end: the oil welling up, the cap
-- dropping on and sealing
local FINISH_TIME = 0.45
local FINISH_MIN = 0.14
-- The pour is never squeezed shorter than this
local MIN_POUR = 0.08

-- The pipe going home, and the valve after it
local RETRACT_BASE = 0.22
local RETRACT_PER_STUD = 1 / 90
local RETRACT_MAX = 0.45
local SHRINK_TIME = 0.14

-- The wheel: how far it turns to open, and how long that takes
local SPIN_ANGLE = math.rad(300)
local SPIN_TIME = 0.3

-- The nozzle swelling as it docks, and the couplings snapping on
local DOCK_TIME = 0.16
local DOCK_SWELL = 0.28
local COUPLING_POP = 0.14

-- The barrel's top: the bung opening, the oil welling up, the cap
local HOLE_TIME = 0.12
local DOME_TIME = 0.12
local CAP_DROP = 0.9
local CAP_SPIN = math.rad(540)
local SEAL_SWELL = 0.05
local SEAL_SWELL_TIME = 0.18

-- The barrel getting heavier, and dipping each time a surge lands
local SINK = 0.1
local GULP_DEPTH = 0.05
local GULP_TIME = 0.16

-- Heaving it overhead, settling there, and letting it go after a failed fill
local LIFT_TIME = 0.14
-- Slower through the filling player's own eyes, which follow it up (stepView)
local VIEW_LIFT_TIME = 0.3
local LAND_TIME = 0.14
local LAND_DIP = 0.12
local VANISH_TIME = 0.15

-- The zap: out, a spurt, and back
local ZAP_OUT_MIN = 0.12
local ZAP_OUT_MAX = 0.26
local ZAP_POUR = 0.1
local ZAP_BACK_MIN = 0.16
local ZAP_BACK_MAX = 0.3

-- The stream: how its ends fall, and how it swells when a surge comes through
local FALL_SPEED = 3
local FALL_GRAVITY = 60
local SURGE_TIME = 0.07

-- Splashes: droplets a second while it pours, and how they fly
local DROPLETS = 12
local DROP_RATE = 16
local DROP_GRAVITY = 55
local DROP_LIFE = 0.5

local SPARK_RATE = 26
local COUPLING_SPARKS = 6
local DOCK_SPARKS = 12
local GLINT_COUNT = 14

--------------------------------------------------------------------------------
-- Easing

local function clamp01(x: number): number
	if x < 0 then
		return 0
	elseif x > 1 then
		return 1
	end
	return x
end

local function smoothstep(x: number): number
	x = clamp01(x)
	return x * x * (3 - 2 * x)
end

local function easeOutCubic(x: number): number
	local u = 1 - clamp01(x)
	return 1 - u * u * u
end

local function easeInQuad(x: number): number
	x = clamp01(x)
	return x * x
end

-- 0 to 1, overshooting a little on the way and settling back: a pop
local function easeOutBack(x: number, overshoot: number?): number
	local c1 = overshoot or 1.70158
	local u = clamp01(x) - 1
	return 1 + (c1 + 1) * u * u * u + c1 * u * u
end

-- A hump over `duration`: nothing at either end, 1 in the middle
local function bump(tau: number, duration: number): number
	if tau <= 0 or tau >= duration then
		return 0
	end
	return math.sin(math.pi * tau / duration)
end

-- How far one end of the stream has fallen `tau` seconds after letting go
local function fallen(tau: number): number
	if tau <= 0 then
		return 0
	end
	return FALL_SPEED * tau + 0.5 * FALL_GRAVITY * tau * tau
end

--------------------------------------------------------------------------------
-- Geometry

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- `v`, level, turned about the vertical by `angle`
local function turnLevel(v: Vector3, angle: number): Vector3
	local c, s = math.cos(angle), math.sin(angle)
	return Vector3.new(v.X * c + v.Z * s, 0, -v.X * s + v.Z * c)
end

-- A frame at `position` whose X runs along `axis`: the length of a cylinder
local function alongAxis(position: Vector3, axis: Vector3): CFrame
	local reference = if math.abs(axis.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis
	local side = axis:Cross(reference).Unit
	return CFrame.fromMatrix(position, axis, side:Cross(axis), side)
end

-- A cylinder's frame and length to span `a` to `b`
local function between(a: Vector3, b: Vector3): (CFrame, number)
	local delta = b - a
	local length = delta.Magnitude
	if length < 1e-4 then
		return CFrame.new(a), 0
	end
	return alongAxis((a + b) * 0.5, delta / length), length
end

local function shade(color: Color3, amount: number): Color3
	return Color3.new(color.R * amount, color.G * amount, color.B * amount)
end

-- The pipe's centre line is a cubic Bezier from the outlet to the top of the
-- nozzle. Where along it, which way it heads, and how it is turning.
local function bezier(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local u = 1 - t
	return p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t)
end

local function bezierVelocity(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local u = 1 - t
	return (p1 - p0) * (3 * u * u) + (p2 - p1) * (6 * u * t) + (p3 - p2) * (3 * t * t)
end

-- The four points of `shape`'s arc from `start` (the outlet) to `finish` (the
-- top of the nozzle). It leaves along the shape's exit and comes down onto the
-- nozzle along `up`, the barrel's own up -- the hold animation tips the barrel,
-- and the nozzle has to stand square on its top to pour straight into it.
local function controlPoints(shape, start: Vector3, finish: Vector3, up: Vector3): (Vector3, Vector3, Vector3, Vector3)
	local span = math.max(flat(finish - start).Magnitude, 1)
	local rise = math.max(finish.Y - start.Y, 0)

	-- Up through a roof the pipe has to clear the barrel's height before it can
	-- turn, so it reaches out by that as much as by the distance across
	local reach = if shape.roof then math.max(span, rise + 1) else span

	local p1 = start + shape.exit * (shape.reach * reach)
	local p2 = finish + up * (shape.drop * span + rise * 0.5 + 0.4)
	return start, p1, p2, finish
end

-- The Bezier's weights at each of SHAPE_SAMPLES points, worked out once: for
-- the point, the velocity (on p1-p0, p2-p1, p3-p2) and the turning
local shapeBasis = {}
for i = 0, SHAPE_SAMPLES do
	local t = i / SHAPE_SAMPLES
	local u = 1 - t
	shapeBasis[i + 1] = {
		u * u * u,
		3 * u * u * t,
		3 * u * t * t,
		t * t * t,
		3 * u * u,
		6 * u * t,
		3 * t * t,
		6 * u,
		6 * t,
	}
end

--[=[
	Measures an arc: its tightest bend (radius), its length, its highest point,
	and how far it passes over `body` -- negative when it goes through the
	player's head -- for the stretch of it that is over the player at all.
]=]
local function measureArc(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, body: Vector3?)
	local d01, d12, d23 = p1 - p0, p2 - p1, p3 - p2
	local a0, a1 = p2 - p1 * 2 + p0, p3 - p2 * 2 + p1

	local tightest, length, top, clearance = math.huge, 0, -math.huge, math.huge
	local previous = p0

	for _, w in shapeBasis do
		local point = p0 * w[1] + p1 * w[2] + p2 * w[3] + p3 * w[4]
		local velocity = d01 * w[5] + d12 * w[6] + d23 * w[7]
		local speed = velocity.Magnitude

		if speed < 1e-5 then
			tightest = 0
		else
			local turning = velocity:Cross(a0 * w[8] + a1 * w[9]).Magnitude
			if turning > 1e-9 then
				tightest = math.min(tightest, speed * speed * speed / turning)
			end
		end

		length += (point - previous).Magnitude
		previous = point
		top = math.max(top, point.Y)

		if body then
			local dx, dz = point.X - body.X, point.Z - body.Z
			if dx * dx + dz * dz < BODY_RADIUS * BODY_RADIUS then
				clearance = math.min(clearance, point.Y - body.Y)
			end
		end
	end

	return tightest, length, top, clearance
end

--[=[
	Picks the arc for a pipe from `outlet` to `finish`, out of every shape the
	tables above allow: the gentlest bend (only up to a point -- past it, the
	shorter and lower pipe wins), close to the length of a straight run, an
	arch suited to the distance, and clear of the player's head above all.
]=]
local function chooseShape(outlet, finish: Vector3, up: Vector3, body: Vector3?, pipe: number)
	local start = outlet.start
	local across = flat(finish - start).Magnitude
	local span = math.max(across, 1)
	local chord = math.max((finish - start).Magnitude, 0.5)
	local wantTop = math.max(start.Y, finish.Y) + math.clamp(0.12 * across + 0.3, 0.4, 3)
	local roomy = math.max(0.8, 0.15 * span)
	local tilts = if outlet.roof then ROOF_TILTS else WALL_TILTS
	local preferTilt = if outlet.roof then 60 else 20

	local trial = { roof = outlet.roof, exit = Vector3.zero, reach = 0, drop = 0 }
	local best, bestScore = nil, -math.huge

	for _, degrees in tilts do
		local tilt = math.rad(degrees)
		trial.exit = outlet.outward * math.cos(tilt) + Vector3.yAxis * math.sin(tilt)

		for _, reach in SHAPE_REACH do
			trial.reach = reach

			for _, drop in SHAPE_DROP do
				trial.drop = drop

				local p0, p1, p2, p3 = controlPoints(trial, start, finish, up)
				local tightest, length, top, clearance = measureArc(p0, p1, p2, p3, body)

				local score = math.min(tightest, roomy)
					- 0.4 * (length / chord - 1)
					- 0.12 * math.abs(top - wantTop)
					- 0.003 * math.abs(degrees - preferTilt)
				if clearance < 0 then
					score -= 6 - 4 * clearance
				end
				if tightest < pipe * 0.75 then
					score -= 3
				end

				if score > bestScore then
					bestScore = score
					best = { roof = trial.roof, exit = trial.exit, reach = reach, drop = drop, tilt = degrees }
				end
			end
		end
	end

	return best
end

--[=[
	The pipe's path, measured: CURVE_SAMPLES + 1 points along the arc with the
	length up to each, and `nodes`, the indices of those points the tube's
	sections run between. `version` goes up every time it is laid again, so
	whatever was placed along the last one knows to move.
]=]
local function newPath()
	return { points = {}, lengths = {}, nodes = {}, length = 0, version = 0 }
end

local function layPath(path, shape, start: Vector3, finish: Vector3, up: Vector3)
	local p0, p1, p2, p3 = controlPoints(shape, start, finish, up)
	path.p0, path.p1, path.p2, path.p3 = p0, p1, p2, p3

	local points, lengths = path.points, path.lengths
	local total = 0
	local previous = p0
	for i = 0, CURVE_SAMPLES do
		local point = bezier(p0, p1, p2, p3, i / CURVE_SAMPLES)
		total += (point - previous).Magnitude
		points[i + 1] = point
		lengths[i + 1] = total
		previous = point
	end
	path.length = total

	-- A new section wherever the run since the last has grown long or turned
	-- far enough that a straight piece would show it
	local nodes = path.nodes
	table.clear(nodes)
	nodes[1] = 1

	local run, turned = 0, 0
	local heading: Vector3? = nil
	local last = CURVE_SAMPLES + 1
	for i = 2, last do
		local step = points[i] - points[i - 1]
		local size = step.Magnitude
		if size > 1e-6 then
			local direction = step / size
			if heading then
				turned += math.acos(math.clamp(heading:Dot(direction), -1, 1))
			end
			heading = direction
		end
		run += size

		if run >= TUBE_STEP or turned >= TUBE_TURN or i == last then
			nodes[#nodes + 1] = i
			run, turned = 0, 0
		end
	end

	path.version += 1
end

-- The point `s` studs along the path, and which way the path heads there
local function pathAt(path, s: number): (Vector3, Vector3)
	local lengths, points = path.lengths, path.points
	local last = CURVE_SAMPLES + 1

	local low, high
	if s <= 0 then
		low, high, s = 1, 2, 0
	elseif s >= path.length then
		low, high, s = last - 1, last, path.length
	else
		low, high = 1, last
		while high - low > 1 do
			local middle = (low + high) // 2
			if lengths[middle] < s then
				low = middle
			else
				high = middle
			end
		end
	end

	local span = lengths[high] - lengths[low]
	local f = if span > 1e-6 then (s - lengths[low]) / span else 0
	local point = points[low]:Lerp(points[high], f)

	local velocity = bezierVelocity(path.p0, path.p1, path.p2, path.p3, (low - 1 + f) / CURVE_SAMPLES)
	if velocity.Magnitude > 1e-5 then
		return point, velocity.Unit
	end
	local chord = points[high] - points[low]
	return point, if chord.Magnitude > 1e-5 then chord.Unit else -Vector3.yAxis
end

--------------------------------------------------------------------------------
-- The tank

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

local function castAt(tank: Instance, origin: Vector3, direction: Vector3): RaycastResult?
	rayParams.FilterDescendantsInstances = { tank }
	return workspace:Raycast(origin, direction, rayParams)
end

--[=[
	The tank's body, as a level box round it: the middle, how far out its side
	is, and its bottom and top. Taken from the Glass part, the tank proper,
	when there is one -- the whole model can carry ladders and the like that
	stand well clear of it.
]=]
local function tankBody(tank: Instance): (Vector3, number, number, number)
	local glass = tank:FindFirstChild("Glass", true)
	local cframe, size
	if glass and glass:IsA("BasePart") then
		cframe, size = glass.CFrame, glass.Size
	elseif tank:IsA("Model") then
		cframe, size = tank:GetBoundingBox()
	elseif tank:IsA("BasePart") then
		cframe, size = tank.CFrame, tank.Size
	else
		return Vector3.zero, 0, 0, 0
	end

	local x, y, z = cframe.XVector, cframe.YVector, cframe.ZVector
	local half = Vector3.new(
		math.abs(x.X) * size.X + math.abs(y.X) * size.Y + math.abs(z.X) * size.Z,
		math.abs(x.Y) * size.X + math.abs(y.Y) * size.Y + math.abs(z.Y) * size.Z,
		math.abs(x.Z) * size.X + math.abs(y.Z) * size.Y + math.abs(z.Z) * size.Z
	) * 0.5

	local middle = cframe.Position
	return middle, math.max(half.X, half.Z), middle.Y - half.Y, middle.Y + half.Y
end

--[=[
	Where on the tank the pipe comes out for a nozzle at `target`:

	  surface   the point on the tank the valve stands on
	  axis      which way the valve points: out of the wall, or up off the roof
	  outward   level, the way the pipe leans as it leaves -- the wall's own
	            facing, or toward the barrel off a roof
	  start     where the pipe itself begins, at the far end of the valve
	  roof      whether it is on the roof

	The wall, facing the barrel, a little higher than the nozzle so the pipe
	can arch over onto it -- or, for a tank too short for that, the roof. Moved
	round the tank (or across the roof) when the barrel is too close in front
	of it for the pipe to bend down onto it.
]=]
local function findOutlet(tank: Instance, target: Vector3, housing: number)
	local middle, radius, bottom, top = tankBody(tank)
	if radius <= 0 then
		return nil
	end

	local level = flat(target - middle)
	local toward = if level.Magnitude > 1e-3 then level.Unit else Vector3.zAxis

	local function roomFrom(start: Vector3): boolean
		local need = OUTLET_ROOM + OUTLET_ROOM_PER_RISE * math.max(target.Y - start.Y, 0)
		return flat(target - start).Magnitude >= need
	end

	if top >= target.Y + 0.3 then
		local height = top - bottom
		local guess = math.max(level.Magnitude - radius, 0)
		local y = math.clamp(
			target.Y + math.clamp(0.8 * guess, 0.6, 2),
			bottom + 0.15 * height,
			top - math.min(0.8, 0.15 * height)
		)
		local axisPoint = Vector3.new(middle.X, y, middle.Z)

		local first = nil
		for try = 0, OUTLET_TURN_TRIES do
			-- Straight in front first, then further round each way in turn
			local sides = if try == 0 then STRAIGHT else EITHER_WAY
			for _, side in sides do
				local direction = turnLevel(toward, side * try * OUTLET_TURN_STEP)
				local hit = castAt(tank, axisPoint + direction * (radius + 6), -direction * (radius + 7))

				local surface, normal = axisPoint + direction * radius, direction
				if hit then
					surface = hit.Position
					local facing = flat(hit.Normal)
					if facing.Magnitude > 0.5 then
						normal = facing.Unit
					end
				end

				local outlet = {
					surface = surface,
					axis = normal,
					outward = normal,
					start = surface + normal * housing,
					roof = false,
				}
				if roomFrom(outlet.start) then
					return outlet
				end
				first = first or outlet
			end
		end
		return first
	end

	-- Off the roof: in from the edge nearest the barrel, and further in -- even
	-- across to the far side -- while the barrel is still too close to bend to
	local steps = 8
	local outlet = nil
	for i = 0, steps do
		local along = (radius - 0.7) - (2 * radius - 1.4) * i / steps
		local column = Vector3.new(middle.X, 0, middle.Z) + toward * along
		local hit = castAt(tank, column + Vector3.yAxis * (top + 10), -Vector3.yAxis * (top - bottom + 20))
		local surface = if hit then hit.Position else Vector3.new(column.X, top, column.Z)

		outlet = {
			surface = surface,
			axis = Vector3.yAxis,
			outward = toward,
			start = surface + Vector3.yAxis * housing,
			roof = true,
		}
		if roomFrom(outlet.start) then
			return outlet
		end
	end
	return outlet
end

--------------------------------------------------------------------------------
-- Looks and the barrel

local look = nil

local function largestPart(container: Instance): BasePart?
	local largest, volume = nil, -1
	for _, descendant in container:GetDescendants() do
		if descendant:IsA("BasePart") then
			local size = descendant.Size
			local v = size.X * size.Y * size.Z
			if v > volume then
				largest, volume = descendant, v
			end
		end
	end
	return largest
end

-- The colour and material of `part`, when it has a plain one to borrow: not
-- a textured mesh, see-through, or glowing
local function plainLook(part: Instance?): (Color3?, Enum.Material?)
	if not part or not part:IsA("BasePart") then
		return nil, nil
	end
	if part.Transparency > 0.2 or part:FindFirstChildWhichIsA("SurfaceAppearance") then
		return nil, nil
	end
	if part:IsA("MeshPart") and part.TextureID ~= "" then
		return nil, nil
	end
	local material = part.Material
	if material == Enum.Material.Neon or material == Enum.Material.ForceField or material == Enum.Material.Glass then
		return nil, nil
	end
	return part.Color, material
end

-- The pipe's look: the drill pipes' own, so the two read as one set
local function getLook()
	if look then
		return look
	end

	local color, material = PIPE_COLOR, PIPE_MATERIAL
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local petrol = assets and assets:FindFirstChild("Petrol")
	local template = petrol and petrol:FindFirstChild("PipeTemplate2")
	if template and not template:IsA("BasePart") then
		template = largestPart(template)
	end

	local borrowedColor, borrowedMaterial = plainLook(template)
	if borrowedColor and borrowedMaterial then
		color, material = borrowedColor, borrowedMaterial
	end

	look = { pipe = color, material = material, fitting = shade(color, FITTING_SHADE) }
	return look
end

-- The oil's look: the tank's own petrol, so what pours out matches what is in it
local function oilLook(tank: Instance?): (Color3, Enum.Material, number)
	local petrol = tank and tank:FindFirstChild("Petrol", true)
	if petrol and petrol:IsA("BasePart") then
		local material = if petrol.Material == Enum.Material.Neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		return petrol.Color, material, math.min(petrol.Transparency, 0.25)
	end
	return OIL_COLOR, Enum.Material.SmoothPlastic, 0
end

local CORNERS = {}
for _, x in { -1, 1 } do
	for _, y in { -1, 1 } do
		for _, z in { -1, 1 } do
			table.insert(CORNERS, Vector3.new(x, y, z))
		end
	end
end

--[=[
	What is needed of the barrel model, measured once, all in its pivot's
	frame: the middle and size of the box round it, the middle of its top, its
	colour, where its Show part sits (PetrolController:PickUpBarrel stands a
	carried barrel by it), and the size of every piece built round it.
]=]
local templates = {}

local function infoFor(template: Model)
	local cached = templates[template]
	if cached then
		return cached
	end

	local pivot = template:GetPivot()
	local low = Vector3.one * math.huge
	local high = -low
	for _, part in template:GetDescendants() do
		if part:IsA("BasePart") then
			local frame = pivot:ToObjectSpace(part.CFrame)
			local half = part.Size * 0.5
			for _, corner in CORNERS do
				local point = frame * (half * corner)
				low = low:Min(point)
				high = high:Max(point)
			end
		end
	end
	if low.X > high.X then
		low, high = Vector3.new(-1, -1.3, -1), Vector3.new(1, 1.3, 1)
	end

	local center = (low + high) * 0.5
	local size = high - low
	local width = math.min(size.X, size.Z)
	local biggest = largestPart(template)
	local show = template:FindFirstChild("Show")

	local pipe = math.clamp(width * PIPE_SHARE, PIPE_MIN, PIPE_MAX)
	local hole = math.max(pipe * 1.3, 0.5)

	local info = {
		center = center,
		size = size,
		top = Vector3.new(center.X, high.Y, center.Z),
		color = if biggest then biggest.Color else Color3.fromRGB(150, 60, 40),
		showToPivot = if show and show:IsA("BasePart") then show.CFrame:ToObjectSpace(pivot) else CFrame.identity,

		dims = {
			pipe = pipe,
			coupling = pipe * 1.34,
			couplingLength = pipe * 0.42,
			flange = pipe * 2.3,
			flangeThickness = pipe * 0.32,
			housing = pipe * 1.55,
			housingLength = pipe * 1.6,
			band = pipe * 1.72,
			bandThickness = pipe * 0.24,
			elbow = pipe * 1.42,
			stem = pipe * 0.32,
			stemLength = pipe * 0.95,
			wheel = pipe * 1.15,
			wheelRim = pipe * 0.2,
			wheelSpoke = pipe * 0.14,
			hub = pipe * 0.5,
			nozzle = pipe * 1.3,
			nozzleLength = pipe * 1.25,
			mouth = pipe * 1.62,
			mouthThickness = pipe * 0.26,
			stream = pipe * 0.48,
			hole = hole,
			holeThickness = 0.04,
			dome = hole * 0.4,
			cap = hole * 1.28,
			capThickness = pipe * 0.34,
			drop = pipe * 0.32,
		},
	}
	templates[template] = info
	return info
end

--------------------------------------------------------------------------------
-- Parts

-- Everything placed this frame, moved in one go once every fill has stepped
local moveParts: { BasePart } = {}
local moveFrames: { CFrame } = {}

-- Shows `element` at `cframe`, at `size` if given
local function place(element, cframe: CFrame, size: Vector3?)
	if not element.shown then
		element.part.Transparency = element.alpha
		element.shown = true
	end
	if size and size ~= element.size then
		element.part.Size = size
		element.size = size
	end
	moveParts[#moveParts + 1] = element.part
	moveFrames[#moveFrames + 1] = cframe
end

local function hide(element)
	if element.shown then
		element.part.Transparency = 1
		element.shown = false
	end
	element.version = nil
end

local function effectsFolder(): Instance
	local folder = workspace:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = workspace
	end
	return folder
end

-- The valve wheel: six pieces of rim round a hub, three spokes across, laid
-- in its own level plane (its axle is its Y). Positions and sizes for a wheel
-- `radius` across the corners.
local function wheelPieces(radius: number, rim: number, spoke: number, hub: number)
	local pieces = {}
	local apothem = radius * math.cos(math.pi / 6)

	for i = 0, 5 do
		local angle = i * math.pi / 3
		table.insert(pieces, {
			offset = Vector3.new(math.cos(angle), 0, math.sin(angle)) * apothem,
			rotation = CFrame.Angles(0, -(angle + math.pi / 2), 0),
			size = Vector3.new(radius * 1.12, rim, rim),
		})
	end
	for i = 0, 2 do
		table.insert(pieces, {
			offset = Vector3.zero,
			rotation = CFrame.Angles(0, -i * math.pi / 3, 0),
			size = Vector3.new(apothem * 2, spoke, spoke),
		})
	end
	table.insert(pieces, {
		offset = Vector3.zero,
		rotation = CFrame.Angles(0, 0, math.pi / 2),
		size = Vector3.new(rim * 1.6, hub, hub),
		hub = true,
	})
	return pieces
end

--------------------------------------------------------------------------------
-- A fill

local Fill = {}
Fill.__index = Fill

local rng = Random.new()

--[=[
	`mode` is "fill" -- the whole thing, the barrel in hand -- or "zap", the
	pipe flicking out to the barrel already overhead. `getStack` hands back the
	barrels PetrolController has stood over the player's head, once there are
	any. `count` is how many barrels are held, one on another (the strong man
	carries two): the pipe pours into the top one.
]=]
function Fill.new(player: Player, mode: string, tank: Instance?, duration: number, template: Model, getStack, count: number?)
	local character = player.Character
	local torso = character and (character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso"))
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local head = character and character:FindFirstChild("Head")
	if not (torso and torso:IsA("BasePart") and root and root:IsA("BasePart") and head and head:IsA("BasePart")) then
		return nil
	end

	local info = infoFor(template)
	local now = os.clock()

	local self = setmetatable({
		player = player,
		character = character,
		torso = torso,
		root = root,
		head = head,
		mode = mode,
		duration = duration,
		template = template,
		-- Barrels held, one on another; only ever more than one in hand
		count = if mode == "fill" then math.max(1, math.floor(count or 1)) else 1,
		-- The ones over the bottom barrel, which follow it wherever it goes
		extras = {},
		-- [extra] = when it popped on, for one handed over without being held
		poppedAt = {},
		info = info,
		dims = info.dims,
		getStack = getStack,
		startedAt = now,
		lastStep = now,
		near = true,

		pulses = {},
		arrivals = {},
		arrived = 0,
		locked = {},
		couplingAt = {},
		tube = {},
		couplings = {},
		drops = {},
		dropBudget = 0,
		dropsAlive = 0,

		hiddenModels = {},
		hidden = {},
	}, Fill)

	-- The filling player looking through their own eyes: the view follows it
	-- -- not for a zap, over too soon for the view to go anywhere and back
	local camera = workspace.CurrentCamera
	if
		mode == "fill"
		and player == Players.LocalPlayer
		and camera
		and camera.CameraType ~= Enum.CameraType.Scriptable
		and not isThirdPerson()
	then
		self.view = {
			-- Where they looked when it began; where the camera stood then,
			-- and the torso, from the character's root -- what it watches is
			-- seen from there, and held there, not where the animations bob
			-- the head and the arms to
			startPitch = nil,
			startYaw = nil,
			eye = nil,
			torso = nil,
			-- How far it is turned up (or down) from where they looked, and
			-- how fast, as laid on last frame
			pitch = 0,
			speed = 0,
			lastAt = nil,
			-- Where it was turned to as it began to go up, and to come back
			upFrom = nil,
			backFrom = nil,
		}
	end

	self.folder = Instance.new("Folder")
	self.folder.Name = player.Name
	self.folder.Parent = effectsFolder()

	-- Whatever goes wrong setting it up, nothing is left lying about and the
	-- fill itself carries on without it
	local ok, problem = pcall(function()
		if mode == "fill" then
			self:_makeBarrel()
			self:_playHold()
		end

		local _, pipeEnd, up = self:_target()
		if tank then
			local outlet = findOutlet(tank, pipeEnd, self.dims.housingLength)
			if outlet then
				self.outlet = outlet
				self.shape = chooseShape(outlet, pipeEnd, up, self:_body(), self.dims.pipe)
				self.shapeEnd = pipeEnd
				self.path = newPath()
				layPath(self.path, self.shape, outlet.start, pipeEnd, up)
				self.pathEnd = pipeEnd
				self.pathUp = up
				self:_layCouplings()
				self:_makeKit(tank)
			end
		end

		self:_plan()
		self:_readySounds()
	end)
	if not ok then
		warn("[BarrelFill] could not start the fill:", problem)
		self:destroy()
		return nil
	end

	return self
end

--------------------------------------------------------------------------------
-- Sounds

--[=[
	Made as the fill starts, so each is heard the moment it is due rather than
	once a copy made then has loaded: the hose, on the light at the pipe's end
	(fx.part) that follows it out of the tank, and the pour, already going but
	silent. No pipe, no hose and no stream: nothing to hear.
]=]
function Fill:_readySounds()
	if not (self.path and self.fx) then
		return
	end
	local SoundController = shared("SoundController")
	self.hoseSound = SoundController:GetSound(HOSE_SOUND):SetSource(self.fx.part)
	self.stopPourSound, self.swellPour = SoundController:Loop(POUR_SOUND, self.torso, { cued = true })
end

--[=[
	The hose as the pipe starts out of the tank (b0): quickened to fit before
	the oil comes down it (s1), as far as HOSE_MAX_SPEED, and faded out there --
	or as it heads home, should the fill be cut before then. Not at all on a
	frame that comes too late for it.
]=]
function Fill:_soundHose(t: number)
	local hose = self.hoseSound
	if not hose then
		return
	end
	local sound = hose.Sound
	local cut = math.min(self.s1, self.r0)
	if not self.hoseStarted then
		if t >= self.b0 and t < cut then
			self.hoseStarted = true
			local window = cut - self.b0
			local length = sound.TimeLength
			sound.PlaybackSpeed = if length > 0 and window > 0 then math.clamp(length / window, 1, HOSE_MAX_SPEED) else 1
			sound.TimePosition = 0
			sound:Play()
		end
	elseif not self.hoseCut and t >= cut then
		self.hoseCut = true
		TweenService:Create(sound, TweenInfo.new(HOSE_CUT), { Volume = 0 }):Play()
	end
end

--------------------------------------------------------------------------------
-- Planning

-- When everything happens, in seconds from the start
function Fill:_plan()
	local length = if self.path then self.path.length else 0

	if self.mode == "zap" then
		self.pace = 0.5
		self.b0 = 0.05
		self.b1 = self.b0 + math.clamp(0.12 + length / 150, ZAP_OUT_MIN, ZAP_OUT_MAX)
		self.travel = 0
		self.s1 = self.b1
		self.p1 = self.b1 + ZAP_POUR
		self.r0 = self.p1 + 0.02
		self.r1 = self.r0 + math.clamp(0.16 + length / 120, ZAP_BACK_MIN, ZAP_BACK_MAX)
		self.outletOut = self.r1
		self.c0, self.c1, self.c2 = math.huge, math.huge, math.huge
		self.spinTime = 0.12
		return
	end

	local duration = self.duration
	local pace = math.clamp(duration / FULL_LENGTH, 0.25, 1)
	self.pace = pace

	local outlet = OUTLET_TIME * pace
	local build = math.clamp(BUILD_BASE + length * BUILD_PER_STUD, BUILD_MIN, BUILD_MAX) * pace
	local slug = math.clamp(length * SLUG_PER_STUD, SLUG_MIN, SLUG_MAX) * pace
	local finish = math.clamp(FINISH_TIME * pace, FINISH_MIN, FINISH_TIME)

	-- Squeezed to fit, the pour keeping at least its minimum
	local before = outlet + build + slug
	local room = duration - finish - MIN_POUR
	if before > room then
		local k = math.max(room, 0.05) / before
		outlet *= k
		build *= k
		slug *= k
	end

	self.b0 = outlet
	self.b1 = outlet + build
	self.travel = slug
	self.s1 = self.b1 + slug
	self.p1 = math.max(duration - finish, self.s1 + 0.02)

	-- The first surge is the slug that starts the pour; the rest follow on the
	-- pump for as long as there is pouring left for them to arrive in. No
	-- pipe, no oil: nothing arrives.
	local launch = self.b1
	while self.path and launch + slug <= self.p1 - 0.02 do
		table.insert(self.pulses, launch)
		table.insert(self.arrivals, launch + slug)
		launch += PULSE_EVERY
	end

	-- The cap waits for the nozzle to have pulled clear before it drops
	self.c0 = self.p1 + 0.45 * finish
	self.c1 = self.c0 + 0.3 * finish
	self.c2 = self.c1 + 0.2 * finish

	self.r0 = self.p1 + 0.04 * pace
	self.r1 = self.r0 + math.clamp(RETRACT_BASE + length * RETRACT_PER_STUD, RETRACT_BASE, RETRACT_MAX) * math.max(pace, 0.6)
	self.outletOut = self.r1
	self.spinTime = SPIN_TIME * math.max(pace, 0.5)
end

-- How far along the pipe its end has reached at `t`
function Fill:_front(t: number): number
	local length = self.path.length
	if t < self.b0 then
		return 0
	end
	if t >= self.r0 then
		local u = (t - self.r0) / (self.r1 - self.r0)
		if u >= 1 then
			return 0
		end
		return (self.retractFrom or length) * (1 - u * u)
	end
	if t < self.b1 then
		local u = (t - self.b0) / (self.b1 - self.b0)
		-- Out quick, easing a touch as it reaches the barrel
		return length * u * (1.35 - 0.35 * u)
	end
	return length
end

--[=[
	Stops the pour at `t`, wherever it has got to: the pipe heads home from
	where its end is now, and nothing still on its way down it arrives.
]=]
function Fill:_cutShort(t: number)
	-- Already on its way home, or home: there is nothing left to cut
	if t >= self.r0 then
		return
	end
	if self.path then
		self.retractFrom = self:_front(t)
	end
	local length = if self.path then self.path.length else 0

	self.p1 = math.min(self.p1, t)
	self.b1 = math.min(self.b1, t)
	self.r0 = t
	self.r1 = t + math.clamp(RETRACT_BASE + length * RETRACT_PER_STUD, RETRACT_BASE, RETRACT_MAX) * 0.7
	self.outletOut = self.r1
end

--------------------------------------------------------------------------------
-- Where things are

-- The top of the barrel overhead -- the highest of the stack -- and its up
function Fill:_overheadTop(): (Vector3, Vector3)
	local info = self.info
	local stack = self.getStack and self.getStack()
	local highest = stack and stack[#stack]
	if highest and highest.Parent then
		local pivot = highest:GetPivot()
		return pivot * info.top, pivot.UpVector
	end

	-- Not stood there yet: where PetrolController:PickUpBarrel will stand it
	local count = math.max(1, tonumber(self.player:GetAttribute("BarrelCount")) or 1)
	local rootFrame = self.root.CFrame
	local offset = self.head.Position.Y - rootFrame.Position.Y + 2 + info.size.Y * (count - 1)
	local pivot = rootFrame * CFrame.new(0, offset, 0) * info.showToPivot
	return pivot * info.top, pivot.UpVector
end

--[=[
	The nozzle's mouth, where the pipe ends (the top of the nozzle) and which
	way is up: over the barrel in hand, or the barrel overhead for a zap.
	Over where the barrel is held, not where it has dipped to -- the pipe is
	rigid, and the barrel moves in the hands under it.
]=]
function Fill:_target(): (Vector3, Vector3, Vector3)
	local top, up, gap
	if self.mode == "zap" then
		top, up = self:_overheadTop()
		gap = ZAP_GAP
	else
		-- Over the top of the stack held: the top barrel's top
		local hold = self.torso.CFrame * HOLD_OFFSET
		up = hold.UpVector
		top = hold.Position + up * (self.info.size.Y * 0.5 + self:_stackHeight(1))
		gap = STREAM_GAP
	end
	local mouth = top + up * gap
	return mouth, mouth + up * self.dims.nozzleLength, up
end

-- What the pipe has to clear: over the middle of the body, above the head
function Fill:_body(): Vector3
	local head = self.head
	local torso = self.torso.Position
	return Vector3.new(torso.X, head.Position.Y + head.Size.Y * 0.5 + HEAD_CLEARANCE, torso.Z)
end

function Fill:_layCouplings()
	local at = self.couplingAt
	table.clear(at)
	local length = self.path.length
	local s = COUPLING_FIRST
	while s < length - COUPLING_LAST_GAP do
		table.insert(at, s)
		s += COUPLING_EVERY
	end
end

--------------------------------------------------------------------------------
-- Building the pieces

function Fill:_element(shape: Enum.PartType, color: Color3, material: Enum.Material, options: { [string]: any }?)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.CastShadow = options ~= nil and options.shadow == true
	part.Shape = shape
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Color = color
	part.Material = material
	part.Reflectance = if options and options.shine then options.shine else 0
	part.Size = Vector3.one * 0.1
	part.Transparency = 1

	if options and options.ellipsoid then
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = part
	end

	part.Parent = self.folder
	return { part = part, alpha = if options and options.alpha then options.alpha else 0, shown = false }
end

-- The hold animation on the local player's own arms, for as long as the
-- barrel is in them
function Fill:_playHold()
	if self.player ~= Players.LocalPlayer then
		return
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local anims = assets and assets:FindFirstChild("Anims")
	local animation = anims and anims:FindFirstChild(HOLD_ANIMATION)
	local humanoid = self.character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not (animation and animation:IsA("Animation") and animator) then
		warn(("[BarrelFill] no Assets.Anims.%s or Animator -- the barrel is held without it"):format(HOLD_ANIMATION))
		return
	end

	local track = animator:LoadAnimation(animation)
	track.Looped = true
	track.Priority = Enum.AnimationPriority.Action
	track:Play(HOLD_FADE)
	self.holdTrack = track
end

function Fill:_stopHold()
	local track = self.holdTrack
	if track then
		self.holdTrack = nil
		track:Stop(HOLD_FADE)
	end
end

-- A copy of the barrel for the hands, in nobody's way
function Fill:_newBarrel(): Model
	local model = self.template:Clone()
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.Massless = true
		end
	end
	return model
end

function Fill:_makeBarrel()
	-- Parented once it is first stood in the hands, so it never shows for a
	-- frame wherever the template was saved
	self.barrel = self:_newBarrel()
	self.barrelScale = 1
	-- The strong man's: the rest of the stack, on top of it
	for _ = 2, self.count do
		table.insert(self.extras, self:_newBarrel())
	end
end

-- How far the top barrel of the stack held sits over the bottom one, at `scale`
function Fill:_stackHeight(scale: number): number
	return self.info.size.Y * (#self.extras) * scale
end

-- The barrels in hand gone: the bottom one and any on it
function Fill:_dropBarrels()
	if self.barrel then
		self.barrel:Destroy()
		self.barrel = nil
	end
	for _, extra in self.extras do
		extra:Destroy()
	end
	table.clear(self.extras)
	table.clear(self.poppedAt)
end

function Fill:_makeKit(tank: Instance)
	local dims = self.dims
	local pipeLook = getLook()
	local fitting, material = pipeLook.fitting, pipeLook.material
	local cylinder, ball, block = Enum.PartType.Cylinder, Enum.PartType.Ball, Enum.PartType.Block
	local smooth = Enum.Material.SmoothPlastic
	self.pipeLook = pipeLook

	-- The valve. Its wheel's axle goes up off a valve in the wall -- unless the
	-- pipe climbs straight out of it, when the wheel would be in the way and
	-- goes on its side -- or toward the barrel off one on the roof.
	local outlet = self.outlet
	local stemDirection
	if outlet.roof then
		stemDirection = outlet.outward
	elseif self.shape and self.shape.tilt > 45 then
		stemDirection = outlet.axis:Cross(Vector3.yAxis).Unit
	else
		stemDirection = Vector3.yAxis
	end
	outlet.frame = CFrame.fromMatrix(outlet.surface, outlet.axis, stemDirection, outlet.axis:Cross(stemDirection))

	self.flange = self:_element(cylinder, fitting, material, { shadow = true })
	self.housing = self:_element(cylinder, fitting, material, { shadow = true })
	self.band = self:_element(cylinder, ACCENT_COLOR, smooth)
	self.elbow = self:_element(ball, fitting, material, { shadow = true })
	self.stem = self:_element(cylinder, fitting, material)

	self.wheel = {}
	for _, piece in wheelPieces(dims.wheel, dims.wheelRim, dims.wheelSpoke, dims.hub) do
		local element = self:_element(cylinder, if piece.hub then fitting else WHEEL_COLOR, smooth)
		if not piece.hub then
			element.part.Shape = block
		end
		element.piece = piece
		table.insert(self.wheel, element)
	end

	self.nozzle = self:_element(cylinder, fitting, material, { shadow = true })
	self.mouth = self:_element(cylinder, ACCENT_COLOR, smooth)

	-- Enough balls for three surges in the pipe at once
	self.bulges = {}
	for _ = 1, 3 * BULGE_BALLS do
		table.insert(self.bulges, self:_element(ball, pipeLook.pipe, material))
	end

	-- The oil
	local oilColor, oilMaterial, oilAlpha = oilLook(tank)
	local oil = { alpha = oilAlpha, shine = if oilMaterial == smooth then OIL_SHINE else 0 }
	self.stream = self:_element(cylinder, oilColor, oilMaterial, oil)
	self.streamHead = self:_element(ball, oilColor, oilMaterial, oil)
	self.streamTail = self:_element(ball, oilColor, oilMaterial, oil)
	for _ = 1, DROPLETS do
		table.insert(self.drops, { element = self:_element(ball, oilColor, oilMaterial, oil), alive = false })
	end

	-- The barrel's top: only when there is a barrel in hand to fill
	if self.mode == "fill" then
		self.hole = self:_element(cylinder, HOLE_COLOR, smooth)
		self.dome = self:_element(block, oilColor, oilMaterial, {
			alpha = oilAlpha,
			shine = oil.shine,
			ellipsoid = true,
		})
		local capColor = shade(self.info.color, CAP_SHADE)
		self.cap = self:_element(cylinder, capColor, smooth)
		self.capGrip = self:_element(block, shade(capColor, 0.8), smooth)
	end

	-- Sparks, the glint and a light, all from one hidden part moved about
	local holder = Instance.new("Part")
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.one * 0.2
	holder.Parent = self.folder

	local attachment = Instance.new("Attachment")
	attachment.Parent = holder

	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = SPARK_TEXTURE
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 246, 214), SPARK_COLOR)
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, dims.pipe * 0.55),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Lifetime = NumberRange.new(0.15, 0.32)
	sparks.Speed = NumberRange.new(4, 9)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -30, 0)
	sparks.Drag = 3
	sparks.Rotation = NumberRange.new(0, 360)
	sparks.RotSpeed = NumberRange.new(-300, 300)
	sparks.Rate = 0
	sparks.Parent = attachment

	local glint = Instance.new("ParticleEmitter")
	glint.Texture = SPARK_TEXTURE
	glint.Color = ColorSequence.new(Color3.fromRGB(255, 255, 240), GLINT_COLOR)
	glint.LightEmission = 1
	glint.LightInfluence = 0
	glint.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, dims.pipe * 0.9),
		NumberSequenceKeypoint.new(0.3, dims.pipe * 1.1),
		NumberSequenceKeypoint.new(1, 0),
	})
	glint.Lifetime = NumberRange.new(0.35, 0.6)
	glint.Speed = NumberRange.new(2, 5)
	glint.SpreadAngle = Vector2.new(180, 180)
	glint.Acceleration = Vector3.new(0, -4, 0)
	glint.Drag = 4
	glint.Rotation = NumberRange.new(0, 360)
	glint.RotSpeed = NumberRange.new(-180, 180)
	glint.Rate = 0
	glint.Parent = attachment

	local light = Instance.new("PointLight")
	light.Color = SPARK_COLOR
	light.Range = 7
	light.Brightness = 0
	light.Shadows = false
	light.Enabled = false
	light.Parent = attachment

	self.fx = { part = holder, sparks = sparks, glint = glint, light = light }
end

function Fill:_tubeSection(k: number)
	local pipeLook = self.pipeLook
	local element = self:_element(Enum.PartType.Cylinder, pipeLook.pipe, pipeLook.material, { shadow = true })
	self.tube[k] = element
	return element
end

function Fill:_couplingSection(i: number)
	local element = self:_element(Enum.PartType.Cylinder, self.pipeLook.fitting, self.pipeLook.material)
	self.couplings[i] = element
	return element
end

--------------------------------------------------------------------------------
-- Effects

function Fill:_sparkAt(position: Vector3, count: number)
	if self.fx and self.near then
		self.fx.part.CFrame = CFrame.new(position)
		self.fx.sparks:Emit(count)
	end
end

function Fill:_glintAt(position: Vector3, count: number)
	if self.fx and self.near then
		self.fx.part.CFrame = CFrame.new(position)
		self.fx.glint:Emit(count)
	end
end

function Fill:_spawnDrop(t: number, origin: Vector3, up: Vector3, power: number)
	for _, drop in self.drops do
		if not drop.alive then
			local angle = rng:NextNumber(0, math.pi * 2)
			local outward = Vector3.new(math.cos(angle), 0, math.sin(angle))
			drop.alive = true
			drop.born = t
			drop.from = origin + outward * rng:NextNumber(0, self.dims.stream * 0.5) + up * 0.03
			drop.velocity = (outward * rng:NextNumber(1.2, 3.2) + up * rng:NextNumber(2.4, 4.8)) * power
			drop.size = self.dims.drop * rng:NextNumber(0.7, 1.25)
			drop.floor = origin.Y - 0.02
			return
		end
	end
end

function Fill:_splash(t: number, origin: Vector3, up: Vector3, count: number, power: number)
	if not self.near or not self.drops[1] then
		return
	end
	for _ = 1, count do
		self:_spawnDrop(t, origin, up, power)
	end
end

-- How much the stream is swelled at `t` by the surges that have just arrived
function Fill:_surge(t: number): number
	local amount = 0
	for _, arrival in self.arrivals do
		if t >= arrival and arrival <= self.p1 then
			amount += math.exp(-(t - arrival) / SURGE_TIME)
		end
	end
	return math.min(amount, 1.5)
end

--------------------------------------------------------------------------------
-- The barrel in hand

function Fill:_placeBarrel(center: CFrame, scale: number, t: number)
	local model = self.barrel
	local resize = math.abs(scale - self.barrelScale) > 1e-3
	if resize then
		model:ScaleTo(math.max(scale, 0.05))
		self.barrelScale = math.max(scale, 0.05)
	end
	model:PivotTo(center * CFrame.new(-self.info.center * self.barrelScale))
	if not model.Parent then
		model.Parent = self.folder
	end

	-- The rest of the stack, each a barrel's height on the one under it
	for index, extra in self.extras do
		local own = self.barrelScale
		local poppedAt = self.poppedAt[extra]
		if poppedAt then
			-- Handed over without being held: popping on, as the bottom one
			-- popped into the hands
			local u = (t - poppedAt) / BARREL_POP_TIME
			if u >= 1 then
				self.poppedAt[extra] = nil
			else
				own *= 0.55 + 0.45 * easeOutBack(u)
			end
			extra:ScaleTo(own)
		elseif resize then
			extra:ScaleTo(own)
		end
		local above = center * CFrame.new(0, self.info.size.Y * index * self.barrelScale, 0)
		extra:PivotTo(above * CFrame.new(-self.info.center * own))
		if not extra.Parent then
			extra.Parent = self.folder
		end
	end
end

-- Keeps the barrels overhead out of sight while this one is on its way up to
-- them, picking up any that have been stood there since
function Fill:_hideStack()
	local stack = self.getStack and self.getStack()
	if not stack then
		return
	end
	for _, model in stack do
		if not self.hiddenModels[model] then
			self.hiddenModels[model] = true
			for _, descendant in model:GetDescendants() do
				if descendant:IsA("BasePart") or descendant:IsA("Decal") then
					descendant.LocalTransparencyModifier = 1
					table.insert(self.hidden, descendant)
				end
			end
		end
	end
end

--[=[
	The barrel in hand, and what sits on its top, see-through while the filling
	player looks from first person -- it is right in front of their view there
	-- and solid zoomed out. Nobody else's screen changes.
]=]
function Fill:_applyFade()
	local fade = 0
	if self.player == Players.LocalPlayer and not isThirdPerson() then
		fade = if self.liftAt then LIFT_FADE else FIRST_PERSON_FADE
	end
	if fade == self.fade then
		return
	end
	self.fade = fade

	local held = table.clone(self.extras)
	if self.barrel then
		table.insert(held, self.barrel)
	end
	for _, model in held do
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BasePart") or descendant:IsA("Decal") then
				descendant.LocalTransparencyModifier = fade
			end
		end
	end
	for _, element in { self.hole, self.dome, self.cap, self.capGrip } do
		element.part.LocalTransparencyModifier = fade
	end
end

function Fill:_revealStack()
	for _, instance in self.hidden do
		instance.LocalTransparencyModifier = 0
	end
	table.clear(self.hidden)
end

-- Where the middle of the barrel ends up overhead: on the first barrel of the
-- stack, or where it will stand while there is none yet
function Fill:_liftTarget(): CFrame
	local info = self.info
	local stack = self.getStack and self.getStack()
	local first = stack and stack[1]
	if first and first.Parent then
		return first:GetPivot() * CFrame.new(info.center)
	end
	local rootFrame = self.root.CFrame
	local offset = self.head.Position.Y - rootFrame.Position.Y + 2
	return rootFrame * CFrame.new(0, offset, 0) * info.showToPivot * CFrame.new(info.center)
end

--[=[
	The barrel on its way overhead, `from` being where it was held: swung up
	about the shoulders along with the arms, the radius easing from the reach
	in front to the height above, then settling a little onto the head. Hands
	over to the barrels stood there once it has, and gives back nil.
]=]
function Fill:_liftFrame(t: number, torsoFrame: CFrame, from: CFrame): CFrame?
	if not self.liftFrom then
		self.liftFrom = torsoFrame:ToObjectSpace(from)
	end
	self:_hideStack()

	local target = self:_liftTarget()
	local tau = t - self.liftAt
	local liftTime = if self.view then VIEW_LIFT_TIME else LIFT_TIME
	if tau >= liftTime + LAND_TIME then
		self:_revealStack()
		self:_dropBarrels()
		return nil
	end
	if tau >= liftTime then
		return target - target.UpVector * (LAND_DIP * bump(tau - liftTime, LAND_TIME))
	end

	local u = easeOutCubic(tau / liftTime)
	local a = self.liftFrom
	local b = torsoFrame:ToObjectSpace(target)
	local angleA = math.atan2(a.Y - SHOULDER_Y, -a.Z)
	local angleB = math.atan2(b.Y - SHOULDER_Y, -b.Z)
	local radiusA = Vector2.new(a.Y - SHOULDER_Y, a.Z).Magnitude
	local radiusB = Vector2.new(b.Y - SHOULDER_Y, b.Z).Magnitude
	local angle = angleA + (angleB - angleA) * u
	local radius = radiusA + (radiusB - radiusA) * u

	local position = Vector3.new(a.X + (b.X - a.X) * u, SHOULDER_Y + radius * math.sin(angle), -radius * math.cos(angle))
	return torsoFrame * (a.Rotation:Lerp(b.Rotation, u) + position)
end

-- Where the middle of the barrel in hand is at `t`, and how big: nil once it
-- has gone, overhead or out of the hands
function Fill:_barrelFrame(t: number): (CFrame?, number)
	local torsoFrame = self.torso.CFrame
	local hold = torsoFrame * HOLD_OFFSET

	-- Popping into the hands
	local scale = 0.55 + 0.45 * easeOutBack(t / BARREL_POP_TIME)
	local lift = -0.25 * (1 - easeOutCubic(t / BARREL_POP_TIME))

	-- Heavier as it fills, and a gulp each time a surge lands in it
	if self.path and self.s1 < self.p1 then
		lift -= SINK * smoothstep((t - self.s1) / (self.p1 - self.s1))
	end
	for i, arrival in self.arrivals do
		if arrival <= self.p1 then
			lift -= GULP_DEPTH * (if i == 1 then 1.6 else 1) * bump(t - arrival, GULP_TIME)
		end
	end

	-- Sealed: a swell
	scale *= 1 + SEAL_SWELL * bump(t - self.c1, SEAL_SWELL_TIME)

	if self.vanishAt then
		local u = (t - self.vanishAt) / VANISH_TIME
		if u >= 1 then
			self:_dropBarrels()
			return nil, 0
		end
		scale *= 1 - easeInQuad(u)
	end

	local center = hold + hold.UpVector * lift
	if self.liftAt and t >= self.liftAt then
		local lifted = self:_liftFrame(t, torsoFrame, center)
		if not lifted then
			return nil, 0
		end
		center = lifted
	end
	return center, scale
end

--------------------------------------------------------------------------------
-- Drawing

-- How far the valve has popped out (or shrunk back) for one of its three
-- groups: 1 the flange, 2 the body, 3 the wheel
function Fill:_outletGrowth(t: number, group: number): number
	local pop = POP_TIME * math.max(self.pace, 0.5)
	local stagger = OUTLET_STAGGER * self.pace
	local k = easeOutBack((t - (group - 1) * stagger) / pop)
	if t >= self.outletOut then
		local u = (t - self.outletOut - (3 - group) * stagger) / SHRINK_TIME
		k *= 1 - easeInQuad(u)
	end
	return k
end

function Fill:_drawOutlet(t: number)
	local k1 = self:_outletGrowth(t, 1)
	local k2 = self:_outletGrowth(t, 2)
	local k3 = self:_outletGrowth(t, 3)
	local spin = SPIN_ANGLE * (smoothstep((t - self.b1) / self.spinTime) - smoothstep((t - self.p1) / self.spinTime))

	-- Nothing moves once it has popped out, until the wheel turns
	local last = self.outletDrawn
	if last and last[1] == k1 and last[2] == k2 and last[3] == k3 and last[4] == spin then
		return
	end
	self.outletDrawn = { k1, k2, k3, spin }

	local dims = self.dims
	local frame = self.outlet.frame

	-- Grown out of the tank: everything's distance from the wall scales too
	local function put(element, k: number, offset: Vector3, size: Vector3, rotation: CFrame?)
		if k < 0.02 then
			hide(element)
			return
		end
		local cframe = frame * CFrame.new(offset * k)
		if rotation then
			cframe *= rotation
		end
		place(element, cframe, size * k)
	end

	local housing = dims.housingLength
	put(self.flange, k1, Vector3.new(dims.flangeThickness * 0.5 - 0.04, 0, 0), Vector3.new(dims.flangeThickness, dims.flange, dims.flange))
	put(self.housing, k2, Vector3.new(housing * 0.5, 0, 0), Vector3.new(housing, dims.housing, dims.housing))
	put(self.band, k2, Vector3.new(housing * 0.55, 0, 0), Vector3.new(dims.bandThickness, dims.band, dims.band))
	put(self.elbow, k2, Vector3.new(housing, 0, 0), Vector3.one * dims.elbow)

	local stemAt = housing * 0.45
	put(
		self.stem,
		k3,
		Vector3.new(stemAt, dims.housing * 0.5 + dims.stemLength * 0.5, 0),
		Vector3.new(dims.stemLength, dims.stem, dims.stem),
		CFrame.Angles(0, 0, math.pi / 2)
	)

	local wheelAt = Vector3.new(stemAt, dims.housing * 0.5 + dims.stemLength, 0)
	if k3 < 0.02 then
		for _, element in self.wheel do
			hide(element)
		end
	else
		local wheelFrame = frame * CFrame.new(wheelAt * k3) * CFrame.Angles(0, spin, 0)
		for _, element in self.wheel do
			local piece = element.piece
			place(element, wheelFrame * CFrame.new(piece.offset * k3) * piece.rotation, piece.size * k3)
		end
	end
end

--[=[
	How far a section has to run past the joint at node `k` so that it meets
	the next one on the outside of the bend, not just the inside: two straight
	pieces meeting at an angle leave a wedge open there otherwise, plain to see
	on the tight turn down onto the barrel. Half the pipe's width times the
	tangent of half the bend; past the joint the rest of it is inside the other
	piece, out of sight.
]=]
local function mitre(points, nodes, k: number, radius: number): number
	local before, here, after = nodes[k - 1], nodes[k], nodes[k + 1]
	if not (before and after) then
		return 0
	end
	local into = points[here] - points[before]
	local out = points[after] - points[here]
	if into.Magnitude < 1e-5 or out.Magnitude < 1e-5 then
		return 0
	end
	local bend = math.acos(math.clamp(into.Unit:Dot(out.Unit), -1, 1))
	return math.min(radius * math.tan(bend * 0.5), radius * TUBE_MITRE_MAX)
end

function Fill:_drawTube(front: number)
	local path = self.path
	local nodes, points, lengths = path.nodes, path.points, path.lengths
	local pipe = self.dims.pipe
	local radius = pipe * 0.5
	local sections = #nodes - 1

	for k = 1, sections do
		local element = self.tube[k] or self:_tubeSection(k)
		local from = lengths[nodes[k]]
		local to = lengths[nodes[k + 1]]

		if front <= from + 1e-3 then
			hide(element)
		elseif front >= to then
			-- Whole: placed once, and again only if the path is laid again
			if element.version ~= path.version or not element.shown then
				local a, b = points[nodes[k]], points[nodes[k + 1]]
				local direction = (b - a).Unit
				a -= direction * mitre(points, nodes, k, radius)
				b += direction * mitre(points, nodes, k + 1, radius)
				local cframe, length = between(a, b)
				place(element, cframe, Vector3.new(length + TUBE_OVERLAP, pipe, pipe))
				element.version = path.version
			end
		else
			-- Growing: only its back end has a joint yet
			local a, tip = points[nodes[k]], pathAt(path, front)
			if (tip - a).Magnitude > 1e-4 then
				a -= (tip - a).Unit * mitre(points, nodes, k, radius)
			end
			local cframe, length = between(a, tip)
			place(element, cframe, Vector3.new(length + TUBE_OVERLAP, pipe, pipe))
			element.version = nil
		end
	end

	for k = sections + 1, #self.tube do
		hide(self.tube[k])
	end
end

function Fill:_drawCouplings(t: number, front: number)
	local dims = self.dims
	local path = self.path
	local building = t < self.b1 and t < self.r0

	for i, s in self.couplingAt do
		local element = self.couplings[i] or self:_couplingSection(i)

		if front >= s then
			local lockedAt = self.locked[i]
			if not lockedAt then
				lockedAt = t
				self.locked[i] = t
				if building then
					self:_sparkAt((pathAt(path, s)), COUPLING_SPARKS)
				end
			end

			local settled = t - lockedAt >= COUPLING_POP
			if not settled or element.version ~= path.version or not element.shown then
				local k = math.max(easeOutBack((t - lockedAt) / COUPLING_POP, 2.6), 0.05)
				local point, tangent = pathAt(path, s)
				local across = dims.coupling * k
				place(element, alongAxis(point, tangent), Vector3.new(dims.couplingLength, across, across))
				element.version = if settled then path.version else nil
			end
		else
			hide(element)
		end
	end

	for i = #self.couplingAt + 1, #self.couplings do
		hide(self.couplings[i])
	end
end

-- The nozzle rides the end of the pipe out, sits on it over the barrel, and
-- rides it home again
function Fill:_drawNozzle(t: number, front: number)
	local dims = self.dims
	if t < self.b0 or (t >= self.r0 and front <= 0) then
		hide(self.nozzle)
		hide(self.mouth)
		return
	end

	local top, axis = pathAt(self.path, front)
	local swell = (1 + DOCK_SWELL * bump(t - self.b1, DOCK_TIME)) * clamp01((t - self.b0) / 0.06)
	local length = dims.nozzleLength

	local body = dims.nozzle * swell
	place(self.nozzle, alongAxis(top + axis * (length * 0.5), axis), Vector3.new(length, body, body))

	local ring = dims.mouth * swell
	-- Standing a hair past the end of the nozzle, so its face is the only one
	-- there: flush, the two faces fought over every pixel of it
	local ringAt = top + axis * (length - dims.mouthThickness * 0.5 + MOUTH_PAST)
	place(self.mouth, alongAxis(ringAt, axis), Vector3.new(dims.mouthThickness, ring, ring))

	-- Docked: a burst, and the light flares
	if t >= self.b1 and t < self.r0 and not self.docked then
		self.docked = t
		self:_sparkAt(top + axis * length, DOCK_SPARKS)
	end
end

--[=[
	The surges, each a swelling travelling down the pipe.

	Made of a short row of balls along the pipe's own curve, in the pipe's own
	colour and material, swelling to the middle and tapering off to nothing at
	either end -- so it reads as the tube itself bulging, not a thing riding on
	it. A ball no wider than the pipe is inside it, and left hidden.
]=]
function Fill:_drawBulges(t: number, front: number)
	local path, dims = self.path, self.dims
	local length = path.length
	local pipe = dims.pipe
	local spacing = pipe * BULGE_SPACING
	local spread = pipe * BULGE_SPREAD
	local half = (BULGE_BALLS - 1) / 2
	local used = 0

	for i, launch in self.pulses do
		local arrival = self.arrivals[i]
		if t > launch and t < arrival and arrival <= self.p1 and used + BULGE_BALLS <= #self.bulges then
			local s = (t - launch) / self.travel * length
			local amount = (if i == 1 then 1 else PULSE_AMOUNT) * smoothstep(math.min(s, length - s) / BULGE_FADE)

			for k = -half, half do
				local x = k * spacing
				local at = s + x
				if at > 0 and at < front and at < length then
					local across = pipe * (1 + BULGE_PEAK * amount * math.exp(-(x / spread) ^ 2))
					if across > pipe * 1.02 then
						used += 1
						place(self.bulges[used], CFrame.new((pathAt(path, at))), Vector3.one * across)
					end
				end
			end
		end
	end

	for k = used + 1, #self.bulges do
		hide(self.bulges[k])
	end
end

-- Sparks fly and a light glows at the end of the pipe while it is being built;
-- the light flares as the nozzle docks, and dies down
function Fill:_drawWelding(t: number, front: number)
	local fx = self.fx
	local building = t >= self.b0 and t < self.b1 and t < self.r0

	if building then
		fx.part.CFrame = CFrame.new((pathAt(self.path, front)))
		fx.sparks.Rate = if self.near then SPARK_RATE else 0
		fx.light.Enabled = true
		fx.light.Brightness = 1 + 0.5 * rng:NextNumber()
		return
	end

	fx.sparks.Rate = 0
	local flare = if self.docked then 3 * (1 - clamp01((t - self.docked) / 0.25)) else 0
	if flare > 0.01 then
		fx.light.Enabled = true
		fx.light.Brightness = flare
	elseif fx.light.Enabled then
		fx.light.Enabled = false
	end
end

--[=[
	The oil falling from the nozzle's `mouth` to `landing`: its front falling
	from the moment the first slug gets there, its back falling after it once
	the pour stops, and a drop rounding off each end while it is in the air.
]=]
function Fill:_drawStream(t: number, mouth: Vector3, landing: Vector3, up: Vector3)
	local stream = self.stream
	if not stream then
		return
	end

	local drop = (mouth - landing):Dot(up)
	local started = t >= self.s1 and self.s1 < self.p1
	local head = if started then math.min(fallen(t - self.s1), drop) else 0
	local tail = if started and t >= self.p1 then fallen(t - self.p1) else 0

	if not started or drop <= 0.02 or tail >= drop then
		hide(stream)
		hide(self.streamHead)
		hide(self.streamTail)
		-- The last of it lands
		if started and tail >= drop and not self.lastPlop then
			self.lastPlop = true
			self:_splash(t, landing, up, 4, 0.8)
		end
		return
	end

	-- First reaching the barrel
	if head >= drop and not self.landedAt then
		self.landedAt = t
		self:_splash(t, landing, up, if self.mode == "zap" then 10 else 6, if self.mode == "zap" then 1.3 else 1)
		if self.mode == "zap" then
			self:_glintAt(landing + up * 0.2, GLINT_COUNT)
		end
	end

	-- A little life in it, a swell when a surge comes through, and thinning
	-- just before it is cut
	local width = self.dims.stream
		* (1 + 0.07 * math.sin(t * 31) + 0.05 * math.sin(t * 19 + 1.7) + 0.35 * self:_surge(t))
	if t < self.p1 and t > self.p1 - 0.08 then
		width *= 1 - 0.45 * (t - (self.p1 - 0.08)) / 0.08
	end

	local upper = mouth - up * tail
	local lower = mouth - up * head
	local cframe, length = between(upper, lower)
	if length > 0.01 then
		place(stream, cframe, Vector3.new(length, width, width))
	else
		hide(stream)
	end

	if head < drop then
		place(self.streamHead, CFrame.new(lower), Vector3.one * width * 1.15)
	else
		hide(self.streamHead)
	end
	if t >= self.p1 then
		place(self.streamTail, CFrame.new(upper), Vector3.one * width)
	else
		hide(self.streamTail)
	end

	-- Splashing for as long as it pours, and more with each surge
	if self.landedAt and t < self.p1 and self.near then
		self.dropBudget += self.dt * DROP_RATE
		while self.dropBudget >= 1 do
			self.dropBudget -= 1
			self:_spawnDrop(t, landing, up, 1)
		end
	end
	while self.arrived < #self.arrivals and t >= self.arrivals[self.arrived + 1] do
		self.arrived += 1
		if self.arrived > 1 and self.arrivals[self.arrived] <= self.p1 then
			self:_splash(t, landing, up, 3, 1.1)
		end
	end
end

-- The droplets in the air
function Fill:_drawDrops(t: number)
	local alive = 0
	for _, drop in self.drops do
		if drop.alive then
			local tau = t - drop.born
			local position = drop.from + drop.velocity * tau - Vector3.yAxis * (0.5 * DROP_GRAVITY * tau * tau)
			if tau >= DROP_LIFE or (tau > 0.06 and position.Y < drop.floor) then
				drop.alive = false
				hide(drop.element)
			else
				alive += 1
				place(drop.element, CFrame.new(position), Vector3.one * (drop.size * (1 - 0.55 * tau / DROP_LIFE)))
			end
		end
	end
	self.dropsAlive = alive
end

--[=[
	The barrel's top, `center` and `scale` being where the barrel is: the bung
	opening as the nozzle docks, the oil welling up in it once the pour stops,
	and the cap dropping on, spinning, and sealing -- sinking flush, so the
	barrel ends up as it began.
]=]
function Fill:_drawTop(t: number, center: CFrame?, scale: number)
	if not self.hole then
		return
	end
	if not center or self.topGone or t < self.b1 then
		hide(self.hole)
		hide(self.dome)
		hide(self.cap)
		hide(self.capGrip)
		return
	end

	-- On the top barrel of the stack held
	local dims = self.dims
	local up = center.UpVector
	local top = center.Position + up * (self.info.size.Y * 0.5 * scale + self:_stackHeight(scale))

	if t < self.c1 then
		local across = dims.hole * easeOutBack((t - self.b1) / HOLE_TIME)
		if across > 0.02 then
			place(self.hole, alongAxis(top + up * 0.012, up), Vector3.new(dims.holeThickness, across, across))
		else
			hide(self.hole)
		end
	else
		hide(self.hole)
	end

	if t >= self.p1 and t < self.c1 then
		local height = dims.dome * easeOutBack((t - self.p1) / DOME_TIME)
		if height > 0.01 then
			local across = dims.hole * 0.86
			place(self.dome, CFrame.fromMatrix(top, center.RightVector, up), Vector3.new(across, height * 2, across))
		else
			hide(self.dome)
		end
	else
		hide(self.dome)
	end

	if t >= self.c0 and t < self.c2 then
		local height, spin, squash
		if t < self.c1 then
			local u = (t - self.c0) / (self.c1 - self.c0)
			height = CAP_DROP * (1 - easeInQuad(u))
			spin = CAP_SPIN * u
			squash = 1
		else
			local u = (t - self.c1) / (self.c2 - self.c1)
			height = -dims.capThickness * easeInQuad(u)
			spin = CAP_SPIN
			squash = 1 - 0.35 * bump(t - self.c1, 0.1)

			if not self.sealed then
				self.sealed = true
				self:_glintAt(top + up * 0.25, GLINT_COUNT)
			end
		end

		local thickness = dims.capThickness * squash
		local across = dims.cap * (1 + (1 - squash) * 0.6)
		local frame = alongAxis(top + up * (height + thickness * 0.5), up) * CFrame.Angles(spin, 0, 0)
		place(self.cap, frame, Vector3.new(thickness, across, across))

		local grip = dims.capThickness * 0.7
		place(
			self.capGrip,
			frame * CFrame.new(thickness * 0.5 + grip * 0.5, 0, 0),
			Vector3.new(grip, across * 0.78, dims.capThickness * 0.55)
		)
	else
		hide(self.cap)
		hide(self.capGrip)
	end
end

--------------------------------------------------------------------------------
-- Each frame

function Fill:step(now: number): boolean
	local t = now - self.startedAt
	self.dt = math.min(now - self.lastStep, 0.1)
	self.lastStep = now

	if not (self.torso.Parent and self.root.Parent and self.character.Parent) then
		return false
	end
	if not self.finishedAt and t > self.duration + GIVE_UP_AFTER then
		self:finish(false)
	end

	-- Where the pipe ends: held still once the barrel heads overhead, so the
	-- pipe going home does not chase it up
	local mouth, pipeEnd, up
	if self.frozen then
		mouth, pipeEnd, up = self.frozen[1], self.frozen[2], self.frozen[3]
	else
		mouth, pipeEnd, up = self:_target()
		if self.liftAt and t >= self.liftAt then
			self.frozen = { mouth, pipeEnd, up }
		end
	end

	local camera = workspace.CurrentCamera
	self.near = camera ~= nil and (camera.CFrame.Position - mouth).Magnitude < DETAIL_RANGE

	-- The barrel in hand
	local center, scale = nil, 1
	if self.barrel then
		center, scale = self:_barrelFrame(t)
		if center and self.barrel then
			self:_placeBarrel(center, scale, t)
		end
		self:_applyFade()
	end

	if self.path then
		-- Laid again when the barrel moves or tips: the end stays square on it
		local moved = (pipeEnd - self.pathEnd).Magnitude > PATH_SLACK or up:Dot(self.pathUp) < PATH_TIP_SLACK
		if not self.frozen and moved then
			if (pipeEnd - self.shapeEnd).Magnitude > RESHAPE_AFTER then
				self.shape = chooseShape(self.outlet, pipeEnd, up, self:_body(), self.dims.pipe) or self.shape
				self.shapeEnd = pipeEnd
			end
			layPath(self.path, self.shape, self.outlet.start, pipeEnd, up)
			self.pathEnd = pipeEnd
			self.pathUp = up
			self:_layCouplings()
		end

		local front = self:_front(t)
		self:_drawOutlet(t)
		self:_drawTube(front)
		self:_drawCouplings(t, front)
		self:_drawNozzle(t, front)
		self:_drawBulges(t, front)
		self:_drawWelding(t, front)
		self:_soundHose(t)

		-- Where the stream lands: the barrel in hand as it is now, dips and
		-- all, or the top of the barrel overhead
		local landing
		if self.mode == "zap" then
			landing = mouth - up * ZAP_GAP
		elseif center then
			landing = center.Position + up * (self.info.size.Y * 0.5 * scale + self:_stackHeight(scale))
		end
		-- Gone once the cap starts down: on a quick fill the last of it would
		-- still be falling through it
		local lifted = self.liftAt ~= nil and t >= self.liftAt
		if landing and t < self.c0 and not lifted then
			self:_drawStream(t, mouth, landing, up)
		else
			hide(self.stream)
			hide(self.streamHead)
			hide(self.streamTail)
		end
		-- The pour heard from the moment the stream shows until it is cut, its
		-- last falling as it dies away (SoundFades); never, if it is cut first
		if landing and not lifted and t >= self.s1 and t < self.p1 then
			if self.swellPour then
				self.swellPour()
				self.swellPour = nil
			end
		elseif t >= math.min(self.s1, self.p1) then
			self:_stopPourSound()
		end
		self:_drawTop(t, center, scale)
		self:_drawDrops(t)
	end

	-- Done once it has been told how the fill went, the barrel is gone, the
	-- pipe and the valve are home and the last drop has landed -- and the
	-- view, if it is following, is back where the player looks
	if self.view and not self.view.done then
		return true
	end
	if not self.finishedAt or self.barrel then
		return true
	end
	if self.path and t < self.outletOut + SHRINK_TIME + 2 * OUTLET_STAGGER + 0.05 then
		return true
	end
	return self.dropsAlive > 0
end

--[=[
	The fill is over: `filled` says whether a barrel came of it, and
	`getStack` hands back the barrels stood over the player's head for it.
	Cuts the pour short if it is still going, and lifts the barrel overhead
	onto them -- or lets it go.
]=]
function Fill:finish(filled: boolean, getStack)
	if self.finishedAt then
		return
	end
	local t = os.clock() - self.startedAt
	self.finishedAt = t
	if getStack then
		self.getStack = getStack
	end

	if self.mode == "zap" then
		if not filled then
			self:_cutShort(t)
		end
		return
	end

	if t < self.p1 then
		self:_cutShort(t)
	end

	-- The cap has no time to land once the barrel is on its way
	if t < self.c1 then
		self.c0, self.c1, self.c2 = math.huge, math.huge, math.huge
		self.topGone = true
	end

	-- The arms let go of the hold: up overhead with the barrel, or down
	self:_stopHold()

	if self.barrel then
		if filled then
			self.liftAt = t
			shared("SoundController"):Play("BarrelPickup", self.torso, { gap = 0.1 })
			-- The pipe end held where it was, before the stack held changes
			self.frozen = { self:_target() }
			-- Only as many go up as are stood overhead: fewer when the tank was
			-- too low to fill them all, one popping on when it filled up enough
			-- meanwhile to fill another
			local given = math.max(1, tonumber(self.player:GetAttribute("BarrelCount")) or self.count)
			while #self.extras > given - 1 do
				local extra = table.remove(self.extras)
				if extra then
					extra:Destroy()
				end
			end
			while #self.extras < given - 1 do
				local extra = self:_newBarrel()
				self.poppedAt[extra] = t
				table.insert(self.extras, extra)
			end
		else
			self.vanishAt = t
		end
	end
end

function Fill:_stopPourSound()
	if self.stopPourSound then
		self.stopPourSound()
		self.stopPourSound = nil
	end
	self.swellPour = nil
end

function Fill:destroy()
	self:_stopPourSound()
	if self.hoseSound then
		self.hoseSound:Destroy()
		self.hoseSound = nil
	end
	self:_endView()
	self:_stopHold()
	self:_revealStack()
	self:_dropBarrels()
	self.folder:Destroy()
end

--------------------------------------------------------------------------------
-- The filling player's own view

--[=[
	What the filling player's view watches at `t` until the barrel goes
	overhead: the valve popping out, then the front of the pipe on its way to
	the barrel, then the top of the barrel poured into (the top one, for
	barrels held one on another) -- where it is held, from the torso as it
	stood when the view began, not where the gulps and the arms bob it to.
]=]
function Fill:_viewPoint(t: number): Vector3
	if self.path and self.outlet and t < self.b1 and not self.vanishAt then
		if t < self.b0 then
			return self.outlet.start
		end
		return (pathAt(self.path, self:_front(t)))
	end
	local hold = self.root.CFrame * self.view.torso * HOLD_OFFSET
	return hold.Position + hold.UpVector * (self:_stackHeight(1) + self.info.size.Y * 0.5 + VIEW_POUR_ABOVE)
end

--[=[
	How far up (or down) the view looks to see `point`, from where the camera
	stood when it began and facing the way the player was. Straight overhead
	or behind, LOOK_UP_MAX.
]=]
function Fill:_pitchTo(point: Vector3): number
	local view = self.view
	local toward = point - self.root.CFrame:PointToWorldSpace(view.eye)
	local ahead = toward:Dot(Vector3.new(-math.sin(view.startYaw), 0, -math.cos(view.startYaw)))
	local pitch = if ahead > 1e-3 then math.atan2(toward.Y, ahead) else LOOK_UP_MAX
	return math.clamp(pitch, -1.4, LOOK_UP_MAX)
end

-- When the view goes up after the barrel heaved overhead, and when it starts
-- back down to where the player was looking: nil while the fill is under way
function Fill:_viewTimes(): (number?, number?)
	if self.liftAt then
		return self.liftAt, self.liftAt + VIEW_UP + VIEW_HOLD
	end
	if self.vanishAt then
		return nil, self.vanishAt + VANISH_TIME
	end
	return nil, self.finishedAt
end

--[=[
	One step along a critically damped spring: `x` moving at `speed`, drawn
	toward `goal` at `frequency` (radians a second) over `dt` -- the exact
	solution, so no frame rate makes it overshoot.
]=]
local function springStep(x: number, speed: number, goal: number, frequency: number, dt: number): (number, number)
	local off = x - goal
	local decay = math.exp(-frequency * dt)
	local drive = speed + frequency * off
	return goal + (off + drive * dt) * decay, (speed - frequency * drive * dt) * decay
end

--[=[
	The filling player's own view this frame (after the camera scripts), in
	first person. Turned for them from where they were looking when it began,
	only ever up or down: onto the valve as it pops out of the tank, along the
	front of the pipe as it builds out to the barrel and onto the barrel as it
	pours (on the spring), then -- the barrel heaved overhead -- up after it,
	held, and back down to exactly where they were looking, at which the view
	is theirs again. Whatever the mouse did this frame is undone: it is turned
	for them, and nothing else moves it.
]=]
function Fill:stepView(now: number): boolean
	local view = self.view
	local camera = workspace.CurrentCamera
	if not view or view.done or not camera then
		return false
	end
	if
		isThirdPerson()
		or camera.CameraType == Enum.CameraType.Scriptable
		or not (self.root.Parent and self.torso.Parent)
	then
		self:_endView()
		return false
	end

	local t = now - self.startedAt
	local dt = if view.lastAt then math.min(now - view.lastAt, 0.1) else 0
	view.lastAt = now

	if not view.startPitch then
		view.startPitch, view.startYaw = camera.CFrame:ToOrientation()
		view.eye = self.root.CFrame:PointToObjectSpace(camera.CFrame.Position)
		view.torso = self.root.CFrame:ToObjectSpace(self.torso.CFrame)
	end
	local base = view.startPitch

	local upAt, backAt = self:_viewTimes()
	if backAt and t >= backAt then
		-- Back down to where they were looking, from wherever it had got to
		view.backFrom = view.backFrom or view.pitch
		local u = (t - backAt) / VIEW_BACK
		view.pitch = view.backFrom * (1 - smoothstep(u))
		view.speed = 0
		if u >= 1 then
			view.pitch = 0
			camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.fromOrientation(base, view.startYaw, 0)
			self:_endView()
			return false
		end
	elseif upAt and t >= upAt then
		-- Up after the barrel going overhead
		view.upFrom = view.upFrom or view.pitch
		local top = LOOK_UP_MAX - base
		view.pitch = view.upFrom + (top - view.upFrom) * smoothstep((t - upAt) / VIEW_UP)
		view.speed = 0
	else
		local goal = (self:_pitchTo(self:_viewPoint(t)) - base) * smoothstep(t / VIEW_IN)
		view.pitch, view.speed = springStep(view.pitch, view.speed, goal, VIEW_FREQUENCY, dt)
	end

	camera.CFrame = CFrame.new(camera.CFrame.Position)
		* CFrame.fromOrientation(math.clamp(base + view.pitch, -1.4, 1.4), view.startYaw, 0)
	return true
end

-- The view let go of. Cut short partway, it is put straight back where the
-- player was looking rather than left turned wherever it had got to.
function Fill:_endView()
	local view = self.view
	if not view or view.done then
		return
	end
	view.done = true
	local camera = workspace.CurrentCamera
	if not (camera and view.startPitch) or isThirdPerson() or camera.CameraType == Enum.CameraType.Scriptable then
		return
	end
	if math.abs(view.pitch) > 1e-3 then
		local pitch, yaw = camera.CFrame:ToOrientation()
		camera.CFrame = CFrame.new(camera.CFrame.Position)
			* CFrame.fromOrientation(math.clamp(pitch - view.pitch, -1.4, 1.4), yaw, 0)
	end
	view.pitch = 0
end

--------------------------------------------------------------------------------
-- Running them

local BIND_NAME = "BarrelFill"

local fills = {}
local bound = false

local function stepAll()
	local now = os.clock()
	table.clear(moveParts)
	table.clear(moveFrames)

	local ended = false
	for i = #fills, 1, -1 do
		local fill = fills[i]
		local ok, alive = pcall(fill.step, fill, now)
		if not ok then
			warn("[BarrelFill]", alive)
		end
		if not ok or not alive then
			ended = true
			table.remove(fills, i)
			pcall(fill.destroy, fill)
		end
	end

	-- Anything placed by a fill that has just gone went with it
	if ended then
		local kept = 0
		for i = 1, #moveParts do
			if moveParts[i].Parent then
				kept += 1
				moveParts[kept] = moveParts[i]
				moveFrames[kept] = moveFrames[i]
			end
		end
		for i = #moveParts, kept + 1, -1 do
			moveParts[i] = nil
			moveFrames[i] = nil
		end
	end

	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end

	if #fills == 0 and bound then
		bound = false
		RunService:UnbindFromRenderStep(BIND_NAME)
	end
end

-- The filling player's view, after the camera scripts
local VIEW_BIND_NAME = "BarrelFillView"
local viewBound = false

local function viewAll()
	local now = os.clock()
	local playing = false
	for _, fill in fills do
		if fill.view and not fill.view.done then
			local ok, more = pcall(fill.stepView, fill, now)
			if not ok then
				warn("[BarrelFill]", more)
				pcall(fill._endView, fill)
			elseif more then
				playing = true
			end
		end
	end
	if not playing and viewBound then
		viewBound = false
		RunService:UnbindFromRenderStep(VIEW_BIND_NAME)
	end
end

local function run(fill)
	table.insert(fills, fill)
	if fill.view and not viewBound then
		viewBound = true
		RunService:BindToRenderStep(VIEW_BIND_NAME, Enum.RenderPriority.Camera.Value + 3, Profiler.wrap("Barrel.Fill view", viewAll))
	end
	if not bound then
		bound = true
		-- After the camera, which turns the character in shift lock, so the
		-- barrel is held where the hands are this frame rather than the last
		RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Character.Value + 1, Profiler.wrap("Barrel.Fill step", stepAll))
	end
end

-- Handed back when there is nothing to play: no character to play it on
local NOTHING = {
	finish = function() end,
}

--[=[
	Starts the fill for `player`, at the tank `tank` (the model on show; nil
	for no pipe, only the barrel), timed to `duration` seconds, with copies of
	`template` for the barrel -- `count` of them held one on another, for a
	player handed more than one (the strong man). Returns the fill: call
	`fill:finish(filled, getStack)` once it is over, `filled` being whether the
	player got a barrel and `getStack` a function giving back the barrels stood
	over their head.
]=]
function BarrelFill.start(player: Player, tank: Instance?, duration: number, template: Model, count: number?)
	local mode = if duration < EXPRESS_BELOW then "zap" else "fill"
	local fill = Fill.new(player, mode, tank, duration, template, nil, count)
	if not fill then
		return NOTHING
	end
	run(fill)
	return fill
end

--[=[
	The pipe zapping out to the barrel already over `player`'s head and back,
	for a fill that was over before it could be seen to start.
]=]
function BarrelFill.zap(player: Player, tank: Instance?, getStack, template: Model)
	if not tank then
		return
	end
	local fill = Fill.new(player, "zap", tank, 0, template, getStack)
	if not fill then
		return
	end
	fill.finishedAt = 0
	run(fill)
end

return BarrelFill
