--!nonstrict

--[=[
	A barrel sold at the train, as every client sees it: the seller turns to
	the sell point (the train's platform, tagged TrainSell -- trainSell) and
	throws the barrel onto it with their whole body -- or, standing too close to throw, slams it
	down in front of them -- and it is swallowed for coins.

	  Turn           the body turns on the spot to face the sell point, with a
	                 shuffle of the feet, however far round it is
	  Wind-up        the arms take the barrel back behind the head, the body
	                 leans back, the head looks up, the front foot steps in
	  Throw          the arms whip it over and forward, the body lunges into
	                 it, the head nods -- and the barrel leaves the hands in
	                 front of the face
	  (or Slam)      too close for that: the barrel comes over and down in
	                 front, the body bending into it, and is let go just off
	                 the floor, upright
	  Follow-through the arms carry on down, the body settles, and eases back
	                 into whatever it was doing
	  Flight         a low lob onto the sell point, righting itself as it
	                 comes down (a slammed barrel only drops the last bit)
	  Swallow        it is gulped down: it swells, spins and sinks out of sight
	  Cash           gold coins burst out and rain back, a gold ring spreads,
	                 the platform flashes, and the seller sees what it paid float
	                 up off it ("+$45")

	The body is posed by hand, joint by joint, on the R6 rig: every Motor6D's
	Transform is laid over what the animations gave it this frame, the torso
	leaning about the hips and the legs turned back against the lean so the
	feet stay on the ground. The turn is the root joint turning the whole body
	about its middle -- no physics touched, so every client can show it, as
	every client poses every seller (the way CarryPoseController poses the
	carrying arms, which it hands over for this). For the seller's own
	character the real facing is set to the turned one at the end, where it
	shows no change, so nobody turns back afterwards.

	First person -- the seller's own view, when that is how they look -- is
	played for the camera rather than the body, which is mostly out of sight
	there and whose arms are far too short to reach into view: the camera
	turns to face the sell point and looks at it, and a pair of arms dressed
	as the seller's own (the way the blaster dresses its view model) comes up
	from the bottom of the screen to take the barrel as it comes down from
	over the head, draws it in, and shoves it out -- the camera dipping into
	the shove, the field of view punching, a jolt when it lands. Too near the
	sell point for that, it is lifted and slammed down onto it instead. The
	real arms are hidden meanwhile; everyone else sees the full-body throw.

	The view is drawn the way view models are: at half size and half the
	distance, which looks the same on screen but keeps it within reach, so it
	never pokes into the train in front. Let go, it is put where
	it looks to be, at full size -- nothing changes on screen -- and flies
	from there.

	PetrolController hands the barrels over the moment the server takes them
	(Barrel cleared on a sale): from then on they belong to this, and it
	destroys them when it is done. Which disappearances were sales: for the
	local player, the one it asked for (PetrolController:SellBarrel); for
	anyone else, a barrel gone while the train is in and they stand within
	reach of the sell point -- the only place a barrel is sold.

	Everything is local, anchored and moved by hand: the barrels with PivotTo,
	the coins in one BulkMoveTo, the ring, flash and label by tween.

	Since 12-02 the barrels sold stay on the train, on its platform's slots,
	and leave with it at night (TrainCargoController):

	  BarrelSell.sellOnto   the throw, each barrel onto its own slot on the
	                        train, the money coming out as it lands -- and it
	                        stays there, handed over to the train
	  BarrelSell.riseOnto   the stacker's sold at its SELL board: nobody throws
	                        them -- one after another each sinks into the
	                        ground where it stands and comes up spinning from
	                        under the train into its slot, the money coming
	                        out as it lands
	  BarrelSell.play       (above) only when there is no free slot for them

	More ways the same throw is played:

	  BarrelSell.stack      onto the stacker by the train (StackerController):
	                        turned to and thrown or slammed the same way, but
	                        each barrel lobbed onto its own place there, landing
	                        upright with the drop heard, and handed over to stay
	                        -- nothing swallowed, no coins, no money sounds
	  BarrelSell.sellLoose  barrels sold off the stacker: nobody throws them, and
	                        they never leave it -- one after another along it,
	                        each swells up off its place, turns and shrinks away
	                        into its coins right where it stood
]=]

local Profiler = shared("Profiler")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local CarryPoseController = shared("CarryPoseController")
local isThirdPerson = shared("isThirdPerson")
-- Where a sold barrel goes: the platform on the train, tagged TrainSell
-- (the user, 12-02), the Sell prompt's; it lights up as the money comes out
local trainSell = shared("trainSell")

local BarrelSell = {}

-- How near the sell point someone has to be for their barrel going to be a
-- sale: the Sell prompt's reach (twice PromptConfig.MaxDistance, 60 --
-- TrainController's SELL_REACH_MULTIPLIER), and a little over
local SELL_REACH = 70

-- How long after asking to sell the barrel going is still that sale
local SELL_CONFIRM_WINDOW = 3

--------------------------------------------------------------------------------
-- The body

--[=[
	The pose at each moment of a throw. Angles in radians:

	  arm     the arms' swing about the shoulders: 0 hanging, pi/2 out in
	          front, pi straight up (as they carry), past pi behind the head
	  inward  the arms leaning in toward each other, so the hands meet
	  lift    the arms raised along the torso, in studs (as they carry)
	  lean    the torso about the hips: forward is positive
	  front   the front (left) leg's swing, forward positive -- a step
	  back    the back (right) leg's swing, back negative
	  head    the head about the neck: looking up is positive

	The first is the carrying pose exactly, so taking the arms over from
	CarryPoseController moves nothing. `snap` is the key the arms snap
	through, faster and faster -- the throw itself. Times are from the end of
	the turn.
]=]
local THROW_KEYS = {
	snap = 2,
	{ t = 0.00, arm = math.pi, inward = 0.00, lift = 0.50, lean = 0.00, front = 0.00, back = 0.00, head = 0.10 },
	{ t = 0.22, arm = 1.17 * math.pi, inward = 0.16, lift = 0.55, lean = -0.22, front = 0.15, back = -0.10, head = 0.30 },
	{ t = 0.36, arm = 0.50 * math.pi, inward = 0.06, lift = 0.10, lean = 0.32, front = 0.40, back = -0.30, head = -0.15 },
	{ t = 0.56, arm = 0.36 * math.pi, inward = 0.00, lift = 0.00, lean = 0.18, front = 0.32, back = -0.22, head = -0.08 },
}

-- The slam: up a little, then over and down in front, bending into it
local SLAM_KEYS = {
	snap = 2,
	{ t = 0.00, arm = math.pi, inward = 0.00, lift = 0.50, lean = 0.00, front = 0.00, back = 0.00, head = 0.10 },
	{ t = 0.18, arm = 1.08 * math.pi, inward = 0.10, lift = 0.65, lean = -0.12, front = 0.08, back = -0.06, head = 0.25 },
	{ t = 0.34, arm = 0.32 * math.pi, inward = 0.12, lift = 0.00, lean = 0.45, front = 0.30, back = -0.24, head = -0.30 },
	{ t = 0.56, arm = 0.30 * math.pi, inward = 0.06, lift = 0.00, lean = 0.32, front = 0.26, back = -0.20, head = -0.22 },
}

-- The seller's own body while their view does the throw (first person): the
-- arms are the view's then, so only a lean and a step -- which move the head
-- the camera sits at -- in time with the view's shove. Times from the start.
local VIEW_BODY_KEYS = {
	snap = 3,
	{ t = 0.00, arm = math.pi, inward = 0, lift = 0.5, lean = 0.00, front = 0.00, back = 0.00, head = 0.10 },
	{ t = 0.30, arm = math.pi, inward = 0, lift = 0.5, lean = 0.04, front = 0.00, back = 0.00, head = 0.00 },
	{ t = 0.44, arm = math.pi, inward = 0, lift = 0.5, lean = -0.07, front = 0.06, back = -0.04, head = 0.05 },
	{ t = 0.54, arm = math.pi, inward = 0, lift = 0.5, lean = 0.16, front = 0.25, back = -0.20, head = -0.05 },
	{ t = 0.75, arm = math.pi, inward = 0, lift = 0.5, lean = 0.06, front = 0.18, back = -0.14, head = 0.00 },
}

local POSE_FIELDS = { "arm", "inward", "lift", "lean", "front", "back", "head" }

-- Where along the swing forward the barrel leaves the hands. A slammed barrel
-- is let go sooner if it comes within SLAM_RELEASE_HEIGHT of the floor.
local THROW_RELEASE_ARM = 0.8 * math.pi
local SLAM_RELEASE_ARM = 0.39 * math.pi
local SLAM_RELEASE_HEIGHT = 0.4

-- Nearer the sell point than this, across, there is no room to throw: it is
-- slammed down in front instead. Nearer than SLAM_FACE_FROM there is no way to
-- face it either -- it is underfoot -- so it is slammed down where they face.
local CLOSE_RANGE = 3.5
local SLAM_FACE_FROM = 1.2

-- The turn to face the sell point: none for less than TURN_FROM, otherwise
-- longer the further round, within TURN_MAX; the feet shuffle round with it
local TURN_FROM = math.rad(15)
local TURN_BASE = 0.1
local TURN_PER_RADIAN = 0.07
local TURN_MAX = 0.32
local TURN_STEP_FRONT = 0.22
local TURN_STEP_BACK = -0.18

-- The body easing in at the start (the arms are already there), and every
-- joint easing back to the animations once the follow-through is over
local BLEND_IN = 0.1
local BLEND_OUT = 0.3

-- Walking feet win over the throwing stance: legs let go by this speed. The
-- seller's real facing is only turned while they stand still enough.
local LEGS_FREE_SPEED = 7
local STILL_SPEED = 1.5

--------------------------------------------------------------------------------
-- First person: the seller's own view

-- Where the barrel is in the view, in studs from the camera: right, up, back
-- (forward is negative). Held low in front, so what it is thrown at shows
-- over it. Where it looks to be: it is drawn VIEW_SCALE the size, VIEW_SCALE
-- as far.
local VIEW_HOLD = Vector3.new(0, -1.75, -3.6)
local VIEW_PULL = Vector3.new(0, -1.5, -3.0)
local VIEW_SHOVE = Vector3.new(0, -0.95, -4.8)
local VIEW_SLAM_LIFT = Vector3.new(0, -0.2, -2.9)
-- How far it tips as it goes, in radians, its top toward the camera positive.
-- Slammed, it comes down upright.
local VIEW_PULL_TILT = math.rad(10)
local VIEW_SHOVE_TILT = math.rad(-14)
local VIEW_SLAM_LIFT_TILT = math.rad(6)
local VIEW_SCALE = 0.5

-- Nearer the sell point than this, across from where they stand, a push would
-- carry the barrel past it: it is slammed down onto it. Nearer than
-- VIEW_SLAM_NEAREST it is all but underfoot, and slammed onto the floor
-- VIEW_SLAM_AHEAD in front instead.
local VIEW_PUSH_FROM = 6
local VIEW_SLAM_NEAREST = 2.2
local VIEW_SLAM_AHEAD = 2.4

-- The view's arms: where they come up from (off the bottom corner -- the left
-- is this mirrored) and how far below that they start, where a hand takes the
-- barrel (out from its side, at its middle, toward the camera), where they
-- open to after the shove or the slam, and where they go out of sight. Never
-- shorter than an arm, and stretched to reach off the screen. All where they
-- look to be, as the barrel.
local VIEW_SHOULDER = Vector3.new(1.55, -2.6, -0.3)
local VIEW_REACH_FROM = Vector3.new(0, -0.6, -0.8)
local VIEW_GRIP = Vector3.new(0.45, 0.05, 0.3)
local VIEW_OPEN = Vector3.new(1.4, -0.7, -5.2)
local VIEW_SLAM_OPEN = Vector3.new(1.3, -2.2, -4.2)
local VIEW_GONE = Vector3.new(1.7, -3.9, -1.2)
local VIEW_ARM_WIDTH = 1
local VIEW_ARM_MIN = 2

