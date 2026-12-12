--!nonstrict

--[=[
	A defence taken off its stand: pulled to the hands over the head.

	  Reach   the carrier turns to it and reaches out; it lifts off the stand
	          with a puff of dust, glowing white, and tips toward them
	  Pull    it flies to them in an arc, righting itself and growing to its
	          real size if the stand showed it smaller, as their arms sweep up
	          to take it
	  Catch   it lands in the raised hands: the arms give under it, the legs
	          brace, the head nods, it squashes a touch -- and the carrier's
	          own view dips with the weight -- then all of it settles into the
	          ordinary carrying pose, and it is welded over the head as any
	          carry is

	Played on every client for every player, the way the carry itself is
	built everywhere. The body is posed by hand on the R6 rig, as BarrelSell
	poses a throw: every Motor6D's Transform laid over what the animations gave
	it this frame, the torso turned and leant about the hips with the legs
	turned back under it, so the feet stay put. The arms are taken from
	CarryPoseController for the length of it and handed back exactly in its
	carrying pose, so nothing jumps either way.

	Where it ends is the carry's own spot (DefenceController works it out),
	kept relative to the torso while it flies -- the hands it lands in are on
	the torso, and the head looking up at it must not swing it about. The
	model stays anchored and is moved by hand until it lands; welding it is
	the caller's, on landing.
]=]

local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")

local CarryPoseController = shared("CarryPoseController")
local isThirdPerson = shared("isThirdPerson")
local Spr = shared("Spr")
local upgradeEffects = shared("upgradeEffects")

local LocalPlayer = Players.LocalPlayer

--------------------------------------------------------------------------------
-- The timeline

-- Lifting off the stand, then the flight -- longer the further, within
-- limits -- then the catch, and the body easing back into the animations
local LIFT_TIME = 0.22
local FLIGHT_BASE = 0.28
local FLIGHT_PER_STUD = 0.016
local FLIGHT_MIN = 0.34
local FLIGHT_MAX = 0.7
local CATCH_TIME = 0.32
local GIVE_TIME = 0.09
local BLEND_IN = 0.12
local BLEND_OUT = 0.25

--------------------------------------------------------------------------------
-- The defence

-- Off the stand: how high it rises (overshooting a little), how far it tips
-- toward the carrier, and the swell as it goes
local LIFT_RISE = 1.2
local LIFT_TILT = math.rad(9)
local LIFT_POP = 0.06

-- The arc to the hands rises this much over the higher of its two ends,
-- more for further, within limits
local ARC_BASE = 1
local ARC_PER_STUD = 0.1
local ARC_MAX = 4

-- The catch's squash: how small it goes as it lands, and how quickly the
-- bounce back dies away
local CATCH_SQUASH = 0.06
local CATCH_DAMPING = 12
local CATCH_FREQUENCY = 22

-- Another player's pickup comes out of the stand, which stays as it is on
-- this screen: this see-through as it starts, solid by the end of the lift
local MATERIALIZE = 0.7

-- The carrier's own first-person view: a touch flatter an arc, and a little
-- see-through as it comes in over the eyes, solid again once it is overhead
-- -- only a little, since the view is turned to watch it all the way in
local FIRST_PERSON_ARC = 0.75
local FIRST_PERSON_FADE = 0.25

--[=[
	The carrier's own view follows it in (first person): turned onto it as it
	lifts off the stand (over FOLLOW_IN), kept on it as it flies at them and
	looking up at it as it comes over the head -- no further up than
	LOOK_UP_MAX -- held there while it settles in the hands (FOLLOW_HOLD past
	the catch), then eased back to wherever the player was looking
	(FOLLOW_OUT). FOLLOW_RATE is how closely it keeps up, per second.

	Close overhead, which way it lies across the ground means nothing and
	flips about -- a big defence like the archer tower does not end exactly
	over the eyes, and following its middle round swung the view behind. So
	the heading is held from HEADING_HOLD of the way through its flight (or
	within OVERHEAD_REACH studs of being over the eye, whichever is first),
	and from there the view only looks up.
]=]
local FOLLOW_IN = 0.15
local FOLLOW_HOLD = 0.1
local FOLLOW_OUT = 0.35
local FOLLOW_RATE = 16
local LOOK_UP_MAX = math.rad(76)
local OVERHEAD_REACH = 1.5
local HEADING_HOLD = 0.45

-- On the way back, turning left and right is free at once; within this of
-- where the player was looking, up and down is let go of too
local FREE_PITCH = math.rad(4)

--[=[
	The player keeps a hand on the view while it is turned for them: their
	mouse still moves it, by up to NUDGE_YAW either way and NUDGE_PITCH up or
	down from where it is being turned to, easing into those limits rather
	than stopping dead, and past them it goes no further. Turning back comes
	straight off the limit, and once the mouse is still the view goes back to
	where it is being turned to.
]=]
local NUDGE_YAW = math.rad(14)
local NUDGE_PITCH = math.rad(10)

--[=[
	The limits give like a spring rather than a wall: pushed past one, the
	view goes on a little further -- NUDGE_GIVE of the limit at most, harder
	the further it is pushed -- and once let go it is drawn back to the limit
	at NUDGE_RETURN a second. The view hangs off the mouse on a stiff,
	critically damped spring (NUDGE_DAMPING, NUDGE_FREQUENCY), so it follows
	firmly and settles without a bounce. Mouse movement past NUDGE_STRETCH
	limits' worth is not even counted, so coming back off a hard push is
	immediate.
]=]
local NUDGE_GIVE = 0.25
local NUDGE_RETURN = 10
local NUDGE_DAMPING = 1
local NUDGE_FREQUENCY = 6
local NUDGE_STRETCH = 3

