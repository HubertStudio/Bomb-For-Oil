


local NetworkSignalClient = {}

function NetworkSignalClient:new(remote: RemoteEvent, encodedRoute: {string}?, totalRouteString: string)
	local self = setmetatable({
		_remote = remote,
		_encodedRoute = encodedRoute,
		_totalRouteString = totalRouteString,

		_connectionsCount = 0,
		
		_canCache = true,
		_cache = {},
		_fire_cache = {},
		_connections = {},
	}, {__index = NetworkSignalClient})

	return self
end

function NetworkSignalClient:_SetEncodedRoute(encodedRoute: {string})
	self._encodedRoute = encodedRoute
	
	for _, v in pairs(self._fire_cache) do
		self:FireServer(table.unpack(v))
	end
	self._fire_cache = {}
end

function NetworkSignalClient:_RunAllConnections(...)
	local args = {...}
	debug.profilebegin(`Networking Route: {self._totalRouteString}`)
	if self._connectionsCount == 0 and self._canCache == true then
		self._cache[#self._cache + 1] = args
		if #self._cache % 200 == 0 then
			warn(`Memory Leak detected. {self._totalRouteString} has {#self._cache} events waiting. Forgot to connect event?`)
		end
	else
		for key, handler in pairs(self._connections) do
			task.spawn(function()
				handler(table.unpack(args))
			end)
		end
	end
	debug.profileend()
end

function NetworkSignalClient:SetCanCache(bool: boolean)
	self._canCache = bool
	if self._canCache == false then
		self:FlushCache()
	end
end

function NetworkSignalClient:FlushCache()
	self._cache = {}
end

function NetworkSignalClient:FireServer(...)
	if self._encodedRoute == nil then
		self._fire_cache[#self._fire_cache + 1] = {...}
	else
		self._remote:FireServer(self._encodedRoute, ...)
	end
end

function NetworkSignalClient:Connect(handler: (any) -> any)
	local key = #self._connections + 1
	self._connections[key] = handler

	self._connectionsCount += 1


	local connection = {}
	function connection.Disconnect()
		self._connections[key] = nil
		self._connectionsCount -= 1
	end
	function connection.Destroy()
		connection:Disconnect()
	end

	if #self._cache > 0 then
		task.defer(function()
			for _, args in pairs(self._cache) do
				handler(unpack(args))
			end

			self._cache = {}
		end)
	end

	return connection
end

function NetworkSignalClient:Once(handler: (any) -> any)
	if #self._cache > 0 then
		handler(unpack(self._cache[1]))
		table.remove(self._cache, 1)

		return {
			Disconnect = function() end,
			Destroy = function() end,
		}
	else
		local connection
		connection = self:Connect(function(...)
			connection:Disconnect()
			handler(...)
		end)
		return connection
	end
end

return NetworkSignalClient
