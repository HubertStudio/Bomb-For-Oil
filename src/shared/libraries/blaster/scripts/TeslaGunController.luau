--[=[
	The Tesla gun, on the holder's client.

	Held exactly like a blaster -- the same view model, character animations,
	recoil, aim assist, ammo GUI and touch controls, all the blaster's own
	pieces, and aimed down the sights the same way -- but it does not shoot
	like one. Pulling the trigger sends where
	it is aimed to TeslaGunService, which strikes the zombie nearest that line
	and forks the tesla tower's chain lightning from it. No rays are cast here
	and nothing goes through BlasterService.

	From either view, as a blaster (the user, 11-21: "tesla gun should have
	third person" -- it used to lock the camera in first person). Zoomed out it
	aims at the mouse from over the shoulder (ThirdPersonAimController) and
	strikes from the gun in the character's hands; aimed down the sights it
	holds the camera in first person meanwhile (holdFirstPerson), and aims
	down them from first person only (BlasterController.aimAllowed) -- but
	for a touch screen's aim button, which aims from either view.

	It fires the way the tower does: held down, it strikes again and again on
	the tower's cadence (or the tool's rateOfFire), each strike the tower's bolt
	-- the same LightningBolt, same look, following its targets while it lasts.

	Every client draws the strike when the server sends its links, from the
	attachment on the gun's Body part: the view model's on the shooter's own
	screen in first person, the tool's in third and in everyone else's.

	Used from the tool's LocalScript in place of BlasterController:

		shared("TeslaGunController").new(script.Parent)

	Ammo is infinite -- the counter reads "inf" -- and it never reloads.
]=]

local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Constants = shared("Constants")
local AimAssistController = shared("AimAssistController")
local AimAssistEnum = shared("AimAssistEnum")
local TouchInputController = shared("TouchInputController")
local CameraRecoiler = shared("CameraRecoiler")
local ViewModelController = shared("ViewModelController")
local CharacterAnimationController = shared("CharacterAnimationController")
local GuiController = shared("GuiController")
local ThirdPersonAimController = shared("ThirdPersonAimController")
local disconnectAndClear = shared("disconnectAndClear")
local castRays = shared("castRays")
local taggedNpcFromRay = shared("taggedNpcFromRay")
local NetworkSettings = shared("NetworkSettings")
local Projectile = shared("Projectile")
local Net = shared("Net")
-- Only for what aiming down the sights shares with it (aimAllowed,
-- holdFirstPerson, setAimSlowed). It hands a Tesla gun over to this in its
-- own `new`, not as it loads, so the two do not wait on each other.
local BlasterController = shared("BlasterController")

local player = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local ns = Net.Client("TeslaGun")
local shootEvent = ns:Event("Shoot")
local chainEvent = ns:Event("Chain")

-- [tool] = the controller holding it on this client
local controllers = {}

-- The tesla tower's cadence, for a gun whose tool says none (shots a minute)
local TOWER_RATE_OF_FIRE = shared("TeslaTowerConfig").Capacity[1].firerate * 60

-- Where the bolt leaves the gun: an attachment on its Body part -- the one
-- named like the tower's muzzle if there is one, otherwise whichever it has --
-- and failing that the blaster's MuzzleAttachment
local MUZZLE_NAME = "Shooting"

-- A shot the crosshair put on a zombie can still strike nothing -- the server
-- turns it down if that zombie is out of the aim cone or already dead, and then
-- sends no chain at all. Waited for this long (and a round trip on top), it
-- fizzles like a miss, so a shot that did nothing never looks like one that did.
local CHAIN_WAIT = 0.25
local CHAIN_WAIT_MAX = 0.8

-- For a tool that does not say: how far it reaches (as TeslaGunService), and
-- the spherecast's radius
local DEFAULT_RANGE = 60
local DEFAULT_RAY_RADIUS = 1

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

local random = Random.new()

-- Where a strike from `tool`, fired by `shooter`, starts: this player's own
-- view model muzzle while they hold it in first person, otherwise -- zoomed
-- out, where the view model is not drawn -- the tool's, as everyone else sees
-- it
local function originFor(shooter: Player, tool: Instance): () -> Vector3?
	return function()
		if shooter == player then
			local controller = controllers[tool]
			local viewModel = controller and controller.equipped and controller.viewModelController
			local model = viewModel and not viewModel.thirdPerson and viewModel.model
			local muzzle = model and muzzleOf(model)
			if muzzle then
				return muzzle.WorldPosition
			end
		end

		if not tool:IsDescendantOf(game) then
			return nil
		end
		local muzzle = muzzleOf(tool)
		if muzzle then
			return muzzle.WorldPosition
		end
		return (tool :: any):GetPivot().Position
	end
