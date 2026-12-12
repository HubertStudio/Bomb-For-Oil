local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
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
local getRayDirections = shared("getRayDirections")
local drawRayResults = shared("drawRayResults")
local castRays = shared("castRays")
local taggedNpcFromRay = shared("taggedNpcFromRay")
local RecentShots = shared("RecentShots")
local isThirdPerson = shared("isThirdPerson")
local zoomCameraTo = shared("zoomCameraTo")
local NetworkSettings = shared("NetworkSettings")
local InfiniteAmmoPassConfig = shared("InfiniteAmmoPassConfig")

-- A target the aim assist may pull onto: not a zombie going down (it keeps its
-- NPC tag through its death: BaseRenderer marks it)
local function aliveTarget(instance: Instance): boolean
	return not instance:GetAttribute(NetworkSettings.NPC_DEAD_ATTRIBUTE)
end

-- How long the zoom limits are held closed for, to take the camera back out
-- once the aim is let go (holdFirstPerson). Long enough for the camera to
-- have moved, short enough that a player scrolling straight after is not
-- fighting it.
local ZOOM_RESTORE_TIME = 0.1

-- Aimed again this soon after letting go, the camera is still on its way back
-- out: it goes back to where that was headed, not to wherever it had got to
local REAIM_TIME = 0.5

-- Aiming down the sights from over the shoulder (third person). Off: the aim
-- button does nothing zoomed out -- a gun aims down its sights from first
-- person only, and zoomed out it aims at the mouse alone
-- (ThirdPersonAimController). On, holding it there takes the camera in to look
-- down the sights and back out to its zoom after (holdFirstPerson). A touch
-- screen's aim button aims from either view whatever this says (initialize).
local AIM_FROM_THIRD_PERSON = false

local player = Players.LocalPlayer
local camera = Workspace.CurrentCamera

-- Whether this player's guns never run out: the Infinite Ammo pass
-- (InfiniteAmmoPassConfig), the way the Tesla gun never does. Then a gun's
-- ammo is math.huge -- which the counter shows as "inf" -- and it never
-- reloads (refreshEndless).
local function endlessAmmo(): boolean
	return player:GetAttribute(InfiniteAmmoPassConfig.Attribute) == true
end

-- Shared by every blaster, as the camera is. The camera held in first person
-- for an aim (holdFirstPerson): the blaster holding it, the camera mode it
-- found, and the zoom to go back out to -- nil from first person.
local firstPersonHold: { owner: any, mode: Enum.CameraMode, zoom: number? }? = nil
-- The zoom the last aim let go back out to, and when
local zoomedBack: { distance: number, at: number }? = nil

--[=[
	The camera back out to `distance` from the character, through
	zoomCameraTo: the limits it opens back to are what the game allowed before
	any closing still under way, never one of those -- an aim tapped again and
	again, or one let go as a revive starts the next life, would otherwise
	leave the limits shut for good.
]=]
local function zoomBackOut(distance: number)
	zoomedBack = { distance = zoomCameraTo(distance, ZOOM_RESTORE_TIME), at = os.clock() }
end
-- On the player while aim is held with a blaster out (updateAiming)
local AIM_HELD_ATTRIBUTE = "AimHeld"
-- Net rather than a Remotes folder of its own: the framework owns the wire, and
-- a namespace is created on first use, so nothing has to exist in the place for
-- these to resolve. The server opens the same namespace by the same name.
local Net = shared("Net")
local RenderDamage = shared("RenderDamage")
-- Shot to shot and the reload on the world's clock: slowed in slow motion
local worldClock = shared("worldClock")
local NPCController = shared("NPCController")

local ns = Net.Client("Blaster")
local shootEvent = ns:Event("Shoot")
local reloadEvent = ns:Event("Reload")

-- Sent by the server when one of this player's shots crit. The roll happens
-- there, so this is the only way the client learns of it.
local criticalEvent = ns:Event("Critical")

-- Every live controller, so the crit handler can find the one that is drawn.
--
-- Subscribed once here rather than per controller: Net keeps a single handler
-- per event, so a second subscription would silently replace the first -- and
-- On returns the event, not a connection, so it cannot be handed to
-- disconnectAndClear with the RBXScriptConnections either.
local controllers = {}

criticalEvent:On(function(damage, model, netId)
	-- A zombie arrives as an id: its model is drawn here, not on the server
	if not model and netId then
		local system = NPCController:GetSystem()
		local entity = system and system.entities and system.entities[netId]
		model = entity and entity.model
	end

	-- The number goes on what was hit, the same way an ordinary damage number
	-- does -- RenderDamage draws the crit variant and suppresses the plain
	-- number that the health drop would otherwise produce for the same shot
	task.spawn(RenderDamage, model, damage, true)

	-- And the reticle acknowledges it, for the case where the target dies on the
	-- shot and its number goes with it
	for controller in controllers do
		local gui = controller.guiController

		if gui and gui.enabled then
			gui:showCritical(damage)
		end
	end
end)

