--[[
	Aether.Data (Server authority)
	Server-only. Loads player profiles, runs migrations, validates every write
	against the schema, tracks field-level dirtiness, and replicates changes to
	each client's `Data` mirror. Uses the Net package for replication and
	ProfileStore for persistence.

	Access with `shared("Data")` on the server.

	Config (Aether.Launch's Data):
	  schema, store, strict
	  loadGate(player) -> bool  — optional: a player is loaded only once it says
	                              they stay (it may yield); one it turns away
	                              never has a session started here at all

	Module API:
	  Data:get(userId)       — wrapped user, or nil if not loaded
	  Data:getAll()          — array of loaded wrapped users
	  Data:onReady(fn)       — fn(user) when a user's data loads (fires for already-loaded)
	  Data:onLeaving(fn)     — fn(user) just before a session ends (data still writable)

	Wrapped user:
	  user.UserId / user.Name
	  user.data                 — deep read-only proxy over the profile data
	  user:get(key)             — read (supports "a/b" nested paths)
	  user:set(key, value)      — validated write
	  user:add(key, n, opts?)   — checked numeric add; opts.clamp clamps to schema bounds
	  user:give(key, n)         — add(+n)
	  user:take(key, n, opts?)  — subtract; refuses to go below 0 unless opts.clamp
	  user:push(key, value)     — append to a list field (validates item + capacity)
	  user:pull(key, value)     — remove first occurrence from a list field
	  user:toggle(key)          — flip a boolean field
	  user:transaction(fn)      — atomic multi-field write; all-or-nothing
	  user:observe(key, fn)     — server observer, fires immediately + on change; returns disconnect
	  user:save()               — force an immediate persistent save (use after paid grants)
	  user:getInstance()        — the raw Roblox Player
]]

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

assert(RunService:IsServer(), "Aether.Data (server) can only be used on the server")

local DATA_EVENT = "playerData"
local REQUEST_EVENT = "requestData"
local NAMESPACE = "Aether"

-- ── state ────────────────────────────────────────────────────────

local _profiles: { [number]: any } = {}
local _cache: { [number]: any } = {}
-- Player-instance-keyed user lookup for the Net user-swap resolver: one hash probe,
-- no `.UserId` boundary read on the packet hot path.
local _userByPlayer: { [Player]: any } = {}
local _dirty: { [number]: { [string]: boolean } } = {}
local _observers: { [number]: { [string]: { (value: any) -> () } } } = {}
local _onReadyCallbacks: { (user: any) -> () } = {}
local _onLeavingCallbacks: { (user: any) -> () } = {}
local _loading: { [Player]: boolean } = {}
local _dataEvent: any = nil
local _schema: any = nil
local _serverOnlyKeys: { [string]: boolean } = {}
local _strict = false

local _flushScheduled = false
local flushDirty -- forward declaration

-- ── helpers ──────────────────────────────────────────────────────

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for key, nested in value do
		copy[key] = deepCopy(nested)
	end
	return copy
end

local function failOrWarn(msg: string): boolean
	if _strict then
		error(msg, 3)
	else
		warn(msg)
	end
	return false
end

local function rootKeyOf(path: string): string
	local slash = string.find(path, "/", 1, true)
	return if slash then string.sub(path, 1, slash - 1) else path
end

local function resolvePath(root: { [string]: any }, path: string): ({ [string]: any }, string)
	if not string.find(path, "/", 1, true) then
		return root, path
	end
	local parts = string.split(path, "/")
	local tbl = root
	for index = 1, #parts - 1 do
		local part = parts[index]
		if type(tbl[part]) ~= "table" then
			error(("Aether.Data: path '%s' — '%s' is not a table"):format(path, part), 3)
		end
		tbl = tbl[part]
	end
	return tbl, parts[#parts]
end

-- ── deep read-only proxy (data view) ─────────────────────────────

local READONLY_MSG = "Aether.Data: user.data is read-only — use get/set/add/give/take/push/pull/toggle"
local _roProxies: { [any]: any } = setmetatable({}, { __mode = "k" })

local function makeReadOnly(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local existing = _roProxies[value]
	if existing then
		return existing
	end
	local proxy = setmetatable({}, {
		__index = function(_, key)
			return makeReadOnly(value[key])
		end,
		__newindex = function()
			warn(READONLY_MSG)
		end,
		__iter = function()
			return function(_, key)
				local nextKey, nextValue = next(value, key)
				return nextKey, makeReadOnly(nextValue)
			end
		end,
		__len = function()
			return #value
		end,
	})
	_roProxies[value] = proxy
	return proxy
end

-- ── dirty tracking / replication ─────────────────────────────────

local function ensureFlushScheduled()
	if _flushScheduled then
		return
	end
	_flushScheduled = true
	task.defer(function()
		RunService.Heartbeat:Wait()
		_flushScheduled = false
		flushDirty()
	end)
end

local function markDirty(userId: number, rootKey: string)
	local set = _dirty[userId]
	if not set then
		set = {}
		_dirty[userId] = set
	end
	set[rootKey] = true

	-- notify server-side observers of this root key
	local byKey = _observers[userId]
	local list = byKey and byKey[rootKey]
	if list then
		local profile = _profiles[userId]
		if profile then
			local value = profile.Data[rootKey]
			for _, fn in list do
				task.spawn(fn, value)
			end
		end
	end

	ensureFlushScheduled()
end

-- A field is withheld from the client if it is schema-marked serverOnly OR is a
-- framework-reserved key (prefixed "__", e.g. __schemaVersion, __receipts).
local function isServerOnly(key: string): boolean
	return _serverOnlyKeys[key] == true or string.sub(key, 1, 2) == "__"
end

local function buildSnapshot(profile: any): { [string]: any }
	local snapshot = {}
	for key, value in profile.Data do
		if not isServerOnly(key) then
			snapshot[key] = value
		end
	end
	return snapshot
end

function flushDirty()
	if not next(_dirty) then
		return
	end
	local snapshot = _dirty
	_dirty = {}
	for userId, keys in snapshot do
		local profile = _profiles[userId]
		if not profile then
			continue
		end
		local changes = {}
		for key in keys do
			if not isServerOnly(key) then
				changes[key] = profile.Data[key]
			end
		end
		local player = Players:GetPlayerByUserId(userId)
		if player and next(changes) then
			_dataEvent:Fire(player, changes)
		end
	end
end

-- ── write engine (shared by live user + transactions) ────────────
-- Each write validates the affected root field and rolls back the single changed
-- leaf on failure. `onDirty(rootKey)` is called only after a successful write.

local function writeSet(data: { [string]: any }, key: string, value: any, onDirty: (string) -> ()): boolean
	local rootKey = rootKeyOf(key)
	local field = _schema._fields[rootKey]

	local ok, tbl, leafKey = pcall(resolvePath, data, key)
	if not ok then
		return failOrWarn(tostring(tbl))
	end

	local previous = tbl[leafKey]
	tbl[leafKey] = value

	if field then
		local valid, err = field:validate(data[rootKey])
		if not valid then
			tbl[leafKey] = previous
			return failOrWarn(("Aether.Data: set('%s') rejected — %s"):format(key, err or "invalid"))
		end
	end

	onDirty(rootKey)
	return true
end

local function writeNumber(
	data: { [string]: any },
	key: string,
	delta: number,
	floorAtZero: boolean,
	clamp: boolean,
	onDirty: (string) -> ()
): boolean
	local rootKey = rootKeyOf(key)
	local field = _schema._fields[rootKey]

	local ok, tbl, leafKey = pcall(resolvePath, data, key)
	if not ok then
		return failOrWarn(tostring(tbl))
	end

	local current = tbl[leafKey]
	if type(current) ~= "number" then
		return failOrWarn(("Aether.Data: '%s' is not a number field"):format(key))
	end

	local newValue = current + delta
	if floorAtZero and newValue < 0 then
		if clamp then
			newValue = 0
		else
			return failOrWarn(("Aether.Data: take('%s') would go below zero"):format(key))
		end
	end
	if clamp and field then
		newValue = field:clamp(newValue)
	end

	tbl[leafKey] = newValue
	if field then
		local valid, err = field:validate(data[rootKey])
		if not valid then
			tbl[leafKey] = current
			return failOrWarn(("Aether.Data: change to '%s' rejected — %s"):format(key, err or "invalid"))
		end
	end

	onDirty(rootKey)
	return true
end

local function writePush(data: { [string]: any }, key: string, value: any, onDirty: (string) -> ()): boolean
	local rootKey = rootKeyOf(key)
	local field = _schema._fields[rootKey]

	local ok, tbl, leafKey = pcall(resolvePath, data, key)
	if not ok then
		return failOrWarn(tostring(tbl))
	end
	if type(tbl[leafKey]) ~= "table" then
		return failOrWarn(("Aether.Data: push('%s') requires a list field"):format(key))
	end

	table.insert(tbl[leafKey], value)
	if field then
		local valid, err = field:validate(data[rootKey])
		if not valid then
			table.remove(tbl[leafKey])
			return failOrWarn(("Aether.Data: push('%s') rejected — %s"):format(key, err or "invalid"))
		end
	end

	onDirty(rootKey)
	return true
end

local function writePull(data: { [string]: any }, key: string, value: any, onDirty: (string) -> ()): boolean
	local rootKey = rootKeyOf(key)
	local ok, tbl, leafKey = pcall(resolvePath, data, key)
	if not ok then
		return failOrWarn(tostring(tbl))
	end
	if type(tbl[leafKey]) ~= "table" then
		return failOrWarn(("Aether.Data: pull('%s') requires a list field"):format(key))
	end
	local index = table.find(tbl[leafKey], value)
	if not index then
		return false
	end
	table.remove(tbl[leafKey], index)
	onDirty(rootKey)
	return true
end

local function writeToggle(data: { [string]: any }, key: string, onDirty: (string) -> ()): boolean
	local rootKey = rootKeyOf(key)
	local ok, tbl, leafKey = pcall(resolvePath, data, key)
	if not ok then
		return failOrWarn(tostring(tbl))
	end
	if type(tbl[leafKey]) ~= "boolean" then
		return failOrWarn(("Aether.Data: toggle('%s') requires a boolean field"):format(key))
	end
	tbl[leafKey] = not tbl[leafKey]
	onDirty(rootKey)
	return true
end

-- ── UserMeta ─────────────────────────────────────────────────────

local UserMeta = {}
UserMeta.__index = UserMeta

local function liveDirty(userId: number): (string) -> ()
	return function(rootKey: string)
		markDirty(userId, rootKey)
	end
end

-- Writes require a profile that has NOT been released. Reads (`:get`) do not — they
-- use the user's own profile reference so data stays readable during teardown (e.g.
-- inside onUserLeaving), even after the global profile map has been cleared.
local function requireProfile(self: any): any?
	if self._released then
		warn(("Aether.Data: '%s' (%d) session was released — write ignored"):format(self.Name, self.UserId))
		return nil
	end
	local profile = self._profile
	if not profile then
		warn(("Aether.Data: '%s' (%d) has no active profile"):format(self.Name, self.UserId))
	end
	return profile
end

function UserMeta:get(key: string): any
	local profile = self._profile
	if not profile then
		return nil
	end
	local ok, tbl, leafKey = pcall(resolvePath, profile.Data, key)
	if not ok then
		warn(tostring(tbl))
		return nil
	end
	return tbl[leafKey]
end

function UserMeta:set(key: string, value: any): boolean
	local profile = requireProfile(self)
	if not profile then
		return false
	end
	return writeSet(profile.Data, key, value, liveDirty(self.UserId))
end

function UserMeta:add(key: string, amount: number, opts: { clamp: boolean? }?): boolean
	local profile = requireProfile(self)
	if not profile then
		return false
	end
	local clamp = opts ~= nil and opts.clamp == true
	return writeNumber(profile.Data, key, amount, false, clamp, liveDirty(self.UserId))
end

function UserMeta:give(key: string, amount: number): boolean
	return self:add(key, amount)
end

function UserMeta:take(key: string, amount: number, opts: { clamp: boolean? }?): boolean
	local profile = requireProfile(self)
	if not profile then
		return false
	end
	local clamp = opts ~= nil and opts.clamp == true
	return writeNumber(profile.Data, key, -amount, true, clamp, liveDirty(self.UserId))
end

function UserMeta:push(key: string, value: any): boolean
	local profile = requireProfile(self)
	if not profile then
		return false
	end
	return writePush(profile.Data, key, value, liveDirty(self.UserId))
end

function UserMeta:pull(key: string, value: any): boolean
	local profile = requireProfile(self)
	if not profile then
		return false
	end
	return writePull(profile.Data, key, value, liveDirty(self.UserId))
end

function UserMeta:toggle(key: string): boolean
	local profile = requireProfile(self)
	if not profile then
		return false
	end
	return writeToggle(profile.Data, key, liveDirty(self.UserId))
end

-- Atomic multi-field write. `fn` receives a transaction object with the same
-- write methods; changes apply to a scratch copy, are validated as a set, and are
-- committed all-at-once (or none, on error/validation failure).
function UserMeta:transaction(fn: (tx: any) -> ()): boolean
	local userId = self.UserId
	local profile = requireProfile(self)
	if not profile then
		return false
	end

	local scratch = deepCopy(profile.Data)
	local touched: { [string]: boolean } = {}
	local function txDirty(rootKey: string)
		touched[rootKey] = true
	end

	local tx = {}
	function tx:get(key: string): any
		local ok, tbl, leafKey = pcall(resolvePath, scratch, key)
		return ok and tbl[leafKey] or nil
	end
	function tx:set(key: string, value: any)
		return writeSet(scratch, key, value, txDirty)
	end
	function tx:add(key: string, amount: number, opts: { clamp: boolean? }?)
		return writeNumber(scratch, key, amount, false, opts ~= nil and opts.clamp == true, txDirty)
	end
	function tx:give(key: string, amount: number)
		return writeNumber(scratch, key, amount, false, false, txDirty)
	end
	function tx:take(key: string, amount: number, opts: { clamp: boolean? }?)
		return writeNumber(scratch, key, -amount, true, opts ~= nil and opts.clamp == true, txDirty)
	end
	function tx:push(key: string, value: any)
		return writePush(scratch, key, value, txDirty)
	end
	function tx:pull(key: string, value: any)
		return writePull(scratch, key, value, txDirty)
	end
	function tx:toggle(key: string)
		return writeToggle(scratch, key, txDirty)
	end

	local ok, err = pcall(fn, tx)
	if not ok then
		return failOrWarn(("Aether.Data: transaction aborted — %s"):format(tostring(err)))
	end

	-- commit each touched root back onto the live profile, marking dirty
	local dirty = liveDirty(userId)
	for rootKey in touched do
		profile.Data[rootKey] = scratch[rootKey]
		dirty(rootKey)
	end
	return true
end

function UserMeta:observe(key: string, fn: (value: any) -> ()): () -> ()
	local userId = self.UserId
	local byKey = _observers[userId]
	if not byKey then
		byKey = {}
		_observers[userId] = byKey
	end
	local list = byKey[key]
	if not list then
		list = {}
		byKey[key] = list
	end
	table.insert(list, fn)

	local profile = self._profile
	if profile then
		task.spawn(fn, profile.Data[key])
	end

	return function()
		local index = table.find(list, fn)
		if index then
			table.remove(list, index)
		end
	end
end

-- Force an immediate persistent save. Use after high-value writes (e.g. a paid
-- grant) so a crash before the next autosave can't lose it.
function UserMeta:save()
	local profile = self._profile
	if profile and profile:IsActive() then
		profile:Save()
	end
end

function UserMeta:getInstance(): Player
	return self._player
end

-- ── wrap / registry ──────────────────────────────────────────────

local function wrap(player: Player, profile: any): any
	local userId = player.UserId
	if _cache[userId] then
		return _cache[userId]
	end
	-- `data` is a deep read-only view over the live profile data. The server may
	-- read serverOnly fields through it (they are only withheld from the client).
	local dataView = setmetatable({}, {
		__index = function(_, key)
			return makeReadOnly(profile.Data[key])
		end,
		__newindex = function()
			warn(READONLY_MSG)
		end,
		__iter = function()
			return function(_, key)
				local nextKey, nextValue = next(profile.Data, key)
				return nextKey, makeReadOnly(nextValue)
			end
		end,
	})

	local wrapped = setmetatable({
		_player = player,
		_profile = profile, -- own reference; reads survive teardown of the global map
		UserId = userId,
		Name = player.Name,
		data = dataView,
	}, UserMeta)
	_cache[userId] = wrapped
	_userByPlayer[player] = wrapped
	return wrapped
end

-- ── public module API ────────────────────────────────────────────

local Data = {}

function Data:get(userId: number): any?
	return _cache[userId]
end

-- Fast resolver used by the Net user-swap: Player instance → wrapped user (or nil
-- if not loaded yet). One hash probe, no property read.
function Data:fromPlayer(player: Player): any?
	return _userByPlayer[player]
end

function Data:getAll(): { any }
	local list = {}
	for _, wrapped in _cache do
		table.insert(list, wrapped)
	end
	return list
end

function Data:onReady(fn: (user: any) -> ())
	table.insert(_onReadyCallbacks, fn)
	for _, wrapped in _cache do
		task.spawn(fn, wrapped)
	end
end

function Data:onLeaving(fn: (user: any) -> ())
	table.insert(_onLeavingCallbacks, fn)
end

-- Run onLeaving callbacks exactly once for a user, whichever teardown path (normal
-- leave or forced session-end) reaches it first. Reads inside stay valid via the
-- user's own profile reference; writes are gated by `_released`.
local function fireLeaving(wrapped: any)
	if not wrapped or wrapped._leftFired then
		return
	end
	wrapped._leftFired = true
	for _, fn in _onLeavingCallbacks do
		local ok, err = pcall(fn, wrapped)
		if not ok then
			warn(("Aether.Data: onLeaving callback errored — %s"):format(tostring(err)))
		end
	end
end

-- ── setup (called by Aether.Launch) ──────────────────────────────

function Data._setup(
	config: { schema: any, store: string?, strict: boolean?, loadGate: ((player: Player) -> boolean)? },
	net: any
)
	local ProfileStore = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("ProfileStore"))

	local ns = net.Server(NAMESPACE)
	_dataEvent = ns:Event(DATA_EVENT)

	_schema = config.schema
	_strict = config.strict == true
	local defaults = if _schema and _schema._defaults then _schema._defaults else {}
	_serverOnlyKeys = if _schema and _schema._serverOnlyKeys then _schema._serverOnlyKeys else {}

	local store = ProfileStore.New(config.store or "PlayerData", defaults)

	-- Register profile erasure with the DataStore safety layer so Stores.erase()
	-- also purges the player's saved profile (GDPR right-to-erasure).
	local Stores = require(script.Parent.Parent.Stores)
	Stores.registerErasable(function(userId: number)
		store:RemoveAsync("Player_" .. userId)
	end)

	-- Repair a loaded profile: reset any field that fails validation to its default
	-- so one corrupt record can't crash the session loop (quarantine + repair).
	local function repair(profile: any)
		if not _schema or not _schema._fields then
			return
		end
		for key, field in _schema._fields do
			local valid = field:validate(profile.Data[key])
			if not valid then
				warn(("Aether.Data: field '%s' failed validation on load — reset to default"):format(key))
				profile.Data[key] = deepCopy(defaults[key])
			end
		end
	end

	local function loadPlayer(player: Player)
		if _loading[player] or _profiles[player.UserId] then
			return
		end
		_loading[player] = true

		-- Held back while the place decides whether the player stays at all
		-- (config.loadGate): one sent straight on to another place is never
		-- loaded here, so their save is left unlocked for the place they go to
		if config.loadGate and not config.loadGate(player) then
			_loading[player] = nil
			return
		end

		local profile = store:StartSessionAsync("Player_" .. player.UserId, {
			Cancel = function()
				return not player:IsDescendantOf(Players)
			end,
		})

		if not profile then
			_loading[player] = nil
			player:Kick("[Aether] Failed to load your data. Please rejoin.")
			return
		end

		profile:AddUserId(player.UserId)

		-- Migrations run against the raw stored data BEFORE Reconcile fills defaults,
		-- so an old shape is transformed first. On migration failure, quarantine.
		if _schema and _schema.migrate then
			local migrated, ok, err = _schema.migrate(profile.Data)
			if not ok then
				warn(("Aether.Data: migration failed for %s — %s"):format(player.Name, tostring(err)))
				_loading[player] = nil
				profile:EndSession()
				player:Kick("[Aether] Your data could not be updated safely. Please rejoin.")
				return
			end
			profile.Data = migrated
		end

		profile:Reconcile()
		repair(profile)

		profile.OnSessionEnd:Connect(function()
			local wrapped = _cache[player.UserId]
			if wrapped then
				wrapped._released = true
				fireLeaving(wrapped) -- session gone: onLeaving runs read-only (writes ignored)
			end
			_profiles[player.UserId] = nil
			_cache[player.UserId] = nil
			_userByPlayer[player] = nil
			_observers[player.UserId] = nil
			_dirty[player.UserId] = nil
			player:Kick("[Aether] Your session was released. Please rejoin.")
		end)

		if not player:IsDescendantOf(Players) then
			_loading[player] = nil
			profile:EndSession()
			return
		end

		_profiles[player.UserId] = profile
		_loading[player] = nil
		local wrapped = wrap(player, profile)

		_dataEvent:Fire(player, buildSnapshot(profile))
		player:SetAttribute("AetherReady", true)

		for _, fn in _onReadyCallbacks do
			task.spawn(fn, wrapped)
		end
	end

	ns:Event(REQUEST_EVENT):On(function(player: Player)
		local profile = _profiles[player.UserId]
		if profile then
			_dataEvent:Fire(player, buildSnapshot(profile))
		end
	end)

	Players.PlayerAdded:Connect(loadPlayer)
	for _, player in Players:GetPlayers() do
		task.spawn(loadPlayer, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		local userId = player.UserId
		_loading[player] = nil

		-- Normal leave: onLeaving runs with the session still owned (writes safe).
		fireLeaving(_cache[userId])

		-- final delta flush for this player before teardown
		flushDirty()

		_observers[userId] = nil
		_dirty[userId] = nil
		_cache[userId] = nil
		_userByPlayer[player] = nil
		local profile = _profiles[userId]
		_profiles[userId] = nil
		if profile then
			profile:EndSession()
		end
		player:SetAttribute("AetherReady", nil)
	end)
end

return Data
