type CacheData = { [any]: any }
type TimeoutData = { [any]: thread }

--[[ Cache utility for storing temporary data ]]
local Cache = {}
Cache.__index = Cache

function Cache.new()
	local self = setmetatable({
		_storage = {} :: CacheData,
		_timeouts = {} :: TimeoutData,
	}, Cache)
	return self
end

--[[ Sets or updates a cache entry
    @param key any - Cache key
    @param value any - Value to store
    @param ttl number? - Optional time to live in seconds
]]
function Cache:Set(key: any, value: any, ttl: number?)
	assert(key ~= nil, "Cache key cannot be nil")

	self._storage[key] = value

	if ttl then
		if self._timeouts[key] then
			task.cancel(self._timeouts[key])
		end

		self._timeouts[key] = task.delay(ttl, function()
			self._storage[key] = nil
			self._timeouts[key] = nil
		end)
	end
end

--[[ Gets a value from cache
    @param key any - Cache key
    @return any? - Cached value or nil if not found
]]
function Cache:Get(key: any): any?
	assert(key ~= nil, "Cache key cannot be nil")
	return self._storage[key]
end

return Cache
