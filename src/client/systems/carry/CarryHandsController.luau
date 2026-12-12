--!nonstrict

--[=[
	The carrier's arms, from their own eyes: raised straight up, one at each
	side of the screen, for as long as they carry something overhead in first
	person -- a defence, a totem, a barrel. Just enough to show the hands are
	full.

	Slid up into sight as the carry starts and down out of it as it ends,
	bobbing a little with each step. Never alongside another pair: only once
	the real arms are all the way up (CarryPoseController), overhead and out
	of sight -- swinging up or down they pass through the view, and while
	anything else has them (catching it, throwing it, selling it) they are
	not up at all -- and never while another view draws arms of its own. The
	real arms are out of sight on this screen while these are up: looking
	all the way down, their shoulders come into the corners of the view.

	Drawn the way the game's other views are: at VIEW_SCALE the size,
	VIEW_SCALE as far, which looks the same from the eye but keeps them clear
	of walls in front.
]=]

local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")

local CarryPoseController = shared("CarryPoseController")
local Observers = shared("Observers")
local isThirdPerson = shared("isThirdPerson")

local LocalPlayer = Players.LocalPlayer

-- Where the right arm is, in shares of the screen from its middle (1 is the
-- edge): its hand -- the top end -- at HAND, the arm running down from there
-- off the side of the screen through FROM. The left is the right mirrored.
-- ARM_WIDTH is how thick it is, as a share of the screen's half-width.
local HAND = Vector2.new(0.84, 0.8)
local FROM = Vector2.new(1, -0.15)
local ARM_WIDTH = 0.17

-- Looking up, the arms keep pointing at the sky rather than at the top of the
-- screen -- turned back by however far up the eyes look, up to LOOK_UP_MAX --
-- and the hands come in toward what they hold, to LOOK_UP_HAND by then
local LOOK_UP_MAX = math.rad(80)
local LOOK_UP_HAND = Vector2.new(0.62, 0.62)

-- Looking down, the hands rise, the arms going up out of the top of the
-- screen with them: LOOK_DOWN_RISE (a share of the half-height) higher by
-- LOOK_DOWN_MAX
local LOOK_DOWN_MAX = math.rad(70)
local LOOK_DOWN_RISE = 0.6

-- How far in front of the eye they look to be, in studs
local DEPTH = 1.6
local VIEW_SCALE = 0.5

-- Up into sight over SHOW_TIME, overshooting a little, and down out of it over
-- HIDE_TIME, from SLIDE (shares of the half-height) below
local SHOW_TIME = 0.2
local HIDE_TIME = 0.1
local SLIDE = 2

-- How far along their swing the real arms are (1 overhead) before these show
local RAISED = 0.98

-- Walking: a step every STEP studs, the two arms bobbing BOB (a share of the
-- half-height) against each other, all of it from BOB_SPEED
local STEP = 4.5
local BOB = 0.025
local BOB_SPEED = 16

-- After FpsCamera has put the camera at the head (1000)
local BIND_NAME = "CarryHands"
local BIND_PRIORITY = 1001
local FOLDER_NAME = "CarryHands"

local CarryHandsController = {}

local rig: Model? = nil
local arms: { [number]: BasePart } = {}
local builtFor: Model? = nil

-- How far up into sight they are, 0 to 1, and whether on the way up
local shown = 0
local rising = false

-- How far through a stride the feet are, and how much of the bob shows
local stride = 0
local bobbing = 0

local lastAt = 0
local bound = false

-- The character whose real arms this has out of sight right now, if any
local hidingRealArms: Model? = nil
local ARM_NAMES = { "Right Arm", "Left Arm" }

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- Overshoots a little and settles
local function easeOutBack(x: number): number
	x = math.clamp(x, 0, 1)
	local u = x - 1
	return 1 + 2.70158 * u * u * u + 1.70158 * u * u
end

