--[[
	Aether.Ops (Server authority)  — moderation + compensation

	Cross-server admin actions built on the DataStore safety layer + MessagingService.
	Access with shared("Ops") on the server.

	  Ops.announce(text)                       — broadcast a message to every server's clients
	  Ops.ban(userId, reason, expiresAt?)      — persistent ban (kicks if online)
	  Ops.unban(userId)
	  Ops.isBanned(userId)                     → (banned, reason?)
	  Ops.registerCompensation(id, fn)         — fn(user) applies a named compensation grant
	  Ops.issueCompensation(id)                — every player (incl. offline) claims it on next join
]]

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

assert(RunService:IsServer(), "Aether.Ops can only be used on the server")

local MessagingService: any = nil
do
	local ok, service = pcall(game.GetService, game, "MessagingService")
	if ok then
		MessagingService = service
	end
end

local NAMESPACE = "AetherOps"
local BAN_STORE = "AetherBans"
local COMP_STORE = "AetherComps"
local COMP_KEY = "issued"
local ANNOUNCE_TOPIC = "AetherAnnounce"
local CLAIMED_COMPS_KEY = "__claimedComps"
local MAX_ISSUED = 50
local MAX_CLAIMED = 100

-- ── state ────────────────────────────────────────────────────────

local _bans: any = nil
local _comps: any = nil
local _Data: any = nil
local _announceEvent: any = nil
local _compGrants: { [string]: (user: any) -> () } = {}

local Ops = {}

-- ── announcements ────────────────────────────────────────────────

local function broadcastLocal(text: string)
	if _announceEvent then
		_announceEvent:FireAll({ text = text })
	end
end

function Ops.announce(text: string)
	broadcastLocal(text)
	if MessagingService then
		pcall(function()
			MessagingService:PublishAsync(ANNOUNCE_TOPIC, text)
		end)
	end
end

-- ── bans ─────────────────────────────────────────────────────────

function Ops.ban(userId: number, reason: string?, expiresAt: number?)
	if _bans then
		_bans:set(tostring(userId), { reason = reason or "Banned", expiresAt = expiresAt })
	end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		player:Kick("[Aether] " .. (reason or "You are banned."))
	end
end

function Ops.unban(userId: number)
	if _bans then
		_bans:remove(tostring(userId))
	end
end

function Ops.isBanned(userId: number): (boolean, string?)
	if not _bans then
		return false
	end
	local record = _bans:get(tostring(userId))
	if type(record) ~= "table" then
		return false
	end
	if record.expiresAt and os.time() >= record.expiresAt then
		_bans:remove(tostring(userId)) -- expired: clean up
		return false
	end
	return true, record.reason
end

-- ── compensation (offline-capable) ───────────────────────────────

function Ops.registerCompensation(id: string, fn: (user: any) -> ())
	_compGrants[id] = fn
end

-- Record an issued compensation id in the global list so every player claims it
-- (once) on their next join to any server. The grant logic lives in code (registered
-- via registerCompensation); only the id is persisted.
function Ops.issueCompensation(id: string)
	if not _comps then
		return
	end
	_comps:update(COMP_KEY, function(current)
		local list = if type(current) == "table" then current else {}
		table.insert(list, { id = id, at = os.time() })
		while #list > MAX_ISSUED do
			table.remove(list, 1)
		end
		return list
	end)
end

local function drainCompensation(user: any)
	if not _comps then
		return
	end
	local issued = _comps:get(COMP_KEY)
	if type(issued) ~= "table" then
		return
	end
	local claimed = user:get(CLAIMED_COMPS_KEY)
	local claimedList = if type(claimed) == "table" then table.clone(claimed) else {}
	local changed = false
	for _, entry in issued do
		if not table.find(claimedList, entry.id) and _compGrants[entry.id] then
			local ok, err = pcall(_compGrants[entry.id], user)
			if ok then
				table.insert(claimedList, entry.id)
				changed = true
			else
				warn(("Aether.Ops: compensation '%s' failed — %s"):format(entry.id, tostring(err)))
			end
		end
	end
	if changed then
		while #claimedList > MAX_CLAIMED do
			table.remove(claimedList, 1)
		end
		user:set(CLAIMED_COMPS_KEY, claimedList)
		user:save()
	end
end

-- ── setup (called by Aether.Launch) ──────────────────────────────

function Ops._setup(net: any, Data: any, Stores: any)
	_Data = Data
	_bans = Stores.data(BAN_STORE)
	_comps = Stores.data(COMP_STORE)

	local ns = net.Server(NAMESPACE)
	_announceEvent = ns:Event("announce")

	-- Ban check as early as possible.
	local function checkBan(player: Player)
		local banned, reason = Ops.isBanned(player.UserId)
		if banned then
			player:Kick("[Aether] " .. (reason or "You are banned."))
		end
	end
	Players.PlayerAdded:Connect(function(player)
		task.spawn(checkBan, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(checkBan, player)
	end

	-- Compensation drain on load.
	Data:onReady(function(user)
		task.spawn(drainCompensation, user)
	end)

	-- Cross-server announcements.
	if MessagingService then
		task.spawn(function()
			pcall(function()
				MessagingService:SubscribeAsync(ANNOUNCE_TOPIC, function(message)
					if type(message.Data) == "string" then
						broadcastLocal(message.Data)
					end
				end)
			end)
		end)
	end
end

return Ops
