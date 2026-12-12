--!nonstrict

--[=[
	A petrol pocket's pipe going up and coming down, before the eyes, fast.

	Hooked up (build):

	  Land     the connector drops onto the hose
	  Build    the pipe shoots out of it to the pocket in one quickening run:
	           each length grows out of the last joint, and each bend appears as
	           the pipe reaches it and is shoved onto the end of it
	  Slam     the drop drives into the pocket, a touch past, and back
	  Blup     the petrol takes: the whole pipe, bends and all, swells in one
	           gulp and springs back -- all but the connector on the hose,
	           which stays as it is -- and the hose's rate label comes on

	Taken off (unbuild):

	  Yank     the rate label goes, and the drop snaps back up out of the
	           pocket, and hangs a beat
	  Reel     the whole pipe whips back into the hose like a tape measure,
	           quickening: each bend rides the end of it a moment as it goes by,
	           and is swallowed
	  Lift     the connector lifts straight up off the hose, and
	           is gone

	Scale only, no effects -- and only the straight lengths are ever stretched:
	the connectors and bends are made to fit the pipe as they are, so they are
	only ever shown, hidden and moved, except in the blup. There the
	pipe swells as one tube: each bend evenly about its own corner -- where
	the lengths either side of it would meet -- which slides its openings along
	those lengths' lines and widens them exactly as much as the lengths
	thicken, and each length is trimmed back to meet them. Every joint stays
	flush, and everything is put back exactly as it was made.

	MiningController lays the pipe in full and hands over its pieces in the
	order the pipe runs (steps, below). The build starts from them exactly as
	laid and leaves each exactly so; a pipe taken down part way through simply
	stops. Taking it down plays on a copy, so the real pipe goes the moment it
	always did and nothing waiting on it waits any longer.

	Hidden pieces are hidden by their own Transparency rather than this
	client's local one: the pipe's Highlight draws on top of everything, and
	Roblox only leaves out of it parts that are see-through in their own right.
]=]

local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")

local pipeAnimation = {}

--------------------------------------------------------------------------------
-- Going up

--[=[
	The build: the pipe's front travels from the hose to the pocket in
	BUILD_TIME however long the pipe is, quickening as it goes (BUILD_EASE) so
	it arrives at its fastest. It leaves the hose LEAD after the connector
	starts dropping on.

	Timed to its sound: MOVE_SOUND, SOUND_AHEAD before the build's first frame
	and straight into its rush (its quiet lead-in cut off as uploaded), through
	it by the time the pipe arrives -- LEAD and BUILD_TIME together -- to slam
	into the pocket to CONNECT_SOUND, after it. Both heard from the pocket's
	end, where whoever connected it stands, and fetched ahead so the first
	pipe is heard as quickly as any.
]=]
local BUILD_TIME = 0.33
local BUILD_EASE = 1.25
local LEAD = 0.07
local MOVE_SOUND = "PipeMoving"
-- A little louder than the catalog plays it
local MOVE_VOLUME = 1.4
local SOUND_AHEAD = 0.22
local CONNECT_SOUND = "PipeConnect"
-- Started this long before the pipe arrives, by ear
local CONNECT_AHEAD = 0.27

task.spawn(function()
	local SoundCatalog = shared("SoundCatalog")
	local ids = {}
	for _, key in { MOVE_SOUND, CONNECT_SOUND } do
		local entry = SoundCatalog[key]
		for _, variant in if entry then entry.Variants else {} do
			table.insert(ids, variant.Id)
		end
	end
	shared("preloadAudio")(ids)
end)

-- The connector on the hose dropping on from DROP studs above, over DROP_TIME
local DROP = 1.2
local DROP_TIME = 0.1

-- A bend shoved on from SEAT studs back up the pipe arriving at it, over SEAT_TIME
local SEAT = 0.6
local SEAT_TIME = 0.07

-- How hard both of those land: how far past their seat they go before settling
local LAND_OVERSHOOT = 1.2

-- The slam: the last length driving SLAM_PAST studs past the pocket and back,
-- over SLAM_TIME
local SLAM_PAST = 0.7
local SLAM_TIME = 0.12

