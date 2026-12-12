--[[
	Aether.Stores  (server-only DataStore safety layer)

	One budget-aware, retried gateway over every persistent store, so no feature
	ever calls DataStoreService/MemoryStoreService raw. Access with shared("Stores").

	  Stores.data(name, scope?)     — key/value DataStore handle
	    :get(key)                   → value
	    :set(key, value, userIds?)  → ok
	    :update(key, fn)            → value (transform, retried)
	    :increment(key, delta)      → value
	    :remove(key)                → ok

	  Stores.ordered(name, scope?)  — OrderedDataStore handle (leaderboards)
	    :set(key, value)            → ok
	    :increment(key, delta)      → value
	    :remove(key)                → ok
	    :top(count, ascending?)     → { { key = string, value = number }, ... }

	  Stores.memory(name)           — MemoryStore hash map (live/ephemeral, TTL)
	    :get(key)                   → value
	    :set(key, value, ttl?)      → ok
	    :update(key, fn, ttl?)      → value
	    :remove(key)                → ok

	  GDPR / right-to-erasure:
	    Stores.registerErasable(fn) — fn(userId) purges that user in a store
	    Stores.erase(userId)        → ok, { failures }  (kicks if online, purges all)

	  Health:
	    Stores.isHealthy()          — false while DataStore looks degraded (outage mode)
]]

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")

assert(RunService:IsServer(), "Aether.Stores can only be used on the server")

local MemoryStoreService: any = nil
do
	local ok, service = pcall(game.GetService, game, "MemoryStoreService")
	if ok then
		MemoryStoreService = service
	end
end

local RequestType = Enum.DataStoreRequestType

-- ── retry / budget ───────────────────────────────────────────────

local MAX_ATTEMPTS = 5
local BASE_BACKOFF = 1 -- seconds, doubled each retry
local QUEUE_WARN = 100 -- warn if the request backlog grows this large (over-issuing)

local _consecutiveFailures = 0
local OUTAGE_THRESHOLD = 6

local function markResult(ok: boolean)
	if ok then
		_consecutiveFailures = 0
	else
		_consecutiveFailures += 1
	end
end

-- Yield until there is budget for `requestType`. Crucially there is NO cap and NO
-- "proceed anyway" — a DataStore request is never issued without budget, so Roblox's
-- internal request queue can never fill and drop. MemoryStore has no budget API (nil).
local function waitForBudget(requestType: Enum.DataStoreRequestType?)
	if requestType == nil then
		return
	end
	while DataStoreService:GetRequestBudgetForRequestType(requestType) < 1 do
		task.wait(0.3)
	end
end

-- Run `fn` with budget gating + exponential backoff on transient errors.
local function runGated(label: string, requestType: Enum.DataStoreRequestType?, fn: () -> any): (boolean, any)
	local lastErr: any = "unknown error"
	for tries = 1, MAX_ATTEMPTS do
		waitForBudget(requestType)
		local ok, result = pcall(fn)
		if ok then
			markResult(true)
			return true, result
		end
		lastErr = result
		markResult(false)
		if tries < MAX_ATTEMPTS then
			task.wait(BASE_BACKOFF * 2 ^ (tries - 1))
		end
	end
	warn(("Aether.Stores: %s failed after %d attempts — %s"):format(label, MAX_ATTEMPTS, tostring(lastErr)))
	return false, lastErr
end

-- Every budget-managed (DataStore / OrderedDataStore) request goes through ONE
-- serialized worker. Only one request is ever in flight, and it is only issued when
-- budget exists — so it is structurally impossible to flood the queue. Callers block
-- until their job completes. MemoryStore ops (requestType == nil) have their own quota
-- and run directly, off this queue.
local _queue: { any } = {}

task.spawn(function()
	while true do
		local job = table.remove(_queue, 1)
		if job then
			job.ok, job.result = runGated(job.label, job.requestType, job.fn)
			job.done = true
		else
			task.wait()
		end
	end
end)

local function attempt(label: string, requestType: Enum.DataStoreRequestType?, fn: () -> any): (boolean, any)
	if requestType == nil then
		return runGated(label, nil, fn) -- MemoryStore: separate quota, no serialization
	end

	local job = { label = label, requestType = requestType, fn = fn, done = false, ok = false, result = nil }
	table.insert(_queue, job)
	if #_queue >= QUEUE_WARN then
		warn(
			("Aether.Stores: request backlog is %d — a caller is issuing DataStore requests faster than budget allows (requests are queued, never dropped)"):format(
				#_queue
			)
		)
	end
	while not job.done do
		task.wait()
	end
	return job.ok, job.result
end

-- ── module ───────────────────────────────────────────────────────

local Stores = {}

local _erasables: { (userId: number) -> () } = {}
local _dataCache: { [string]: any } = {}
local _orderedCache: { [string]: any } = {}
local _memoryCache: { [string]: any } = {}

function Stores.isHealthy(): boolean
	return _consecutiveFailures < OUTAGE_THRESHOLD
end

-- ── key/value DataStore ──────────────────────────────────────────

