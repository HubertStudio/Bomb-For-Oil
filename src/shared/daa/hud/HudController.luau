--!nonstrict

local UIController = shared("UIController")
local SoundController = shared("SoundController")
local ReplicatedStorage = shared("ReplicatedStorage")
local ButtonsController = shared("ButtonsController") 
local AnimationBasic = shared("AnimationBasic")
local Observers = shared("Observers")
local Players = shared("Players")
local BlurController = shared("BlurController")
local FOVController = shared("FOVController")
local Meteor = shared("Meteor")
local UserInputService = shared("UserInputService")

local LocalPlayer = Players.LocalPlayer

local HudController = {
	Priority = -100,
	_character = nil,
	_lobbyPoint = nil,
	_gunsPoint = nil,
	_bombsPoint = nil,
	_clone = nil,
	_rotationEnabled = false,
}

function HudController:equipToolOnClone(toolName)
	if not self._clone or not toolName then return end

	local toolTemplate = ReplicatedStorage.Assets:FindFirstChild(toolName, true)
	if not toolTemplate then return end
	local tool = toolTemplate:Clone()

	local handle = tool:FindFirstChild("Handle")
	local rightHand = self._clone:FindFirstChild("RightHand")
	if not handle or not rightHand then return end

	-- Silenced before it is parented anywhere.
	--
	-- This clone is scenery: a tool held by a mannequin so the player can see
	-- what they are looking at. It still carries the real tool's scripts though,
	-- and parenting a Tool into a model with a Humanoid fires Equipped -- so the
	-- copy in the display case runs the blaster's controller, builds a view model
	-- and switches on the live HUD as if the player had drawn it.
	for _, descendant in tool:GetDescendants() do
		if descendant:IsA("BaseScript") then
			descendant.Enabled = false
		end
	end

	tool.Parent = self._clone

	local motor = Instance.new("Motor6D")
	motor.Name = "RightGrip"
	motor.Part0 = rightHand
	motor.Part1 = handle
	motor.C0 = CFrame.new(0, 0, -0.5)
	motor.Parent = rightHand
end

function HudController:unequipToolOnClone()

	if not self._clone then return  end

	local rightHand = self._clone:FindFirstChild("RightHand")
	if rightHand then
		local motor = rightHand:FindFirstChild("RightGrip")
		if motor then
			motor.Part1.Parent:Destroy()
			motor:Destroy()
		end
	end
end

function HudController:loadWall()
    self._shopModel = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Shop"):WaitForChild("ForUi")
    self._shopModel.Parent = workspace

    if not self._character then return end
    self._character.Archivable = true
    self._clone = self._character:Clone()
    self._character.Archivable = false
    local humanoid = self._clone:FindFirstChildOfClass("Humanoid")
	if humanoid then humanoid:Destroy() end
    self._clone.Parent = workspace
	
    local primary = self._shopModel.PrimaryPart
    if primary then
        self._clone:PivotTo(CFrame.new(primary.Position) * CFrame.new(0, self._clone:GetExtentsSize().Y / 2, 0))
    end
	local weld = Instance.new("WeldConstraint", self._clone)
	weld.Part0 = self._clone.PrimaryPart 
	weld.Part1 = primary

	
end

function HudController:loadAssetsPoints()
	local pointsFolder = workspace:WaitForChild("Points", 5)

	if pointsFolder then
		self._lobbyPoint = pointsFolder:WaitForChild("Lobby", 5)
		self._bombsPoint = pointsFolder:WaitForChild("Bombs", 5)
		self._gunsPoint = pointsFolder:WaitForChild("Guns", 5)
	end
end

function HudController:enableRotation()
	self._rotationEnabled = true
end

function HudController:disableRotation()
	self._rotationEnabled = false
end

