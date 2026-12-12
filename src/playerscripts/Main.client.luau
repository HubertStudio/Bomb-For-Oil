-- Entry point. The screens are static ScreenGuis in StarterGui (src/gui), copied into the PlayerGui when the
-- player joins; each screen's module in ReplicatedStorage.UI.Screens binds its behavior to its ScreenGui. This
-- registers them all, shows the HUD and, when the place has daily rewards, opens them over it. Game code gets the
-- manager from UI.App. In Studio it also turns on the debug panel (StarterGui > Debug, UI.DebugPanel), when the
-- place has one.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local UI = ReplicatedStorage:WaitForChild("UI")
local ScreenManager = require(UI:WaitForChild("ScreenManager"))
local Sound = require(UI:WaitForChild("Sound"))
local App = require(UI:WaitForChild("App"))

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

Sound.preload()
local manager = ScreenManager.new(playerGui)

-- Each screen on its own: one that fails to load or bind is left out, with its error in the output, rather than
-- taking every screen after it -- and the HUD -- down with it
for _, module in UI:WaitForChild("Screens"):GetChildren() do
	if module:IsA("ModuleScript") then
		local ok, problem = xpcall(function()
			manager:Register(require(module))
		end, debug.traceback)
		if not ok then
			warn(string.format("[UI] the %s screen didn't load: %s", module.Name, tostring(problem)))
		end
	end
end

if manager:Get("HUD") then
	manager:Show("HUD")
end
if manager:Get("DailyRewards") then
	manager:Show("DailyRewards")
end
App.start(manager)

local debugGui = playerGui:FindFirstChild("Debug")
if RunService:IsStudio() and debugGui then
	require(UI:WaitForChild("DebugPanel")).bind(manager, debugGui)
end
