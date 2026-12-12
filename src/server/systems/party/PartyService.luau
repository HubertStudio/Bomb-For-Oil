--!nonstrict

--[[
	PartyService  (game service)  — form parties and teleport them together.

	Lives in your game (not the framework); it just uses Aether via shared(...).
	Access it from other services with shared("PartyService").

	  PartyService.create(userId, opts?)              -> partyId       (opts.maxSize)
	  PartyService.invite(leaderUserId, targetUserId) -> (ok, reason?) (leader only)
	  PartyService.accept(userId, partyId)            -> (ok, reason?)
	  PartyService.leave(userId)
	  PartyService.kick(leaderUserId, targetUserId)   (leader only)
	  PartyService.disband(partyId)
	  PartyService.get(userId)                        -> party | nil
	  PartyService.getParams(userId)                  -> params (on the destination)
	  PartyService.teleport(partyId, placeId, params) -> (ok, reason?)  (server only)
	  PartyService.onTeleportFailed(fn)               fn(player, detail), once a player's teleport has failed for good

	Fail-proofing:
	  • teleports into a RESERVED server so the whole party lands together;
	  • force-saves each member before departure (datastore-safe);
	  • retries TeleportAsync with backoff, and retries any per-player
	    TeleportInitFailed into the SAME reserved server — nobody split off/dropped;
	  • reconstructs the party on the destination from teleport data.

	NOTE: TeleportService does not run in Studio — teleports must be tested in a
	published experience. Everything up to the TeleportAsync call runs in Studio.
]]

local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")

local NAMESPACE = "Party"
local DEFAULT_MAX = 4
local ATTEMPT_LIMIT = 5
local RETRY_DELAY = 1
-- How many times one player's own failed teleport (TeleportInitFailed, after
-- the party's was accepted) is tried again into the same server, before they
-- are given up on and told
local PLAYER_RETRY_LIMIT = 3
local TELEPORT_DATA_KEY = "aetherParty"

local RETRYABLE: { [Enum.TeleportResult]: boolean } = {
	[Enum.TeleportResult.Failure] = true,
	[Enum.TeleportResult.Flooded] = true,
	[Enum.TeleportResult.IsTeleporting] = true,
}

type Party = {
	id: string,
	leader: number,
	members: { number },
	maxSize: number,
	teleporting: boolean,
	params: any?,
}

-- How long the destination waits for the rest of a teleported party before
-- assembling with whoever actually made it (a member can always fail to arrive).
local ASSEMBLE_TIMEOUT = 30

local _parties: { [string]: Party } = {}
local _byUser: { [number]: string } = {}
local _arrivedObs: { (player: Player, party: any, params: any) -> () } = {}
local _assembledObs: { (party: any, params: any) -> () } = {}
local _failedObs: { (player: Player, detail: string) -> () } = {}
-- [player] = how many times their own failed teleport has been tried again
local _retries: { [Player]: number } = setmetatable({}, { __mode = "k" })
-- [player] = true while a teleport of theirs this service made is under way:
-- the only failed teleports (TeleportInitFailed) it tries again or gives up
-- on. Not those of whatever else sends players on -- the Lobby's Onboarding,
-- taking new players to the Cutscene, tries its own again: retried here as
-- well, the two clashed, and given up on here, a new player was told
-- "Couldn't get you into the game!" (the user, 12-11)
local _teleporting: { [Player]: boolean } = {}
local _Data: any = nil
local _partyEvent: any = nil
local _invitedEvent: any = nil
local _errorEvent: any = nil

local PartyService = {}

-- ── helpers ──────────────────────────────────────────────────────

local function playerFor(userId: number): Player?
	return Players:GetPlayerByUserId(userId)
end

local function nameFor(userId: number): string
	local player = playerFor(userId)
	if player then
		return player.Name
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	return if ok and type(name) == "string" then name else ("User " .. userId)
end

local function snapshot(party: Party): any
	local members = {}
	for _, userId in party.members do
		table.insert(members, { userId = userId, name = nameFor(userId) })
	end
	return {
		id = party.id,
		leader = party.leader,
		maxSize = party.maxSize,
		teleporting = party.teleporting,
		members = members,
	}
end

local function pushToMembers(party: Party)
	local snap = snapshot(party)
	for _, userId in party.members do
		local player = playerFor(userId)
		if player then
			_partyEvent:Fire(player, snap)
		end
	end
