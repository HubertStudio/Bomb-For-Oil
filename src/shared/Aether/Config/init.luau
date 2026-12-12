--[[
	Aether.Config
	Context router: live-ops control-plane authority on the server; reactive config
	mirror on the client. Wired by Aether.Launch (server side needs Data + Stores).
]]

local RunService = game:GetService("RunService")

if RunService:IsServer() then
	return require(script.Server)
end

return require(script.Client)
