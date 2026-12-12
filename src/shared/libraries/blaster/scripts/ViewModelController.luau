--!nocheck
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Constants = shared("Constants")
local disconnectAndClear = shared("disconnectAndClear")
local lerp = shared("lerp")
local bindSoundsToAnimationEvents = shared("bindSoundsToAnimationEvents")
local Profiler = shared("Profiler")
local isThirdPerson = shared("isThirdPerson")
local gunSkin = shared("gunSkin")
local FOVController = shared("FOVController")
-- The gun in first person on the world's clock: slowed in slow motion
local worldClock = shared("worldClock")
local muzzleFlash = shared("muzzleFlash")

local camera = Workspace.CurrentCamera
local viewModels = ReplicatedStorage.Assets.Blaster.ViewModels
local audioTarget = SoundService.Audio.Busses.World.AudioCompressor

local ViewModelController = {}
ViewModelController.__index = ViewModelController

-- The eight corners of a box of size 2, to scale by a part's half size
local CORNERS = {}
for _, x in { -1, 1 } do
	for _, y in { -1, 1 } do
		for _, z in { -1, 1 } do
			table.insert(CORNERS, Vector3.new(x, y, z))
		end
	end
end

-- The parts of the view model that are the gun -- what is aimed along -- and
-- not the arms holding it: the model the muzzle is in, or, the gun being
-- built straight into the view model, every mesh in it
local function gunPartsOf(viewModel: Model, muzzle: Attachment): { BasePart }
	local gun = muzzle:FindFirstAncestorWhichIsA("Model")
	local parts = {}
	if gun and gun ~= viewModel then
		for _, part in gun:GetDescendants() do
			if part:IsA("BasePart") then
				table.insert(parts, part)
			end
		end
	else
		for _, part in viewModel:GetDescendants() do
			if part:IsA("MeshPart") then
				table.insert(parts, part)
			end
		end
	end
	return parts
end

function ViewModelController.new(blaster: Tool)
	-- Despite the blaster streaming mode being set to Atomic, objects outside of workspace are not streamed.
	-- This means we need to WaitForChild, since the blaster will be parented to the player's Backpack initially.
	-- Waited for here, outside the debug profiler's measure (_new): a wait
	-- inside one loses the MicroProfiler label it opened, and closing it
	-- warns ("debug.profileEnd() - No active profile annotation"; Profiler)
	local handle = blaster:WaitForChild("Handle")
	local sounds = blaster:WaitForChild("Sounds")
	return ViewModelController._new(blaster, handle, sounds)
end

