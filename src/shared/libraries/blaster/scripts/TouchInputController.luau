local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Constants = shared("Constants")
local Profiler = shared("Profiler")
local InputCategorizer = shared("InputCategorizer")
local disconnectAndClear = shared("disconnectAndClear")

local player = Players.LocalPlayer
local playerGui = player.PlayerGui
-- Was a child of this ModuleScript in the library as shipped
local touchGuiTemplate = ReplicatedStorage.Assets.Blaster.Ui.BlasterTouchGui

local TouchInputController = {}
TouchInputController.__index = TouchInputController

-- The aim-down-sights button a touch screen has no right click for: made from
-- the Reload button (its look), just over the Shoot button -- clear of Reload
-- and of Roblox's jump button at a phone's scale too -- with a crosshair drawn
-- on it in place of the reload arrows. A tap aims, another lets go
-- (setAimCallback); lit while aimed (setAimShown).
local AIM_POSITION = UDim2.new(0, 0, -0.08, 0)
local AIM_ICON = Color3.fromRGB(255, 255, 255)
local AIM_ICON_ON = Color3.fromRGB(255, 214, 110)
local AIM_BACKGROUND, AIM_BACKGROUND_ON = 0.5, 0.25

local function makeAimButton(buttons: Instance): GuiButton?
	local template = buttons:FindFirstChild("ReloadButton")
	if not (template and template:IsA("GuiButton")) then
		return nil
	end
	local button = template:Clone()
	button.Name = "AimButton"
	button.Position = AIM_POSITION
	local oldIcon = button:FindFirstChild("IconLabel")
	if oldIcon then
		oldIcon:Destroy()
	end
	-- The crosshair: a ring, and a tick into it from each side
	local icon = Instance.new("Frame")
	icon.Name = "IconLabel"
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.Size = UDim2.fromScale(0.56, 0.56)
	icon.BackgroundTransparency = 1
	icon.Parent = button
	local ring = Instance.new("Frame")
	ring.Name = "Ring"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(0.62, 0.62)
	ring.BackgroundTransparency = 1
	ring.Parent = icon
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = ring
	local stroke = Instance.new("UIStroke")
	stroke.Name = "Stroke"
	stroke.Color = AIM_ICON
	stroke.Thickness = 3
	stroke.Transparency = 0.25
	stroke.Parent = ring
	for _, spot in { { 0.5, 0, 0.1, 0.3 }, { 0.5, 1, 0.1, 0.3 }, { 0, 0.5, 0.3, 0.1 }, { 1, 0.5, 0.3, 0.1 } } do
		local tick = Instance.new("Frame")
		tick.Name = "Tick"
		tick.AnchorPoint = Vector2.new(spot[1], spot[2])
		tick.Position = UDim2.fromScale(spot[1], spot[2])
		tick.Size = UDim2.fromScale(spot[3], spot[4])
		tick.BackgroundColor3 = AIM_ICON
		tick.BackgroundTransparency = 0.25
		tick.BorderSizePixel = 0
		tick.Parent = icon
	end
	button.Parent = buttons
	return button
end

function TouchInputController.new(blaster: Tool)
	local touchGui = touchGuiTemplate:Clone()
	-- Shown only while the blaster is drawn, so UIController leaves it alone
	touchGui:SetAttribute("ManualEnable", true)
	touchGui.Enabled = false
	touchGui.Parent = playerGui
	makeAimButton(touchGui:WaitForChild("Buttons"))

	local self = {
		blaster = blaster,
		gui = touchGui,
		enabled = false,
		connections = {},
	}
	setmetatable(self, TouchInputController)
	return self
end

function TouchInputController:updateScale()
	-- Update UI size. This is the same logic used by the default touch controls
	local minScreenSize = math.min(self.gui.AbsoluteSize.X, self.gui.AbsoluteSize.Y)
	local isSmallScreen = minScreenSize < Constants.UI_SMALL_SCREEN_THRESHOLD
	self.gui.UIScale.Scale = if isSmallScreen then Constants.UI_SMALL_SCREEN_SCALE else 1
end

function TouchInputController:enableTouchInput()
	self.gui.Enabled = true
	-- Since we're going to be manually activating the blaster with a gui button, we disable the default tool activation
	self.blaster.ManualActivationOnly = true
end

function TouchInputController:disableTouchInput()
	self.gui.Enabled = false
	self.blaster.ManualActivationOnly = false
end

function TouchInputController:onReloadButtonInput(inputObject: InputObject)
	if inputObject.UserInputType ~= Enum.UserInputType.Touch then
		return
	end

	if self.reloadCallback then
		self.reloadCallback()
	end
