--!nonstrict

--[=[
	The client-side half of Realism that used to want a server script: what
	RealismController needs set up around it, done on the client.

	  - Tags every player's Humanoid with RealismHook, here on the client, so
	    RealismController mounts the look angles and footstep sounds on it.
	  - Decides the look angles a character is allowed: the camera's, clamped
	    to the -1..1 range, while they have a blaster equipped; straight ahead
	    (0, 0) otherwise, so the head and arms only follow the aim with a
	    blaster out.
	Look angles are never sent anywhere: they stay on this client, so each
	player sees only their own.
]=]

local CollectionService = game:GetService("CollectionService")
local Profiler = shared("Profiler")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Constants = shared("Constants")
local isThirdPerson = shared("isThirdPerson")
local zoomCameraTo = shared("zoomCameraTo")

local BIND_TAG = "RealismHook"

-- The local player's own arms (R6), hidden on their screen while a blaster is
-- out -- the blaster's view model has arms of its own
local ARM_NAMES = { "Left Arm", "Right Arm" }

-- The blaster's view-model arms, and the character limb each one copies
local VIEW_MODEL_ARMS = {
	LeftArm = "Left Arm",
	RightArm = "Right Arm",
}

-- The copy of the character's arms put inside a view model
local DRESSED_RIG_NAME = "RealismArms"

local RealismHelper = {
	BindTag = BIND_TAG,
}

-- Look angles are -1..1 dot products; anything else is not an angle at all
function RealismHelper:CleanAngle(value: any): number?
	if type(value) ~= "number" or value ~= value then
		return nil
	end
	return math.clamp(value, -1, 1)
end

-- A blaster in hand: an equipped Tool carrying the blaster's ammo attribute
function RealismHelper:IsBlasterEquipped(character: Model?): boolean
	if not character then
		return false
	end
	local tool = character:FindFirstChildOfClass("Tool")
	return tool ~= nil and tool:GetAttribute(Constants.AMMO_ATTRIBUTE) ~= nil
end

-- Alive, with health left: what a body has to be to look anywhere
local function isAlive(character: Model?): boolean
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