-- The view model for `blaster`, its Handle and Sounds in (new): straight
-- through, with nothing to wait on
function ViewModelController._new(blaster: Tool, handle: BasePart, sounds: Instance)
	local viewModelName = blaster:GetAttribute(Constants.VIEW_MODEL_ATTRIBUTE)
	local viewModelTemplate = viewModels[viewModelName]

	local viewModel = viewModelTemplate:Clone()

	-- Never in the way of its own shots (castRays skips RAY_EXCLUDE_TAG).
	-- Aimed down the sights it sits right under the middle of the view, which
	-- every shot is cast through from the eye, and a shot's ray is thick enough
	-- (rayRadius, 0.4 studs) to catch the top of it: every aimed shot stopped
	-- on the gun a stud away, as if shooting blanks
	CollectionService:AddTag(viewModel, Constants.RAY_EXCLUDE_TAG)

	-- The skin the server put on the gun, on its first-person model too:
	-- the server's say, carried on the gun (SkinTexture, SkinBase -- gunSkin),
	-- never this client's -- and again whenever the server changes it
	local function dressViewModel()
		gunSkin.apply(viewModel, blaster:GetAttribute("SkinTexture"), blaster:GetAttribute("SkinBase"))
	end
	dressViewModel()
	local skinConnection = blaster:GetAttributeChangedSignal("SkinTexture"):Connect(dressViewModel)

	local muzzle = viewModel:FindFirstChild("MuzzleAttachment", true)
	assert(muzzle, `{viewModel} is missing MuzzleAttachment!`)

	-- Its sight, if marked: an Attachment named ADS_MARK in its Body part,
	-- what aiming down the sights lines up with the middle of the view
	local sightMark = nil
	for _, descendant in viewModel:GetDescendants() do
		if
			descendant.Name == Constants.ADS_MARK
			and descendant:IsA("Attachment")
			and descendant.Parent
			and descendant.Parent.Name == "Body"
		then
			sightMark = descendant
			break
		end
	end

	local animator = viewModel.AnimationController.Animator
	local animationsFolder = viewModel.Animations

	-- The viewModel needs to be parented to the DataModel in order to load animations, otherwise it will throw an error
	viewModel.Parent = ReplicatedStorage

	local animations = {}
	for _, animation in animationsFolder:GetChildren() do
		local animationTrack = animator:LoadAnimation(animation)
		if Constants.ONE_SHOT_ANIMATIONS[animation.Name] then
			animationTrack.Looped = false
		end
		animations[animation.Name] = animationTrack

		-- Sounds will all be driven by animation events
		bindSoundsToAnimationEvents(animationTrack, sounds, audioTarget)
	end

	local self = {
		enabled = false,
		blaster = blaster,
		handle = handle,
		model = viewModel,
		-- Which view the model is set up for; nil while it is put away
		thirdPerson = nil :: boolean?,
		-- Each part of the model hidden for third person, and the Transparency it
		-- had, to give back
		hidden = {} :: { [Instance]: number },
		-- Each effect of the model switched off for third person (isEffect), and
		-- whether it was on, to give back
		hiddenEffects = {} :: { [Instance]: boolean },
		-- Each effect of the gun in the character's hands switched off in first
		-- person (showToolEffects), and whether it was on, to give back
		toolEffects = {} :: { [Instance]: boolean },
		muzzle = muzzle,
		animator = animator,
		animations = animations,
		toolInstances = {},
		connections = {},
		-- Kept apart from `connections`, which are cleared each time it is put away
		skinConnection = skinConnection,
		stride = 0,
		bobbing = 0,
		-- Aiming down the sights: whether to (setAiming), how far into it the
		-- gun is (0 at the hip, 1 aimed), and the top of the gun in the model's
		-- own space, smoothed (measureSight)
		aimTarget = false,
		aim = 0,
		aimed = false,
		sight = nil :: Vector3?,
		-- The marked sight (ADS_MARK), or nil to measure the gun's top
		sightMark = sightMark :: Attachment?,
		gunParts = gunPartsOf(viewModel, muzzle),
		-- Told whenever the gun comes up to the eye or goes back down: (aimed)
		onAimed = nil :: ((boolean) -> ())?,
		-- The zoom while aiming, and the mouse speed it was before
		zoom = nil,
		baseSensitivity = nil :: number?,
	}
	setmetatable(self, ViewModelController)

	return self
end

-- Whatever of the model draws, by its Transparency (a Decal or a Texture, as
-- well as a part)
local function isVisual(instance: Instance): boolean
	return instance:IsA("BasePart") or instance:IsA("Decal")
end

--[=[
	Whatever of the model draws by being on rather than by its Transparency:
	a particle emitter, a beam or trail, a light, fire, smoke or sparkles --
	hidden by switching it off. Hidden in third person, the model still
	stands in front of the camera, so an effect left on there crackles and
	glows at the same spot of the screen whatever the camera does (the user,
	12-07: the Tesla gun's "vfx miss spot on the right of the player, that is
	based on the camera position/zoom" -- its first-person model's coil
	sparks and lights, always on).
]=]
local function isEffect(instance: Instance): boolean
	return instance:IsA("ParticleEmitter")
		or instance:IsA("Beam")
		or instance:IsA("Trail")
		or instance:IsA("Light")
		or instance:IsA("Fire")
		or instance:IsA("Smoke")
		or instance:IsA("Sparkles")
