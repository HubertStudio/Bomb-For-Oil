--!nonstrict

--[=[
	The leaderboards on the boards tagged Redis -- Waves, Kills, Tickets, out of
	every player there is -- kept in Upstash Redis: a sorted set per board of
	Roblox user ids and their scores, its top RANK_CAP. Nothing else is stored:
	names are looked up from the ids after reading (UserService), and kept on
	this server once known.

	One request per player per visit, as they join the lobby: it saves their
	scores as they stand -- what they earned in their last game -- then reads,
	for each board, their rank and the rows around them: HALF above, them, HALF
	below (WINDOW_SCRIPT). Their scores are also sent as they leave any place,
	the gameplay place and the tutorial included (LeaderboardSubmitService), so
	a run they never come back to the lobby from still counts.

	Upstash bills every command, the ones inside a script included, so the
	script runs as few as it can: 10 for three boards, 13 at the very most --
	only once a board is full and the player is below its top RANK_CAP. The
	boards are trimmed back to their top RANK_CAP on one server start in
	twenty (TRIM_CHANCE).

	Near the top a player's rows are the first 2 * HALF + 1, near the bottom the
	last; below the top RANK_CAP, or with nothing to rank, the last 2 * HALF,
	with their own row under them (RedisLeaderboardController).

	A board says which leaderboard it is the way the old ones did, by its Domain
	and Type attributes, and is told its Redis key back (RedisKey) for the client
	to match the rows to it.
]=]

local UserService = game:GetService("UserService")

local Observers = shared("Observers")
local Net = shared("Net")
local Users = shared("Data")
local Upstash = shared("Upstash")

local ns = Net.Server("RedisLeaderboard")
local getWindowRpc = ns:Rpc("GetWindow")

local TAG = "Redis"

-- Players kept on a board; below them they fall off
local RANK_CAP = 100000
-- Rows shown either side of the player
local HALF = 25

local KEY_PREFIX = "lb:"

-- Seconds a client's request waits for its rows, under the client's own 10
local WINDOW_WAIT = 8
-- Seconds a join waits for the boards to be found, on a server just started
local BOARDS_WAIT = 5
-- Seconds after starting before the boards are trimmed, so they have been found
local TRIM_DELAY = 10
-- The share of server starts that trim the boards. A board only grows past
-- RANK_CAP a little between trims, and reading never goes below it, so every
-- start doing it would only spend three writes removing nothing.
local TRIM_CHANCE = 0.05
-- The most ids UserService looks up in one call
local NAMES_PER_LOOKUP = 200

-- The Days board ranks Waves now: a board still marked with the old Domain is
-- taken as the new one
local RENAMED_DOMAINS = {
	DaysLeaderboard = "WavesLeaderboard",
}

-- What each leaderboard ranks: a player's (userId, value), or nothing at 0
local HOOKS = {
	WavesLeaderboard = shared("MaxWaves"),
	KillsLeaderboard = shared("MaxKills"),
	TicketsLeaderboard = shared("MaxTickets"),
}

