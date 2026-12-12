--[[
	Aether.Shop (Server authority)  — merchandising on top of Store

	Deterministic Chrono-based rotation, cross-server limited stock, and an
	observable, server-authored shelf replicated to each client. Access with
	shared("Shop") on the server.

	  Shop.rotation({ every, pick, seed, pool })  — a rotating shelf
	      every : "12h" | "1d" | "1w" | seconds     pool : { itemKey, ... }
	  Shop.item(storeDef)                            — backed by a Store product/gamepass
	      :stock(n)             — global cap across all servers (cross-server)
	      :iconOverride(id)     — replace the product thumbnail
	      :available(fn)        — fn(user) -> boolean gate
	  Shop.define({ rotations = { name = Shop.rotation(...) }, items = { key = Shop.item(...) } })
]]

local RunService = game:GetService("RunService")

assert(RunService:IsServer(), "Aether.Shop (server) can only be used on the server")

local NAMESPACE = "AetherShop"
local STOCK_STORE = "AetherShopStock"
local SOLD_CACHE_TTL = 15 -- seconds to cache a sold count before re-reading
local STOCK_REFRESH = 20 -- seconds between shelf stock refreshes

-- ── state ────────────────────────────────────────────────────────

local _items: { [string]: any } = {}
local _rotations: { [string]: any } = {}
local _soldCache: { [string]: { count: number, at: number } } = {}

local _Chrono: any = nil
local _Stores: any = nil
local _stock: any = nil -- MemoryStore handle
local _shelfEvent: any = nil

-- ── helpers ──────────────────────────────────────────────────────

local function now(): number
	return if _Chrono then _Chrono.now() else os.time()
end

local UNIT_SECONDS = { s = 1, m = 60, h = 3600, d = 86400, w = 604800 }

local function parsePeriod(every: any): number
	if type(every) == "number" then
		return math.max(1, every)
	end
	if type(every) == "string" then
		local n, unit = string.match(every, "^(%d+)%s*([smhdw])$")
		if n and unit then
			return tonumber(n) * UNIT_SECONDS[unit]
		end
	end
	return 3600 -- default 1h
end

local function strHash(s: string): number
	local h = 5381
	for index = 1, #s do
		h = (h * 33 + string.byte(s, index)) % 2147483647
	end
	return h
end