local random = Random.new()

--[=[
	On a phone (the user, 12-11: "remove from mobile the aim assist. i want now
	if the raycast is really close to the zombie hitbox, the bullet to go to the
	zombie hitbox then (only on mobile)"): no aim assist pulling the camera
	(equip), and a bullet that misses everything but passes within SNAP_STUDS of
	a living zombie's Hitbox goes into it instead (snapToZombie) -- cast again
	straight at it, so never through a wall or a defence in the way. The
	server takes a zombie hit within the gun's range on the client's word, so
	it takes these too. (Ported from the gameplay place, 12-11.)
]=]
local SNAP_STUDS = 2
-- How far into the hitbox the snapped bullet is aimed, from the nearest point
-- on it towards its middle (0 the edge, 1 the middle): never only grazing it
local SNAP_INTO = 0.4

-- A phone, by how the player is playing now (touch), not by what the device has
local function onTouch(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

--[=[
	The bullet from `from` that stopped at `to` (a miss) put into the zombie it
	passed nearest, within SNAP_STUDS of that zombie's Hitbox: the new ray result
	and its direction (as long as `range`), or nil -- none that close, or the
	way to it blocked.
]=]
local function snapToZombie(from: Vector3, to: Vector3, range: number, rayRadius: number)
	local segment = to - from
	local length = segment.Magnitude
	if length < 0.1 then
		return nil
	end
	local unit = segment / length

	local bestModel, bestHitbox, bestPoint = nil, nil, nil
	local bestGap, bestAlong = SNAP_STUDS, math.huge
	for _, model in CollectionService:GetTagged(NetworkSettings.NPC_TAG) do
		if not model:IsA("Model") or not model:IsDescendantOf(Workspace) or not aliveTarget(model) then
			continue
		end
		local hitbox = model:FindFirstChild("Hitbox", true)
		if not (hitbox and hitbox:IsA("BasePart")) then
			continue
		end
		-- The bullet's point nearest the hitbox's middle, and the hitbox's
		-- point nearest that: how far the bullet went past it
		local along = math.clamp((hitbox.Position - from):Dot(unit), 0, length)
		local onRay = from + unit * along
		local inBox = hitbox.CFrame:PointToObjectSpace(onRay)
		local half = hitbox.Size / 2
		local onBox = hitbox.CFrame:PointToWorldSpace(Vector3.new(
			math.clamp(inBox.X, -half.X, half.X),
			math.clamp(inBox.Y, -half.Y, half.Y),
			math.clamp(inBox.Z, -half.Z, half.Z)
		))
		local gap = (onBox - onRay).Magnitude
		if gap < bestGap or (gap == bestGap and along < bestAlong) then
			bestModel, bestHitbox, bestPoint = model, hitbox, onBox
			bestGap, bestAlong = gap, along
		end
	end
	if not bestModel then
		return nil
	end

	local target = bestPoint:Lerp(bestHitbox.Position, SNAP_INTO)
	local toTarget = target - from
	if toTarget.Magnitude < 0.1 then
		return nil
	end
	local direction = toTarget.Unit * range
	local result = castRays(player, from, { direction }, rayRadius)[1]
	local _, hitModel = taggedNpcFromRay(result and result.instance)
	if hitModel ~= bestModel then
		return nil
	end
	return result, direction
end

--[=[
	Whether the ray landed on the rig's headshot part. The rig says where its
	head is by naming a part for it, so this holds for any shape of enemy and
	whichever way it is facing or animating.
]=]
local function isHeadshot(instance: Instance?): boolean
	return instance ~= nil and instance.Name == Constants.HEADSHOT_PART_NAME
end

local BlasterController = {}
BlasterController.__index = BlasterController

-- Every blaster's controller alive on this client -- not the Tesla gun's,
-- which its own module keeps (TeslaGunController.all) -- for whatever checks
-- them all from outside the tools (BlasterUiController)
function BlasterController.all(): { any }
	local list = {}
	for controller in controllers do
		table.insert(list, controller)
	end
	return list
end

-- [tool] = the controller made for it (forTool), and the tools one is being
-- made for right now
local byTool: { [Instance]: any } = {}
local making: { [Instance]: boolean } = {}

-- Whether `controller` is still alive: a blaster's is in `controllers`, the
-- Tesla gun's in its own module's list
local function isLive(controller): boolean
	if controllers[controller] then
		return true
	end
	local ok, tesla = pcall(function()
		return shared("TeslaGunController").all()
	end)
	if ok and type(tesla) == "table" then
		return table.find(tesla, controller) ~= nil
	end
	return false
end

--[=[
	The controller for `blaster`: the one already made for it, or a new one.
	One tool, one controller, whoever asks first -- the tool's own script or
	the game's gun keeper (BlasterUiController), which makes one for a gun its
	script never made one for. Two would each put up the gun's screens and
	shoot for it. (From the Cutscene place, 12-07.)
]=]
function BlasterController.forTool(blaster: Tool)
	while making[blaster] do
		task.wait()
	end
	local existing = byTool[blaster]
	if existing and isLive(existing) then
		return existing
	end
	making[blaster] = true
	local ok, controller = pcall(BlasterController._made, blaster)
	making[blaster] = nil
	if not ok then
		error(controller, 0)
	end
	byTool[blaster] = controller
	return controller
end

--[=[
	The controller for `blaster`: one per tool (forTool) -- the game's guns'
	own scripts ask here, and get the one the gun keeper made already, should
	they have come late.
]=]
function BlasterController.new(blaster: Tool)
	return BlasterController.forTool(blaster)
end

--[=[
	A new controller for `blaster`, once the parts its view model needs are
	in -- its Handle and Sounds (ViewModelController.new), the Tesla gun's
	too -- waited for here, outside the debug profiler's measure (_new): a
	wait inside one loses the MicroProfiler label it opened, and closing it
	warns ("debug.profileEnd() - No active profile annotation"; Profiler).
]=]
function BlasterController._made(blaster: Tool)
	blaster:WaitForChild("Handle")
	blaster:WaitForChild("Sounds")
	return BlasterController._new(blaster)
end

-- The controller for `blaster`, its parts in (new): straight through
function BlasterController._new(blaster: Tool)
	-- The Tesla gun is held like a blaster but does not shoot like one: it
	-- fires the tesla tower's chain lightning (TeslaGunController). Handed over
	-- here, so whatever starts blasters starts it the right way, without the
	-- tool's own script having to know.
	if blaster:GetAttribute("IsTeslaGun") or blaster.Name == "TeslaGun" then
		return shared("TeslaGunController").new(blaster)
	end

	local aimAssistController = AimAssistController.new()
	local viewModelController = ViewModelController.new(blaster)
	local guiController = GuiController.new(blaster)
	local touchInputController = TouchInputController.new(blaster)
	local characterAnimationController = CharacterAnimationController.new(blaster)
	local thirdPersonAimController = ThirdPersonAimController.new(blaster, guiController)

	local self = {
		blaster = blaster,
		aimAssistController = aimAssistController,
		viewModelController = viewModelController,
		guiController = guiController,
		touchInputController = touchInputController,
		characterAnimationController = characterAnimationController,
		thirdPersonAimController = thirdPersonAimController,
		activated = false,
		equipped = false,
		shooting = false,
		-- The aim-down-sights button is down (Constants.ADS_MOUSE_BUTTON)
		aimHeld = false,
		-- The walk slowed while aimed: the humanoid, the speed to give back, and
		-- what was written (setAimSlowed)
		aimSlow = nil,
		ammo = if endlessAmmo() then math.huge else blaster:GetAttribute(Constants.AMMO_ATTRIBUTE),
		reloading = blaster:GetAttribute(Constants.RELOADING_ATTRIBUTE),
		connections = {},
		shootHaptic = blaster:FindFirstChild("Haptics"):FindFirstChild("ShootHaptic"),
	}
	setmetatable(self, BlasterController)
	controllers[self] = true

	self:initialize()

	return self
end

function BlasterController:isHumanoidAlive(): boolean
	return self.humanoid and self.humanoid.Health > 0
end

function BlasterController:canShoot(): boolean
	return self:isHumanoidAlive() and self.equipped and self.ammo > 0 and not self.reloading
end

function BlasterController:canReload(): boolean
	-- Never with the Infinite Ammo pass: the ammo does not run out
	if endlessAmmo() then
		return false
	end
	local magazineSize = self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)
	return self:isHumanoidAlive() and self.equipped and self.ammo < magazineSize and not self.reloading
end

--[=[
	Puts the Infinite Ammo pass into effect on this gun, or takes it out: the
	ammo endless, the counter reading "inf" with no "/size", and no Reload
	button on a touch screen -- the Tesla gun's way -- or back to the magazine
	the server keeps. Run as the gun is set up, and again if the pass is
	bought while playing.
]=]
function BlasterController:refreshEndless()
	local endless = endlessAmmo()
	if endless then
		self.ammo = math.huge
	elseif self.ammo == math.huge then
		self.ammo = self.blaster:GetAttribute(Constants.AMMO_ATTRIBUTE)
	end
	if type(self.ammo) == "number" then
		self.guiController:setAmmo(self.ammo)
	end
	self.guiController:setEndless(endless)

	local reloadButton = self.touchInputController.gui.Buttons:FindFirstChild("ReloadButton")
	if reloadButton then
		reloadButton.Visible = not endless
	end
end

-- Whether an aim may start now: from first person always, zoomed out only
-- with AIM_FROM_THIRD_PERSON
local function aimAllowed(): boolean
	return AIM_FROM_THIRD_PERSON or not isThirdPerson()
end
-- The Tesla gun aims by the same rule (TeslaGunController)
BlasterController.aimAllowed = aimAllowed

-- Set on the local player while a click is the hold on what the dot is on
-- rather than a shot (PromptHighlightController's PromptClick)
local PROMPT_CLICK_ATTRIBUTE = "PromptClick"

--[=[
	Whether the click just come down is the hold on something to use rather
	than a shot: a gun in hand with the dot on it (the user, 12-07:
	"unequip your gun and use that system" -- PromptHighlightController puts
	the gun away as the hold goes through), and the mouse's button the one
	down. A touch screen's SHOOT button shoots whatever the dot is on: a
	finger anywhere else is the hold there. The Tesla gun asks too.
]=]
function BlasterController.clickIsPrompts(): boolean
	return Players.LocalPlayer:GetAttribute(PROMPT_CLICK_ATTRIBUTE) == true
		and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)
end

--[=[
	One gun out at a time, the Tesla gun's included: the one in the hands, or
	nil. Each gun's aim assist, view model and over-the-shoulder aim run every
	frame under one name every gun shares (BindToRenderStep), and a gun put
	away unbinds that name -- so one put away after the next was drawn took
	the new one's with it, the third-person aim dead for as long as that gun
	was out (the user, 12-07: "switching from another gun (tesla gun) directly
	to a tiered gun will break the 3rd person system": BlasterUiController
	drew the blaster before putting the Tesla gun away). However a gun is
	drawn -- its tool's Equipped, or BlasterUiController catching up -- the
	one out before it is put away first.
]=]
local drawn = nil

-- `controller`'s gun coming out (equip): the one out before it put away first,
-- as its own unequip would
function BlasterController.draw(controller)
	local last = drawn
	if last and last ~= controller and last.equipped then
		local ok, err = pcall(last.unequip, last)
		if not ok then
			warn("[Blaster] putting the last gun away failed:", err)
		end
	end
	drawn = controller
end

-- `controller`'s gun put away (unequip): none out, unless another came out since
function BlasterController.holster(controller)
	if drawn == controller then
		drawn = nil
	end
end

--[=[
	Aims down the sights while the button is held, the blaster is out and it
	isn't reloading -- the reload's animation needs the gun at the hip. The
	view model keeps it to first person (ViewModelController:setAiming), so
	the camera is held there for as long as the button is held, reload or not
	(holdFirstPerson). An aim starts only where aimAllowed says.

	The button held with a blaster out is said on the player too, AimHeld --
	this client's own, for whatever here goes by it (the tutorial's slow
	motion, which lifts while it is).
]=]
function BlasterController:updateAiming()
	self.viewModelController:setAiming(self.aimHeld and self.equipped and not self.reloading)
	self:holdFirstPerson(self.aimHeld and self.equipped)
	player:SetAttribute(AIM_HELD_ATTRIBUTE, if self.aimHeld and self.equipped then true else nil)
	-- A touch screen's aim button lit while aimed (TouchInputController)
	self.touchInputController:setAimShown(self.aimHeld and self.equipped)