--[=[
	The blup: the whole pipe at once swelling to BLUP bigger and springing
	back, dipping a touch under on the way, over BLUP_TIME. Starts halfway
	through the slam.
]=]
local BLUP = 0.2
local BLUP_TIME = 0.24

-- The blup's shape over its time: up fast, a little under on the way back,
-- settled -- scaled so its top is exactly 1
local function blupShape(u: number): number
	return math.sin(2 * math.pi * u) * (1 - u) * (1 - u)
end
local BLUP_PEAK = (function()
	local peak = 0
	for i = 1, 200 do
		peak = math.max(peak, blupShape(i / 200))
	end
	return peak
end)()

--------------------------------------------------------------------------------
-- Coming down

-- The yank: the drop snapping YANK studs back out of the pocket over
-- YANK_TIME, and hanging TENSION. Lengths only ever shorten along their run
-- coming down -- never thinner.
local YANK = 0.8
local YANK_TIME = 0.06
local TENSION = 0.04

--[=[
	The reel: the rest of the pipe back into the hose at REEL_SPEED studs a
	second, within REEL_MIN and REEL_MAX in all, quickening hard (REEL_EASE) --
	a tape measure let go. A bend rides the end in SWALLOW studs before it is
	gone.
]=]
local REEL_SPEED = 300
local REEL_MIN = 0.18
local REEL_MAX = 0.42
local REEL_EASE = 2
local SWALLOW = 0.6

-- Held as it stands this long before it starts coming down, so its sound
-- (PipeDisconnect, played as the server agrees: MiningController) is ahead of
-- it
local UNBUILD_SOUND_AHEAD = 0.18

-- The connector lifting LIFT_OFF studs straight up off the hose, quickening,
-- over LIFT_OFF_TIME
local LIFT_OFF_TIME = 0.12
local LIFT_OFF = 1.2

-- What a piece is marked with while it is copied, so its copy can be found
local STEP_ATTRIBUTE = "PipeAnimationStep"

--------------------------------------------------------------------------------
-- Pieces

-- Nothing is ever made thinner than this along its run, in studs
local MIN_LENGTH = 0.01

local function clamp01(x: number): number
	if x < 0 then
		return 0
	elseif x > 1 then
		return 1
	end
	return x
end

local function easeOutCubic(x: number): number
	local u = 1 - clamp01(x)
	return 1 - u * u * u
end

-- Overshoots by about a twentieth and settles: a fitting knocked home
local function easeOutBack(x: number): number
	local u = clamp01(x) - 1
	return 1 + (LAND_OVERSHOOT + 1) * u * u * u + LAND_OVERSHOOT * u * u
end

-- A swell up and back down again over `x` from 0 to 1
local function bump(x: number): number
	if x <= 0 or x >= 1 then
		return 0
	end
	return math.sin(math.pi * x)
end

-- What of a piece shows: its parts, and anything drawn on them
local function looksOf(instance: Instance): { Instance }
	local looks: { Instance } = {}
	local function take(item: Instance)
		if item:IsA("BasePart") or item:IsA("Decal") or item:IsA("Texture") then
			table.insert(looks, item)
		end
	end
	take(instance)
	for _, descendant in instance:GetDescendants() do
		take(descendant)
	end
	return looks
end

-- Shows (or hides) every look in `piece`, as it was laid
local function show(piece, shown: boolean)
	if piece.shown == shown then
		return
	end
	piece.shown = shown
	for look, transparency in piece.transparency do
		if look.Parent then
			look.Transparency = if shown then transparency else 1
		end
	end
end