--[=[
	The join, in Redis so it is one request however many boards:

	  KEYS     the boards
	  ARGV     userId, RANK_CAP, HALF, then a score per board ("" for none)

	Saves each score first. Then per board, two commands for a player on it:
	their rank, and one range of up to 3 * HALF + 1 rows -- 2 * HALF above them,
	so near the bottom there are enough to fill the window upwards -- cut down
	here to the 2 * HALF + 1 shown. Off it, the board's size and its last 2 *
	HALF.

	Returns per board { rank (0 off it), first rank shown, { id, score, ... },
	size (off it only) }. Nothing in it is nil, so arrays come back whole.
]=]
local WINDOW_SCRIPT = [[
local member = ARGV[1]
local cap = tonumber(ARGV[2])
local half = tonumber(ARGV[3])
for i, key in ipairs(KEYS) do
	local score = ARGV[3 + i]
	if score ~= nil and score ~= "" then
		redis.call("ZADD", key, score, member)
	end
end
local out = {}
for i, key in ipairs(KEYS) do
	local rank = redis.call("ZREVRANK", key, member)
	local first
	local rows
	local size = 0
	if rank and rank < cap then
		local from = math.max(0, rank - 2 * half)
		local to = math.min(math.max(rank + half, 2 * half), cap - 1)
		local flat = redis.call("ZREVRANGE", key, from, to, "WITHSCORES")
		local count = #flat / 2
		local own = rank - from
		local start = math.max(0, own - half)
		local last = math.min(count - 1, start + 2 * half)
		start = math.max(0, last - 2 * half)
		rows = {}
		for j = start, last do
			rows[#rows + 1] = flat[2 * j + 1]
			rows[#rows + 1] = flat[2 * j + 2]
		end
		first = from + start
		rank = rank + 1
	else
		size = math.min(redis.call("ZCARD", key), cap)
		first = math.max(0, size - 2 * half)
		rows = {}
		if size > 0 then
			rows = redis.call("ZREVRANGE", key, first, size - 1, "WITHSCORES")
		end
		rank = 0
	end
	out[i] = { rank, first + 1, rows, size }
end
return out
]]

local RedisLeaderboardService = {
	-- [Redis key] = { hook } for every board in the map
	_boards = {},
	-- [Player] = { done, window } -- their rows, read as they joined
	_windows = {},
	-- [userId] = their name, for every id looked up on this server
	_names = {},
}

-- The Player behind a Net caller: the wrapped user once their data is in, the
-- raw Player before it
local function toPlayer(user): Player?
	if type(user) == "table" and type(user.getInstance) == "function" then
		return user:getInstance()
	end
	return if typeof(user) == "Instance" and user:IsA("Player") then user else nil
end

-- Each board's score for `player` right now, as a string ("" for none), by key
local function scoresOf(self, player: Player): { [string]: string }
	local scores = {}
	for key, board in self._boards do
		local _, value = board.hook(player)
		scores[key] = if value then tostring(value) else ""
	end
	return scores
end

--[=[
	Looks up the names of the ids not known on this server yet, as few calls
	as it takes. One the lookup misses is left nameless: the client asks for it
	on its own (RedisBoard).
]=]
function RedisLeaderboardService:_lookUpNames(ids: { number })
	local missing, seen = {}, {}
	for _, id in ids do
		if not self._names[id] and not seen[id] then
			seen[id] = true
			table.insert(missing, id)
		end
	end
	for from = 1, #missing, NAMES_PER_LOOKUP do
		local batch = table.move(missing, from, math.min(from + NAMES_PER_LOOKUP - 1, #missing), 1, {})
		local ok, infos = pcall(UserService.GetUserInfosByUserIdsAsync, UserService, batch)
		if ok then
			for _, info in infos do
				self._names[info.Id] = info.Username
			end
		else
			warn(("[RedisLeaderboard] looking up %d names failed: %s"):format(#batch, tostring(infos)))
		end
	end
end

--[=[
	Saves `player`'s scores and reads their rows on every board, in one
	request, keeping the rows -- with names put to the ids -- for the client to
	ask for (GetWindow).
]=]
function RedisLeaderboardService:_join(player: Player)
	local state = { done = false, window = nil }
	self._windows[player] = state

	local waited = 0
	while next(self._boards) == nil and waited < BOARDS_WAIT do
		waited += task.wait(0.25)
	end
	local keys = {}
	for key in self._boards do
		table.insert(keys, key)
	end
	if #keys == 0 then
		if not self._warnedNoBoards then
			self._warnedNoBoards = true
			warn(("[RedisLeaderboard] no boards tagged '%s' in the map -- nothing read or written. "
				.. "Tag the leaderboard models %s (instead of Leaderboard)."):format(TAG, TAG))
		end
		state.done = true
		return
	end

	local scores = scoresOf(self, player)
	local args = { "EVAL", WINDOW_SCRIPT, tostring(#keys) }
	for _, key in keys do
		table.insert(args, key)
	end
	table.insert(args, tostring(player.UserId))
	table.insert(args, tostring(RANK_CAP))
	table.insert(args, tostring(HALF))
	for _, key in keys do
		table.insert(args, scores[key])
	end

	local result, why = Upstash.command(args)
	if type(result) ~= "table" then
		warn(("[RedisLeaderboard] reading %s's boards failed: %s"):format(player.Name, tostring(why)))
		state.done = true
		return
	end

	local window = {}
	local ids = {}
	for index, key in keys do
		local board = result[index]
		if type(board) == "table" then
			local flat = board[3] or {}
			local rows = {}
			for j = 1, #flat, 2 do
				local id = tonumber(flat[j])
				table.insert(rows, { id = id, score = tonumber(flat[j + 1]) })
				table.insert(ids, id)
			end
			window[key] = {
				rank = tonumber(board[1]) or 0,
				first = tonumber(board[2]) or 1,
				rows = rows,
				score = tonumber(scores[key]),
				-- Off a board that is full: below its top RANK_CAP
				full = (tonumber(board[4]) or 0) >= RANK_CAP,
			}
		end
	end

	self:_lookUpNames(ids)
	for _, board in window do
		for _, row in board.rows do
			row.name = self._names[row.id]
		end
	end

	state.window = window
	state.done = true
end

-- Each board back to its top RANK_CAP, in one request
function RedisLeaderboardService:_trim()
	local commands = {}
	for key in self._boards do
		table.insert(commands, { "ZREMRANGEBYRANK", key, "0", tostring(-(RANK_CAP + 1)) })
	end
	if #commands == 0 then
		return
	end
	local _, why = Upstash.pipeline(commands)
	if why then
		warn(("[RedisLeaderboard] trimming the boards failed: %s"):format(why))
	end
end

function RedisLeaderboardService:onStart()
	Observers.observeTag(TAG, function(model)
		local oldDomain = model:GetAttribute("Domain")
		local domain = RENAMED_DOMAINS[oldDomain] or oldDomain
		local hook = domain and HOOKS[domain]
		if not hook then
			warn(("[RedisLeaderboard] %s: no leaderboard for Domain '%s'"):format(model:GetFullName(), tostring(oldDomain)))
			return function() end
		end

		local key = KEY_PREFIX .. domain .. (model:GetAttribute("Type") or "")
		model:SetAttribute("RedisKey", key)
		if not self._boards[key] then
			self._boards[key] = { hook = hook }
		end
		return function() end
	end)

	Users:onReady(function(user)
		local player = user:getInstance()
		if player then
			self:_join(player)
		end
	end)

	Users:onLeaving(function(user)
		local player = user:getInstance()
		if player then
			self._windows[player] = nil
		end
	end)

	if math.random() < TRIM_CHANCE then
		task.delay(TRIM_DELAY, function()
			self:_trim()
		end)
	end

	-- A client's rows, once read: waits for the read when it is still going
	getWindowRpc:OnRequest(function(user)
		local player = toPlayer(user)
		if not player then
			return nil
		end
		local deadline = os.clock() + WINDOW_WAIT
		local state = self._windows[player]
		while not (state and state.done) and os.clock() < deadline do
			task.wait(0.2)
			state = self._windows[player]
		end
		return state and state.window
	end)
end

return RedisLeaderboardService