-- Left alone -- the mouse moving less than NUDGE_STILL a frame for
-- NUDGE_SETTLE seconds -- the nudge goes all the way back to the middle, at
-- NUDGE_CENTER a second
local NUDGE_STILL = math.rad(0.02)
local NUDGE_SETTLE = 0.1
local NUDGE_CENTER = 8

-- `x` turned past `limit`, given only part of the way: a little more, and
-- less the further it goes, up to NUDGE_GIVE of the limit
local function stretched(x: number, limit: number): number
	local over = math.abs(x) - limit
	if over <= 0 then
		return x
	end
	local give = NUDGE_GIVE * limit
	return math.sign(x) * (limit + give * math.tanh(over / give))
end

-- `x` past `limit` drawn back toward it, `keep` of the way past it left
local function pulledBack(x: number, limit: number, keep: number): number
	local over = math.abs(x) - limit
	if over <= 0 then
		return x
	end
	return math.sign(x) * (limit + over * keep)
end

-- The puff off the stand (as a placement lands in), the streak behind it,
-- and the sparkle in the hands
local DUST_COLOR = Color3.fromRGB(225, 205, 170)
local TRAIL_COLOR = Color3.fromRGB(255, 248, 225)
local TRAIL_LIFE = 0.18
local TRAIL_SHARE = 0.3
local TRAIL_MIN, TRAIL_MAX = 0.3, 1.2
local SPARKLES = 14
local SPARKLE_COLOR = Color3.fromRGB(255, 240, 200)
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local FOLDER_NAME = "DefencePickups"

-- The carrier's view dipping with the weight as it lands in the hands, in
-- first person: how far, how quickly, and how long it takes to come back
local KICK_ANGLE = math.rad(1.6)
local KICK_IN = 0.05
local KICK_OUT = 0.28

-- After the camera scripts, so the view is turned from where they put it
local VIEW_BIND = "DefencePickupView"
local VIEW_PRIORITY = Enum.RenderPriority.Camera.Value + 3

--------------------------------------------------------------------------------
-- The body

--[=[
	The pose, in radians -- the same fields BarrelSell poses a throw with, and
	three more:

	  arm       the arms' swing about the shoulders: 0 hanging, pi/2 out in
	            front, pi straight up (as they carry)
	  converge  the arms turned in toward each other, so hands held out in
	            front come together
	  inward    the arms leaning in toward each other overhead
	  lift      the arms raised along the torso, in studs (as they carry)
	  lean      the torso about the hips: forward is positive
	  front     the front (left) leg's swing, forward positive -- a step
	  back      the back (right) leg's swing, back negative
	  head      the head nodding: looking up is positive
	  look      the head turning: left is positive
	  twist     the torso turning on the hips, the legs staying as they stand:
	            left is positive
]=]
local FIELDS = { "arm", "converge", "inward", "lift", "lean", "front", "back", "head", "look", "twist" }

-- CarryPoseController's carrying pose, which the catch ends in: arms straight
-- up, lifted this far
local CARRY_LIFT = 0.5

-- The reach: arms out toward the stand, hands closing in, a lean and a half
-- step toward it, the torso turned toward it this much of the way (within
-- limits) and the head the rest
local REACH_CONVERGE = 0.22
local REACH_LIFT = 0.1
local REACH_LEAN = 0.06
local REACH_STEP = 0.14
local REACH_TWIST_SHARE = 0.6
local REACH_TWIST_MAX = 0.5
local REACH_LOOK_MAX = 0.8
local REACH_PITCH_MAX = 0.45
local REACH_ARM_MIN, REACH_ARM_MAX = 0.3 * math.pi, 0.7 * math.pi

-- The give as it lands: how far the arms sink under it, the lean into it and
-- the brace of the legs, and the nod
local GIVE = 0.28
local GIVE_LEAN = 0.07
local GIVE_FRONT, GIVE_BACK = 0.3, -0.24
local GIVE_NOD = -0.1

-- Looking up at it as it comes in, and leaning back a little to
local WATCH_PITCH = 0.3
local WATCH_LEAN = -0.05

-- In the carrier's own first-person view, the head and torso turn this much
-- less: the camera sits in front of the head and would swing with it
local FIRST_PERSON_BODY = 0.4

-- Walking feet win over the brace: the legs are let go by this speed
local LEGS_FREE_SPEED = 7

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

local function easeOutQuad(x: number): number
	local u = 1 - clamp01(x)
	return 1 - u * u
end

local function easeOutCubic(x: number): number
	local u = 1 - clamp01(x)
	return 1 - u * u * u
end

-- Overshoots a little and settles
local function easeOutBack(x: number): number
	local c1 = 1.70158
	local u = clamp01(x) - 1
	return 1 + (c1 + 1) * u * u * u + c1 * u * u
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- A rotation about `pivot` rather than about the origin
local function aboutPivot(pivot: Vector3, rotation: CFrame): CFrame
	return CFrame.new(pivot) * rotation * CFrame.new(-pivot)
end

--------------------------------------------------------------------------------
-- The rig

local function motor(parent: Instance?, name: string): Motor6D?
	local found = parent and parent:FindFirstChild(name)
	return if found and found:IsA("Motor6D") then found else nil
end

