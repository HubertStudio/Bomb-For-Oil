--[[
	Aether.Leaderboards (Server authority)

	OrderedDataStore-backed boards behind the DataStore safety layer, with an
	optional auto-track from a data field, top-N caching, and client replication.
	Access with shared("Leaderboards") on the server.

	  Leaderboards.define({
	      coins = { limit = 100, track = "coins", ascending = false },
	  })
	  Leaderboards.submit(userId, boardId, value)
	  Leaderboards.top(boardId)  → { { userId, value, name }, ... }
]]

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

assert(RunService:IsServer(), "Aether.Leaderboards (server) can only be used on the server")

local NAMESPACE = "AetherLeaderboards"
local REFRESH = 60
local SUBMIT_FLUSH = 60 -- seconds between coalesced auto-track writes

local _boards: { [string]: any } = {}
local _nameCache: { [number]: string } = {}
-- Coalesced auto-track submissions: boardId → userId → latest value. Written on a
-- timer (and on leave), never per data-field change, to stay within DataStore budget.
local _pending: { [string]: { [number]: number } } = {}
local _Data: any = nil
local _Stores: any = nil
local _topEvent: any = nil

local function nameOf(userId: number): string
	local cached = _nameCache[userId]
	if cached then
		return cached
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	local result = if ok and type(name) == "string" then name else ("User " .. userId)
	_nameCache[userId] = result
	return result
end

local Leaderboards = {}

function Leaderboards.define(defs: { [string]: any })
	for id, def in defs do
		_boards[id] = {
			store = _Stores.ordered("LB_" .. id),
			limit = def.limit or 100,
			track = def.track,
			ascending = def.ascending == true,
			top = {},
		}
	end
end

function Leaderboards.submit(userId: number, boardId: string, value: number)
	local board = _boards[boardId]
	if board then
		board.store:set(tostring(userId), math.floor(value))
	end
end

function Leaderboards.top(boardId: string): { any }
	local board = _boards[boardId]
	return if board then board.top else {}
end

-- Buffer the latest value for a user; the actual DataStore write happens on the
-- flush timer (or on leave). Prevents a write per data-field change.
local function queueSubmit(userId: number, boardId: string, value: number)
	local board = _pending[boardId]
	if not board then
		board = {}
		_pending[boardId] = board
	end
	board[userId] = value
end

-- Flush a single user's pending values immediately (used on leave).
local function flushUser(userId: number)
	for boardId, users in _pending do
		local value = users[userId]
		if value ~= nil then
			users[userId] = nil
			Leaderboards.submit(userId, boardId, value)
		end
	end
end

-- Flush all pending values, spacing writes so a burst can't fill the queue.
local function flushAll()
	for boardId, users in _pending do
		for userId, value in users do
			users[userId] = nil
			Leaderboards.submit(userId, boardId, value)
			task.wait(0.3)
		end
	end
end

local function refreshBoard(boardId: string)
	local board = _boards[boardId]
	if not board then
		return
	end
	local entries = board.store:top(board.limit, board.ascending)
	local resolved = {}
	for _, entry in entries do
		local userId = tonumber(entry.key) or 0
		table.insert(resolved, { userId = userId, value = entry.value, name = nameOf(userId) })
	end
	board.top = resolved
	if _topEvent then
		_topEvent:FireAll({ board = boardId, top = resolved })
	end
end

function Leaderboards._setup(net: any, Data: any, Stores: any)
	_Data = Data
	_Stores = Stores

	local ns = net.Server(NAMESPACE)
	_topEvent = ns:Event("top")

	-- Send current boards to a client on request / join.
	ns:Event("requestBoards"):On(function(user: any)
		local player = if type(user) == "table" and user.getInstance then user:getInstance() else user
		for boardId, board in _boards do
			_topEvent:Fire(player, { board = boardId, top = board.top })
		end
	end)
	Data:onReady(function(user)
		for boardId, board in _boards do
			_topEvent:Fire(user, { board = boardId, top = board.top })
		end
		-- Auto-track: mirror a data field onto the board. Coalesced (queueSubmit),
		-- so many rapid changes become a single periodic write, not a write each time.
		for boardId, board in _boards do
			if board.track then
				user:observe(board.track, function(value)
					if type(value) == "number" then
						queueSubmit(user.UserId, boardId, value)
					end
				end)
			end
		end
	end)

	-- Persist a leaving player's latest tracked value immediately.
	Data:onLeaving(function(user)
		flushUser(user.UserId)
	end)

	-- Periodic top-N refresh + broadcast.
	task.spawn(function()
		while true do
			for boardId in _boards do
				refreshBoard(boardId)
				task.wait(1) -- spread the DataStore reads
			end
			task.wait(REFRESH)
		end
	end)

	-- Periodic coalesced flush of auto-tracked values.
	task.spawn(function()
		while true do
			task.wait(SUBMIT_FLUSH)
			flushAll()
		end
	end)

	game:BindToClose(flushAll)
end

return Leaderboards