end

local function pushLeft(userId: number)
	local player = playerFor(userId)
	if player then
		_partyEvent:Fire(player, false)
	end
end

local function removeMember(party: Party, userId: number): boolean
	local index = table.find(party.members, userId)
	if not index then
		return false
	end
	table.remove(party.members, index)
	_byUser[userId] = nil
	return true
end

local function disband(partyId: string)
	local party = _parties[partyId]
	if not party then
		return
	end
	_parties[partyId] = nil
	for _, userId in party.members do
		_byUser[userId] = nil
		pushLeft(userId)
	end
end

-- ── formation ────────────────────────────────────────────────────

function PartyService.get(userId: number): Party?
	local partyId = _byUser[userId]
	return partyId and _parties[partyId] or nil
end

function PartyService.create(userId: number, opts: { maxSize: number? }?): string
	if _byUser[userId] then
		PartyService.leave(userId)
	end
	local id = HttpService:GenerateGUID(false)
	local party: Party = {
		id = id,
		leader = userId,
		members = { userId },
		maxSize = (opts and opts.maxSize) or DEFAULT_MAX,
		teleporting = false,
	}
	_parties[id] = party
	_byUser[userId] = id
	pushToMembers(party)
	return id
end

function PartyService.invite(leaderUserId: number, targetUserId: number): (boolean, string?)
	local party = PartyService.get(leaderUserId)
	if not party then
		return false, "not in a party"
	end
	if party.leader ~= leaderUserId then
		return false, "not the leader"
	end
	if #party.members >= party.maxSize then
		return false, "party full"
	end
	if _byUser[targetUserId] then
		return false, "target already in a party"
	end
	local target = playerFor(targetUserId)
	if not target then
		return false, "target not in this server"
	end
	_invitedEvent:Fire(target, { partyId = party.id, from = nameFor(leaderUserId) })
	return true
end

function PartyService.accept(userId: number, partyId: string): (boolean, string?)
	local party = _parties[partyId]
	if not party then
		return false, "party no longer exists"
	end
	if party.teleporting then
		return false, "party is teleporting"
	end
	if #party.members >= party.maxSize then
		return false, "party full"
	end
	if _byUser[userId] then
		PartyService.leave(userId)
	end
	table.insert(party.members, userId)
	_byUser[userId] = partyId
	pushToMembers(party)
	return true
end

function PartyService.kick(leaderUserId: number, targetUserId: number): (boolean, string?)
	local party = PartyService.get(leaderUserId)
	if not party or party.leader ~= leaderUserId then
		return false, "not the leader"
	end
	if targetUserId == leaderUserId then
		return false, "cannot kick yourself"
	end
	if removeMember(party, targetUserId) then
		pushLeft(targetUserId)
		pushToMembers(party)
		return true
	end
	return false, "not a member"
end

function PartyService.leave(userId: number)
	local party = PartyService.get(userId)
	if not party then
		return
	end
	removeMember(party, userId)
	pushLeft(userId)
	if #party.members == 0 then
		disband(party.id)
		return
	end
	if party.leader == userId then
		party.leader = party.members[1]
	end
	pushToMembers(party)
end

function PartyService.disband(partyId: string)
	disband(partyId)
end

function PartyService.getParams(userId: number): any?
	local party = PartyService.get(userId)
	return party and party.params or nil
end

-- ── teleport (the fail-proof core) ───────────────────────────────

-- `player`'s teleport has failed for good: they are told (the "error" event,
-- which the lobby's client shows), and so is whatever is watching
-- (onTeleportFailed)
local function giveUp(player: Player, detail: string)
	_retries[player] = nil
	_teleporting[player] = nil
	if _errorEvent then
		_errorEvent:Fire(player, { reason = "teleport failed", detail = detail })
	end
	for _, fn in _failedObs do
		task.spawn(fn, player, detail)
	end
end

--- Fired for each player whose teleport failed for good -- the whole party's,
--- or their own once its retries ran out: fn(player, detail). They are still
--- here, and have been told.
function PartyService.onTeleportFailed(fn: (player: Player, detail: string) -> ())
	table.insert(_failedObs, fn)
end

