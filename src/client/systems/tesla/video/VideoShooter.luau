--!nonstrict

--[=[
	The one holding the Tesla gun in the lobby's Tesla video (TeslaVideo),
	seen through its own eyes: the video is filmed in first person.

	Two halves, as a player holding the gun has:
	  its body     a copy of the local player's character, made the way the
	               shops' podium copy is (HudController), holding a copy of the
	               Tesla gun the way a character holds a tool, playing the gun's
	               own animations. What the zombies walk at, and what the stage
	               shows anyone looking at it in the world -- never the video
	               (FEED_HIDDEN), which is filmed from inside its head.
	  its eyes     where the video is filmed from (eye): its head, turned and
	               tilted onto whatever it is shooting at. In front of them the
	               gun's first-person model (Assets.Blaster.ViewModels, as the
	               blaster shows it: ViewModelController) where the blaster puts
	               it (VIEW_MODEL_OFFSET), with its Equip, Idle and Shoot -- the
	               arms and gun the video shows. Kept out of sight in the world
	               itself (LocalTransparencyModifier), where it would float at
	               the body's head.

	Only shown: every script in the copies is off, nothing in it collides, and
	no raycast finds it.
]=]

local Players = shared("Players")
local ReplicatedStorage = shared("ReplicatedStorage")
local displayOnly = shared("displayOnly")
local Constants = shared("Constants")

local LocalPlayer = Players.LocalPlayer

-- The gun it holds: the Tool of this name in Assets -- where the lobby keeps
-- it, Assets.Guns.Premium, or anywhere else in Assets. A Tool: Assets also
-- holds the gun's first-person view model by the same name (Blaster.ViewModels)
local GUN_NAME = "TeslaGun"
local GUN_PATH = { "Guns", "Premium", GUN_NAME }

-- Set on the body, so the video leaves it out (TeslaVideoFeed)
local FEED_HIDDEN = "TeslaFeedHidden"

