--!nonstrict

-- << Services >> --
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- << Imports >> --
local NetworkSettings = shared("NetworkSettings")

-- << Constants >> --
local MAX_NETWORK_ID = NetworkSettings.MAX_NETWORK_ID

-- << Module >> --
local NetworkIdPool = {}
NetworkIdPool.__index = NetworkIdPool

function NetworkIdPool.new()
	return setmetatable({
		_nextId = 1,
		_maxId = MAX_NETWORK_ID,
		_used = {},
		_free = {},
		_freedAt = {},
		_cooldown = 1,
	}, NetworkIdPool)
end

function NetworkIdPool:allocate(): number?
	local now = tick()

	for i = #self._free, 1, -1 do
		local id = self._free[i]
		if now - self._freedAt[id] >= self._cooldown then
			table.remove(self._free, i)
			self._freedAt[id] = nil
			self._used[id] = true
			return id
		end
	end

	if self._nextId <= self._maxId then
		local id = self._nextId
		self._nextId += 1
		self._used[id] = true
		return id
	end

	warn("[NetworkIdPool] No available IDs (waiting for cooldown)")
    return 
end

function NetworkIdPool:free(id: number)
	if self._used[id] then
		self._used[id] = nil
		self._freedAt[id] = tick()
		table.insert(self._free, id)
	end
end

return NetworkIdPool