local function safeTeleport(placeId: number, players: { Player }, options: TeleportOptions): (boolean, any)
	local attempt = 0
	local ok, result
	repeat
		ok, result = pcall(function()
			return TeleportService:TeleportAsync(placeId, players, options)
		end)
		attempt += 1
		if not ok then
			task.wait(RETRY_DELAY * attempt)
		end
	until ok or attempt >= ATTEMPT_LIMIT
	return ok, result
end

function PartyService.teleport(partyId: string, placeId: number, params: any?): (boolean, string?)
	local party = _parties[partyId]
	if not party then
		return false, "no such party"
	end
	if party.teleporting then
		return false, "already teleporting"
	end

	local players: { Player } = {}
	for _, userId in party.members do
		local player = playerFor(userId)
		if player then
			table.insert(players, player)
		end
	end
	if #players == 0 then
		return false, "no online members"
	end
	-- A fresh teleport: each of them gets their retries afresh, and a failure
	-- of theirs is this service's to deal with (_teleporting)
	for _, player in players do
		_retries[player] = nil
		_teleporting[player] = true
	end

	party.teleporting = true
	pushToMembers(party)

	-- 1) force-save every member before departure (datastore-safe)
	for _, player in players do
		local user = _Data and _Data:fromPlayer(player)
		if user then
			pcall(function()
				user:save()
			end)
		end
	end

	-- 2) reserve a server so the party lands together (retry)
	local accessCode: string?
	for attempt = 1, ATTEMPT_LIMIT do
		local ok, code = pcall(function()
			return TeleportService:ReserveServer(placeId)
		end)
		if ok and type(code) == "string" then
			accessCode = code
			break
		end
		task.wait(RETRY_DELAY * attempt)
	end
	if not accessCode then
		party.teleporting = false
		pushToMembers(party)
		for _, player in players do
			giveUp(player, "could not reserve a server")
		end
		return false, "could not reserve a server"
	end

	-- 3) options + teleport data (params travel here)
	local options = Instance.new("TeleportOptions")
	options.ReservedServerAccessCode = accessCode
	-- Flat as well, for a destination without PartyService to read directly
	-- (the gameplay place, the way its own play-again teleport writes them):
	-- each of the params, and how many are on their way, so it holds its
	-- start until all of them are in
	local data = {}
	if type(params) == "table" then
		for key, value in params do
			data[key] = value
		end
	end
	data.expectedCount = #players
	data[TELEPORT_DATA_KEY] = {
		id = party.id,
		leader = party.leader,
		members = party.members,
		params = params,
	}
	options:SetTeleportData(data)

	-- 4) teleport together; per-player failures retry into the SAME reserved server
	local ok, result = safeTeleport(placeId, players, options)
	if not ok then
		party.teleporting = false
		pushToMembers(party)
		for _, player in players do
			giveUp(player, tostring(result))
		end
		return false, "teleport failed: " .. tostring(result)
	end

	return true
end

-- ── destination reconstruction ───────────────────────────────────

--- Fired for each member as they arrive from a party teleport: fn(player, party, params).
--- Safe to register late: members who already arrived are replayed immediately, so a
--- party landing in a fresh reserved server (before your system registered) is never
--- missed. A teleport-reconstructed party is the one carrying an `expected` roster.
function PartyService.onArrived(fn: (player: Player, party: any, params: any) -> ())
	table.insert(_arrivedObs, fn)
	for _, party in _parties do
		if party.expected then
			for _, userId in party.members do
				local player = playerFor(userId)
				if player then
					task.spawn(fn, player, party, party.params)
				end
			end
		end
	end
end

--- Fired once per teleported party, when every expected member has arrived — or
--- after ASSEMBLE_TIMEOUT with whoever made it. This is where you start the match.
--- Also safe to register late: already-assembled parties are replayed immediately.
function PartyService.onAssembled(fn: (party: any, params: any) -> ())
	table.insert(_assembledObs, fn)
	for _, party in _parties do
		if party._assembled then
			task.spawn(fn, party, party.params)
		end
	end
end

local function fireAssembled(party: any)
	if party._assembled then
		return -- once only, whichever path gets there first
	end
	party._assembled = true
	for _, fn in _assembledObs do
		task.spawn(fn, party, party.params)
	end
end

-- Assembled when every member on the teleport roster is present.
local function checkAssembled(party: any)
	local expected = party.expected
	if type(expected) ~= "table" or #expected == 0 then
		return
	end
	for _, userId in expected do
		if not table.find(party.members, userId) then
			return -- still waiting on someone
		end
	end
	fireAssembled(party)
