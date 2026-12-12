--!nonstrict

--[=[
	Being electrocuted, the way a zombie shows it: the arc of a tesla tower or a
	tesla gun landing on it. Shared by the live shock (BaseRenderer) and the
	death it can end in (RenderDestroy), so the two move the same way.

	Three things, timed together:

	  The seize. A hard jolt into a stiff pose -- arms locked out from the
	  sides, head snapped back, body arched and up on its toes -- that goes a
	  little past and settles, held while everything buzzes, then let go with
	  a slump. The pose itself is small; the buzz is what sells it. It is
	  stepped, not smooth: a fresh kick BUZZ_RATE times a second, flipping
	  direction every step, each joint its own way -- a current through the
	  muscles, rather than the wobble smooth noise makes.

	  The flicker: an electric-blue strobe on the damage highlight. That one
	  lives with the highlight, as DamageHighlight.Shock.

	  The arcs: small bolts crackling over the body, torso to a hand, a foot or
	  the head, one after another. Pooled, and only drawn up close.

	Client side by nature, like RenderDestroy.
]=]

local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")

local LightningBolt = shared("LightningBolt")
-- The camera to judge a zombie by: the player's own, or the Tesla Tower
-- video's for its zombies (viewCamera)
local viewCamera = shared("viewCamera")

local Electrocution = {}

-- How long one strike's shock lasts, start to finish
Electrocution.TIME = 0.42

-- The jolt and the let-go
local SNAP = 0.045 -- seconds to the top of the jolt
local OVERSHOOT = 0.4 -- how far past the held pose the jolt goes
local SETTLE = 0.08 -- seconds to settle back onto it
local RELEASE = 0.16 -- seconds at the end spent letting go

-- The buzz
local BUZZ_RATE = 30 -- kicks a second
local BUZZ_HOLD = 0.55 -- falls to this share once the jolt has passed...
local BUZZ_FALL = 0.12 -- ...over this long

-- The held pose. Swing is forward (back, for the head), spread out to its own
-- side -- BaseRenderer's limb turns.
local ARM_OUT = math.rad(14)
local ARM_FORWARD = math.rad(6)
local LEG_OUT = math.rad(3)
local HEAD_BACK = math.rad(8)
local RISE = 0.07 -- studs, up onto its toes
local ARCH = math.rad(2.5) -- the body arched back

-- How hard each part buzzes at full strength
local BUZZ_ARM = math.rad(3.5)
local BUZZ_LEG = math.rad(1.5)
local BUZZ_HEAD = math.rad(3)
local BUZZ_SHAKE = 0.035 -- studs, across the ground
local BUZZ_TILT = math.rad(0.8)

-- The slump as it lets go: the head drops and the body sags, then both come
-- back up into the walk
local SLUMP_HEAD = math.rad(7)
local SLUMP_SINK = 0.05 -- studs

-- The arcs over the body. Short and quick: each shoots out from one end in
-- 1/pulseSpeed seconds and is gone at `life`, before the bolt library's own
-- pulse would end it ((pulseLength + 1) / pulseSpeed) -- a bolt it has ended
-- itself cannot go back in the pool.
local ARC = {
	partCount = 6,
	thickness = 0.2,
	spread = 0.35, -- studs it zigzags off the straight line
	color = Color3.fromRGB(200, 240, 255),
	animationSpeed = 25,
	pulseSpeed = 30,
	pulseLength = 4,
	fadeLength = 0.2,
	life = 0.1,
}
local ARC_DISTANCE = 70 -- further from the camera than this, no arcs
local ARCS_PER_SECOND = 7 -- of shock: one strike's is three
local MAX_LIVE_ARCS = 30 -- however many zombies one chain lands on
local MAX_SPARE_ARCS = 30

local random = Random.new()

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

--[=[
	The jolt, t seconds in: how much of the held pose is showing. Up from
	`from` -- 0, or wherever a shock still playing had got to -- past full in
	SNAP, then settling back onto it.
]=]
function Electrocution.jolt(t: number, from: number?): number
	local start = from or 0
	if t < SNAP then
		local x = 1 - t / SNAP
		return start + (1 + OVERSHOOT - start) * (1 - x * x * x)
	end
	return 1 + OVERSHOOT * math.exp(-3 * (t - SNAP) / SETTLE)
end

--[=[
	One strike's shock, t seconds in: how much of the pose is showing, how hard
	it is buzzing, and how deep into the slump it is as it lets go. All three
	are back to nothing at TIME, so it hands back to the walk without a pop.
]=]
function Electrocution.envelope(t: number, from: number?): (number, number, number)
	local releaseAt = Electrocution.TIME - RELEASE
	local u = math.clamp((t - releaseAt) / RELEASE, 0, 1)
	local held = 1 - smoothstep(u)
	local buzz = 1 - (1 - BUZZ_HOLD) * smoothstep((t - SNAP) / BUZZ_FALL)
	return Electrocution.jolt(t, from) * held, buzz * held, math.sin(math.pi * u)