end

-- `effect` switched off, with the particles it already gave out, and whether
-- it was on
local function switchOff(effect: Instance): boolean
	local was = effect.Enabled
	effect.Enabled = false
	if effect:IsA("ParticleEmitter") then
		effect:Clear()
	end
	return was
end

function ViewModelController:hideVisual(instance: Instance)
	if self.hidden[instance] == nil and isVisual(instance) then
		self.hidden[instance] = instance.Transparency
		instance.Transparency = 1
	elseif self.hiddenEffects[instance] == nil and isEffect(instance) then
		self.hiddenEffects[instance] = switchOff(instance)
	end
end

-- Every hidden part back to the Transparency it had, and every effect
-- switched off back on if it was
function ViewModelController:showVisuals()
	for visual, transparency in self.hidden do
		visual.Transparency = transparency
	end
	table.clear(self.hidden)
	for effect, enabled in self.hiddenEffects do
		effect.Enabled = enabled
	end
	table.clear(self.hiddenEffects)
end

--[=[
	The gun in the character's hands with its effects (isEffect) switched off
	in first person, where its parts are hidden and the view model's own
	sparks and lights show in front of the camera beside where they would
	be -- or back on, `show`, in third person and as it is put away.
]=]
function ViewModelController:showToolEffects(show: boolean)
	if show then
		for effect, enabled in self.toolEffects do
			if effect.Parent then
				effect.Enabled = enabled
			end
		end
		table.clear(self.toolEffects)
		return
	end
	for _, descendant in self.blaster:GetDescendants() do
		if self.toolEffects[descendant] == nil and isEffect(descendant) then
			self.toolEffects[descendant] = switchOff(descendant)
		end
	end
end

--[=[
	The whole model out of sight in third person, where the gun in the
	character's hands is shown instead, and back in first.

	By Transparency rather than LocalTransparencyModifier, which RealismHelper
	already uses on this model: it hides the view model's own arms with it,
	behind the dressed stand-ins it adds (RealismHelper:DressViewModel), and
	they must stay hidden when this shows the rest again. Those stand-ins are
	built after the model is brought out, so whatever arrives in it later is
	hidden as it comes (watchModel).
]=]
function ViewModelController:setThirdPerson(thirdPerson: boolean)
	self.thirdPerson = thirdPerson
	if thirdPerson then
		for _, descendant in self.model:GetDescendants() do
			self:hideVisual(descendant)
		end
	else
		self:showVisuals()
	end
	self:showToolEffects(thirdPerson)
end

-- While the model is out: anything added in third person is hidden with the
-- rest, and anything taken out gets its Transparency back (or is switched
-- back on) and is let go of
function ViewModelController:watchModel()
	table.insert(
		self.connections,
		self.model.DescendantAdded:Connect(function(descendant: Instance)
			if self.thirdPerson then
				self:hideVisual(descendant)
			end
		end)
	)

	table.insert(
		self.connections,
		self.model.DescendantRemoving:Connect(function(descendant: Instance)
			local transparency = self.hidden[descendant]
			if transparency then
				self.hidden[descendant] = nil
				descendant.Transparency = transparency
			end
			local enabled = self.hiddenEffects[descendant]
			if enabled ~= nil then
				self.hiddenEffects[descendant] = nil
				descendant.Enabled = enabled
			end
		end)
	)
end