end

local function reconstructFor(player: Player)
	local ok, joinData = pcall(function()
		return player:GetJoinData()
	end)
	if not ok or type(joinData) ~= "table" then
		return
	end
	local teleportData = joinData.TeleportData
	local encoded = type(teleportData) == "table" and teleportData[TELEPORT_DATA_KEY]
	if type(encoded) ~= "table" or type(encoded.id) ~= "string" then
		return
	end

	local party = _parties[encoded.id]
	if not party then
		party = {
			id = encoded.id,
			leader = encoded.leader,
			members = {},
			-- who we EXPECT from the teleport roster (arrivals fill `members`)
			expected = encoded.members or {},
			maxSize = math.max(#(encoded.members or {}), DEFAULT_MAX),
			teleporting = false,
			params = encoded.params,
		}
		_parties[encoded.id] = party

		-- Don't wait forever: a member can always fail to arrive. Assemble with
		-- whoever made it once the window closes.
		task.delay(ASSEMBLE_TIMEOUT, function()
			if _parties[party.id] == party then
				fireAssembled(party)
			end
		end)
	end

	if not table.find(party.members, player.UserId) then
		table.insert(party.members, player.UserId)
		_byUser[player.UserId] = party.id
	end
	pushToMembers(party)

	for _, fn in _arrivedObs do
		task.spawn(fn, player, party, party.params)
	end
	checkAssembled(party)
end

-- ── lifecycle ────────────────────────────────────────────────────

function PartyService:onInit()
	local Net = shared("Net")
	_Data = shared("Data")

	local ns = Net.Server(NAMESPACE)
	_partyEvent = ns:Event("party")
	_invitedEvent = ns:Event("invited")
	_errorEvent = ns:Event("error")

	-- client-driven actions (handlers receive the wrapped user via the swap)
	ns:Rpc("create"):OnRequest(function(user, opts)
		return { partyId = PartyService.create(user.UserId, type(opts) == "table" and opts or nil) }
	end)
	ns:Rpc("invite"):OnRequest(function(user, targetUserId)
		local ok, reason = PartyService.invite(user.UserId, tonumber(targetUserId) or -1)
		return { ok = ok, reason = reason }
	end)
	ns:Rpc("accept"):OnRequest(function(user, partyId)
		local ok, reason = PartyService.accept(user.UserId, tostring(partyId))
		return { ok = ok, reason = reason }
	end)
	ns:Event("leave"):On(function(user)
		PartyService.leave(user.UserId)
	end)
	ns:Rpc("kick"):OnRequest(function(user, targetUserId)
		local ok, reason = PartyService.kick(user.UserId, tonumber(targetUserId) or -1)
		return { ok = ok, reason = reason }
	end)
	-- No teleport request from clients: one could send itself and its party,
	-- with any data, to any place in the experience. Teleports start on the
	-- server only (LobbyService, as a room launches).

	-- destination reconstruction on arrival
	Players.PlayerAdded:Connect(reconstructFor)
	for _, player in Players:GetPlayers() do
		task.spawn(reconstructFor, player)
	end

	-- source cleanup: a member leaving (incl. teleporting away) drops from the party
	Players.PlayerRemoving:Connect(function(player)
		_teleporting[player] = nil
		PartyService.leave(player.UserId)
	end)

	-- per-player teleport failures → retry into the SAME reserved server, up to
	-- PLAYER_RETRY_LIMIT times (each a little later than the last), then give
	-- up on them and tell them -- rather than trying forever, unseen
	TeleportService.TeleportInitFailed:Connect(function(player, result, message, placeId, options)
		-- (only a teleport this service made: anything else's is its own to try again)
		if not _teleporting[player] then
			return
		end
		local tries = _retries[player] or 0
		if RETRYABLE[result] and options and tries < PLAYER_RETRY_LIMIT then
			_retries[player] = tries + 1
			task.wait(RETRY_DELAY * (tries + 1))
			if not player.Parent then
				return
			end
			local ok, err = safeTeleport(placeId, { player }, options)
			if not ok then
				giveUp(player, tostring(err))
			end
			return
		end
		if player.Parent then
			giveUp(player, tostring(message))
		end
	end)
end

return PartyService
