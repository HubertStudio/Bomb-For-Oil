--[[
	Aether.Store
	Context router: server authority (registry, ProcessReceipt, entitlements) on
	the server; prompting + purchase-flow feedback on the client. Wired by
	Aether.Launch when a Data config is present (Store depends on Data).
]]

local RunService = game:GetService("RunService")

if RunService:IsServer() then
	return require(script.Server)
end

return require(script.Client)