function HudController:setupModelRotation()
	local dragging = false
	local lastX = 0

	local function isPointerDown(input)
		return input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
	end

	local function isPointerMove(input)
		return input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch
	end

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if not self._rotationEnabled or gameProcessed then return end
		if isPointerDown(input) then
			dragging = true
			lastX = input.Position.X
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if isPointerDown(input) then
			dragging = false
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if not dragging or not self._rotationEnabled then return end
		if isPointerMove(input) then
			local delta = input.Position.X - lastX
			lastX = input.Position.X
			local primary = self._shopModel and self._shopModel.PrimaryPart
			if primary then
				primary.CFrame = primary.CFrame * CFrame.Angles(math.rad(-delta * 0.5),0 , 0)
			end
		end
	end)
end

function HudController:setupCameraBehindCharacter()
	if not self._character then
		return
	end

	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local root = self._character:FindFirstChild("HumanoidRootPart")
	if root then
		camera.CFrame = root.CFrame * CFrame.new(0, 6, 12)
	end
	camera.CameraType = Enum.CameraType.Custom
end

function HudController:onInit()
	
	

	
end

function HudController:onStart()


	UIController:Preload()
	--SoundController:Preload()
	UIController:Init()
	BlurController:Init()
    FOVController:Init()

	UIController:Start()

	self:loadAssetsPoints()

	Observers.observeCharacter(function(player, character)
		if player == LocalPlayer then
			self._character = character
			self:loadWall()
		end
	end)

	local hud = UIController:GetUI("Hud")
	local shop = UIController:GetUI("Shop")
	local friends = UIController:GetUI("Friends")
	local buttonGuns = hud.Hud.Guns
	local buttonBombs = hud.Hud.Bombs
	local buttonLobby = hud.Hud.Lobby

	local store = hud.Buttons.Right.Store
	local friendsButton = hud.Buttons.Right.Friends
	hud.Visible = true
	self:setupModelRotation()
	ButtonsController:AnimateUIButton(buttonGuns, AnimationBasic)
	ButtonsController:AnimateUIButton(friendsButton, AnimationBasic)
	ButtonsController:AnimateUIButton(store, AnimationBasic)
	ButtonsController:AnimateUIButton(buttonBombs, AnimationBasic)
	ButtonsController:AnimateUIButton(buttonLobby, AnimationBasic)

	-- The menu a button toggles, opening or closing as it now is
	local function menuSound(menu: GuiObject)
		SoundController:Play(if menu.Visible then "MenuOpen" else "MenuClose", nil, { gap = 0.1 })
	end

	store.MouseButton1Down:Connect(function()
		shop.Visible = not shop.Visible
		friends.Visible = false
		menuSound(shop)
	end)

	friendsButton.MouseButton1Down:Connect(function()
		friends.Visible = not friends.Visible
		shop.Visible = false
		menuSound(friends)
	end)
	
	buttonGuns.Activated:Connect(function()
		--print("merge guns")
		--hud.Visible = false
		--GunsHud.Visible = true
		if self._character then
			self._character:PivotTo(self._gunsPoint:GetPivot())
			self:setupCameraBehindCharacter()
		end
	end)
	buttonBombs.Activated:Connect(function()
		--print("merge guns")
		--hud.Visiif self._character thenble = false
		--BombsHud.Visible = true
		if self._character then
			self._character:PivotTo(self._bombsPoint:GetPivot())
			self:setupCameraBehindCharacter()
		end
	end)
	buttonLobby.Activated:Connect(function()
		if self._character then
			self._character:PivotTo(self._lobbyPoint:GetPivot())
			self:setupCameraBehindCharacter()
		end
	end)

	Meteor:Subscribe("EquipToolOnClone", function(tool) 
		self:unequipToolOnClone()
		self:equipToolOnClone(tool)
	end)
	Meteor:Subscribe("UnequipToolOnClone", function(tool) 
		self:unequipToolOnClone()
	end)
	Meteor:Subscribe("EnableRotation", function(flag)
		if flag then 
			self:enableRotation()
		else
			self:disableRotation()
		end
	end)
end

return HudController
