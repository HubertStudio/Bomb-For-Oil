--!nonstrict

--[[
	Aether.Data
	Context router: returns the server authority on the server and the client
	mirror on the client, so `shared("Data")` gives the right surface in each
	context. Wired into `Aether.Launch` when a `Users`/`Data` config is supplied.
]]

local RunService = game:GetService("RunService")

if RunService:IsServer() then
	return require(script.Server)
end

return require(script.Client)
