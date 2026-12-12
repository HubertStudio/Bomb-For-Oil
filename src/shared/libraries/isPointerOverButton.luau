--!nonstrict

--[=[
	Whether the mouse is over something on the screen that can be clicked: a
	button or a text box, shown, in a ScreenGui that is up.

	Third person with a blaster out uses this to hand the pointer back from the
	reticle to the aiming dot while the mouse is on the UI (GuiController,
	DotController) -- a crosshair over a button reads as a shot, not a click.

	No mouse, no pointer: always false on a touch screen.

	Asked by more than one thing every frame, so the answer is kept for the
	frame it was worked out in rather than walking the GUI twice.
]=]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer

-- Counts frames, so an answer can be known to belong to this one
local frame = 0
if RunService:IsClient() then
	RunService.PreRender:Connect(function()
		frame += 1
	end)
end

local lastAt = -1
local lastAnswer = false

-- Shown all the way up: itself and every GuiObject above it Visible, under a
-- ScreenGui that is Enabled
local function isShown(object: GuiObject): boolean
	local current: Instance? = object
	while current do
		if current:IsA("GuiObject") then
			if not current.Visible then
				return false
			end
		elseif current:IsA("LayerCollector") then
			return current.Enabled
		end
		current = current.Parent
	end
	return false
end

local function isPointerOverButton(): boolean
	if frame == lastAt then
		return lastAnswer
	end
	lastAt = frame

	lastAnswer = false
	if not UserInputService.MouseEnabled then
		return false
	end
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return false
	end

	-- Measured below the top bar, where the mouse's own location is not
	local mouse = UserInputService:GetMouseLocation() - GuiService:GetGuiInset()
	for _, object in playerGui:GetGuiObjectsAtPosition(mouse.X, mouse.Y) do
		if (object:IsA("GuiButton") or object:IsA("TextBox")) and isShown(object) then
			lastAnswer = true
			break
		end
	end
	return lastAnswer
end

return isPointerOverButton
