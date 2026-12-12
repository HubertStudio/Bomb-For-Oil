--!nonstrict

--[=[
	Bones ground at the grinding machine, as every client sees it: the grinder
	pulls a sack of bones (Assets.Bones.BoneSack) out into both hands, turns to
	the machine and heaves it into the machine's mouth -- the BoneAtt
	attachment in it -- where it is chewed up and paid out.

	  Pull     the sack pops into the hands, held in front at the belly, the
	           arms coming up under its weight -- played the moment the local
	           player triggers the prompt, before the server has answered
	  Turn     the body turns on the spot to face the machine, feet shuffling
	  Heave    once the server agrees: down into a scoop, bending over it,
	           then up and out with the whole body, let go as the arms come
	           up past the chest
	  Flight   a lob into the mouth, end over end, a streak behind it and a
	           couple of bones rattling out of it
	  Grind    it lands in the mouth with a gulp and is chewed: it shakes,
	           turns and sinks out of sight, bones and dust spray out, sparks
	           fly, and the machine rumbles
	  Cash     gold coins burst out, a gold ring runs across the ground round
	           the machine, the machine flashes and gulps, and the grinder
	           sees what it paid float up off it ("+$45")

	The body is posed by hand on the R6 rig, as BarrelSell poses a barrel
	throw: every Motor6D's Transform laid over what the animations gave it this
	frame, the legs turned back against the lean so the feet stay put, the
	arms taken from CarryPoseController for the length of it. The sack sits
	between the hands -- the arms turned in or out to meet its sides, however
	wide it is -- and goes where they go.

	First person -- the grinder's own view -- is played for the camera: a pair
	of arms dressed as the player's own (as BarrelSell's) hold the sack at the
	bottom of the view, the view turns onto the machine's mouth, and the heave
	sends the sack up out of the hands and into it, the view following it in
	and shaking with the machine, then easing back to wherever the player was
	looking. Their mouse still nudges it, within springy limits, as it does
	the defence pickup's view (playPickup).

	Which grinds happen: the local player's own from the prompt -- windUp, then
	confirm or refuse once the server answers -- and anyone else's from their
	bones all going at once near the machine (play): a grind spends all but a
	cent's worth of them. GrindingMachineController tells it both.

	Everything is local, anchored and moved by hand. The machine is only ever
	shaken and swollen about where it stands, and put back exactly.

	The same throw sells bones at the last train's BonesSell platform (the
	user, 12-02: "use the actual grinding machine animations and the new
	stacking system for barrels to sell bones"): given `onto` -- { slot =
	() -> (CFrame?, number?), the sack's place on the train and its size
	there; onLanded = (Model) -> (), handed the sack } -- the sack is pulled,
	turned to and heaved as at the machine, but lobbed onto its slot, landing
	upright there at its size, the money coming out of it as it lands -- and
	it stays: handed over (TrainCargoController), never chewed.
]=]

local ContentProvider = game:GetService("ContentProvider")
local Profiler = shared("Profiler")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local CarryPoseController = shared("CarryPoseController")
local PromptConfig = shared("PromptConfig")
local Spr = shared("Spr")
local UpgradeLock = shared("UpgradeLock")
local isThirdPerson = shared("isThirdPerson")

local LocalPlayer = Players.LocalPlayer

local BoneGrind = {}

--------------------------------------------------------------------------------
-- What it is made of

-- The sack: Assets.Bones.BoneSack, a model or a single part
local BONES_FOLDER = "Bones"
local SACK_NAME = "BoneSack"

-- What the machine spits out as it chews: the bone a zombie drops
-- (Assets.Bones.BoneModel), made small
local BONE_NAME = "BoneModel"

-- Where in the machine the sack ends up: an Attachment of this name anywhere
-- in it. A machine without one takes it in at the top of its middle.
local MOUTH_NAME = "BoneAtt"

-- The machine's level-up holds this lock while it swaps models
-- (GrindingMachineController): the machine is not shaken meanwhile
local SWAP_LOCK = "UpgradeGrindingMachine"

-- How near the machine someone has to be for their bones all going at once to
-- be a grind: the prompt's reach, and a little over
local GRIND_REACH = PromptConfig.MaxDistance + 12

local FOLDER_NAME = "BoneGrinds"

--------------------------------------------------------------------------------
-- The timeline

--[=[
	The sack pops into the hands over POP_TIME, and the arms settle under its
	weight over SETTLE_TIME. It is held HOLD_MIN in all, at least -- longer
	while the server has still to answer the local player, though never more
	than MAX_WAIT -- then heaved: down into the scoop over SCOOP_TIME, up over
	HEAVE_TIME, let go as the arms pass RELEASE_ARM, and followed through over
	FOLLOW_TIME. A grind the server refuses is put away over PUT_AWAY_TIME.

	It is let go as the arms pass straight out in front, where the hands are
	moving straight up: it carries on up at the same speed, and the lob only
	adds its way forward. Any later and the hands are already curling back
	toward the face as it leaves them.
]=]
local POP_TIME = 0.16
local SETTLE_TIME = 0.14
local HOLD_MIN = 0.32
local MAX_WAIT = 3
local SCOOP_TIME = 0.17
local HEAVE_TIME = 0.13
local RELEASE_ARM = 0.5 * math.pi
local FOLLOW_TIME = 0.22
local PUT_AWAY_TIME = 0.2

-- The sack popping in grows from this share of its size, overshooting a touch
local POP_FROM = 0.4

-- The body easing in at the start, and every joint easing back to the
-- animations once the follow-through is over
local BLEND_IN = 0.08
local BLEND_OUT = 0.3

-- The turn to face the machine, while the sack is held: none for less than
-- TURN_FROM, otherwise longer the further round, within TURN_MAX; the feet
-- shuffle round with it
local TURN_FROM = math.rad(15)
local TURN_BASE = 0.1
local TURN_PER_RADIAN = 0.07
local TURN_MAX = 0.3
local TURN_STEP_FRONT = 0.2
local TURN_STEP_BACK = -0.16

-- Walking feet win over the stance: the legs are let go by this speed. The
-- grinder's real facing is only turned while they stand still enough.
local LEGS_FREE_SPEED = 7
local STILL_SPEED = 1.5

--------------------------------------------------------------------------------
-- The body

--[=[
	The pose, in radians -- the fields playThrow poses a throw with:

	  arm       the arms' swing about the shoulders: 0 hanging, pi/2 out in
	            front, pi straight up
	  converge  the arms turned in toward each other (out, negative)
	  inward    the arms leaning in toward each other overhead
	  lift      the arms raised along the torso, in studs
	  lean      the torso about the hips: forward is positive
	  front     the front (left) leg's swing, forward positive -- a step
	  back      the back (right) leg's swing, back negative
	  head      the head nodding: looking up is positive

	The arms are turned in (or out) to meet the sack's sides -- the grip,
	worked out from how wide it is -- and `converge` below is on top of that,
	for as long as the hands hold it.
]=]
local FIELDS = { "arm", "converge", "inward", "lift", "lean", "front", "back", "head" }

-- Hanging, about where the animations have the arms when it starts
local REST_POSE = { arm = 0.05 * math.pi }
-- Up under it as it pops in, past where they hold it...
local POP_POSE = { arm = 0.43 * math.pi, lean = -0.05, head = 0.06 }
-- ...and settled under its weight, held in front at the belly
local HOLD_POSE = { arm = 0.36 * math.pi, lean = 0.03, head = -0.02 }
-- Down into the scoop: bent over it, a step in, looking down at it
local SCOOP_POSE = { arm = 0.28 * math.pi, converge = 0.04, lean = 0.28, front = 0.24, back = -0.24, head = -0.12 }
-- Heaved: the arms up past the head, the body thrown back into it
local HEAVE_POSE = { arm = 0.88 * math.pi, lean = -0.14, front = 0.12, back = -0.08, head = 0.28 }
-- Followed through: the hands open (no grip), the head up after it (WATCH,
-- from where it flies to, within limits)
local FOLLOW_POSE = { arm = 0.78 * math.pi, lean = -0.06, front = 0.1, back = -0.06, head = 0.2 }
local WATCH_MIN, WATCH_MAX = -0.1, 0.45

-- Through the grinder's own eyes the body heaves just the same, but leans,
-- steps and nods this much of it: the camera sits on the head
local FIRST_PERSON_BODY = { lean = 0.5, front = 0.6, back = 0.6, head = 0.25 }

-- The grip: the arms turned in by however much puts the hands GRIP_SQUEEZE
-- into the sack's sides, within GRIP_MIN and GRIP_MAX
local GRIP_SQUEEZE = 0.15
local GRIP_MIN, GRIP_MAX = -0.3, 0.5

-- Where the sack sits as the hands hold it: its middle HOLD_BELOW under them
-- and HOLD_OUT out past them, never nearer the chest than HOLD_CLEAR, its top
-- tipped back against the chest by HOLD_TILT
local HOLD_BELOW = 0.3
local HOLD_OUT = 0.15
local HOLD_CLEAR = 0.08
local HOLD_TILT = 0.12

-- The sack held this much higher than that while it is held -- in the view
-- as well -- and let down again over the scoop, so the heave goes as ever
local HOLD_RAISE = 2

-- How much of the hands' tip the sack takes with it. Held rigidly, it would
-- swing right over with the arms.
local TILT_SHARE = 0.3

--------------------------------------------------------------------------------
-- The flight

-- Longer the further it goes, within limits, and rising this much over the
-- higher of its two ends: a lob, so it drops into the mouth from above
local FLIGHT_BASE = 0.3
local FLIGHT_PER_STUD = 1 / 42
local FLIGHT_MIN = 0.32
local FLIGHT_MAX = 0.8
local ARC_BASE = 1.5
local ARC_PER_STUD = 0.1
local ARC_MAX = 4.5

-- Further than this it turns once end over end on the way; nearer, it only
-- rights itself
local TUMBLE_FROM = 6

-- The swell as it leaves the hands, and the bones rattling out of it
local LAUNCH_POP = 0.06
local SPILL = 2

-- The streak behind it, and the puff of dust off the hands as it goes
local TRAIL_COLOR = Color3.fromRGB(255, 246, 225)
local TRAIL_LIFE = 0.16
local TRAIL_SHARE = 0.3
local TRAIL_MIN, TRAIL_MAX = 0.3, 1.2
local PUFF = 8

--------------------------------------------------------------------------------
-- The grind

--[=[
	In the mouth it is chewed for GRIND_TIME: it swells by GULP_SWELL as it
	lands (over GULP_SHARE of the time), then shrinks away to nothing as it
	sinks GRIND_SINK of its own height, shaking (GRIND_SHAKE studs, GRIND_JITTER
	radians, at GRIND_NOISE), turning (GRIND_SPIN) and pulsing as it is bitten
	(CHEW, at CHEW_SPEED).
]=]
local GRIND_TIME = 0.6
local GULP_SHARE = 0.12
local GULP_SWELL = 0.12
local GRIND_SINK = 0.9
local GRIND_SHAKE = 0.09
local GRIND_JITTER = math.rad(10)
local GRIND_NOISE = 26
local GRIND_SPIN = math.rad(220)
local CHEW = 0.06
local CHEW_SPEED = 38

-- The bones it spits out: how many (over CHIPS_OVER of the grind), how small,
-- how they fly and how long they last. White blocks, without a bone to copy.
local CHIPS = 9
local CHIPS_OVER = 0.75
local CHIP_SCALE = 0.28
local CHIP_UP_MIN, CHIP_UP_MAX = 11, 17
local CHIP_OUT_MIN, CHIP_OUT_MAX = 2.5, 5.5
local CHIP_GRAVITY = 60
local CHIP_LIFE = 0.7
local CHIP_SPIN_MIN, CHIP_SPIN_MAX = math.rad(540), math.rad(1080)
local CHIP_COLOR = Color3.fromRGB(240, 232, 214)
local CHIP_SIZE = Vector3.new(0.9, 0.24, 0.24)

-- Dust and sparks out of the mouth while it chews, every DUST_EVERY
local DUST_COLOR = Color3.fromRGB(236, 226, 205)
local DUST_EVERY = 0.05
local DUST_PER = 3
local SPARK_COLOR = Color3.fromRGB(255, 186, 84)
local SPARKS_PER = 4
local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"

-- The machine: shaking this far and tipping this much while it chews, and
-- swelling by MACHINE_GULP as the sack goes in and MACHINE_POP as the money
-- comes out, springing back over MACHINE_PULSE_TIME. A bone-white flash as it
-- takes the sack.
local RUMBLE = 0.06
local RUMBLE_TILT = math.rad(0.8)
local RUMBLE_SPEED = 30
local MACHINE_GULP = 0.035
local MACHINE_POP = 0.05
local MACHINE_PULSE_TIME = 0.32
local GULP_FLASH = Color3.fromRGB(255, 248, 230)
local GULP_FLASH_TIME = 0.25

--------------------------------------------------------------------------------
-- The money

