-- Module: UIController
-- Date: 2024-10-16
-- Author: DevCrut

local Import = shared("Import")
local DeviceController = shared("DeviceController")

--------------------------------------------------------------------------------
--// Controller //--
--------------------------------------------------------------------------------

local UIElements = {}
-- The tags registered by code (Register): the HUD built in code (GameHud)
-- rather than found in StarterGui. Kept over a StarterGui copy of the same tag.
local registered: { [string]: boolean } = {}

local UIController = {
	_uiStrokes = {},
	_ready = false,
}

function UIController:GetUI(tag: string)
	while not self._ready and not registered[tag] do
		task.wait()
	end
	return UIElements[tag]
end

--[=[
	Puts a UI built in code under `tag`, as if it had been found in StarterGui
	with a UI_TAG: GetUI finds it, and its ScreenGui is one of the screens
	this controller runs (GetScreenGuis, so HideScreens hides it too).
]=]
function UIController:Register(tag: string, element: Instance)
	registered[tag] = true
	UIElements[tag] = element
end

-- StarterGui screens a UI built in code has replaced, and takes out of
-- PlayerGui as Roblox copies them in (GameHud: the old ScreenGui and
-- RespawnGui of a place not yet updated)
local retired: { [string]: boolean } = {}

--[=[
	Tells this controller a StarterGui screen named `name` is replaced and
	taken out of PlayerGui, so Preload never waits for its copy to arrive.
	Waited for, it never would: Preload, and everything waiting on it --
	GetScreenGuis, so HideScreens, and the HUD shown once the game starts --
	would hang for good.
]=]
function UIController:RetireScreen(name: string)
	retired[name] = true
end

--[=[
	Every ScreenGui holding a tagged UI -- the screens this controller runs --
	so they can be switched off together, as the respawn screen does.
]=]
function UIController:GetScreenGuis(): { ScreenGui }
	while not self._ready do
		task.wait()
	end

	local seen = {}
	local screens = {}
	for _, element in UIElements do
		local screen = element:FindFirstAncestorWhichIsA("ScreenGui")
		if screen and not seen[screen] then
			seen[screen] = true
			table.insert(screens, screen)
		end
	end
	return screens
end

-- [screen] = the owners hiding it (HideScreens), and whether it was on
-- before the first of them did
local hiddenBy: { [ScreenGui]: { [string]: boolean } } = {}
local wasEnabled: { [ScreenGui]: boolean } = {}

--[=[
	Switches off the screens this controller runs (GetScreenGuis) -- all but
	those in `keep` -- for `owner`: the respawn screen, the upgrade tree. Each
	comes back (ShowScreens) only once every owner hiding it has let it go, as
	it was before the first hid it, so two of them never undo each other.
]=]
function UIController:HideScreens(owner: string, keep: { [Instance]: boolean }?)
	for _, screen in self:GetScreenGuis() do
		if keep and keep[screen] then
			continue
		end
		local by = hiddenBy[screen]
		if not by then
			by = {}
			hiddenBy[screen] = by
			wasEnabled[screen] = screen.Enabled
			screen.Enabled = false
		end
		by[owner] = true
	end
end

-- Lets go of the screens `owner` hid (HideScreens)
function UIController:ShowScreens(owner: string)
	for screen, by in hiddenBy do
		if not by[owner] then
			continue
		end
		by[owner] = nil
		if next(by) == nil then
			hiddenBy[screen] = nil
			if screen.Parent then
				screen.Enabled = wasEnabled[screen]
			end
			wasEnabled[screen] = nil
		end
	end
end

function UIController:_waitForUIs()
	while true do
		local map = {}
		for _, element in pairs(Import.StarterGui:GetChildren()) do
			-- Only what Roblox copies into PlayerGui: a ScreenGui -- and not one
			-- a UI built in code has replaced and takes out again (RetireScreen)
			if element:IsA("LayerCollector") and not retired[element.Name] then
				map[element.Name] = 0
			end
		end
		-- Nothing in StarterGui to wait for: the HUD is built in code (GameHud)
		if next(map) == nil then
			break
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

--[=[
	Whether `instance` is in a screen built in code (UiBuild): those keep
	their outlines in proportion themselves (UiPixelScale), so the mobile
	thinning below leaves them be.
]=]
local function builtInCode(instance: Instance): boolean
	local screen = instance:FindFirstAncestorWhichIsA("LayerCollector")
	return screen ~= nil and screen:GetAttribute("UiBuild") == true
end

--[=[
	Whether a stroke keeps its own thickness, phones included: one in a screen
	built in code (builtInCode), or one marked with PxThickness -- kept in
	proportion by UiPixelScale, or simply set as it should be, as the hotbar's
	tile rims are (HotbarSkinController)
]=]
local function keepsThickness(stroke: Instance): boolean
	return builtInCode(stroke) or stroke:GetAttribute("PxThickness") ~= nil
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
			-- The code-built HUD has this tag already: an old StarterGui copy
			-- of it (a place not yet updated) is left out
			if registered[v.Value] then
				continue
			end
			if UIElements[v.Value] ~= nil then
				error(`Duplicate UI tag found. [{v.Parent:GetFullName()}] and [{UIElements[v.Value]:GetFullName()}]`)
			end
			UIElements[v.Value] = v.Parent
		elseif v.ClassName == "UIStroke" and not keepsThickness(v) then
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
			if v.ClassName == "UIStroke" and not keepsThickness(v) then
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