end

--[=[
	The camera in first person while the aim is held: from over the shoulder it
	goes in to look down the sights, and once the aim is let go, back out to the
	zoom it had. Held there by LockFirstPerson, so no scroll takes it out
	meanwhile; what the camera was doing before is remembered rather than
	assumed.

	One hold for every blaster, the Tesla gun's included, as there is one
	camera: a blaster drawn with the button still down takes over the hold of
	the one put away for it, whichever of the two hears of it first, rather
	than putting the camera out and back in.
]=]
function BlasterController:holdFirstPerson(hold: boolean)
	local held = firstPersonHold
	if not hold then
		if held and held.owner == self then
			firstPersonHold = nil
			player.CameraMode = held.mode
			if held.zoom then
				zoomBackOut(held.zoom)
			end
		end
		return
	end

	if held then
		held.owner = self
		return
	end

	-- How far out it was, measured off the camera itself, since nothing stores
	-- the zoom as a property -- or, aimed again on the way back out, where that
	-- was headed. From first person there is nothing to put back.
	local zoom = nil
	if zoomedBack and os.clock() - zoomedBack.at < REAIM_TIME then
		zoom = zoomedBack.distance
	elseif isThirdPerson() then
		zoom = (camera.CFrame.Position - camera.Focus.Position).Magnitude
	end

	firstPersonHold = { owner = self, mode = player.CameraMode, zoom = zoom }
	player.CameraMode = Enum.CameraMode.LockFirstPerson
