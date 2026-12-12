--!nonstrict

--[=[
	A camera's way through a cutscene: the parts P1, P2, ... PN in a folder,
	gone through in turn. First the way as the parts lay it out:

	  - Where it goes: a centripetal Catmull-Rom spline through every part,
	    which never loops, kinks or overshoots, however they are spaced.
	  - Which way it looks: each of its Orientation's angles -- pitch, yaw and
	    roll -- going from one part's to the next one's in step with how far
	    along the way between them it has come: halfway there, halfway round.
	    P1 at (0, 0, 0) and P2 at (0, 0, 46) ten studs on, it is at (0, 0, 23)
	    five studs along. Each the short way round (170 to -170 is 20 degrees,
	    not 340).

	    A part that looks just the way the part before it does only steers the
	    way: the turn runs on through it, spread over the whole way from the
	    last part that looked somewhere new to the next one -- rather than
	    nothing all the way there and all of it after. Every part that looks
	    somewhere new, the last part, and any it holds at, it is on exactly as
	    it reaches it.
	  - How fast: each part's Speed attribute, in studs a second, is how fast it
	    goes from that part on to the next, measured along the curve -- an even
	    pace however the parts are spaced. Never turning faster than
	    MAX_TURN_SPEED, though: a leg that would is flown slower. It slows down
	    to a slower leg before it gets there, and speeds up out of one after,
	    so a leg is flown at its own pace the whole way; it starts from rest at
	    P1 and comes to rest at PN.

	Then all of it smoothed over time, looking ahead and behind as far as it
	takes: which way it looks, and its field of view, over SMOOTH_TURN either
	way -- every turn eased in before it and out after, and turns one after
	another run together -- and where it is, more lightly, over SMOOTH_MOVE,
	softening every change of pace and every bend at a part. So it passes near
	each part rather than exactly through it, and a sharp turn is rounded off:
	smooth before exact.

	And, on any part that has them:
	  - Hold: seconds to stop there, easing in and moving off again smoothly.
	  - FOV: the field of view there, in degrees, eased from part to part.
	    Without one, the camera's own.

	The parts are ordered by their numbers alone (P2 before P10), and any can
	be missing. A model counts too, where its pivot is. The last part's Speed
	is never used: there is nowhere further to go.
]=]

local RunService = game:GetService("RunService")

local CutscenePath = {}
CutscenePath.__index = CutscenePath

-- How fast it goes on from a part that has no Speed, studs a second
local DEFAULT_SPEED = 20

-- The fastest it ever turns, radians a second
local MAX_TURN_SPEED = math.rad(30)

-- How far a turn counts as going, on a leg that turns more than it moves:
-- studs a radian
local PAN_RADIUS = 12

-- Looking further round than this from the part before, a part looks
-- somewhere new
local SAME_WAY = math.rad(0.1)

-- The shortest a leg takes, in seconds, however little there is to it --
-- unless there is nothing to it at all: a part on top of the one before it,
-- looking the same way, takes no time
local MIN_LEG_TIME = 0.25

-- How long a cutscene of a single part looks from it, in seconds
local SINGLE_HOLD = 2.5

-- How far either way in time the smoothing reaches, in seconds (the spread of
-- a Gaussian): which way the camera looks over SMOOTH_TURN, where it is over
-- SMOOTH_MOVE -- light, so it never strays far from the way laid out
local SMOOTH_TURN = 0.6
local SMOOTH_MOVE = 0.15

-- How many times a second the smoothed way is worked out, ahead of time
local SAMPLE_RATE = 30

-- Centripetal: the curve's knots spaced by the square root of how far apart
-- the parts are, which is what keeps it from looping or overshooting
local ALPHA = 0.5

-- Points along each leg its length is measured at
local SAMPLES = 64

local EPSILON = 1e-4

local function smootherstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * x * (x * (x * 6 - 15) + 10)
end

-- How far round it is from rotation `a` to rotation `b`, the shorter way, in
-- radians
local function turnBetween(a: CFrame, b: CFrame): number
	local _, angle = (b * a:Inverse()):ToAxisAngle()
	if angle > math.pi then
		angle = 2 * math.pi - angle
	end
	return angle