--[=[
	A pair of arms dressed as `character`'s own: their skin, and the Shirt they
	wear -- clothing only draws on parts named Left Arm and Right Arm in a model
	with a Humanoid, so that is what this is, the way the game's other views
	dress theirs. Keyed by side, 1 right and -1 left.
]=]
local function build(character: Model)
	if rig then
		rig:Destroy()
	end

	local model = Instance.new("Model")
	model.Name = "CarryHands"

	local humanoid = Instance.new("Humanoid")
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.Parent = model

	local shirt = character:FindFirstChildOfClass("Shirt")
	if shirt then
		shirt:Clone().Parent = model
	end

	arms = {}
	for _, entry in { { 1, "Right Arm" }, { -1, "Left Arm" } } do
		local side, name = entry[1], entry[2]
		local limb = character:FindFirstChild(name)
		local arm = Instance.new("Part")
		arm.Name = name
		arm.Anchored = true
		arm.CanCollide = false
		arm.CanQuery = false
		arm.CanTouch = false
		arm.CastShadow = false
		arm.Massless = true
		arm.Material = Enum.Material.SmoothPlastic
		arm.TopSurface = Enum.SurfaceType.Smooth
		arm.BottomSurface = Enum.SurfaceType.Smooth
		arm.Color = if limb and limb:IsA("BasePart") then limb.Color else Color3.fromRGB(255, 204, 153)
		arm.Transparency = 1
		arm.Parent = model
		arms[side] = arm
	end

	local folder = workspace:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = workspace
	end
	model.Parent = folder
	rig = model
	builtFor = character
end

local function teardown()
	if rig then
		rig:Destroy()
		rig = nil
	end
	arms = {}
	builtFor = nil
end

--[=[
	Lays an arm with its hand at `hand` and running down `along` from there,
	both from the eye `eye` and as they look to be: the hand is the arm's
	bottom end on the rig, so the arm is laid upside down, its back to the eye.
]=]
local function place(arm: BasePart, eye: CFrame, hand: Vector3, along: Vector3, width: number)
	local length = along.Magnitude
	if length < 1e-3 then
		return
	end
	local down = along / length
	local back = Vector3.zAxis - down * down.Z
	if back.Magnitude < 1e-3 then
		back = Vector3.xAxis - down * down.X
	end
	back = back.Unit
	local right = down:Cross(back)

	-- Running on past the end of `along`, off the screen
	local reach = length + width * 2
	local size = Vector3.new(width, reach, width) * VIEW_SCALE
	if arm.Size ~= size then
		arm.Size = size
	end
	arm.CFrame = eye * CFrame.fromMatrix((hand + down * (reach * 0.5)) * VIEW_SCALE, right, down, back)
	if arm.Transparency ~= 0 then
		arm.Transparency = 0
	end
end

-- Whether the arms belong on the screen now
local function wanted(character: Model?, camera: Camera?): boolean
	if not (character and camera) or not LocalPlayer:GetAttribute("Carry") then
		return false
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false
	end
	if camera.CameraType == Enum.CameraType.Scriptable or isThirdPerson() then
		return false
	end
	-- The real arms all the way up, overhead and out of sight: not on their
	-- way up or down, which passes through the view, nor taken by anything
	return CarryPoseController:GetLevel(character) >= RAISED
end

-- Whether another view is drawing arms of its own -- a throw's, sweeping over
-- the screen after the defence, or a sale's: each hides the real ones for as
-- long as it does. Not when it is this that hides them; anything that draws
-- arms takes the real ones first (Suspend), which has these put away.
local function othersShowing(character: Model?): boolean
	if not character or hidingRealArms == character then
		return false
	end
	local arm = character:FindFirstChild("Right Arm")
	return arm ~= nil and arm:IsA("BasePart") and arm.LocalTransparencyModifier > 0.5
end

-- The real arms out of sight on this screen (`hide`), or back the moment
-- these are not wanted
local function hideRealArms(character: Model?, hide: boolean)
	if hide and character then
		for _, name in ARM_NAMES do
			local arm = character:FindFirstChild(name)
			if arm and arm:IsA("BasePart") and arm.LocalTransparencyModifier ~= 1 then
				arm.LocalTransparencyModifier = 1
			end
		end
		hidingRealArms = character
	elseif hidingRealArms then
		local hidden = hidingRealArms
		hidingRealArms = nil
		for _, name in ARM_NAMES do
			local arm = hidden:FindFirstChild(name)
			if arm and arm:IsA("BasePart") then
				arm.LocalTransparencyModifier = 0
			end
		end
	end
