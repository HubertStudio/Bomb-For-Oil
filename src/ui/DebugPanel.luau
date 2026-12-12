-- Test buttons for Studio only (StarterGui > Debug). The ScreenGui ships disabled; Main binds and enables it only
-- when the game runs in Studio (RunService:IsStudio()), so players never see it. The DEBUG button at the bottom
-- right (or F2) opens a panel to:
--   Screens        open each screen, or close the open popup
--   Daily rewards  jump to the next day, back to day 1, or to day 7 (the prize), to see every card state
--   Player         add cash, gold and XP, hurt and heal the character, and fill in the Stats tab
--   Gear           own every weapon and bomb, or go back to the starter gear
--   Sounds         hear each UI sound on its own (they play a moment after the click, so the click is done)
-- Everything here works through the same Player attributes your server code would set. Each button in the
-- screen is named Debug<What>; ACTIONS below says what it does.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local UI = script.Parent
local Sound = require(UI.Sound)
local PixelScale = require(UI.PixelScale)
local GameButton = require(UI.Components.GameButton)

local DebugPanel = {}

local SOUNDS = { "press", "tick", "switch", "open", "close", "claim", "sparkle", "buy", "equip", "denied", "teleport", "night", "day" }

function DebugPanel.bind(manager, gui: ScreenGui)
	local player = Players.LocalPlayer
	local Screens = UI.Screens
	local DailyRewards = require(Screens.DailyRewards)
	local HUD = require(Screens.HUD)
	local gear = { Weapon = require(Screens.Weapons).Items, Bomb = require(Screens.Bombs).Items }

	local function add(attribute: string, amount: number)
		local current = player:GetAttribute(attribute)
		player:SetAttribute(attribute, (if typeof(current) == "number" then current else HUD.Defaults[attribute] or 0) + amount)
	end
	local function humanoid(): Humanoid?
		local character = player.Character
		return character and character:FindFirstChildOfClass("Humanoid")
	end
	local function show(name: string)
		return function()
			manager:Show(name)
		end
	end
	local function day(get: () -> number)
		return function()
			DailyRewards.SetDay(get())
			manager:Show("DailyRewards")
		end
	end

	local ACTIONS = {
		DebugRewards = show("DailyRewards"),
		DebugShop = show("Shop"),
		DebugSettings = show("Settings"),
		DebugWeapons = show("Weapons"),
		DebugBombs = show("Bombs"),
		DebugLobby = show("CreateLobby"),
		DebugClosepopup = function()
			manager:Close()
		end,
		DebugNextday = day(function()
			return (player:GetAttribute("RewardDay") or 1) % 7 + 1
		end),
		DebugDay1 = day(function()
			return 1
		end),
		DebugDay7 = day(function()
			return 7
		end),
		Debug1000 = function()
			add("Cash", 1000)
		end,
		Debug1000gold = function()
			add("Gold", 1000)
		end,
		Debug100XP = function()
			add("XP", 100)
		end,
		DebugHurt25 = function()
			local h = humanoid()
			if h then
				h.Health = math.max(1, h.Health - 25)
			end
		end,
		DebugHeal = function()
			local h = humanoid()
			if h then
				h.Health = h.MaxHealth
			end
		end,
		DebugAddstats = function()
			add("StatKills", 5)
			add("StatCashEarned", 500)
			add("StatNightsSurvived", 1)
			add("StatCratesOpened", 2)
		end,
		DebugOwnall = function()
			for _, items in gear do
				for _, item in items do
					player:SetAttribute("Owns" .. item.Id, true)
				end
			end
		end,
		DebugResetgear = function()
			for name in player:GetAttributes() do
				if string.sub(name, 1, 4) == "Owns" then
					player:SetAttribute(name, nil)
				end
			end
			for kind, items in gear do
				player:SetAttribute("Equipped" .. kind, items[1].Id)
			end
		end,
	}
	for _, name in SOUNDS do
		ACTIONS["Debug" .. name] = function()
			task.delay(0.15, Sound.play, name)
		end
	end

	local root = gui.Root
	local panel = root.Holder.Panel
	for name, action in ACTIONS do
		local button = panel:FindFirstChild(name, true)
		assert(button, "the debug panel has no button named " .. name)
		GameButton.bind(button, action)
	end

	local function toggle()
		panel.Visible = not panel.Visible
	end
	GameButton.bind(root.Holder.DebugToggle, toggle)
	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == Enum.KeyCode.F2 then
			toggle()
		end
	end)

	PixelScale.watch(gui)
	gui.Enabled = true
end

return DebugPanel
