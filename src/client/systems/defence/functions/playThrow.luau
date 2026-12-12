--!nonstrict

--[=[
	A defence put down on the grid: thrown onto its spot from over the head.

	  Load      the carrier sinks under it and draws it back over the head,
	            turning to face where it goes -- played the moment the player
	            clicks, before the server has answered, the swish with it
	  Throw     once it has, the arms whip it up and over, the body lunges
	            after it into a step, and it leaves the hands
	  Flight    it rises to hang over its spot, righting itself and turning to
	            stand the way it will stand, a streak behind it
	  Landing   playPlacement takes it from the top of its drop: the same fall,
	            slam, dust and squash as ever. This only gets it there.

	Played on every client for every player, the way the carry itself is shown
	everywhere. The body is posed by hand on the R6 rig, as playPickup and
	BarrelSell pose theirs: every Motor6D's Transform laid over what the
	animations gave it this frame, the legs turned back against the lean so the
	feet stay put. The arms are taken from CarryPoseController for the length
	of it and handed back where they are.

	First person -- the carrier's own view, which is how the game starts -- is
	a throw-in, as a footballer takes one: the defence is thrown by the same
	body from over the head, so it comes out over the top of the screen and
	sails away, and a pair of arms dressed as the player's own whip over the
	top after it and sweep down through the view in one go. The view leans
	back with the load and kicks forward into the throw.

	What is thrown is a copy. The carried model stays where it is, hidden, so
	whatever owns it (DefenceController, the totem controller) ends the carry as
	it always did -- and a click the server refuses puts the copy back where the
	carried one is, and shows that one again.

	Which carry went where: the local player's is the one they clicked on
	(windUp); anyone else's is the one that ended as a placement of theirs
	appeared (carryEnded). The placed defence's model is held back meanwhile
	(landing) and drops in from where the throw leaves it. Anything that stops
	a throw before then gives the model back to drop in by itself.

	Bought again straight after (DefenceController's rebuy), the next one pops
	into the hands rather than appearing there (refill). A line of them laid in
	one drag (placementPreview) goes down throw after throw, the next loaded as
	soon as it has popped in (ready).
]=]

local CollectionService = game:GetService("CollectionService")
local Profiler = shared("Profiler")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local CarryPoseController = shared("CarryPoseController")
local isThirdPerson = shared("isThirdPerson")
local modelYawCorrection = shared("modelYawCorrection")
local playPlacement = shared("playPlacement")
local preloadAudio = shared("preloadAudio")
local stableAim = shared("stableAim")
local upgradeEffects = shared("upgradeEffects")

local LocalPlayer = Players.LocalPlayer

--------------------------------------------------------------------------------
-- Who threw what

-- The tag BarracksService puts on placed defence parts, with who placed it as
-- Owner and when as PlacedAt
local PLACED_TAG = "PlacedDefence"

-- A placed part this new (server time, seconds) was only just put down
local FRESH = 1

-- A throw whose carry has ended waits this long for its placed defence before
-- it gives up: the carry ended some other way -- sold, dropped, or the server
-- placed nothing. Nor is it held loaded longer than MAX_HOLD in all, however
-- the server's answer goes astray.
local LANDING_WAIT = 0.6
local MAX_HOLD = 3

-- A placed defence seen before the carry it came from ended waits this long
-- for that before it drops in by itself
local PENDING_WAIT = 0.35

-- At the top of its flight, how long it hangs for a placed model that has
-- still to arrive before it goes in a puff
local HOVER_WAIT = 0.5

-- Set on a placed model for as long as it waits for its throw and then drops
-- in (playPlacement sets it too). Whatever records where its parts rest -- a
-- turret's rig, the Sell prompt -- waits for it to go.
local PLACING_ATTRIBUTE = "Placing"

--------------------------------------------------------------------------------
-- The timeline

-- The load. The throw follows once it is over and the server has answered,
-- whichever is later: the arms whip over in DRIVE_TIME, let go as they pass
-- RELEASE_ARM, and carry on through for FOLLOW_TIME
local LOAD_TIME = 0.12
local DRIVE_TIME = 0.09
local RELEASE_ARM = 0.97 * math.pi
local FOLLOW_TIME = 0.15

-- The body easing in at the start (the arms are already where they start),
-- and back to the animations once it is over. A refused click is undone in
-- CANCEL_TIME.
local BLEND_IN = 0.06
local BLEND_OUT = 0.25
local CANCEL_TIME = 0.15

-- With the next one already bought (DefenceController's rebuy), the arms
-- follow through only this long before they go up for it
local ARMS_BACK_AFTER = 0.06

-- The turn to face where it goes, over the load: longer the further round,
-- within TURN_MAX (the load waits for it), and past TURN_FROM the feet
-- shuffle round with it
local TURN_BASE = 0.06
local TURN_PER_RADIAN = 0.05
local TURN_MAX = 0.2
local TURN_FROM = math.rad(15)
local TURN_STEP_FRONT = 0.2
local TURN_STEP_BACK = -0.16

--------------------------------------------------------------------------------
-- The body

--[=[
	The pose, in radians -- the fields playPickup poses a catch with:

	  arm       the arms' swing about the shoulders: 0 hanging, pi/2 out in
	            front, pi straight up (as they carry), past pi behind the head
	  converge  the arms turned in toward each other
	  inward    the arms leaning in toward each other overhead
	  lift      the arms raised along the torso, in studs (as they carry)
	  lean      the torso about the hips: forward is positive
	  front     the front (left) leg's swing, forward positive -- a step
	  back      the back (right) leg's swing, back negative
	  head      the head nodding: looking up is positive
]=]
local FIELDS = { "arm", "converge", "inward", "lift", "lean", "front", "back", "head" }
local ARM_FIELDS = { "arm", "converge", "inward", "lift" }
local BODY_FIELDS = { "lean", "front", "back", "head" }

-- CarryPoseController's carrying pose, which it starts from: arms straight
-- up, lifted this far
local CARRY_LIFT = 0.5
local CARRY_POSE = { arm = math.pi, lift = CARRY_LIFT }

-- Loaded: the arms sunk under it and tipped back past upright, the body
-- leant back on braced legs, looking up
local LOADED_POSE = { arm = 1.07 * math.pi, inward = 0.05, lift = 0.22, lean = -0.1, front = 0.2, back = -0.18, head = 0.16 }

-- Thrown: the arms over and out in front, pushed up off the shoulders, the
-- body lunging into a step
local DRIVE_POSE = { arm = 0.62 * math.pi, converge = 0.12, lift = 0.55, lean = 0.24, front = 0.4, back = -0.3, head = -0.04 }

-- Followed through, the arms on down toward where it went -- ending exactly
-- as CarryPoseController holds arms that far along their swing, so they are
-- handed back without a jump -- and the head up after it (WATCH, from where
-- it flies to, within limits)
local FOLLOW_POSE = { arm = 0.42 * math.pi, lean = 0.2, front = 0.36, back = -0.26 }
local WATCH_MIN, WATCH_MAX = -0.15, 0.4

-- Through the carrier's own eyes the body throws just the same, but leans,
-- steps and nods this much of it: the camera sits on the head, and the whole
-- of it would swing the view about
local FIRST_PERSON_BODY = { lean = 0.6, front = 0.6, back = 0.6, head = 0.3 }

-- How much of the hands' tip the defence takes with it. Held rigidly, a tall
-- tower swings its top a long way on a small turn of the arms.
local TILT_SHARE = 0.55

-- Walking feet win over the stance: the legs are let go by this speed. The
-- carrier's real facing is only turned while they stand still enough.
local LEGS_FREE_SPEED = 7
local STILL_SPEED = 1.5

--------------------------------------------------------------------------------
-- The flight

-- Longer the further it goes and the higher it rises, within limits. Out of
-- the hands fast, slowing to a hang at the top -- where the drop starts from
-- rest -- the rise ahead of the travel, so it arcs.
local FLIGHT_BASE = 0.2
local FLIGHT_PER_STUD = 0.004
local FLIGHT_PER_RISE = 0.006
local FLIGHT_MIN = 0.26
local FLIGHT_MAX = 0.55

-- The top of its flight is never less than this over where it left the
-- hands -- more the further it goes, so a long throw is still a lob rather
-- than a straight line -- and the drop starts that much higher when its own
-- height would be lower
local MIN_RISE = 1.5
local RISE_PER_STUD = 0.08
local RISE_MAX = 4.5

-- The swell as it leaves the hands
local LAUNCH_POP = 0.05

-- The swish of the throw, heard by whoever throws it, as its landing is
-- (playPlacement): from the moment the throw starts -- the click let go, a
-- defence on its way -- and nothing before, however long the button was held
-- dragging out a line. Cut to start close by the top of its whoosh
-- (catalog.json), so it comes as quickly as the throw does. A little higher or lower each
-- time, so a line of them laid in one drag is not the same throw over and
-- over.
local SWISH_SOUND = "DefenceSwish"
local SWISH_PITCH = 0.08

local function swish()
	shared("SoundController"):Play(SWISH_SOUND, nil, { pitch = SWISH_PITCH })
end

-- Fetched ahead, as playPlacement fetches its landing: the first throw's
-- swish as instant as every other, rather than waiting on the download
task.spawn(function()
	local entry = shared("SoundCatalog")[SWISH_SOUND]
	if not entry then
		return
	end
	local ids = {}
	for _, variant in entry.Variants do
		table.insert(ids, variant.Id)
	end
	preloadAudio(ids)
end)

-- Not cut short (out of sight above) before this share of the flight
local SKIP_FROM = 0.05

-- The flash it leaves with, off this far through the flight
local UNGLOW_AT = 0.55

-- The streak behind it
local TRAIL_COLOR = Color3.fromRGB(255, 248, 225)
local TRAIL_LIFE = 0.16
local TRAIL_SHARE = 0.3
local TRAIL_MIN, TRAIL_MAX = 0.3, 1.2

-- The puff of air off the hands as it goes, and the puff it goes out in when
-- it is given up on
local PUFF_COLOR = Color3.fromRGB(255, 250, 235)
local PUFF_COUNT = 10
local POOF_TIME = 0.18
local POOF_COUNT = 14
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"

local FOLDER_NAME = "DefenceThrows"

--------------------------------------------------------------------------------
-- First person: the carrier's own view

-- The view's arms are drawn VIEW_SCALE the size at VIEW_SCALE the distance,
-- which looks the same but keeps them clear of whatever is in front. Points
-- below are where they look to be, in studs from the camera: right, up, back
-- (forward is negative); the left arm is the right one mirrored.
local VIEW_SCALE = 0.5

-- Where an arm comes from (off the bottom corner, as BarrelSell's do), and
-- where a hand goes out of sight when a newer throw takes the arms over
local VIEW_SHOULDER = Vector3.new(1.55, -2.6, -0.3)
local VIEW_GONE = Vector3.new(1.7, -3.9, -1.2)
local VIEW_ARM_WIDTH = 1
local VIEW_ARM_MIN = 2

--[=[
	The throw-in, as the eyes see the hands: cocked behind and over the head
	(out of sight), then whipped over the top of the view after the defence,
	down through the middle of it and out at the bottom, opening a little as
	they follow through. One unbroken sweep -- a curve through these four
	points -- fast from the start and easing into the follow-through
	(VIEW_SWEEP_EASE), over VIEW_SWEEP seconds from the throw.
]=]
local VIEW_SWEEP_PATH = {
	Vector3.new(0.9, 2.7, 0.5),
	Vector3.new(0.85, 3.4, -2.6),
	Vector3.new(0.8, 0.9, -4.8),
	Vector3.new(1.15, -2.8, -2.6),
}
local VIEW_SWEEP = 0.32
local VIEW_SWEEP_EASE = 2.4

-- Taken over by a newer throw mid-sweep: the hands finish going out of sight
-- in this long
local VIEW_HANDOVER = 0.12

-- Thrown straight after the last one, while that one's view was still
-- playing out: how long what it left on the camera takes to ease away
local VIEW_INHERIT_TIME = 0.12

-- The camera's feel: { time, pitch (degrees, up positive), roll (degrees),
-- field of view (degrees added) }, eased between. The load from the start --
-- leaning back, looking up after the defence -- and the throw from when it
-- goes, kicking forward as the hands come over; starting where the load ends.
local VIEW_LOAD_CAMERA = {
	{ 0.00, 0, 0, 0 },
	{ 0.12, 1, 0, -1 },
}
local VIEW_THROW_CAMERA = {
	{ 0.00, 1, 0, -1 },
	{ 0.08, -1.8, 0.6, 3 },
	{ 0.42, 0, 0, 0 },
}

-- After the camera scripts (and the blaster's field of view, Camera + 2) for
-- the camera; after FpsCamera has put the camera at the head (1000) for the
-- arms and the defence, so they sit where the eye is
local VIEW_CAMERA_BIND = "DefenceThrowCamera"
local VIEW_CAMERA_PRIORITY = Enum.RenderPriority.Camera.Value + 3
local VIEW_HANDS_BIND = "DefenceThrowHands"
local VIEW_HANDS_PRIORITY = 1001

--------------------------------------------------------------------------------
-- The refill

-- Bought again this soon after one was thrown, the next pops into the hands:
-- grown from this size up off its underside, overshooting a touch. Not
-- until the one thrown has been out of them REFILL_DELAY -- the rebuy can be
-- answered before that -- nor later than REFILL_MAX_WAIT for it.
local REFILL_WINDOW = 2
local REFILL_DELAY = 0.1
local REFILL_MAX_WAIT = 0.8
local REFILL_TIME = 0.22
local REFILL_FROM = 0.45
local REFILL_SPARKLES = 12
local REFILL_COLOR = Color3.fromRGB(255, 240, 200)

-- A line of them thrown one after another (placementPreview): the next is
-- loaded once it is this share of the way through popping in -- its pop all
-- but done by then, overshoot and all -- and the rest of the pop cut short
local READY_REFILL = 0.5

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

-- The R6 joints a throw poses, or nil for a character without them: its
-- defence then simply drops in, as it always did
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

--[=[
	Stands `rig` in `pose`, turned `turn` radians (left positive) about its
	middle: the torso leant about the hips and let down by what the stance
	takes off the legs' height, so the feet stay on the ground; the legs turned
	back against the lean, so a lean is not a step, and round with the turn;
	the arms swung about the shoulders; the head nodded.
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
				* aboutPivot(
					joint.C1.Position,
					CFrame.Angles(0, side * pose.converge, 0)
						* CFrame.Angles(0, 0, side * pose.inward)
						* CFrame.Angles(pose.arm, 0, 0)
				),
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

--[=[
	The hands as handsFrame reads them, but where CarryPoseController holds
	them, in the torso's own space -- worked out from the joints, so it holds
	whatever the arms happen to be doing when a throw starts.
]=]
local function carryHands(rig): CFrame?
	local tips, along = Vector3.zero, Vector3.zero
	for _, entry in { { rig.rightShoulder, rig.rightArm }, { rig.leftShoulder, rig.leftArm } } do
		local joint, arm = entry[1], entry[2]
		local extra = CFrame.new(0, CARRY_LIFT, 0) * aboutPivot(joint.C1.Position, CFrame.Angles(math.pi, 0, 0))
		local inTorso = joint.C0 * joint.C1:Inverse() * extra
		local tip = inTorso * Vector3.new(0, -arm.Size.Y * 0.5, 0)
		tips += tip
		along += tip - inTorso * joint.C1.Position
	end
	if along.Magnitude < 1e-3 then
		return nil
	end
	local up = along.Unit
	local across = Vector3.xAxis - up * up.X
	if across.Magnitude < 1e-3 then
		return nil
	end
	across = across.Unit
	return CFrame.fromMatrix(tips * 0.5, across, up, across:Cross(up))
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

-- What shows without being a part: particles, lights, beams, trails and the
-- old Fire, Smoke and Sparkles, all switched by Enabled
local function isEffect(instance: Instance): boolean
	return instance:IsA("ParticleEmitter")
		or instance:IsA("Light")
		or instance:IsA("Beam")
		or instance:IsA("Trail")
		or instance:IsA("Fire")
		or instance:IsA("Smoke")
		or instance:IsA("Sparkles")
end


-- [model] = { count, looks, effects }: carried models hidden while a copy of
-- them is thrown. Counted, so a throw ending cannot show one that a newer
-- throw has just hidden again.
local hiddenModels = setmetatable({}, { __mode = "k" })

local function hideModel(model: Model)
	local entry = hiddenModels[model]
	if entry then
		entry.count += 1
		return
	end
	entry = { count = 1, looks = {}, effects = {} }
	for _, descendant in model:GetDescendants() do
		if isLook(descendant) then
			descendant.LocalTransparencyModifier = 1
			table.insert(entry.looks, descendant)
		elseif isEffect(descendant) then
			-- Particles and lights take no notice of transparency
			entry.effects[descendant] = descendant.Enabled
			descendant.Enabled = false
		end
	end
	hiddenModels[model] = entry
end

local function showModel(model: Model)
	local entry = hiddenModels[model]
	if not entry then
		return
	end
	entry.count -= 1
	if entry.count > 0 then
		return
	end
	hiddenModels[model] = nil
	if not model.Parent then
		return
	end
	for _, look in entry.looks do
		if look.Parent then
			look.LocalTransparencyModifier = 0
		end
	end
	for effect, enabled in entry.effects do
		if effect.Parent then
			effect.Enabled = enabled
		end
	end
end

--[=[
	A copy of `model` to throw, standing exactly where it stands: off the head
	it is welded to, anchored, out of every query, and solid on this screen.
	Nil for a model that cannot be copied.
]=]
local function copyForThrow(model: Model): Model?
	local copy = model:Clone()
	if not copy then
		return nil
	end
	for _, descendant in copy:GetDescendants() do
		if descendant:IsA("WeldConstraint") or descendant:IsA("JointInstance") then
			-- Only what holds it to something outside it: the carry's weld to
			-- the head. Its own joints keep its pieces together.
			local a, b = descendant.Part0, descendant.Part1
			if (a and not a:IsDescendantOf(copy)) or (b and not b:IsDescendantOf(copy)) then
				descendant:Destroy()
			end
		elseif descendant:IsA("Highlight") then
			-- A glow still fading off the carried one would never fade on this
			descendant:Destroy()
		end
	end
	for _, descendant in copy:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.LocalTransparencyModifier = 0
		elseif isLook(descendant) then
			descendant.LocalTransparencyModifier = 0
		end
	end
	return copy
end

-- A burst of sparkles at `position`, cleared away once they have gone
local function burst(position: Vector3, color: Color3, count: number, spread: number, speed: number)
	local holder = lookPart(effectsFolder())
	holder.Transparency = 1
	holder.Size = Vector3.one * 0.2
	holder.CFrame = CFrame.new(position)

	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = SPARK_TEXTURE
	emitter.Color = ColorSequence.new(color)
	emitter.LightEmission = 1
	emitter.LightInfluence = 0
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3 + spread * 0.06),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = NumberRange.new(0.25, 0.5)
	emitter.Speed = NumberRange.new(speed, speed * 1.8)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = Vector3.new(0, -10, 0)
	emitter.Drag = 4
	emitter.Rate = 0
	emitter.Parent = holder
	emitter:Emit(count)

	task.delay(1, function()
		holder:Destroy()
	end)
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
-- A throw

local Throw = {}
Throw.__index = Throw

-- Every throw playing, and what each player has going
local throws = {}
local overhead = {} -- [player] = the model settled over their head
local awaiting = {} -- [player] = their throw still to hear where it landed
local posing = {} -- [player] = the throw that has their body
local byPart = {} -- [placed part] = the throw bringing it in
local pending = {} -- [player] = a placement of theirs seen before their carry ended
local latest = {} -- [player] = their newest throw
local refilling = {} -- [player] = the next one popping into their hands

-- Placed parts already spoken for: thrown to, or seen and left to drop in by
-- themselves. Weak, so a part that is gone goes from here too.
local claimed = setmetatable({}, { __mode = "k" })

local stepped: RBXScriptConnection? = nil
local heartbeat: RBXScriptConnection? = nil
local viewBound = false

--[=[
	A throw of `player`'s `original` -- the model over their head -- to the
	volume `volume` (its middle) of `size` will stand in: where the server
	stands the placed part, or where it is about to. `part` is that part,
	when it is already there. Nil when there is no body to throw it with, or
	nothing to throw.
]=]
function Throw.new(player: Player, original: Model, volume: CFrame, size: Vector3, part: BasePart?)
	local rig = bindRig(player.Character)
	if not rig then
		return nil
	end
	local hands = carryHands(rig)
	if not hands then
		return nil
	end
	local clone = copyForThrow(original)
	if not clone then
		return nil
	end

	local now = os.clock()
	local self = setmetatable({
		player = player,
		rig = rig,
		original = original,
		clone = clone,
		volume = volume,
		volumeSize = size,
		part = part,
		startedAt = now,
		pose = {},
		scale = 1,
		turnNow = 0,
		turnFrom = 0,
		turnTime = TURN_BASE,
		bodyFrom = 0,
		armFrom = 1,
	}, Throw)

	-- Measured at its real size, as it stands now: over the head
	self.fullScale = clone:GetScale()
	local box, boxSize = clone:GetBoundingBox()
	self.toPivot = box:ToObjectSpace(clone:GetPivot())
	self.boxSize = boxSize
	self.center = box
	self.correction = modelYawCorrection(clone)

	-- Held on the hands as it sits on them when they carry it, all in the
	-- torso's space; the arms' swing from there is what tips it
	self.inHands = hands:Inverse() * (rig.torso.CFrame:Inverse() * box)
	self.tipFrom = hands.Rotation

	-- Through the carrier's own eyes: the camera and the view's arms play it,
	-- and the camera already faces where it goes
	local camera = workspace.CurrentCamera
	local viewed = player == LocalPlayer
		and camera ~= nil
		and camera.CameraType ~= Enum.CameraType.Scriptable
		and not isThirdPerson()
	if viewed then
		self:_startView()
	else
		-- Turned to face where it goes, over the load
		self.turnNow = turnToward(rig.root, volume.Position)
		self.turnTime = math.clamp(TURN_BASE + math.abs(self.turnNow) * TURN_PER_RADIAN, TURN_BASE, TURN_MAX)
		self.shuffles = math.abs(self.turnNow) >= TURN_FROM
	end
	self.loadTime = math.max(LOAD_TIME, self.turnTime)

	-- The copy in and the carried one out of sight, and the arms: last, since
	-- each must be undone once done, and nothing after them can fail
	clone.Parent = effectsFolder()
	hideModel(original)
	self.hiding = true
	self:_takeArms()
	-- The local carrier's body leans and steps with it, and their eye with it:
	-- the aim looks from where the eye sat before (stableAim). The swish
	-- starts with it.
	if player == LocalPlayer then
		stableAim.holdEye(self, true)
		swish()
	end
	return self
end

--[=[
	The arms, from CarryPoseController -- or from the throw before this one,
	still following through, which hands over the body exactly as it has it.
	The load starts from there.
]=]
function Throw:_takeArms()
	local character = self.rig.character
	local was = CarryPoseController:Suspend(character, true)
	self.armsTaken = true

	-- Where CarryPoseController had the arms, and how strongly
	local start = table.clone(CARRY_POSE)
	start.arm = was * math.pi
	start.lift = CARRY_LIFT * clamp01((was - 0.5) / 0.5)
	self.armFrom = smoothstep(math.min(was / 0.5, 1))

	-- A throw before this one still following through: the body exactly as it
	-- has it, turn and all, and the arms too if it still has those
	local previous = posing[self.player]
	if previous and previous ~= self and not previous.poseDone then
		for _, field in BODY_FIELDS do
			start[field] = previous.pose[field] or 0
		end
		self.bodyFrom = previous.bodyWeight or 0
		self.turnFrom = previous.turnApplied or 0
		if not previous.armsBack then
			for _, field in ARM_FIELDS do
				start[field] = previous.pose[field] or start[field]
			end
			self.armFrom = previous.armWeight or 1
		end
		-- Its hold on the arms goes; this one's keeps them
		previous:_cutBody()
	end
	posing[self.player] = self

	self.loadKeys = {
		key(0, smoothstep, start),
		key(self.loadTime, smoothstep, LOADED_POSE),
	}
	poseAt(self.loadKeys, 0, self.pose)
end

-- The volume it lands in: the placed part once it is known, the click's
-- prediction until then
function Throw:_target(): (CFrame, Vector3)
	local part = self.part
	if part and part.Parent then
		return part.CFrame, part.Size
	end
	return self.volume, self.volumeSize
end

-- Stands the copy with its middle at `center`, at `scale` of its real size
function Throw:_place(center: CFrame, scale: number)
	local clone = self.clone
	if not clone or not clone.Parent then
		return
	end
	scale = math.max(scale, 0.02)
	if math.abs(scale - self.scale) > 1e-3 then
		clone:ScaleTo(self.fullScale * scale)
		self.scale = scale
	end
	self.center = center
	clone:PivotTo(center * CFrame.new(self.toPivot.Position * self.scale) * self.toPivot.Rotation)
end

-- Where it sits in the hands this frame, or nil when they cannot be read: on
-- them as they carry it, taking the body's every move but only part of the
-- arms' swing
function Throw:_held(): CFrame?
	local hands = handsFrame(self.rig)
	if not hands then
		return nil
	end
	local torso = self.rig.torso.CFrame.Rotation
	local tip = self.tipFrom:Lerp(torso:Inverse() * hands.Rotation, TILT_SHARE)
	return CFrame.new(hands.Position) * torso * tip * self.inHands
end

--[=[
	Stands the copy in the hands, at its real size. Started anywhere other than
	in them -- the arms were not yet up when it began -- it settles into them
	over the load rather than jumping there.
]=]
function Throw:_placeHeld(now: number): boolean
	local held = self:_held()
	if not held then
		return false
	end
	if not self.holdOffset then
		self.holdOffset = held:Inverse() * self.center
	end
	local settled = smoothstep((now - self.startedAt) / self.loadTime)
	self:_place(held * self.holdOffset:Lerp(CFrame.identity, settled), 1)
	return true
end

--------------------------------------------------------------------------------
-- Its placement

--[=[
	The placed defence this throw lands, once it is known: `part` the server's,
	`model` its look -- held off the map until the throw gets there -- and
	`drop` what drops it in, given how far above its spot to start.
]=]
function Throw:attach(part: BasePart, model: Model, drop: (height: number?) -> ())
	self.part = part
	byPart[part] = self
	if self.drop and self.dropModel ~= model then
		-- Another model for the same spot: the one before drops in by itself
		task.spawn(self.drop, nil)
	end
	self.dropModel = model
	self.drop = drop
	model:SetAttribute(PLACING_ATTRIBUTE, true)
end

-- The placed model dropped in by itself, if this was still holding it back
function Throw:_giveBack()
	local drop = self.drop
	self.drop = nil
	if drop and self.part and self.part.Parent then
		task.spawn(drop, nil)
	end
end

--------------------------------------------------------------------------------
-- How it goes

-- The throw itself, now: the arms whip over, and it is let go as they pass
-- RELEASE_ARM -- the same in first person, where it is what sends it out
-- over the top of the view
function Throw:_go(now: number)
	self.goAt = now
	if awaiting[self.player] == self then
		awaiting[self.player] = nil
	end

	local start = table.clone(self.pose)

	-- The head comes up after it, toward the top of where it flies
	local follow = table.clone(FOLLOW_POSE)
	local head = self.rig.head
	if head and head.Parent then
		local volume, size = self:_target()
		local top = volume.Position + Vector3.yAxis * playPlacement.dropHeight(size)
		local toward = top - head.Position
		-- Measured from the torso, which leans forward under it
		local elevation = math.atan2(toward.Y, math.max(flat(toward).Magnitude, 1e-3))
		follow.head = math.clamp(elevation + follow.lean, WATCH_MIN, WATCH_MAX)
	end
	self.throwKeys = {
		key(0, smoothstep, start),
		key(DRIVE_TIME, smoothstep, DRIVE_POSE, easeInQuad),
		key(DRIVE_TIME + FOLLOW_TIME, easeOutCubic, follow),
	}

	-- Let go where the arms pass RELEASE_ARM: they speed up as the square of
	-- the time, from wherever they start
	local from, to = start.arm, DRIVE_POSE.arm
	local share = if from > to then clamp01((from - RELEASE_ARM) / (from - to)) else 0
	self.releaseAt = now + DRIVE_TIME * math.sqrt(share)
	self.poseEnd = now + self.throwKeys[#self.throwKeys].t
end

-- A click the server refused: the load undone, and the carried one shown
-- again once the copy is back where it is
function Throw:cancel(now: number)
	if self.goAt or self.cancelledAt or self.abortedAt then
		return
	end
	self.cancelledAt = now
	if awaiting[self.player] == self then
		awaiting[self.player] = nil
	end
	self:_endView()
	self.cancelKeys = {
		key(0, smoothstep, table.clone(self.pose)),
		key(CANCEL_TIME, smoothstep, CARRY_POSE),
	}
	self.poseEnd = now + CANCEL_TIME
	self:_giveBack()
end

-- Given up on: its carry ended with no placement to throw it to. It goes in
-- a puff, where it is.
function Throw:_abort(now: number)
	if self.abortedAt then
		return
	end
	self.abortedAt = now
	if awaiting[self.player] == self then
		awaiting[self.player] = nil
	end
	self:_endView()
	if not self.poseEnd or self.poseEnd > now then
		self.poseEnd = now
	end
	self:_poof(now)
	self:_giveBack()
end

function Throw:_poof(now: number)
	if self.poofAt or not self.clone then
		return
	end
	self.poofAt = now
	self.poofScale = self.scale
	self:_removeTrail()
	if self.unglow then
		self.unglow()
		self.unglow = nil
	end
	local size = self.boxSize * self.scale
	burst(self.center.Position, PUFF_COLOR, POOF_COUNT, math.max(size.X, size.Z), 4 + math.max(size.X, size.Z))
end

--------------------------------------------------------------------------------
-- The body

-- Poses the carrier for this frame (Stepped, after the animations): true
-- while the throw still has the body
function Throw:stepPose(now: number): boolean
	local rig = self.rig
	if self.poseDone then
		return false
	end
	if not rig.character.Parent or not rig.torso.Parent then
		self:_cutBody()
		return false
	end
	local t = now - self.startedAt
	local poseEnd = self.poseEnd or math.huge
	if now >= poseEnd + BLEND_OUT then
		self:_cutBody()
		return false
	end

	local pose = self.pose
	local keys, at = nil, 0
	if self.cancelledAt then
		keys, at = self.cancelKeys, now - self.cancelledAt
	elseif self.goAt then
		keys, at = self.throwKeys, now - self.goAt
	elseif not self.abortedAt then
		keys, at = self.loadKeys, t
	end
	if keys then
		poseAt(keys, at, pose)
	end

	-- Facing where it goes, read again each frame from where the body really
	-- faces, so whatever turns it meanwhile is made up; the feet shuffling
	-- round while it turns. In first person the camera faces it already: any
	-- turn left by a throw before is only eased out.
	if not self.view then
		local volume = self:_target()
		self.turnNow = turnToward(rig.root, volume.Position, self.turnNow)
		if self.shuffles and t < self.turnTime then
			local step = math.sin(math.pi * t / self.turnTime)
			pose.front += TURN_STEP_FRONT * step
			pose.back += TURN_STEP_BACK * step
		end
	end
	local turn = self.turnFrom + (self.turnNow - self.turnFrom) * smoothstep(t / self.turnTime)

	-- Its own facing made the turned one as the pose eases off, for the local
	-- carrier: the body faces the same way before and after, so nothing shows,
	-- and it does not turn back. Not while walking, nor while the camera holds
	-- the facing, nor for a throw that never went.
	local speed = flat(rig.root.AssemblyLinearVelocity).Magnitude
	if self.player == LocalPlayer and self.goAt and not self.view and not self.facingSet and now >= poseEnd then
		self.facingSet = true
		local turned = math.abs(self.turnNow) > 0.05
		local still = speed < STILL_SPEED
		local cameraTurns = UserInputService.MouseBehavior == Enum.MouseBehavior.LockCenter
		if turned and still and not cameraTurns then
			rig.root.CFrame = rig.root.CFrame * CFrame.Angles(0, self.turnNow, 0)
			self.turnNow = turnToward(rig.root, self:_target().Position, 0)
		end
	end

	local out = 1 - smoothstep((now - poseEnd) / BLEND_OUT)
	local bodyWeight = (self.bodyFrom + (1 - self.bodyFrom) * smoothstep(t / BLEND_IN)) * out
	local legWeight = bodyWeight * (1 - clamp01((speed - 1) / (LEGS_FREE_SPEED - 1)))

	-- The arms go back to CarryPoseController where this leaves them, once it
	-- is over -- or, a moment after letting go, when the next one is already
	-- being carried: they go up for it
	local nextCarried = self.releasedAt ~= nil
		and now - self.releasedAt >= ARMS_BACK_AFTER
		and self.player:GetAttribute("Carry") ~= nil
	if not self.armsBack and (now >= poseEnd or nextCarried) then
		self:_releaseArms(clamp01(pose.arm / math.pi))
	end
	local armWeight = if self.armsBack then 0 else self.armFrom + (1 - self.armFrom) * smoothstep(t / BLEND_IN)

	-- As it has the body this frame, for a throw that takes it over
	self.bodyWeight = bodyWeight
	self.armWeight = armWeight
	self.turnApplied = turn

	-- Through the carrier's own eyes, only part of the lean, step and nod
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

-- The arms back to CarryPoseController, `level` along its swing
function Throw:_releaseArms(level: number?)
	if self.armsBack or not self.armsTaken then
		return
	end
	self.armsBack = true
	CarryPoseController:Suspend(self.rig.character, false, level or 0)
end

-- The body let go of, from wherever it is: done, or handed to a newer throw
function Throw:_cutBody()
	if self.poseDone then
		return
	end
	self.poseDone = true
	self:_releaseArms(clamp01((self.pose.arm or 0) / math.pi))
	if posing[self.player] == self then
		posing[self.player] = nil
	end
	stableAim.holdEye(self, false)
end

--------------------------------------------------------------------------------
-- The defence

-- The copy this frame (Heartbeat, once the pose has moved the body): true
-- while there is still any of it to play
function Throw:step(now: number): boolean
	local clone = self.clone
	if not clone then
		return false
	end
	if not clone.Parent then
		self.clone = nil
		return false
	end
	local t = now - self.startedAt

	-- Gone in a puff: shrinking to nothing where it is
	if self.poofAt then
		local u = (now - self.poofAt) / POOF_TIME
		if u >= 1 then
			self:_dropClone()
			return false
		end
		self:_place(self.center, self.poofScale * (1 - easeInQuad(u)))
		return true
	end

	-- Refused: back where the carried one is, then that one shown again
	if self.cancelledAt then
		local held = self:_placeHeld(now)
		if now >= self.cancelledAt + CANCEL_TIME or not held then
			self:_dropClone()
			return false
		end
		return true
	end

	if not self.releasedAt then
		if not self.goAt then
			-- Ready once loaded, and the spot is known for certain
			if t >= self.loadTime and self.part then
				self:_go(now)
			elseif self.carryEndedAt and (now - self.carryEndedAt > LANDING_WAIT or t > MAX_HOLD) then
				self:_abort(now)
				return true
			elseif t > MAX_HOLD then
				-- Still carried: put back
				self:cancel(now)
				return true
			end
		end

		self:_placeHeld(now)
		if self.goAt and now >= self.releaseAt then
			self:_letGo(now)
		end
		return true
	end

	return self:_stepFlight(now)
end

--[=[
	Out of the hands: up to the top of its drop, where the placed model takes
	over. The drop starts from its own height over its spot, or higher if that
	would not clear where it left the hands by MIN_RISE.
]=]
function Throw:_letGo(now: number)
	self.releasedAt = now

	local from = self.center
	local volume, size = self:_target()
	local across = flat(volume.Position - from.Position).Magnitude
	local lob = MIN_RISE + math.min(across * RISE_PER_STUD, RISE_MAX)
	local height = math.max(playPlacement.dropHeight(size), from.Y - volume.Y + lob)
	local top = CFrame.new(volume.Position + Vector3.yAxis * height) * volume.Rotation * self.correction

	self.from = from
	self.fromScale = self.scale
	self.top = top
	self.height = height
	local rise = math.max(top.Y - from.Y, 0)
	self.flight = math.clamp(FLIGHT_BASE + across * FLIGHT_PER_STUD + rise * FLIGHT_PER_RISE, FLIGHT_MIN, FLIGHT_MAX)

	-- The flash, the streak behind it, and the puff off the hands
	self.unglow = upgradeEffects.glow(self.clone)
	self:_addTrail()
	local footprint = math.max(self.boxSize.X, self.boxSize.Z) * self.scale
	local below = from.Position - from.UpVector * (self.boxSize.Y * self.scale * 0.5)
	burst(below, PUFF_COLOR, PUFF_COUNT, math.min(footprint, 4), 5)
end

-- The flight this frame: true while it is still on its way
function Throw:_stepFlight(now: number): boolean
	if self.arrived then
		return self:_stepHover(now)
	end

	local s = clamp01((now - self.releasedAt) / self.flight)
	local from, top = self.from.Position, self.top.Position
	local across = easeOutQuad(s)
	local up = easeOutCubic(s)
	local position = Vector3.new(
		from.X + (top.X - from.X) * across,
		from.Y + (top.Y - from.Y) * up,
		from.Z + (top.Z - from.Z) * across
	)
	local rotation = self.from.Rotation:Lerp(self.top.Rotation, easeOutCubic(s))
	local scale = self.fromScale + (1 - self.fromScale) * smoothstep(s)
	scale *= 1 + LAUNCH_POP * math.sin(math.pi * clamp01(s / 0.35))
	self:_place(CFrame.new(position) * rotation, scale)

	if self.unglow and s >= UNGLOW_AT then
		self.unglow()
		self.unglow = nil
	end

	if s >= 1 then
		self.arrived = now
		self:_place(self.top, 1)
		if self.trail then
			self.trail[3].Enabled = false
		end
		return self:_stepHover(now)
	end

	-- Gone up out of the top of this screen with the top of its flight out of
	-- sight too: nothing more of the flight would be seen here, so the drop
	-- starts now instead of after it -- it comes down into view all the sooner
	if s >= SKIP_FROM and self.drop and self:_outOfSightAbove() then
		return self:_handOver()
	end
	return true
end

-- Whether its underside and the underside at the top of its flight are both
-- above the top of the screen
function Throw:_outOfSightAbove(): boolean
	local camera = workspace.CurrentCamera
	if not camera then
		return false
	end
	local function above(point: Vector3): boolean
		local screen = camera:WorldToViewportPoint(point)
		return screen.Z > 0 and screen.Y < 0
	end
	local now = self.center.Position - self.center.UpVector * (self.boxSize.Y * self.scale * 0.5)
	local top = self.top.Position - self.top.UpVector * (self.boxSize.Y * 0.5)
	return above(now) and above(top)
end

--[=[
	At the top: handed over to the placed model, which drops in from right here
	-- the same frame it goes, so nothing shows the change. One that has still
	to arrive is waited for, a little.
]=]
function Throw:_stepHover(now: number): boolean
	local part = self.part
	if part and not part.Parent then
		-- Gone before it got there: sold, or broken already
		self.drop = nil
		self:_poof(now)
		return true
	end

	if self.drop then
		return self:_handOver()
	end

	if now - self.arrived > HOVER_WAIT then
		self:_poof(now)
	end
	return true
end

-- The placed model dropping in from the top of the flight, and the copy gone
-- the same frame. False: nothing of it left to fly.
function Throw:_handOver(): boolean
	local drop = self.drop
	self.drop = nil
	if drop then
		local ok, problem = pcall(drop, self.height)
		if not ok then
			warn("[playThrow] could not drop it in:", problem)
		end
	end
	self:_dropClone()
	return false
end

-- The copy gone, and the carried one shown again if it is still about
function Throw:_dropClone()
	self:_removeTrail()
	if self.unglow then
		self.unglow()
		self.unglow = nil
	end
	if self.clone then
		self.clone:Destroy()
		self.clone = nil
	end
	if self.hiding then
		self.hiding = false
		showModel(self.original)
	end
end

--[=[
	The streak: two attachments close round its middle, so it draws a ribbon
	along the path rather than a fan of the whole model turning.
]=]
function Throw:_addTrail()
	local clone = self.clone
	local primary = clone and (clone.PrimaryPart or clone:FindFirstChildWhichIsA("BasePart", true))
	if not primary or self.trail then
		return
	end
	-- Half a stud apart at its real size, scaled with it
	local middle = primary.CFrame:PointToObjectSpace(self.center.Position)
	local gap = Vector3.new(0, 0.25 * self.scale, 0)
	local a0 = Instance.new("Attachment")
	a0.Name = "ThrowTrail0"
	a0.Position = middle + gap
	a0.Parent = primary
	local a1 = Instance.new("Attachment")
	a1.Name = "ThrowTrail1"
	a1.Position = middle - gap
	a1.Parent = primary

	local width = math.clamp(math.min(self.boxSize.X, self.boxSize.Z) * TRAIL_SHARE, TRAIL_MIN, TRAIL_MAX)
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

function Throw:_removeTrail()
	if self.trail then
		for _, instance in self.trail do
			instance:Destroy()
		end
		self.trail = nil
	end
end

--------------------------------------------------------------------------------
-- First person

--[=[
	The view's arms, and the carrier's real ones out of sight while those are
	up. A view still playing out the throw before this one -- placing them one
	after another -- is taken over as it is: its hands finish going out of
	sight, and the camera eases on from wherever that left it.
]=]
function Throw:_startView()
	local rig = self.rig

	local hidden = {}
	for _, arm in { rig.rightArm, rig.leftArm } do
		table.insert(hidden, arm)
		for _, descendant in arm:GetDescendants() do
			if isLook(descendant) then
				table.insert(hidden, descendant)
			end
		end
	end

	local view = {
		appliedPitch = 0,
		fovApplied = 0,
		fovWritten = nil,
		hidden = hidden,
		handNow = {},
		handsFrom = {},
		inherit = { pitch = 0, roll = 0, fov = 0 },
	}

	local previous = latest[self.player]
	local old = previous and previous ~= self and previous.view
	if old and not old.ended and old.armsRig then
		view.armsRig, view.arms = old.armsRig, old.arms
		old.armsRig = nil
		for side, hand in old.handNow do
			view.handsFrom[side] = hand
		end
		view.inherit = { pitch = math.deg(old.appliedPitch), roll = old.roll or 0, fov = old.fovApplied }
		view.appliedPitch = old.appliedPitch
		view.fovApplied = old.fovApplied
		view.fovWritten = old.fovWritten
		previous:_endView(true)
		-- The pitch it left on the camera is this one's now
		stableAim.tilt(self, view.appliedPitch)
	else
		view.armsRig, view.arms = buildViewArms(rig.character, effectsFolder())
	end
	self.view = view
end

-- The view's arms gone, the real ones back, and the camera as it was --
-- unless a newer throw has taken the camera on (`handedOn`)
function Throw:_endView(handedOn: boolean?)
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

	local camera = workspace.CurrentCamera
	if camera and not handedOn then
		if view.appliedPitch ~= 0 then
			local pitch, yaw = camera.CFrame:ToOrientation()
			camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.fromOrientation(pitch - view.appliedPitch, yaw, 0)
		end
		if view.fovWritten and math.abs(camera.FieldOfView - view.fovWritten) < 1e-3 then
			camera.FieldOfView -= view.fovApplied
		end
	end
	view.appliedPitch = 0
	view.fovApplied = 0
	stableAim.tilt(self, nil)
end

--[=[
	The camera this frame (after the camera scripts): eased back into the
	load, kicked forward into the throw, and the field of view with it. Laid on by what
	changed since last frame, so the mouse still turns it on top. True while
	there is any of it to play.
]=]
function Throw:stepCamera(now: number): boolean
	local view = self.view
	local camera = workspace.CurrentCamera
	if not view or view.ended or not camera then
		return false
	end

	local pitch, roll, fov
	if self.goAt then
		pitch, roll, fov = cameraKeysAt(VIEW_THROW_CAMERA, now - self.goAt)
	else
		pitch, roll, fov = cameraKeysAt(VIEW_LOAD_CAMERA, now - self.startedAt)
	end

	-- Whatever the throw before left on it, easing out
	local inherit = view.inherit
	local left = 1 - smoothstep((now - self.startedAt) / VIEW_INHERIT_TIME)
	pitch += inherit.pitch * left
	roll += inherit.roll * left
	fov += inherit.fov * left
	view.roll = roll

	-- What it really laid on, after the clamp, so it can be taken off again --
	-- and the aim (stableAim) knows to look past it
	local pitchNow, yawNow = camera.CFrame:ToOrientation()
	local looked = pitchNow - view.appliedPitch
	pitchNow = math.clamp(looked + math.rad(pitch), -1.4, 1.4)
	view.appliedPitch = pitchNow - looked
	stableAim.tilt(self, view.appliedPitch)
	camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.fromOrientation(pitchNow, yawNow, 0) * CFrame.Angles(0, 0, math.rad(roll))

	-- The field of view, over whatever else sets it: anything that wrote it
	-- since this did is the new base
	local current = camera.FieldOfView
	local base = if view.fovWritten and math.abs(current - view.fovWritten) < 1e-3 then current - view.fovApplied else current
	camera.FieldOfView = base + fov
	view.fovApplied = fov
	view.fovWritten = base + fov

	return not self.goAt or now - self.goAt < VIEW_THROW_CAMERA[#VIEW_THROW_CAMERA][1]
end

-- Where a hand is along the throw-in's sweep, `u` of the way through its
-- time: quick from the start, easing into the follow-through
local function sweepAt(u: number): Vector3
	local x = 1 - (1 - clamp01(u)) ^ VIEW_SWEEP_EASE
	local v = 1 - x
	local path = VIEW_SWEEP_PATH
	return path[1] * (v * v * v) + path[2] * (3 * v * v * x) + path[3] * (3 * v * x * x) + path[4] * (x * x * x)
end

--[=[
	The view's hands this frame, where the eye is (after FpsCamera has put the
	camera at the head): out of sight behind the head through the load, then
	whipped over the top after the defence the body throws, down through the
	view and out at the bottom. A pair taken over from the throw before finish
	going out of sight first. True while there is still any of it to show.
]=]
function Throw:stepView(now: number): boolean
	local view = self.view
	local camera = workspace.CurrentCamera
	if not view or view.ended or not camera then
		return false
	end
	-- Zoomed out, or nobody left to throw: the view is over
	if isThirdPerson() or not self.rig.character.Parent then
		self:_endView()
		return false
	end
	local eye = camera.CFrame

	-- The carrier's own arms kept out of sight: the camera scripts write this too
	for _, look in view.hidden do
		look.LocalTransparencyModifier = 1
	end

	local sweeping = self.goAt ~= nil and now - self.goAt < VIEW_SWEEP
	for side, arm in view.arms do
		local mirror = Vector3.new(side, 1, 1) * VIEW_SCALE
		local hand = nil
		if self.goAt then
			if sweeping then
				hand = sweepAt((now - self.goAt) / VIEW_SWEEP) * mirror
			end
		elseif view.handsFrom[side] then
			local u = (now - self.startedAt) / VIEW_HANDOVER
			if u < 1 then
				hand = view.handsFrom[side]:Lerp(VIEW_GONE * mirror, easeInQuad(u))
			end
		end

		if hand then
			placeViewArm(arm, eye, VIEW_SHOULDER * mirror, hand)
			view.handNow[side] = hand
		else
			if arm.Transparency ~= 1 then
				arm.Transparency = 1
			end
			view.handNow[side] = nil
		end
	end

	-- Kept while loading (the throw is still to come) and while sweeping
	return self.goAt == nil or sweeping
end

--------------------------------------------------------------------------------
-- Done

-- Everything this throw still holds, let go
function Throw:destroy()
	self:_cutBody()
	self:_endView()
	self:_giveBack()
	self:_dropClone()
	if awaiting[self.player] == self then
		awaiting[self.player] = nil
	end
	if self.part and byPart[self.part] == self then
		byPart[self.part] = nil
	end
end

--------------------------------------------------------------------------------
-- The refill

local Refill = {}
Refill.__index = Refill

local refills = {}

--[=[
	`model` popping into `player`'s hands at `carried` (its pivot over their
	head), once `after` -- the throw that emptied them -- has let go. Out of
	sight until then.
]=]
function Refill.new(player: Player, model: Model, carried: CFrame, onLanded: (pivot: CFrame) -> (), after)
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not (head and head:IsA("BasePart")) then
		return nil
	end

	local box, size = model:GetBoundingBox()
	local toPivot = box:ToObjectSpace(model:GetPivot())
	local self = setmetatable({
		player = player,
		model = model,
		head = head,
		onLanded = onLanded,
		after = after,
		createdAt = os.clock(),
		fullScale = model:GetScale(),
		toPivot = toPivot,
		size = size,
		scale = 1,
		-- Where its box is carried, kept on the head it is about to be welded to
		onHead = head.CFrame:Inverse() * (carried * toPivot:Inverse()),
	}, Refill)

	-- Hidden last: nothing after it can fail and leave it out of sight
	self:_place(REFILL_FROM)
	hideModel(model)
	self.hidden = true
	return self
end

-- Where it is carried this frame, grown to `scale` up off its underside
function Refill:_place(scale: number)
	local box = self.head.CFrame * self.onHead
	local bottom = box.Position - box.UpVector * (self.size.Y * 0.5)
	local center = CFrame.new(bottom + box.UpVector * (self.size.Y * 0.5 * scale)) * box.Rotation
	if math.abs(scale - self.scale) > 1e-3 then
		self.model:ScaleTo(self.fullScale * math.max(scale, 0.05))
		self.scale = scale
	end
	self.model:PivotTo(center * CFrame.new(self.toPivot.Position * self.scale) * self.toPivot.Rotation)
end

function Refill:_show()
	if self.hidden then
		self.hidden = false
		showModel(self.model)
	end
end

--[=[
	Done: in the hands at its real size, and handed over to be welded there.
	Straight away, when it is about to be thrown itself.
]=]
function Refill:finish()
	if self.done then
		return
	end
	self.done = true
	if refilling[self.player] == self then
		refilling[self.player] = nil
	end
	self:_show()
	if not self.model.Parent then
		return
	end
	if self.head.Parent then
		self:_place(1)
	end
	self.model:ScaleTo(self.fullScale)
	self.scale = 1
	task.spawn(self.onLanded, self.model:GetPivot())
end

-- True while it is still to pop in, or growing
function Refill:step(now: number): boolean
	if self.done then
		return false
	end
	if not self.model.Parent then
		-- Dropped or placed before it got there
		self.done = true
		self:_show()
		if refilling[self.player] == self then
			refilling[self.player] = nil
		end
		return false
	end
	if not self.head.Parent then
		self:finish()
		return false
	end

	if not self.startedAt then
		local after = self.after
		local out = after == nil or after.cancelledAt or after.abortedAt or after.poseDone
		local ready = out
			or (after.releasedAt ~= nil and now - after.releasedAt >= REFILL_DELAY)
			or now - self.createdAt >= REFILL_MAX_WAIT
		if not ready then
			-- Following the head, out of sight
			self:_place(REFILL_FROM)
			return true
		end
		self.startedAt = now
		self:_show()
		local box = self.head.CFrame * self.onHead
		local spread = math.max(self.size.X, self.size.Z)
		burst(box.Position - box.UpVector * (self.size.Y * 0.5), REFILL_COLOR, REFILL_SPARKLES, spread, 3)
	end

	local u = (now - self.startedAt) / REFILL_TIME
	if u >= 1 then
		self:finish()
		return false
	end
	self:_place(REFILL_FROM + (1 - REFILL_FROM) * easeOutBack(u))
	return true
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
	for _, throw in throws do
		if throw.view and not throw.view.ended then
			viewing = true
		end
	end
	if not viewing then
		unbindView()
	end

	if #throws > 0 or #refills > 0 then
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
	for _, throw in throws do
		local ok, problem = pcall(throw.stepPose, throw, now)
		if not ok then
			warn("[playThrow]", problem)
			pcall(throw._cutBody, throw)
		end
	end
end

-- The defences, once the poses have moved the bodies, and the refills
local function stepAll()
	local now = os.clock()
	for index = #throws, 1, -1 do
		local throw = throws[index]
		local ok, flying = pcall(throw.step, throw, now)
		if not ok then
			warn("[playThrow]", flying)
		end
		local holdsBody = ok and not throw.poseDone
		local viewing = ok and throw.view ~= nil and not throw.view.ended
		if not ok or not (flying or holdsBody or viewing) then
			table.remove(throws, index)
			pcall(throw.destroy, throw)
		end
	end

	for index = #refills, 1, -1 do
		local refill = refills[index]
		local ok, growing = pcall(refill.step, refill, now)
		if not ok then
			-- Carried as it is, at its real size
			warn("[playThrow]", growing)
			pcall(refill.finish, refill)
		end
		if not ok or not growing then
			table.remove(refills, index)
		end
	end

	disconnectIfIdle()
end

-- The carrier's camera, after the camera scripts
local function viewCameraAll()
	local now = os.clock()
	for _, throw in throws do
		local view = throw.view
		if view and not view.ended then
			local ok, playing = pcall(throw.stepCamera, throw, now)
			if not ok then
				warn("[playThrow]", playing)
			end
			view.cameraDone = not ok or not playing
		end
	end
end

-- The carrier's view's hands, where the eye ends up
local function viewHandsAll()
	local now = os.clock()
	for _, throw in throws do
		local view = throw.view
		if view and not view.ended then
			local ok, playing = pcall(throw.stepView, throw, now)
			if not ok then
				warn("[playThrow]", playing)
			end
			if (not ok or not playing) and view.cameraDone then
				pcall(throw._endView, throw)
			end
		end
	end
end

local function run()
	if not stepped then
		stepped = RunService.Stepped:Connect(Profiler.wrap("Anim.Throw pose", poseAll))
	end
	if not heartbeat then
		heartbeat = RunService.Heartbeat:Connect(Profiler.wrap("Anim.Throw step", stepAll))
	end
end

local function start(throw)
	table.insert(throws, throw)
	run()
	if throw.view and not viewBound then
		viewBound = true
		RunService:BindToRenderStep(VIEW_CAMERA_BIND, VIEW_CAMERA_PRIORITY, Profiler.wrap("Anim.Throw camera", viewCameraAll))
		RunService:BindToRenderStep(VIEW_HANDS_BIND, VIEW_HANDS_PRIORITY, Profiler.wrap("Anim.Throw hands", viewHandsAll))
	end
end

local function begin(player: Player, original: Model, volume: CFrame, size: Vector3, part: BasePart?)
	local ok, throw = pcall(Throw.new, player, original, volume, size, part)
	if not ok then
		warn("[playThrow] could not start the throw:", throw)
		return nil
	end
	if throw then
		latest[player] = throw
		start(throw)
	end
	return throw
end

-- The newest placement of `player`'s that nothing has spoken for yet
local function freshPlacement(player: Player): BasePart?
	local now = workspace:GetServerTimeNow()
	local best, bestAt = nil, -math.huge
	for _, part in CollectionService:GetTagged(PLACED_TAG) do
		if not claimed[part] and part:IsA("BasePart") and part:GetAttribute("Owner") == player.UserId then
			local at = part:GetAttribute("PlacedAt")
			if type(at) == "number" and now - at < FRESH and at > bestAt then
				best, bestAt = part, at
			end
		end
	end
	return best
end

--------------------------------------------------------------------------------
-- What the rest of the game tells it

-- Whether `player` has no throw loading, waiting on the server, or still in
-- their hands
local function handsFree(player: Player): boolean
	if awaiting[player] then
		return false
	end
	local last = latest[player]
	if last and not (last.releasedAt or last.cancelledAt or last.abortedAt or last.poseDone) then
		return false
	end
	return true
end

local playThrow = {}

--[=[
	`model` is now settled over `player`'s head: welded there, the carry it
	throws. DefenceController's, once it has put it there.
]=]
function playThrow.track(player: Player, model: Model)
	overhead[player] = model
end

--[=[
	The local player has clicked to place what they carry in `volume` (its
	middle) of `size` -- where the server will stand its part if it agrees.
	The load starts now, to be thrown once it does (landing), or undone if it
	does not (refused). Later clicks on the same carry ride on the first.
]=]
function playThrow.windUp(player: Player, volume: CFrame, size: Vector3)
	-- The last one still in the hands: this one is not there to throw yet
	if not handsFree(player) then
		return
	end

	-- Still popping into the hands: there at once, to be thrown
	local refill = refilling[player]
	if refill then
		refill:finish()
		if refill.model.Parent then
			overhead[player] = refill.model
		end
	end

	local model = overhead[player]
	if not (model and model.Parent) then
		return
	end
	local throw = begin(player, model, volume, size, nil)
	if throw then
		awaiting[player] = throw
	end
end

-- The click the local player's throw was waiting on was refused
function playThrow.refused(player: Player)
	local throw = awaiting[player]
	if throw then
		awaiting[player] = nil
		throw:cancel(os.clock())
	end
end

--[=[
	`player`'s carry has just ended: `model` is the one over their head, about
	to go. A placement of theirs that has just appeared is where it was put, so
	a copy of it is thrown there; a throw already loading for it (the local
	player's click) goes on, and gives up if no placement follows.
]=]
function playThrow.carryEnded(player: Player, model: Model?)
	local settled = overhead[player]
	overhead[player] = nil

	local loading = awaiting[player]
	if loading then
		loading.carryEndedAt = loading.carryEndedAt or os.clock()
		return
	end

	if not (model and settled == model and model.Parent) then
		return
	end

	-- Seen before this: the placement waiting for it. Otherwise the newest of
	-- theirs, which a carry ending as it appears was put down.
	local waiting = pending[player]
	pending[player] = nil
	local part = if waiting and waiting.part.Parent then waiting.part else freshPlacement(player)
	if not part then
		if waiting then
			task.spawn(waiting.drop, nil)
		end
		return
	end
	claimed[part] = true

	local throw = begin(player, model, part.CFrame, part.Size, part)
	if not throw then
		if waiting then
			task.spawn(waiting.drop, nil)
		end
		return
	end
	byPart[part] = throw
	if waiting and waiting.part == part then
		throw:attach(part, waiting.model, waiting.drop)
	end
end

--[=[
	A placed defence has just been put down: `part` the server's, `model` its
	look, `drop` what drops it in (given how far above its spot to start, or
	nil for its own height). True when a throw is bringing it in -- the model is
	then the throw's to drop, and must be left off the map until it does; false
	when it should drop in by itself, now.
]=]
function playThrow.landing(part: BasePart, model: Model, drop: (height: number?) -> ()): boolean
	-- Its throw on the way, or already hanging at the top waiting for it
	local throw = byPart[part]
	if throw and throw.clone and not throw.poofAt and not throw.cancelledAt and not throw.abortedAt then
		throw:attach(part, model, drop)
		return true
	end
	if claimed[part] then
		return false
	end
	claimed[part] = true

	local owner = Players:GetPlayerByUserId(part:GetAttribute("Owner") or 0)
	if not owner then
		return false
	end

	-- The local player's click, loaded and waiting for this
	local loading = awaiting[owner]
	if loading and not loading.part then
		loading:attach(part, model, drop)
		return true
	end

	-- Here before the carry it came from has ended: held for that
	-- (carryEnded), and dropped in by itself if it does not come
	local settled = overhead[owner]
	if settled and settled.Parent then
		local entry = { part = part, model = model, drop = drop }
		if pending[owner] then
			task.spawn(pending[owner].drop, nil)
		end
		pending[owner] = entry
		model:SetAttribute(PLACING_ATTRIBUTE, true)
		task.delay(PENDING_WAIT, function()
			if pending[owner] == entry then
				pending[owner] = nil
				drop(nil)
			end
		end)
		return true
	end

	return false
end

--[=[
	Puts `model` over `player`'s head at `carried` (its pivot) by popping it
	into the hands, if they threw one a moment ago -- the next one, bought again
	straight after. Calls `onLanded` with where its pivot ends once it is there.
	False, having done nothing, when it should simply be put there.
]=]
function playThrow.refill(player: Player, model: Model, carried: CFrame, onLanded: (pivot: CFrame) -> ()): boolean
	-- Their last throw: still in the hands (it waits for that), or let go of
	-- within REFILL_WINDOW
	local last = latest[player]
	if not last or last.cancelledAt or last.abortedAt then
		return false
	end
	if os.clock() - (last.releasedAt or last.startedAt) > REFILL_WINDOW then
		return false
	end

	local ok, refill = pcall(Refill.new, player, model, carried, onLanded, last)
	if not ok then
		warn("[playThrow] could not pop it in:", refill)
		return false
	end
	if not refill then
		return false
	end
	if refilling[player] then
		refilling[player]:finish()
	end
	refilling[player] = refill
	table.insert(refills, refill)
	run()
	return true
end

--[=[
	Whether `player`'s hands are free for the next throw: none loading or
	waiting on the server, the last one let go of (or undone), and the next one
	-- bought again -- at least READY_REFILL of the way into popping into them.
	What a line of defences laid in one drag (placementPreview) waits on
	between throws, so they go down one after another, each from the hands.
]=]
function playThrow.ready(player: Player): boolean
	if not handsFree(player) then
		return false
	end
	local refill = refilling[player]
	if refill then
		return refill.startedAt ~= nil and os.clock() - refill.startedAt >= REFILL_TIME * READY_REFILL
	end
	return true
end

--[=[
	Whatever tells it these has work of its own to finish -- a carry to end, a
	placed model to drop in, a click to send -- so none of them may hand an
	error back: a failure here costs the animation, and nothing else. Landing
	and refill answer false, so the caller does what it always did, and ready
	true, so a line never stalls on it.
]=]
local function safely(name: string, fn, fallback: boolean?)
	return function(...)
		local ok, result = pcall(fn, ...)
		if not ok then
			warn(("[playThrow] %s: %s"):format(name, tostring(result)))
			return fallback
		end
		return result
	end
end

playThrow.track = safely("track", playThrow.track)
playThrow.windUp = safely("windUp", playThrow.windUp)
playThrow.refused = safely("refused", playThrow.refused)
playThrow.carryEnded = safely("carryEnded", playThrow.carryEnded)
playThrow.landing = safely("landing", playThrow.landing, false)
playThrow.refill = safely("refill", playThrow.refill, false)
playThrow.ready = safely("ready", playThrow.ready, true)

Players.PlayerRemoving:Connect(function(player)
	overhead[player] = nil
	awaiting[player] = nil
	posing[player] = nil
	pending[player] = nil
	latest[player] = nil
	refilling[player] = nil
end)

return playThrow