-- Where Roblox grips a tool on R6 (HudController's R6_GRIP): the end of the
-- arm, turned so the tool's Grip faces along the arm's front
local R6_GRIP = CFrame.new(0, -1, 0) * CFrame.Angles(-math.pi / 2, 0, 0)

-- How long, in seconds, it takes to turn and tilt onto what it shoots: eased
-- in and out (a critically damped spring), so the view drifts round rather
-- than snapping -- calm, as a video wants it
local AIM_TIME = 0.45
-- Tilted down this much, in degrees, before it has anything to look at: down
-- the floor at where the horde comes from
local REST_PITCH = -6
-- No further up or down than this, in degrees
local MAX_PITCH = 40

-- Where the bolt leaves the gun, as TeslaGunController finds it: an
-- attachment on the gun's Body part -- the one named like the tower's muzzle
-- if there is one, otherwise whichever it has -- failing that its
-- MuzzleAttachment
local MUZZLE_NAME = "Shooting"

-- The gun going off (the gameplay place's TeslaGunShoot sound)
local SHOOT_SOUND = { id = "rbxassetid://115191679499170", volume = 0.34, rollOff = { 8, 150 } }

local function muzzleOf(model: Instance): Attachment?
	local body = model:FindFirstChild("Body", true)
	if body then
		local named = body:FindFirstChild(MUZZLE_NAME, true)
		if named and named:IsA("Attachment") then
			return named
		end
		local any = body:FindFirstChildWhichIsA("Attachment", true)
		if any then
			return any
		end
	end
	local muzzle = model:FindFirstChild("MuzzleAttachment", true)
	return if muzzle and muzzle:IsA("Attachment") then muzzle else nil
end

local function rightHandOf(model: Model): BasePart?
	local hand = model:FindFirstChild("RightHand") or model:FindFirstChild("Right Arm")
	return if hand and hand:IsA("BasePart") then hand else nil
end

-- The Tesla gun's Tool in Assets, or nil
local function gunTemplate(): Tool?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	if not assets then
		return nil
	end

	local node = assets
	for _, name in GUN_PATH do
		node = node and node:FindFirstChild(name)
	end
	if node and node:IsA("Tool") then
		return node
	end

	for _, descendant in assets:GetDescendants() do
		if descendant.Name == GUN_NAME and descendant:IsA("Tool") then
			return descendant
		end
	end
	return nil
end

-- The first-person model the blaster shows for `gun` (its viewModel
-- attribute), or nil
local function viewModelTemplate(gun: Tool?): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local blaster = assets and assets:FindFirstChild("Blaster")
	local viewModels = blaster and blaster:FindFirstChild("ViewModels")
	local name = gun and gun:GetAttribute(Constants.VIEW_MODEL_ATTRIBUTE) or GUN_NAME
	local template = viewModels and viewModels:FindFirstChild(name)
	return if template and template:IsA("Model") then template else nil
end

-- Yaw (as CFrame.Angles(0, yaw, 0) takes it) that looks along `direction`
local function yawOf(direction: Vector3): number
	return math.atan2(-direction.X, -direction.Z)
end

--[=[
	One step of `value` (moving at `velocity`) settling onto `target` over
	about `time` seconds without overshooting: a critically damped spring.
	Returns the new value and velocity.
]=]
local function settle(value: number, velocity: number, target: number, time: number, dt: number): (number, number)
	local omega = 2 / time
	local x = omega * dt
	local decay = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x)
	local change = value - target
	local push = (velocity + omega * change) * dt
	return target + (change + push) * decay, (velocity - omega * push) * decay
end

-- The angle `to` as near to `from` as it goes, the short way round
local function nearestTurn(from: number, to: number): number
	return from + (to - from + math.pi) % (math.pi * 2) - math.pi
end

local function animatorOf(holder: Instance?): Animator?
	return holder and (holder:FindFirstChildOfClass("Animator") or Instance.new("Animator", holder))
end

local VideoShooter = {}
VideoShooter.__index = VideoShooter

-- The Tesla gun's Tool it holds, for its numbers (TeslaVideo)
VideoShooter.gunTemplate = gunTemplate

-- What it shows and plays, to fetch ahead of time (TeslaVideo.preload): the
-- gun, its first-person model, the gun's sound
function VideoShooter.assets(): { Instance }
	local assets = {}
	local gun = gunTemplate()
	if gun then
		table.insert(assets, gun)
	end
	local viewModel = viewModelTemplate(gun)
	if viewModel then
		table.insert(assets, viewModel)
	end
	local sound = Instance.new("Sound")
	sound.SoundId = SHOOT_SOUND.id
	table.insert(assets, sound)
	return assets
end

--[=[
	The shooter, its feet on `cframe`'s position and facing along its
	LookVector, in `parent`. Nil while there is no character to copy -- none
	yet, or not dressed yet (a copy made before Roblox has dressed it is the
	bare grey body) -- to be tried again later.
]=]
function VideoShooter.new(parent: Instance, cframe: CFrame)
	local character = LocalPlayer.Character
	if not (character and character.Parent and LocalPlayer:HasAppearanceLoaded()) then
		return nil
	end

	local archivable = character.Archivable
	character.Archivable = true
	local model = character:Clone()
	character.Archivable = archivable
	if not model then
		return nil
	end
	model:SetAttribute(FEED_HIDDEN, true)

	-- The avatar's own idle, from its Animate script, kept before the script
	-- goes: played under the gun's hold, as the shops' podium copy idles
	local animate = model:FindFirstChild("Animate")
	local idleValue = animate and animate:FindFirstChild("idle")
	local idle = idleValue and idleValue:FindFirstChildOfClass("Animation")
	local baseIdle = idle and idle:Clone()

	-- Whatever the player has in hand stays with the player: this one holds
	-- the Tesla gun
	for _, child in model:GetChildren() do
		if child:IsA("Tool") then
			child:Destroy()
		end
	end

	-- Shown, never played: no script runs in it, and the Humanoid stands still
	-- and never dies (a dead one breaks its joints)
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BaseScript") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		humanoid.EvaluateStateMachine = false
		humanoid.BreakJointsOnDeath = false
		humanoid.RequiresNeck = false
	end
	local root = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
	if root then
		root.Anchored = true
	end

	local yaw = yawOf(cframe.LookVector)
	local self = setmetatable({
		model = model,
		root = root,
		head = model:FindFirstChild("Head"),
		-- Height of the pivot above the feet, so the feet go on the floor
		aboveFeet = 0,
		at = cframe.Position,
		yaw = yaw,
		yawTarget = yaw,
		yawVelocity = 0,
		pitch = math.rad(REST_PITCH),
		pitchTarget = math.rad(REST_PITCH),
		pitchVelocity = 0,
		-- How high its eyes are over its feet: where its head is standing
		-- still, measured once, so the view does not bob with every animation
		-- the body plays
		eyeHeight = 4.5,
		muzzle = nil,
		tracks = {},
		viewModel = nil,
		viewMuzzle = nil,
		viewTracks = {},
	}, VideoShooter)

	local pivot = model:GetPivot()
	local box, size = model:GetBoundingBox()
	self.aboveFeet = pivot.Position.Y - (box.Position.Y - size.Y / 2)
	self:_place()
	if self.head then
		self.eyeHeight = self.head.Position.Y - self.at.Y
	end
	model.Parent = parent

	local animator = humanoid and animatorOf(humanoid)
	if baseIdle and animator then
		local track = animator:LoadAnimation(baseIdle)
		track.Looped = true
		track.Priority = Enum.AnimationPriority.Core
		track:Play(0)
		self.tracks.BaseIdle = track
	end

	local gun = gunTemplate()
	self:_holdGun(gun, animator)
	self:_raiseViewModel(gun, parent)
	return self
end

-- The gun in its hand, as Roblox holds a tool once it is equipped, and the
-- gun's animations loaded onto `animator`
function VideoShooter:_holdGun(template: Tool?, animator: Animator?)
	if not template then
		warn(("[TeslaVideo] no %s Tool in ReplicatedStorage.Assets for the video's shooter to hold"):format(GUN_NAME))
		return
	end

	local gun = displayOnly(template:Clone())
	local handle = gun:FindFirstChild("Handle")
	local hand = rightHandOf(self.model)
	if not (handle and hand) then
		gun:Destroy()
		return
	end
	for _, part in gun:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
		end
	end
	gun.Parent = self.model

	-- The grip of whatever the player was holding when copied, left behind
	local oldGrip = hand:FindFirstChild("RightGrip")
	if oldGrip then
		oldGrip:Destroy()
	end

	local gripAttachment = hand:FindFirstChild("RightGripAttachment")
	local onR15 = hand.Name == "RightHand" and gripAttachment and gripAttachment:IsA("Attachment")
	local motor = Instance.new("Motor6D")
	motor.Name = "RightGrip"
	motor.Part0 = hand
	motor.Part1 = handle
	motor.C0 = if onR15 then gripAttachment.CFrame else R6_GRIP
	motor.C1 = gun.Grip
	motor.Parent = hand

	self.gun = gun
	self.muzzle = muzzleOf(gun)

	-- Its own animations, as the blaster plays them on whoever holds it
	-- (CharacterAnimationController): Idle the whole time, Shoot on each strike
	local animations = gun:FindFirstChild("Animations")
	if animations and animator then
		for _, animation in animations:GetChildren() do
			if animation:IsA("Animation") then
				self.tracks[animation.Name] = animator:LoadAnimation(animation)
			end
		end
	end
	local idle = self.tracks.Idle
	if idle then
		idle.Looped = true
		idle:Play(0)
	end
end

-- The gun's first-person model in front of its eyes, in `parent` (it has to
-- be in the world for its animations), drawn up with its Equip and then its
-- Idle -- out of sight in the world itself
function VideoShooter:_raiseViewModel(gun: Tool?, parent: Instance)
	local template = viewModelTemplate(gun)
	if not template then
		warn("[TeslaVideo] no first-person model in ReplicatedStorage.Assets.Blaster.ViewModels for the Tesla gun")
		return
	end

	local viewModel = template:Clone()
	for _, descendant in viewModel:GetDescendants() do
		if descendant:IsA("BaseScript") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.LocalTransparencyModifier = 1
		elseif descendant:IsA("Decal") then
			descendant.LocalTransparencyModifier = 1
		end
	end
	-- Its root held where it is put every frame, as the zombies' are: loose, it
	-- would fall between one frame's placing and the next. Only the root: the
	-- arms hang off it on the joints its animations move.
	local root = viewModel.PrimaryPart or viewModel:FindFirstChildWhichIsA("BasePart")
	if root then
		root.Anchored = true
	end
	viewModel:PivotTo(self:eye() * Constants.VIEW_MODEL_OFFSET)
	viewModel.Parent = parent
	self.viewModel = viewModel

	local muzzle = viewModel:FindFirstChild("MuzzleAttachment", true)
	self.viewMuzzle = if muzzle and muzzle:IsA("Attachment") then muzzle else nil

	local controller = viewModel:FindFirstChildOfClass("AnimationController")
	local animator = animatorOf(controller)
	local animations = viewModel:FindFirstChild("Animations")
	if animations and animator then
		for _, animation in animations:GetChildren() do
			if animation:IsA("Animation") then
				self.viewTracks[animation.Name] = animator:LoadAnimation(animation)
			end
		end
	end
	local idle = self.viewTracks.Idle
	if idle then
		idle.Looped = true
		idle:Play(0)
	end
	local equip = self.viewTracks.Equip
	if equip then
		equip:Play(0)
	end
