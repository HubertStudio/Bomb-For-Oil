--!nonstrict

--[=[
	When the mouse is there at all.

	Never, except while one of MOUSE_SCREENS is up. Checked every frame, so
	anything else turning the icon back on -- the blaster does when put away
	-- lasts no longer than the frame it happened in.

	First person holds the mouse in the middle of the screen even with its icon
	showing. A visible Modal button frees it, so each of these screens is given
	an invisible one: up with the screen, the mouse can reach its buttons.

	In third person Roblox lets the mouse go free, and it stays free -- but its
	own arrow is still hidden: the aiming dot follows the mouse there instead
	and is the pointer (DotController).
]=]

local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer

-- The ScreenGuis, by name in PlayerGui, that want the mouse while enabled
local MOUSE_SCREENS = {
	"RespawnGui",
	"PerkTreeUI",
	-- The barracks' defence map (BarracksViewController)
	"BarracksView",
	-- The game-pass shop, on only while it is up (PassShopController)
	"PassShop",
	-- The settings, on only while they are up (SettingsController)
	"GameSettings",
	-- The gun's tiers over the hotbar, on only while open (GunTierPickerController)
	"GunTierPicker",
	-- The cutscene's, for its Skip button (CutsceneClient)
	"CutsceneGui",
}

local UNLOCK_NAME = "MouseUnlock"

local MouseController = {
	_screens = {} :: { ScreenGui },
}

-- An invisible, unclickable-looking button whose only job is Modal
local function addUnlock(gui: ScreenGui)
	if gui:FindFirstChild(UNLOCK_NAME) then
		return
	end
	local unlock = Instance.new("TextButton")
	unlock.Name = UNLOCK_NAME
	unlock.Size = UDim2.fromOffset(0, 0)
	unlock.BackgroundTransparency = 1
	unlock.Text = ""
	unlock.Selectable = false
	unlock.Modal = true
	unlock.Parent = gui
end

function MouseController:onStart()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")

	local function watch(child: Instance)
		if child:IsA("ScreenGui") and table.find(MOUSE_SCREENS, child.Name) then
			addUnlock(child)
			table.insert(self._screens, child)
		end
	end
	for _, child in playerGui:GetChildren() do
		watch(child)
	end
	playerGui.ChildAdded:Connect(watch)
	playerGui.ChildRemoved:Connect(function(child)
		local index = table.find(self._screens, child)
		if index then
			table.remove(self._screens, index)
		end
	end)

	RunService.RenderStepped:Connect(Profiler.wrap("UI.Mouse", function()
		local wanted = false
		for _, gui in self._screens do
			if gui.Enabled then
				wanted = true
				break
			end
		end
		if UserInputService.MouseIconEnabled ~= wanted then
			UserInputService.MouseIconEnabled = wanted
		end
	end))
end

return MouseController
