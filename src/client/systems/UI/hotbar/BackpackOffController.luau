--!nonstrict

--[=[
	The backpack switched off (the user, 11-16: "turn of backpack"): Satchel's
	"Inventory" button on the top bar, and the ` key that opens the same, are
	gone, so its hotbar is all a player has. Every tool a player can hold at
	once fits on the hotbar (6 slots on a phone, 10 elsewhere), and Satchel
	only lets a hotbar slot be dragged off the bar into the inventory while
	the inventory is open, so nothing can end up out of reach in it.

	Satchel is not ours to change, so it is switched off from outside, through
	the TopbarPlus it carries -- the same module it made the button with: the
	button is found by its name and hidden, and its key unbound. Satchel shows
	the button again each time the Roblox menu closes, so it is hidden again
	after that; and should anything open the inventory anyway, it is shut.
]=]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")

local LocalPlayer = Players.LocalPlayer

-- Satchel's script in PlayerScripts (its module inside has the same name), and
-- how long to wait for it before going without
local SATCHEL = "Satchel"
local WAIT = 30

-- The button Satchel puts on the top bar, by its name, and the key it binds
local BUTTON_NAME = "Inventory"
local BUTTON_KEY = Enum.KeyCode.Backquote

local BackpackOffController = {}

function BackpackOffController:onInit() end

function BackpackOffController:onStart()
	task.spawn(function()
		local playerScripts = LocalPlayer:WaitForChild("PlayerScripts")
		local loader = playerScripts:WaitForChild(SATCHEL, WAIT)
		local module = loader and loader:WaitForChild(SATCHEL, WAIT)
		local packages = module and module:WaitForChild("Packages", WAIT)
		local topbar = packages and packages:WaitForChild("topbarplus", WAIT)
		if not topbar then
			warn("[Backpack] no Satchel in PlayerScripts: its inventory stays as it is")
			return
		end

		-- Satchel's own module (run now if it has not been yet), so its button
		-- is there to find
		local satchel = require(module)
		local button = require(topbar).getIcon(BUTTON_NAME)
		if not button then
			warn(("[Backpack] Satchel has no %s button: its inventory stays as it is"):format(BUTTON_NAME))
			return
		end

		button:unbindToggleKey(BUTTON_KEY)

		local function shut()
			if button.isSelected then
				-- Satchel closes the inventory as its button comes off
				button:deselect()
			elseif satchel.IsOpen and satchel.OpenClose then
				satchel.OpenClose()
			end
			button:setEnabled(false)
		end
		shut()

		-- After Satchel's own: it shows the button again once the menu is shut
		GuiService.MenuClosed:Connect(function()
			task.defer(shut)
		end)
		satchel.StateChanged.Event:Connect(function(open: boolean)
			if open then
				task.defer(shut)
			end
		end)
	end)
end

return BackpackOffController