-- The R6 joints the pickup poses, or nil for a character without them: its
-- defence still flies, without a body moving under it
local function bindRig(character: Model?)
	if not character then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local torso = character:FindFirstChild("Torso")
	if not (root and torso and root:IsA("BasePart") and torso:IsA("BasePart")) then
		return nil
	end

	local rig = {
		character = character,
		root = root,
		torso = torso,
		rootJoint = motor(root, "RootJoint") or motor(root, "Root Joint"),
		neck = motor(torso, "Neck"),
		rightShoulder = motor(torso, "Right Shoulder"),
		leftShoulder = motor(torso, "Left Shoulder"),
		frontHip = motor(torso, "Left Hip"),
		backHip = motor(torso, "Right Hip"),
	}
	if not (rig.rootJoint and rig.rightShoulder and rig.leftShoulder) then
		return nil
	end
	local leg = rig.frontHip and rig.frontHip.Part1
	rig.legLength = if leg then leg.Size.Y else 2
	return rig
end

-- Lays `extra` -- a move of the joint's Part1 in its own resting frame -- over
-- what the animations gave the joint this frame, `weight` of the way
local function setJoint(joint: Motor6D?, extra: CFrame, weight: number)
	if not joint or not joint.Parent or weight <= 0 then
		return
	end
	local target = joint.C1:Inverse() * extra * joint.C1
	joint.Transform = if weight >= 1 then target else joint.Transform:Lerp(target, weight)
end

--[=[
	Stands `rig` in `pose`: the torso turned and leant about the hips and let
	down by what the stance takes off the legs' height; the legs turned back
	against both, so they stand as they did and a lean is not a step; the arms
	swung about the shoulders; the head nodded and turned.
]=]
local function applyPose(rig, pose, bodyWeight: number, armWeight: number, legWeight: number)
	local torsoHalf = rig.torso.Size.Y * 0.5
	local stance = math.min(math.abs(pose.front), math.abs(pose.back))
	local drop = rig.legLength * (1 - math.cos(stance))

	setJoint(
		rig.rootJoint,
		CFrame.new(0, -drop, 0)
			* CFrame.Angles(0, pose.twist, 0)
			* aboutPivot(Vector3.new(0, -torsoHalf, 0), CFrame.Angles(-pose.lean, 0, 0)),
		bodyWeight
	)

	if rig.neck then
		setJoint(
			rig.neck,
			aboutPivot(rig.neck.C1.Position, CFrame.Angles(0, pose.look, 0) * CFrame.Angles(pose.head, 0, 0)),
			bodyWeight
		)
	end

	for _, arm in { { rig.rightShoulder, 1 }, { rig.leftShoulder, -1 } } do
		local joint, side = arm[1], arm[2]
		setJoint(
			joint,
			CFrame.new(0, pose.lift, 0)
				* aboutPivot(
					joint.C1.Position,
					CFrame.Angles(0, side * pose.converge, 0)
						* CFrame.Angles(0, 0, side * pose.inward)
						* CFrame.Angles(pose.arm, 0, 0)
				),
			armWeight
		)
	end

	local standing = CFrame.Angles(pose.lean, 0, 0) * CFrame.Angles(0, -pose.twist, 0)
	if rig.frontHip then
		setJoint(rig.frontHip, aboutPivot(rig.frontHip.C1.Position, standing * CFrame.Angles(pose.front, 0, 0)), legWeight)
	end
	if rig.backHip then
		setJoint(rig.backHip, aboutPivot(rig.backHip.C1.Position, standing * CFrame.Angles(pose.back, 0, 0)), legWeight)
	end
end

-- The pose `t` seconds in, written into `out`: each field eased from one key
-- to the next by the later key's easing
local function poseAt(keys, t: number, out)
	if t <= keys[1].t then
		for _, field in FIELDS do
			out[field] = keys[1][field]
		end
		return out
	end
	for i = 2, #keys do
		local a, b = keys[i - 1], keys[i]
		if t <= b.t or i == #keys then
			local k = b.ease((t - a.t) / math.max(b.t - a.t, 1e-3))
			for _, field in FIELDS do
				out[field] = a[field] + (b[field] - a[field]) * k
			end
			return out
		end
	end
	return out
end

-- How far round, left positive, `root` has to turn to face `point`
local function turnToward(root: BasePart, point: Vector3): number
	local towards = root.CFrame:VectorToObjectSpace(flat(point - root.Position))
	if flat(towards).Magnitude < 1e-3 then
		return 0
	end
	return math.atan2(-towards.X, -towards.Z)
end

--------------------------------------------------------------------------------
-- Pieces

local function effectsFolder(): Instance
	local folder = workspace:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = workspace
	end
	return folder
end

-- What of `model` can be made see-through on this screen alone
local function looksOf(model: Model): { Instance }
	local looks = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") or descendant:IsA("Decal") or descendant:IsA("Texture") then
			table.insert(looks, descendant)
		end
	end
	return looks
end

-- A burst of sparkles at `position`, cleared away once they have gone
local function sparkle(position: Vector3, spread: number)
	local holder = Instance.new("Part")
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.one * 0.2
	holder.CFrame = CFrame.new(position)
	holder.Parent = effectsFolder()

	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = SPARK_TEXTURE
	emitter.Color = ColorSequence.new(SPARKLE_COLOR)
	emitter.LightEmission = 1
	emitter.LightInfluence = 0
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35 + spread * 0.08),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Lifetime = NumberRange.new(0.3, 0.6)
	emitter.Speed = NumberRange.new(3 + spread, 6 + spread * 1.5)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = Vector3.new(0, -12, 0)
	emitter.Drag = 3
	emitter.Rate = 0
	emitter.Parent = holder
	emitter:Emit(SPARKLES)

	task.delay(1, function()
		holder:Destroy()
	end)