function ViewModelController:update(deltaTime: number)
	-- The world's time, slowed in slow motion: the sway, the bob and the gun
	-- coming up to the eye with it -- and its animations
	deltaTime *= worldClock.scale()
	worldClock.slowTracks(self.animator)

	-- First person shows the view model and hides the gun in the character's
	-- hands; third person the other way round
	local thirdPerson = isThirdPerson()
	if thirdPerson ~= self.thirdPerson then
		self:setThirdPerson(thirdPerson)
	end
	-- Written every frame, as the camera scripts leave tools alone and nothing
	-- else would put them back
	for _, instance in self.toolInstances do
		instance.LocalTransparencyModifier = if thirdPerson then 0 else 1
	end

	-- View model bobbing animation
	local moveSpeed = (self.handle.AssemblyLinearVelocity * Vector3.new(1, 0, 1)).Magnitude
	local bobbingSpeed = moveSpeed * Constants.VIEW_MODEL_BOBBING_SPEED
	local bobbing = math.min(bobbingSpeed, 1)

	self.stride = (self.stride + bobbingSpeed * deltaTime) % (math.pi * 2)
	self.bobbing = lerp(self.bobbing, bobbing, math.min(deltaTime * Constants.VIEW_MODEL_BOBBING_TRANSITION_SPEED, 1))

	local x = math.sin(self.stride)
	local y = math.sin(self.stride * 2)
	-- Aiming down the sights (setAiming): first person only, eased in and out
	local aimGoal = if self.aimTarget and not thirdPerson then 1 else 0
	self.aim += (aimGoal - self.aim) * (1 - math.exp(-deltaTime * Constants.ADS_SPEED))
	if math.abs(aimGoal - self.aim) < 0.001 then
		self.aim = aimGoal
	end
	local aim = self.aim

	-- Steadied as it comes up to the eye
	local bobbingAmount = Constants.VIEW_MODEL_BOBBING_AMOUNT * self.bobbing * lerp(1, Constants.ADS_BOBBING, aim)
	local bobbingOffset = Vector3.new(x, y, 0) * bobbingAmount
	local bobbingCFrame = CFrame.new(bobbingOffset)

	local placed = camera.CFrame * Constants.VIEW_MODEL_OFFSET * bobbingCFrame
	if aim > 0 then
		-- Moved so the top of the gun sits just under the middle of the view,
		-- looked along, where every shot goes in first person -- or its marked
		-- sight right on it
		local sight = self:measureSight()
		if sight then
			self.sight = if self.sight
				then self.sight:Lerp(sight, 1 - math.exp(-deltaTime / Constants.ADS_SIGHT_SMOOTHING))
				else sight
		end
		local top = self.sight
		if top then
			local aimed = camera.CFrame
				* CFrame.new(
					-top.X,
					-(if self.sightMark then Constants.ADS_MARK_DROP else Constants.ADS_SIGHT_DROP) - top.Y,
					Constants.VIEW_MODEL_OFFSET.Position.Z + Constants.ADS_PULL
				)
				* bobbingCFrame
			placed = placed:Lerp(aimed, aim)
		end
	else
		self.sight = nil
	end
	self.model:PivotTo(placed)

	self:updateZoom(aim)
	local aimed = aim > 0.5
	if aimed ~= self.aimed then
		self.aimed = aimed
		if self.onAimed then
			self.onAimed(aimed)
		end
	end
end

-- Aims down the sights, or goes back to the hip: eased there, and only ever
-- in first person
function ViewModelController:setAiming(aiming: boolean)
	self.aimTarget = aiming
end

--[=[
	The point aimed with, in the view model's own space: its marked sight
	(ADS_MARK) where it is now, if it has one; else the top of the gun, the
	middle of its width at its highest point -- measured off its parts as they
	stand now, animation and all, so it is right for any gun without a mark.
]=]
function ViewModelController:measureSight(): Vector3?
	local pivot = self.model:GetPivot()
	local mark = self.sightMark
	if mark and mark.Parent then
		return pivot:PointToObjectSpace(mark.WorldPosition)
	end
	local minX, maxX, maxY = math.huge, -math.huge, -math.huge
	local minZ, maxZ = math.huge, -math.huge
	for _, part in self.gunParts do
		if part.Parent then
			local half = part.Size / 2
			local frame = pivot:ToObjectSpace(part.CFrame)
			for _, corner in CORNERS do
				local point = frame * (half * corner)
				minX = math.min(minX, point.X)
				maxX = math.max(maxX, point.X)
				maxY = math.max(maxY, point.Y)
				minZ = math.min(minZ, point.Z)
				maxZ = math.max(maxZ, point.Z)
			end
		end
	end
	if minX > maxX then
		return nil
	end
	return Vector3.new((minX + maxX) / 2, maxY, (minZ + maxZ) / 2)