end

local function render()
	local now = os.clock()
	local dt = math.min(now - lastAt, 1 / 15)
	lastAt = now

	local camera = workspace.CurrentCamera
	local character = LocalPlayer.Character

	local others = othersShowing(character)
	local want = not others and wanted(character, camera)
	if others then
		-- Another pair on the screen: gone at once, never both
		rising = false
		shown = 0
	elseif want then
		if shown < 1 and not rising then
			rising = true
		end
		shown = math.min(shown + dt / SHOW_TIME, 1)
	else
		rising = false
		-- Zoomed out: gone at once, nothing to slide out of sight
		shown = if camera and isThirdPerson() then 0 else math.max(shown - dt / HIDE_TIME, 0)
	end
	hideRealArms(character, want)

	if shown <= 0 then
		for _, arm in arms do
			if arm.Transparency ~= 1 then
				arm.Transparency = 1
			end
		end
		-- Nothing carried any more: all of it goes until the next carry
		if not LocalPlayer:GetAttribute("Carry") then
			teardown()
			if bound then
				bound = false
				RunService:UnbindFromRenderStep(BIND_NAME)
			end
		end
		return
	end

	if not (camera and character) then
		return
	end
	if builtFor ~= character or not rig or not rig.Parent then
		build(character)
	end

	-- A step each STEP studs walked, the arms bobbing against each other
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local speed = 0
	if root and root:IsA("BasePart") and humanoid and humanoid.FloorMaterial ~= Enum.Material.Air then
		local velocity = root.AssemblyLinearVelocity
		speed = Vector2.new(velocity.X, velocity.Z).Magnitude
	end
	stride = (stride + speed * dt * math.pi / STEP) % (2 * math.pi)
	bobbing += (math.min(speed / BOB_SPEED, 1) - bobbing) * (1 - math.exp(-8 * dt))

	local halfHeight = DEPTH * math.tan(math.rad(camera.FieldOfView) * 0.5)
	local viewport = camera.ViewportSize
	local halfWidth = halfHeight * (if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9)
	local up = if rising then easeOutBack(shown) else smoothstep(shown)
	local lowered = (1 - up) * SLIDE * halfHeight
	local eye = camera.CFrame

	-- Looking up: the arms turned back by as much, so they go on pointing at
	-- the sky, reaching up into the view from its sides, and the hands in
	-- toward what they hold
	local pitch = eye:ToOrientation()
	local tilt = math.clamp(pitch, 0, LOOK_UP_MAX)
	local turnedBack = CFrame.Angles(-tilt, 0, 0)
	local handAt = HAND:Lerp(LOOK_UP_HAND, smoothstep(tilt / LOOK_UP_MAX))

	-- Looking down: the hands rise
	local risen = LOOK_DOWN_RISE * smoothstep(-pitch / LOOK_DOWN_MAX) * halfHeight

	for side, arm in arms do
		local y = BOB * halfHeight * math.sin(stride) * side * bobbing - lowered + risen
		local hand = Vector3.new(side * handAt.X * halfWidth, handAt.Y * halfHeight + y, -DEPTH)
		local along = Vector3.new(side * (FROM.X - HAND.X) * halfWidth, (FROM.Y - HAND.Y) * halfHeight, 0)
		place(arm, eye, hand, turnedBack:VectorToWorldSpace(along), ARM_WIDTH * halfWidth)
	end
end

function CarryHandsController:onInit() end

function CarryHandsController:onStart()
	-- Only running while something is carried, and until the arms are down
	Observers.observeAttribute(LocalPlayer, "Carry", function()
		if not bound then
			bound = true
			lastAt = os.clock()
			RunService:BindToRenderStep(BIND_NAME, BIND_PRIORITY, Profiler.wrap("Carry.Hands", render))
		end
		return function() end
	end)
end

return CarryHandsController
