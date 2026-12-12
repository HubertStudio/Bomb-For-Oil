--[[
	Aether.Config (Server authority)  — live-ops control plane

	Remote config, feature flags, percentage rollout, and A/B experiments. Values
	persist in a global DataStore and hot-push to every server via MessagingService,
	so you change the running game without shipping a build. Access with
	shared("Config") on the server.

	  Config.define({ key = default, ... })   — declare tunables + defaults
	  Config.get(key)                          — resolved value (override or default)
	  Config.set(key, value)                   — persist + hot-push to all servers/clients
	  Config.observe(key, fn)                  — fn(value) now + on change; returns disconnect
	  Config.flag(name)                        — boolean feature flag
	  Config.rollout(name, userId)             — deterministic % rollout gate
	  Config.experiment(name, {variants}, user)— sticky per-user variant (+ exposure log)
	  Config.onExposure(fn)                    — fn(user, name, variant) for telemetry
]]

local RunService = game:GetService("RunService")

assert(RunService:IsServer(), "Aether.Config (server) can only be used on the server")

local MessagingService: any = nil
do
	local ok, service = pcall(game.GetService, game, "MessagingService")
	if ok then
		MessagingService = service
	end
end

local NAMESPACE = "AetherConfig"
local STORE_NAME = "AetherConfig"
local STORE_KEY = "config"
local TOPIC = "AetherConfig"
local EXPERIMENTS_KEY = "__experiments"

-- ── state ────────────────────────────────────────────────────────

local _defaults: { [string]: any } = {}
local _overrides: { [string]: any } = {}
local _observers: { [string]: { (value: any) -> () } } = {}
local _exposureObs: { (user: any, name: string, variant: string) -> () } = {}

local _store: any = nil
local _pushEvent: any = nil

-- ── helpers ──────────────────────────────────────────────────────

local function strHash(s: string): number
	local h = 5381
	for index = 1, #s do
		h = (h * 33 + string.byte(s, index)) % 2147483647
	end
	return h
end

local function resolve(key: string): any
	local override = _overrides[key]
	if override ~= nil then
		return override
	end
	return _defaults[key]
end

local function mergedConfig(): { [string]: any }
	local merged = {}
	for key, value in _defaults do
		merged[key] = value
	end
	for key, value in _overrides do
		merged[key] = value
	end
	return merged
end

local function fireObservers(key: string, value: any)
	local list = _observers[key]
	if list then
		for _, fn in list do
			task.spawn(fn, value)
		end
	end
end

-- Apply an override locally (called both by Config.set and by an inbound hot-push).
local function applyLocal(key: string, value: any)
	_overrides[key] = value
	fireObservers(key, value)
	if _pushEvent then
		_pushEvent:FireAll({ key = key, value = value })
	end
end

-- ── public API ───────────────────────────────────────────────────

local Config = {}

function Config.define(defaults: { [string]: any })
	for key, value in defaults do
		_defaults[key] = value
	end
end

function Config.get(key: string): any
	return resolve(key)
end

function Config.getAll(): { [string]: any }
	return mergedConfig()
end

function Config.set(key: string, value: any)
	applyLocal(key, value)
	-- persist to the global store
	if _store then
		_store:update(STORE_KEY, function(current)
			local map = if type(current) == "table" then current else {}
			map[key] = value
			return map
		end)
	end
	-- hot-push to every other server
	if MessagingService then
		pcall(function()
			MessagingService:PublishAsync(TOPIC, { key = key, value = value })
		end)
	end
end

function Config.observe(key: string, fn: (value: any) -> ()): () -> ()
	local list = _observers[key]
	if not list then
		list = {}
		_observers[key] = list
	end
	table.insert(list, fn)
	task.spawn(fn, resolve(key))
	return function()
		local index = table.find(list, fn)
		if index then
			table.remove(list, index)
		end
	end
end

function Config.flag(name: string): boolean
	return resolve(name) == true
end

-- Deterministic percentage rollout: stable per (name, user), reads `<name>_rollout`
-- (0–100) from config so you can ramp it live.
function Config.rollout(name: string, userId: number): boolean
	local pct = tonumber(resolve(name .. "_rollout")) or 0
	if pct <= 0 then
		return false
	end
	if pct >= 100 then
		return true
	end
	return (strHash(name .. ":" .. userId) % 100) < pct
end

function Config.onExposure(fn: (user: any, name: string, variant: string) -> ())
	table.insert(_exposureObs, fn)
end

-- Sticky per-user A/B assignment (persisted in the user's data, serverOnly), with a
-- one-time exposure event the first time the user is actually bucketed.
function Config.experiment(name: string, variants: { string }, user: any): string
	local exps = user:get(EXPERIMENTS_KEY)
	local current = if type(exps) == "table" then exps[name] else nil
	if current ~= nil and table.find(variants, current) then
		return current
	end

	local variant = variants[(strHash(name .. ":" .. user.UserId) % #variants) + 1]
	local copy = if type(exps) == "table" then table.clone(exps) else {}
	copy[name] = variant
	user:set(EXPERIMENTS_KEY, copy)

	for _, fn in _exposureObs do
		task.spawn(fn, user, name, variant)
	end
	return variant
end

-- ── setup (called by Aether.Launch) ──────────────────────────────

function Config._setup(net: any, Data: any, Stores: any)
	_store = Stores.data(STORE_NAME)

	local ns = net.Server(NAMESPACE)
	_pushEvent = ns:Event("config")

	-- Load persisted overrides.
	local stored = _store:get(STORE_KEY)
	if type(stored) == "table" then
		for key, value in stored do
			_overrides[key] = value
		end
	end

	-- Push the full config to each client as it joins / requests.
	ns:Event("requestConfig"):On(function(user: any)
		local player = if type(user) == "table" and user.getInstance then user:getInstance() else user
		_pushEvent:Fire(player, { full = mergedConfig() })
	end)
	Data:onReady(function(user)
		_pushEvent:Fire(user, { full = mergedConfig() })
	end)

	-- Receive hot-pushes from other servers.
	if MessagingService then
		task.spawn(function()
			pcall(function()
				MessagingService:SubscribeAsync(TOPIC, function(message)
					local payload = message.Data
					if type(payload) == "table" and type(payload.key) == "string" then
						applyLocal(payload.key, payload.value)
					end
				end)
			end)
		end)
	end
end

return Config