end

--[=[
	The walk slowed to Constants.ADS_WALK_SPEED of itself while the gun is up
	at the eye, and given back as it comes down (or is put away).

	WalkSpeed is the server's to set (UpgradeTreeService, BarrelService), and
	what it sets reaches this client over the slowed one: whatever arrives
	while slowed is taken as the speed to slow now, and the one given back.
	Set here only, the server never sees the slowed speed -- the character is
	this client's to move.
]=]
function BlasterController:setAimSlowed(slowed: boolean)
	if slowed == (self.aimSlow ~= nil) then
		return
	end

	if not slowed then
		local slow = self.aimSlow
		self.aimSlow = nil
		slow.connection:Disconnect()
		if slow.humanoid.Parent then
			slow.humanoid.WalkSpeed = slow.base
		end
		return
	end

	local humanoid = self.humanoid
	if not humanoid then
		return
	end

	local slow = { humanoid = humanoid, base = humanoid.WalkSpeed, set = nil :: number?, writing = false }
	local function apply()
		slow.writing = true
		humanoid.WalkSpeed = slow.base * Constants.ADS_WALK_SPEED
		-- As the property keeps it, so this write is known when it comes round
		slow.set = humanoid.WalkSpeed
		slow.writing = false
	end
	slow.connection = humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
		if slow.writing or humanoid.WalkSpeed == slow.set then
			return
		end
		slow.base = humanoid.WalkSpeed
		apply()
	end)
	self.aimSlow = slow
	apply()