-- The coins: how many, how they fly, and how they look
local COINS = 14
local COIN_UP_MIN, COIN_UP_MAX = 14, 21
local COIN_OUT_MIN, COIN_OUT_MAX = 3, 6
local COIN_GRAVITY = 75
local COIN_LIFE = 0.85
local COIN_SPIN_MIN, COIN_SPIN_MAX = math.rad(720), math.rad(1440)
local COIN_SIZE = 0.55
local COIN_THICKNESS = 0.08
local COIN_COLOR = Color3.fromRGB(255, 198, 48)

-- The ring round the machine's foot (from RING_FROM to RING_TO of its
-- footprint), the gold flash on it, the light, and the sparkles
local GOLD = Color3.fromRGB(255, 205, 80)
local RING_TIME = 0.5
local RING_FROM, RING_TO = 0.8, 2
local FLASH_TIME = 0.4
local LIGHT_BRIGHTNESS = 5
local SPARKLES = 18

-- What it paid, over the mouth, for the grinder: green like the other good
-- news (notifyInfo); how long it is up and how far it rises
local LABEL_COLOR = Color3.fromRGB(143, 232, 130)
local LABEL_STROKE = Color3.fromRGB(22, 72, 22)
local LABEL_TIME = 1.2
local LABEL_RISE = 3
local LABEL_ABOVE = 1.5

--------------------------------------------------------------------------------
-- First person: the grinder's own view

-- The view's arms and sack are drawn VIEW_SCALE the size at VIEW_SCALE the
-- distance, which looks the same but keeps them clear of whatever is in
-- front. Points below are where they look to be, in studs from the camera:
-- right, up, back (forward is negative); the left arm is the right mirrored.
local VIEW_SCALE = 0.5

-- Where the sack is held: this far down and out, and more of each for a
-- bigger sack (HOLD_SIZE_SHARE of its height and depth) -- low, so the mouth
-- shows over it. It pops up into there from VIEW_POP_BELOW under it, dips
-- VIEW_SCOOP_BY down out of sight into the scoop, and is let go
-- VIEW_RELEASE_OUT out (and half its depth), VIEW_RELEASE_UP under the
-- middle of the view, on its way up.
local VIEW_HOLD_DOWN = 0.75
local VIEW_HOLD_OUT = 2.6
local VIEW_HOLD_SIZE_SHARE = 0.55
local VIEW_POP_BELOW = Vector3.new(0, -1.6, 0.4)
local VIEW_SCOOP_BY = Vector3.new(0, -1.1, 0.7)
local VIEW_RELEASE_UP = -0.45
local VIEW_RELEASE_OUT = 3.4
-- Stood close to the machine, it is let go short of the mouth instead --
-- VIEW_MOUTH_CLEAR short of it, never nearer the eye than
-- VIEW_RELEASE_NEAREST -- so it never starts out past the mouth and flies
-- back at the eye
local VIEW_MOUTH_CLEAR = 1
local VIEW_RELEASE_NEAREST = 1.6

-- The view is down in the scoop this share of the way through the body's, and
-- swings up from there for the rest, quickening (VIEW_HEAVE_EASE) to about
-- the speed it flies off at -- so it leaves the hands without a hitch
local VIEW_SCOOP_SHARE = 0.8
local VIEW_HEAVE_EASE = 1.25

-- How far it tips, its top toward the camera positive: held, down in the
-- scoop, and let go. A slow bob while it is held.
local VIEW_HOLD_TILT = 0.1
local VIEW_SCOOP_TILT = 0.35
local VIEW_RELEASE_TILT = -0.3
local VIEW_BOB = 0.04
local VIEW_BOB_SPEED = 6

-- How see-through it is in the view's hands, and how quickly it is solid
-- once let go
local VIEW_FADE = 0
local VIEW_FADE_BACK = 0.15

-- The view's arms: where they come up from (off the bottom corner, as
-- BarrelSell's do), where a hand holds the sack (out from its side, up, back
-- toward the camera), where they open to once it is gone, and where they go
-- out of sight -- up to take it over VIEW_CATCH, open VIEW_OPEN_TIME after
-- letting go and gone VIEW_GONE_TIME after
local VIEW_SHOULDER = Vector3.new(1.55, -2.6, -0.3)
local VIEW_REACH_FROM = Vector3.new(0, -0.6, -0.8)
local VIEW_GRIP = Vector3.new(0.1, 0.15, 0.25)
local VIEW_OPEN = Vector3.new(1.5, 0.4, -4.6)
local VIEW_GONE = Vector3.new(1.7, -3.9, -1.2)
local VIEW_ARM_WIDTH = 1
local VIEW_ARM_MIN = 2
local VIEW_CATCH = 0.2
local VIEW_OPEN_TIME = 0.12
local VIEW_GONE_TIME = 0.38

--[=[
	The view follows it all: onto the machine's mouth (AIM_ABOVE over it) as
	the sack comes out, FLIGHT_WATCH of the way onto the sack as it flies, and
	back onto the mouth while it chews -- eased in over FOLLOW_IN and kept up
	with at FOLLOW_RATE a second. The moment the money comes out (and what it
	paid shows) the view is the player's again, left looking where it is; only
	the last of the shake and the field of view play out on top. Put away, it
	eases back over FOLLOW_OUT to wherever the player was looking. It looks no
	further down or up than VIEW_PITCH_MIN and VIEW_PITCH_MAX.
]=]
local FOLLOW_IN = 0.3
local FOLLOW_RATE = 11
local FOLLOW_OUT = 0.45
local AIM_ABOVE = 0.4
local FLIGHT_WATCH = 0.55
local VIEW_PITCH_MIN = math.rad(-55)
local VIEW_PITCH_MAX = math.rad(60)

-- The camera's feel: { time, pitch (degrees, up positive), roll (degrees),
-- field of view (degrees added) }, eased between. The weight landing in the
-- hands, from the start; the heave, from when it starts -- down into the
-- scoop, kicking up as it goes.
local VIEW_POP_CAMERA = {
	{ 0.00, 0, 0, 0 },
	{ 0.07, -1.3, 0, -1 },
	{ 0.32, 0, 0, 0 },
}
local VIEW_THROW_CAMERA = {
	{ 0.00, 0, 0, 0 },
	{ 0.17, -2.5, -0.6, -2.5 },
	{ 0.29, 3.2, 1.2, 6 },
	{ 0.75, 0, 0, 0 },
}

-- It landing in the mouth: a jolt and a pinch of field of view (degrees). The
-- machine chewing: a rumble. The money coming out: a punch of field of view.
local VIEW_LAND_TIME = 0.2
local VIEW_LAND_SHAKE = 0.6
local VIEW_LAND_FOV = 1.5
local VIEW_RUMBLE = 0.35
local VIEW_RUMBLE_SPEED = 40
local VIEW_PAYOUT_FOV = 2.5
local VIEW_PAYOUT_TIME = 0.3

--[=[
	The player keeps a hand on the view while it is turned for them: their
	mouse still moves it, by up to NUDGE_YAW either way and NUDGE_PITCH up or
	down from where it is being turned to. The limits give like a spring
	rather than a wall: pushed past one, the view goes on a little further --
	NUDGE_GIVE of the limit at most -- and once let go it is drawn back to it
	at NUDGE_RETURN a second, hanging off the mouse on a stiff spring with no
	bounce (NUDGE_DAMPING, NUDGE_FREQUENCY). Mouse movement past NUDGE_STRETCH
	limits' worth is not even counted, and once the mouse is still it all goes
	back to the middle. The same as playPickup's and BarrelFill's.
]=]
local NUDGE_YAW = math.rad(14)
local NUDGE_PITCH = math.rad(10)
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

-- After the camera scripts (and the blaster's field of view, Camera + 2) for
-- the camera; after FpsCamera has put the camera at the head (1000) for the
-- arms and the sack, so they sit where the eye is
local VIEW_CAMERA_BIND = "BoneGrindCamera"
local VIEW_CAMERA_PRIORITY = Enum.RenderPriority.Camera.Value + 3
local VIEW_HANDS_BIND = "BoneGrindHands"
local VIEW_HANDS_PRIORITY = 1001

local rng = Random.new()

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

local function easeInQuad(x: number): number
	x = clamp01(x)
	return x * x
end

local function easeOutCubic(x: number): number
	local u = 1 - clamp01(x)
	return 1 - u * u * u
end

-- Overshoots a little and settles: a catch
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

-- `angle` brought within half a turn either side of zero
local function wrapAngle(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

-- A direction picked at random
local function randomUnit(): Vector3
	local v = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), rng:NextNumber(-1, 1))
	return if v.Magnitude > 1e-3 then v.Unit else Vector3.yAxis
end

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

--------------------------------------------------------------------------------
-- The rig

local function motor(parent: Instance?, name: string): Motor6D?
	local found = parent and parent:FindFirstChild(name)
	return if found and found:IsA("Motor6D") then found else nil
end

-- The R6 joints a grind poses, or nil for a character without them: its sack
-- then simply flies from in front of it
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
		head = character:FindFirstChild("Head"),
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
	rig.rightArm = rig.rightShoulder.Part1
	rig.leftArm = rig.leftShoulder.Part1
	if not (rig.rightArm and rig.leftArm) then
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

-- An arm's move in its own resting frame for `pose`: lifted, then swung about
-- the shoulder, leaned in and turned in. `side` is 1 right, -1 left.
local function armMove(joint: Motor6D, pose, side: number): CFrame
	return CFrame.new(0, pose.lift or 0, 0)
		* aboutPivot(
			joint.C1.Position,
			CFrame.Angles(0, side * (pose.converge or 0), 0)
				* CFrame.Angles(0, 0, side * (pose.inward or 0))
				* CFrame.Angles(pose.arm or 0, 0, 0)
		)
end

--[=[
	Stands `rig` in `pose`, turned `turn` radians (left positive) about its
	middle: the torso leant about the hips and let down by what the stance
	takes off the legs' height, so the feet stay on the ground; the legs turned
	back against the lean, so a lean is not a step; the arms swung about the
	shoulders; the head nodded.
]=]
local function applyPose(rig, pose, turn: number, bodyWeight: number, armWeight: number, legWeight: number)
	local torsoHalf = rig.torso.Size.Y * 0.5
	local stance = math.min(math.abs(pose.front), math.abs(pose.back))
	local drop = rig.legLength * (1 - math.cos(stance))

	setJoint(
		rig.rootJoint,
		CFrame.new(0, -drop, 0)
			* CFrame.Angles(0, turn, 0)
			* aboutPivot(Vector3.new(0, -torsoHalf, 0), CFrame.Angles(-pose.lean, 0, 0)),
		bodyWeight
	)

	if rig.neck then
		setJoint(rig.neck, aboutPivot(rig.neck.C1.Position, CFrame.Angles(pose.head, 0, 0)), bodyWeight)
	end

	setJoint(rig.rightShoulder, armMove(rig.rightShoulder, pose, 1), armWeight)
	setJoint(rig.leftShoulder, armMove(rig.leftShoulder, pose, -1), armWeight)

	if rig.frontHip then
		setJoint(rig.frontHip, aboutPivot(rig.frontHip.C1.Position, CFrame.Angles(pose.front + pose.lean, 0, 0)), legWeight)
	end
	if rig.backHip then
		setJoint(rig.backHip, aboutPivot(rig.backHip.C1.Position, CFrame.Angles(pose.back + pose.lean, 0, 0)), legWeight)
	end
end

