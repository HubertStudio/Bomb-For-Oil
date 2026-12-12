--!nonstrict

--[=[
	Roblox's Reset Character switched off (the user, 12-04: "disable roblox
	reset button, i dont want the player to be able to reset/respawn"): the
	button in the Roblox menu is greyed out, and its R key there does nothing.
	A player dies only as the game kills them.

	Done through StarterGui:SetCore("ResetButtonCallback", false), which
	fails until Roblox's own menu scripts have loaded: tried again every
	RETRY seconds until it takes. Set again with each new character, in case
	a respawn brings the button back.
]=]

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local LocalPlayer = Players.LocalPlayer

-- How often, and for how long, the setting is tried before giving up
local RETRY = 0.5
local TRIES = 120

local ResetOffController = {}

local function switchOff()
	for _ = 1, TRIES do
		if pcall(StarterGui.SetCore, StarterGui, "ResetButtonCallback", false) then
			return
		end
		task.wait(RETRY)
	end
	warn("[ResetOff] the Roblox menu's Reset Character could not be switched off")
end

function ResetOffController:onInit() end

function ResetOffController:onStart()
	task.spawn(switchOff)
	LocalPlayer.CharacterAdded:Connect(function()
		task.spawn(switchOff)
	end)
end

return ResetOffController