end

-- The view zoomed with the aim, and the mouse slowed with it, so a flick
-- covers the same ground on screen
function ViewModelController:updateZoom(aim: number)
	if aim > 0 then
		if not self.zoom then
			self.zoom = FOVController:CreateFOV()
			self.baseSensitivity = UserInputService.MouseDeltaSensitivity
		end
		local zoom = lerp(1, Constants.ADS_ZOOM, aim)
		if self.zoom.Value.Value ~= zoom then
			self.zoom.Value.Value = zoom
			UserInputService.MouseDeltaSensitivity = self.baseSensitivity * zoom
		end
	elseif self.zoom then
		self.zoom:Destroy()
		self.zoom = nil
		UserInputService.MouseDeltaSensitivity = self.baseSensitivity
		self.baseSensitivity = nil
	end
end

--[=[
	Put away while aimed: the zoom goes on easing off by itself, at the pace
	letting go of the aim does (ADS_SPEED), rather than the view snapping back
	out as the gun goes. The mouse speed is given back at once, so a gun taken
	out meanwhile starts from it.
]=]
function ViewModelController:releaseZoom()
	local zoom = self.zoom
	if not zoom then
		return
	end
	self.zoom = nil
	UserInputService.MouseDeltaSensitivity = self.baseSensitivity
	self.baseSensitivity = nil

	local value = zoom.Value
	local easing
	easing = RunService.RenderStepped:Connect(function(deltaTime: number)
		value.Value += (1 - value.Value) * (1 - math.exp(-deltaTime * worldClock.scale() * Constants.ADS_SPEED))
		if math.abs(1 - value.Value) < 0.001 then
			easing:Disconnect()
			zoom:Destroy()
		end
	end)
end

function ViewModelController:checkForToolInstance(instance: Instance)
	if not (instance:IsA("BasePart") or instance:IsA("Decal")) then
		return
	end

	local tool = instance:FindFirstAncestorOfClass("Tool")
	if not tool then
		return
	end

	table.insert(self.toolInstances, instance)
end

function ViewModelController:hideToolInstances()
	local character = self.blaster.Parent

	table.insert(
		self.connections,
		character.DescendantAdded:Connect(function(descendant: Instance)
			self:checkForToolInstance(descendant)
		end)
	)

	table.insert(
		self.connections,
		character.DescendantRemoving:Connect(function(descendant: Instance)
			local index = table.find(self.toolInstances, descendant)
			if index then
				table.remove(self.toolInstances, index)
			end
		end)
	)

	for _, descendant in character:GetDescendants() do
		self:checkForToolInstance(descendant)
	end
end

function ViewModelController:stopHidingToolInstances()
	-- Shown again before they are let go of: written every frame while held,
	-- the hiding was never undone, and a gun put away kept invisible parts in
	-- the Backpack -- so a copy of it, the hotbar's model of it, was invisible
	for _, instance in self.toolInstances do
		if instance.Parent then
			instance.LocalTransparencyModifier = 0
		end
	end
	table.clear(self.toolInstances)
	-- Its sparks and lights back on too, if first person had them off
	self:showToolEffects(true)
	disconnectAndClear(self.connections)
end

-- The muzzle of the gun in the character's hands, as other players see it
-- fire from (ShotReplication)
function ViewModelController:getToolMuzzle(): Attachment?
	return self.blaster:FindFirstChild("MuzzleAttachment", true)
end