-- A key of the pose at `t`: `ease` takes the body there from the key before,
-- `arms` the arms (the body's, when not given)
local function key(t: number, ease: (number) -> number, values, arms: ((number) -> number)?)
	local k = { t = t, ease = ease, arms = arms }
	for _, field in FIELDS do
		k[field] = values[field] or 0
	end
	return k
end

-- The pose `t` seconds into `keys`, written into `out`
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
			local u = (t - a.t) / math.max(b.t - a.t, 1e-3)
			local body = b.ease(u)
			local arms = if b.arms then b.arms(u) else body
			for _, field in FIELDS do
				local k = if field == "arm" then arms else body
				out[field] = a[field] + (b[field] - a[field]) * k
			end
			return out
		end
	end
	return out
end

-- `pose` holding the sack: its turn-in on top of the grip
local function gripped(pose, grip: number)
	local out = table.clone(pose)
	out.converge = (pose.converge or 0) + grip
	return out
end

-- How far round, left positive, `root` has to turn to face `point`, kept within
-- half a turn of `near` so it never flips round the long way
local function turnToward(root: BasePart, point: Vector3, near: number?): number
	local towards = root.CFrame:VectorToObjectSpace(flat(point - root.Position))
	if flat(towards).Magnitude < 1e-3 then
		return near or 0
	end
	local angle = math.atan2(-towards.X, -towards.Z)
	if near then
		while angle - near > math.pi do
			angle -= 2 * math.pi
		end
		while angle - near < -math.pi do
			angle += 2 * math.pi
		end
	end
	return angle
end

--[=[
	The hands as a frame: between the two of them, up along the arms, right
	across the body. Read off the posed arms (Heartbeat, after the frame's pose
	has been applied), so it is the hands as drawn.
]=]
local function handsFrame(rig): CFrame?
	local right, left = rig.rightArm, rig.leftArm
	if not (right.Parent and left.Parent and rig.torso.Parent) then
		return nil
	end

	local function hand(arm: BasePart, shoulder: Motor6D): (Vector3, Vector3)
		local tip = arm.CFrame * Vector3.new(0, -arm.Size.Y * 0.5, 0)
		return tip, tip - arm.CFrame * shoulder.C1.Position
	end
	local rightHand, rightAlong = hand(right, rig.rightShoulder)
	local leftHand, leftAlong = hand(left, rig.leftShoulder)

	local up = rightAlong + leftAlong
	if up.Magnitude < 1e-3 then
		return nil
	end
	up = up.Unit
	local across = rig.torso.CFrame.RightVector
	across -= up * across:Dot(up)
	if across.Magnitude < 1e-3 then
		return nil
	end
	across = across.Unit
	return CFrame.fromMatrix((rightHand + leftHand) * 0.5, across, up, across:Cross(up))
end

-- Where a hand is in the torso's own space with its arm in `pose`, and the way
-- along the arm to it
local function handIn(joint: Motor6D, arm: BasePart, side: number, pose): (Vector3, Vector3)
	local inTorso = joint.C0 * joint.C1:Inverse() * armMove(joint, pose, side)
	local tip = inTorso * Vector3.new(0, -arm.Size.Y * 0.5, 0)
	return tip, tip - inTorso * joint.C1.Position
end

--[=[
	The hands as handsFrame would read them with the arms in `pose`, in the
	torso's own space -- worked out from the joints, so it is known before the
	arms ever get there.
]=]
local function poseHands(rig, pose): CFrame?
	local rightHand, rightAlong = handIn(rig.rightShoulder, rig.rightArm, 1, pose)
	local leftHand, leftAlong = handIn(rig.leftShoulder, rig.leftArm, -1, pose)
	local along = rightAlong + leftAlong
	if along.Magnitude < 1e-3 then
		return nil
	end
	local up = along.Unit
	local across = Vector3.xAxis - up * up.X
	if across.Magnitude < 1e-3 then
		return nil
	end
	across = across.Unit
	return CFrame.fromMatrix((rightHand + leftHand) * 0.5, across, up, across:Cross(up))
end

--[=[
	How far to turn the arms in (out, negative) so that, held in `pose`, the
	hands sink GRIP_SQUEEZE into the sides of a sack `width` wide. Found by
	halving: turning in only ever brings the hands closer.
]=]
local function gripFor(rig, width: number, pose): number
	local want = width * 0.5 + rig.rightArm.Size.X * 0.5 - GRIP_SQUEEZE
	local test = table.clone(pose)
	local low, high = GRIP_MIN, GRIP_MAX
	for _ = 1, 24 do
		local middle = (low + high) * 0.5
		test.converge = middle
		local hand = handIn(rig.rightShoulder, rig.rightArm, 1, test)
		if hand.X > want then
			low = middle
		else
			high = middle
		end
	end
	return (low + high) * 0.5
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

-- A part only ever looked at
local function lookPart(parent: Instance): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- What of a model can be made see-through on this screen alone
local function isLook(instance: Instance): boolean
	return instance:IsA("BasePart") or instance:IsA("Decal") or instance:IsA("Texture")
end

local function looksOf(model: Instance): { Instance }
	local looks = {}
	for _, descendant in model:GetDescendants() do
		if isLook(descendant) then
			table.insert(looks, descendant)
		end
	end
	return looks
end

local function tween(instance: Instance, time: number, properties, style: Enum.EasingStyle?, direction: Enum.EasingDirection?)
	local t = TweenService:Create(instance, TweenInfo.new(time, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out), properties)
	t:Play()
	return t
end

local function formatMoney(amount: number): string
	if amount % 1 == 0 then
		return ("%d"):format(amount)
	end
	return ("%.2f"):format(amount)
end

-- The world box round a model or a part: its lowest and highest corners
local function worldBounds(instance: Instance): (Vector3?, Vector3?)
	local cframe, size
	if instance:IsA("Model") then
		cframe, size = instance:GetBoundingBox()
	elseif instance:IsA("BasePart") then
		cframe, size = instance.CFrame, instance.Size
	else
		return nil, nil
	end

	local x, y, z = cframe.XVector, cframe.YVector, cframe.ZVector
	local half = Vector3.new(
		math.abs(x.X) * size.X + math.abs(y.X) * size.Y + math.abs(z.X) * size.Z,
		math.abs(x.Y) * size.X + math.abs(y.Y) * size.Y + math.abs(z.Y) * size.Z,
		math.abs(x.Z) * size.X + math.abs(y.Z) * size.Y + math.abs(z.Z) * size.Z
	) * 0.5
	return cframe.Position - half, cframe.Position + half
end

-- A flash of `color` over `target`, gone over `time`
local function flash(target: Instance, parent: Instance, color: Color3, fill: number, time: number)
	local highlight = Instance.new("Highlight")
	highlight.Adornee = target
	highlight.FillColor = color
	highlight.OutlineColor = Color3.fromRGB(255, 245, 200)
	highlight.FillTransparency = fill
	highlight.OutlineTransparency = 0
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Parent = parent
	tween(highlight, time, { FillTransparency = 1, OutlineTransparency = 1 }).Completed:Connect(function()
		highlight:Destroy()
	end)
end

--[=[
	The tools in `character`'s hands, out of sight on this screen while both
	hands hold the sack: what each look was before, to put back.
]=]
local function hideTools(character: Model): { [Instance]: number }
	local hidden = {}
	for _, child in character:GetChildren() do
		if child:IsA("Tool") then
			for _, descendant in child:GetDescendants() do
				if isLook(descendant) then
					hidden[descendant] = descendant.LocalTransparencyModifier
					descendant.LocalTransparencyModifier = 1
				end
			end
		end
	end
	return hidden
end

-- The tools back as they were -- unless something else has set them since
local function showTools(hidden: { [Instance]: number })
	for look, was in hidden do
		if look.Parent and look.LocalTransparencyModifier == 1 then
			look.LocalTransparencyModifier = was
		end
	end
	table.clear(hidden)
end

--[=[
	A pair of arms for the view, dressed as `character`'s own: their skin, and
	the Shirt they wear -- clothing only draws on parts named Left Arm and
	Right Arm in a model with a Humanoid, so that is what this is, the way
	BarrelSell dresses its view's arms. Keyed by side, 1 right and -1 left.
]=]
local function buildViewArms(character: Model, parent: Instance): (Model, { [number]: BasePart })
	local rig = Instance.new("Model")
	rig.Name = "ViewArms"

	local humanoid = Instance.new("Humanoid")
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.Parent = rig

	local shirt = character:FindFirstChildOfClass("Shirt")
	if shirt then
		shirt:Clone().Parent = rig
	end

	local arms = {}
	for _, entry in { { 1, "Right Arm" }, { -1, "Left Arm" } } do
		local side, name = entry[1], entry[2]
		local limb = character:FindFirstChild(name)
		local arm = lookPart(rig)
		arm.Name = name
		arm.Size = Vector3.new(VIEW_ARM_WIDTH, VIEW_ARM_MIN, VIEW_ARM_WIDTH) * VIEW_SCALE
		arm.Material = Enum.Material.SmoothPlastic
		arm.Color = if limb and limb:IsA("BasePart") then limb.Color else Color3.fromRGB(255, 204, 153)
		arm.Transparency = 1
		arms[side] = arm
	end

	rig.Parent = parent
	return rig, arms
end

-- Lays one of the view's arms from `shoulder` to `hand`, both from the camera
-- and as drawn (VIEW_SCALE)
local function placeViewArm(arm: BasePart, camera: CFrame, shoulder: Vector3, hand: Vector3)
	local along = hand - shoulder
	local distance = along.Magnitude
	if distance < 1e-3 then
		return
	end
	local toward = along / distance
	local length = math.max(distance + 0.3 * VIEW_SCALE, VIEW_ARM_MIN * VIEW_SCALE)

	-- Its top runs back past the shoulder, off the screen; its bottom is the hand
	local up = -toward
	local right = Vector3.xAxis - up * up.X
	if right.Magnitude < 1e-3 then
		right = Vector3.zAxis
	end
	right = right.Unit
	local frame = CFrame.fromMatrix(hand - toward * (length * 0.5), right, up, right:Cross(up))

	local width = VIEW_ARM_WIDTH * VIEW_SCALE
	local size = Vector3.new(width, length, width)
	if arm.Size ~= size then
		arm.Size = size
	end
	arm.CFrame = camera * frame
	if arm.Transparency ~= 0 then
		arm.Transparency = 0
	end
end

-- `keys` (time, pitch, roll, field of view) at `t`, eased between
local function cameraKeysAt(keys, t: number): (number, number, number)
	if t <= keys[1][1] then
		return keys[1][2], keys[1][3], keys[1][4]
	end
	for i = 1, #keys - 1 do
		local a, b = keys[i], keys[i + 1]
		if t <= b[1] then
			local u = smoothstep((t - a[1]) / (b[1] - a[1]))
			return a[2] + (b[2] - a[2]) * u, a[3] + (b[3] - a[3]) * u, a[4] + (b[4] - a[4]) * u
		end
	end
	local last = keys[#keys]
	return last[2], last[3], last[4]
end

--------------------------------------------------------------------------------
-- The sack and the bones

local function bonesFolder(): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	return assets and assets:FindFirstChild(BONES_FOLDER)
end

local warned = {}
local function warnOnce(key: string, message: string)
	if not warned[key] then
		warned[key] = true
		warn("[BoneGrind] " .. message)
	end
end

--[=[
	A sack of bones to throw: a copy of Assets.Bones.BoneSack, in a model of
	its own if it is a single part, anchored and out of every query. Not yet
	in the world. Nil without one.
]=]
local function newSack(): Model?
	local folder = bonesFolder()
	local template = folder and folder:FindFirstChild(SACK_NAME)
	if not template then
		warnOnce("sack", ("no Assets.%s.%s -- grinding plays without the sack"):format(BONES_FOLDER, SACK_NAME))
		return nil
	end

	local model
	if template:IsA("Model") then
		model = template:Clone()
	elseif template:IsA("BasePart") then
		model = Instance.new("Model")
		model.Name = SACK_NAME
		local part = template:Clone()
		part.Parent = model
		model.PrimaryPart = part
	else
		warnOnce("sack", ("Assets.%s.%s is neither a model nor a part"):format(BONES_FOLDER, SACK_NAME))
		return nil
	end

	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BaseScript") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.Massless = true
		end
	end
	return model
end

-- The bone the chips are copies of: the first part of Assets.Bones.BoneModel
local function boneTemplate(): BasePart?
	local folder = bonesFolder()
	local bone = folder and folder:FindFirstChild(BONE_NAME)
	if not bone then
		return nil
	end
	if bone:IsA("BasePart") then
		return bone
	end
	return bone:FindFirstChildWhichIsA("BasePart", true)
end

-- A small bone, only ever looked at -- or a white chip, without one to copy
local function newChip(parent: Instance): BasePart
	local template = boneTemplate()
	local part: BasePart
	if template then
		part = template:Clone()
		for _, child in part:GetChildren() do
			if not (child:IsA("DataModelMesh") or child:IsA("Decal") or child:IsA("Texture") or child:IsA("SurfaceAppearance")) then
				child:Destroy()
			end
		end
		part.Size = template.Size * CHIP_SCALE
	else
		part = Instance.new("Part")
		part.Size = CHIP_SIZE
		part.Color = CHIP_COLOR
		part.Material = Enum.Material.SmoothPlastic
	end
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	part.Parent = parent
	return part
end

-- Loaded ahead, so the first sack thrown is not a grey box for a moment
task.defer(function()
	local folder = bonesFolder()
	local sack = folder and folder:FindFirstChild(SACK_NAME)
	if sack then
		pcall(ContentProvider.PreloadAsync, ContentProvider, { sack })
	end
end)

--------------------------------------------------------------------------------
-- The machine

--[=[
	Where `machine` takes the sack in -- its BoneAtt or, without one, the top
	of its middle -- and which way is out of it: BoneAtt's own up, so a mouth
	turned to face out of the side of the machine is gone into sideways.
]=]
local function mouthOf(machine: Instance?): (Vector3?, Vector3)
	if not machine or not machine.Parent then
		return nil, Vector3.yAxis
	end
	local mouth = machine:FindFirstChild(MOUTH_NAME, true)
	if mouth and mouth:IsA("Attachment") then
		local frame = mouth.WorldCFrame
		return frame.Position, frame.UpVector
	end
	warnOnce("mouth", ("no %s in the grinding machine -- the sack goes in at the top of it"):format(MOUTH_NAME))
	local low, high = worldBounds(machine)
	if not (low and high) then
		return nil, Vector3.yAxis
	end
	local middle = (low + high) * 0.5
	return Vector3.new(middle.X, high.Y, middle.Z), Vector3.yAxis
end

-- A frame at `position` whose up is `up`
local function facingUp(position: Vector3, up: Vector3): CFrame
	local across = up:Cross(Vector3.zAxis)
	if across.Magnitude < 1e-3 then
		across = up:Cross(Vector3.xAxis)
	end
	across = across.Unit
	return CFrame.fromMatrix(position, across, up, across:Cross(up))
end

-- [model] = what shaking and swelling it: where it stands and at what size,
-- the middle of its foot (what it swells and tips about), every shake and
-- pulse playing on it, and where it was last put
local machines = {}

local function machineFx(model: Model)
	local fx = machines[model]
	if fx then
		return fx
	end
	local low, high = worldBounds(model)
	if not (low and high) then
		return nil
	end
	fx = {
		pivot = model:GetPivot(),
		scale = model:GetScale(),
		base = Vector3.new((low.X + high.X) * 0.5, low.Y, (low.Z + high.Z) * 0.5),
		size = 1,
		shakes = {},
		pulses = {},
		written = nil,
	}
	machines[model] = fx
	return fx
end

-- `model` shaking from `from` until `to`, `amount` studs at most
local function shakeMachine(model: Model, from: number, to: number, amount: number)
	if UpgradeLock.isLocked(SWAP_LOCK) then
		return
	end
	local fx = machineFx(model)
	if fx then
		table.insert(fx.shakes, { from = from, to = to, amount = amount })
	end
end

-- `model` swelling by `amount` of its size at `at`, and springing back
local function pulseMachine(model: Model, at: number, amount: number)
	if UpgradeLock.isLocked(SWAP_LOCK) then
		return
	end
	local fx = machineFx(model)
	if fx then
		table.insert(fx.pulses, { at = at, amount = amount })
	end
end

--[=[
	Every machine being shaken, this frame: swollen about the middle of its
	foot, shaken and tipped about it -- all of them at once, so two grinds
	together shake it as one -- and put back exactly where it stood once
	nothing is shaking it. One being swapped for the next level, or moved by
	anything else meanwhile, is let go of where it is.
]=]
local function stepMachines(now: number)
	for model, fx in machines do
		local moved = fx.written ~= nil and not model:GetPivot():FuzzyEq(fx.written, 1e-3)
		if not model.Parent or moved or UpgradeLock.isLocked(SWAP_LOCK) then
			machines[model] = nil
			continue
		end

		local shake = 0
		for index = #fx.shakes, 1, -1 do
			local entry = fx.shakes[index]
			if now >= entry.to then
				table.remove(fx.shakes, index)
			elseif now >= entry.from then
				local fade = smoothstep((now - entry.from) / 0.06) * (1 - smoothstep((now - entry.to + 0.15) / 0.15))
				shake = math.max(shake, entry.amount * fade)
			end
		end

		-- Up quickly, a small rebound, and settled: a spring
		local swell = 0
		for index = #fx.pulses, 1, -1 do
			local entry = fx.pulses[index]
			local u = (now - entry.at) / MACHINE_PULSE_TIME
			if u >= 1 then
				table.remove(fx.pulses, index)
			elseif u >= 0 then
				swell += entry.amount * 1.6 * math.exp(-3 * u) * math.sin(3 * math.pi * u)
			end
		end

		if #fx.shakes == 0 and #fx.pulses == 0 then
			if fx.written then
				model:ScaleTo(fx.scale)
				model:PivotTo(fx.pivot)
			end
			machines[model] = nil
			continue
		end

		local size = 1 + swell
		if math.abs(size - fx.size) > 1e-4 then
			model:ScaleTo(fx.scale * size)
			fx.size = size
		end
		local n = now * RUMBLE_SPEED
		local tilt = 2 * RUMBLE_TILT * shake / RUMBLE
		local offset = Vector3.new(math.noise(n, 0.31), 0, math.noise(n, 0.77)) * (2 * shake)
		local tip = CFrame.Angles(math.noise(n, 1.13) * tilt, 0, math.noise(n, 1.57) * tilt)
		local base, pivot = fx.base, fx.pivot
		local grown = CFrame.new(base + (pivot.Position - base) * size) * pivot.Rotation
		local frame = CFrame.new(base + offset) * tip * CFrame.new(-base) * grown
		model:PivotTo(frame)
		fx.written = frame
	end
end

--------------------------------------------------------------------------------
-- A grind

local Grind = {}
Grind.__index = Grind

-- Every grind playing, and each player's newest
local grinds = {}
local latest = {}
-- [player] = the grind that has their body
local posing = {}

-- The frame's chips and coins, gathered for one BulkMoveTo
local moveParts: { BasePart } = {}
local moveFrames: { CFrame } = {}

local stepped: RBXScriptConnection? = nil
local heartbeat: RBXScriptConnection? = nil
local viewBound = false

--[=[
	A grind of `player`'s at `machine()` -- the machine standing now, asked
	again when the sack goes -- already agreed by the server (`confirmed`) or
	still to be (the local player's). Or, given `onto`, a sack sold onto the
	train: thrown at its slot there instead (see the top). Nil when there is
	nothing to throw or nobody to throw it.
]=]
function Grind.new(player: Player, machine: () -> Instance?, confirmed: boolean, onto)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return nil
	end
	local mouth, mouthUp
	if onto then
		local slot = onto.slot()
		if not slot then
			return nil
		end
		mouth, mouthUp = slot.Position, Vector3.yAxis
	else
		mouth, mouthUp = mouthOf(machine())
	end
	if not mouth then
		return nil
	end
	local sack = newSack()
	if not sack then
		return nil
	end

	local now = os.clock()
	local self = setmetatable({
		player = player,
		character = character,
		root = root,
		machine = machine,
		onto = onto,
		mouth = mouth,
		mouthUp = mouthUp,
		sack = sack,
		confirmed = confirmed,
		startedAt = now,
		pose = {},
		scale = 1,
		fade = 0,
		turnNow = 0,
		turnTime = TURN_BASE,
		armFrom = 0,
		chips = {},
		coins = {},
		chipsLeft = 0,
	}, Grind)

	-- Measured at its real size
	self.fullScale = sack:GetScale()
	local box, size = sack:GetBoundingBox()
	self.toPivot = box:ToObjectSpace(sack:GetPivot())
	self.size = size
	self.looks = looksOf(sack)

	self.folder = Instance.new("Folder")
	self.folder.Name = player.Name
	self.folder.Parent = effectsFolder()

	-- Whatever of it was set up undone, should the rest fail
	local ok, problem = pcall(self._setUp, self)
	if not ok then
		pcall(self.destroy, self)
		error(problem, 0)
	end
	return self
end

-- The body and the view, for a grind just made
function Grind:_setUp()
	local player = self.player

	-- The body, unless the arms are busy holding something over the head (a
	-- carry, a barrel): the sack is then simply thrown from in front of it
	local busy = player:GetAttribute("Carry") ~= nil
		or player:GetAttribute("Barrel") == true
		or player:GetAttribute("BarrelFilling") == true
	self.rig = if busy then nil else bindRig(self.character)
	if self.rig then
		self:_measureHold()
	end
	local rig = self.rig

	-- Through the grinder's own eyes: the view plays it
	local camera = workspace.CurrentCamera
	if player == LocalPlayer and camera and camera.CameraType ~= Enum.CameraType.Scriptable and not isThirdPerson() then
		self:_startView()
	elseif rig then
		-- Turned to face the machine while it is held
		self.turnNow = turnToward(self.root, self.mouth)
		local amount = math.abs(self.turnNow)
		self.turnTime = math.clamp(TURN_BASE + amount * TURN_PER_RADIAN, TURN_BASE, TURN_MAX)
		self.shuffles = amount >= TURN_FROM
	end

	-- The body last: it must be handed back once taken
	if rig then
		self:_takeBody()
	end
end

--[=[
	How the sack sits in the hands: the grip that meets its sides, and where
	it sits between them in the frame they make as they hold it -- worked out
	in the torso's own space, with the arms where HOLD_POSE puts them.
]=]
function Grind:_measureHold()
	local rig = self.rig
	local size = self.size
	self.grip = gripFor(rig, size.X, HOLD_POSE)
	local hands = poseHands(rig, gripped(HOLD_POSE, self.grip))
	if not hands then
		self.rig = nil
		return
	end
	local chest = -rig.torso.Size.Z * 0.5 - size.Z * 0.5 - HOLD_CLEAR
	local held = CFrame.new(0, hands.Y - HOLD_BELOW, math.min(hands.Z - HOLD_OUT, chest)) * CFrame.Angles(HOLD_TILT, 0, 0)
	self.inHands = hands:Inverse() * held
	self.tipFrom = hands.Rotation
end

-- The body, from CarryPoseController (and from a grind of theirs still
-- following through), and the tools out of the hands
function Grind:_takeBody()
	local rig = self.rig
	local previous = posing[self.player]
	if previous and previous ~= self then
		previous:_releaseBody()
	end
	posing[self.player] = self

	local was = CarryPoseController:Suspend(rig.character, true)
	self.armsTaken = true
	self.armFrom = smoothstep(math.min(was / 0.5, 1))
	self.hiddenTools = hideTools(rig.character)

	local grip = self.grip
	local start = gripped(REST_POSE, grip)
	start.arm = math.max(REST_POSE.arm, was * math.pi)
	self.holdKeys = {
		key(0, smoothstep, start),
		key(POP_TIME, easeOutCubic, gripped(POP_POSE, grip)),
		key(POP_TIME + SETTLE_TIME, smoothstep, gripped(HOLD_POSE, grip)),
	}
	poseAt(self.holdKeys, 0, self.pose)
end

--------------------------------------------------------------------------------
-- How it goes

-- The server agreed: it is heaved once it has been held long enough, and
-- `payout` is what it paid
function Grind:confirm(payout: number?)
	if self.refusedAt then
		return
	end
	self.confirmed = true
	self.payout = tonumber(payout)
end

-- The server said no, or never answered: the sack is put away again
function Grind:refuse()
	if self.goAt or self.refusedAt then
		return
	end
	local now = os.clock()
	self.refusedAt = now
	if self.rig and not self.poseDone then
		self.putAwayKeys = {
			key(0, smoothstep, table.clone(self.pose)),
			key(PUT_AWAY_TIME, smoothstep, REST_POSE),
		}
		self.poseEnd = now + PUT_AWAY_TIME
	end
	if self.center then
		self:_puff(self.center.Position, 6)
	end
end

-- The heave, now: down into the scoop and up and out, let go as the arms
-- pass RELEASE_ARM -- the same moment in the view, which lets go of its own
function Grind:_go(now: number)
	self.goAt = now
	local share = (RELEASE_ARM - SCOOP_POSE.arm) / (HEAVE_POSE.arm - SCOOP_POSE.arm)
	self.releaseAt = now + SCOOP_TIME + HEAVE_TIME * math.sqrt(clamp01(share))

	local view = self.view
	if view then
		view.heldAt = view.lastSpot or view.spots.hold
		view.heldTilt = view.lastTilt or VIEW_HOLD_TILT

		-- Let go no further out than the mouth is
		local camera = workspace.CurrentCamera
		if camera then
			local reach = flat(self.mouth - self:_eye(camera)).Magnitude
			local depth = self.size.Z * 0.5
			local out = math.clamp(reach - VIEW_MOUTH_CLEAR - depth, VIEW_RELEASE_NEAREST, VIEW_RELEASE_OUT + depth)
			view.spots.release = Vector3.new(0, VIEW_RELEASE_UP, -out)
		end
	end

	if not self.rig or self.poseDone then
		-- No body to heave it: the view's arms heave it alone, or else it goes
		-- from where it is
		if not view then
			self.releaseAt = now
		end
		return
	end

	-- The head up after it, toward the top of its flight
	local follow = table.clone(FOLLOW_POSE)
	local head = self.rig.head
	if head and head.Parent then
		local toward = self.mouth + Vector3.yAxis * ARC_BASE - head.Position
		local elevation = math.atan2(toward.Y, math.max(flat(toward).Magnitude, 1e-3))
		follow.head = math.clamp(elevation + follow.lean, WATCH_MIN, WATCH_MAX)
	end

	local grip = self.grip
	self.throwKeys = {
		key(0, smoothstep, table.clone(self.pose)),
		key(SCOOP_TIME, smoothstep, gripped(SCOOP_POSE, grip)),
		key(SCOOP_TIME + HEAVE_TIME, smoothstep, gripped(HEAVE_POSE, grip), easeInQuad),
		key(SCOOP_TIME + HEAVE_TIME + FOLLOW_TIME, easeOutCubic, follow),
	}
	self.poseEnd = now + SCOOP_TIME + HEAVE_TIME + FOLLOW_TIME
end

--------------------------------------------------------------------------------
-- The body

-- Poses the grinder for this frame (Stepped, after the animations): true
-- while the grind still has the body
function Grind:stepPose(now: number): boolean
	local rig = self.rig
	if not rig or self.poseDone then
		return false
	end
	if not rig.character.Parent or not rig.torso.Parent then
		self:_releaseBody()
		return false
	end
	local t = now - self.startedAt
	local poseEnd = self.poseEnd or math.huge
	if now >= poseEnd + BLEND_OUT then
		self:_releaseBody()
		return false
	end

	local pose = self.pose
	if self.refusedAt and self.putAwayKeys then
		poseAt(self.putAwayKeys, now - self.refusedAt, pose)
	elseif self.goAt and self.throwKeys then
		poseAt(self.throwKeys, now - self.goAt, pose)
	else
		poseAt(self.holdKeys, t, pose)
	end

	-- Facing the machine, read again each frame from where the body really
	-- faces, so whatever turns it meanwhile is made up; the feet shuffling
	-- round while it turns. In first person the view turns to it, and the
	-- body with the view.
	local turn = 0
	if not self.view then
		self.turnNow = turnToward(rig.root, self.mouth, self.turnNow)
		if self.shuffles and t < self.turnTime then
			local step = math.sin(math.pi * t / self.turnTime)
			pose.front += TURN_STEP_FRONT * step
			pose.back += TURN_STEP_BACK * step
		end
		turn = self.turnNow * smoothstep(t / self.turnTime)
	end

	-- The local grinder's own facing made the turned one as the pose eases
	-- off: the body faces the same way before and after, so nothing shows,
	-- and it does not turn back. Not while walking, nor while the camera
	-- holds the facing, nor for a grind that was put away.
	local speed = flat(rig.root.AssemblyLinearVelocity).Magnitude
	if self.player == LocalPlayer and self.goAt and not self.view and not self.facingSet and now >= poseEnd then
		self.facingSet = true
		local turned = math.abs(self.turnNow) > 0.05
		local still = speed < STILL_SPEED
		local cameraTurns = UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
		if turned and still and not cameraTurns then
			rig.root.CFrame = rig.root.CFrame * CFrame.Angles(0, self.turnNow, 0)
			self.turnNow = turnToward(rig.root, self.mouth, 0)
		end
	end

	local out = 1 - smoothstep((now - poseEnd) / BLEND_OUT)
	local bodyWeight = smoothstep(t / BLEND_IN) * out
	local legWeight = bodyWeight * (1 - clamp01((speed - 1) / (LEGS_FREE_SPEED - 1)))
	local armWeight = (self.armFrom + (1 - self.armFrom) * smoothstep(t / BLEND_IN)) * out

	-- Through the grinder's own eyes, only part of the lean, step and nod
	local shown = pose
	if self.view then
		shown = table.clone(pose)
		for field, share in FIRST_PERSON_BODY do
			shown[field] *= share
		end
	end

	applyPose(rig, shown, turn, bodyWeight, armWeight, legWeight)
	return true
end

-- The arms back to CarryPoseController, the body to the animations, and the
-- tools back in the hands
function Grind:_releaseBody()
	if self.poseDone then
		return
	end
	self.poseDone = true
	if self.armsTaken then
		self.armsTaken = false
		CarryPoseController:Suspend(self.rig.character, false)
	end
	if self.hiddenTools then
		showTools(self.hiddenTools)
	end
	if posing[self.player] == self then
		posing[self.player] = nil
	end
end

-- How much higher the sack is held at `now` than where the hands have it:
-- all of HOLD_RAISE until the heave, let down over the scoop into it
function Grind:_raise(now: number): number
	if not self.goAt then
		return HOLD_RAISE
	end
	return HOLD_RAISE * (1 - smoothstep((now - self.goAt) / SCOOP_TIME))
end

-- Where the sack sits in the hands at `now`, or nil when they cannot be read:
-- between them as they hold it, raised (_raise), taking the body's every move
-- but only part of the arms' swing
function Grind:_held(now: number): CFrame?
	local hands = handsFrame(self.rig)
	if not hands then
		return nil
	end
	local torso = self.rig.torso.CFrame.Rotation
	local tip = self.tipFrom:Lerp(torso:Inverse() * hands.Rotation, TILT_SHARE)
	local raised = hands.Position + torso.UpVector * self:_raise(now)
	return CFrame.new(raised) * torso * tip * self.inHands
end

-- Where the sack is held at `now` outside the view: in the hands, or -- with
-- no body to hold it -- out in front of the chest
function Grind:_heldFrame(now: number): CFrame?
	if self.rig and not self.poseDone then
		local held = self:_held(now)
		if held then
			return held
		end
	end
	local root = self.root
	if not root.Parent then
		return self.center
	end
	return root.CFrame * CFrame.new(0, 0.5 + self:_raise(now), -(1.2 + self.size.Z * 0.5))
end

--------------------------------------------------------------------------------
-- The sack

-- Stands the sack with its middle at `center`, at `scale` of its real size
function Grind:_place(center: CFrame, scale: number)
	local sack = self.sack
	if not sack then
		return
	end
	scale = math.max(scale, 0.02)
	if math.abs(scale - self.scale) > 1e-3 then
		sack:ScaleTo(self.fullScale * scale)
		self.scale = scale
	end
	self.center = center
	sack:PivotTo(center * CFrame.new(self.toPivot.Position * self.scale) * self.toPivot.Rotation)
	if not sack.Parent then
		sack.Parent = self.folder
	end
end

function Grind:_setFade(amount: number)
	if math.abs(amount - self.fade) < 1e-3 then
		return
	end
	self.fade = amount
	for _, look in self.looks do
		look.LocalTransparencyModifier = amount
	end
end

-- Its size `t` into the grind: popping in, overshooting a touch
function Grind:_popScale(t: number): number
	return POP_FROM + (1 - POP_FROM) * easeOutBack(t / POP_TIME)
end

-- Whether the view is the one holding the sack
function Grind:_inView(): boolean
	return self.sack ~= nil and self.view ~= nil and not self.view.ended and not self.releasedAt
end

-- The sack this frame (Heartbeat, once the pose has moved the body): true
-- while there is still any of it to play
function Grind:_stepSack(now: number): boolean
	local sack = self.sack
	if not sack then
		return false
	end
	if self.placed and not sack.Parent then
		-- Taken away by something else: nothing more of it to play
		self.sack = nil
		self.lostAt = now
		return false
	end
	local t = now - self.startedAt

	-- Put away: shrinking to nothing where it is
	if self.refusedAt then
		local u = (now - self.refusedAt) / PUT_AWAY_TIME
		if u >= 1 then
			self:_dropSack()
			return false
		end
		if not self:_inView() then
			local held = self:_heldFrame(now)
			if held then
				self:_place(held, self:_popScale(t) * (1 - easeInQuad(u)))
				self.placed = true
			end
		end
		return true
	end

	if not self.releasedAt then
		if not self.goAt then
			if self.confirmed and t >= HOLD_MIN then
				self:_go(now)
			elseif not self.confirmed and t > MAX_WAIT then
				self:refuse()
				return true
			end
		end

		if self:_inView() then
			-- The view holds it, and lets it go -- unless it has stopped being
			-- drawn (a window out of focus): then it goes from where it is
			if self.goAt and now > self.releaseAt + 0.25 and self.center then
				self:_letGo(now)
			end
			return true
		end

		local held = self:_heldFrame(now)
		if held then
			self:_place(held, self:_popScale(t))
			if not self.placed then
				-- Out of nowhere in a puff of bone dust
				self.placed = true
				self:_puff(held.Position, PUFF)
			end
		end
		if self.goAt and now >= self.releaseAt and self.center then
			self:_letGo(now)
		end
		return true
	end

	if not self.landedAt then
		return self:_stepFlight(now)
	end
	return self:_stepGrind(now)
end

--[=[
	Out of the hands: a lob from where it is into the machine's mouth, asked
	for again now, in case the machine has changed -- end over end when it is
	thrown far enough, landing upright and facing the way it flew. Growing
	back to its real size on the way, if it was let go smaller.
]=]
function Grind:_letGo(now: number)
	self.releasedAt = now
	local from = self.center
	if self.onto then
		-- Onto the train: its slot, asked for again now -- the server has said
		-- which by now -- and the size it fits there
		local slot, scale = self.onto.slot()
		if slot then
			self.slotFrame = slot
			self.mouth, self.mouthUp = slot.Position, Vector3.yAxis
		end
		self.toScale = scale or 1
	else
		local mouth, mouthUp = mouthOf(self.machine())
		if mouth then
			self.mouth, self.mouthUp = mouth, mouthUp
		end
	end

	local finish = self.mouth
	local across = flat(finish - from.Position)
	local distance = across.Magnitude
	self.from = from
	self.fromScale = self.scale
	self.flight = math.clamp(FLIGHT_BASE + distance * FLIGHT_PER_STUD, FLIGHT_MIN, FLIGHT_MAX)

	-- The arc's middle, raised so its top is a little over the higher end: a
	-- quadratic Bezier reaches a quarter of the way to its control point's
	-- height from the ends' average
	local apex = math.max(from.Y, finish.Y) + math.clamp(ARC_BASE + distance * ARC_PER_STUD, ARC_BASE, ARC_MAX)
	local middle = (from.Position + finish) * 0.5
	self.control = Vector3.new(middle.X, 2 * apex - (from.Y + finish.Y) * 0.5, middle.Z)

	local heading = if distance > 1e-3 then across / distance else flat(from.LookVector)
	if heading.Magnitude < 1e-3 then
		heading = -Vector3.zAxis
	end
	heading = heading.Unit
	self.tumbleAxis = heading:Cross(Vector3.yAxis).Unit
	self.flips = if distance >= TUMBLE_FROM then 1 else 0
	-- Landing upright facing the way it flew -- or, onto the train, turned as
	-- its slot is
	self.endRotation = if self.slotFrame then self.slotFrame.Rotation else CFrame.lookAt(Vector3.zero, heading).Rotation

	self:_addTrail()
	self:_puff(from.Position - Vector3.yAxis * (self.size.Y * self.scale * 0.5), PUFF)
	shared("SoundController"):Play("Throw", from.Position, { gap = 0.08, pitch = 0.08 })

	-- A bone or two rattling out of the top as it goes, carried along with it
	local launch = (self.control - from.Position) * (2 / self.flight)
	local top = from.Position + from.UpVector * (self.size.Y * self.scale * 0.5)
	for _ = 1, SPILL do
		local kick = Vector3.new(rng:NextNumber(-2, 2), rng:NextNumber(4, 7), rng:NextNumber(-2, 2))
		self:_chip(top, launch * 0.35 + kick, CHIP_LIFE * 0.9)
	end
end

-- The lob this frame: true while it is still on its way
function Grind:_stepFlight(now: number): boolean
	local flying = now - self.releasedAt

	-- Solid again once out of the view's hands
	if self.fade > 0 then
		self:_setFade(VIEW_FADE * (1 - clamp01(flying / VIEW_FADE_BACK)))
	end

	local u = clamp01(flying / self.flight)
	local inverse = 1 - u
	local position = self.from.Position * (inverse * inverse) + self.control * (2 * inverse * u) + self.mouth * (u * u)
	local base = self.from.Rotation:Lerp(self.endRotation, smoothstep(u))
	local tumble = CFrame.fromAxisAngle(self.tumbleAxis, -2 * math.pi * self.flips * u)
	local toScale = self.toScale or 1
	local scale = self.fromScale + (toScale - self.fromScale) * smoothstep(u)
	scale *= 1 + LAUNCH_POP * math.sin(math.pi * clamp01(u / 0.35))
	self:_place(CFrame.new(position) * tumble * base, scale)

	if u >= 1 then
		self:_land(now)
	end
	return true
end

-- In the mouth: the machine gulps it down and starts chewing -- or, onto the
-- train, down on its slot to stay (_settle)
function Grind:_land(now: number)
	self.landedAt = now
	self:_removeTrail()
	self:_setFade(0)
	if self.onto then
		self:_settle(now)
		return
	end

	local machine = self.machine()
	if machine and machine:IsA("Model") and machine.Parent then
		pulseMachine(machine, now, MACHINE_GULP)
		shakeMachine(machine, now, now + GRIND_TIME, RUMBLE)
		flash(machine, self.folder, GULP_FLASH, 0.6, GULP_FLASH_TIME)

		-- The crunch as it goes in, and the machine running for as long as it
		-- chews (stopped in _stepGrind)
		local SoundController = shared("SoundController")
		SoundController:Play("GrinderCrunch", self.mouth, { gap = 0.1 })
		local body = machine.PrimaryPart or machine:FindFirstChildWhichIsA("BasePart", true)
		if body and not self.stopGrindSound then
			self.stopGrindSound = SoundController:Loop("GrinderLoop", body)
		end
	end

	self:_makeEmitters()
	self.dust:Emit(DUST_PER * 4)
	self.sparks:Emit(SPARKS_PER * 2)
	self.nextDustAt = now + DUST_EVERY
	self.chipsLeft = CHIPS
	self.nextChipAt = now + 0.04
end

--[=[
	Onto the train: down on its slot, upright and at its size there, heard
	landing in a puff of bone dust, the money coming out of it (_payout:
	coins, sparkles, the seller's "+$") -- and handed to the train
	(onto.onLanded), this grind's no longer. Destroyed if that fails.
]=]
function Grind:_settle(now: number)
	local toScale = self.toScale or 1
	self:_place(self.slotFrame or (CFrame.new(self.mouth) * self.endRotation), toScale)
	shared("SoundController"):Play("BarrelDrop", self.mouth, { gap = 0.08, max = 3, pitch = 0.05 })
	self:_puff(self.mouth - Vector3.yAxis * (self.size.Y * toScale * 0.5), PUFF)
	self:_payout(now)

	local sack = self.sack
	self.sack = nil
	if sack then
		local ok, problem = pcall(self.onto.onLanded, sack)
		if not ok then
			warn("[BoneGrind] onto the train:", problem)
			sack:Destroy()
		end
	end
end

-- Chewed: true until it is gone
function Grind:_stepGrind(now: number): boolean
	local g = (now - self.landedAt) / GRIND_TIME
	if g >= 1 then
		self:_stopGrindSound()
		self:_payout(now)
		self:_dropSack()
		return false
	end

	-- Swollen as it lands, then shrinking away as it sinks, bitten as it goes
	local scale
	if g < GULP_SHARE then
		scale = 1 + GULP_SWELL * easeOutCubic(g / GULP_SHARE)
	else
		local v = (g - GULP_SHARE) / (1 - GULP_SHARE)
		scale = (1 + GULP_SWELL) * (1 - easeInQuad(v)) * (1 + CHEW * math.sin(v * CHEW_SPEED) * (1 - v))
	end
	local sink = self.size.Y * GRIND_SINK * easeInQuad(g)
	local n = now * GRIND_NOISE
	local jitter = Vector3.new(math.noise(n, 1.3), math.noise(n, 2.7) * 0.5, math.noise(n, 4.1)) * (2 * GRIND_SHAKE)
	local wobble = CFrame.Angles(math.noise(n, 5.9) * 2 * GRIND_JITTER, 0, math.noise(n, 7.3) * 2 * GRIND_JITTER)
	local spin = CFrame.Angles(0, GRIND_SPIN * easeInQuad(g), 0)
	self:_place(CFrame.new(self.mouth - self.mouthUp * sink + jitter) * spin * wobble * self.endRotation, scale)

	-- Bones spat out, a few at a time
	local every = GRIND_TIME * CHIPS_OVER / CHIPS
	while self.chipsLeft > 0 and now >= self.nextChipAt do
		self.chipsLeft -= 1
		self.nextChipAt += every
		local angle = rng:NextNumber(0, 2 * math.pi)
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local velocity = out * rng:NextNumber(CHIP_OUT_MIN, CHIP_OUT_MAX) + Vector3.yAxis * rng:NextNumber(CHIP_UP_MIN, CHIP_UP_MAX)
		self:_chip(self.mouth + out * 0.3, velocity, CHIP_LIFE)
	end

	-- Dust and sparks
	if self.dust and now >= self.nextDustAt then
		self.nextDustAt = now + DUST_EVERY
		self.dust:Emit(DUST_PER)
		self.sparks:Emit(SPARKS_PER)
	end
	return true
end

-- The sack gone
function Grind:_dropSack()
	self:_removeTrail()
	if self.sack then
		self.sack:Destroy()
		self.sack = nil
	end
end

--[=[
	The streak: two attachments close round its middle, so it draws a ribbon
	along the path rather than a fan of the whole sack turning.
]=]
function Grind:_addTrail()
	local sack = self.sack
	local primary = sack and (sack.PrimaryPart or sack:FindFirstChildWhichIsA("BasePart", true))
	if not primary or self.trail then
		return
	end
	-- Half a stud apart at its real size, scaled with it
	local middle = primary.CFrame:PointToObjectSpace(self.center.Position)
	local gap = Vector3.new(0, 0.25 * self.scale, 0)
	local a0 = Instance.new("Attachment")
	a0.Name = "GrindTrail0"
	a0.Position = middle + gap
	a0.Parent = primary
	local a1 = Instance.new("Attachment")
	a1.Name = "GrindTrail1"
	a1.Position = middle - gap
	a1.Parent = primary

	local width = math.clamp(math.min(self.size.X, self.size.Z) * TRAIL_SHARE, TRAIL_MIN, TRAIL_MAX)
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = TRAIL_LIFE
	trail.LightEmission = 0.5
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(TRAIL_COLOR)
	trail.Transparency = NumberSequence.new(0.45, 1)
	-- Its width is the gap between the attachments (0.5), scaled to the one
	-- wanted, and thinning to its tail
	trail.WidthScale = NumberSequence.new(width / 0.5, 0.15)
	trail.MinLength = 0.05
	trail.Parent = primary
	self.trail = { a0, a1, trail }
end

function Grind:_removeTrail()
	if self.trail then
		for _, instance in self.trail do
			instance:Destroy()
		end
		self.trail = nil
	end
end

--------------------------------------------------------------------------------
-- Bones, dust and money

-- A puff of dust at `position`, cleared away once it has gone
function Grind:_puff(position: Vector3, count: number)
	local holder = lookPart(self.folder)
	holder.Transparency = 1
	holder.Size = Vector3.one * 0.2
	holder.CFrame = CFrame.new(position)

	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = SMOKE_TEXTURE
	emitter.Color = ColorSequence.new(DUST_COLOR)
	emitter.LightInfluence = 0.6
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5),
		NumberSequenceKeypoint.new(1, 1.4),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.4),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = NumberRange.new(0.3, 0.55)
	emitter.Speed = NumberRange.new(2, 5)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Drag = 4
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.Rate = 0
	emitter.Parent = holder
	emitter:Emit(count)

	task.delay(1, function()
		holder:Destroy()
	end)
end

--[=[
	What comes out of the mouth while it chews and as it pays: dust and
	sparks, the gold sparkles and the light -- one of each, on one part at the
	mouth.
]=]
function Grind:_makeEmitters()
	if self.holder then
		return
	end
	local holder = lookPart(self.folder)
	holder.Transparency = 1
	holder.Size = Vector3.one * 0.2
	-- Turned so that what it throws up comes out of the mouth
	holder.CFrame = facingUp(self.mouth, self.mouthUp)
	local attachment = Instance.new("Attachment")
	attachment.Parent = holder

	local dust = Instance.new("ParticleEmitter")
	dust.Texture = SMOKE_TEXTURE
	dust.Color = ColorSequence.new(DUST_COLOR)
	dust.LightEmission = 0.1
	dust.LightInfluence = 0.6
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.6),
		NumberSequenceKeypoint.new(1, 2),
	})
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Lifetime = NumberRange.new(0.45, 0.8)
	dust.Speed = NumberRange.new(3, 7)
	dust.SpreadAngle = Vector2.new(40, 40)
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Acceleration = Vector3.new(0, -4, 0)
	dust.Drag = 3
	dust.Rotation = NumberRange.new(0, 360)
	dust.RotSpeed = NumberRange.new(-90, 90)
	dust.Rate = 0
	dust.Parent = attachment

	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = SPARK_TEXTURE
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 240, 200), SPARK_COLOR)
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Lifetime = NumberRange.new(0.2, 0.4)
	sparks.Speed = NumberRange.new(10, 18)
	sparks.SpreadAngle = Vector2.new(60, 60)
	sparks.EmissionDirection = Enum.NormalId.Top
	sparks.Acceleration = Vector3.new(0, -40, 0)
	sparks.Drag = 1
	sparks.Rate = 0
	sparks.Parent = attachment

	local sparkles = Instance.new("ParticleEmitter")
	sparkles.Texture = SPARK_TEXTURE
	sparkles.Color = ColorSequence.new(Color3.fromRGB(255, 250, 220), GOLD)
	sparkles.LightEmission = 1
	sparkles.LightInfluence = 0
	sparkles.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.6),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparkles.Lifetime = NumberRange.new(0.4, 0.8)
	sparkles.Speed = NumberRange.new(6, 12)
	sparkles.SpreadAngle = Vector2.new(70, 70)
	sparkles.EmissionDirection = Enum.NormalId.Top
	sparkles.Acceleration = Vector3.new(0, -20, 0)
	sparkles.Drag = 2
	sparkles.Rotation = NumberRange.new(0, 360)
	sparkles.RotSpeed = NumberRange.new(-200, 200)
	sparkles.Rate = 0
	sparkles.Parent = attachment

	local light = Instance.new("PointLight")
	light.Color = GOLD
	light.Range = 12
	light.Brightness = 0
	light.Shadows = false
	light.Parent = attachment

	self.holder = holder
	self.dust = dust
	self.sparks = sparks
	self.sparkles = sparkles
	self.light = light
