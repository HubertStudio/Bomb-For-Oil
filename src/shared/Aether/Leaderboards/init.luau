--[[
	Aether.Leaderboards
	Context router: OrderedDataStore authority on the server; replicated top-N view
	on the client. Wired by Aether.Launch (server needs Data + Stores).
]]

local RunService = game:GetService("RunService")

if RunService:IsServer() then
	return require(script.Server)
end

return require(script.Client)