-- The view's timeline, in seconds from the start
local VIEW_BRING = 0.3 -- the barrel down into the hands, as the camera turns
local VIEW_SHRINK_BY = 0.45 -- shrunk to the view's size this far along, still out of sight above
local VIEW_CATCH = 0.22 -- the arms up to take it
local VIEW_PULL_AT = 0.44 -- drawn in (lifted, for a slam)
local VIEW_SHOVE_AT = 0.54 -- shoved out (slammed down)
local VIEW_RELEASE = 0.52 -- and let go
local VIEW_OPEN_AT = 0.68 -- the hands open after it
local VIEW_GONE_AT = 0.95 -- and drop out of sight

-- How see-through a barrel in the view's hands is -- it is right in front of
-- the eyes -- and how quickly it is solid again once let go
local VIEW_FADE = 0
local VIEW_FADE_BACK = 0.15

-- The camera: turned to face where it goes (and left turned), longer the
-- further round, done before the shove; and looking at it within these limits
-- -- or, for a slam, down so that where it is let go is VIEW_SLAM_LOOK below
-- the middle of the screen, and back up afterwards to where it was
local VIEW_TURN_BASE = 0.2
local VIEW_TURN_PER_RADIAN = 0.1
local VIEW_TURN_MIN = 0.25
local VIEW_TURN_MAX = 0.42
local VIEW_PITCH_MIN = math.rad(-25)
local VIEW_PITCH_MAX = math.rad(5)
local VIEW_SLAM_LOOK = math.rad(14)
local VIEW_SLAM_PITCH_MIN = math.rad(-50)
local VIEW_SLAM_PITCH_MAX = 0
local VIEW_PITCH_BACK_AT = 0.95
local VIEW_PITCH_BACK = 0.4

-- The camera's feel through it: { time, pitch (degrees, up positive), roll
-- (degrees), field of view (degrees added) }, eased between
local VIEW_PUSH_CAMERA = {
	{ 0.00, 0, 0, 0 },
	{ 0.30, 0, 0, 0 },
	{ 0.44, 2.5, -0.5, -3 },
	{ 0.54, -4, 2, 6 },
	{ 0.95, 0, 0, 0 },
}
local VIEW_SLAM_CAMERA = {
	{ 0.00, 0, 0, 0 },
	{ 0.30, 0, 0, 0 },
	{ 0.44, 3, 0, -2 },
	{ 0.54, -8, -1.5, 5 },
	{ 0.95, 0, 0, 0 },
}
-- A barrel landing: a short shake and a pinch of field of view
local VIEW_SHAKE_TIME = 0.18
local VIEW_SHAKE = 0.5
local VIEW_SHAKE_FOV = 1.5

