local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Launch immediately. `Me` connects its data listener *inside* Launch, so we must
-- Launch before the server's initial snapshot can be missed. `Me` also requests a
-- resync on setup, so the snapshot is delivered regardless of join-order timing.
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
