-- Module: UIController
-- Date: 2024-10-16
-- Author: DevCrut

local Import = shared("Import")
local DeviceController = shared("DeviceController")

--------------------------------------------------------------------------------
--// Controller //--
--------------------------------------------------------------------------------

local UIElements = {}

local UIController = {
	_uiStrokes = {},
	_ready = false,
}

function UIController:GetUI(tag: string)
	while not self._ready do
		task.wait()
	end
	return UIElements[tag]
end

function UIController:_waitForUIs()
	while true do
		local map = {}
		for _, element in pairs(Import.StarterGui:GetChildren()) do
			map[element.Name] = 0
		end

		for _, element in pairs(Import.Players.LocalPlayer.PlayerGui:GetChildren()) do
			if map[element.Name] == nil then
				continue
			end
			map[element.Name] += 1
		end

		local invalid = false
		local counter = 0
		for name, count in pairs(map) do
			counter += 1
			if count <= 0 then
				invalid = true
				break
			end
		end
		
		if invalid == true or counter == 0 then
			task.wait()
			continue
		else
			break
		end
	end
end

function UIController:Preload()
	self:_waitForUIs()

	--for _, elem in pairs(Import.StarterGui:GetChildren()) do
	--	elem.Enabled = false
	--	elem.Parent = Import.Players.LocalPlayer.PlayerGui
	--end

	local Player = game.Players.LocalPlayer
	local PlayerGui = Player:WaitForChild("PlayerGui")
	--PlayerGui.ChildAdded:Connect(function(child) -- Prevents Roblox GUI cloning on character added
	--	if child.Name == "UI" and child:GetAttribute("LOADED") ~= true then
	--		child:Destroy()
	--	end
	--end)

	local UI = Import.Players.LocalPlayer.PlayerGui
	self.UI = UI

	for i, v in pairs(UI:GetDescendants()) do
		if v.Name == "UI_TAG" and v.ClassName == "StringValue" then
			if UIElements[v.Value] ~= nil then
				error(`Duplicate UI tag found. [{v.Parent:GetFullName()}] and [{UIElements[v.Value]:GetFullName()}]`)
			end
			UIElements[v.Value] = v.Parent
		elseif v.ClassName == "UIStroke" and v:GetAttribute("PxThickness") == nil then
			-- (outlines with a PxThickness are the new UI's: they keep in proportion on their own, PixelScale)
			self._uiStrokes[v] = v.Thickness
		end
	end
	for i, v in pairs(UI:GetDescendants()) do
		if v.Name == "UI_TAG" and v.ClassName == "StringValue" then
			v:Destroy()
		end
	end

	self._ready = true
end

function UIController:Init()
	if DeviceController:IsMobile() then
		for i, v in pairs(self.UI:GetDescendants()) do
			if v.ClassName == "UIStroke" and v:GetAttribute("PxThickness") == nil then
				v.Thickness = math.min(1, math.ceil(v.Thickness / 3))
			end
		end
	end

	local updateStrokes = function()
		local ViewportSize = Import.Workspace.CurrentCamera.ViewportSize
		if DeviceController:IsMobile() then
			for uiStroke, thickness in pairs(self._uiStrokes) do
				uiStroke.Thickness = thickness / 2
			end
		end
	end
	updateStrokes()

	Import.Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		updateStrokes()
	end)
end

function UIController:Start()
	for _, elem in pairs(self.UI:GetChildren()) do
		-- Except a screen that says it manages its own visibility.
		--
		-- This shows everything in PlayerGui, which is right for the screens this
		-- controller owns and wrong for one that is deliberately hidden until
		-- something calls for it -- the blaster's HUD, reticle and touch controls
		-- are built disabled and only shown while the weapon is drawn, and were
		-- being put on screen here at join.
		if elem:GetAttribute("ManualEnable") ~= true then
			elem.Enabled = true
		end
	end
end

return UIController