--!nonstrict

--[=[
	Whether the local player is dead -- or has no living character at all, as
	between dying and the respawn. Input that acts on the world (the X key's
	drop, sell and Go To Base) checks this first, so a dead player cannot use it
	from the respawn screen.
]=]

local Players = game:GetService("Players")

local function isLocalPlayerDead(): boolean
	local character = Players.LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid == nil or humanoid.Health <= 0
end

return isLocalPlayerDead