-- Deterministic pick of `count` entries from `pool`, seeded by (seed, index) so
-- every server computes the identical shelf for a given rotation window.
local function seededPick(pool: { string }, count: number, seedStr: string): { string }
	local rng = Random.new(strHash(seedStr))
	local copy = table.clone(pool)
	for i = #copy, 2, -1 do
		local j = rng:NextInteger(1, i)
		copy[i], copy[j] = copy[j], copy[i]
	end
	local picks = {}
	for i = 1, math.min(count, #copy) do
		picks[i] = copy[i]
	end
	return picks
end

local function currentRotation(rotDef: any): ({ string }, number?)
	if rotDef._static then
		-- a static shelf: every item, always, never rotates (endsAt = nil)
		return rotDef._pool, nil
	end
	local period = rotDef._period
	local index = math.floor(now() / period)
	local picks = seededPick(rotDef._pool, rotDef._pick, rotDef._seed .. ":" .. index)
	local endsAt = (index + 1) * period
	return picks, endsAt
end

-- ── stock (cross-server via MemoryStore) ─────────────────────────

local function soldCount(itemKey: string): number
	local cached = _soldCache[itemKey]
	if cached and (os.clock() - cached.at) < SOLD_CACHE_TTL then
		return cached.count
	end
	local value = if _stock then _stock:get(itemKey) else 0
	local count = if type(value) == "number" then value else 0
	_soldCache[itemKey] = { count = count, at = os.clock() }
	return count
end

local function incrementSold(itemKey: string)
	if not _stock then
		return
	end
	local newValue = _stock:update(itemKey, function(current)
		return (if type(current) == "number" then current else 0) + 1
	end)
	if type(newValue) == "number" then
		_soldCache[itemKey] = { count = newValue, at = os.clock() }
	end
end

local function stockInfo(item: any): (number?, boolean)
	if not item._stock then
		return nil, false
	end
	local remaining = math.max(0, item._stock - soldCount(item._key))
	return remaining, remaining <= 0
end

-- ── shelf build + replication ────────────────────────────────────

local function buildShelf(name: string): any
	local rotDef = _rotations[name]
	if not rotDef then
		return nil
	end
	local picks, endsAt = currentRotation(rotDef)
	local entries = {}
	for _, itemKey in picks do
		local item = _items[itemKey]
		if item then
			local remaining, soldOut = stockInfo(item)
			table.insert(entries, {
				key = itemKey,
				productId = item._store._id,
				kind = item._store._kind,
				stockRemaining = remaining,
				soldOut = soldOut,
				iconOverride = item._iconOverride,
			})
		end
	end
	return { name = name, endsAt = endsAt, items = entries }
end

local function buildAllShelves(): { any }
	local shelves = {}
	for name in _rotations do
		local shelf = buildShelf(name)
		if shelf then
			table.insert(shelves, shelf)
		end
	end
	return shelves
end

-- A cheap fingerprint of everything a client can see on a shelf. Used to skip
-- broadcasts when nothing actually changed (an idle shop costs zero bandwidth).
local _lastShelfSig: { [string]: string } = {}

local function shelfSignature(shelf: any): string
	local parts = { shelf.name, tostring(shelf.endsAt) }
	for _, entry in shelf.items do
		table.insert(
			parts,
			("%s:%s:%s"):format(entry.key, tostring(entry.stockRemaining), tostring(entry.soldOut))
		)
	end
	return table.concat(parts, "|")
end

local function broadcastIfChanged(shelf: any): boolean
	if not shelf then
		return false
	end
	local signature = shelfSignature(shelf)
	if _lastShelfSig[shelf.name] == signature then
		return false
	end
	_lastShelfSig[shelf.name] = signature
	_shelfEvent:FireAll({ shelf })
	return true
end

-- ── registry builders ────────────────────────────────────────────

local Shop = {}

local RotationMeta = {}
RotationMeta.__index = RotationMeta

function Shop.rotation(spec: { every: any, pick: number?, seed: string?, pool: { string } })
	return setmetatable({
		_period = parsePeriod(spec.every),
		_pick = spec.pick or #spec.pool,
		_seed = spec.seed or "shelf",
		_pool = spec.pool,
	}, RotationMeta)
end

-- A plain, always-available shelf: every item in `pool`, no rotation, no expiry.
-- Accepts either `Shop.static({ "sword", "shield" })` or `Shop.static({ pool = {...} })`.
function Shop.static(spec: { string } | { pool: { string } })
	local pool = if (spec :: any).pool then (spec :: any).pool else spec
	return setmetatable({ _static = true, _pool = pool }, RotationMeta)
end

local ItemMeta = {}
ItemMeta.__index = ItemMeta
function ItemMeta:stock(n: number)
	self._stock = n
	return self
end
function ItemMeta:iconOverride(assetId: string)
	self._iconOverride = assetId
	return self
end
function ItemMeta:available(fn: (user: any) -> boolean)
	self._available = fn
	return self
end

function Shop.item(storeDef: any)
	assert(type(storeDef) == "table" and storeDef._id, "Shop.item expects a Store product/gamepass definition")
	return setmetatable({ _store = storeDef }, ItemMeta)
end

function Shop.define(spec: { rotations: { [string]: any }?, items: { [string]: any }? })
	for key, item in spec.items or {} do
		item._key = key
		_items[key] = item
		-- Wrap the backing grant so a purchase (direct or via shelf) counts against
		-- the global stock cap.
		if item._stock then
			local store = item._store
			local orig = store._grant
			store._grant = function(user)
				if orig then
					orig(user)
				end
				incrementSold(key)
			end
		end
	end
	for name, rotDef in spec.rotations or {} do
		_rotations[name] = rotDef
	end
end

-- ── public queries ───────────────────────────────────────────────

function Shop.get(name: string): any
	return buildShelf(name)
end

-- ── setup (called by Aether.Launch) ──────────────────────────────

function Shop._setup(net: any, Data: any, Chrono: any, Store: any)
	_Chrono = Chrono
	_Stores = require(script.Parent.Parent.Stores)
	_stock = _Stores.memory(STOCK_STORE)

	local ns = net.Server(NAMESPACE)
	_shelfEvent = ns:Event("shelves")

	-- Client requests shelves once its listener exists; also push on join.
	ns:Event("requestShelves"):On(function(user: any)
		local player = if type(user) == "table" and user.getInstance then user:getInstance() else user
		_shelfEvent:Fire(player, buildAllShelves())
	end)

	Data:onReady(function(user)
		_shelfEvent:Fire(user, buildAllShelves())
	end)

	-- Purchase gate: authoritative availability + stock check, then the client
	-- prompts via Store using the returned product id.
	ns:Rpc("buy"):OnRequest(function(user: any, itemKey: string)
		local item = _items[itemKey]
		if not item then
			return { ok = false, reason = "no such item" }
		end
		if item._available and not item._available(user) then
			return { ok = false, reason = "unavailable" }
		end
		local _, soldOut = stockInfo(item)
		if soldOut then
			return { ok = false, reason = "sold out" }
		end
		return { ok = true, productId = item._store._id, kind = item._store._kind }
	end)

	-- Rotation scheduler: rebuild + broadcast each shelf when its window ends. Static
	-- shelves never rotate, so they're skipped here (stock refresh still updates them).
	for name, rotDef in _rotations do
		if not rotDef._static then
			task.spawn(function()
				while true do
					local _, endsAt = currentRotation(rotDef)
					task.wait(math.max(1, (endsAt or 0) - now()))
					broadcastIfChanged(buildShelf(name))
				end
			end)
		end
	end

	-- Periodic stock refresh so "N left" ticks down for everyone. Only shelves that
	-- actually changed are sent — an idle shop costs zero bandwidth.
	task.spawn(function()
		while true do
			task.wait(STOCK_REFRESH)
			_soldCache = {} -- force fresh reads
			for _, shelf in buildAllShelves() do
				broadcastIfChanged(shelf)
			end
		end
	end)
end

return Shop
