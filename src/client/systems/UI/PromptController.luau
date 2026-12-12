--!nonstrict

--[=[
	Every proximity prompt in the lobby drawn in our style (the user: "we need a custom style proximity prompt"),
	in place of Roblox's grey one: our static template ReplicatedStorage.UI.Templates.Prompt (made by
	integration/to_replace/make-prompt.luau), a gold key cap tucked over the HUD's riveted wood plate, which says
	what it is (ObjectText) over what pressing does (ActionText).

	Any prompt that appears in the workspace with Roblox's default look is switched to Custom, so Roblox draws
	nothing and this draws ours while it is in reach (PromptShown to PromptHidden). A prompt that is only a
	trigger, meant to be seen by no one, carries the attribute NoPromptUI.

	A prompt left at Roblox's default words (ActionText "Interact", no ObjectText) takes them from its model's
	PromptAction and PromptObject attributes (the build sets them on the lobby's prompt spots).

	The key shows what to press on the device in use: the keyboard key's letter, the gamepad button's picture, or
	a pointing hand on a touch screen, where the whole prompt is the button (as it is for a click with the mouse).
	A hold prompt shades the key and drains the shade as it's held; firing presses the key down.

	It is sized for the screen like the HUD: its design size on a 900 pixel tall screen, in proportion on others.
]=]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local UI = ReplicatedStorage:WaitForChild("UI")
local PixelScale = require(UI:WaitForChild("PixelScale"))
local Sound = require(UI:WaitForChild("Sound"))
local TEMPLATE = UI:WaitForChild("Templates"):WaitForChild("Prompt")

local HIDDEN = "NoPromptUI"

-- Its size: the template's design size on a screen this tall, in proportion on others (within these bounds)
local DESIGN_SCREEN = 900
local MIN_SCALE, MAX_SCALE = 0.7, 1.35