--[=[
	A straight length, ready to be grown or shrunk: which of its own axes it
	runs along (the one closest to `from` -> `to`), how long it is, and the end
	it grows out of and shrinks back into -- worked off where it actually
	stands, so a length nudged off its line to meet a bend is grown from
	exactly where it is.
]=]
local function prepareRun(step)
	local part = step.run
	local toward = step.to - step.from
	if toward.Magnitude < 1e-3 then
		return nil
	end
	local frame, size = part.CFrame, part.Size
	local inPart = frame:VectorToObjectSpace(toward.Unit)
	local x, y, z = math.abs(inPart.X), math.abs(inPart.Y), math.abs(inPart.Z)

	local axis, length, index
	if x >= y and x >= z then
		axis, length, index = Vector3.xAxis * math.sign(inPart.X), size.X, 1
	elseif y >= z then
		axis, length, index = Vector3.yAxis * math.sign(inPart.Y), size.Y, 2
	else
		axis, length, index = Vector3.zAxis * math.sign(inPart.Z), size.Z, 3
	end

	local along = frame:VectorToWorldSpace(axis)
	return {
		part = part,
		frame = frame,
		size = size,
		index = index,
		length = length,
		along = along,
		back = frame.Position - along * (length * 0.5),
		transparency = { [part] = part.Transparency },
		shown = true,
	}
end

--[=[
	Lays `run` grown `share` of its length out of its back end, `thick` times as
	thick as it was laid, with `trimBack` and `trimFront` studs taken off its two
	ends (where the bends either side have grown into it).
]=]
local function layRun(run, share: number, thick: number, trimBack: number?, trimFront: number?)
	local part = run.part
	local back = trimBack or 0
	local length = math.max(run.length * share - back - (trimFront or 0), MIN_LENGTH)
	local size = run.size
	if run.index == 1 then
		size = Vector3.new(length, size.Y * thick, size.Z * thick)
	elseif run.index == 2 then
		size = Vector3.new(size.X * thick, length, size.Z * thick)
	else
		size = Vector3.new(size.X * thick, size.Y * thick, length)
	end
	part.Size = size
	part.CFrame = run.frame.Rotation + (run.back + run.along * (back + length * 0.5))
end

--[=[
	A joint -- a bend, or the connector on the hose -- ready to be shown, hidden
	or moved: where it was laid, the way it comes in from (`from`, the offset
	it is shoved on from, which is also the way it is swallowed going back),
	and the billboards of the connector on the hose.
]=]
local function prepareJoint(step)
	local instance = step.joint
	local transparency = {}
	for _, look in looksOf(instance) do
		transparency[look] = look.Transparency
	end

	local from
	if step.landing then
		from = Vector3.yAxis * DROP
	elseif step.along and step.along.Magnitude > 1e-3 then
		from = -step.along.Unit * SEAT
	else
		from = Vector3.zero
	end

	local billboards = {}
	if step.landing then
		for _, descendant in instance:GetDescendants() do
			if descendant:IsA("BillboardGui") then
				billboards[descendant] = descendant.Enabled
			end
		end
	end

	local isModel = instance:IsA("Model")
	return {
		instance = instance,
		home = if isModel then instance:GetPivot() else (instance :: BasePart).CFrame,
		-- Its size as it was made, for the blup to swell it from
		scale = if isModel then instance:GetScale() else nil,
		size = if isModel then nil else (instance :: BasePart).Size,
		grown = 1,
		from = from,
		time = if step.landing then DROP_TIME else SEAT_TIME,
		landing = step.landing == true,
		transparency = transparency,
		billboards = billboards,
		shown = true,
	}
end

