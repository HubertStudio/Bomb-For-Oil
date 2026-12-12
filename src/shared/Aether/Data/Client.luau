--[[
	Aether.Data (Client mirror)
	Client-only. Reactive view of the local player's data. Receives delta pushes
	from the server authority automatically and supports optimistic prediction.

	Access with `shared("Data")` on the client.

	API:
	  Data:get(key)                 — current value (predicted if a prediction is active)
	  Data:observe(key, fn)         — fn(value, source) immediately + on every change;
	                                  source = "predict" | "server"; returns disconnect
	  Data:predict(key, valueOrFn)  — local optimistic value, overwritten by server truth
]]

local RunService = game:GetService("RunService")

assert(not RunService:IsServer(), "Aether.Data (client) can only be used on the client")

local DATA_EVENT = "playerData"
local REQUEST_EVENT = "requestData"
local NAMESPACE = "Aether"

type Source = "predict" | "server"
type ObserverFn = (value: any, source: Source) -> ()

-- ── state ────────────────────────────────────────────────────────

local _serverData: { [string]: any } = {}
local _predicted: { [string]: any } = {}
local _observers: { [string]: { ObserverFn } } = {}
local _ready = false
local _readyCallbacks: { () -> () } = {}

-- ── helpers ──────────────────────────────────────────────────────

local function getCurrent(key: string): any
	if _predicted[key] ~= nil then
		return _predicted[key]
	end
	return _serverData[key]
end

local function fireObservers(key: string, value: any, source: Source)
	local list = _observers[key]
	if not list then
		return
	end
	for _, fn in list do
		task.spawn(fn, value, source)
	end
end

local function applyServerData(changes: { [string]: any })
	-- Apply every key before notifying anyone. Observers run synchronously inside
	-- task.spawn, so firing per key let an observer for one field read a sibling
	-- field that had not been applied yet (e.g. OwnedGuns reading EquippedGuns
	-- as nil) -- and which key came first depended on table hash order, so any
	-- schema change could expose it.
	for key, value in changes do
		_serverData[key] = value
		_predicted[key] = nil -- server truth clears any prediction for this key
	end
	for key, value in changes do
		fireObservers(key, value, "server")
	end
	if not _ready then
		_ready = true -- first snapshot received: local data is now available
		for _, fn in _readyCallbacks do
			task.spawn(fn)
		end
		table.clear(_readyCallbacks)
	end
end

-- ── public API ───────────────────────────────────────────────────

local Data = {}

function Data:get(key: string): any
	return getCurrent(key)
end

--- True once the first data snapshot has arrived from the server.
function Data:isReady(): boolean
	return _ready
end

--- Run `fn` when local data is ready (immediately if already ready).
function Data:onReady(fn: () -> ())
	if _ready then
		task.spawn(fn)
	else
		table.insert(_readyCallbacks, fn)
	end
end

function Data:observe(key: string, fn: ObserverFn): () -> ()
	local list = _observers[key]
	if not list then
		list = {}
		_observers[key] = list
	end
	table.insert(list, fn)

	local current = getCurrent(key)
	if current ~= nil then
		local source: Source = if _predicted[key] ~= nil then "predict" else "server"
		task.spawn(fn, current, source)
	end

	return function()
		local index = table.find(list, fn)
		if index then
			table.remove(list, index)
		end
	end
end

function Data:predict(key: string, valueOrFn: any)
	local current = getCurrent(key)
	local predicted
	if type(valueOrFn) == "function" then
		predicted = valueOrFn(current)
	else
		predicted = valueOrFn
	end
	_predicted[key] = predicted
	fireObservers(key, predicted, "predict")
end

-- ── setup (called by Aether.Launch) ──────────────────────────────

function Data._setup(net: any)
	local ns = net.Client(NAMESPACE)
	ns:Event(DATA_EVENT):On(function(changes: { [string]: any })
		applyServerData(changes)
	end)
	-- Ask the server to (re)send our snapshot now that our listener exists — closes
	-- the join-order race where the proactive snapshot could fire before we listen.
	ns:Event(REQUEST_EVENT):Fire()
end

return Data