end

-- Subscribed once for every Tesla gun: Net keeps a single handler per event
chainEvent:On(function(shooter, tool, links)
	if typeof(shooter) ~= "Instance" or typeof(tool) ~= "Instance" or type(links) ~= "table" then
		return
	end

	-- Someone else's muzzle flash, as their own screen shows it
	if shooter ~= player then
		local muzzle = muzzleOf(tool)
		local flash = muzzle and muzzle:FindFirstChildWhichIsA("ParticleEmitter")
		if flash and flash:IsA("ParticleEmitter") then
			flash:Emit(1)
		end
	else
		-- It found something: the hitmarker, as a blaster's hit gives -- and
		-- the shot is not a miss after all (TeslaGunController:shoot)
		local controller = controllers[tool]
		if controller and #links > 0 then
			controller.guiController:showHitmarker()
			controller.lastChainAt = os.clock()
		end
	end

	Projectile.ChainFrom(originFor(shooter, tool), links)
end)

local TeslaGunController = {}
TeslaGunController.__index = TeslaGunController

-- Every Tesla gun's controller alive on this client, for whatever checks them
-- all from outside the tools (BlasterUiController)
function TeslaGunController.all(): { any }
	local list = {}
	for _, controller in controllers do
		table.insert(list, controller)
	end
	return list
end

function TeslaGunController.new(gun: Tool)
	local guiController = GuiController.new(gun)
	local self = setmetatable({
		blaster = gun,
		aimAssistController = AimAssistController.new(),
		viewModelController = ViewModelController.new(gun),
		guiController = guiController,
		touchInputController = TouchInputController.new(gun),
		characterAnimationController = CharacterAnimationController.new(gun),
		-- Zoomed out: at the mouse, from over the shoulder, as a blaster
		thirdPersonAimController = ThirdPersonAimController.new(gun, guiController),
		activated = false,
		equipped = false,
		shooting = false,
		-- The aim-down-sights button is down (Constants.ADS_MOUSE_BUTTON)
		aimHeld = false,
		-- The walk slowed while aimed (setAimSlowed)
		aimSlow = nil,
		-- Infinite: tostring(math.huge) is "inf", which is what the counter shows
		ammo = math.huge,
		reloading = false,
		-- When the last strike of its came back from the server (see CHAIN_WAIT)
		lastChainAt = 0,
		connections = {},
		shootHaptic = gun:FindFirstChild("Haptics") and gun.Haptics:FindFirstChild("ShootHaptic"),
	}, TeslaGunController)

	controllers[gun] = self
	self:initialize()
	return self
end

function TeslaGunController:isHumanoidAlive(): boolean
	return self.humanoid ~= nil and self.humanoid.Health > 0
end

function TeslaGunController:canShoot(): boolean
	return self:isHumanoidAlive() and self.equipped and self.ammo > 0 and not self.reloading
end

-- Never: the ammo does not run out
function TeslaGunController:canReload(): boolean
	return false
end

-- Aims down the sights while the button is held and it is out, as a blaster
-- does (BlasterController:updateAiming): the camera in first person meanwhile
function TeslaGunController:updateAiming()
	self.viewModelController:setAiming(self.aimHeld and self.equipped and not self.reloading)
	self:holdFirstPerson(self.aimHeld and self.equipped)
	-- A touch screen's aim button lit while aimed (TouchInputController)
	self.touchInputController:setAimShown(self.aimHeld and self.equipped)
end

-- The camera held in first person while aimed, and back out to its zoom after:
-- a blaster's own, whose one hold is shared by every gun, as the camera is
TeslaGunController.holdFirstPerson = BlasterController.holdFirstPerson

-- The walk slowed while the gun is up at the eye: a blaster's own, which needs
-- only the humanoid and aimSlow this keeps the same way
TeslaGunController.setAimSlowed = BlasterController.setAimSlowed