end

function BlasterController:recoil()
	-- None on a phone in first person during the cutscene's fight (the user,
	-- 12-11: "remove the recoil of the gun in first person during cutscene
	-- part, for mobile")
	if onTouch() and not isThirdPerson() and shared("OnboardingPhase").isCutscene() then
		return
	end

	local recoilMin = self.blaster:GetAttribute(Constants.RECOIL_MIN_ATTRIBUTE)
	local recoilMax = self.blaster:GetAttribute(Constants.RECOIL_MAX_ATTRIBUTE)

	-- No recoil at all: not even the field-of-view punch CameraRecoiler gives
	-- every kick, which on its own still read as the gun kicking
	if recoilMin == Vector2.zero and recoilMax == Vector2.zero then
		return
	end

	local xDif = recoilMax.X - recoilMin.X
	local yDif = recoilMax.Y - recoilMin.Y
	local x = recoilMin.X + random:NextNumber() * xDif
	local y = recoilMin.Y + random:NextNumber() * yDif

	local recoil = Vector2.new(math.rad(-x), math.rad(y))
	-- Down to ADS_RECOIL of itself as the gun comes up to the eye
	recoil *= 1 + (Constants.ADS_RECOIL - 1) * self.viewModelController.aim

	-- How hard the camera is pulled back to where it was aimed, from the gun's
	-- antiRecoil attribute: the higher, the less a burst climbs and the sooner
	-- it is home (CameraRecoiler). Missing or 0 leaves the camera wherever the
	-- recoil put it.
	CameraRecoiler.recoil(recoil, self.blaster:GetAttribute(Constants.ANTI_RECOIL_ATTRIBUTE))
end

function BlasterController:shoot()
	local spread = self.blaster:GetAttribute(Constants.SPREAD_ATTRIBUTE)
	local raysPerShot = self.blaster:GetAttribute(Constants.RAYS_PER_SHOT_ATTRIBUTE)
	local range = self.blaster:GetAttribute(Constants.RANGE_ATTRIBUTE)
	local rayRadius = self.blaster:GetAttribute(Constants.RAY_RADIUS_ATTRIBUTE)

	self.viewModelController:playShootAnimation()
	self.characterAnimationController:playShootAnimation()
	self:recoil()
	-- The reticle kicks out with the shot (GuiController:kick)
	self.guiController:kick()

	self.ammo -= 1

	self.guiController:setAmmo(self.ammo)

	-- The engine's own synced server clock, the same one the server checks the
	-- stamp against. Not Chrono: until its first sync lands that is this
	-- machine's tick(), which on a live client can be off by hours, and every
	-- shot fired before then was refused.
	local now = Workspace:GetServerTimeNow()
	-- Through the middle of the screen in first person; from the head towards
	-- what the mouse is over in third
	local origin = self.thirdPersonAimController:getOrigin(range)

	local rayDirections = getRayDirections(origin, raysPerShot, math.rad(spread), now)
	for index, direction in rayDirections do
		rayDirections[index] = direction * range
	end

	local rayResults = castRays(player, origin.Position, rayDirections, rayRadius)

	-- On a phone, a bullet that only just missed a zombie goes into it
	-- (snapToZombie)
	if onTouch() then
		for index, rayResult in rayResults do
			if rayResult.taggedHumanoid or taggedNpcFromRay(rayResult.instance) then
				continue
			end
			local snapped, direction = snapToZombie(origin.Position, rayResult.position, range, rayRadius)
			if snapped then
				rayResults[index] = snapped
				rayDirections[index] = direction
			end
		end
	end

	-- Rather than passing the entire table of rayResults to the server, we'll pass the shot origin and a list of tagged humanoids.
	-- The server will then recalculate the ray directions from the origin and validate the tagged humanoids.
	-- Strings are used for the indices since non-contiguous arrays do not get passed over the network correctly.
	-- (This may be non-contiguous in the case of firing a shotgun, where not all of the rays hit a target)
	local tagged = {}

	-- NPCs go in their own list, by network id. They cannot ride in `tagged`:
	-- that is humanoids, and the server checks each one by re-casting against
	-- the world. An NPC has no parts on the server to re-cast against, so it is
	-- reported by id and checked against where the server knows it to be.
	local taggedNpcs = {}

	-- Which of those NPC hits landed on the rig's headshot part, keyed the same way.
	-- Only the client has the model to measure against, so the server takes it
	-- on trust like the hit itself.
	local headshots = {}

	-- A tier II+ gun's kill throws the zombie along the bullet's path, higher
	-- each tier: each one a bullet of this shot went into, told which way it
	-- was going and by which gun (RecentShots)
	local throws = RecentShots.Throws(self.blaster)

	local didTag = false
	for index, rayResult in rayResults do
		if rayResult.taggedHumanoid then
			tagged[tostring(index)] = rayResult.taggedHumanoid
			didTag = true
		else
			-- Only a hit on a tagged mob is worth telling the server about. A ray
			-- that lands on a wall, a defence, or anything else is drawn locally
			-- and goes no further -- there is nothing on the far side that would
			-- know what to do with it, and no reason to spend a packet finding
			-- that out.
			local npcId, npcModel = taggedNpcFromRay(rayResult.instance)
			if npcId then
				taggedNpcs[tostring(index)] = npcId
				if throws then
					RecentShots.Hit(npcId, rayDirections[index], self.blaster)
				end
				if npcModel and isHeadshot(rayResult.instance) then
					headshots[tostring(index)] = true

					-- Marked on the model so the damage number this hit produces,
					-- drawn later off the health drop, knows to draw as a headshot.
					-- The model is this client's own clone, so no one else sees it.
					npcModel:SetAttribute(Constants.HEADSHOT_MARK_ATTRIBUTE, os.clock())
				end
				didTag = true
			end
		end
	end

	if didTag then
		self.guiController:showHitmarker()
	end

	shootEvent:Fire(now, self.blaster, origin, tagged, taggedNpcs, headshots)

	local viewModel = self.viewModelController
	local muzzlePosition = viewModel:getMuzzlePosition()
	viewModel:flashMuzzle(rayResults[1] and rayResults[1].position)
	-- The tracers come out of the muzzle as each frame draws it, not where it
	-- was as the shot was taken -- a frame behind a running player, and
	-- further behind while they fly (laserBeamEffect)
	drawRayResults(muzzlePosition, rayResults, function()
		return viewModel:getMuzzlePosition()
	end)

	-- fire haptic
	self.shootHaptic:Play()