-- After the camera scripts (and the blaster's field of view, Camera + 2) for
-- the turn; after FpsCamera has put the camera at the head (1000) for the
-- arms and the barrel, so they sit where the eye is
local VIEW_CAMERA_BIND = "BarrelSellCamera"
local VIEW_CAMERA_PRIORITY = Enum.RenderPriority.Camera.Value + 3
local VIEW_HANDS_BIND = "BarrelSellHands"
local VIEW_HANDS_PRIORITY = 1001

--------------------------------------------------------------------------------
-- The flight, swallow and cash

-- The lob: longer for further, within limits, and rising only this much over
-- the higher of its two ends -- low, so it stays in sight from first person
local FLIGHT_BASE = 0.22
local FLIGHT_PER_STUD = 1 / 38
local FLIGHT_MIN = 0.28
local FLIGHT_MAX = 0.65
local ARC_BASE = 0.35
local ARC_PER_STUD = 0.05
local ARC_MAX = 1.2
-- Further than this it turns once end over end on the way; nearer, it only
-- rights itself
local TUMBLE_FROM = 7
-- A stack lands one barrel after another
local FLIGHT_STAGGER = 0.07
-- Where it arrives: its underside this far over the top of the sell point
local HOVER = 0.3
-- A slammed barrel's drop to the floor, and how much longer each one stacked
-- on it takes to come down after it
local SLAM_DROP = 0.1
local SLAM_STAGGER = 0.12
-- A stack lands side by side, across the way it was thrown, with this much
-- room between each barrel -- never one inside another
local LAND_GAP = 0.25

-- The swallow: swelling by this much first, then shrinking to nothing as it
-- sinks this many of its own heights, turning as it goes
local SWALLOW_TIME = 0.32
local SWALLOW_GULP = 0.12
local SWALLOW_DEPTH = 0.9
local SWALLOW_SPIN = math.rad(270)

-- Sold where it stands (sellLoose): one after another along the stacker,
-- SOLD_STAGGER apart; each over SOLD_TIME swells up SOLD_LIFT off its place
-- for the first SOLD_POP_SHARE of it, then turns and shrinks away into its
-- coins, settling back down as it goes
local SOLD_STAGGER = 0.12
local SOLD_TIME = 0.5
local SOLD_POP_SHARE = 0.3
local SOLD_LIFT = 0.4

--[=[
	Sold off the stacker onto the train (riseOnto; the user, 12-02: "the
	barrels on the stacker should animate like going into ground, and then
	spawning ... the free spots on the TrainSell, the animation should be like
	the barrel comes spinning from underground to the right spot"). One after
	another, RISE_STAGGER apart: each sinks SINK_DEPTH of its height into the
	ground where it stands over SINK_TIME, turning SINK_SPIN; a moment under
	(UNDER_TIME); then comes up from under the train to its slot -- from
	below the ground there, at least RISE_DEPTH under the slot -- spinning
	RISE_SPIN down to its slot's turn, growing from RISE_FROM_SCALE, and
	popping a little past its place before it settles. Longer the further it
	comes up, within RISE_MIN and RISE_MAX.
]=]
local RISE_STAGGER = 0.18
local SINK_TIME = 0.4
local SINK_DEPTH = 1.15
local SINK_SPIN = math.rad(360)
local UNDER_TIME = 0.12
local RISE_DEPTH = 5
local RISE_BASE, RISE_PER_STUD = 0.45, 0.01
local RISE_MIN, RISE_MAX = 0.5, 0.9
local RISE_SPIN = math.rad(720)
local RISE_FROM_SCALE = 0.7
-- The pop: up to RISE_POP studs over its place by RISE_POP_SHARE of the way,
-- then settled down onto it -- the same however far it came up
local RISE_POP, RISE_POP_SHARE = 0.5, 0.78
-- Stacked in layers, they go from the top one down, a layer at a time (the
-- user, 12-02: "start the animation from the upper layers of the stacks, and
-- once you finished a top layer of barrels, you can go for the one under
-- it"): a lower layer's first barrel sets off LAYER_GAP after the last of the
-- one over it -- once that one is under the ground, and a beat
local LAYER_GAP = SINK_TIME + 0.1
-- A layer's barrels set off over this long at most, however many it holds --
-- RISE_STAGGER apart while that fits: a big stacker's layer of 36 took six
-- seconds and more at it
local LAYER_SPREAD = 2.5
-- Shrinking to this as it sinks, quickly: going down into the barrel under
-- it, the same barrel at the same size would flicker through it
local SINK_SCALE = 0.9

-- The coins: how many a barrel throws out (and the most for one sale), how
-- they fly, and how they look
local COINS_PER_BARREL = 10
local COINS_MAX = 24
local COIN_UP_MIN, COIN_UP_MAX = 14, 21
local COIN_OUT_MIN, COIN_OUT_MAX = 3, 6
local COIN_GRAVITY = 75
local COIN_LIFE = 0.85
local COIN_SPIN_MIN, COIN_SPIN_MAX = math.rad(720), math.rad(1440)
local COIN_SIZE = 0.55
local COIN_THICKNESS = 0.08
local COIN_COLOR = Color3.fromRGB(255, 198, 48)

-- The ring where it went in, the flash on the platform, and the light
local GOLD = Color3.fromRGB(255, 205, 80)
local RING_TIME = 0.45
local RING_FROM, RING_TO = 1, 6
local FLASH_TIME = 0.35
local LIGHT_BRIGHTNESS = 5
local SPARKLES = 16
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"

-- The streak behind a barrel in the air
local TRAIL_LIFE = 0.16
local TRAIL_WIDTH = 0.45

-- What it paid, over where it went in, for the seller: green like the other
-- good news (notifyInfo); how long it is up, how far it rises, and how long
-- after the last barrel went in the answer may still come and be shown
local LABEL_COLOR = Color3.fromRGB(143, 232, 130)
local LABEL_STROKE = Color3.fromRGB(22, 72, 22)
local LABEL_TIME = 1.2
local LABEL_RISE = 3
local LABEL_LATE = 1

local FOLDER_NAME = "BarrelSell"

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

-- Pulls back a little before it goes: the gulp's shrink
local function easeInBack(x: number): number
	x = clamp01(x)
	local c1 = 1.70158
	return (c1 + 1) * x * x * x - c1 * x * x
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

--------------------------------------------------------------------------------
-- The sell point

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

--[=[
	The sell point, if the train drawn has one (trainSell.find): the middle of
	the top of the platform, its middle, and the platform itself, which
	flashes. Measured on the part tagged, or on a tagged model's PrimaryPart
	-- the whole model with none set.
]=]
local function findSellPoint(): (Vector3?, Vector3?, Instance?)
	local platform = trainSell.find()
	if not platform then
		return nil, nil, nil
	end
	local target = if platform:IsA("Model") and platform.PrimaryPart then platform.PrimaryPart else platform
	local low, high = worldBounds(target)
	if not (low and high) then
		return nil, nil, nil
	end
	local middle = (low + high) * 0.5
	return Vector3.new(middle.X, high.Y, middle.Z), middle, platform
end

--[=[
	Whether `player`'s barrel going just now was a sale, for a player whose
	client is not this one: the train is in, and they are within reach of the
	sell point -- the only place a barrel is sold.
]=]
function BarrelSell.nearSellPoint(player: Player): boolean
	if workspace:GetAttribute("TrainState") ~= "AtStation" then
		return false
	end
	local _, middle = findSellPoint()
	local character = player.Character
	local root = character and character.PrimaryPart
	if not (middle and root) then
		return false
	end
	return (root.Position - middle).Magnitude <= SELL_REACH
end

BarrelSell.CONFIRM_WINDOW = SELL_CONFIRM_WINDOW

--------------------------------------------------------------------------------
-- The rig and its pose

local function motor(parent: Instance?, name: string): Motor6D?
	local found = parent and parent:FindFirstChild(name)
	return if found and found:IsA("Motor6D") then found else nil
end

--[=[
	The R6 joints a throw poses, or nil for a character without them -- its
	barrels are then thrown from where they are, without a body behind them.
	The left leg steps forward, the right stays back.
]=]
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
	rig.rightArm = rig.rightShoulder.Part1
	rig.leftArm = rig.leftShoulder.Part1
	if not (rig.rightArm and rig.leftArm) then
		return nil
	end
	local leg = rig.frontHip and rig.frontHip.Part1
	rig.legLength = if leg then leg.Size.Y else 2
	return rig
end

-- When, in `keys`, the arms pass `arm` through the key they snap through,
-- where they speed up as the square of the time
local function releaseTime(keys, arm: number): number
	local from, to = keys[keys.snap], keys[keys.snap + 1]
	local share = math.sqrt(clamp01((arm - from.arm) / (to.arm - from.arm)))
	return from.t + (to.t - from.t) * share
end

local THROW_RELEASE_AT = releaseTime(THROW_KEYS, THROW_RELEASE_ARM)
local SLAM_RELEASE_AT = releaseTime(SLAM_KEYS, SLAM_RELEASE_ARM)

-- The pose `t` seconds into `keys`, written into `out`
local function poseAt(keys, t: number, out)
	if t <= keys[1].t then
		for _, field in POSE_FIELDS do
			out[field] = keys[1][field]
		end
		return out
	end

	for i = 1, #keys - 1 do
		local a, b = keys[i], keys[i + 1]
		if t <= b.t or i == #keys - 1 then
			local u = clamp01((t - a.t) / (b.t - a.t))
			-- Before the snap everything eases in and out; through it the arms
			-- go faster and faster while the body follows smoothly; after it,
			-- everything eases out
			local body, arms
			if i < keys.snap then
				body, arms = smoothstep(u), smoothstep(u)
			elseif i == keys.snap then
				body, arms = smoothstep(u), easeInQuad(u)
			else
				body, arms = easeOutCubic(u), easeOutCubic(u)
			end
			for _, field in POSE_FIELDS do
				local k = if field == "arm" then arms else body
				out[field] = a[field] + (b[field] - a[field]) * k
			end
			return out
		end
	end
	return out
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

	for _, arm in { { rig.rightShoulder, 1 }, { rig.leftShoulder, -1 } } do
		local joint, side = arm[1], arm[2]
		setJoint(
			joint,
			CFrame.new(0, pose.lift, 0)
				* aboutPivot(joint.C1.Position, CFrame.Angles(0, 0, side * pose.inward) * CFrame.Angles(pose.arm, 0, 0)),
			armWeight
		)
	end

	if rig.frontHip then
		setJoint(rig.frontHip, aboutPivot(rig.frontHip.C1.Position, CFrame.Angles(pose.front + pose.lean, 0, 0)), legWeight)
	end
	if rig.backHip then
		setJoint(rig.backHip, aboutPivot(rig.backHip.C1.Position, CFrame.Angles(pose.back + pose.lean, 0, 0)), legWeight)
	end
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

--[=[
	Lifts `model` off the head it is welded to and anchors it where it is, so
	it can be moved by hand. The weld goes first: anchoring a part still
	welded to a character would anchor the character with it.
]=]
local function takeOffHead(model: Model)
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("WeldConstraint") or descendant:IsA("JointInstance") then
			local a, b = descendant.Part0, descendant.Part1
			if (a and not a:IsDescendantOf(model)) or (b and not b:IsDescendantOf(model)) then
				descendant:Destroy()
			end
		end
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
		end
	end
end

-- What of `model` can be made see-through on this screen alone
local function looksOf(model: Model): { Instance }
	local looks = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") or descendant:IsA("Decal") then
			table.insert(looks, descendant)
		end
	end
	return looks
end

--[=[
	A pair of arms for the view, dressed as `character`'s own: their skin, and
	the Shirt they wear -- clothing only draws on parts named Left Arm and
	Right Arm in a model with a Humanoid, so that is what this is, the way
	RealismHelper dresses the blaster's view model. Keyed by side, 1 right and
	-1 left.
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
-- A sale

local Sale = {}
Sale.__index = Sale

-- Every sale playing, and the frame's coins gathered for one BulkMoveTo
local sales = {}
local moveParts: { BasePart } = {}
local moveFrames: { CFrame } = {}
local stepped: RBXScriptConnection? = nil
local heartbeat: RBXScriptConnection? = nil
local viewBound = false

-- [player] = { amount, at } the server's answer for a sale, which can come in
-- before or after the barrels are handed over
local payouts = {}

--[=[
	`options`, both optional:

	  slots     stacked, not sold (BarrelSell.stack): [index in `stack`] = where
	            that barrel lands on the stacker, its middle, upright
	  onLanded  (index, model) for each stacked barrel as it lands: it is the
	            stacker's from then on
	  loose     no body throws them (BarrelSell.sellLoose): they are sold where
	            they stand, never moving off it (_stepSoldInPlace)
	  cash      with slots: sold as they land there, the money coming out of
	            each (BarrelSell.sellOnto) -- landed all the same, to stay
	  rise      with slots: no body throws them; each sinks into the ground
	            where it stands and comes up spinning into its slot, the money
	            coming out as it lands (BarrelSell.riseOnto, _stepRise)
	  riseFrom  with rise: how low, at the most, they come up from (the ground
	            under the train)
	  scales    with slots: [index] = how big that barrel ends up there (1 when
	            not said), to fit its slot
]=]
function Sale.new(player: Player?, stack: { Model }, sellTop: Vector3, sellMiddle: Vector3, flash: Instance?, options)
	options = options or {}
	local self = setmetatable({
		player = player,
		sellTop = sellTop,
		flash = flash,
		barrels = {},
		coins = {},
		pose = {},
		startedAt = os.clock(),
		seller = player ~= nil and player == Players.LocalPlayer,
		mode = "throw",
		keys = THROW_KEYS,
		turnTime = 0,
		turnNow = 0,
		slots = options.slots,
		onLanded = options.onLanded,
		loose = options.loose == true,
		cash = options.cash == true,
		rise = options.rise == true and options.slots ~= nil,
		riseFrom = options.riseFrom,
		scales = options.scales,
	}, Sale)

	self.folder = Instance.new("Folder")
	self.folder.Name = if player then player.Name else "Stacker"
	self.folder.Parent = effectsFolder()

	-- Off the head, each where it is, the stack's order kept: the bottom one
	-- lands first
	for index, model in stack do
		if model and model.Parent then
			local center = model:GetBoundingBox()
			takeOffHead(model)
			model.Parent = self.folder
			table.insert(self.barrels, {
				model = model,
				index = index,
				center = center,
				toPivot = center:ToObjectSpace(model:GetPivot()),
				size = model:GetExtentsSize(),
				scale = 1,
				looks = looksOf(model),
				fade = 0,
			})
		end
	end

	-- Off the stacker one after another, RISE_STAGGER apart -- the first of
	-- each lower layer only LAYER_GAP after the last of the one over it, when
	-- given which layer each is on (`layers`, by the stack's order: the top
	-- one first)
	if self.rise then
		local layers = options.layers
		local inLayer = {}
		for _, barrel in self.barrels do
			local layer = if layers then layers[barrel.index] else nil
			if layer then
				inLayer[layer] = (inLayer[layer] or 0) + 1
			end
		end
		local delay, previous = 0, nil
		for position, barrel in self.barrels do
			local layer = if layers then layers[barrel.index] else nil
			if position > 1 then
				if layer ~= previous then
					delay += LAYER_GAP
				else
					local count = if layer then inLayer[layer] else #self.barrels
					delay += math.min(RISE_STAGGER, LAYER_SPREAD / math.max(count - 1, 1))
				end
			end
			barrel.riseDelay = delay
			previous = layer
		end
	end

	-- The body, if it is one this can pose: its arms are this sale's until
	-- the throw is over. None for barrels going by themselves (loose, rise).
	local rig = if options.loose or self.rise or not player then nil else bindRig(player.Character)
	self.rig = rig
	if rig then
		CarryPoseController:Suspend(rig.character, true)

		-- Too close to throw at it: slammed down in front, faced if it can be
		local across = flat(sellMiddle - rig.root.Position).Magnitude
		if across < CLOSE_RANGE then
			self.mode = "slam"
			self.keys = SLAM_KEYS
		end
		self.faces = self.mode == "throw" or across >= SLAM_FACE_FROM
		-- What it faces: the top of the sell point to throw at, its middle to
		-- slam beside
		self.facePoint = if self.mode == "throw" then sellTop else sellMiddle
		-- The floor they stand on: where a slammed barrel comes down
		self.floorY = rig.root.Position.Y - rig.root.Size.Y * 0.5 - rig.legLength

		-- The seller looking through their own eyes: the view does the throw
		local camera = workspace.CurrentCamera
		if self.seller and camera and camera.CameraType ~= Enum.CameraType.Scriptable and not isThirdPerson() then
			self:_startView(rig, camera, across)
		else
			if self.faces then
				self.turnNow = turnToward(rig.root, self.facePoint)
				local amount = math.abs(self.turnNow)
				if amount >= TURN_FROM then
					self.turnTime = math.min(TURN_BASE + amount * TURN_PER_RADIAN, TURN_MAX)
				end
			end
			self.releaseAt = self.turnTime + (if self.mode == "slam" then SLAM_RELEASE_AT else THROW_RELEASE_AT)
			self.poseEnd = self.turnTime + self.keys[#self.keys].t
		end
	else
		self.releaseAt = 0
		self.floorY = sellTop.Y
	end

	-- One emitter and light for the whole sale, moved to where the money comes out
	local holder = lookPart(self.folder)
	holder.Transparency = 1
	holder.Size = Vector3.one * 0.2
	holder.CFrame = CFrame.new(sellTop)
	local attachment = Instance.new("Attachment")
	attachment.Parent = holder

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
	self.sparkles = sparkles
	self.light = light
	return self
end

--------------------------------------------------------------------------------
-- The body

-- Poses the thrower for this frame (Stepped, after the animations): true
-- while the throw still has the body
function Sale:stepPose(now: number): boolean
	local rig = self.rig
	if not rig or self.poseDone then
		return false
	end
	local t = now - self.startedAt
	if t >= self.poseEnd + BLEND_OUT or not rig.character.Parent or not rig.torso.Parent then
		self:_releaseBody()
		return false
	end

	local out = 1 - smoothstep((t - self.poseEnd) / BLEND_OUT)
	local bodyWeight = smoothstep(t / BLEND_IN) * out
	local speed = flat(rig.root.AssemblyLinearVelocity).Magnitude
	local legWeight = bodyWeight * (1 - clamp01((speed - 1) / (LEGS_FREE_SPEED - 1)))

	-- Facing the sell point, read again each frame from where the body really
	-- faces, so whatever turns it meanwhile -- the seller's own turn below, or
	-- the camera -- is made up. In the seller's own view the camera does the
	-- turn, and takes the body round with it as it always does there.
	local faced = 0
	if self.faces and not self.view then
		self.turnNow = turnToward(rig.root, self.facePoint, self.turnNow)
		faced = if self.turnTime > 0 then smoothstep(t / self.turnTime) else 1
	end

	local pose = self.pose
	if self.view then
		poseAt(self.keys, t, pose)
	elseif t < self.turnTime then
		-- Turning: still carrying, the feet shuffling round
		poseAt(self.keys, 0, pose)
		local step = math.sin(math.pi * t / self.turnTime)
		pose.front = TURN_STEP_FRONT * step
		pose.back = TURN_STEP_BACK * step
	else
		poseAt(self.keys, t - self.turnTime, pose)
	end

	-- The seller's own facing, made the turned one as the pose eases off: the
	-- body faces the same way before and after, so nothing shows, and it does
	-- not turn back. Not while walking, nor while the camera holds the facing.
	if self.seller and not self.view and not self.facingSet and t >= self.poseEnd then
		self.facingSet = true
		local turned = math.abs(self.turnNow) > 0.05
		local still = speed < STILL_SPEED
		local cameraTurns = UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
		if self.faces and turned and still and not cameraTurns then
			rig.root.CFrame = rig.root.CFrame * CFrame.Angles(0, self.turnNow, 0)
			self.turnNow = turnToward(rig.root, self.facePoint, 0)
		end
	end

	applyPose(rig, pose, self.turnNow * faced, bodyWeight, out, legWeight)
	return true
end

-- The arms back to CarryPoseController, and the body to the animations
function Sale:_releaseBody()
	if self.rig and not self.poseDone then
		self.poseDone = true
		CarryPoseController:Suspend(self.rig.character, false)
	end
end

--[=[
	The hands as a frame: between the two of them, up along the arms, right
	across the body. A barrel is held in this frame exactly as it sat on them
	when the throw began. Read off the posed arms (Heartbeat, after the
	frame's pose has been applied), so it is the hands as drawn.
]=]
function Sale:_handsFrame(): CFrame?
	local rig = self.rig
	local right, left = rig.rightArm, rig.leftArm
	if not (right.Parent and left.Parent) then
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

-- Upright, turned the way the body faces: how a slammed barrel is held
function Sale:_uprightFrame(): CFrame
	local right = flat(self.rig.torso.CFrame.RightVector)
	if right.Magnitude < 1e-3 then
		return CFrame.identity
	end
	right = right.Unit
	return CFrame.fromMatrix(Vector3.zero, right, Vector3.yAxis, right:Cross(Vector3.yAxis))
end

--------------------------------------------------------------------------------
-- First person

--[=[
	Sets up the seller's own view of it, with the camera as it is now and the
	sell point `across` from where they stand: a push -- or, too near for one,
	a slam onto it, or onto the floor a step ahead when it is underfoot; the
	body keys that only move the head; the arms; and the seller's real arms
	out of sight meanwhile.
]=]
function Sale:_startView(rig, camera: Camera, across: number)
	local slam = across < VIEW_PUSH_FROM
	self.mode = if slam then "slam" else "throw"
	self.keys = VIEW_BODY_KEYS
	self.faces = across >= SLAM_FACE_FROM
	self.facePoint = self.sellTop
	self.turnTime = 0
	self.turnNow = 0
	self.releaseAt = VIEW_RELEASE
	self.poseEnd = VIEW_BODY_KEYS[#VIEW_BODY_KEYS].t

	local startPitch, startYaw = camera.CFrame:ToOrientation()

	-- How far round the camera turns, for how long it takes
	local turn = 0
	local toward = flat(self.sellTop - rig.root.Position)
	if self.faces and toward.Magnitude > 1e-3 then
		toward = toward.Unit
		turn = math.abs(wrapAngle(math.atan2(-toward.X, -toward.Z) - startYaw))
	end

	-- Where a slam lets go of the bottom barrel: over what it comes down on
	local slamOver = nil
	if slam then
		local slamPoint = self.sellTop
		if across < VIEW_SLAM_NEAREST then
			local ahead = flat(self.sellTop - rig.root.Position)
			if not self.faces or ahead.Magnitude < 1e-3 then
				ahead = flat(camera.CFrame.LookVector)
			end
			ahead = if ahead.Magnitude > 1e-3 then ahead.Unit else Vector3.new(-math.sin(startYaw), 0, -math.cos(startYaw))
			local root = rig.root.Position
			slamPoint = Vector3.new(root.X, self.floorY, root.Z) + ahead * VIEW_SLAM_AHEAD
		end
		local first = self.barrels[1]
		local height = if first then first.size.Y else 2.6
		slamOver = slamPoint + Vector3.yAxis * (height * 0.5 + SLAM_RELEASE_HEIGHT)
		self.slamY = slamPoint.Y
	end

	local armsRig, arms = buildViewArms(rig.character, self.folder)

	-- The seller's own arms, out of their sight while the view's are up
	local hidden = {}
	for _, arm in { rig.rightArm, rig.leftArm } do
		table.insert(hidden, arm)
		for _, look in looksOf(arm :: any) do
			table.insert(hidden, look)
		end
	end

	self.view = {
		head = rig.character:FindFirstChild("Head"),
		startPitch = startPitch,
		startYaw = startYaw,
		yawTo = 0,
		turnTime = math.clamp(VIEW_TURN_BASE + turn * VIEW_TURN_PER_RADIAN, VIEW_TURN_MIN, VIEW_TURN_MAX),
		slamOver = slamOver,
		middle = if slam then VIEW_SLAM_LIFT else VIEW_PULL,
		middleTilt = if slam then VIEW_SLAM_LIFT_TILT else VIEW_PULL_TILT,
		farTilt = if slam then 0 else VIEW_SHOVE_TILT,
		cameraKeys = if slam then VIEW_SLAM_CAMERA else VIEW_PUSH_CAMERA,
		appliedYaw = 0,
		appliedPitch = 0,
		fovApplied = 0,
		fovWritten = nil,
		armsRig = armsRig,
		arms = arms,
		hidden = hidden,
		hands = {},
	}
end

-- The view's arms and the real ones back, and the field of view as it was
function Sale:_endView()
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
	end

	local camera = workspace.CurrentCamera
	if camera and view.fovWritten and math.abs(camera.FieldOfView - view.fovWritten) < 1e-3 then
		camera.FieldOfView -= view.fovApplied
	end
	view.fovApplied = 0
end

-- Where the eye ends up this frame: just in front of the head, where FpsCamera
-- puts it in first person
function Sale:_eye(camera: Camera): Vector3
	local head = self.view.head
	if head and head.Parent and head:IsA("BasePart") then
		return (head.CFrame * CFrame.new(0, head.Size.Y / 2.5, -1)).Position
	end
	return camera.CFrame.Position
end

--[=[
	The camera this frame (after the camera scripts): round to face the sell
	point, from where the body stands, and kept so; up or down to look at it --
	or, for a slam, down so that where it is let go shows VIEW_SLAM_LOOK below
	the middle, and back up to where it was afterwards; the dip and roll of the
	shove, the field of view, and a jolt as it lands. Aimed again each frame,
	since the eye moves with the head. True while there is any of it to play.
]=]
function Sale:stepCamera(now: number): boolean
	local view = self.view
	local camera = workspace.CurrentCamera
	if not view or view.ended or not camera then
		return false
	end
	local t = now - self.startedAt
	local eye = self:_eye(camera)

	local yawTo = view.yawTo
	if self.faces then
		local toward = flat(self.sellTop - self.rig.root.Position)
		if toward.Magnitude > 1e-3 then
			toward = toward.Unit
			local raw = math.atan2(-toward.X, -toward.Z) - view.startYaw
			-- Kept near last frame's, so it never flips round the other way
			yawTo += wrapAngle(raw - yawTo)
			view.yawTo = yawTo
		end
	end

	local pitchTo = 0
	local aim = view.slamOver or self.sellTop + Vector3.yAxis * 0.5
	local toAim = aim - eye
	local level = flat(toAim).Magnitude
	if level > 1e-3 then
		local angle = math.atan2(toAim.Y, level)
		local wanted = if view.slamOver
			then math.clamp(angle + VIEW_SLAM_LOOK, VIEW_SLAM_PITCH_MIN, VIEW_SLAM_PITCH_MAX)
			else math.clamp(angle, VIEW_PITCH_MIN, VIEW_PITCH_MAX)
		pitchTo = wanted - view.startPitch
	end

	local turned = smoothstep(t / view.turnTime)
	local back = if view.slamOver then smoothstep((t - VIEW_PITCH_BACK_AT) / VIEW_PITCH_BACK) else 0
	local kick, roll, fov = cameraKeysAt(view.cameraKeys, t)

	local shaking = false
	if view.shakeAt then
		local s = now - view.shakeAt
		if s < VIEW_SHAKE_TIME then
			shaking = true
			local fade = 1 - s / VIEW_SHAKE_TIME
			kick += VIEW_SHAKE * math.sin(s * 70) * fade
			fov += VIEW_SHAKE_FOV * fade
		end
	end

	-- Turned by what has changed since last frame: the camera scripts carry a
	-- turn from frame to frame, and the mouse still turns it on top
	local yaw = yawTo * turned
	local pitch = pitchTo * turned * (1 - back) + math.rad(kick)
	local pitchNow, yawNow = camera.CFrame:ToOrientation()
	pitchNow = math.clamp(pitchNow + pitch - view.appliedPitch, -1.4, 1.4)
	yawNow += yaw - view.appliedYaw
	view.appliedYaw, view.appliedPitch = yaw, pitch
	camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.fromOrientation(pitchNow, yawNow, 0) * CFrame.Angles(0, 0, math.rad(roll))

	-- The field of view, over whatever else sets it: anything that wrote it
	-- since this did is the new base
	local current = camera.FieldOfView
	local base = if view.fovWritten and math.abs(current - view.fovWritten) < 1e-3 then current - view.fovApplied else current
	camera.FieldOfView = base + fov
	view.fovApplied = fov
	view.fovWritten = base + fov

	local lasts = if view.slamOver then VIEW_PITCH_BACK_AT + VIEW_PITCH_BACK else view.cameraKeys[#view.cameraKeys][1]
	return shaking or t < lasts
end

--[=[
	The bottom barrel of the stack in the view at `t`, from the eye `eye`, with
	`level` the way it faces turned level: where it is drawn and at what size
	-- nearer and smaller than it looks -- and where a full-size barrel would
	have to stand to look the same.
]=]
function Sale:_viewFrame(view, eye: CFrame, level: CFrame, t: number): (CFrame, number, CFrame)
	if t < VIEW_BRING then
		-- Down from over the head: forward over the top of the view, still
		-- above it, then down into the hands; shrunk to the view's size before
		-- it shows. Laid out level, so "over" is over the eye whichever way it
		-- looks.
		local u = easeOutCubic(t / VIEW_BRING)
		local scale = 1 - (1 - VIEW_SCALE) * smoothstep(u / VIEW_SHRINK_BY)
		local levelFrame = CFrame.new(eye.Position) * level
		local from = view.bringFrom
		local to = levelFrame:PointToObjectSpace(eye * (VIEW_HOLD * VIEW_SCALE))
		local over = Vector3.new(from.X * 0.5, math.max(from.Y, 1) + 0.5, math.min(from.Z, 0) - 1)
		local above = Vector3.new(to.X, math.max(to.Y + 1.5, 0.6), math.min(to.Z, -1.3))
		local v = 1 - u
		local spot = from * (v * v * v) + over * (3 * v * v * u) + above * (3 * v * u * u) + to * (u * u * u)
		local frame = CFrame.new(levelFrame * spot) * (level * view.bringRotation):Lerp(level, u)
		return frame, scale, frame
	end

	-- In the hands: drawn in (lifted), then shoved out (slammed down over
	-- where it comes down, wherever that is in the view now)
	local spot, tilt
	if t < VIEW_PULL_AT then
		local u = smoothstep((t - VIEW_BRING) / (VIEW_PULL_AT - VIEW_BRING))
		spot = VIEW_HOLD:Lerp(view.middle, u)
		tilt = view.middleTilt * u
	else
		local u = easeInQuad((t - VIEW_PULL_AT) / (VIEW_SHOVE_AT - VIEW_PULL_AT))
		local far = if view.slamOver then eye:PointToObjectSpace(view.slamOver) else VIEW_SHOVE
		spot = view.middle:Lerp(far, u)
		tilt = view.middleTilt + (view.farTilt - view.middleTilt) * u
	end
	local rotation = level * CFrame.Angles(tilt, 0, 0)
	return CFrame.new(eye * (spot * VIEW_SCALE)) * rotation, VIEW_SCALE, CFrame.new(eye * spot) * rotation
end

local function setFade(barrel, amount: number)
	if math.abs(amount - barrel.fade) < 1e-3 then
		return
	end
	barrel.fade = amount
	for _, look in barrel.looks do
		look.LocalTransparencyModifier = amount
	end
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

--[=[
	The view's hands and the barrels in them this frame, where the eye is
	(after FpsCamera has put the camera at the head): the stack down from over
	the head into the hands as they come up for it, drawn in, shoved out and
	let go -- or lifted and slammed down -- then the hands opening after it and
	dropping out of sight. Let go, a barrel is stood where it looks to be, at
	full size, so nothing changes on screen, and flies on from there. True
	while there is still any of it to show.
]=]
function Sale:stepView(now: number): boolean
	local view = self.view
	local camera = workspace.CurrentCamera
	if not view or view.ended or not camera then
		return false
	end
	-- Zoomed out, or nobody left to hold it: the view is over, and anything
	-- still in its hands goes from where it is
	if isThirdPerson() or not self.rig.character.Parent then
		self:_endView()
		return false
	end
	local t = now - self.startedAt
	local eye = camera.CFrame
	local facing = flat(eye.LookVector)
	local level = if facing.Magnitude > 1e-3 then CFrame.lookAt(Vector3.zero, facing.Unit) else eye.Rotation

	-- The seller's own arms kept out of sight: the camera scripts write this too
	for _, look in view.hidden do
		look.LocalTransparencyModifier = 1
	end

	-- Where the stack starts from: over the head, as it was carried
	if not view.bringFrom then
		local first = self.barrels[1]
		local start = if first
			then first.center * CFrame.new(0, -(first.index - 1) * first.size.Y, 0)
			else eye * CFrame.new(VIEW_HOLD * VIEW_SCALE)
		view.bringFrom = (CFrame.new(eye.Position) * level):PointToObjectSpace(start.Position)
		view.bringRotation = level:Inverse() * start.Rotation
	end

	-- The stack, as one, stood on the bottom barrel
	local frame, scale, looksAt = self:_viewFrame(view, eye, level, t)
	local letGo = t >= (if view.slamOver then VIEW_SHOVE_AT else VIEW_RELEASE)
	local holding = false
	for _, barrel in self.barrels do
		if not barrel.flyingSince and not barrel.done and barrel.model.Parent then
			local above = (barrel.index - 1) * barrel.size.Y
			if letGo then
				self:_place(barrel, looksAt * CFrame.new(0, above, 0), 1)
				self:_letGo(barrel, now)
				view.releasedAt = view.releasedAt or t
			else
				self:_place(barrel, frame * CFrame.new(0, above * scale, 0), scale)
				setFade(barrel, VIEW_FADE)
				holding = true
			end
		end
	end

	-- The hands: up from below to take it, on its sides while it is held,
	-- open after it once it is gone, and down out of sight
	local first = self.barrels[1]
	local width = if first then math.min(first.size.X, first.size.Z) else 2
	local spot = eye:PointToObjectSpace(frame.Position)
	local showing = t < VIEW_GONE_AT
	for side, arm in view.arms do
		local mirror = Vector3.new(side, 1, 1) * VIEW_SCALE
		local hand
		if holding then
			local grip = spot
				+ Vector3.new(side * (width * 0.5 * scale + VIEW_GRIP.X * VIEW_SCALE), VIEW_GRIP.Y * VIEW_SCALE, VIEW_GRIP.Z * VIEW_SCALE)
			local from = (VIEW_SHOULDER + VIEW_REACH_FROM) * mirror
			hand = from:Lerp(grip, easeOutBack(t / VIEW_CATCH))
			view.hands[side] = hand
		else
			local releasedAt = view.releasedAt or t
			local released = view.hands[side] or VIEW_HOLD * mirror
			local open = (if view.slamOver then VIEW_SLAM_OPEN else VIEW_OPEN) * mirror
			local openAt = math.max(VIEW_OPEN_AT, releasedAt + 0.05)
			if t < openAt then
				hand = released:Lerp(open, easeOutCubic((t - releasedAt) / (openAt - releasedAt)))
			else
				hand = open:Lerp(VIEW_GONE * mirror, easeInQuad((t - openAt) / math.max(VIEW_GONE_AT - openAt, 0.05)))
			end
		end

		if showing then
			placeViewArm(arm, eye, VIEW_SHOULDER * mirror, hand)
		elseif arm.Transparency ~= 1 then
			arm.Transparency = 1
		end
	end

	return showing or holding
end

--------------------------------------------------------------------------------
-- The barrels

-- Stands `barrel` with its middle at `center`, at `scale` of its size
function Sale:_place(barrel, center: CFrame, scale: number)
	local model = barrel.model
	if math.abs(scale - barrel.scale) > 1e-3 then
		model:ScaleTo(math.max(scale, 0.05))
		barrel.scale = math.max(scale, 0.05)
	end
	barrel.center = center
	local toPivot = barrel.toPivot
	model:PivotTo(center * CFrame.new(toPivot.Position * barrel.scale) * toPivot.Rotation)
end

-- Where `barrel` is in the body's hands this frame, or nil when they cannot be
-- read
function Sale:_held(barrel): CFrame?
	local hands = self:_handsFrame()
	if not hands then
		return nil
	end
	barrel.inHands = barrel.inHands or hands:Inverse() * barrel.center

	local held = hands * barrel.inHands
	if self.mode ~= "slam" then
		-- Thrown, it tips with the hands, back on the wind-up and over on the throw
		return held
	end
	-- Slammed, it stays upright, only turning with the body
	local upright = self:_uprightFrame()
	barrel.uprightInHands = barrel.uprightInHands or upright:Inverse() * barrel.center.Rotation
	return CFrame.new(held.Position) * upright * barrel.uprightInHands
end

-- Out of the hands: a low lob from where it is onto the sell point -- or, slammed,
-- the drop from just off the floor onto it (the seller's own view slams it onto
-- the sell point itself). Growing back to full size on the way, if it was let
-- go smaller. Stacked, it is a lob onto its own place on the stacker however it
-- was let go, coming down upright there.
function Sale:_letGo(barrel, now: number)
	local start = barrel.center
	local size = barrel.size
	shared("SoundController"):Play("Throw", start.Position, { gap = 0.08, pitch = 0.08 })
	barrel.flyingSince = now
	barrel.from = start
	barrel.fromScale = barrel.scale

	-- Stacked: its own place on the stacker (or on the train, sold onto it),
	-- at the size that fits there
	local slot = self.slots and (self.slots[barrel.index] or self.slots[#self.slots])
	barrel.toScale = if slot and self.scales then self.scales[barrel.index] or 1 else 1

	local finish, ground
	if slot then
		finish = slot.Position
		ground = finish - Vector3.yAxis * (size.Y * 0.5 * barrel.toScale)
	else
		-- Its own spot in the row the stack lands in: across the way it goes, one
		-- barrel's width and a gap apart, the row centred where one alone would land
		if not self.spreadAxis then
			local from = if self.rig then self.rig.root.Position else start.Position
			local toward = flat(self.sellTop - from)
			local across = if toward.Magnitude > 1e-3 then toward.Unit:Cross(Vector3.yAxis) else Vector3.xAxis
			self.spreadAxis = if across.Magnitude > 1e-3 then across.Unit else Vector3.xAxis
		end
		local spacing = math.max(size.X, size.Z) + LAND_GAP
		local aside = self.spreadAxis * ((barrel.index - (#self.barrels + 1) * 0.5) * spacing)

		if self.mode == "slam" then
			local slammed = Vector3.new(start.X, self.slamY or self.floorY, start.Z) + aside
			barrel.ground = slammed
			barrel.finish = slammed + Vector3.yAxis * (size.Y * 0.5)
			-- Falling: the control point on the start makes it pick up speed. One
			-- stacked on it comes down after it, into where it went.
			barrel.control = start.Position
			barrel.flight = SLAM_DROP + (barrel.index - 1) * SLAM_STAGGER
			barrel.tumbleAxis = Vector3.xAxis
			barrel.flips = 0
			barrel.endRotation = start.Rotation
			return
		end

		finish = self.sellTop + aside + Vector3.yAxis * (HOVER + size.Y * 0.5)
		ground = self.sellTop + aside
	end

	local across = flat(finish - start.Position)
	local distance = across.Magnitude

	barrel.ground = ground
	barrel.finish = finish
	barrel.flight = math.clamp(FLIGHT_BASE + distance * FLIGHT_PER_STUD, FLIGHT_MIN, FLIGHT_MAX)
		+ (barrel.index - 1) * FLIGHT_STAGGER

	-- The arc's middle, raised so its top is a little over the higher end: a
	-- quadratic Bezier reaches a quarter of the way to its control point's
	-- height from the ends' average
	local apex = math.max(start.Y, finish.Y) + math.clamp(ARC_BASE + distance * ARC_PER_STUD, ARC_BASE, ARC_MAX)
	local middle = (start.Position + finish) * 0.5
	barrel.control = Vector3.new(middle.X, 2 * apex - (start.Y + finish.Y) * 0.5, middle.Z)

	-- Landing upright, turned to face the way it flew -- or, stacked, the way
	-- its place on the stacker is turned; far enough, end over end on the
	-- way, about the level line across its path so it flips forward
	local heading = if distance > 1e-3 then across / distance else Vector3.zAxis
	barrel.tumbleAxis = heading:Cross(Vector3.yAxis).Unit
	barrel.flips = if distance >= TUMBLE_FROM then 1 else 0
	barrel.endRotation = if slot then slot.Rotation else CFrame.lookAt(Vector3.zero, heading).Rotation

	-- The streak: two attachments close round its middle, so it draws a ribbon
	-- along the path rather than a fan of the whole barrel turning
	local model = barrel.model
	local primary = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
	if primary then
		local centre = primary.CFrame:PointToObjectSpace(start.Position)
		local a0 = Instance.new("Attachment")
		a0.Position = centre + Vector3.new(0, 0.25, 0)
		a0.Parent = primary
		local a1 = Instance.new("Attachment")
		a1.Position = centre - Vector3.new(0, 0.25, 0)
		a1.Parent = primary

		local trail = Instance.new("Trail")
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Lifetime = TRAIL_LIFE
		trail.LightEmission = 0.6
		trail.FaceCamera = true
		trail.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), GOLD)
		trail.Transparency = NumberSequence.new(0.4, 1)
		-- Its width is the gap between the attachments (0.5), scaled to the one
		-- wanted, and thinning to its tail
		trail.WidthScale = NumberSequence.new(TRAIL_WIDTH / 0.5, 0.2)
		trail.MinLength = 0.05
		trail.Parent = primary
		barrel.trail = trail
		-- All of it, to take off a stacked barrel that stays (_settle)
		barrel.streak = { trail, a0, a1 }
	end
end

--[=[
	A stacked barrel down on its place: upright there at its size there, heard
	landing, its streak gone, and handed over to the stacker -- or the train
	(onLanded) -- this sale's no longer. Destroyed if nothing takes it. Sold
	onto the train (cash, rise), the money comes out of it as it lands.
]=]
function Sale:_settle(barrel, isLast: boolean)
	barrel.done = true
	if barrel.fade > 0 then
		setFade(barrel, 0)
	end
	self:_place(barrel, CFrame.new(barrel.finish) * barrel.endRotation, barrel.toScale or 1)
	shared("SoundController"):Play("BarrelDrop", barrel.ground, { gap = 0.08, max = 3, pitch = 0.05 })
	if self.cash or self.rise then
		self:_cashIn(barrel.ground, isLast)
	end

	for _, piece in barrel.streak or {} do
		piece:Destroy()
	end
	barrel.streak = nil
	barrel.trail = nil

	local model = barrel.model
	barrel.model = nil
	local taken = false
	if self.onLanded then
		local ok, problem = pcall(self.onLanded, barrel.index, model)
		taken = ok
		if not ok then
			warn("[BarrelSell] stacking:", problem)
		end
	end
	if not taken then
		model:Destroy()
	end
end

--[=[
	A barrel sold where it stands (loose: off the stacker) at `now`: it never
	leaves its place. In its turn along the line it swells up off it a touch,
	then turns and shrinks away into its coins, settling back as it goes --
	the money coming out where it stood. True while it is still going.
]=]
function Sale:_stepSoldInPlace(barrel, now: number, isLast: boolean): boolean
	local t = now - self.startedAt - (barrel.index - 1) * SOLD_STAGGER
	if t < 0 then
		return true
	end
	if not barrel.home then
		barrel.home = barrel.center
		barrel.ground = barrel.center.Position - Vector3.yAxis * (barrel.size.Y * 0.5)
	end

	local u = t / SOLD_TIME
	if u >= 1 then
		barrel.done = true
		barrel.model:Destroy()
		return false
	end

	local swell, lift
	if u < SOLD_POP_SHARE then
		local k = smoothstep(u / SOLD_POP_SHARE)
		swell = 1 + SWALLOW_GULP * k
		lift = SOLD_LIFT * k
	else
		-- At the top of the swell it turns to money
		if not barrel.cashed then
			barrel.cashed = true
			self:_cashIn(barrel.ground, isLast)
		end
		local k = (u - SOLD_POP_SHARE) / (1 - SOLD_POP_SHARE)
		swell = (1 + SWALLOW_GULP) * (1 - easeInBack(k))
		lift = SOLD_LIFT * (1 - smoothstep(k))
	end
	local spin = CFrame.Angles(0, SWALLOW_SPIN * easeInQuad(u), 0)
	local home = barrel.home
	self:_place(barrel, CFrame.new(home.Position + Vector3.yAxis * lift) * spin * home.Rotation, math.max(swell, 0.05))
	return true
end

--[=[
	A barrel sold off the stacker onto the train (rise) at `now`: in its turn
	it sinks into the ground where it stands, turning, then comes up from
	under the train into its slot, spinning down to the slot's turn, growing
	to its size there, and popping RISE_POP past its place before it settles
	(_settle: the money, and handed to the train). True while it is still
	going.
]=]
function Sale:_stepRise(barrel, now: number, isLast: boolean): boolean
	local t = now - self.startedAt - (barrel.riseDelay or (barrel.index - 1) * RISE_STAGGER)
	if t < 0 then
		return true
	end
	if not barrel.home then
		local slot = self.slots[barrel.index] or self.slots[#self.slots]
		barrel.home = barrel.center
		barrel.toScale = if self.scales then self.scales[barrel.index] or 1 else 1
		barrel.finish = slot.Position
		barrel.ground = slot.Position - Vector3.yAxis * (barrel.size.Y * 0.5 * barrel.toScale)
		barrel.endRotation = slot.Rotation
		-- Up from under the ground at the train: the whole way from there
		local depth = RISE_DEPTH
		if type(self.riseFrom) == "number" then
			depth = math.max(depth, slot.Y - self.riseFrom)
		end
		barrel.riseDepth = depth
		barrel.riseTime = math.clamp(RISE_BASE + depth * RISE_PER_STUD, RISE_MIN, RISE_MAX)
	end

	-- Into the ground where it stands -- or into the barrel under it, a
	-- little smaller than that one (SINK_SCALE)
	if t < SINK_TIME then
		local u = t / SINK_TIME
		local home = barrel.home
		local down = barrel.size.Y * SINK_DEPTH * easeInQuad(u)
		local spin = CFrame.Angles(0, SINK_SPIN * easeInQuad(u), 0)
		local scale = 1 - (1 - SINK_SCALE) * easeOutCubic(u)
		self:_place(barrel, CFrame.new(home.Position - Vector3.yAxis * down) * spin * home.Rotation, scale)
		return true
	end

	-- A moment under it
	local rising = t - SINK_TIME - UNDER_TIME
	if rising < 0 then
		return true
	end

	-- Up into its slot
	if rising < barrel.riseTime then
		local u = rising / barrel.riseTime
		local height
		if u < RISE_POP_SHARE then
			height = -barrel.riseDepth + (barrel.riseDepth + RISE_POP) * easeOutCubic(u / RISE_POP_SHARE)
		else
			height = RISE_POP * (1 - smoothstep((u - RISE_POP_SHARE) / (1 - RISE_POP_SHARE)))
		end
		local spin = CFrame.Angles(0, RISE_SPIN * (1 - easeOutCubic(u)), 0)
		local scale = RISE_FROM_SCALE + (barrel.toScale - RISE_FROM_SCALE) * smoothstep(u)
		self:_place(barrel, CFrame.new(barrel.finish + Vector3.yAxis * height) * spin * barrel.endRotation, scale)
		return true
	end

	self:_settle(barrel, isLast)
	return false
end

-- One barrel at `now`: true while it is still on its way
function Sale:_stepBarrel(barrel, now: number, isLast: boolean): boolean
	if barrel.done then
		return false
	end
	if not barrel.model.Parent then
		barrel.done = true
		return false
	end

	-- Off the stacker onto the train: down into the ground, up into its slot
	if self.rise then
		return self:_stepRise(barrel, now, isLast)
	end

	-- Off the stacker: sold where it stands
	if self.loose then
		return self:_stepSoldInPlace(barrel, now, isLast)
	end

	if not barrel.flyingSince then
		local t = now - self.startedAt
		if self.view then
			-- In the view's hands: those place it, and let it go -- or, the view
			-- cut short, it goes from where it is
			if not self.view.ended then
				return true
			end
		elseif self.rig and t < self.releaseAt then
			-- In the body's hands, until the release -- or, slammed, until it is
			-- just off the floor, whichever is first
			local held = self:_held(barrel)
			if not held then
				return true
			end
			self:_place(barrel, held, 1)
			local nearFloor = self.mode == "slam" and held.Y - barrel.size.Y * 0.5 <= self.floorY + SLAM_RELEASE_HEIGHT
			if not nearFloor then
				return true
			end
		end
		self:_letGo(barrel, now)
	end

	local up = Vector3.yAxis
	local flying = now - barrel.flyingSince

	-- Solid again once out of the view's hands
	if barrel.fade > 0 then
		setFade(barrel, VIEW_FADE * (1 - clamp01(flying / VIEW_FADE_BACK)))
	end

	-- The lob, or the drop
	if flying < barrel.flight then
		local u = flying / barrel.flight
		local inverse = 1 - u
		local position = barrel.from.Position * (inverse * inverse)
			+ barrel.control * (2 * inverse * u)
			+ barrel.finish * (u * u)
		local base = barrel.from.Rotation:Lerp(barrel.endRotation, smoothstep(u))
		local tumble = CFrame.fromAxisAngle(barrel.tumbleAxis, -2 * math.pi * barrel.flips * u)
		local toScale = barrel.toScale or 1
		local scale = barrel.fromScale + (toScale - barrel.fromScale) * smoothstep(u)
		self:_place(barrel, CFrame.new(position) * tumble * base, scale)
		return true
	end

	-- Stacked (or sold onto the train): down on its place, to stay there
	if self.slots then
		self:_settle(barrel, isLast)
		return false
	end

	-- The swallow
	if not barrel.swallowing then
		barrel.swallowing = true
		if barrel.trail then
			barrel.trail.Enabled = false
		end
		-- It hits the ground: heard by everyone who sees it land
		shared("SoundController"):Play("BarrelDrop", barrel.ground, { gap = 0.08, max = 3, pitch = 0.05 })
		self:_cashIn(barrel.ground, isLast)
	end

	local swallowing = flying - barrel.flight
	if swallowing < SWALLOW_TIME then
		local u = swallowing / SWALLOW_TIME
		local gulp = if u < 0.2 then 1 + SWALLOW_GULP * smoothstep(u / 0.2) else (1 + SWALLOW_GULP) * (1 - easeInBack((u - 0.2) / 0.8))
		local sink = barrel.size.Y * SWALLOW_DEPTH * easeInQuad(u)
		local spin = CFrame.Angles(0, SWALLOW_SPIN * easeInQuad(u), 0)
		self:_place(barrel, CFrame.new(barrel.finish - up * sink) * spin * barrel.endRotation, math.max(gulp, 0.05))
		return true
	end

	barrel.done = true
	barrel.model:Destroy()
	return false
end

--------------------------------------------------------------------------------
-- The money

-- The money coming out of `ground` as a barrel goes into it
function Sale:_cashIn(ground: Vector3, isLast: boolean)
	local now = os.clock()
	-- The sale's sound, as the barrel hits the ground: the seller's alone, as
	-- the payout is. Someone else's is only judged a sale by where they stand
	-- (BarrelSell.nearSellPoint), and a barrel they put down there is not one.
	if self.seller then
		shared("SoundController"):Play("BarrelSell", ground, { gap = 0.08, max = 3, pitch = 0.05 })
	end

	-- The seller feels it land
	if self.view then
		self.view.shakeAt = now
	end

	-- Coins, up to what a sale may throw
	local count = math.min(COINS_PER_BARREL, COINS_MAX - #self.coins)
	for _ = 1, count do
		local coin = lookPart(self.folder)
		coin.Shape = Enum.PartType.Cylinder
		coin.Size = Vector3.new(COIN_THICKNESS, COIN_SIZE, COIN_SIZE)
		coin.Color = COIN_COLOR
		coin.Material = Enum.Material.SmoothPlastic
		coin.Reflectance = 0.25
		coin.CFrame = CFrame.new(ground)

		local angle = rng:NextNumber(0, math.pi * 2)
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		table.insert(self.coins, {
			part = coin,
			born = now,
			from = ground + out * rng:NextNumber(0, 0.4),
			velocity = out * rng:NextNumber(COIN_OUT_MIN, COIN_OUT_MAX) + Vector3.yAxis * rng:NextNumber(COIN_UP_MIN, COIN_UP_MAX),
			axis = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-0.3, 0.3), rng:NextNumber(-1, 1)).Unit,
			spin = rng:NextNumber(COIN_SPIN_MIN, COIN_SPIN_MAX),
			facing = CFrame.Angles(rng:NextNumber(0, math.pi * 2), rng:NextNumber(0, math.pi * 2), 0),
		})
	end

	-- Sparkles and a flare of light where it went in
	self.holder.CFrame = CFrame.new(ground)
	self.sparkles:Emit(SPARKLES)
	self.light.Brightness = LIGHT_BRIGHTNESS
	tween(self.light, 0.45, { Brightness = 0 })

	-- A gold ring thrown out across where it went in
	local ring = lookPart(self.folder)
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = GOLD
	ring.Transparency = 0.15
	ring.Size = Vector3.new(0.1, RING_FROM, RING_FROM)
	ring.CFrame = CFrame.new(ground + Vector3.yAxis * 0.05) * CFrame.Angles(0, 0, math.pi / 2)
	tween(ring, RING_TIME, { Size = Vector3.new(0.1, RING_TO, RING_TO), Transparency = 1 }, Enum.EasingStyle.Quint)

	-- The platform lighting up gold for a moment
	if self.flash and self.flash.Parent then
		local highlight = Instance.new("Highlight")
		highlight.Adornee = self.flash
		highlight.FillColor = GOLD
		highlight.OutlineColor = Color3.fromRGB(255, 245, 200)
		highlight.FillTransparency = 0.45
		highlight.OutlineTransparency = 0
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Parent = self.folder
		tween(highlight, FLASH_TIME, { FillTransparency = 1, OutlineTransparency = 1 }).Completed:Connect(function()
			highlight:Destroy()
		end)
	end

	if isLast then
		self.lastLandedAt = now
		self.lastGround = ground
		self:_showPayout()
	end
end

-- "+$45" floating up off where the last barrel went in, for the seller, once
-- the server has said what it paid
function Sale:_showPayout()
	if not self.seller or self.labelShown or not self.lastLandedAt then
		return
	end
	local payout = payouts[self.player]
	if not payout or os.clock() - payout.at > SELL_CONFIRM_WINDOW + 2 then
		return
	end
	self.labelShown = true
	payouts[self.player] = nil
	-- The seller's own: the payout is theirs
	shared("SoundController"):Play("DollarBonus", nil, { gap = 0.3 })

	local anchor = lookPart(self.folder)
	anchor.Transparency = 1
	anchor.Size = Vector3.one * 0.2
	anchor.CFrame = CFrame.new((self.lastGround or self.sellTop) + Vector3.yAxis * 1.5)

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
	label.Text = ("+$%s"):format(formatMoney(payout.amount))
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

-- The coins in the air at `now`: true while any are
function Sale:_stepCoins(now: number): boolean
	local any = false
	local gravity = Vector3.yAxis * (-0.5 * COIN_GRAVITY)
	for _, coin in self.coins do
		if not coin.gone then
			local age = now - coin.born
			if age >= COIN_LIFE then
				coin.gone = true
				coin.part:Destroy()
			else
				any = true
				local position = coin.from + coin.velocity * age + gravity * (age * age)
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
-- Each frame

-- Everything but the body and the view at `now` (Heartbeat): true while
-- anything of the sale is still playing
function Sale:step(now: number): boolean
	local busy = (not self.poseDone and self.rig ~= nil) or (self.view ~= nil and not self.view.ended)

	local count = #self.barrels
	for index, barrel in self.barrels do
		if self:_stepBarrel(barrel, now, index == count) then
			busy = true
		end
	end
	if self:_stepCoins(now) then
		busy = true
	end

	-- The payout may only come in after the last barrel went: still shown, if
	-- soon enough after it
	if self.lastLandedAt and not self.labelShown and now - self.lastLandedAt < LABEL_LATE then
		self:_showPayout()
		busy = true
	end
	if self.labelUntil and now < self.labelUntil then
		busy = true
	end
	if self.light.Brightness > 0.01 then
		busy = true
	end
	-- The last of the ring and the flash
	if self.lastLandedAt and now - self.lastLandedAt < math.max(RING_TIME, FLASH_TIME) then
		busy = true
	end
	return busy
end

function Sale:destroy()
	self:_releaseBody()
	self:_endView()
	for _, barrel in self.barrels do
		if barrel.model then
			barrel.model:Destroy()
		end
	end
	self.folder:Destroy()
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
	for _, sale in sales do
		if sale.view and not sale.view.ended then
			viewing = true
		end
	end
	if not viewing then
		unbindView()
	end

	if #sales > 0 then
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
	for _, sale in sales do
		local ok, problem = pcall(sale.stepPose, sale, now)
		if not ok then
			warn("[BarrelSell]", problem)
			pcall(sale._releaseBody, sale)
		end
	end
end

-- The seller's camera, after the camera scripts
local function viewCameraAll()
	local now = os.clock()
	for _, sale in sales do
		if sale.view and not sale.view.ended then
			local ok, playing = pcall(sale.stepCamera, sale, now)
			if not ok then
				warn("[BarrelSell]", playing)
			end
			sale.view.cameraDone = not ok or not playing
		end
	end
end

-- The seller's view's hands and barrel, where the eye ends up
local function viewHandsAll()
	local now = os.clock()
	for _, sale in sales do
		local view = sale.view
		if view and not view.ended then
			local ok, playing = pcall(sale.stepView, sale, now)
			if not ok then
				warn("[BarrelSell]", playing)
			end
			if (not ok or not playing) and view.cameraDone then
				pcall(sale._endView, sale)
			end
		end
	end
end

local function stepAll()
	local now = os.clock()
	table.clear(moveParts)
	table.clear(moveFrames)

	for index = #sales, 1, -1 do
		local sale = sales[index]
		local ok, busy = pcall(sale.step, sale, now)
		if not ok then
			warn("[BarrelSell]", busy)
		end
		if not ok or not busy then
			table.remove(sales, index)
			-- Its coins are going with it: none of them may be moved this frame
			for i = #moveParts, 1, -1 do
				if moveParts[i]:IsDescendantOf(sale.folder) then
					table.remove(moveParts, i)
					table.remove(moveFrames, i)
				end
			end
			pcall(sale.destroy, sale)
		end
	end

	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end

	disconnectIfIdle()
end

-- Has `sale` played: its frames hooked up, if they are not already
local function run(sale)
	table.insert(sales, sale)
	if not stepped then
		stepped = RunService.Stepped:Connect(Profiler.wrap("Barrel.Sell pose", poseAll))
	end
	if not heartbeat then
		heartbeat = RunService.Heartbeat:Connect(Profiler.wrap("Barrel.Sell step", stepAll))
	end
	if sale.view and not viewBound then
		viewBound = true
		RunService:BindToRenderStep(VIEW_CAMERA_BIND, VIEW_CAMERA_PRIORITY, Profiler.wrap("Barrel.Sell camera", viewCameraAll))
		RunService:BindToRenderStep(VIEW_HANDS_BIND, VIEW_HANDS_PRIORITY, Profiler.wrap("Barrel.Sell hands", viewHandsAll))
	end
end

--[=[
	Plays the sale of `player`'s barrels: `stack`, the models over their head,
	bottom first. Takes them over -- they are destroyed when it is done -- and
	returns true; returns false, leaving them alone, when there is no sell
	point in the world to throw them at.
]=]
function BarrelSell.play(player: Player, stack: { Model }): boolean
	local sellTop, sellMiddle, flash = findSellPoint()
	if not (sellTop and sellMiddle) or #stack == 0 then
		return false
	end

	local ok, sale = pcall(Sale.new, player, stack, sellTop, sellMiddle, flash)
	if not ok then
		warn("[BarrelSell] could not play the sale:", sale)
		return false
	end

	run(sale)
	return true
end

--[=[
	Plays `player` throwing their barrels onto the stacker: `stack`, the models
	over their head, bottom first, and `slots`, where each lands -- its
	middle, upright -- by the same index. The sale's turn and throw (or slam,
	first person or not), but each barrel lobbed onto its own place, coming
	down upright with the drop heard, and handed to `onLanded(index, model)`
	to stay there: nothing swallowed, no coins, no money sounds. Takes the
	models over; false, leaving them alone, if it cannot play.
]=]
function BarrelSell.stack(player: Player, stack: { Model }, slots: { CFrame }, onLanded: (number, Model) -> ()): boolean
	if #stack == 0 or #slots == 0 then
		return false
	end

	-- Aimed at the middle of where they go: its top to throw at
	local middle = Vector3.zero
	for _, slot in slots do
		middle += slot.Position
	end
	middle /= #slots
	local first = stack[1]
	local height = if first and first.Parent then first:GetExtentsSize().Y else 3.6
	local top = middle + Vector3.yAxis * (height * 0.5)

	local ok, sale = pcall(Sale.new, player, stack, top, middle, nil, { slots = slots, onLanded = onLanded })
	if not ok then
		warn("[BarrelSell] could not play the stacking:", sale)
		return false
	end

	run(sale)
	return true
end

-- The top of the middle of where `slots` stand, for `stack` landing there:
-- what a throw at them faces
local function slotsTop(stack: { Model }, slots: { CFrame }): (Vector3, Vector3)
	local middle = Vector3.zero
	for _, slot in slots do
		middle += slot.Position
	end
	middle /= #slots
	local first = stack[1]
	local height = if first and first.Parent then first:GetExtentsSize().Y else 3.6
	return middle + Vector3.yAxis * (height * 0.5), middle
end

--[=[
	Plays `player` selling the barrels in their hands onto the train (the
	user, 12-02: the barrels sold "stacked on the TrainSell taged model"):
	`stack`, the models over their head, bottom first, each thrown onto its
	slot in `slots` (its middle, upright) by the same index, and money coming
	out of it as it lands -- the coins, the ring, the seller's sound and their
	"+$" -- then handed to `onLanded(index, model)` to stay there. `scales`,
	if given: [index] = how big each ends up, to fit its slot. Takes the
	models over; false, leaving them alone, if it cannot play.
]=]
function BarrelSell.sellOnto(
	player: Player,
	stack: { Model },
	slots: { CFrame },
	onLanded: (number, Model) -> (),
	scales: { number }?
): boolean
	if #stack == 0 or #slots == 0 then
		return false
	end
	local top, middle = slotsTop(stack, slots)
	local ok, sale = pcall(Sale.new, player, stack, top, middle, nil, {
		slots = slots,
		onLanded = onLanded,
		cash = true,
		scales = scales,
	})
	if not ok then
		warn("[BarrelSell] could not play the sale onto the train:", sale)
		return false
	end

	run(sale)
	return true
end

--[=[
	Plays the stacker's barrels sold onto the train, at its SELL button (the
	user, 12-02): `stack`, the models standing on it, one after another
	sinking into the ground where each stands and coming up spinning from
	under the train into its slot in `slots` (by the same index), money
	coming out of each as it lands, as `player`'s sale (the "+$" theirs) --
	then handed to `onLanded(index, model)` to stay. `riseFrom`: the height
	of the ground under the train, where they come up from. `scales` as
	sellOnto's. `layers`: which layer of the stacker each stood on, by the
	same index -- given, a lower layer's go once the one over it is gone
	(LAYER_GAP); `stack` comes top layer first. Takes the models over; false,
	leaving them alone, if it cannot play.
]=]
function BarrelSell.riseOnto(
	player: Player?,
	stack: { Model },
	slots: { CFrame },
	onLanded: (number, Model) -> (),
	riseFrom: number?,
	scales: { number }?,
	layers: { number }?
): boolean
	if #stack == 0 or #slots == 0 then
		return false
	end
	local top, middle = slotsTop(stack, slots)
	local ok, sale = pcall(Sale.new, player, stack, top, middle, nil, {
		slots = slots,
		onLanded = onLanded,
		rise = true,
		riseFrom = riseFrom,
		scales = scales,
		layers = layers,
	})
	if not ok then
		warn("[BarrelSell] could not play the stacker's sale onto the train:", sale)
		return false
	end

	run(sale)
	return true
end

--[=[
	Plays the stacker's barrels sold: `stack`, the models standing on it, each
	turning to coins right where it stands, one after another along it, as
	`player`'s sale (the "+$" theirs) -- nil if who sold them is not known.
	Takes the models over; false, leaving them alone, with no sell point.
]=]
function BarrelSell.sellLoose(player: Player?, stack: { Model }): boolean
	local sellTop, sellMiddle, flash = findSellPoint()
	if not (sellTop and sellMiddle) or #stack == 0 then
		return false
	end

	local ok, sale = pcall(Sale.new, player, stack, sellTop, sellMiddle, flash, { loose = true })
	if not ok then
		warn("[BarrelSell] could not play the stacked sale:", sale)
		return false
	end

	run(sale)
	return true
end

--[=[
	What the server paid `player` for the sale, for the "+$" over where it
	went in. Can come before or after their barrels are handed over.
]=]
function BarrelSell.setPayout(player: Player, amount: number?)
	if type(amount) ~= "number" then
		return
	end
	payouts[player] = { amount = amount, at = os.clock() }
	for _, sale in sales do
		if sale.player == player then
			sale:_showPayout()
		end
	end
end

Players.PlayerRemoving:Connect(function(player)
	payouts[player] = nil
end)

return BarrelSell
