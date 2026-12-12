--!nonstrict

--[=[
	The hotbar (Satchel's bar and inventory) out of the way while a loading
	screen, a shop or the party panel is up. Back as soon as none of them is on
	screen.

	  loading screens   the lobby's black cover (LobbyCover) and the place's
	                    own intro, "Loading..." over its logo (IntroUI, put up
	                    by the place's ReplicatedFirst.client.intro): Satchel
	                    draws its bar over every screen under its own
	                    DisplayOrder, 120, and the intro is at 3 (LOADING_SCREENS,
	                    found by their names in PlayerGui)
	  shops             bombs, guns -- their skins are a page of the same
	                    screen -- totems, classes and the shop (MENUS, found by
	                    their UI tags)
	  party panel       the matchmaking party (Party, docked on the right while
	                    the player is in a room's party): the bar's column sat
	                    over it (the user, 12-06). Open while its Fade is shown
	                    (ScreenManager hides the Fade once it has closed)
	  barracks          the Barracks' boosts (Barracks, BarracksController), the
	                    same way as the party panel

	Satchel is not ours to change, so it is told from outside, by its own
	switch (SetBackpackEnabled): off, it hides the bar and the inventory and
	lets go of their number keys, and it puts them back the frame it is on
	again. Checked every frame, as the mouse is (MouseController), and told
	only when that changes -- from the moment Satchel is there, so the bar is
	never up over a loading screen even before the shops are found (they wait
	for the UI to be in).
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Profiler = shared("Profiler")
local UIController = shared("UIController")
local isShown = shared("isShown")

local LocalPlayer = Players.LocalPlayer

-- The menus the hotbar steps aside for, by their UI tags (the new UI's screens
-- carry the same tags: Guns is its Weapons screen, the skins one of its pages;
-- Skins and BombsVFX are the older panels for the same things)
local MENUS = { "Bombs", "BombsVFX", "Guns", "Skins", "Totems", "Classes", "Shop" }
-- The loading screens it stays hidden under, by their ScreenGuis' names in
-- PlayerGui
local LOADING_SCREENS = { "LobbyCover", "IntroUI" }
-- The panels it steps aside for while they're open, by their ScreenGuis' names
-- in PlayerGui (each shown and hidden by its Fade frame, ScreenManager)
local PANELS = { "Party", "Barracks" }
-- Satchel's script in PlayerScripts (its module is a child of the same name),
-- and how long to wait for it before going without
local SATCHEL = "Satchel"
local WAIT = 30

local HotbarVisibilityController = {
	_menus = {} :: { GuiObject },
	_hidden = false,
}

-- Whether a loading screen is up in `playerGui`
local function loading(playerGui: PlayerGui): boolean
	for _, name in LOADING_SCREENS do
		local screen = playerGui:FindFirstChild(name)
		if screen and screen:IsA("ScreenGui") and screen.Enabled then
			return true
		end
	end
	return false
end

-- Whether one of the PANELS is open in `playerGui`
local function panelOpen(playerGui: PlayerGui): boolean
	for _, name in PANELS do
		local screen = playerGui:FindFirstChild(name)
		local fade = screen and screen:FindFirstChild("Fade")
		if fade and isShown(fade) then
			return true
		end
	end
	return false
end

function HotbarVisibilityController:onInit() end

function HotbarVisibilityController:onStart()
	task.spawn(function()
		local scripts = LocalPlayer:WaitForChild("PlayerScripts")
		local holder = scripts:WaitForChild(SATCHEL, WAIT)
		local module = holder and holder:WaitForChild(SATCHEL, WAIT)
		if not module then
			warn("[Hotbar] no Satchel in PlayerScripts: the hotbar stays up over the loading screen and the shops")
			return
		end
		-- The same Satchel its own script started: one module, one backpack
		local Satchel = require(module)
		local playerGui = LocalPlayer:WaitForChild("PlayerGui")

		-- The shops, once the UI is in to find them by (GetUI waits for it)
		task.spawn(function()
			for _, tag in MENUS do
				local menu = UIController:GetUI(tag)
				if menu then
					table.insert(self._menus, menu)
				end
			end
		end)

		RunService.RenderStepped:Connect(Profiler.wrap("UI.Hotbar", function()
			local hide = loading(playerGui) or panelOpen(playerGui)
			if not hide then
				for _, menu in self._menus do
					if isShown(menu) then
						hide = true
						break
					end
				end
			end
			if hide ~= self._hidden then
				self._hidden = hide
				Satchel:SetBackpackEnabled(not hide)
			end
		end))
	end)
end

return HotbarVisibilityController
