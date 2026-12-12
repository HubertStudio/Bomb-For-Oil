--[[
	Aether.Ops
	Context router: moderation + compensation authority on the server; announcement
	observer on the client. Wired by Aether.Launch (server needs Data + Stores).
]]

local RunService = game:GetService("RunService")

if RunService:IsServer() then
	return require(script.Server)
end

return require(script.Client)
