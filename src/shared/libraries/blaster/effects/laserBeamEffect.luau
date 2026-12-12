--[=[
	The trail a shot leaves: a bullet's tracer. A short, thin, hot streak that
	flies out of the muzzle to what the shot hit, fast, and is gone into it --
	not a beam laid the whole way there.

	Built here rather than cloned from an asset: a thin beam between two
	attachments, Tail and Head, on an invisible anchored part laid along the
	shot. Both ends fly from the muzzle to the hit at the same speed, the tail
	a streak's length behind the head, so the streak comes out of the muzzle,
	flies, and closes up into the hit. The head is bright, the tail thins and
	fades to nothing behind it.

	Laid every frame from where the muzzle is as that frame is drawn
	(`origin`, asked after the guns are posed: PRIORITY) to the fixed hit: so
	it leaves the muzzle itself, not where the muzzle was when the shot was
	taken -- a frame earlier, behind a running shooter -- and keeps coming out
	of it however the shooter moves while it flies, still landing on the hit.

	What lands with it -- the impact on the zombie or the wall, `onArrive()`
	-- is called the frame its head reaches the hit, not as the shot is taken:
	at LASER_BEAM_VISUAL_SPEED it is a tenth of a second out to a zombie 50
	studs off, longer than the hit's flash lasts.

	  laserBeamEffect(start, hit, origin?, onArrive?)
	      `origin()` the muzzle now, or the shot flies from `start` if none;
	      `onArrive()` when the head lands (at once if nothing is drawn)

	It flies at the world's speed: in slow motion the bullet crawls with the
	rest of the world, its flight timed on the world's clock (worldClock).
]=]

local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Constants = shared("Constants")
local Profiler = shared("Profiler")
local worldClock = shared("worldClock")

-- How long the streak is, in studs, and how wide its head (the tail is a point)
local TRACER_LENGTH = 6
local TRACER_WIDTH = 0.07
-- Hot yellow-white, like a lit round
local TRACER_COLOR = Color3.fromRGB(255, 225, 160)

-- Laid after the guns are posed for the frame (ViewModelController and
-- ThirdPersonAimController are at Camera + 2), so the muzzle it is laid from
-- is the one that frame draws
local BIND = "BulletTracers"
local PRIORITY = Enum.RenderPriority.Camera.Value + 4

local tracerTemplate: Part
do
	local part = Instance.new("Part")
	part.Name = "BulletTracer"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.one * 0.05

	local tail = Instance.new("Attachment")
	tail.Name = "Tail"
	tail.Parent = part

	local head = Instance.new("Attachment")
	head.Name = "Head"
	head.Parent = part

	local beam = Instance.new("Beam")
	beam.Attachment0 = tail
	beam.Attachment1 = head
	beam.Color = ColorSequence.new(TRACER_COLOR)
	beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(1, 0),
	})
	beam.Width0 = 0
	beam.Width1 = TRACER_WIDTH
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.FaceCamera = true
	beam.Segments = 1
	beam.Parent = part

	tracerTemplate = part
end

-- The tracers in flight: { tracer, origin, from, hit, firedAt, arrive }.
-- firedAt is set by the first frame that draws one: the streak just out of
-- the barrel then, its tail on the muzzle -- not a frame's flight already gone
-- by. arrive is what lands with it, until its head has landed.
local flying = {}
local bound = false

-- Every tracer in flight laid where it has got to this frame, from the muzzle
-- as drawn; one through to its hit put away
local function step()
	-- On the world's clock: slowed with the world in slow motion
	local now = worldClock.now()
	local speed = Constants.LASER_BEAM_VISUAL_SPEED

	for index = #flying, 1, -1 do
		local shot = flying[index]
		local tracer = shot.tracer

		-- The muzzle now -- or, gone (the gun put away), where it last was
		if shot.origin then
			local ok, at = pcall(shot.origin)
			if ok and typeof(at) == "Vector3" then
				shot.from = at
			end
		end

		local toHit = shot.hit - shot.from
		local distance = toHit.Magnitude
		if not shot.firedAt then
			shot.firedAt = now - math.min(TRACER_LENGTH, distance) / speed
		end
		local headAt = (now - shot.firedAt) * speed
		-- The tail sets off once the head is a streak's length out
		local tailAt = headAt - math.min(TRACER_LENGTH, distance)

		-- Its head on the hit: the impact, this frame. Or gone before it got
		-- there: the impact all the same.
		local done = not tracer.Parent or distance < 1e-3 or tailAt >= distance
		if shot.arrive and (headAt >= distance or done) then
			task.spawn(shot.arrive)
			shot.arrive = nil
		end

		if done then
			tracer:Destroy()
			table.remove(flying, index)
		else
			tracer.CFrame = CFrame.lookAt(shot.from, shot.hit)
			tracer.Head.Position = Vector3.new(0, 0, -math.min(headAt, distance))
			tracer.Tail.Position = Vector3.new(0, 0, -math.clamp(tailAt, 0, distance))
		end
	end

	if #flying == 0 and bound then
		bound = false
		RunService:UnbindFromRenderStep(BIND)
	end
end

local function laserBeamEffect(
	startPosition: Vector3,
	endPosition: Vector3,
	origin: (() -> Vector3)?,
	onArrive: (() -> ())?
)
	if (endPosition - startPosition).Magnitude < 1e-3 then
		if onArrive then
			task.spawn(onArrive)
		end
		return
	end

	-- Both ends at the muzzle until the frame lays them out
	local tracer: any = tracerTemplate:Clone()
	tracer.CFrame = CFrame.lookAt(startPosition, endPosition)
	tracer.Parent = Workspace

	table.insert(flying, {
		tracer = tracer,
		origin = origin,
		from = startPosition,
		hit = endPosition,
		firedAt = nil,
		arrive = onArrive,
	})

	if not bound then
		bound = true
		RunService:BindToRenderStep(BIND, PRIORITY, Profiler.wrap("Blaster.Tracers", step))
	end
end

return laserBeamEffect