function TeslaGunController:recoil()
	local recoilMin = self.blaster:GetAttribute(Constants.RECOIL_MIN_ATTRIBUTE)
	local recoilMax = self.blaster:GetAttribute(Constants.RECOIL_MAX_ATTRIBUTE)
	if typeof(recoilMin) ~= "Vector2" or typeof(recoilMax) ~= "Vector2" then
		return
	end
	-- No recoil at all: not even CameraRecoiler's field-of-view punch
	if recoilMin == Vector2.zero and recoilMax == Vector2.zero then
		return
	end

	local x = recoilMin.X + random:NextNumber() * (recoilMax.X - recoilMin.X)
	local y = recoilMin.Y + random:NextNumber() * (recoilMax.Y - recoilMin.Y)
	local recoil = Vector2.new(math.rad(-x), math.rad(y))
	-- Down to ADS_RECOIL of itself as the gun comes up to the eye
	recoil *= 1 + (Constants.ADS_RECOIL - 1) * self.viewModelController.aim
	CameraRecoiler.recoil(recoil, self.blaster:GetAttribute(Constants.ANTI_RECOIL_ATTRIBUTE))
end

-- One pull of the trigger: the blaster's feel, the tesla tower's strike
function TeslaGunController:shoot()
	self.viewModelController:playShootAnimation()
	self.viewModelController:emitOwnFlash()
	self.characterAnimationController:playShootAnimation()
	self:recoil()
	-- The reticle kicks out with the strike, as a blaster's does with a shot
	self.guiController:kick()

	-- What it is aimed at, height and all: the zombie the crosshair is on --
	-- through the middle of the screen in first person, from the head towards
	-- what the mouse is over in third, as a blaster's shot goes
	-- (ThirdPersonAimController) -- cast against the models this client draws.
	-- Looking over their heads hits nothing, and nothing is struck. The same
	-- spherecast a blaster's ray is, so its rayRadius gives the same little
	-- magnetism.
	local range = self.blaster:GetAttribute(Constants.RANGE_ATTRIBUTE) or DEFAULT_RANGE
	local radius = self.blaster:GetAttribute(Constants.RAY_RADIUS_ATTRIBUTE) or DEFAULT_RAY_RADIUS
	local aim = self.thirdPersonAimController:getOrigin(range)
	local results = castRays(player, aim.Position, { aim.LookVector * range }, radius)
	local npcId = results[1] and taggedNpcFromRay(results[1].instance)

	-- Sent either way, so the server holds the cadence; with no zombie under
	-- the crosshair it strikes nothing
	shootEvent:Fire(self.blaster, aim, npcId)

	-- Striking nothing, it fizzles at the muzzle instead: at once when there
	-- was nothing under the crosshair, and when there was, only if no strike
	-- has come back for it a round trip later
	local origin = originFor(player, self.blaster)
	-- Which way the gun points as the fizzle is drawn: along the camera, or
	-- zoomed out, at what the mouse is over (ThirdPersonAimController)
	local function ahead(): Vector3
		return ThirdPersonAimController.getAimDirection() or camera.CFrame.LookVector
	end
	if not npcId then
		Projectile.FizzleFrom(origin, ahead)
	else
		local shotAt = os.clock()
		local wait = math.min(CHAIN_WAIT + 2 * player:GetNetworkPing(), CHAIN_WAIT_MAX)
		task.delay(wait, function()
			if self.equipped and (self.lastChainAt or 0) < shotAt then
				Projectile.FizzleFrom(origin, ahead)
			end
		end)
	end

	if self.shootHaptic then
		self.shootHaptic:Play()
	end
end

-- Held down, it keeps striking on its cadence, the way the tower keeps
-- striking while something is in range
function TeslaGunController:startShooting()
	if not self:canShoot() or self.shooting then
		return
	end

	local rateOfFire = self.blaster:GetAttribute(Constants.RATE_OF_FIRE_ATTRIBUTE) or TOWER_RATE_OF_FIRE
	local interval = 60 / math.max(rateOfFire, 1)

	task.spawn(function()
		self.shooting = true
		while self.activated and self:canShoot() do
			self:shoot()
			task.wait(interval)
		end
		self.shooting = false
	end)
end

function TeslaGunController:reload()
	if not self:canReload() then
		return
	end

	local reloadTime = self.blaster:GetAttribute(Constants.RELOAD_TIME_ATTRIBUTE) or 1
	local magazineSize = self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE) or 0

	self.viewModelController:playReloadAnimation(reloadTime)
	self.characterAnimationController:playReloadAnimation(reloadTime)

	self.reloading = true
	self.guiController:setReloading(true)

	self.reloadTask = task.delay(reloadTime, function()
		self.ammo = magazineSize
		self.reloading = false
		self.reloadTask = nil
		self.guiController:setAmmo(self.ammo)
		self.guiController:setReloading(false)
	end)