end

--[=[
	One shot, its trouble kept to itself: a shot that throws -- the gun's
	first-person model taken out from under it, say -- is warned of, once, and
	the gun goes on. Thrown inside an automatic burst, it ended the burst with
	`shooting` still set, and the gun never fired again while its screens
	stayed up (the user, 12-07, in the Cutscene place: "i had the UI and didt
	work, i couldnt shoot the zombies").
]=]
function BlasterController:tryShoot()
	local ok, problem = pcall(self.shoot, self)
	if not ok and not self.shotFailed then
		self.shotFailed = true
		warn("[Blaster] a shot failed:", problem)
	end
end

function BlasterController:startShooting()
	-- If the player tries to shoot without any ammo, reload instead
	if self.ammo == 0 then
		self:reload()
		return
	end

	if not self:canShoot() then
		return
	end

	if self.shooting then
		return
	end

	local fireMode = self.blaster:GetAttribute(Constants.FIRE_MODE_ATTRIBUTE)
	local rateOfFire = self.blaster:GetAttribute(Constants.RATE_OF_FIRE_ATTRIBUTE)

	if fireMode == Constants.FIRE_MODE.SEMI then
		self.shooting = true
		self:tryShoot()
		worldClock.delay(60 / rateOfFire, function()
			self.shooting = false

			if self.ammo == 0 then
				self:reload()
			end
		end)
	elseif fireMode == Constants.FIRE_MODE.AUTO then
		task.spawn(function()
			self.shooting = true
			while self.activated and self:canShoot() do
				self:tryShoot()
				worldClock.wait(60 / rateOfFire)
			end
			self.shooting = false

			if self.ammo == 0 then
				self:reload()
			end
		end)
	end
end

function BlasterController:reload()
	if not self:canReload() then
		return
	end

	local reloadTime = self.blaster:GetAttribute(Constants.RELOAD_TIME_ATTRIBUTE)
	local magazineSize = self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)

	self.viewModelController:playReloadAnimation(reloadTime)
	self.characterAnimationController:playReloadAnimation(reloadTime)

	self.reloading = true
	self.guiController:setReloading(self.reloading)
	reloadEvent:Fire(self.blaster)
	self:updateAiming()

	self.reloadTask = worldClock.delay(reloadTime, function()
		-- The pass bought during the reload: endless from here
		self.ammo = if endlessAmmo() then math.huge else magazineSize
		self.reloading = false
		self.reloadTask = nil
		self.guiController:setAmmo(self.ammo)
		self.guiController:setReloading(self.reloading)
		self:updateAiming()
	end)
end