-- Coming into reach it pops up from POP_FROM of its size; leaving, it shrinks away
local POP_FROM = 0.6
local POP_IN = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local POP_OUT = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
-- The key going down when it fires, as far as a button's cap travels (a share of the key's height), and back up
local PRESS_TRAVEL = 5 / 74
local PRESS_DOWN = TweenInfo.new(0.05, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local PRESS_UP = TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
-- A hold let go of: the shade back over the key
local HOLD_RESET = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- The words when the prompt has only Action (its Object empty): Action down in the middle of the plate
local ACTION_ALONE_Y = (42 - 14) / 84

local PromptController = {
	_shown = {},
}

-- What the prompt says: its own words, or its model's if it was left at Roblox's default ones
local function wordsOf(prompt: ProximityPrompt): (string, string)
	local action, object = prompt.ActionText, prompt.ObjectText
	local model = prompt:FindFirstAncestorWhichIsA("Model")
	if model then
		if (action == "" or action == "Interact") and model:GetAttribute("PromptAction") then
			action = model:GetAttribute("PromptAction")
		end
		if object == "" and model:GetAttribute("PromptObject") then
			object = model:GetAttribute("PromptObject")
		end
	end
	return action, object
end

-- The template's design size, in proportion to this screen
local function sizeFor(design: Vector2): UDim2
	local camera = workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else DESIGN_SCREEN
	local factor = math.clamp(height / DESIGN_SCREEN, MIN_SCALE, MAX_SCALE)
	return UDim2.fromOffset(math.round(design.X * factor), math.round(design.Y * factor))
end

-- The key: the keyboard key's letter, the gamepad button's picture or the pointing hand
local function drawKey(face: Instance, prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	local letter, icon, tap = face.Letter, face.KeyIcon, face.Tap
	letter.Visible, icon.Visible, tap.Visible = false, false, false
	if inputType == Enum.ProximityPromptInputType.Touch then
		tap.Visible = true
	elseif inputType == Enum.ProximityPromptInputType.Gamepad then
		local image = UserInputService:GetImageForKeyCode(prompt.GamepadKeyCode)
		if image and image ~= "" then
			icon.Image = image
			icon.Visible = true
		else
			letter.Text = string.gsub(prompt.GamepadKeyCode.Name, "^Button", "")
			letter.Visible = true
		end
	else
		local name = UserInputService:GetStringForKeyCode(prompt.KeyboardKeyCode)
		if name == nil or name == "" then
			name = prompt.KeyboardKeyCode.Name
		end
		letter.Text = string.upper(name)
		letter.Visible = true
	end
end

function PromptController:_show(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
	self:_hide(prompt, true)
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return
	end
	local gui = TEMPLATE:Clone()
	local root = gui.Root
	local design = root:GetAttribute("DesignSize") :: Vector2
	gui.Name = "Prompt_" .. prompt.Name
	gui.Size = sizeFor(design)
	gui.Adornee = prompt.Parent
	gui.Parent = playerGui
	PixelScale.watch(gui)

	local connections = {}
	local entry = { gui = gui, connections = connections }
	self._shown[prompt] = entry

	-- The words
	local action, object = wordsOf(prompt)
	root.Action.Text = action
	root.Object.Text = string.upper(object)
	root.Object.Visible = object ~= ""
	if object == "" then
		root.Action.Position = UDim2.fromScale(root.Action.Position.X.Scale, ACTION_ALONE_Y)
	end

	-- The key
	local key = root.Key
	local cap = key.Cap
	local capAt = cap.Position
	drawKey(cap.Face, prompt, inputType)

	-- A hold prompt: the shade drains while it's held
	local hold = cap.Hold
	local holdFull = hold.Size
	hold.Visible = prompt.HoldDuration > 0
	local draining = nil
	table.insert(connections, prompt.PromptButtonHoldBegan:Connect(function()
		if prompt.HoldDuration > 0 then
			draining = TweenService:Create(hold, TweenInfo.new(prompt.HoldDuration, Enum.EasingStyle.Linear), {
				Size = UDim2.fromScale(holdFull.X.Scale, 0),
			})
			draining:Play()
		end
	end))
	table.insert(connections, prompt.PromptButtonHoldEnded:Connect(function()
		if draining then
			draining:Cancel()
			draining = nil
		end
		TweenService:Create(hold, HOLD_RESET, { Size = holdFull }):Play()
	end))

	-- Firing: the key goes down and comes back up
	table.insert(connections, prompt.Triggered:Connect(function()
		Sound.play("press")
		local down = TweenService:Create(cap, PRESS_DOWN, { Position = capAt + UDim2.fromScale(0, PRESS_TRAVEL) })
		down.Completed:Once(function()
			if cap.Parent then
				TweenService:Create(cap, PRESS_UP, { Position = capAt }):Play()
			end
		end)
		down:Play()
	end))

	-- Pressing the prompt itself: a tap, or a click
	local hit = root.Hit
	hit.Visible = prompt.ClickablePrompt
	local holding = false
	table.insert(connections, hit.InputBegan:Connect(function(input)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1 then
			holding = true
			prompt:InputHoldBegin()
		end
	end))
	table.insert(connections, hit.InputEnded:Connect(function(input)
		local kind = input.UserInputType
		if holding and (kind == Enum.UserInputType.Touch or kind == Enum.UserInputType.MouseButton1) then
			holding = false
			prompt:InputHoldEnd()
		end
	end))

	-- Words changed while it's up
	for _, property in { "ActionText", "ObjectText" } do
		table.insert(connections, prompt:GetPropertyChangedSignal(property):Connect(function()
			local a, o = wordsOf(prompt)
			root.Action.Text = a
			root.Object.Text = string.upper(o)
		end))
	end

	-- In with a pop
	local scale = root:FindFirstChildOfClass("UIScale")
	scale.Scale = POP_FROM
	TweenService:Create(scale, POP_IN, { Scale = 1 }):Play()
end

function PromptController:_hide(prompt: ProximityPrompt, now: boolean?)
	local entry = self._shown[prompt]
	if not entry then
		return
	end
	self._shown[prompt] = nil
	for _, connection in entry.connections do
		connection:Disconnect()
	end
	local gui = entry.gui
	local scale = gui:FindFirstChild("Root") and gui.Root:FindFirstChildOfClass("UIScale")
	if now or not scale then
		gui:Destroy()
		return
	end
	local out = TweenService:Create(scale, POP_OUT, { Scale = 0 })
	out.Completed:Once(function()
		gui:Destroy()
	end)
	out:Play()
end

-- A prompt with Roblox's own look switched to ours (unless it's only a trigger)
local function adopt(instance: Instance)
	if instance:IsA("ProximityPrompt") and instance.Style == Enum.ProximityPromptStyle.Default and not instance:GetAttribute(HIDDEN) then
		instance.Style = Enum.ProximityPromptStyle.Custom
	end
end

function PromptController:onInit() end

function PromptController:onStart()
	for _, instance in workspace:GetDescendants() do
		adopt(instance)
	end
	workspace.DescendantAdded:Connect(adopt)

	ProximityPromptService.PromptShown:Connect(function(prompt, inputType)
		if prompt.Style ~= Enum.ProximityPromptStyle.Custom or prompt:GetAttribute(HIDDEN) then
			return
		end
		self:_show(prompt, inputType)
	end)
	ProximityPromptService.PromptHidden:Connect(function(prompt)
		self:_hide(prompt)
	end)
end

return PromptController
