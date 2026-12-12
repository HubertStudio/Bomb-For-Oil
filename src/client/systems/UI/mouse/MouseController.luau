--!nonstrict

--[=[
	When the mouse is free, and seen. The gameplay place's, for the lobby's
	screens.

	First person holds the mouse in the middle of the screen even with its icon
	showing. A visible Modal button frees it: shown while a menu is up -- one of
	MENUS on screen, or a shop holding the camera (Scriptable) -- so the mouse
	can reach its buttons.

	Its own arrow is never shown: the aiming dot stands in for it everywhere
	(DotController) -- on the mouse while it is free, menus and zoomed out
	alike, and in the middle of the screen in first person.

	Checked every frame, so anything else turning the icon back on -- the
	blaster does when put away -- lasts no longer than the frame it happened in.

	On a touch screen the same moment puts away Roblox's touch controls -- the
	thumbstick and the jump button -- while a menu is up: there is nothing to
	walk with then, and nothing in the screen's corners to be pressed in place
	of the menu's own buttons over them. The party panel is no menu here: a
	player in a party can still walk off their room.
]=]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Profiler = shared("Profiler")
local UIController = shared("UIController")
local isShown = shared("isShown")

local LocalPlayer = Players.LocalPlayer

-- The lobby's menus, by their UI tags: up, they want the mouse
-- (the new UI's screens carry the same tags: Guns is its Weapons screen, Lobby its Create Lobby)
local MENUS = { "Bombs", "BombsVFX", "Classes", "Friends", "Guns", "Lobby", "Settings", "Shop", "Skins", "Tesla", "Totems" }

local MouseController = {
	_free = false,
	_menus = {} :: { GuiObject },
}

-- Whether the mouse is free right now: a menu is up
function MouseController:IsFree(): boolean
	return self._free
end

function MouseController:onInit() end

function MouseController:onStart()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")

	-- An invisible button whose only job is Modal, in a screen of its own
	local holder = Instance.new("ScreenGui")
	holder.Name = "MouseUnlock"
	holder.ResetOnSpawn = false
	holder.Parent = playerGui
	local unlock = Instance.new("TextButton")
	unlock.Name = "Unlock"
	unlock.Size = UDim2.fromOffset(0, 0)
	unlock.BackgroundTransparency = 1
	unlock.Text = ""
	unlock.Selectable = false
	unlock.Modal = true
	unlock.Visible = false
	unlock.Parent = holder

	-- The menus, found once the UI is loaded
	task.spawn(function()
		for _, tag in MENUS do
			local menu = UIController:GetUI(tag)
			if menu then
				table.insert(self._menus, menu)
			end
		end
	end)

	RunService.RenderStepped:Connect(Profiler.wrap("UI.Mouse", function()
		local camera = workspace.CurrentCamera
		local free = camera ~= nil and camera.CameraType == Enum.CameraType.Scriptable
		if not free then
			for _, menu in self._menus do
				if isShown(menu) then
					free = true
					break
				end
			end
		end

		self._free = free
		if unlock.Visible ~= free then
			unlock.Visible = free
		end
		if GuiService.TouchControlsEnabled == free then
			GuiService.TouchControlsEnabled = not free
		end
		if UserInputService.MouseIconEnabled then
			UserInputService.MouseIconEnabled = false
		end
	end))
end

return MouseController
