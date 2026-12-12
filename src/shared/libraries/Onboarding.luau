--!nonstrict

--[=[
	The way a new player is taken in: the first time they join, the Cutscene
	place, and from there back to the Lobby; then, the first time they make a
	room there, the Tutorial instead of a game, and from there back to the
	Lobby. Used by all three places, so this same file is on each of their
	branches (Lobby, cutscene, tutorial).

	THE FLAGS, one for each place, in the player's save (Schema): CutsceneDone
	and TutorialDone, each set in its place as the player's visit there ends --
	when they die, or the tank falls, or for the Tutorial as they get to its
	last step -- and never before: a player who quits part way through goes
	through it again. Saves from before the flags have
	them as the old Onboarded was: set, but for a new player who had not got
	through yet (the schema's migration to v3, the first time they load).

	The Lobby reads CutsceneDone here, as a player joins, straight from the
	save as it is stored, rather than through Aether: Aether's data runs on
	ProfileStore, which locks a player's save to one server at a time. The
	Lobby decides where a player goes in the
	tenth of a second a GetAsync takes, before anything loads their save, and a
	player sent straight on can't wait for a lock to be let go. Nothing is ever
	written here -- only Aether writes the save.

	  Onboarding.cutsceneDone(userId)   -> ok, done   ok false: the read failed
	  Onboarding.teleport(player, placeId, teleportData?) -> whether they went

	A teleport anywhere but the Lobby is to a reserved server, one of the
	player's own -- a new one each try; to the Lobby, a public one. Up to
	TRIES tries, each a little later than the last (RETRY_DELAY more each
	time), none begun GIVE_UP_AFTER after the first; each one taken to have
	failed when TeleportAsync errors, when the teleport is reported failed
	(TeleportInitFailed), or when the player is still here TELEPORT_WAIT after
	it was accepted. (The user, 12-11: a new player's first teleport to the
	Cutscene came back "server is full" -- GameFull, from a server of their
	own -- and once its few quick retries were used up the Lobby kept them,
	"as a new player"; the same teleport went through when they joined again.)

	The places are Onboarding.LOBBY, CUTSCENE and TUTORIAL, from LobbyConfig.
	An id of 0 is one not set yet: a teleport there is skipped, and says so.

	Server only.
]=]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local LobbyConfig = require(script.Parent.Parent.configs.LobbyConfig)

assert(RunService:IsServer(), "Onboarding is server-only")

-- Where Aether keeps a player's save: the store every place launches its Data
-- with (store = "PlayerData" in init.server.luau, ProfileStore.New's default
-- too) under the key it starts every session on, "Player_<UserId>"
-- (Aether/Data/Server.luau). ProfileStore keeps the fields under .Data.
local SAVE_STORE = "PlayerData"
local SAVE_PREFIX = "Player_"
local CUTSCENE_FIELD = "CutsceneDone"
-- The one flag there was before the schema's v3, which the migration to it
-- takes CutsceneDone from
local OLD_FIELD = "Onboarded"

-- A teleport is tried up to this many times, each try RETRY_DELAY seconds
-- later than the one before waited (1, 2, 3...), and none begun once
-- GIVE_UP_AFTER seconds have gone since the first: a player sent on waits on
-- the loading screen meanwhile (LobbyCover)
local TRIES = 5
local RETRY_DELAY = 1
local GIVE_UP_AFTER = 40
-- How long a teleport TeleportAsync accepted gets to take the player away
-- before it counts as failed
local TELEPORT_WAIT = 15

local Onboarding = {
	LOBBY = LobbyConfig.LobbyPlaceId or 0,
	CUTSCENE = LobbyConfig.CutscenePlaceId or 0,
	TUTORIAL = LobbyConfig.TutorialPlaceId or 0,
}

--[=[
	Whether `userId` has been through the Cutscene (their save's CutsceneDone),
	and whether that could be read at all. Not: no save at all (new), or the
	flag false. A save from before the flag is read as the migration will set
	it the first time it loads: from Onboarded -- done unless that is false,
	which a save older still doesn't have at all.
]=]
function Onboarding.cutsceneDone(userId: number): (boolean, boolean)
	local ok, save = pcall(function()
		return DataStoreService:GetDataStore(SAVE_STORE):GetAsync(SAVE_PREFIX .. userId)
	end)
	if not ok then
		warn(("[Onboarding] could not read the save of %d: %s"):format(userId, tostring(save)))
		return false, false
	end
	if type(save) ~= "table" or type(save.Data) ~= "table" then
		return true, false
	end
	local done = save.Data[CUTSCENE_FIELD]
	if done == nil then
		done = save.Data[OLD_FIELD] ~= false
	end
	return true, done ~= false
end

-- [player] = what settles the wait on the teleport of theirs under way
local waiting: { [Player]: (boolean?) -> () } = {}

TeleportService.TeleportInitFailed:Connect(function(player, result, message)
	local settle = waiting[player]
	if settle then
		warn(("[Onboarding] the teleport of %s failed: %s %s"):format(player.Name, tostring(result), tostring(message)))
		settle(false)
	end
end)

--[=[
	Waits on the teleport of `player`'s TeleportAsync just accepted: true once
	they have left, false when it is reported failed, nil when neither has
	happened within TELEPORT_WAIT.
]=]
local function awaitTeleport(player: Player): boolean?
	if not player:IsDescendantOf(Players) then
		return true
	end

	local thread = coroutine.running()
	local settled = false
	local left: RBXScriptConnection

	local function settle(went: boolean?)
		if settled then
			return
		end
		settled = true
		waiting[player] = nil
		left:Disconnect()
		task.spawn(thread, went)
	end

	waiting[player] = settle
	left = player.AncestryChanged:Connect(function()
		if not player:IsDescendantOf(Players) then
			settle(true)
		end
	end)
	task.delay(TELEPORT_WAIT, settle, nil)
	return coroutine.yield()
end

--[=[
	Sends `player` to `placeId`, with `teleportData` if given. Whether they
	went: false only once every try has failed, or for a place id of 0.
]=]
function Onboarding.teleport(player: Player, placeId: number, teleportData: { [string]: any }?): boolean
	if placeId == 0 then
		warn(("[Onboarding] no place id set to send %s on to -- skipped"):format(player.Name))
		return false
	end

	local started = os.clock()
	for try = 1, TRIES do
		if not player:IsDescendantOf(Players) then
			return true
		end

		-- Made afresh for every try: the Cutscene and the Tutorial on a server
		-- of the player's own, a new one each time -- never again the one that
		-- turned them away
		local options = Instance.new("TeleportOptions")
		options.ShouldReserveServer = placeId ~= Onboarding.LOBBY
		if teleportData then
			options:SetTeleportData(teleportData)
		end

		local ok, problem = pcall(TeleportService.TeleportAsync, TeleportService, placeId, { player }, options)
		if ok then
			local went = awaitTeleport(player)
			if went then
				return true
			elseif went == nil then
				-- Accepted, but neither gone nor failed: tried again all the same.
				-- Should it be under way still, the next try only clashes with it,
				-- and the player is gone by the one after.
				warn(("[Onboarding] %s still here %ds after being sent to %d (try %d of %d)"):format(player.Name, TELEPORT_WAIT, placeId, try, TRIES))
			end
		else
			warn(("[Onboarding] could not send %s to %d (try %d of %d): %s"):format(player.Name, placeId, try, TRIES, tostring(problem)))
		end

		local pause = RETRY_DELAY * try
		if try == TRIES or os.clock() - started + pause > GIVE_UP_AFTER then
			break
		end
		task.wait(pause)
	end
	warn(("[Onboarding] gave up sending %s to %d"):format(player.Name, placeId))
	return false
end

return Onboarding