end

-- A small bone flying from `from` at `velocity`, for `life` seconds
function Grind:_chip(from: Vector3, velocity: Vector3, life: number)
	local part = newChip(self.folder)
	part.CFrame = CFrame.new(from)
	table.insert(self.chips, {
		part = part,
		born = os.clock(),
		from = from,
		velocity = velocity,
		life = life,
		size = part.Size,
		axis = randomUnit(),
		spin = rng:NextNumber(CHIP_SPIN_MIN, CHIP_SPIN_MAX),
		facing = CFrame.Angles(rng:NextNumber(0, 2 * math.pi), rng:NextNumber(0, 2 * math.pi), 0),
	})
end

-- The money coming out: coins, the ring round its foot, the flash, the
-- sparkles and the light, the machine gulping again -- and, for the grinder,
-- what it paid
function Grind:_payout(now: number)
	self.paidAt = now
	self:_makeEmitters()
	local mouth = self.mouth

	for _ = 1, COINS do
		local coin = lookPart(self.folder)
		coin.Shape = Enum.PartType.Cylinder
		coin.Size = Vector3.new(COIN_THICKNESS, COIN_SIZE, COIN_SIZE)
		coin.Color = COIN_COLOR
		coin.Material = Enum.Material.SmoothPlastic
		coin.Reflectance = 0.25
		coin.CFrame = CFrame.new(mouth)

		local angle = rng:NextNumber(0, math.pi * 2)
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		table.insert(self.coins, {
			part = coin,
			born = now,
			from = mouth + out * rng:NextNumber(0, 0.4),
			velocity = out * rng:NextNumber(COIN_OUT_MIN, COIN_OUT_MAX) + Vector3.yAxis * rng:NextNumber(COIN_UP_MIN, COIN_UP_MAX),
			axis = randomUnit(),
			spin = rng:NextNumber(COIN_SPIN_MIN, COIN_SPIN_MAX),
			facing = CFrame.Angles(rng:NextNumber(0, math.pi * 2), rng:NextNumber(0, math.pi * 2), 0),
		})
	end

	self.sparkles:Emit(SPARKLES)
	self.light.Brightness = LIGHT_BRIGHTNESS
	tween(self.light, 0.45, { Brightness = 0 })

	-- The machine: a gold ring across the ground round its foot, a flash and a gulp
	local machine = self.machine()
	if machine and machine.Parent then
		local low, high = worldBounds(machine)
		if low and high then
			local footprint = math.max(high.X - low.X, high.Z - low.Z)
			local foot = Vector3.new((low.X + high.X) * 0.5, low.Y + 0.05, (low.Z + high.Z) * 0.5)
			local ring = lookPart(self.folder)
			ring.Shape = Enum.PartType.Cylinder
			ring.Material = Enum.Material.Neon
			ring.Color = GOLD
			ring.Transparency = 0.15
			ring.Size = Vector3.new(0.1, footprint * RING_FROM, footprint * RING_FROM)
			ring.CFrame = CFrame.new(foot) * CFrame.Angles(0, 0, math.pi / 2)
			local to = footprint * RING_TO
			tween(ring, RING_TIME, { Size = Vector3.new(0.1, to, to), Transparency = 1 }, Enum.EasingStyle.Quint)
		end
		flash(machine, self.folder, GOLD, 0.45, FLASH_TIME)
		if machine:IsA("Model") then
			pulseMachine(machine, now, MACHINE_POP)
		end
	end

	self:_showPayout()
