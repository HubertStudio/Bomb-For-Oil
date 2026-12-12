--[[
	Aether.Shop (Client)  — observable, display-ready shelf view

	Access with shared("Shop") on the client.

	  Shop:observe(shelfName, fn)      — fn(shelf); shelf = { name, endsAt, items }
	      each item: { key, productId, kind, name, description, price, icon,
	                   stockRemaining, soldOut }
	      returns a disconnect function
	  Shop:timeUntilRotation(shelfName)— seconds until the shelf rotates (Chrono)
	  Shop:purchase(itemKey)           — stock-check then open the prompt via Store

	Robux price/name/icon are fetched on THIS client (viewer's context, spreads the
	rate-limited calls). A server iconOverride replaces the product thumbnail.
]]

local RunService = game:GetService("RunService")
local MarketplaceService = game:GetService("MarketplaceService")

assert(not RunService:IsServer(), "Aether.Shop (client) can only be used on the client")

local NAMESPACE = "AetherShop"

local _resolved: { [string]: any } = {} -- shelfName → resolved shelf
local _observers: { [string]: { (shelf: any) -> () } } = {}
local _infoCache: { [string]: any } = {}
local _ns: any = nil
local _Chrono: any = nil

local Shop = {}

-- ── display resolution (client-fetched) ──────────────────────────

local function fetchInfo(kind: string, id: number): any
	local cacheKey = kind .. ":" .. id
	local cached = _infoCache[cacheKey]
	if cached then
		return cached
	end
	local infoType = if kind == "gamepass" then Enum.InfoType.GamePass else Enum.InfoType.Product
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfo(id, infoType)
	end)
	local resolved = { name = "", price = 0, icon = "", desc = "" }
	if ok and type(info) == "table" then
		resolved.name = info.Name or ""
		resolved.price = info.PriceInRobux or 0
		resolved.icon = "rbxassetid://" .. tostring(info.IconImageAssetId or 0)
		resolved.desc = info.Description or ""
	end
	_infoCache[cacheKey] = resolved
	return resolved
end

local function resolveShelf(shelf: any): any
	local items = {}
	for _, entry in shelf.items do
		local info = fetchInfo(entry.kind, entry.productId)
		table.insert(items, {
			key = entry.key,
			productId = entry.productId,
			kind = entry.kind,
			name = info.name,
			description = info.desc,
			price = info.price,
			icon = entry.iconOverride or info.icon,
			stockRemaining = entry.stockRemaining,
			soldOut = entry.soldOut,
		})
	end
	return { name = shelf.name, endsAt = shelf.endsAt, items = items }
end

local function fireObservers(name: string, shelf: any)
	local list = _observers[name]
	if list then
		for _, fn in list do
			task.spawn(fn, shelf)
		end
	end
end

local function applyShelves(shelves: { any })
	for _, shelf in shelves do
		-- resolution yields (GetProductInfo), so do it off the event thread
		task.spawn(function()
			local resolved = resolveShelf(shelf)
			_resolved[shelf.name] = resolved
			fireObservers(shelf.name, resolved)
		end)
	end
end

-- ── public API ───────────────────────────────────────────────────

function Shop:observe(shelfName: string, fn: (shelf: any) -> ()): () -> ()
	local list = _observers[shelfName]
	if not list then
		list = {}
		_observers[shelfName] = list
	end
	table.insert(list, fn)
	if _resolved[shelfName] then
		task.spawn(fn, _resolved[shelfName])
	end
	return function()
		local index = table.find(list, fn)
		if index then
			table.remove(list, index)
		end
	end
end

-- Seconds until this shelf rotates. Returns math.huge for a static shelf (it
-- never rotates) so callers can treat "no countdown" uniformly.
function Shop:timeUntilRotation(shelfName: string): number
	local shelf = _resolved[shelfName]
	if not shelf or shelf.endsAt == nil then
		return math.huge
	end
	local nowTime = if _Chrono then _Chrono.now() else os.time()
	return math.max(0, shelf.endsAt - nowTime)
end

function Shop:purchase(itemKey: string)
	_ns:Rpc("buy"):Request(itemKey):andThen(function(result)
		if not result or not result.ok then
			return
		end
		local Store = shared("Store")
		if result.kind == "gamepass" then
			Store:promptGamepass(result.productId)
		else
			Store:promptProduct(result.productId)
		end
	end)
end

function Shop._setup(net: any, Chrono: any)
	_Chrono = Chrono
	local ns = net.Client(NAMESPACE)
	_ns = ns

	ns:Event("shelves"):On(function(shelves: { any })
		applyShelves(shelves)
	end)

	-- ask for the current shelves now that our listener exists
	ns:Event("requestShelves"):Fire()
end

return Shop