end

function TeslaGunController:activate()
	if self.activated then
		return
	end
	-- The click is the hold on what the dot is on, not a strike
	-- (BlasterController.clickIsPrompts)
	if BlasterController.clickIsPrompts() then
		return
	end
	self.activated = true
	-- Firing: on a touch screen the aim assist helps the whole time
	self.aimAssistController:setFiring(true)
	self:startShooting()
end

function TeslaGunController:deactivate()
	self.activated = false
	self.aimAssistController:setFiring(false)
end

-- Drawn exactly as a blaster is (BlasterController:equip)
function TeslaGunController:equip()
	if self.equipped then
		return
	end
	-- The gun out before this one put away first, as for a blaster
	-- (BlasterController.draw)
	BlasterController.draw(self)
	self.equipped = true

	-- The camera is left where it is, as a blaster leaves it: scrolled in, it
	-- is aimed down the view model; scrolled out, over the shoulder at the
	-- mouse (ThirdPersonAimController) -- but in to first person while aimed
	-- down the sights (holdFirstPerson)

	-- At the zombies, never another player nor one going down, and on a touch
	-- screen stronger than the gun asks (Constants.AIM_ASSIST_TOUCH_*), as a
	-- blaster's (BlasterController:equip)
	local fov = self.blaster:GetAttribute(Constants.AIM_ASSIST_FOV_ATTRIBUTE) or 0
	local tracking = self.blaster:GetAttribute(Constants.AIM_ASSIST_TRACKING_STRENGTH_ATTRIBUTE) or 0
	local centering = self.blaster:GetAttribute(Constants.AIM_ASSIST_CENTERING_STRENGTH_ATTRIBUTE) or 0
	local closest = Constants.AIM_ASSIST_MIN_RANGE
	if UserInputService.TouchEnabled then
		fov = math.max(fov, Constants.AIM_ASSIST_TOUCH_FOV)
		tracking = math.max(tracking, Constants.AIM_ASSIST_TOUCH_TRACKING)
		centering = math.max(centering, Constants.AIM_ASSIST_TOUCH_CENTERING)
		closest = Constants.AIM_ASSIST_TOUCH_MIN_RANGE
	end
	local aim = self.aimAssistController
	aim:setSubject(Workspace.CurrentCamera)
	aim:setRange(self.blaster:GetAttribute(Constants.AIM_ASSIST_RANGE_ATTRIBUTE))
	aim:setFieldOfView(fov)
	aim:addTargetTag(Constants.AIM_ASSIST_TARGET_TAG)
	aim:addTargetTag(NetworkSettings.NPC_TAG)
	aim:removePlayerTargets()
	aim:setTargetFilter(function(instance: Instance): boolean
		return not instance:GetAttribute(NetworkSettings.NPC_DEAD_ATTRIBUTE)
	end)
	aim:setMethodStrength(
		AimAssistEnum.AimAssistMethod.Friction,
		self.blaster:GetAttribute(Constants.AIM_ASSIST_FRICTION_STRENGTH_ATTRIBUTE)
	)
	aim:setMethodStrength(AimAssistEnum.AimAssistMethod.Tracking, tracking)
	aim:setMethodStrength(AimAssistEnum.AimAssistMethod.Centering, centering)
	aim:setEasingFunc(AimAssistEnum.AimAssistEasingAttribute.Distance, function(distance: number): number
		return if distance < closest then 0 else 1
	end)
	aim:setDebug(false)
	-- Never on a phone (the user, 12-11: "remove from mobile the aim assist")
	if UserInputService.PreferredInput ~= Enum.PreferredInput.Touch then
		aim:enable()
	end

	self.viewModelController:enable()

	self.guiController:setAmmo(self.ammo)
	self.guiController:setReloading(self.reloading)
	self.guiController:enable()

	self.touchInputController:enable()
	self.characterAnimationController:enable()
	self.thirdPersonAimController:enable()

	self.humanoid = self.blaster.Parent and self.blaster.Parent:FindFirstChildOfClass("Humanoid")

	-- Aimed straight away if the button was already down as it came out
	self:updateAiming()
end