--[=[
	Stands `joint` where it was laid, moved by `move` (in the world's frame) --
	and `grow` times the size it was made (1 when not given), swollen evenly
	about the point `corner`, which stays where it is.
]=]
local function placeJoint(joint, move: CFrame, grow: number?, corner: Vector3?)
	local instance = joint.instance
	local k = grow or 1
	local resize = math.abs(k - joint.grown) > 1e-4
	if resize then
		joint.grown = k
	end

	-- Every point of it moved out from the corner as it swells: its pivot too
	local home = joint.home
	local frame = home
	if corner and k ~= 1 then
		frame = CFrame.new(corner + (home.Position - corner) * k) * home.Rotation
	end

	if instance:IsA("Model") then
		if resize then
			instance:ScaleTo(joint.scale * k)
		end
		instance:PivotTo(move * frame)
	else
		local part = instance :: BasePart
		if resize then
			part.Size = joint.size * k
		end
		part.CFrame = move * frame
	end
end

local function setBillboards(joint, on: boolean)
	for billboard, enabled in joint.billboards do
		if billboard.Parent then
			billboard.Enabled = if on then enabled else false
		end
	end
end

--[=[
	Where a bend's corner is: where the length coming into it (ending at
	`ending`, heading `inDir`) and the one leaving it (starting at `starting`,
	heading `outDir`) would meet if each ran on -- the nearest the two lines come
	to each other. Halfway between their ends for two lengths in a straight line.
]=]
local function cornerOf(ending: Vector3, inDir: Vector3, starting: Vector3, outDir: Vector3): Vector3
	local b = inDir:Dot(outDir)
	local across = 1 - b * b
	if across < 1e-6 then
		return (ending + starting) * 0.5
	end
	local w = ending - starting
	local d, e = inDir:Dot(w), outDir:Dot(w)
	local along1 = (b * e - d) / across
	local along2 = (e - b * d) / across
	return ((ending + inDir * along1) + (starting + outDir * along2)) * 0.5
end

--[=[
	The steps made ready, and where each comes along the pipe: lengths end to
	end from the hose, each joint where the length before it ends.

	And for the blup, which joints sit between which lengths: a bend between
	two lengths is swollen about its corner, where those lengths meet, and each
	length knows how far it reaches into the corners at its two ends, which is
	what comes off it as they swell into it. The connector on the hose has no
	length before it, so no corner: it is never swollen.
]=]
local function prepare(steps)
	local runs = {}
	local joints = {}
	local total = 0

	-- Joints met since the last length: the group at its back end
	local waiting = {}
	local previous = nil

	local function closeGroup(nextRun)
		if #waiting == 0 then
			return
		end
		-- Only a bend, between two lengths, has a corner to swell about
		if previous and nextRun then
			local ending = previous.back + previous.along * previous.length
			local corner = cornerOf(ending, previous.along, nextRun.back, nextRun.along)
			for _, joint in waiting do
				joint.corner = corner
			end
			previous.reachFront = (corner - ending):Dot(previous.along)
			nextRun.reachBack = (nextRun.back - corner):Dot(nextRun.along)
		end
		waiting = {}
	end

	for _, step in steps do
		if step.run then
			local run = prepareRun(step)
			if run then
				run.at = total
				run.reachBack = 0
				run.reachFront = 0
				total += run.length
				closeGroup(run)
				table.insert(runs, run)
				previous = run
			end
		elseif step.joint then
			local joint = prepareJoint(step)
			joint.at = total
			table.insert(joints, joint)
			table.insert(waiting, joint)
		end
	end
	closeGroup(nil)
	return runs, joints, total
end

--------------------------------------------------------------------------------
-- Going up