-- Where shots are drawn from: the view model's muzzle in first person, the
-- held gun's in third, where the view model is not shown
function ViewModelController:getMuzzlePosition(): Vector3
	if self.thirdPerson then
		local muzzle = self:getToolMuzzle()
		return if muzzle then muzzle.WorldPosition else self.handle.Position
	end
	return self.muzzle.WorldPosition
end

function ViewModelController:playShootAnimation()
	-- Played either way: its animation events are what make the gun's sounds.
	-- Lifting the gun only as far as its shootKick says (Constants).
	local kick = self.blaster:GetAttribute(Constants.SHOOT_KICK_ATTRIBUTE)
	self.animations.Shoot:Play(0, if type(kick) == "number" then math.clamp(kick, 0, 1) else 1)
end

-- A shot's flash at the muzzle, toward where the shot went (muzzleFlash): the
-- view model's in first person, the held gun's in third
function ViewModelController:flashMuzzle(aimAt: Vector3?)
	if self.thirdPerson then
		local muzzle = self:getToolMuzzle()
		if muzzle then
			muzzleFlash(muzzle, aimAt, false)
		end
	else
		muzzleFlash(self.muzzle, aimAt, true)
	end
end

-- The gun's own FlashEmitter, for a gun with a flash of its own rather than
-- a bullet's (the Tesla gun)
function ViewModelController:emitOwnFlash()
	local muzzle = if self.thirdPerson then self:getToolMuzzle() else self.muzzle
	local flash = muzzle and muzzle:FindFirstChild("FlashEmitter")
	if flash then
		flash:Emit(1)
	end
end

function ViewModelController:playReloadAnimation(reloadTime: number)
	self.animations.Shoot:Stop()
	local speed = self.animations.Reload.Length / reloadTime
	self.animations.Reload:Play(Constants.VIEW_MODEL_RELOAD_FADE_TIME, 1, speed)
end

function ViewModelController:enable()
	if self.enabled then
		return
	end
	self.enabled = true

	RunService:BindToRenderStep(
		Constants.VIEW_MODEL_BIND_NAME,
		Enum.RenderPriority.Camera.Value + 2, -- after aim assist
		Profiler.wrap("Blaster.ViewModel", function(deltaTime: number)
			self:update(deltaTime)
		end)
	)
	self.model.Parent = Workspace
	self:hideToolInstances()

	-- Set up for the view it is drawn in straight away, not on the next frame:
	-- drawn out while zoomed out, it is never seen in front of the camera
	self:watchModel()
	self:setThirdPerson(isThirdPerson())

	-- Play equip and idle animations
	self.animations.Idle:Play()
	self.animations.Equip:Play(0)
end

function ViewModelController:disable()
	if not self.enabled then
		return
	end
	self.enabled = false

	-- Back to the hip, the mouse speed undone and the zoom eased off
	-- (releaseZoom)
	self.aimTarget = false
	self.aim = 0
	self.sight = nil
	self:releaseZoom()
	if self.aimed then
		self.aimed = false
		if self.onAimed then
			self.onAimed(false)
		end
	end

	RunService:UnbindFromRenderStep(Constants.VIEW_MODEL_BIND_NAME)
	self.model.Parent = nil
	-- Also stops watching the model (watchModel)
	self:stopHidingToolInstances()

	-- Put back as it was built, for whichever view it is next drawn in
	self:showVisuals()
	self.thirdPerson = nil

	for _, animation in self.animations do
		animation:Stop(0)
	end
end

function ViewModelController:destroy()
	disconnectAndClear(self.connections)
	self.skinConnection:Disconnect()
	self:disable()
	self.model:Destroy()
end

-- Its part in taking the gun out, for the debug profiler
ViewModelController.enable = Profiler.wrapInner("Blaster.Equip > view model", ViewModelController.enable)

-- Its part in setting the gun up, for the debug profiler: what runs straight
-- through, not the wait for the gun's parts before it (new)
ViewModelController._new = Profiler.wrapInner("Blaster.New > view model", ViewModelController._new)

return ViewModelController