function Stores.data(name: string, scope: string?)
	local cacheKey = name .. "\0" .. (scope or "")
	local existing = _dataCache[cacheKey]
	if existing then
		return existing
	end

	local store = DataStoreService:GetDataStore(name, scope)
	local handle = {}

	function handle:get(key: string): any
		local ok, value = attempt("data:get " .. name, RequestType.GetAsync, function()
			return store:GetAsync(key)
		end)
		return if ok then value else nil
	end

	function handle:set(key: string, value: any, userIds: { number }?): boolean
		local ok = attempt("data:set " .. name, RequestType.SetIncrementAsync, function()
			return store:SetAsync(key, value, userIds)
		end)
		return ok
	end

	function handle:update(key: string, transform: (current: any) -> any): any
		local ok, value = attempt("data:update " .. name, RequestType.UpdateAsync, function()
			return store:UpdateAsync(key, function(current)
				return transform(current)
			end)
		end)
		return if ok then value else nil
	end

	function handle:increment(key: string, delta: number): any
		local ok, value = attempt("data:increment " .. name, RequestType.SetIncrementAsync, function()
			return store:IncrementAsync(key, delta)
		end)
		return if ok then value else nil
	end

	function handle:remove(key: string): boolean
		local ok = attempt("data:remove " .. name, RequestType.SetIncrementAsync, function()
			return store:RemoveAsync(key)
		end)
		return ok
	end

	_dataCache[cacheKey] = handle
	return handle
end

-- ── OrderedDataStore (leaderboards) ──────────────────────────────

function Stores.ordered(name: string, scope: string?)
	local cacheKey = name .. "\0" .. (scope or "")
	local existing = _orderedCache[cacheKey]
	if existing then
		return existing
	end

	local store = DataStoreService:GetOrderedDataStore(name, scope)
	local handle = {}

	function handle:set(key: string, value: number): boolean
		local ok = attempt("ordered:set " .. name, RequestType.SetIncrementSortedAsync, function()
			return store:SetAsync(key, value)
		end)
		return ok
	end

	function handle:increment(key: string, delta: number): any
		local ok, value = attempt("ordered:increment " .. name, RequestType.SetIncrementSortedAsync, function()
			return store:IncrementAsync(key, delta)
		end)
		return if ok then value else nil
	end

	function handle:remove(key: string): boolean
		local ok = attempt("ordered:remove " .. name, RequestType.SetIncrementSortedAsync, function()
			return store:RemoveAsync(key)
		end)
		return ok
	end

	function handle:top(count: number, ascending: boolean?): { { key: string, value: number } }
		local pageSize = math.clamp(count, 1, 100)
		local ok, pages = attempt("ordered:top " .. name, RequestType.GetSortedAsync, function()
			return store:GetSortedAsync(ascending == true, pageSize)
		end)
		local results = {}
		if ok and pages then
			for _, entry in pages:GetCurrentPage() do
				table.insert(results, { key = tostring(entry.key), value = entry.value })
				if #results >= count then
					break
				end
			end
		end
		return results
	end

	_orderedCache[cacheKey] = handle
	return handle
end

-- ── MemoryStore hash map (live / ephemeral) ──────────────────────

function Stores.memory(name: string)
	assert(MemoryStoreService, "Aether.Stores.memory: MemoryStoreService is unavailable")
	local existing = _memoryCache[name]
	if existing then
		return existing
	end

	local map = MemoryStoreService:GetHashMap(name)
	local handle = {}

	function handle:get(key: string): any
		local ok, value = attempt("memory:get " .. name, nil, function()
			return map:GetAsync(key)
		end)
		return if ok then value else nil
	end

	function handle:set(key: string, value: any, ttl: number?): boolean
		local expiration = ttl or 2592000 -- 30 days, MemoryStore max
		local ok = attempt("memory:set " .. name, nil, function()
			return map:SetAsync(key, value, expiration)
		end)
		return ok
	end

	function handle:update(key: string, transform: (current: any) -> any, ttl: number?): any
		local expiration = ttl or 2592000
		local ok, value = attempt("memory:update " .. name, nil, function()
			return map:UpdateAsync(key, function(current)
				return transform(current)
			end, expiration)
		end)
		return if ok then value else nil
	end

	function handle:remove(key: string): boolean
		local ok = attempt("memory:remove " .. name, nil, function()
			return map:RemoveAsync(key)
		end)
		return ok
	end

	_memoryCache[name] = handle
	return handle
end

-- ── GDPR / right-to-erasure ──────────────────────────────────────

--- Register a purge function called for each user during `Stores.erase`. Each
--- store that holds per-user data should register one.
function Stores.registerErasable(fn: (userId: number) -> ())
	table.insert(_erasables, fn)
end

--- Purge all stored data for `userId` across every registered store. Kicks the
--- player first if they are online (so their live session releases). Returns
--- (ok, failures) where `failures` lists erasables that errored.
function Stores.erase(userId: number): (boolean, { string })
	local player = Players:GetPlayerByUserId(userId)
	if player then
		-- Kick, then wait for the session's final save + release to complete before
		-- purging, so the release-time save can't re-create the key after removal.
		player:Kick("[Aether] Your data is being removed at your request.")
		local deadline = os.clock() + 30
		while Players:GetPlayerByUserId(userId) and os.clock() < deadline do
			task.wait(0.5)
		end
		task.wait(5) -- grace for the async EndSession save to flush
	end

	local failures = {}
	for index, fn in _erasables do
		local ok, err = pcall(fn, userId)
		if not ok then
			table.insert(failures, ("erasable #%d: %s"):format(index, tostring(err)))
		end
	end

	if #failures > 0 then
		warn(("Aether.Stores.erase(%d): %d erasable(s) failed"):format(userId, #failures))
	end
	return #failures == 0, failures
end

return Stores