end

--[=[
	One joint's kick, -1 to 1, t seconds in. Held for a step, then a new one
	the other way. `channel` says which joint and axis, so each has sizes of
	its own and they do not all flip together.
]=]
function Electrocution.buzz(seed: number, t: number, channel: number): number
	local step = math.floor(t * BUZZ_RATE)
	local sign = if (step + channel) % 2 == 0 then 1 else -1
	-- Sampled off the integer lattice, where noise is always zero
	local size = 0.35 + 1.3 * math.abs(math.noise(seed + channel * 1.618, step * 0.731 + 0.27, 0.5))
	return sign * math.min(size, 1)
end

--[=[
	How far a limb of `kind` is swung and spread by the shock. `index` is its
	place among the body's limbs: three channels apart, so neighbouring limbs
	kick opposite ways on the same step.
]=]
function Electrocution.limbPose(
	kind: string,
	seed: number,
	index: number,
	t: number,
	pose: number,
	buzz: number,
	slump: number
): (number, number)
	local a = buzz * Electrocution.buzz(seed, t, index * 3)
	local b = buzz * Electrocution.buzz(seed, t, index * 3 + 1)

	if kind == "Arm" then
		return ARM_FORWARD * pose + BUZZ_ARM * a, ARM_OUT * pose + BUZZ_ARM * b
	elseif kind == "Leg" then
		return BUZZ_LEG * a, LEG_OUT * pose + BUZZ_LEG * b
	end

	-- The head: snapped back, dropping forward as it lets go
	return HEAD_BACK * pose - SLUMP_HEAD * slump + BUZZ_HEAD * a, BUZZ_HEAD * b
end

--[=[
	What the shock does to the body as a whole, as a turn about its feet to put
	in front of its CFrame: lifted onto its toes, arched back, and shuddering
	-- shoved a little across the ground and tipped either way. `forward` is
	the flat way it faces.
]=]
function Electrocution.bodyJolt(
	feet: Vector3,
	forward: Vector3,
	seed: number,
	t: number,
	pose: number,
	buzz: number,
	slump: number
): CFrame
	local lift = RISE * pose - SLUMP_SINK * slump + 0.4 * BUZZ_SHAKE * buzz * Electrocution.buzz(seed, t, 103)
	local shake = Vector3.new(Electrocution.buzz(seed, t, 101), 0, Electrocution.buzz(seed, t, 102))
		* (BUZZ_SHAKE * buzz)
	local tiltX = BUZZ_TILT * buzz * Electrocution.buzz(seed, t, 104)
	local tiltZ = BUZZ_TILT * buzz * Electrocution.buzz(seed, t, 105)

	-- up × forward tips the top of the body forward, so back is the other way
	return CFrame.new(feet + shake + Vector3.new(0, lift, 0))
		* CFrame.fromAxisAngle(Vector3.yAxis:Cross(forward), -ARCH * pose)
		* CFrame.Angles(tiltX, 0, tiltZ)
		* CFrame.new(-feet)
end