end

-- `angle` brought round into -pi..pi: the short way there
local function shortWay(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

--[=[
	One leg's curve, from `p1` to `p2`, shaped by the parts either side of it
	(`p0`, `p3`): centripetal Catmull-Rom, as a function of how far along it
	is, 0 to 1. Parts on top of each other are kept from dividing by nothing.
]=]
local function legCurve(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3): (number) -> Vector3
	local t1 = math.max((p1 - p0).Magnitude ^ ALPHA, EPSILON)
	local t2 = t1 + math.max((p2 - p1).Magnitude ^ ALPHA, EPSILON)
	local t3 = t2 + math.max((p3 - p2).Magnitude ^ ALPHA, EPSILON)
	return function(u: number): Vector3
		local t = t1 + (t2 - t1) * u
		local a1 = p0 * ((t1 - t) / t1) + p1 * (t / t1)
		local a2 = p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
		local a3 = p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))
		local b1 = a1 * ((t2 - t) / t2) + a2 * (t / t2)
		local b2 = a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))
		return b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1))
	end
end

--[=[
	How far through a leg the camera is (0 to 1) `x` of the way through the
	leg's time, coming into it at `enter` times the leg's own pace and going
	out of it at `leave` times: a cubic, so the pace runs on smoothly from one
	leg into the next. Neither ever more than the leg's own pace, which keeps
	it going forward the whole way.
]=]
local function progress(x: number, enter: number, leave: number): number
	local x2 = x * x
	local x3 = x2 * x
	return 3 * x2 - 2 * x3 + enter * (x3 - 2 * x2 + x) + leave * (x3 - x2)
end

-- How far along its leg's curve (0 to 1) the point `distance` studs along it
-- is, from the lengths measured along it
local function alongCurve(leg, distance: number): number
	if distance <= 0 then
		return 0
	end
	if distance >= leg.length then
		return 1
	end
	local lengths = leg.lengths
	local low, high = 1, SAMPLES + 1
	while high - low > 1 do
		local middle = (low + high) // 2
		if lengths[middle] <= distance then
			low = middle
		else
			high = middle
		end
	end
	local gap = lengths[high] - lengths[low]
	local within = if gap > 0 then (distance - lengths[low]) / gap else 0
	return (low - 1 + within) / SAMPLES
end

local function degrees(v: Vector3): string
	return string.format("(%.1f, %.1f, %.1f)", math.deg(v.X), math.deg(v.Y), math.deg(v.Z))
end

-- A Gaussian `width` samples either way: its weights, `reach` samples either
-- way, and what they add up to
local function gaussian(width: number): ({ number }, number, number)
	local reach = math.max(math.ceil(3 * width), 1)
	local weights, total = table.create(2 * reach + 1), 0
	for k = -reach, reach do
		local weight = math.exp(-0.5 * (k / width) ^ 2)
		weights[k + reach + 1] = weight
		total += weight
	end
	return weights, reach, total
end

--[=[
	`values` (numbers or Vector3s, SAMPLE_RATE a second) smoothed by a Gaussian
	`spread` seconds either way, the samples past either end held as the end
	is. Never reaching back past sample `start`, where the way sets off: the
	nearer to it, the narrower the smoothing, and none at all on it or before
	-- so nothing of the way ahead shows before it sets off.
]=]
local function smoothed(values: { any }, spread: number, start: number): { any }
	local full = spread * SAMPLE_RATE
	local fullWeights, fullReach, fullTotal = gaussian(full)

	local count = #values
	local out = table.create(count)
	for i = 1, count do
		local width = math.min(full, (i - start) / 3)
		if width < 0.2 then
			out[i] = values[i]
			continue
		end
		local weights, reach, total = fullWeights, fullReach, fullTotal
		if width < full then
			weights, reach, total = gaussian(width)
		end
		local sum = values[i] * 0
		for k = -reach, reach do
			sum += values[math.clamp(i + k, 1, count)] * weights[k + reach + 1]
		end
		out[i] = sum / total
	end
	return out