--[=[
	The look angles `character` gets to show: clamped while a blaster is
	equipped, straight ahead otherwise -- and on a dead body, whatever is
	still in its hand.

	Dead, the body lies as the death pose has it (DeathPoseController), and
	the camera follows it by the head (Roblox's camera does, for a dead
	humanoid). Still turned with the aim there -- torso, head and arms -- the
	head moved the camera, the camera moved the aim at the mouse, and the
	aim turned the head again, flipping from side to side as the view came
	round beside the body: the view jittered (the user, 11-21: "when i die,
	there may be a camera jittering").
]=]
function RealismHelper:Filter(character: Model?, pitch: any, yaw: any): (number, number)
	if not self:IsBlasterEquipped(character) or not isAlive(character) then
		return 0, 0
	end
	return self:CleanAngle(pitch) or 0, self:CleanAngle(yaw) or 0
end

--[=[
	Hides the local player's arms on their own screen while a blaster is
	equipped in first person -- the view model has arms of its own -- and shows
	them again once it is put away, or zoomed out to third person, where the
	character's own arms hold the gun.

	LocalTransparencyModifier, so only this player stops seeing them -- everyone
	else still sees the arms. Set every frame rather than once, since Roblox's
	camera scripts write the same property while in first person.
]=]
function RealismHelper:HideArmsWithBlaster()
	local LocalPlayer = Players.LocalPlayer
	local hidden = false

	local function setArms(character: Model?, modifier: number)
		if not character then
			return
		end
		for _, name in ARM_NAMES do
			local arm = character:FindFirstChild(name)
			if arm and arm:IsA("BasePart") then
				arm.LocalTransparencyModifier = modifier
			end
		end
	end

	RunService.RenderStepped:Connect(Profiler.wrap("Realism", function()
		local character = LocalPlayer.Character

		if self:IsBlasterEquipped(character) and not isThirdPerson() then
			setArms(character, 1)
			hidden = true
		elseif hidden then
			-- Put away: back once, then left to the camera scripts again
			setArms(character, 0)
			hidden = false
		end
	end))
end

-- How to turn a part so its longest side is its Y, the way an R6 limb's is:
-- clothing is laid on a limb by that axis, whichever way the view model's arm
-- was built
local function limbRotation(size: Vector3): (CFrame, Vector3)
	if size.X >= size.Y and size.X >= size.Z then
		return CFrame.Angles(0, 0, math.pi / 2), Vector3.new(size.Y, size.X, size.Z)
	elseif size.Z >= size.X and size.Z >= size.Y then
		return CFrame.Angles(math.pi / 2, 0, 0), Vector3.new(size.X, size.Z, size.Y)
	end
	return CFrame.identity, size
end

--[=[
	Gives a blaster's view model the local player's own arms: skin colour and
	the Shirt they are wearing.

	Clothing only draws on parts named "Left Arm" / "Right Arm" inside a model
	with a Humanoid -- and the view model's arms are LeftArm / RightArm, which
	its animations know them by, so they cannot just be renamed. Instead each
	gets a stand-in limb, the same size and welded to it so it follows every
	animation, inside a small rig of its own with a Humanoid and a copy of the
	Shirt. The view model's own arms are hidden behind them.

	Rebuilt each time, so a change of shirt or a new character shows up on the
	next equip.
]=]
function RealismHelper:DressViewModel(viewModel: Model)
	local character = Players.LocalPlayer.Character
	if not character then
		return
	end

	local old = viewModel:FindFirstChild(DRESSED_RIG_NAME)
	if old then
		old:Destroy()
	end

	local rig = Instance.new("Model")
	rig.Name = DRESSED_RIG_NAME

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

	local dressed = 0
	for armName, limbName in VIEW_MODEL_ARMS do
		local arm = viewModel:FindFirstChild(armName, true)
		if not (arm and arm:IsA("BasePart")) then
			continue
		end

		local limb = character:FindFirstChild(limbName)
		local rotation, size = limbRotation(arm.Size)

		local standIn = Instance.new("Part")
		standIn.Name = limbName
		standIn.Size = size
		standIn.CFrame = arm.CFrame * rotation
		standIn.Color = if limb and limb:IsA("BasePart") then limb.Color else arm.Color
		standIn.Material = Enum.Material.SmoothPlastic
		standIn.Anchored = false
		standIn.Massless = true
		standIn.CanCollide = false
		standIn.CanQuery = false
		standIn.CanTouch = false
		standIn.CastShadow = false
		standIn.Parent = rig

		local weld = Instance.new("WeldConstraint")
		weld.Part0 = arm
		weld.Part1 = standIn
		weld.Parent = standIn

		-- The view model's own arm, and anything drawn on it, out of sight
		arm.LocalTransparencyModifier = 1
		for _, child in arm:GetDescendants() do
			if child:IsA("Decal") or child:IsA("Texture") or child:IsA("BasePart") then
				child.LocalTransparencyModifier = 1
			end
		end

		dressed += 1
	end

	if dressed == 0 then
		rig:Destroy()
		return
	end
	rig.Parent = viewModel
end

--[=[
	Dresses each blaster view model as it is brought out. The blaster's view
	model is a clone of one in ReplicatedStorage.Assets.Blaster.ViewModels,
	parented to Workspace when the blaster is equipped.
]=]
function RealismHelper:DressViewModelsOnEquip()
	local assets = ReplicatedStorage:WaitForChild("Assets", 10)
	local blaster = assets and assets:WaitForChild("Blaster", 10)
	local templates = blaster and blaster:WaitForChild("ViewModels", 10)
	if not templates then
		warn("[RealismHelper] no ReplicatedStorage.Assets.Blaster.ViewModels -- view model arms left as they are")
		return
	end

	workspace.ChildAdded:Connect(function(child)
		if child:IsA("Model") and templates:FindFirstChild(child.Name) then
			self:DressViewModel(child)
		end
	end)
end

--[=[
	Clears away any blaster view model left in the world when the local
	character dies, is removed, or a new one spawns -- a revive or a rebuild.

	The blaster's own cleanup runs from the Tool's LocalScript, which dies with
	the Tool: its connections go with it, and the stand-in it leans on
	(DestructionHandler) can miss its instructions. When that happens the view
	model of a blaster that no longer exists stays in Workspace, frozen where
	the camera last was, in front of the next life's. This runs from here,
	which outlives every character.

	None of these moments can have a live blaster out -- a new character's
	blaster brings its own view model when it is equipped -- but one: as this
	starts, with the game's client, a slow phone can have the gun drawn
	already, and taking its view model then left the gun in the hands unseen,
	its screens up and its shots failing (the user, 12-07). So as a life
	starts, a drawn gun's is spared (inUse). Taken out of the world rather than
	destroyed, so a late cleanup of the old controller -- which reparents its
	model -- does not throw on a destroyed one.
]=]
function RealismHelper:ClearViewModelsOnRespawn()
	local assets = ReplicatedStorage:WaitForChild("Assets", 10)
	local blaster = assets and assets:WaitForChild("Blaster", 10)
	local templates = blaster and blaster:WaitForChild("ViewModels", 10)
	if not templates then
		return
	end

	local player = Players.LocalPlayer

	-- Whether `model` is the view model of a gun drawn in this life's hands
	-- right now
	local function inUse(model: Instance): boolean
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not (humanoid and humanoid.Health > 0) then
			return false
		end
		for _, name in { "BlasterController", "TeslaGunController" } do
			local ok, list = pcall(function()
				return shared(name).all()
			end)
			if ok and type(list) == "table" then
				for _, controller in list do
					local view = controller.viewModelController
					local tool = controller.blaster
					if view and view.model == model and view.enabled and tool and tool.Parent == character then
						return true
					end
				end
			end
		end
		return false
	end

	-- `spare`: all but a drawn gun's (inUse)
	local function clear(spare: boolean?)
		for _, child in workspace:GetChildren() do
			if child:IsA("Model") and templates:FindFirstChild(child.Name) and not (spare and inUse(child)) then
				child.Parent = nil
			end
		end
	end

	local function watch(character: Model)
		clear(true)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			humanoid.Died:Connect(function()
				clear()
			end)
		end
	end

	player.CharacterAdded:Connect(watch)
	player.CharacterRemoving:Connect(function()
		clear()
	end)
	if player.Character then
		task.spawn(watch, player.Character)
	end
end

--[=[
	The camera outside a blaster: starts in third person (the user, 11-20:
	"start as third person instead of first person"), but free to scroll in
	to first person and back out again. A blaster -- the Tesla gun too, since
	11-21 -- aims from either view, and holds it in first person only while
	aimed down the sights (BlasterController:holdFirstPerson), putting back
	the mode it found -- this one -- as the aim is let go.

	Set on the Player, so it holds across respawns. Each new character starts
	looking from third person again, START_ZOOM back -- Roblox's own first
	distance, where the joining intro ends too (SpawnIntroController) --
	through zoomCameraTo, which a gun put away as the last life goes (a
	revive's) may be zooming at the same moment.

	Whatever held the last life in first person is let go here too. An aim
	holds LockFirstPerson until the gun's own cleanup lets go, and that
	cleanup can miss (ClearViewModelsOnRespawn). When it does, the new life
	would stay locked in first person, and the next aim would take that lock
	as the mode to go back to. No tool of the new character is out yet, so
	nothing else can be holding it.
]=]
local START_ZOOM = 12.5
local ZOOM_SETTLE_TIME = 0.1
-- How far out the scroll goes when the place itself allows no further than
-- first person (StarterPlayer's CameraMaxZoomDistance left at the old lock)
local FIRST_PERSON_LOCK = 0.5
local THIRD_PERSON_MAX_ZOOM = 25

function RealismHelper:SetupCamera()
	local player = Players.LocalPlayer
	player.CameraMode = Enum.CameraMode.Classic

	if player.CameraMaxZoomDistance <= FIRST_PERSON_LOCK then
		player.CameraMaxZoomDistance = THIRD_PERSON_MAX_ZOOM
	end

	local function startInThirdPerson()
		player.CameraMode = Enum.CameraMode.Classic
		zoomCameraTo(START_ZOOM, ZOOM_SETTLE_TIME)
	end

	player.CharacterAdded:Connect(startInThirdPerson)
	if player.Character then
		startInThirdPerson()
	end
end

--[=[
	Tags every player's Humanoid, now and on every spawn. A tag added on the
	client stays on the client, which is all RealismController listens to.
]=]
function RealismHelper:TagCharacters()
	local function tagCharacter(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid then
			CollectionService:AddTag(humanoid, BIND_TAG)
		end
	end

	local function watchPlayer(player: Player)
		player.CharacterAdded:Connect(tagCharacter)
		if player.Character then
			task.spawn(tagCharacter, player.Character)
		end
	end

	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
end

return RealismHelper