end

function TouchInputController:onShootButtonInput(inputObject: InputObject)
	if inputObject.UserInputType ~= Enum.UserInputType.Touch then
		return
	end

	-- Save this inputObject as the current object being held to shoot. InputObjects are persistent as long
	-- as the user's finger stays down, so we can check later to see if this input has stopped.
	self.shootInputObject = inputObject
	self.blaster:Activate()
end

-- Since the user may swipe off of the shoot button by aiming around, we need to listen to all input ended
-- events in order to check when they actually stop holding the shoot button.
function TouchInputController:onInputEnded(inputObject: InputObject)
	if self.shootInputObject == inputObject then
		self.shootInputObject = nil
		self.blaster:Deactivate()
	end
end

function TouchInputController:setReloadCallback(callback: () -> ())
	self.reloadCallback = callback
end

-- The aim button tapped (a toggle: the gun keeps its own aimed state)
function TouchInputController:setAimCallback(callback: () -> ())
	self.aimCallback = callback
end

-- The aim button lit while the gun is aimed, dark while it is not -- looked
-- for, not indexed: with the screen taken out from under the gun there are
-- no Buttons, and putting the gun away would throw here, before the rest of
-- it was put away (ThirdPersonAimController's drawnAims)
function TouchInputController:setAimShown(on: boolean)
	local buttons = self.gui:FindFirstChild("Buttons")
	local button = buttons and buttons:FindFirstChild("AimButton")
	if not button then
		return
	end
	button.BackgroundTransparency = if on then AIM_BACKGROUND_ON else AIM_BACKGROUND
	local color = if on then AIM_ICON_ON else AIM_ICON
	for _, part in button:GetDescendants() do
		if part:IsA("UIStroke") then
			part.Color = color
		elseif part.Name == "Tick" and part:IsA("Frame") then
			part.BackgroundColor3 = color
		end
	end
end

function TouchInputController:enable()
	if self.enabled then
		return
	end

	self.enabled = true

	table.insert(
		self.connections,
		InputCategorizer.lastInputCategoryChanged:Connect(function(lastInputCategory)
			self:onLastInputCategoryChanged(lastInputCategory)
		end)
	)

	table.insert(
		self.connections,
		self.gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			self:updateScale()
		end)
	)

	table.insert(
		self.connections,
		self.gui.Buttons.ShootButton.InputBegan:Connect(function(inputObject: InputObject)
			-- Change events will fire even though we're listening to InputBegan, we need to ignore those
			if inputObject.UserInputState == Enum.UserInputState.Change then
				return
			end
			self:onShootButtonInput(inputObject)
		end)
	)

	table.insert(
		self.connections,
		self.gui.Buttons.ReloadButton.InputBegan:Connect(function(inputObject: InputObject)
			-- Change events will fire even though we're listening to InputBegan, we need to ignore those
			if inputObject.UserInputState == Enum.UserInputState.Change then
				return
			end
			self:onReloadButtonInput(inputObject)
		end)
	)

	local aimButton = self.gui.Buttons:FindFirstChild("AimButton")
	if aimButton then
		table.insert(
			self.connections,
			aimButton.InputBegan:Connect(function(inputObject: InputObject)
				if inputObject.UserInputType ~= Enum.UserInputType.Touch then
					return
				end
				if inputObject.UserInputState ~= Enum.UserInputState.Begin then
					return
				end
				if self.aimCallback then
					self.aimCallback()
				end
			end)
		)
	end

	table.insert(
		self.connections,
		UserInputService.InputEnded:Connect(function(inputObject: InputObject)
			self:onInputEnded(inputObject)
		end)
	)

	local lastInputCategory = InputCategorizer.getLastInputCategory()
	self:onLastInputCategoryChanged(lastInputCategory)
	self:updateScale()
end

function TouchInputController:disable()
	if not self.enabled then
		return
	end

	self.enabled = false
	self:disableTouchInput()
	disconnectAndClear(self.connections)
end

function TouchInputController:onLastInputCategoryChanged(lastInputCategory)
	if lastInputCategory == InputCategorizer.InputCategory.Touch then
		self:enableTouchInput()
	else
		self:disableTouchInput()
	end
end

function TouchInputController:destroy()
	self:disable()
	self.gui:Destroy()
end

-- Its part in taking the gun out, for the debug profiler
TouchInputController.enable = Profiler.wrapInner("Blaster.Equip > touch controls", TouchInputController.enable)

return TouchInputController
