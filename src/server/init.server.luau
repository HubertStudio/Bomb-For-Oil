-- Server Boot
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Aether = require(ReplicatedStorage.Shared.Aether)
local Schema = require(ReplicatedStorage.Shared.Schema)

Aether.Launch({
	Modules = {
		ReplicatedStorage.Packages,
		ReplicatedStorage.Shared,
		script,
	},
	Systems = {
		script:WaitForChild("systems"),
	},
	Data = {
		schema = Schema,
		store  = "PlayerData",
	},
})
