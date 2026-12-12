--[[
	Aether.Config (Client mirror)
	Reactive view of live-ops config. Access with shared("Config") on the client.

	  Config:get(key)            — current value
	  Config:flag(name)          — boolean feature flag
	  Config:observe(key, fn)    — fn(value) now + on change; returns disconnect
]]

local RunService = game:GetService("RunService")

assert(not RunService:IsServer(), "Aether.Config (client) can only be used on the client")

local NAMESPACE = "AetherConfig"

local _config: { [string]: any } = {}
local _observers: { [string]: { (value: any) -> () } } = {}

local function fireObservers(key: string, value: any)
	local list = _observers[key]
	if list then
		for _, fn in list do
			task.spawn(fn, value)
		end
	end
end

local Config = {}

function Config:get(key: string): any
	return _config[key]
end

function Config:flag(name: string): boolean
	return _config[name] == true
end

function Config:observe(key: string, fn: (value: any) -> ()): () -> ()
	local list = _observers[key]
	if not list then
		list = {}
		_observers[key] = list
	end
	table.insert(list, fn)
	task.spawn(fn, _config[key])
	return function()
		local index = table.find(list, fn)
		if index then
			table.remove(list, index)
		end
	end
end

function Config._setup(net: any)
	local ns = net.Client(NAMESPACE)
	ns:Event("config"):On(function(payload: { full: { [string]: any }?, key: string?, value: any })
		if payload.full then
			_config = payload.full
			for key, value in _config do
				fireObservers(key, value)
			end
		elseif payload.key then
			_config[payload.key] = payload.value
			fireObservers(payload.key, payload.value)
		end
	end)
	ns:Event("requestConfig"):Fire()
end

return Config
