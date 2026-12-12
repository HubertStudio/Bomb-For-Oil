--[[
	Aether.Analytics  (server-only)  — telemetry pipeline

	Explicit, intentional instrumentation with batching + pluggable sinks. Access
	with shared("Analytics"). Framework subsystems (Config experiments, Store
	purchases) feed it automatically; you add your own moments with track().

	  Analytics.track(user, name, props?)  — record an event (user may be a wrapped
	                                          user, a Player, a userId, or nil)
	  Analytics.addSink(fn)                — fn(batch) receives { event, ... } to ship
	  Analytics.httpSink(url)              — a ready-made HTTP POST sink (needs HttpService)
	  Analytics.flush()                    — force a flush now

	Batches flush on an interval, when full, and on server close.
]]

local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

assert(RunService:IsServer(), "Aether.Analytics can only be used on the server")

local FLUSH_INTERVAL = 30
local MAX_BATCH = 100

local _queue: { any } = {}
local _sinks: { (batch: { any }) -> () } = {}

local Analytics = {}

local function resolveUserId(user: any): number?
	if type(user) == "number" then
		return user
	elseif type(user) == "table" and user.UserId then
		return user.UserId
	elseif typeof(user) == "Instance" and user:IsA("Player") then
		return user.UserId
	end
	return nil
end

function Analytics.flush()
	if #_queue == 0 then
		return
	end
	local batch = _queue
	_queue = {}
	for _, sink in _sinks do
		task.spawn(sink, batch)
	end
end

function Analytics.track(user: any, name: string, props: { [string]: any }?)
	table.insert(_queue, {
		name = name,
		userId = resolveUserId(user),
		props = props,
		at = os.time(),
	})
	if #_queue >= MAX_BATCH then
		Analytics.flush()
	end
end

function Analytics.addSink(fn: (batch: { any }) -> ())
	table.insert(_sinks, fn)
end

-- A ready-made sink that POSTs each batch as JSON. Requires HTTP requests enabled.
function Analytics.httpSink(url: string): (batch: { any }) -> ()
	return function(batch)
		pcall(function()
			HttpService:PostAsync(url, HttpService:JSONEncode({ events = batch }))
		end)
	end
end

function Analytics._setup(Config: any, Store: any)
	-- flush loop + flush on close (so the last batch is never lost)
	task.spawn(function()
		while true do
			task.wait(FLUSH_INTERVAL)
			Analytics.flush()
		end
	end)
	game:BindToClose(Analytics.flush)

	-- free framework instrumentation
	if Config and typeof(Config.onExposure) == "function" then
		Config.onExposure(function(user, experiment, variant)
			Analytics.track(user, "experiment_exposure", { experiment = experiment, variant = variant })
		end)
	end
end

return Analytics