--[=[
	Builds the pipe out of `steps`, as MiningController laid them, in the
	order the pipe runs from the hose:

	  { run = part, from = Vector3, to = Vector3 }   a straight length
	  { joint = instance, along = Vector3 }          a bend the pipe arrives at
	                                                 heading `along`
	  { joint = instance, landing = true }           the connector on the hose,
	                                                 and anything that came with it

	`pipe` is what the pipe is: gone, and the build stops.
]=]
function pipeAnimation.build(steps, pipe: Instance)
	local runs, joints, total = prepare(steps)
	if #runs == 0 and #joints == 0 then
		return
	end

	local last = runs[#runs]
	-- Its sound first, and the pipe SOUND_AHEAD after
	local startedAt = os.clock() + SOUND_AHEAD
	local arrivedAt: number? = nil
	local connectHeard = false

	-- Heard from the pocket's end of the pipe: the far end of its last length
	local soundAt = if last
		then last.back + last.along * last.length
		elseif pipe:IsA("PVInstance") then pipe:GetPivot().Position
		else nil
	local soundController = shared("SoundController")
	if soundAt then
		soundController:Play(MOVE_SOUND, soundAt, { volume = MOVE_VOLUME })
	end

	-- Everything out of sight to begin with
	for _, run in runs do
		show(run, false)
	end
	for _, joint in joints do
		show(joint, false)
		setBillboards(joint, false)
	end

	local connection
	local function finish()
		connection:Disconnect()
		-- Every piece left exactly as it was laid
		for _, run in runs do
			if run.part.Parent then
				run.part.Size = run.size
				run.part.CFrame = run.frame
			end
			show(run, true)
		end
		for _, joint in joints do
			if joint.instance.Parent then
				placeJoint(joint, CFrame.identity)
			end
			show(joint, true)
			setBillboards(joint, true)
		end
	end

	connection = RunService.Heartbeat:Connect(Profiler.wrap("Pipes.Build", function()
		-- The pipe taken down part way through: whatever is still standing is
		-- put right, and that is all
		if not pipe.Parent then
			finish()
			return
		end

		local now = os.clock()
		-- Out of sight still, while its sound gets ahead of it
		if now < startedAt then
			return
		end
		local t = now - startedAt
		local u = clamp01((t - LEAD) / BUILD_TIME)
		local front = total * u ^ BUILD_EASE
		if soundAt and not connectHeard and t >= LEAD + BUILD_TIME - CONNECT_AHEAD then
			connectHeard = true
			soundController:Play(CONNECT_SOUND, soundAt)
		end
		if u >= 1 and not arrivedAt then
			arrivedAt = now
		end

		-- How swollen the whole pipe is: the blup, once the slam is halfway in
		local blupAt = if arrivedAt then arrivedAt + SLAM_TIME * 0.5 else nil
		local swell = 1
		if blupAt then
			local b = (now - blupAt) / BLUP_TIME
			if b > 0 and b < 1 then
				swell = 1 + BLUP * blupShape(b) / BLUP_PEAK
			end
		end

		-- The joints: each shown as the pipe reaches it -- the hose's connector
		-- from the start -- knocked home from where it comes in, and swollen
		-- about its corner with the rest of the pipe in the blup
		for _, joint in joints do
			if not joint.instance.Parent then
				continue
			end
			if not joint.reachedAt and (joint.landing or front >= joint.at) then
				joint.reachedAt = now
				show(joint, true)
			end
			if joint.reachedAt then
				local settled = easeOutBack((now - joint.reachedAt) / joint.time)
				local grow = if joint.corner then swell else 1
				placeJoint(joint, CFrame.new(joint.from * (1 - settled)), grow, joint.corner)
			end
		end

		-- The lengths: each grown out of its back end as the front passes along
		-- it, the last one slammed into the pocket -- and in the blup, thicker
		-- with the rest, trimmed back at each end as far as the bend there has
		-- swollen into it, so they meet flush
		for _, run in runs do
			if not run.part.Parent then
				continue
			end
			local share = clamp01((front - run.at) / math.max(run.length, 1e-3))
			if share <= 0 then
				continue
			end
			show(run, true)

			if run == last and arrivedAt then
				share = 1 + (SLAM_PAST / math.max(run.length, 1e-3)) * bump((now - arrivedAt) / SLAM_TIME)
			end

			local grown = swell - 1
			layRun(run, share, swell, run.reachBack * grown, run.reachFront * grown)
		end

		-- Done once the blup has settled: the hose's label on
		if blupAt and now >= blupAt + BLUP_TIME then
			finish()
		end
	end))
end

--------------------------------------------------------------------------------
-- Coming down

--[=[
	Copies of the pipe `pipe` and the connector on its hose `principal`, stood
	where they are, with `steps` turned into the same steps for the copies.
	Each piece is marked with where it comes in the pipe for as long as it
	takes to copy it, so its copy can be told from the rest.
]=]
local function copyPipe(steps, pipe: Instance, principal: Instance?)
	for index, step in steps do
		local instance = step.run or step.joint
		if instance then
			instance:SetAttribute(STEP_ATTRIBUTE, index)
		end
	end

	local pipeCopy = pipe:Clone()
	local principalCopy = if principal and principal.Parent then principal:Clone() else nil

	for _, step in steps do
		local instance = step.run or step.joint
		if instance and instance.Parent then
			instance:SetAttribute(STEP_ATTRIBUTE, nil)
		end
	end

	local found = {}
	local function collect(root: Instance?)
		if not root then
			return
		end
		local candidates = root:GetDescendants()
		table.insert(candidates, root)
		for _, candidate in candidates do
			local index = candidate:GetAttribute(STEP_ATTRIBUTE)
			if type(index) == "number" then
				found[index] = candidate
				candidate:SetAttribute(STEP_ATTRIBUTE, nil)
			end
		end
	end
	collect(pipeCopy)
	collect(principalCopy)

	local copied = {}
	for index, step in steps do
		local copy = found[index]
		if copy then
			if step.run then
				table.insert(copied, { run = copy, from = step.from, to = step.to })
			else
				table.insert(copied, { joint = copy, along = step.along, landing = step.landing })
			end
		end
	end
	return copied, pipeCopy, principalCopy
end

--[=[
	Takes the pipe down: plays it coming down on a copy of `pipe` and of
	`principal` (the connector on its hose), laid out as `steps` -- the steps
	it was built from -- while the caller takes the real ones away at once.
]=]
function pipeAnimation.unbuild(steps, pipe: Instance, principal: Instance?)
	if not pipe.Parent then
		return
	end
	local copied, pipeCopy, principalCopy = copyPipe(steps, pipe, principal)
	if not pipeCopy then
		return
	end
	pipeCopy.Parent = pipe.Parent
	if principalCopy and principal then
		principalCopy.Parent = principal.Parent
	end

	local runs, joints, total = prepare(copied)
	local last = runs[#runs]
	local yankBy = if last then math.min(YANK, last.length) else 0
	local reelTime = math.clamp(total / REEL_SPEED, REEL_MIN, REEL_MAX)
	local reelFrom = YANK_TIME + TENSION
	local inAt = reelFrom + reelTime
	local startedAt = os.clock() + UNBUILD_SOUND_AHEAD

	-- Nothing is coming in any more: the hose's label goes at once
	for _, joint in joints do
		if joint.landing then
			setBillboards(joint, false)
		end
	end

	local connection
	local function finish()
		connection:Disconnect()
		pipeCopy:Destroy()
		if principalCopy then
			principalCopy:Destroy()
		end
	end

	connection = RunService.Heartbeat:Connect(Profiler.wrap("Pipes.Unbuild", function()
		local t = os.clock() - startedAt
		-- Standing as it was, while its sound gets ahead of it
		if t < 0 then
			return
		end
		if t >= inAt + LIFT_OFF_TIME then
			finish()
			return
		end

		-- How far along the pipe still reaches: snapped back out of the pocket,
		-- then reeled in to nothing
		local front
		if t < YANK_TIME then
			front = total - yankBy * easeOutCubic(t / YANK_TIME)
		elseif t < reelFrom then
			front = total - yankBy
		else
			local u = clamp01((t - reelFrom) / reelTime)
			front = (total - yankBy) * (1 - u ^ REEL_EASE)
		end

		-- The lengths: shrunk back into their back ends, along their run only,
		-- as the pipe reels in past them
		for _, run in runs do
			if not run.part.Parent then
				continue
			end
			local share = clamp01((front - run.at) / math.max(run.length, 1e-3))
			if share <= 0 then
				show(run, false)
				continue
			end
			layRun(run, share, 1)
		end

		-- The bends: each riding the end of the pipe in as it goes past, and
		-- swallowed; the connector on the hose, once it is all in, lifted
		-- straight off it -- all of it together, so it comes off as one piece
		for _, joint in joints do
			if not joint.instance.Parent then
				continue
			end
			if joint.landing then
				if t >= inAt then
					local u = clamp01((t - inAt) / LIFT_OFF_TIME)
					placeJoint(joint, CFrame.new(0, LIFT_OFF * u * u, 0))
				end
			else
				local behind = joint.at - front
				if behind >= SWALLOW then
					show(joint, false)
				elseif behind > 0 and joint.from.Magnitude > 1e-3 then
					placeJoint(joint, CFrame.new(joint.from.Unit * behind))
				end
			end
		end
	end))
end

return pipeAnimation