end

function VideoShooter:_place()
	if self.root then
		self.model:PivotTo(CFrame.new(self.at + Vector3.new(0, self.aboveFeet, 0)) * CFrame.Angles(0, self.yaw, 0))
	end
end

--[=[
	Back to the start for a new take, standing at `cframe` facing along its
	LookVector, looking down the floor, and drawing the gun again -- the same
	shooter, not a new copy of the avatar.
]=]
function VideoShooter:reset(cframe: CFrame)
	local yaw = yawOf(cframe.LookVector)
	self.at = cframe.Position
	self.yaw, self.yawTarget, self.yawVelocity = yaw, yaw, 0
	self.pitch, self.pitchTarget, self.pitchVelocity = math.rad(REST_PITCH), math.rad(REST_PITCH), 0
	self:_place()

	for _, tracks in { self.tracks, self.viewTracks } do
		local shoot = tracks.Shoot
		if shoot then
			shoot:Stop(0)
		end
	end
	local equip = self.viewTracks.Equip
	if equip then
		equip:Play(0)
	end
	if self.viewModel and self.viewModel.Parent then
		self.viewModel:PivotTo(self:eye() * Constants.VIEW_MODEL_OFFSET)
	end
end

-- The part a zombie goes for: its root
function VideoShooter:target(): BasePart?
	return self.root
