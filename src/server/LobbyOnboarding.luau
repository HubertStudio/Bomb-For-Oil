--!nonstrict

--[=[
	Where a player goes on joining the Lobby -- the experience's start place,
	where Roblox puts everyone -- and their character, which is spawned here by
	hand (CharacterAutoLoads is off) once that is settled:

	  back from the Cutscene or the Tutorial          stays, unasked
	  been through the Cutscene (CutsceneDone)        stays
	  no save, or CutsceneDone false                  on to the Cutscene

	Back from the Cutscene stays whatever the save says, should its save not
	have landed yet. The Cutscene place plays the tutorial too, after its
	cutscene, and sets CutsceneDone and TutorialDone together as it moves on
	to it: from here every room goes to the game, and nobody is sent to the
	Tutorial any more (the user, 12-09: "once he got to lobby, he can only go
	to gameplay place"). Back from the Tutorial stays as well -- a Tutorial
	server from before then may still send someone back.

	A save that can't be read counts as been through -- a veteran is never sent
	through the cutscene -- and a player whose teleport doesn't go through
	stays and is spawned. Nobody is left on the black screen every player
	joins under (LobbyCover, in ReplicatedFirst), which a player sent on sees
	all the way into the Cutscene. Where each one goes, and why, is printed
	to the server's log (F9, Server).

	Aether only loads the players who stay (loadGate, in init.server.luau's
	Data config): a player sent on is left unlocked for the place they go to.

	In Studio, where teleports don't work, everyone stays.

	  LobbyOnboarding.start()                 -- from init.server.luau, before Aether.Launch
	  LobbyOnboarding.loadGate(player)        -> whether they stay; yields until that is known
]=]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Onboarding = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("libraries"):WaitForChild("Onboarding"))

-- Sent with a player going to the Cutscene: a copy of the Gameplay place,
-- which holds the round until a party this size is in (GameplayService)
local SOLO_DATA = { expectedCount = 1 }

local LobbyOnboarding = {}

-- [player] = whether they stay, once that is settled
local verdicts: { [Player]: boolean } = setmetatable({}, { __mode = "k" })
-- [player] = the threads waiting to hear it
local waiters: { [Player]: { thread } } = {}

local function settle(player: Player, stays: boolean)
	verdicts[player] = stays
	local waiting = waiters[player]
	waiters[player] = nil
	for _, thread in waiting or {} do
		task.spawn(thread, stays)
	end
end

function LobbyOnboarding.loadGate(player: Player): boolean
	local verdict = verdicts[player]
	if verdict ~= nil then
		return verdict
	end
	local waiting = waiters[player] or {}
	waiters[player] = waiting
	table.insert(waiting, coroutine.running())
	return coroutine.yield()
end

--[=[
	The place `player` is to be sent on to, with the teleport data for it --
	nil when they stay -- and why.
]=]
local function destination(player: Player): (number?, { [string]: any }?, string)
	-- nil unless teleported here, and never 0: a place id not set yet never
	-- matches
	local joinData = player:GetJoinData()
	local from = joinData and joinData.SourcePlaceId
	if from == Onboarding.CUTSCENE then
		return nil, nil, "back from the Cutscene"
	elseif from == Onboarding.TUTORIAL then
		return nil, nil, "back from the Tutorial"
	end

	local read, done = Onboarding.cutsceneDone(player.UserId)
	if not read then
		return nil, nil, "save could not be read, taken as been through the Cutscene"
	elseif done then
		return nil, nil, "been through the Cutscene"
	end
	return Onboarding.CUTSCENE, SOLO_DATA, "not been through the Cutscene"
end

-- Back on their feet RespawnTime after dying, as Roblox would do itself with
-- CharacterAutoLoads on
local function respawnOnDeath(player: Player)
	player.CharacterAdded:Connect(function(character)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid then
			return
		end
		humanoid.Died:Connect(function()
			task.wait(Players.RespawnTime)
			if player:IsDescendantOf(Players) and player.Character == character then
				player:LoadCharacter()
			end
		end)
	end)
end

local function joined(player: Player)
	respawnOnDeath(player)

	if not RunService:IsStudio() then
		local placeId, teleportData, why = destination(player)
		if not placeId then
			print(("[Onboarding] %s stays: %s"):format(player.Name, why))
		else
			print(("[Onboarding] %s goes on to %d: %s"):format(player.Name, placeId, why))
			if Onboarding.teleport(player, placeId, teleportData) then
				settle(player, false)
				return
			end
		end
	end

	settle(player, true)
	if player:IsDescendantOf(Players) then
		player:LoadCharacter()
	end
end

function LobbyOnboarding.start()
	Players.CharacterAutoLoads = false

	Players.PlayerAdded:Connect(joined)
	Players.PlayerRemoving:Connect(function(player)
		if verdicts[player] == nil then
			settle(player, false)
		end
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(joined, player)
	end
end

return LobbyOnboarding