end

-- Between samples `values`, `x` samples in from the first: Catmull-Rom, smooth
-- between them and on each one exactly
local function interpolate(values: { any }, x: number): any
	local count = #values
	local i = math.floor(x)
	local f = x - i
	local p0 = values[math.clamp(i, 1, count)]
	local p1 = values[math.clamp(i + 1, 1, count)]
	local p2 = values[math.clamp(i + 2, 1, count)]
	local p3 = values[math.clamp(i + 3, 1, count)]
	return (p1 * 2 + (p2 - p0) * f + (p0 * 2 - p1 * 5 + p2 * 4 - p3) * (f * f) + (p3 - p0 + (p1 - p2) * 3) * (f * f * f))
		* 0.5
end

--[=[
	The way as the parts lay it out, `t` seconds in, before it is smoothed:
	the camera's CFrame, and its field of view as `a + b * fov` -- fov the
	camera's own, for parts that set none.
]=]
local function rawAt(way, t: number): (CFrame, number, number)
	local knots = way.knots
	if t <= 0 then
		local first = knots[1]
		return first.cframe, first.fov or 0, if first.fov then 0 else 1
	end
	if t >= way.duration then
		local last = knots[#knots]
		return last.cframe, last.fov or 0, if last.fov then 0 else 1
	end

	-- Looked for on from the last sample, as time only runs on
	local timeline = way.timeline
	local cursor = way.cursor
	if timeline[cursor].from > t then
		cursor = 1
	end
	while timeline[cursor].to < t and cursor < #timeline do
		cursor += 1
	end
	way.cursor = cursor
	local entry = timeline[cursor]

	local knot = entry.knot
	if knot then
		return knot.cframe, knot.fov or 0, if knot.fov then 0 else 1
	end

	-- How far along the leg it has come, 0 to 1: as far along the curve, and
	-- as far through its share of the turn
	local leg = entry.leg
	local from, to = leg.from, leg.to
	local through = progress((t - entry.from) / (entry.to - entry.from), leg.enter, leg.leave)
	local position = if leg.length > EPSILON
		then leg.curve(alongCurve(leg, through * leg.length))
		else from.position
	local angles = leg.turnFrom + leg.turn * (leg.turnAt + leg.turnShare * through)
	local blend = smootherstep(through)
	local fromA, toA = from.fov or 0, to.fov or 0
	local fromB, toB = if from.fov then 0 else 1, if to.fov then 0 else 1
	return CFrame.new(position) * CFrame.fromOrientation(angles.X, angles.Y, angles.Z),
		fromA + (toA - fromA) * blend,
		fromB + (toB - fromB) * blend
end

--[=[
	The way through `folder`'s parts named P1, P2, ..., or nil if it has none.
	Everything about it worked out here, once: each sample is only a lookup.
]=]
function CutscenePath.fromFolder(folder: Instance)
	local found = {}
	for _, child in folder:GetChildren() do
		local index = tonumber(string.match(child.Name, "^P(%d+)$"))
		if index and child:IsA("PVInstance") then
			table.insert(found, { index = index, instance = child })
		end
	end
	if #found == 0 then
		return nil
	end
	table.sort(found, function(a, b)
		return a.index < b.index
	end)

	-- Each part: where the camera is there, how fast it goes on from it, and
	-- whatever else it asks for
	local count = #found
	local knots = table.create(count)
	local unpaced = {}
	for i, entry in found do
		local instance = entry.instance
		local cframe = if instance:IsA("BasePart") then instance.CFrame else (instance :: any):GetPivot()
		local speed = instance:GetAttribute("Speed")
		if type(speed) ~= "number" or speed <= 0 then
			if i < count then
				table.insert(unpaced, instance.Name)
			end
			speed = DEFAULT_SPEED
		end
		local hold = instance:GetAttribute("Hold")
		local fov = instance:GetAttribute("FOV")
		knots[i] = {
			index = i,
			instance = instance,
			cframe = cframe,
			position = cframe.Position,
			rotation = cframe.Rotation,
			-- Its Orientation, in radians: pitch, yaw, roll
			orientation = Vector3.new(cframe:ToOrientation()),
			speed = speed,
			hold = if type(hold) == "number" and hold > 0 then hold else 0,
			fov = if type(fov) == "number" and fov >= 1 and fov <= 120 then fov else nil,
		}
	end
	if #unpaced > 0 then
		warn(
			`[Cutscene] no Speed on {table.concat(unpaced, ", ")} -- going on from there at {DEFAULT_SPEED} studs a second`
		)
	end

	-- The parts the turning runs between: the first and the last, any it holds
	-- at, and any that looks somewhere new
	for k, knot in knots do
		local before = knots[k - 1]
		knot.turns = k == 1
			or k == count
			or knot.hold > 0
			or turnBetween(before.rotation, knot.rotation) > SAME_WAY
	end

	-- Each leg's curve -- the ends running straight on past the first and last
	-- parts -- and how long it is
	local legs = table.create(math.max(count - 1, 0))
	for i = 1, count - 1 do
		local from, to = knots[i], knots[i + 1]
		local p1, p2 = from.position, to.position
		local p0 = if knots[i - 1] then knots[i - 1].position else p1 + (p1 - p2)
		local p3 = if knots[i + 2] then knots[i + 2].position else p2 + (p2 - p1)
		local curve = legCurve(p0, p1, p2, p3)

		local lengths = table.create(SAMPLES + 1)
		lengths[1] = 0
		local last = p1
		for j = 1, SAMPLES do
			local point = curve(j / SAMPLES)
			lengths[j + 1] = lengths[j] + (point - last).Magnitude
			last = point
		end
		legs[i] = {
			index = i,
			from = from,
			to = to,
			curve = curve,
			lengths = lengths,
			length = lengths[SAMPLES + 1],
		}
	end

	--[=[
		Each turn, from one part that turns to the next, shared out among the
		legs between them by how long each is -- or evenly, where none of them
		goes anywhere and it can only turn on the spot. Each leg notes the
		turn it is part of, how far into it it starts, how much of it it does,
		and so how far round that is.
	]=]
	local first = 1
	while first < count do
		local last = first + 1
		while not knots[last].turns do
			last += 1
		end
		local from, to = knots[first], knots[last]
		local delta = to.orientation - from.orientation
		local turn = Vector3.new(shortWay(delta.X), shortWay(delta.Y), shortWay(delta.Z))
		local angle = turnBetween(from.rotation, to.rotation)

		local length = 0
		for i = first, last - 1 do
			length += legs[i].length
		end
		local total = if length > EPSILON then length else last - first
		local done = 0
		for i = first, last - 1 do
			local leg = legs[i]
			local share = if length > EPSILON then leg.length else 1
			leg.turnFrom = from.orientation
			leg.turn = turn
			leg.turnAt = done / total
			leg.turnShare = share / total
			leg.angle = angle * share / total
			done += share
		end
		first = last
	end

	-- How long each leg takes: at its Speed, but never turning faster than
	-- MAX_TURN_SPEED. A leg with nothing to it takes no time at all.
	for _, leg in legs do
		local travel = math.max(leg.length, leg.angle * PAN_RADIUS)
		local least = if travel > EPSILON then MIN_LEG_TIME else 0
		leg.duration = math.max(travel / leg.from.speed, leg.angle / MAX_TURN_SPEED, least)
		leg.pace = if leg.duration > 0 then travel / leg.duration else 0
	end

	--[=[
		How fast it goes from one leg into the next: no faster than the slower
		of the two, so it has slowed down by the time it reaches a slower leg
		and only speeds up once it is out of one; from rest at the first and
		last parts, and wherever it holds. Legs with nothing to them are gone
		straight past.
	]=]
	local moving = {}
	for _, leg in legs do
		if leg.duration > 0 then
			table.insert(moving, leg)
		end
	end
	local function between(a, b): number
		for k = a.index + 1, b.index do
			if knots[k].hold > 0 then
				return 0
			end
		end
		return math.min(a.pace, b.pace)
	end
	for j, leg in moving do
		local before, after = moving[j - 1], moving[j + 1]
		leg.enter = if before then between(before, leg) / leg.pace else 0
		leg.leave = if after then between(leg, after) / leg.pace else 0
	end


	-- All of it in order: a stop wherever a part holds, each leg after it. Each
	-- part notes when it gets there, `at` seconds in.
	local timeline = {}
	local clock = 0
	for k, knot in knots do
		knot.at = clock
		local hold = if count == 1 then math.max(knot.hold, SINGLE_HOLD) else knot.hold
		if hold > 0 then
			table.insert(timeline, { from = clock, to = clock + hold, knot = knot })
			clock += hold
		end
		local leg = legs[k]
		if leg and leg.duration > 0 then
			table.insert(timeline, { from = clock, to = clock + leg.duration, leg = leg })
			clock += leg.duration
		end
	end

	--[=[
		The way as laid out, sampled SAMPLE_RATE times a second -- held on the
		first part before it starts and on the last after it ends, as far as
		the smoothing reaches -- and smoothed: where it is by SMOOTH_MOVE, which
		way it looks (its front and its top) and its field of view by
		SMOOTH_TURN.
	]=]
	local way = { knots = knots, timeline = timeline, duration = clock, cursor = 1 }
	local pad = 3 * math.max(SMOOTH_MOVE, SMOOTH_TURN)
	local samples = math.ceil((clock + 2 * pad) * SAMPLE_RATE) + 1
	local positions = table.create(samples)
	local looks = table.create(samples)
	local ups = table.create(samples)
	local fovA = table.create(samples)
	local fovB = table.create(samples)
	for j = 1, samples do
		local cframe, a, b = rawAt(way, math.clamp(-pad + (j - 1) / SAMPLE_RATE, 0, clock))
		positions[j] = cframe.Position
		looks[j] = cframe.LookVector
		ups[j] = cframe.UpVector
		fovA[j] = a
		fovB[j] = b
	end
	-- The sample it sets off on
	local start = math.floor(pad * SAMPLE_RATE + 0.5) + 1

	return setmetatable({
		-- Every part gone through, in order: its instance, its CFrame, its
		-- position among the rest, and when it gets there (`at`)
		knots = knots,
		-- When it reaches the last part, in seconds; and when it has as good as
		-- come to rest there, smoothed
		arrives = clock,
		duration = clock + 2 * SMOOTH_TURN,
		-- How far before the start the samples begin, in seconds
		_pad = pad,
		_positions = smoothed(positions, SMOOTH_MOVE, start),
		_looks = smoothed(looks, SMOOTH_TURN, start),
		_ups = smoothed(ups, SMOOTH_TURN, start),
		_fovA = smoothed(fovA, SMOOTH_TURN, start),
		_fovB = smoothed(fovB, SMOOTH_TURN, start),
	}, CutscenePath)
end

--[=[
	The camera `t` seconds in, smoothed: its CFrame, and its field of view --
	`fov` wherever the parts give none. Up to the start it is exactly on the
	first part, not moved at all; after the end at rest by the last.
]=]
function CutscenePath:sample(t: number, fov: number): (CFrame, number)
	if t <= 0 then
		local first = self.knots[1]
		return first.cframe, first.fov or fov
	end
	local x = (t + self._pad) * SAMPLE_RATE
	local position = interpolate(self._positions, x)
	local look = interpolate(self._looks, x)
	if look.Magnitude < EPSILON then
		look = self.knots[1].cframe.LookVector
	end
	return CFrame.lookAt(position, position + look.Unit, interpolate(self._ups, x)),
		interpolate(self._fovA, x) + interpolate(self._fovB, x) * fov
end

-- When it gets to the part named `name` (P6, ...), seconds in; nil if it has
-- no such part
function CutscenePath:reaches(name: string): number?
	for _, knot in self.knots do
		if knot.instance.Name == name then
			return knot.at
		end
	end
	return nil
end

return CutscenePath
