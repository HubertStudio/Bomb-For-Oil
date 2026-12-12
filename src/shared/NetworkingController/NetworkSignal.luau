--!nonstrict

local NetworkSignal_Server = require(script.Parent.NetworkingSignal_Server)
local NetworkSignal_Client = require(script.Parent.NetworkingSignal_Client)

if game.RunService:IsServer() then
	return NetworkSignal_Server
else
	return NetworkSignal_Client
end