end

-- "+$45" floating up off the mouth, for the grinder, once the server has said
-- what it paid
function Grind:_showPayout()
	local payout = self.payout
	if self.player ~= LocalPlayer or self.labelShown or not payout then
		return
	end
	self.labelShown = true
	shared("SoundController"):Play("DollarBonus", nil, { gap = 0.3 })

	local anchor = lookPart(self.folder)
	anchor.Transparency = 1
	anchor.Size = Vector3.one * 0.2
	anchor.CFrame = CFrame.new(self.mouth + Vector3.yAxis * LABEL_ABOVE)

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromScale(5, 1.6)
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.Adornee = anchor
	billboard.Parent = anchor

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	-- The lobby's numbers: Builder Sans ExtraBold
	label.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
	label.TextScaled = true
	label.TextColor3 = LABEL_COLOR
	label.TextStrokeColor3 = LABEL_STROKE
	label.TextStrokeTransparency = 0
	label.Text = ("+$%s"):format(formatMoney(payout))
	label.Parent = billboard

	-- Pops in, rises, and fades over the back half
	local pop = Instance.new("UIScale")
	pop.Scale = 0.3
	pop.Parent = label
	tween(pop, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
	tween(billboard, LABEL_TIME, { StudsOffsetWorldSpace = Vector3.yAxis * LABEL_RISE }, Enum.EasingStyle.Sine)
	task.delay(LABEL_TIME * 0.55, function()
		if label.Parent then
			tween(label, LABEL_TIME * 0.45, { TextTransparency = 1, TextStrokeTransparency = 1 })
		end
	end)
	self.labelUntil = os.clock() + LABEL_TIME
end

-- The chips and coins in the air at `now`, gathered for the frame's move:
-- true while any are
function Grind:_stepBits(now: number): boolean
	local any = false

	local chipFall = Vector3.yAxis * (-0.5 * CHIP_GRAVITY)
	for _, chip in self.chips do
		if not chip.gone then
			local age = now - chip.born
			if age >= chip.life then
				chip.gone = true
				chip.part:Destroy()
			else
				any = true
				local position = chip.from + chip.velocity * age + chipFall * (age * age)
				local shrink = 1 - smoothstep((age / chip.life - 0.7) / 0.3)
				local size = chip.size * math.max(shrink, 0.05)
				if (size - chip.part.Size).Magnitude > 1e-3 then
					chip.part.Size = size
				end
				moveParts[#moveParts + 1] = chip.part
				moveFrames[#moveFrames + 1] = CFrame.new(position) * CFrame.fromAxisAngle(chip.axis, chip.spin * age) * chip.facing
			end
		end
	end

	local coinFall = Vector3.yAxis * (-0.5 * COIN_GRAVITY)
	for _, coin in self.coins do
		if not coin.gone then
			local age = now - coin.born
			if age >= COIN_LIFE then
				coin.gone = true
				coin.part:Destroy()
			else
				any = true
				local position = coin.from + coin.velocity * age + coinFall * (age * age)
				local shrink = 1 - smoothstep((age / COIN_LIFE - 0.7) / 0.3)
				local size = COIN_SIZE * math.max(shrink, 0.05)
				if math.abs(size - coin.part.Size.Y) > 1e-3 then
					coin.part.Size = Vector3.new(COIN_THICKNESS, size, size)
				end
				moveParts[#moveParts + 1] = coin.part
				moveFrames[#moveFrames + 1] = CFrame.new(position) * CFrame.fromAxisAngle(coin.axis, coin.spin * age) * coin.facing
			end
		end
	end
	return any
end

--------------------------------------------------------------------------------
-- First person

--[=[
	The grinder's own view of it: the view's arms, where the sack goes in the
	view (from how big it is), the player's own nudge of the camera, and their
	real arms out of sight meanwhile. A view of theirs still playing out the
	grind before is let go of first.
]=]
function Grind:_startView()
	local previous = latest[self.player]
	if previous and previous ~= self and previous.view and not previous.view.ended then
		previous:_endView()
	end

	local hidden = {}
	for _, name in { "Right Arm", "Left Arm" } do
		local arm = self.character:FindFirstChild(name)
		if arm then
			if isLook(arm) then
				table.insert(hidden, arm)
			end
			for _, look in looksOf(arm) do
				table.insert(hidden, look)
			end
		end
	end

	-- Held HOLD_RAISE over where it would be, and popped up into there and
	-- dipped into the scoop from where it would be, as ever
	local size = self.size
	local low = Vector3.new(
		0,
		-(VIEW_HOLD_DOWN + size.Y * VIEW_HOLD_SIZE_SHARE),
		-(VIEW_HOLD_OUT + size.Z * VIEW_HOLD_SIZE_SHARE)
	)
	local armsRig, arms = buildViewArms(self.character, self.folder)

	self.view = {
		head = self.character:FindFirstChild("Head"),
		spots = {
			hold = low + Vector3.yAxis * HOLD_RAISE,
			from = low + VIEW_POP_BELOW - Vector3.yAxis * (size.Y * 0.3),
			scoop = low + VIEW_SCOOP_BY - Vector3.yAxis * (size.Y * 0.25),
			release = Vector3.new(0, VIEW_RELEASE_UP, -(VIEW_RELEASE_OUT + size.Z * 0.5)),
		},
		armsRig = armsRig,
		arms = arms,
		hidden = hidden,
		hands = {},
		-- Turned for them, as laid on last frame
		yaw = 0,
		pitch = 0,
		-- Where they looked when it began, what they have turned it by since
		-- (before its limits), and where it was last laid on
		startPitch = nil,
		startYaw = nil,
		rawPitch = 0,
		rawYaw = 0,
		lastPitch = nil,
		lastYaw = nil,
		lastAt = nil,
		-- What they have turned it by, sprung (Spr drives instances)
		nudgePitch = Instance.new("NumberValue"),
		nudgeYaw = Instance.new("NumberValue"),
		fovApplied = 0,
		fovWritten = nil,
	}
end

--[=[
	The view let go of: its arms gone, the real ones back, and the field of
	view as it was. Cut short while still turned, it is put back where the
	player was looking, nudge and all.
]=]
function Grind:_endView()
	local view = self.view
	if not view or view.ended then
		return
	end
	view.ended = true

	for _, look in view.hidden do
		look.LocalTransparencyModifier = 0
	end
	if view.armsRig then
		view.armsRig:Destroy()
		view.armsRig = nil
	end
	for _, value in { view.nudgePitch, view.nudgeYaw } do
		Spr.stop(value)
		value:Destroy()
	end

	local camera = workspace.CurrentCamera
	if camera then
		if view.startPitch and not isThirdPerson() then
			local pitch, yaw = camera.CFrame:ToOrientation()
			camera.CFrame = CFrame.new(camera.CFrame.Position)
				* CFrame.fromOrientation(math.clamp(pitch - view.pitch - (view.kick or 0), -1.4, 1.4), yaw - view.yaw, 0)
		end
		if view.fovWritten and math.abs(camera.FieldOfView - view.fovWritten) < 1e-3 then
			camera.FieldOfView -= view.fovApplied
		end
	end
	view.yaw, view.pitch, view.kick, view.fovApplied = 0, 0, 0, 0
	self:_setFade(0)
end

-- Where the eye is: just in front of the head, where FpsCamera puts it in
-- first person
function Grind:_eye(camera: Camera): Vector3
	local head = self.view.head
	if head and head.Parent and head:IsA("BasePart") then
		return (head.CFrame * CFrame.new(0, head.Size.Y / 2.5, -1)).Position
	end
	return camera.CFrame.Position
end

-- What the view watches: the mouth -- and, while the sack flies, partway onto it
function Grind:_watchPoint(): Vector3
	local aim = self.mouth + self.mouthUp * AIM_ABOVE
	if self.releasedAt and not self.landedAt and self.center then
		return aim:Lerp(self.center.Position, FLIGHT_WATCH)
	end
	return aim
end

-- When the view starts going back to where the player was looking, for a
-- grind that never paid out: nil while it is still under way (once it pays,
-- the view is handed back where it is instead -- stepFreeCamera)
function Grind:_viewEndsAt(): number?
	if self.refusedAt then
		return self.refusedAt + PUT_AWAY_TIME
	end
	return self.lostAt
end

-- What the view adds on top of where it looks this frame: pitch and roll in
-- degrees, field of view in degrees -- and whether anything is still shaking
function Grind:_viewKicks(now: number): (number, number, number, boolean)
	local pitch, roll, fov = cameraKeysAt(VIEW_POP_CAMERA, now - self.startedAt)
	local busy = now - self.startedAt < VIEW_POP_CAMERA[#VIEW_POP_CAMERA][1]
	if self.goAt then
		local p, r, f = cameraKeysAt(VIEW_THROW_CAMERA, now - self.goAt)
		pitch += p
		roll += r
		fov += f
		busy = busy or now - self.goAt < VIEW_THROW_CAMERA[#VIEW_THROW_CAMERA][1]
	end

	if self.landedAt then
		local s = now - self.landedAt
		if s < VIEW_LAND_TIME then
			busy = true
			local fade = 1 - s / VIEW_LAND_TIME
			pitch += VIEW_LAND_SHAKE * math.sin(s * 70) * fade
			fov -= VIEW_LAND_FOV * fade
		end
		-- The machine rumbling while it chews
		local chewed = self.landedAt + GRIND_TIME
		if now < chewed + 0.1 then
			busy = true
			local fade = smoothstep(s / 0.08) * (1 - smoothstep((now - chewed) / 0.1))
			local n = now * VIEW_RUMBLE_SPEED
			pitch += VIEW_RUMBLE * 2 * math.noise(n, 0.5) * fade
			roll += VIEW_RUMBLE * 2 * math.noise(0.5, n) * fade
		end
	end

	if self.paidAt then
		local p = (now - self.paidAt) / VIEW_PAYOUT_TIME
		if p < 1 then
			busy = true
			fov += VIEW_PAYOUT_FOV * math.sin(math.pi * clamp01(p))
		end
	end
	return pitch, roll, fov, busy
end

--[=[
	The grinder's view this frame (after the camera scripts), in first person:
	turned onto the machine's mouth as the sack comes out, dipping into the
	scoop and kicking up with the heave, following the sack in, jolted as it
	lands and rumbling while the machine chews -- and, the moment the money is
	out, handed back to the player where it is (stepFreeCamera). Until then
	their mouse still nudges it, within limits (NUDGE_YAW); put away, it is
	eased back to where they were looking. True while any of it is left.
]=]
function Grind:stepCamera(now: number): boolean
	local view = self.view
	local camera = workspace.CurrentCamera
	if not view or view.ended or not camera then
		return false
	end
	-- Zoomed out, or the camera taken over: nothing to play it with
	if isThirdPerson() or camera.CameraType == Enum.CameraType.Scriptable then
		self:_endView()
		return false
	end
	if self.paidAt then
		return self:stepFreeCamera(now, camera)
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
	local yawMoved = wrapAngle(yawNow - view.lastYaw)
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
	local basePitch, baseYaw = view.startPitch, view.startYaw

	-- How far onto it: in as the sack comes out, all the way until the money
	-- is out and a moment more, then back out
	local endAt = self:_viewEndsAt()
	local weight = smoothstep(t / FOLLOW_IN)
	if endAt then
		weight *= 1 - smoothstep((now - endAt) / FOLLOW_OUT)
	end

	local wantYaw, wantPitch = 0, 0
	if weight > 0 then
		local toward = self:_watchPoint() - self:_eye(camera)
		local across = flat(toward)
		if across.Magnitude > 1e-3 then
			local heading = math.atan2(-across.X, -across.Z)
			local pitch = math.clamp(math.atan2(toward.Y, across.Magnitude), VIEW_PITCH_MIN, VIEW_PITCH_MAX)
			wantYaw = wrapAngle(heading - baseYaw) * weight
			wantPitch = (pitch - basePitch) * weight
		end
	end

	-- Kept up with closely, rather than jumped to
	local follow = 1 - math.exp(-FOLLOW_RATE * dt)
	view.yaw += (wantYaw - view.yaw) * follow
	view.pitch += (wantPitch - view.pitch) * follow

	-- Turned for them, their own nudge on top, and the feel of it on top of that
	local kick, roll, fov, shaking = self:_viewKicks(now)
	view.kick = math.rad(kick)
	local pitch = math.clamp(basePitch + view.pitch + view.nudgePitch.Value + view.kick, -1.4, 1.4)
	local yaw = baseYaw + view.yaw + view.nudgeYaw.Value
	camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.fromOrientation(pitch, yaw, 0) * CFrame.Angles(0, 0, math.rad(roll))
	view.lastPitch, view.lastYaw = pitch, yaw

	-- The field of view, over whatever else sets it: anything that wrote it
	-- since this did is the new base
	local current = camera.FieldOfView
	local base = if view.fovWritten and math.abs(current - view.fovWritten) < 1e-3 then current - view.fovApplied else current
	camera.FieldOfView = base + fov
	view.fovApplied = fov
	view.fovWritten = base + fov

	-- Back where the player looks: done
	local back = endAt ~= nil
		and now >= endAt + FOLLOW_OUT
		and math.abs(view.yaw) < 2e-3
		and math.abs(view.pitch) < 2e-3
	if back and not shaking and not self:_inView() then
		self:_endView()
		return false
	end
	return true
end

--[=[
	The view once the money is out: the player's own again, from wherever it
	was looking -- nothing turns it or holds it in any more. Only the last of
	the rumble and the field of view's punch still play, laid on by how much
	they change from frame to frame, so the mouse moves it freely underneath.
	Over once they have.
]=]
function Grind:stepFreeCamera(now: number, camera: Camera): boolean
	local view = self.view
	if not view.free then
		-- Handed over where it is: nothing left to turn back on the way out
		view.free = true
		view.yaw, view.pitch = 0, 0
		Spr.stop(view.nudgePitch)
		Spr.stop(view.nudgeYaw)
	end

	local kick, roll, fov, shaking = self:_viewKicks(now)
	local kickNow = math.rad(kick)
	local pitchNow, yawNow = camera.CFrame:ToOrientation()
	local pitch = math.clamp(pitchNow + kickNow - (view.kick or 0), -1.4, 1.4)
	view.kick = kickNow
	camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.fromOrientation(pitch, yawNow, 0) * CFrame.Angles(0, 0, math.rad(roll))

	local current = camera.FieldOfView
	local base = if view.fovWritten and math.abs(current - view.fovWritten) < 1e-3 then current - view.fovApplied else current
	camera.FieldOfView = base + fov
	view.fovApplied = fov
	view.fovWritten = base + fov

	if not shaking and not self:_inView() then
		self:_endView()
		return false
	end
	return true
end

--[=[
	Where the sack is in the view at `t` -- where it looks to be -- how far it
	tips, and its size: popping up into the hands, bobbing while it is held,
	down into the scoop and up to where it is let go; put away, it sinks and
	shrinks to nothing.
]=]
function Grind:_viewSpot(view, t: number, now: number): (Vector3, number, number)
	local spots = view.spots
	local spot, tilt
	local scale = self:_popScale(t)

	if self.refusedAt then
		local u = clamp01((now - self.refusedAt) / PUT_AWAY_TIME)
		spot = (view.lastSpot or spots.hold) - Vector3.yAxis * (0.8 * easeInQuad(u))
		tilt = view.lastTilt or VIEW_HOLD_TILT
		scale *= 1 - easeInQuad(u)
		return spot, tilt, scale
	end

	if self.goAt then
		local g = now - self.goAt
		local scooped = SCOOP_TIME * VIEW_SCOOP_SHARE
		if g < scooped then
			local u = smoothstep(g / scooped)
			spot = view.heldAt:Lerp(spots.scoop, u)
			tilt = view.heldTilt + (VIEW_SCOOP_TILT - view.heldTilt) * u
		else
			local u = clamp01((g - scooped) / math.max(self.releaseAt - self.goAt - scooped, 1e-3)) ^ VIEW_HEAVE_EASE
			spot = spots.scoop:Lerp(spots.release, u)
			tilt = VIEW_SCOOP_TILT + (VIEW_RELEASE_TILT - VIEW_SCOOP_TILT) * u
		end
	else
		local bob = VIEW_BOB * math.sin(t * VIEW_BOB_SPEED) * smoothstep((t - POP_TIME) / 0.2)
		spot = spots.from:Lerp(spots.hold, easeOutBack(t / POP_TIME)) + Vector3.yAxis * bob
		tilt = VIEW_HOLD_TILT
	end
	view.lastSpot, view.lastTilt = spot, tilt
	return spot, tilt, scale
end

--[=[
	The view's hands and the sack in them this frame, where the eye is (after
	FpsCamera has put the camera at the head): the sack popping up into the
	hands as they come up for it, held low, down into the scoop and swung up
	and let go -- stood where it looks to be, at its real size, so nothing
	changes on screen, and flown on from there -- then the hands opening after
	it and dropping out of sight. True while there is still any of it to show.
]=]
function Grind:stepView(now: number): boolean
	local view = self.view
	local camera = workspace.CurrentCamera
	if not view or view.ended or not camera then
		return false
	end
	-- Zoomed out, or nobody left to hold it: the view is over, and anything
	-- still in its hands goes on from where it is
	if isThirdPerson() or not self.character.Parent then
		self:_endView()
		return false
	end
	local t = now - self.startedAt
	local eye = camera.CFrame
	local facing = flat(eye.LookVector)
	local level = if facing.Magnitude > 1e-3 then CFrame.lookAt(Vector3.zero, facing.Unit) else eye.Rotation

	-- The grinder's own arms kept out of sight: the camera scripts write this too
	for _, look in view.hidden do
		look.LocalTransparencyModifier = 1
	end

	-- The sack, while it is the view's to hold
	local holding = false
	local spot, drawn = Vector3.zero, 0
	if self.sack and not self.releasedAt then
		local at, tilt, scale = self:_viewSpot(view, t, now)
		local rotation = level * CFrame.Angles(tilt, 0, 0)
		if self.goAt and now >= self.releaseAt then
			self:_place(CFrame.new(eye * at) * rotation, scale)
			self:_letGo(now)
		else
			spot = at * VIEW_SCALE
			drawn = scale * VIEW_SCALE
			self:_place(CFrame.new(eye * spot) * rotation, drawn)
			self:_setFade(VIEW_FADE)
			self.placed = true
			holding = true
		end
	end

	-- The hands: up from below to take it, on its sides while it is held,
	-- open after it once it has gone, and down out of sight; put away, down
	-- with it
	local width = self.size.X
	local gone = if self.releasedAt
		then now - self.releasedAt >= VIEW_GONE_TIME
		else self.refusedAt ~= nil and not holding and now - self.refusedAt >= PUT_AWAY_TIME + 0.15
	for side, arm in view.arms do
		local mirror = Vector3.new(side, 1, 1) * VIEW_SCALE
		local hand
		if holding then
			local grip = spot
				+ Vector3.new(side * (width * 0.5 * drawn + VIEW_GRIP.X * VIEW_SCALE), VIEW_GRIP.Y * VIEW_SCALE, VIEW_GRIP.Z * VIEW_SCALE)
			local from = (VIEW_SHOULDER + VIEW_REACH_FROM) * mirror
			hand = from:Lerp(grip, easeOutBack(t / VIEW_CATCH))
			view.hands[side] = hand
		elseif self.releasedAt then
			local since = now - self.releasedAt
			local released = view.hands[side] or VIEW_OPEN * mirror
			local open = VIEW_OPEN * mirror
			if since < VIEW_OPEN_TIME then
				hand = released:Lerp(open, easeOutCubic(since / VIEW_OPEN_TIME))
			else
				hand = open:Lerp(VIEW_GONE * mirror, easeInQuad((since - VIEW_OPEN_TIME) / (VIEW_GONE_TIME - VIEW_OPEN_TIME)))
			end
		else
			local since = if self.refusedAt then now - self.refusedAt - PUT_AWAY_TIME else 1
			hand = (view.hands[side] or VIEW_GONE * mirror):Lerp(VIEW_GONE * mirror, easeInQuad(since / 0.15))
		end

		if not gone then
			placeViewArm(arm, eye, VIEW_SHOULDER * mirror, hand)
		elseif arm.Transparency ~= 1 then
			arm.Transparency = 1
		end
	end

	return holding or not gone
end

--------------------------------------------------------------------------------
-- Each frame

-- Everything but the body and the view at `now` (Heartbeat): true while
-- anything of the grind is still playing
function Grind:step(now: number): boolean
	local busy = (not self.poseDone and self.rig ~= nil) or (self.view ~= nil and not self.view.ended)
	if self:_stepSack(now) then
		busy = true
	end
	if self:_stepBits(now) then
		busy = true
	end
	if self.labelUntil and now < self.labelUntil then
		busy = true
	end
	if self.light and self.light.Brightness > 0.01 then
		busy = true
	end
	-- The last of the ring, the flashes and the dust
	if self.paidAt and now - self.paidAt < math.max(RING_TIME, FLASH_TIME, 0.8) then
		busy = true
	end
	return busy
end

function Grind:_stopGrindSound()
	if self.stopGrindSound then
		self.stopGrindSound()
		self.stopGrindSound = nil
	end
end

function Grind:destroy()
	self:_stopGrindSound()
	self:_releaseBody()
	self:_endView()
	self:_dropSack()
	self.folder:Destroy()
	if latest[self.player] == self then
		latest[self.player] = nil
	end
end

--------------------------------------------------------------------------------
-- Running them

local function unbindView()
	if viewBound then
		viewBound = false
		RunService:UnbindFromRenderStep(VIEW_CAMERA_BIND)
		RunService:UnbindFromRenderStep(VIEW_HANDS_BIND)
	end
end

local function disconnectIfIdle()
	local viewing = false
	for _, grind in grinds do
		if grind.view and not grind.view.ended then
			viewing = true
		end
	end
	if not viewing then
		unbindView()
	end

	if #grinds > 0 or next(machines) ~= nil then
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
	for _, grind in grinds do
		local ok, problem = pcall(grind.stepPose, grind, now)
		if not ok then
			warn("[BoneGrind]", problem)
			pcall(grind._releaseBody, grind)
		end
	end
end

local function stepAll()
	local now = os.clock()
	table.clear(moveParts)
	table.clear(moveFrames)

	for index = #grinds, 1, -1 do
		local grind = grinds[index]
		local ok, busy = pcall(grind.step, grind, now)
		if not ok then
			warn("[BoneGrind]", busy)
		end
		if not ok or not busy then
			table.remove(grinds, index)
			-- Its bits are going with it: none of them may be moved this frame
			for i = #moveParts, 1, -1 do
				if moveParts[i]:IsDescendantOf(grind.folder) then
					table.remove(moveParts, i)
					table.remove(moveFrames, i)
				end
			end
			pcall(grind.destroy, grind)
		end
	end

	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end

	local ok, problem = pcall(stepMachines, now)
	if not ok then
		warn("[BoneGrind]", problem)
		table.clear(machines)
	end

	disconnectIfIdle()
end

-- The grinder's camera, after the camera scripts
local function viewCameraAll()
	local now = os.clock()
	for _, grind in grinds do
		if grind.view and not grind.view.ended then
			local ok, problem = pcall(grind.stepCamera, grind, now)
			if not ok then
				warn("[BoneGrind]", problem)
				pcall(grind._endView, grind)
			end
		end
	end
end

-- The grinder's view's hands and sack, where the eye ends up
local function viewHandsAll()
	local now = os.clock()
	for _, grind in grinds do
		if grind.view and not grind.view.ended then
			local ok, problem = pcall(grind.stepView, grind, now)
			if not ok then
				warn("[BoneGrind]", problem)
				pcall(grind._endView, grind)
			end
		end
	end
end

local function begin(player: Player, machine: () -> Instance?, confirmed: boolean, onto)
	-- Their last sack still in their hands: this one is not there to throw yet
	local last = latest[player]
	if last and last.sack and not (last.releasedAt or last.refusedAt) then
		return nil
	end

	local ok, grind = pcall(Grind.new, player, machine, confirmed, onto)
	if not ok then
		warn("[BoneGrind] could not start the grind:", grind)
		return nil
	end
	if not grind then
		return nil
	end

	latest[player] = grind
	table.insert(grinds, grind)
	if not stepped then
		stepped = RunService.Stepped:Connect(Profiler.wrap("Grinder pose", poseAll))
	end
	if not heartbeat then
		heartbeat = RunService.Heartbeat:Connect(Profiler.wrap("Grinder step", stepAll))
	end
	if grind.view and not viewBound then
		viewBound = true
		RunService:BindToRenderStep(VIEW_CAMERA_BIND, VIEW_CAMERA_PRIORITY, Profiler.wrap("Grinder camera", viewCameraAll))
		RunService:BindToRenderStep(VIEW_HANDS_BIND, VIEW_HANDS_PRIORITY, Profiler.wrap("Grinder hands", viewHandsAll))
	end
	return grind
end

--------------------------------------------------------------------------------
-- What the rest of the game tells it

--[=[
	The local player has asked to grind their bones at `machine()` -- the
	machine standing now. The sack comes out at once, and is heaved in once
	the server agrees (confirm, with what it paid) or put away if it does not
	(refuse). Returns what to tell that to, or nil when nothing is playing --
	a sack of theirs still in their hands, or nothing to play it with. With
	`onto`, sold onto the train instead (see the top).
]=]
function BoneGrind.windUp(player: Player, machine: () -> Instance?, onto: any?)
	local ok, grind = pcall(begin, player, machine, false, onto)
	if not (ok and grind) then
		return nil
	end
	return {
		confirm = function(_, payout: number?)
			local done, problem = pcall(grind.confirm, grind, payout)
			if not done then
				warn("[BoneGrind] confirm:", problem)
			end
		end,
		refuse = function(_)
			local done, problem = pcall(grind.refuse, grind)
			if not done then
				warn("[BoneGrind] refuse:", problem)
			end
		end,
	}
end

--[=[
	`player` -- anyone but the local player -- has just ground their bones at
	`machine()` (or, with `onto`, sold them onto the train): the whole of it
	plays out from here. True when it does.
]=]
function BoneGrind.play(player: Player, machine: () -> Instance?, onto: any?): boolean
	local ok, grind = pcall(begin, player, machine, true, onto)
	return ok and grind ~= nil
end

-- A sack as the grinder throws it (Assets.Bones.BoneSack, in a model of its
-- own), for the train to stand the ones it carries (TrainCargoController)
BoneGrind.newSack = newSack

--[=[
	Whether `player` stands near enough `machine` for their bones all going at
	once to have been a grind there: the prompt's reach, and a little over.
]=]
function BoneGrind.near(player: Player, machine: Instance?): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local mouth = mouthOf(machine)
	if not (root and root:IsA("BasePart") and mouth) then
		return false
	end
	return (root.Position - mouth).Magnitude <= GRIND_REACH
end

Players.PlayerRemoving:Connect(function(player)
	latest[player] = nil
	posing[player] = nil
end)

return BoneGrind