-- Put away exactly as a blaster is (BlasterController:unequip)
function TeslaGunController:unequip()
	if not self.equipped then
		return
	end
	self.equipped = false
	BlasterController.holster(self)

	self:deactivate()

	-- A reload cut short by putting it away does not finish
	if self.reloadTask then
		task.cancel(self.reloadTask)
		self.reloadTask = nil
		self.reloading = false
	end

	-- Put away, it is aimed no more -- the camera let out of first person, if
	-- the aim held it there -- and an aim a touch screen's button toggled on
	-- is let go of, so it comes out unaimed next time
	if self.aimToggled then
		self.aimToggled = false
		self.aimHeld = false
	end
	self:updateAiming()

	self.aimAssistController:setDebug(false)
	self.aimAssistController:disable()
	self.viewModelController:disable()
	self.guiController:disable()
	self.touchInputController:disable()
	self.characterAnimationController:disable()
	self.thirdPersonAimController:disable()
end

function TeslaGunController:initialize()
	local gun = self.blaster
	table.insert(self.connections, gun.Equipped:Connect(function()
		self:equip()
	end))
	table.insert(self.connections, gun.Unequipped:Connect(function()
		self:unequip()
	end))
	table.insert(self.connections, gun.Activated:Connect(function()
		self:activate()
	end))
	table.insert(self.connections, gun.Deactivated:Connect(function()
		self:deactivate()
	end))
	table.insert(
		self.connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if processed then
				return
			end
			if input.KeyCode == Constants.KEYBOARD_RELOAD_KEY_CODE or input.KeyCode == Constants.GAMEPAD_RELOAD_KEY_CODE then
				self:reload()
			end
			-- Aiming down the sights, held -- from first person only, as a
			-- blaster (BlasterController.aimAllowed)
			if
				(input.UserInputType == Constants.ADS_MOUSE_BUTTON or input.KeyCode == Constants.ADS_GAMEPAD_KEY)
				and BlasterController.aimAllowed()
			then
				self.aimHeld = true
				self:updateAiming()
			end
		end)
	)
	-- Let go wherever it is let go, a menu included
	table.insert(
		self.connections,
		UserInputService.InputEnded:Connect(function(input: InputObject)
			if input.UserInputType == Constants.ADS_MOUSE_BUTTON or input.KeyCode == Constants.ADS_GAMEPAD_KEY then
				self.aimHeld = false
				self:updateAiming()
			end
		end)
	)
	-- The reticle steps aside while the gun is up at the eye, and the walk slows
	self.viewModelController.onAimed = function(aimed: boolean)
		self.guiController:setAiming(aimed)
		self:setAimSlowed(aimed)
	end
	table.insert(
		self.connections,
		UserInputService.InputChanged:Connect(function(input: InputObject)
			if
				input.UserInputType == Enum.UserInputType.Gamepad1
				and (input.KeyCode == Enum.KeyCode.Thumbstick1 or input.KeyCode == Enum.KeyCode.Thumbstick2)
			then
				self.aimAssistController:updateGamepadEligibility(input.KeyCode, input.Position)
			end
		end)
	)
	table.insert(self.connections, UserInputService.TouchPan:Connect(function()
		self.aimAssistController:updateTouchEligibility()
	end))

	self.touchInputController:setReloadCallback(function()
		self:reload()
	end)
	-- A touch screen has no right click: its aim button toggles the aim -- from
	-- either view, as a blaster's (BlasterController:initialize), the camera
	-- going in to look down the sights meanwhile (holdFirstPerson)
	self.touchInputController:setAimCallback(function()
		self.aimHeld = not self.aimHeld
		self.aimToggled = self.aimHeld
		self:updateAiming()
	end)
	-- Its ammo never runs out (canReload): no Reload button doing nothing
	local reloadButton = self.touchInputController.gui.Buttons:FindFirstChild("ReloadButton")
	if reloadButton then
		reloadButton.Visible = false
	end
end

function TeslaGunController:destroy()
	controllers[self.blaster] = nil
	self:unequip()
	disconnectAndClear(self.connections)
	self.aimAssistController:destroy()
	self.viewModelController:destroy()
	self.touchInputController:destroy()
	self.characterAnimationController:destroy()
	self.thirdPersonAimController:destroy()
	self.guiController:destroy()
end

-- Each shot, for the debug profiler
TeslaGunController.shoot = Profiler.wrap("Tesla.Shoot", TeslaGunController.shoot)

-- Taking the gun out, for the debug profiler
TeslaGunController.equip = Profiler.wrap("Tesla.Equip", TeslaGunController.equip)

-- Setting the gun up as it is handed out, for the debug profiler
TeslaGunController.new = Profiler.wrapInner("Tesla.New", TeslaGunController.new)

return TeslaGunController