function BlasterController:activate()
	if self.activated then
		return
	end
	-- The click is the hold on what the dot is on, not a shot (clickIsPrompts)
	if BlasterController.clickIsPrompts() then
		return
	end
	self.activated = true
	-- Firing: on a touch screen the aim assist helps the whole time
	self.aimAssistController:setFiring(true)

	self:startShooting()
end

function BlasterController:deactivate()
	if not self.activated then
		return
	end
	self.activated = false
	self.aimAssistController:setFiring(false)
end

function BlasterController:equip()
	if self.equipped then
		return
	end
	-- The humanoid of the character drawing it, first: shooting needs it
	-- (canShoot). Taken last, as it was, anything throwing on the way there
	-- left the gun drawn and its screens up with no humanoid -- a gun that
	-- would never shoot. Drawn by no character, it stays put away.
	local holder = self.blaster.Parent
	local humanoid = holder and holder:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	-- The gun out before this one put away first (draw)
	BlasterController.draw(self)
	self.equipped = true
	self.humanoid = humanoid

	-- The camera is left where it is: scrolled in, the blaster is aimed down the
	-- view model; scrolled out, over the shoulder at the mouse
	-- (ThirdPersonAimController) -- but in to first person while aimed down the
	-- sights (holdFirstPerson).

	-- Resync ammo and reloading values -- endless with the Infinite Ammo pass
	self.ammo = if endlessAmmo() then math.huge else self.blaster:GetAttribute(Constants.AMMO_ATTRIBUTE)
	self.reloading = self.blaster:GetAttribute(Constants.RELOADING_ATTRIBUTE)

	-- Resync aim assist values
	self.range = self.blaster:GetAttribute(Constants.AIM_ASSIST_RANGE_ATTRIBUTE)
	self.fov = self.blaster:GetAttribute(Constants.AIM_ASSIST_FOV_ATTRIBUTE)
	self.friction = self.blaster:GetAttribute(Constants.AIM_ASSIST_FRICTION_STRENGTH_ATTRIBUTE)
	self.tracking = self.blaster:GetAttribute(Constants.AIM_ASSIST_TRACKING_STRENGTH_ATTRIBUTE)
	self.centering = self.blaster:GetAttribute(Constants.AIM_ASSIST_TRACKING_STRENGTH_ATTRIBUTE)

	-- Set up the Aim Assist Controller. It helps a touch screen (and a gamepad)
	-- aim, never the mouse: at the zombies (their models' NPC tag) and never at
	-- another player -- everyone is on the same side -- nor at a zombie going
	-- down. On a touch screen stronger than the gun asks, at the least
	-- Constants.AIM_ASSIST_TOUCH_*: a phone's auto aim (the user, 11-14).
	local fov, tracking, centering = self.fov, self.tracking, self.centering
	local closest = Constants.AIM_ASSIST_MIN_RANGE
	if UserInputService.TouchEnabled then
		fov = math.max(fov or 0, Constants.AIM_ASSIST_TOUCH_FOV)
		tracking = math.max(tracking or 0, Constants.AIM_ASSIST_TOUCH_TRACKING)
		centering = math.max(centering or 0, Constants.AIM_ASSIST_TOUCH_CENTERING)
		closest = Constants.AIM_ASSIST_TOUCH_MIN_RANGE
	end
	self.aimAssistController:setSubject(Workspace.CurrentCamera)
	self.aimAssistController:setRange(self.range)
	self.aimAssistController:setFieldOfView(fov)
	self.aimAssistController:addTargetTag(Constants.AIM_ASSIST_TARGET_TAG)
	self.aimAssistController:addTargetTag(NetworkSettings.NPC_TAG)
	self.aimAssistController:removePlayerTargets()
	self.aimAssistController:setTargetFilter(aliveTarget)
	self.aimAssistController:setMethodStrength(AimAssistEnum.AimAssistMethod.Friction, self.friction)
	self.aimAssistController:setMethodStrength(AimAssistEnum.AimAssistMethod.Tracking, tracking)
	self.aimAssistController:setMethodStrength(AimAssistEnum.AimAssistMethod.Centering, centering)
	self.aimAssistController:setEasingFunc(
		AimAssistEnum.AimAssistEasingAttribute.Distance,
		function(distance: number): number
			if distance < closest then
				return 0
			else
				return 1
			end
		end
	)
	self.aimAssistController:setDebug(false)

	-- Enable Aim Assist -- never on a phone, where a bullet that only just
	-- misses a zombie goes into it instead (snapToZombie)
	if not onTouch() then
		self.aimAssistController:enable()
	end

	-- Enable view model
	self.viewModelController:enable()

	-- Enable GUI
	self.guiController:setAmmo(self.ammo)
	self.guiController:setReloading(self.reloading)
	self.guiController:enable()

	-- Enable touch input controller
	self.touchInputController:enable()

	-- Enable character animations
	self.characterAnimationController:enable()

	-- Enable third person aiming
	self.thirdPersonAimController:enable()

	-- Aimed straight away if the button was already down as it came out
	self:updateAiming()
end

function BlasterController:unequip()
	if not self.equipped then
		return
	end
	self.equipped = false
	BlasterController.holster(self)

	-- Force deactivate the blaster when unequipping it
	self:deactivate()

	-- If the blaster is being reloaded, stop it
	if self.reloadTask then
		task.cancel(self.reloadTask)
		self.reloadTask = nil
	end

	-- Put away, it is aimed no more -- and an aim a touch screen's button
	-- toggled on is let go of, so the next one drawn comes out unaimed (a held
	-- right click lets go on its own)
	if self.aimToggled then
		self.aimToggled = false
		self.aimHeld = false
	end
	self:updateAiming()

	-- Disable Aim Assist debug UI
	self.aimAssistController:setDebug(false)
	-- Disable Aim Assist
	self.aimAssistController:disable()

	-- Disable view model
	self.viewModelController:disable()

	-- Disable GUI
	self.guiController:disable()

	-- Disable touch input controller
	self.touchInputController:disable()

	-- Disable character animations
	self.characterAnimationController:disable()

	-- Disable third person aiming
	self.thirdPersonAimController:disable()
end

function BlasterController:initialize()
	-- The Infinite Ammo pass, now and if it is bought while playing
	self:refreshEndless()
	table.insert(
		self.connections,
		player:GetAttributeChangedSignal(InfiniteAmmoPassConfig.Attribute):Connect(function()
			self:refreshEndless()
		end)
	)

	table.insert(
		self.connections,
		self.blaster.Equipped:Connect(function()
			self:equip()
		end)
	)
	table.insert(
		self.connections,
		self.blaster.Unequipped:Connect(function()
			self:unequip()
		end)
	)
	table.insert(
		self.connections,
		self.blaster.Activated:Connect(function()
			self:activate()
		end)
	)
	table.insert(
		self.connections,
		self.blaster.Deactivated:Connect(function()
			self:deactivate()
		end)
	)
	table.insert(
		self.connections,
		UserInputService.InputBegan:Connect(function(inputObject: InputObject, processed: boolean)
			if processed then
				return
			end

			if
				inputObject.KeyCode == Constants.KEYBOARD_RELOAD_KEY_CODE
				or inputObject.KeyCode == Constants.GAMEPAD_RELOAD_KEY_CODE
			then
				self:reload()
			end

			-- Aiming down the sights, held -- from first person only (aimAllowed)
			if
				(
					inputObject.UserInputType == Constants.ADS_MOUSE_BUTTON
					or inputObject.KeyCode == Constants.ADS_GAMEPAD_KEY
				) and aimAllowed()
			then
				self.aimHeld = true
				self:updateAiming()
			end
		end)
	)

	-- Let go wherever it is let go, a menu included
	table.insert(
		self.connections,
		UserInputService.InputEnded:Connect(function(inputObject: InputObject)
			if
				inputObject.UserInputType == Constants.ADS_MOUSE_BUTTON
				or inputObject.KeyCode == Constants.ADS_GAMEPAD_KEY
			then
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
		UserInputService.InputChanged:Connect(function(inputObject: InputObject, _)
			if
				inputObject.UserInputType == Enum.UserInputType.Gamepad1
				and (inputObject.KeyCode == Enum.KeyCode.Thumbstick1 or inputObject.KeyCode == Enum.KeyCode.Thumbstick2)
			then
				self.aimAssistController:updateGamepadEligibility(inputObject.KeyCode, inputObject.Position)
			end
		end)
	)

	table.insert(
		self.connections,
		UserInputService.TouchPan:Connect(function()
			self.aimAssistController:updateTouchEligibility()
		end)
	)

	self.touchInputController:setReloadCallback(function()
		self:reload()
	end)
	-- A touch screen has no right click: its aim button toggles the aim -- from
	-- either view, unlike the right click (the user, 11-21: "on phones
	-- pressing aim button should aim, no matter that you are third person").
	-- Zoomed out, the camera goes in to look down the sights and back out to
	-- its zoom once let go (holdFirstPerson).
	self.touchInputController:setAimCallback(function()
		self.aimHeld = not self.aimHeld
		self.aimToggled = self.aimHeld
		self:updateAiming()
	end)
end

function BlasterController:destroy()
	-- Once: the tool's own script and the gun keeper (BlasterUiController) may
	-- both see the tool go
	if self.destroyed then
		return
	end
	self.destroyed = true
	controllers[self] = nil
	if byTool[self.blaster] == self then
		byTool[self.blaster] = nil
	end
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
BlasterController.shoot = Profiler.wrap("Blaster.Shoot", BlasterController.shoot)

-- Taking the gun out, for the debug profiler
BlasterController.equip = Profiler.wrap("Blaster.Equip", BlasterController.equip)

-- Setting the gun up as it is handed out, for the debug profiler: what runs
-- straight through, not the wait for its parts before it (new)
BlasterController._new = Profiler.wrap("Blaster.New", BlasterController._new)

return BlasterController