--[=[
	Where arcs can land on a body, from its limb records (BaseRenderer's): the
	torso the limbs hang off, and the far end of each arm and leg and the top
	of the head. Nil for a rig without them.
]=]
function Electrocution.Anchors(limbs)
	local torso = nil
	local ends = {}

	for _, limb in limbs do
		local motor = limb.motor
		local part = if limb.field == "C0" then motor.Part1 else motor.Part0
		local body = if limb.field == "C0" then motor.Part0 else motor.Part1
		if part and body then
			torso = torso or body
			-- A limb hangs down its own -Y; the head sits on top of the neck
			local offset = if limb.kind == "Head"
				then Vector3.new(0, part.Size.Y * 0.2, 0)
				else Vector3.new(0, -part.Size.Y * 0.4, 0)
			table.insert(ends, { part = part, offset = offset })
		end
	end

	if not torso or #ends == 0 then
		return nil
	end
	return { torso = torso, ends = ends }
end

-- Arcs switched off rather than destroyed, ready for the next one
local spare = {}
-- { bolt, a0, a1, fromPart, fromOffset, toPart, toOffset, expires }
local live = {}
-- { at, anchors } -- arcs waiting their turn in a shock
local pending = {}
local connection: RBXScriptConnection? = nil

local function acquireBolt(a0, a1)
	local bolt = nil
	while #spare > 0 do
		local candidate = table.remove(spare)
		local first = candidate.Parts[1]
		if first and first.Parent then
			bolt = candidate
			break
		end
	end

	if bolt then
		bolt.Attachment0, bolt.Attachment1 = a0, a1
		bolt.StartT = os.clock()
		bolt.RanNum = math.random() * 100
	else
		bolt = LightningBolt.new(a0, a1, ARC.partCount)
		bolt.Color = ARC.color
		bolt.Thickness = ARC.thickness
		bolt.MinRadius, bolt.MaxRadius = 0, ARC.spread
		bolt.AnimationSpeed = ARC.animationSpeed
		bolt.PulseSpeed = ARC.pulseSpeed
		bolt.PulseLength = ARC.pulseLength
		bolt.FadeLength = ARC.fadeLength
	end

	bolt.Enabled = true
	return bolt
end

local function releaseBolt(bolt)
	if #spare >= MAX_SPARE_ARCS then
		bolt:Destroy()
		return
	end
	bolt.Enabled = false
	table.insert(spare, bolt)
end

-- One arc over the body: from somewhere on the torso -- now and then a limb --
-- out to a hand, a foot or the head
local function startArc(anchors, now: number)
	local ends = anchors.ends
	local target = ends[random:NextInteger(1, #ends)]
	if not target.part.Parent then
		return
	end

	local fromPart = anchors.torso
	local size = fromPart.Size
	local fromOffset = Vector3.new(
		random:NextNumber(-0.35, 0.35) * size.X,
		random:NextNumber(-0.3, 0.4) * size.Y,
		random:NextNumber(-0.5, 0.5) * size.Z
	)
	if #ends > 1 and random:NextNumber() < 0.3 then
		local other = ends[random:NextInteger(1, #ends)]
		if other ~= target and other.part.Parent then
			fromPart, fromOffset = other.part, other.offset
		end
	end
	if not fromPart.Parent then
		return
	end

	local p0 = fromPart.CFrame * fromOffset
	local p1 = target.part.CFrame * target.offset
	local axis = p1 - p0
	axis = if axis.Magnitude > 1e-4 then axis.Unit else Vector3.yAxis

	-- Stubs rather than Attachments: the bolt only reads these two fields,
	-- and they are moved onto the body below every frame
	local a0 = { WorldPosition = p0, WorldAxis = axis }
	local a1 = { WorldPosition = p1, WorldAxis = -axis }

	table.insert(live, {
		bolt = acquireBolt(a0, a1),
		a0 = a0,
		a1 = a1,
		fromPart = fromPart,
		fromOffset = fromOffset,
		toPart = target.part,
		toOffset = target.offset,
		expires = now + ARC.life,
	})
end

local function step()
	local now = os.clock()

	-- Swapped with the last when removed rather than shifted down: walked
	-- backwards, the one swapped in has already been looked at
	for index = #pending, 1, -1 do
		local entry = pending[index]
		if now >= entry.at then
			pending[index] = pending[#pending]
			pending[#pending] = nil
			if #live < MAX_LIVE_ARCS and entry.anchors.torso.Parent then
				startArc(entry.anchors, now)
			end
		end
	end

	-- Each live arc held onto the body as it moves, until it is spent
	for index = #live, 1, -1 do
		local arc = live[index]
		if now >= arc.expires or not arc.fromPart.Parent or not arc.toPart.Parent then
			releaseBolt(arc.bolt)
			live[index] = live[#live]
			live[#live] = nil
		else
			arc.a0.WorldPosition = arc.fromPart.CFrame * arc.fromOffset
			arc.a1.WorldPosition = arc.toPart.CFrame * arc.toOffset
		end
	end

	if #pending == 0 and #live == 0 and connection then
		connection:Disconnect()
		connection = nil
	end
end

--[=[
	Crackles arcs over a body (Anchors) for `duration` seconds: the first the
	moment it is struck, the rest spread over the shock, a little early or late
	each. Nothing past ARC_DISTANCE from the camera.
]=]
function Electrocution.Arcs(anchors, duration: number)
	local torso = anchors.torso
	local camera = viewCamera.get(torso.Position)
	if not torso.Parent or not camera or (torso.Position - camera.CFrame.Position).Magnitude > ARC_DISTANCE then
		return
	end

	local now = os.clock()
	local count = math.max(math.floor(duration * ARCS_PER_SECOND + 0.5), 1)
	local window = math.max(duration - ARC.life, 0)
	for k = 1, count do
		local late = if k == 1 then 0 else random:NextNumber(0, 0.6)
		table.insert(pending, { at = now + window * (k - 1 + late) / count, anchors = anchors })
	end

	if not connection then
		connection = RunService.Heartbeat:Connect(Profiler.wrap("FX.Electrocution", step))
	end
end

return Electrocution