end

--------------------------------------------------------------------------------
-- A pickup

local Pickup = {}
Pickup.__index = Pickup

-- Every pickup playing
local pickups = {}
local stepped: RBXScriptConnection? = nil
local heartbeat: RBXScriptConnection? = nil
local viewBound = false

export type Options = {
	-- Fade it in out of the stand: another player's pickup, whose stand stays
	-- as it is on this screen
	materialize: boolean?,
	-- Called once it has landed, with where its pivot ends: weld it there
	onLanded: (pivot: CFrame) -> (),
}

function Pickup.new(player: Player, model: Model, stand: Model, carried: CFrame, options: Options)
	local character = player.Character
	local rig = bindRig(character)
	local frame = if rig then rig.torso else character and character.PrimaryPart
	if not frame then
		return nil
	end

	local self = setmetatable({
		player = player,
		model = model,
		rig = rig,
		frame = frame,
		onLanded = options.onLanded,
		startedAt = os.clock(),
		pose = {},
		scale = 1,
		layer = 0,
	}, Pickup)

	-- Measured at its real size, before anything moves it
	self.fullScale = model:GetScale()
	local box, size = model:GetBoundingBox()
	self.toPivot = box:ToObjectSpace(model:GetPivot())
	self.size = size
	self.looks = looksOf(model)

	-- Where it ends, its middle, kept relative to the torso
	self.toCenter = frame.CFrame:Inverse() * carried * self.toPivot:Inverse()

	-- Where it starts: the stand, exactly as it shows there, a smaller one
	-- (the tycoon's archer tower) growing to its real size on the way
	local standBox, standSize = stand:GetBoundingBox()
	self.start = standBox
	local standScale = stand:GetScale()
	self.startScale = if standScale > 0 and self.fullScale > 0 then standScale / self.fullScale else 1

	-- How long it flies, and how high
	local target = frame.CFrame * self.toCenter
	local distance = (target.Position - standBox.Position).Magnitude
	local flight = math.clamp(FLIGHT_BASE + distance * FLIGHT_PER_STUD, FLIGHT_MIN, FLIGHT_MAX)
	self.landAt = LIFT_TIME + flight
	self.settleAt = self.landAt + CATCH_TIME
	self.flight = flight

	-- The carrier looking through their own eyes: the view follows it in
	self.firstPerson = player == LocalPlayer and not isThirdPerson()
	self.materialize = options.materialize == true
	local camera = workspace.CurrentCamera
	if self.firstPerson and camera and camera.CameraType ~= Enum.CameraType.Scriptable then
		self.view = {
			-- How far it is turned off where the player looks, now and as laid
			-- on the camera last frame
			-- Turned for them, as laid on last frame
			yaw = 0,
			pitch = 0,
			-- Where they looked when it began, what they have turned it by
			-- since (before its limits), and where it was last laid on
			startPitch = nil,
			startYaw = nil,
			rawPitch = 0,
			rawYaw = 0,
			-- What the view is nudged by, sprung (Spr drives instances)
			nudgePitch = Instance.new("NumberValue"),
			nudgeYaw = Instance.new("NumberValue"),
			lastPitch = nil,
			lastYaw = nil,
			heading = nil,
			lastAt = nil,
		}
	end

	self.arc = math.clamp(ARC_BASE + distance * ARC_PER_STUD, ARC_BASE, ARC_MAX)
		* (if self.firstPerson then FIRST_PERSON_ARC else 1)

	-- Tipped toward the carrier as it is pulled
	local toward = flat(frame.Position - standBox.Position)
	toward = if toward.Magnitude > 1e-3 then toward.Unit else Vector3.zAxis
	self.tiltAxis = Vector3.yAxis:Cross(toward).Unit

	if rig then
		self:_buildPose(standBox.Position)
	end

	-- Up off the stand, exactly where it stood
	self:_place(standBox, self.startScale)
	if self.materialize then
		self:_setLayer(MATERIALIZE)
	end

	-- The puff off the stand, the glow, and the streak behind it -- and its
	-- sound, as it starts to lift: it runs on through the flight to the hands
	upgradeEffects.impact(standBox.Position - Vector3.new(0, standSize.Y * 0.5, 0), standSize, DUST_COLOR)
	self.unglow = upgradeEffects.glow(model)
	self:_addTrail()
	shared("SoundController"):Play("Equip", standBox.Position, { gap = 0.1 })

	-- The arms, last: once taken they must be handed back, and nothing after
	-- this can fail on the way
	if rig then
		self:_takeArms()
	end

	return self
end

-- The keys of this pickup's pose: its times depend on how far it flies, its
-- reach on where the stand is
function Pickup:_buildPose(standCenter: Vector3)
	local rig = self.rig

	-- Toward the stand: round from the hips, the head the rest of the way, and
	-- up or down at it from the shoulders
	local yaw = turnToward(rig.root, standCenter)
	local twist = math.clamp(yaw * REACH_TWIST_SHARE, -REACH_TWIST_MAX, REACH_TWIST_MAX)
	local look = math.clamp(yaw - twist, -REACH_LOOK_MAX, REACH_LOOK_MAX)
	local shoulder = rig.torso.Position + rig.torso.CFrame.UpVector * (rig.torso.Size.Y * 0.25)
	local across = flat(standCenter - shoulder).Magnitude
	local elevation = math.atan2(standCenter.Y - shoulder.Y, math.max(across, 1e-3))
	local reachArm = math.clamp(math.pi * 0.5 + elevation, REACH_ARM_MIN, REACH_ARM_MAX)
	local pitch = math.clamp(elevation, -REACH_PITCH_MAX, REACH_PITCH_MAX)

	-- Seen through the carrier's own eyes, the head and the torso turn less
	local body = if self.firstPerson then FIRST_PERSON_BODY else 1
	twist *= body
	look *= body
	pitch *= body
	local watch = WATCH_PITCH * body
	local nod = GIVE_NOD * body

	local landAt = self.landAt
	local function key(t, ease, values)
		values.t = t
		values.ease = ease
		for _, field in FIELDS do
			values[field] = values[field] or 0
		end
		return values
	end

	self.keys = {
		-- Where the arms are when they are taken (_takeArms)
		key(0, smoothstep, {}),
		-- Reaching out to it as it lifts
		key(LIFT_TIME, smoothstep, {
			arm = reachArm,
			converge = REACH_CONVERGE,
			lift = REACH_LIFT,
			lean = REACH_LEAN * body,
			front = REACH_STEP,
			back = -REACH_STEP * 0.7,
			head = pitch,
			look = look,
			twist = twist,
		}),
		-- Pulling it in, the arms on their way up
		key(LIFT_TIME + self.flight * 0.5, smoothstep, {
			arm = 0.8 * math.pi,
			converge = REACH_CONVERGE * 0.35,
			lift = 0.3,
			lean = -0.02 * body,
			front = REACH_STEP * 0.5,
			back = -REACH_STEP * 0.35,
			head = watch * 0.7,
			look = look * 0.3,
			twist = twist * 0.3,
		}),
		-- Up to meet it
		key(landAt, easeOutCubic, { arm = math.pi, lift = CARRY_LIFT, lean = WATCH_LEAN * body, head = watch }),
		-- The give
		key(landAt + GIVE_TIME, easeOutQuad, {
			arm = math.pi,
			inward = 0.04,
			lift = CARRY_LIFT - GIVE,
			lean = GIVE_LEAN * body,
			front = GIVE_FRONT,
			back = GIVE_BACK,
			head = nod,
		}),
		-- Settled: carrying it, exactly as CarryPoseController holds it
		key(self.settleAt, smoothstep, { arm = math.pi, lift = CARRY_LIFT }),
	}
end

--[=[
	The arms, taken from CarryPoseController. It may have begun raising them
	already -- the carry started on the server a moment ago -- so the pose
	starts from exactly where and how strongly it held them.
]=]
function Pickup:_takeArms()
	local was = CarryPoseController:Suspend(self.rig.character, true)
	local first = self.keys[1]
	first.arm = was * math.pi
	first.lift = CARRY_LIFT * clamp01((was - 0.5) / 0.5)
	self.armFrom = smoothstep(math.min(was / 0.5, 1))
	self.armsTaken = true
end

-- Stands the model with its middle at `center`, at `scale` of its real size
function Pickup:_place(center: CFrame, scale: number)
	local model = self.model
	if math.abs(scale - self.scale) > 1e-3 then
		model:ScaleTo(self.fullScale * math.max(scale, 0.05))
		self.scale = scale
	end
	self.center = center
	model:PivotTo(center * CFrame.new(self.toPivot.Position * scale) * self.toPivot.Rotation)
end

-- See-through on this screen alone, every part as one
function Pickup:_setLayer(amount: number)
	if math.abs(amount - self.layer) < 1e-3 then
		return
	end
	self.layer = amount
	for _, look in self.looks do
		look.LocalTransparencyModifier = amount
	end
end

--[=[
	The streak: two attachments close round its middle, so it draws a ribbon
	along the path rather than a fan of the whole model turning. Taken off it
	again before it is carried.
]=]
function Pickup:_addTrail()
	local model = self.model
	local primary = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
	if not primary then
		return
	end
	local middle = primary.CFrame:PointToObjectSpace(model:GetBoundingBox().Position)
	local a0 = Instance.new("Attachment")
	a0.Name = "PickupTrail0"
	a0.Position = middle + Vector3.new(0, 0.25, 0)
	a0.Parent = primary
	local a1 = Instance.new("Attachment")
	a1.Name = "PickupTrail1"
	a1.Position = middle - Vector3.new(0, 0.25, 0)
	a1.Parent = primary

	local width = math.clamp(math.min(self.size.X, self.size.Z) * TRAIL_SHARE, TRAIL_MIN, TRAIL_MAX)
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = TRAIL_LIFE
	trail.LightEmission = 0.5
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(TRAIL_COLOR)
	trail.Transparency = NumberSequence.new(0.5, 1)
	-- Its width is the gap between the attachments (0.5), scaled to the one
	-- wanted, and thinning to its tail
	trail.WidthScale = NumberSequence.new(width / 0.5, 0.15)
	trail.MinLength = 0.05
	trail.Parent = primary
	self.trail = { a0, a1, trail }
end

function Pickup:_removeTrail()
	if self.trail then
		for _, instance in self.trail do
			instance:Destroy()
		end
		self.trail = nil
	end
end

-- Its middle where it ends, now: on the torso, sunk with the hands by `give`
function Pickup:_target(give: number): CFrame
	return self.frame.CFrame * CFrame.new(0, give, 0) * self.toCenter
end

-- The defence this frame (Heartbeat, once the pose has moved the torso): true
-- while it has still to land
function Pickup:stepModel(now: number): boolean
	if self.landed then
		return false
	end
	local model = self.model
	if not model.Parent or not self.frame.Parent then
		return false
	end
	local t = now - self.startedAt

	if t < LIFT_TIME then
		-- Up off the stand, overshooting a touch, tipping toward the carrier
		-- and swelling as it goes
		local u = t / LIFT_TIME
		local rise = LIFT_RISE * easeOutBack(u)
		local tilt = CFrame.fromAxisAngle(self.tiltAxis, LIFT_TILT * smoothstep(u))
		self:_place(
			CFrame.new(self.start.Position + Vector3.yAxis * rise) * tilt * self.start.Rotation,
			self.startScale * (1 + LIFT_POP * math.sin(math.pi * u))
		)
		if self.materialize then
			self:_setLayer(MATERIALIZE * (1 - smoothstep(u)))
		end
		return true
	end

	if t < self.landAt then
		-- The arc to the hands, wherever they have got to: picking up speed as
		-- it comes, righting itself and growing to its real size
		local x = (t - LIFT_TIME) / self.flight
		local s = 0.5 * x * x + 0.5 * smoothstep(x)
		local from = self.start.Position + Vector3.yAxis * LIFT_RISE
		local target = self:_target(0)
		local to = target.Position
		local apex = math.max(from.Y, to.Y) + self.arc
		local control = Vector3.new((from.X + to.X) * 0.5, 2 * apex - (from.Y + to.Y) * 0.5, (from.Z + to.Z) * 0.5)
		local v = 1 - s
		local position = from * (v * v) + control * (2 * v * s) + to * (s * s)

		local turned = self.start.Rotation:Lerp(target.Rotation, smoothstep(x))
		local tilt = CFrame.fromAxisAngle(self.tiltAxis, LIFT_TILT * (1 - smoothstep(x)))
		self:_place(CFrame.new(position) * tilt * turned, self.startScale + (1 - self.startScale) * smoothstep(x))

		if self.firstPerson then
			self:_setLayer(FIRST_PERSON_FADE * smoothstep((x - 0.55) / 0.45))
			-- The glow off before it reaches the eyes
			if x > 0.5 and self.unglow then
				self.unglow()
				self.unglow = nil
			end
		elseif self.materialize then
			self:_setLayer(0)
		end
		return true
	end

	if not self.caught then
		self:_catch()
	end

	if t < self.settleAt then
		-- In the hands: sinking with them as they give, squashing and
		-- bouncing back
		local c = t - self.landAt
		local give = if self.rig then (self.pose.lift or CARRY_LIFT) - CARRY_LIFT else 0
		local squash = 1 - CATCH_SQUASH * math.exp(-c * CATCH_DAMPING) * math.cos(c * CATCH_FREQUENCY)
		self:_place(self:_target(give), squash)
		if self.firstPerson then
			self:_setLayer(FIRST_PERSON_FADE * (1 - smoothstep(c / CATCH_TIME)))
		end
		return true
	end

	-- Landed: exactly where it is carried, its real size, solid, and handed
	-- over to be welded there
	self.landed = true
	model:ScaleTo(self.fullScale)
	self.scale = 1
	self:_place(self:_target(0), 1)
	self:_setLayer(0)
	self:_removeTrail()
	local pivot = model:GetPivot()
	task.spawn(self.onLanded, pivot)
	return false
end

-- The moment it reaches the hands
function Pickup:_catch()
	self.caught = true
	if self.unglow then
		self.unglow()
		self.unglow = nil
	end
	if self.trail then
		self.trail[3].Enabled = false
	end

	local target = self:_target(0)
	sparkle(target.Position - Vector3.yAxis * (self.size.Y * 0.5), math.max(self.size.X, self.size.Z))

	-- The carrier's view dips with the weight (stepView)
	if self.view then
		self.kickAt = os.clock()
	end
end

-- Where its middle is now, for the view to watch: nil once it is gone
function Pickup:_watchPoint(): Vector3?
	if not self.model.Parent then
		return nil
	end
	if self.landed then
		return (self.model:GetPivot() * self.toPivot:Inverse()).Position
	end
	return if self.center then self.center.Position else nil
end

-- Where the eye is: just in front of the head, where FpsCamera puts it in
-- first person
function Pickup:_eye(camera: Camera): Vector3
	local character = self.player.Character
	local head = character and character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return (head.CFrame * CFrame.new(0, head.Size.Y / 2.5, -1)).Position
	end
	return camera.CFrame.Position
end

--[=[
	The carrier's view this frame (after the camera scripts), in first person:
	turned onto it as it lifts off the stand, kept on it as it flies in and
	looking up at it as it comes over the head, held there while it settles
	-- dipping as it lands in the hands -- then eased back to where the player
	was looking. Their mouse still nudges it, within limits (NUDGE_YAW). True
	while any of it is left.
]=]
function Pickup:stepView(now: number): boolean
	local view = self.view
	local camera = workspace.CurrentCamera
	if not view or view.done or not camera then
		return false
	end
	-- Zoomed out, or the camera taken over: nothing to follow it with
	if isThirdPerson() or camera.CameraType == Enum.CameraType.Scriptable then
		self:_endView()
		return false
	end

	local t = now - self.startedAt
	local dt = if view.lastAt then now - view.lastAt else 0
	view.lastAt = now

	-- Where the player was looking when it began, and what they have turned
	-- it by since -- what the camera scripts moved it by since this last laid
	-- it on -- kept within its limits
	local pitchNow, yawNow = camera.CFrame:ToOrientation()
	if not view.startPitch then
		view.startPitch, view.startYaw = pitchNow, yawNow
		view.lastPitch, view.lastYaw = pitchNow, yawNow
	end
	local yawMoved = (yawNow - view.lastYaw + math.pi) % (2 * math.pi) - math.pi
	view.rawPitch = math.clamp(view.rawPitch + (pitchNow - view.lastPitch), -NUDGE_STRETCH * NUDGE_PITCH, NUDGE_STRETCH * NUDGE_PITCH)
	view.rawYaw = math.clamp(view.rawYaw + yawMoved, -NUDGE_STRETCH * NUDGE_YAW, NUDGE_STRETCH * NUDGE_YAW)

	-- Pulled past a limit, it is drawn back to it once let go -- and once the
	-- mouse is still, back to the middle altogether...
	local keep = math.exp(-NUDGE_RETURN * dt)
	view.rawPitch = pulledBack(view.rawPitch, NUDGE_PITCH, keep)
	view.rawYaw = pulledBack(view.rawYaw, NUDGE_YAW, keep)
	if math.abs(pitchNow - view.lastPitch) + math.abs(yawMoved) > NUDGE_STILL then
		view.movedAt = now
	end
	if not view.movedAt or now - view.movedAt > NUDGE_SETTLE then
		local back = math.exp(-NUDGE_CENTER * dt)
		view.rawPitch *= back
		view.rawYaw *= back
	end

	-- ...and the view hangs off all of it on a stiff spring, with no bounce:
	-- close behind the mouse inside the limits, giving only a little past them
	Spr.target(view.nudgePitch, NUDGE_DAMPING, NUDGE_FREQUENCY, { Value = stretched(view.rawPitch, NUDGE_PITCH) })
	Spr.target(view.nudgeYaw, NUDGE_DAMPING, NUDGE_FREQUENCY, { Value = stretched(view.rawYaw, NUDGE_YAW) })
	local nudgePitch = view.nudgePitch.Value
	local nudgeYaw = view.nudgeYaw.Value
	local basePitch, baseYaw = view.startPitch, view.startYaw

	-- How far onto it: in as it lifts off, all the way until it has settled
	-- and a moment more, then out again -- sooner if it went before it landed
	local endAt = (self.cutAt or self.settleAt) + FOLLOW_HOLD
	local weight = smoothstep(t / FOLLOW_IN) * (1 - smoothstep((t - endAt) / FOLLOW_OUT))

	local wantYaw, wantPitch = 0, 0
	local watched = self:_watchPoint()
	if watched and weight > 0 then
		local toward = watched - self:_eye(camera)
		local across = flat(toward)

		-- Turned with it while it is still out in front; held once it is on
		-- its way over the head, and kept held
		local progress = (t - LIFT_TIME) / self.flight
		if progress >= HEADING_HOLD or self.caught or across.Magnitude <= OVERHEAD_REACH then
			view.headingHeld = true
		end
		if not view.headingHeld or not view.heading then
			if across.Magnitude > 1e-3 then
				view.heading = math.atan2(-across.X, -across.Z)
			end
		end
		local heading = view.heading or baseYaw
		local ahead = across:Dot(Vector3.new(-math.sin(heading), 0, -math.cos(heading)))
		local pitch = if ahead > 1e-3 then math.atan2(toward.Y, ahead) else LOOK_UP_MAX
		pitch = math.min(pitch, LOOK_UP_MAX)

		wantYaw = ((heading - baseYaw + math.pi) % (2 * math.pi) - math.pi) * weight
		wantPitch = (pitch - basePitch) * weight
	end

	-- Kept up with closely, rather than jumped to
	local follow = 1 - math.exp(-FOLLOW_RATE * dt)
	view.yaw += (wantYaw - view.yaw) * follow
	view.pitch += (wantPitch - view.pitch) * follow

	-- The dip as it lands in the hands
	local dip = 0
	local dipping = false
	if self.kickAt then
		local c = now - self.kickAt
		dip = KICK_ANGLE * (smoothstep(c / KICK_IN) - smoothstep((c - KICK_IN) / KICK_OUT))
		dipping = c < KICK_IN + KICK_OUT
	end

	-- On its way back down, turning left and right is the player's own again:
	-- the heading is left where it is, and only the look up eases back
	if t >= endAt and not view.yawFree then
		view.yawFree = true
		Spr.stop(view.nudgeYaw)
	end

	-- Turned for them, plus their own nudge on top
	local pitch = math.clamp(basePitch + view.pitch + nudgePitch - dip, -1.4, 1.4)
	local yaw = if view.yawFree then yawNow else baseYaw + view.yaw + nudgeYaw
	camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.fromOrientation(pitch, yaw, 0)
	view.lastPitch, view.lastYaw = pitch, yaw

	-- All but back where the player looks: the rest is theirs, from right here
	if view.yawFree and math.abs(view.pitch) < FREE_PITCH and not dipping then
		view.yaw, view.pitch = 0, 0
		self:_endView()
		return false
	end
	return true
end

-- The view let go of. Cut short, it is put back where the player was looking,
-- nudge and all, rather than left turned wherever it had got to.
function Pickup:_endView()
	local view = self.view
	if not view or view.done then
		return
	end
	view.done = true
	for _, value in { view.nudgePitch, view.nudgeYaw } do
		Spr.stop(value)
		value:Destroy()
	end
	local camera = workspace.CurrentCamera
	if not (camera and view.startPitch) or isThirdPerson() then
		return
	end
	if math.abs(view.yaw) > 2e-3 or math.abs(view.pitch) > 2e-3 then
		local pitch, yaw = camera.CFrame:ToOrientation()
		camera.CFrame = CFrame.new(camera.CFrame.Position)
			* CFrame.fromOrientation(math.clamp(pitch - view.pitch, -1.4, 1.4), yaw - view.yaw, 0)
	end
	view.yaw, view.pitch = 0, 0
end

-- The body this frame (Stepped, after the animations): true while it still
-- has the body
function Pickup:stepPose(now: number): boolean
	local rig = self.rig
	if not rig or self.poseDone then
		return false
	end
	local t = now - self.startedAt
	if not rig.character.Parent or not rig.torso.Parent then
		self:_releaseArms()
		self.poseDone = true
		return false
	end
	-- Its defence gone before it landed -- dropped, placed or lost: the arms
	-- go back from wherever they are, and the rest eases out from here
	if not self.model.Parent and not self.landed and not self.cutAt then
		self:_releaseArms()
		self.cutAt = math.min(t, self.settleAt)
	end
	local endAt = self.cutAt or self.settleAt
	if t >= endAt + BLEND_OUT then
		self:_releaseArms()
		self.poseDone = true
		return false
	end

	local pose = poseAt(self.keys, math.min(t, endAt), self.pose)

	local out = 1 - smoothstep((t - endAt) / BLEND_OUT)
	local bodyWeight = smoothstep(t / BLEND_IN) * out
	local speed = flat(rig.root.AssemblyLinearVelocity).Magnitude
	local legWeight = bodyWeight * (1 - clamp01((speed - 1) / (LEGS_FREE_SPEED - 1)))

	-- The arms from where CarryPoseController had them to fully this pose's.
	-- Once settled in its carrying pose they are posed one last time and
	-- handed back: whichever of the two runs first next frame, they are held
	-- the same.
	local armWeight = if self.armsBack then 0 else self.armFrom + (1 - self.armFrom) * smoothstep(t / BLEND_IN)

	applyPose(rig, pose, bodyWeight, armWeight, legWeight)
	if t >= self.settleAt then
		self:_releaseArms(1)
	end
	return true
end

-- The arms back to CarryPoseController, `level` along its swing (1, overhead)
-- -- or from about where this pose has them
function Pickup:_releaseArms(level: number?)
	if self.armsBack or not self.rig or not self.armsTaken then
		return
	end
	self.armsBack = true
	local at = level or clamp01((self.pose.arm or 0) / math.pi)
	CarryPoseController:Suspend(self.rig.character, false, at)
end

-- Everything this pickup still holds, let go
function Pickup:destroy()
	self:_releaseArms()
	self:_removeTrail()
	if self.unglow then
		self.unglow()
		self.unglow = nil
	end
	if not self.landed and self.model.Parent then
		self:_setLayer(0)
	end
	-- The view put back, if it was still turned
	self:_endView()
end

--------------------------------------------------------------------------------
-- Running them

-- The carrier's view, after the camera scripts
local function viewAll()
	local now = os.clock()
	local playing = false
	for _, pickup in pickups do
		if pickup.view and not pickup.view.done then
			local ok, more = pcall(pickup.stepView, pickup, now)
			if not ok then
				warn("[playPickup]", more)
				pcall(pickup._endView, pickup)
			elseif more then
				playing = true
			end
		end
	end
	if not playing and viewBound then
		viewBound = false
		RunService:UnbindFromRenderStep(VIEW_BIND)
	end
end

local function disconnectIfIdle()
	if #pickups > 0 then
		return
	end
	if stepped then
		stepped:Disconnect()
		stepped = nil
	end
	if heartbeat then
		heartbeat:Disconnect()
		heartbeat = nil
	end
end

-- The bodies, after the animations have posed them this frame
local function poseAll()
	local now = os.clock()
	for _, pickup in pickups do
		local ok, problem = pcall(pickup.stepPose, pickup, now)
		if not ok then
			warn("[playPickup]", problem)
			pickup.poseDone = true
			pcall(pickup._releaseArms, pickup)
		end
	end
end

-- The defences, once the poses have moved the bodies
local function stepAll()
	local now = os.clock()
	for index = #pickups, 1, -1 do
		local pickup = pickups[index]
		local ok, flying = pcall(pickup.stepModel, pickup, now)
		if not ok then
			warn("[playPickup]", flying)
		end
		local posing = ok and pickup.rig ~= nil and not pickup.poseDone
		local viewing = pickup.view ~= nil and not pickup.view.done
		if not ok or not (flying or posing or viewing) then
			table.remove(pickups, index)
			pcall(pickup.destroy, pickup)
		end
	end
	disconnectIfIdle()
end

--[=[
	Flies `model` -- the carry, anchored, at its real size -- off `stand` to
	`player`'s hands over their head, and calls `options.onLanded` with where
	its pivot ends once it is there. `carried` is where its pivot would sit
	over their head right now; it is kept relative to them while it flies.

	Returns false, having done nothing, when there is no character to fly it
	to: the caller carries it as it would have anyway.
]=]
return function(player: Player, model: Model, stand: Model, carried: CFrame, options: Options): boolean
	local ok, pickup = pcall(Pickup.new, player, model, stand, carried, options)
	if not ok then
		warn("[playPickup] could not play the pickup:", pickup)
		return false
	end
	if not pickup then
		return false
	end

	table.insert(pickups, pickup)
	if pickup.view and not viewBound then
		viewBound = true
		RunService:BindToRenderStep(VIEW_BIND, VIEW_PRIORITY, Profiler.wrap("Anim.Pickup view", viewAll))
	end
	if not stepped then
		stepped = RunService.Stepped:Connect(Profiler.wrap("Anim.Pickup pose", poseAll))
	end
	if not heartbeat then
		heartbeat = RunService.Heartbeat:Connect(Profiler.wrap("Anim.Pickup step", stepAll))
	end
	return true
end