end

--[=[
	Where its eyes are and which way they look, right now: the video's camera.
	At its head's height, turned the way the body faces and tilted onto what
	it shoots at.
]=]
function VideoShooter:eye(): CFrame
	local at = self.at + Vector3.new(0, self.eyeHeight, 0)
	return CFrame.new(at) * CFrame.Angles(0, self.yaw, 0) * CFrame.Angles(self.pitch, 0, 0)
end

-- How far off where it is looking `position` is, in degrees
function VideoShooter:aimError(position: Vector3): number
	local eye = self:eye()
	local offset = position - eye.Position
	if offset.Magnitude < 1e-3 then
		return 0
	end
	return math.deg(math.acos(math.clamp(eye.LookVector:Dot(offset.Unit), -1, 1)))
end

-- Where its bolts leave the gun, right now: the first-person model's muzzle,
-- as a player holding it in first person sees them leave; failing that the
-- held gun's, or its hand
function VideoShooter:muzzlePosition(): Vector3?
	if not self.model.Parent then
		return nil
	end
	if self.viewMuzzle and self.viewMuzzle.Parent then
		return self.viewMuzzle.WorldPosition
	end
	if self.muzzle and self.muzzle.Parent then
		return self.muzzle.WorldPosition
	end
	local hand = rightHandOf(self.model)
	return hand and hand.Position
end

-- Turns and tilts to look at `position`, over the next frames
function VideoShooter:faceToward(position: Vector3)
	local eye = self:eye().Position
	local offset = position - eye
	local flat = Vector3.new(offset.X, 0, offset.Z)
	if flat.Magnitude > 1e-3 then
		self.yawTarget = yawOf(flat)
		local limit = math.rad(MAX_PITCH)
		self.pitchTarget = math.clamp(math.atan2(offset.Y, flat.Magnitude), -limit, limit)
	end
end

-- One frame: turned and tilted on toward what it looks at, easing in and out,
-- the body and the first-person model with it
function VideoShooter:step(dt: number)
	if dt <= 0 then
		return
	end
	self.yaw, self.yawVelocity =
		settle(self.yaw, self.yawVelocity, nearestTurn(self.yaw, self.yawTarget), AIM_TIME, dt)
	self.pitch, self.pitchVelocity = settle(self.pitch, self.pitchVelocity, self.pitchTarget, AIM_TIME, dt)
	self:_place()

	if self.viewModel and self.viewModel.Parent then
		self.viewModel:PivotTo(self:eye() * Constants.VIEW_MODEL_OFFSET)
	end
end

-- The trigger pulled: its Shoot, first person and third, the muzzle flash, the
-- gun's sound
function VideoShooter:shoot()
	for _, tracks in { self.tracks, self.viewTracks } do
		local shoot = tracks.Shoot
		if shoot then
			shoot:Play(0)
		end
	end

	local muzzle = self.viewMuzzle or self.muzzle
	if muzzle then
		for _, emitter in muzzle:GetChildren() do
			if emitter:IsA("ParticleEmitter") then
				emitter:Emit(1)
			end
		end

		local sound = Instance.new("Sound")
		sound.SoundId = SHOOT_SOUND.id
		sound.Volume = SHOOT_SOUND.volume
		sound.RollOffMinDistance = SHOOT_SOUND.rollOff[1]
		sound.RollOffMaxDistance = SHOOT_SOUND.rollOff[2]
		sound.Parent = muzzle
		sound.Ended:Once(function()
			sound:Destroy()
		end)
		sound:Play()
	end
end

function VideoShooter:Destroy()
	for _, tracks in { self.tracks, self.viewTracks } do
		for _, track in tracks do
			track:Stop(0)
		end
		table.clear(tracks)
	end
	if self.viewModel then
		self.viewModel:Destroy()
	end
	self.model:Destroy()
end

return VideoShooter
