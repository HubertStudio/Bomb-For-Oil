--[[
	Aether.Shop
	Context router: server merchandising authority (rotation, stock, shelf) on the
	server; observable shelf view + purchasing on the client. Wired by Aether.Launch
	when Data + Store are present (Shop depends on Store).
]]

local RunService = game:GetService("RunService")

if RunService:IsServer() then
	return require(script.Server)
end

return require(script.Client)
