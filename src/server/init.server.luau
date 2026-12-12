-- Server Boot
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Aether = require(ReplicatedStorage.Shared.Aether)
local Schema = require(ReplicatedStorage.Shared.Schema)

-- First of all: where each player who joins goes -- on through the Cutscene,
-- and the tutorial after it there, when they are new -- and their character,
-- spawned by hand once that is settled (LobbyOnboarding)
local LobbyOnboarding = require(script:WaitForChild("LobbyOnboarding"))
LobbyOnboarding.start()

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
		-- Only the players who stay here are loaded: one sent on is left for
		-- the place they go to
		loadGate = LobbyOnboarding.loadGate,
	},
})
