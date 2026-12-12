


local NetworkSignalServer = {}

function NetworkSignalServer:new(remote: RemoteEvent, encodedRoute: {string}, totalRouteString: string)
	local self = setmetatable({
		_remote = remote,
		_encodedRoute = encodedRoute,
		_totalRouteString = totalRouteString,
		
		_connectionsCount = 0,
		
		_canCache = true,
		_cache = {},
		_connections = {},
	}, {__index = NetworkSignalServer})
	
	return self
end

function NetworkSignalServer:_RunAllConnections(...)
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

function NetworkSignalServer:SetCanCache(bool: boolean)
	self._canCache = bool
	if self._canCache == false then
		self:FlushCache()
	end
end

function NetworkSignalServer:FlushCache()
	self._cache = {}
end

function NetworkSignalServer:FireClient(plr: Player, ...)
	self._remote:FireClient(plr, self._encodedRoute, ...)
end

function NetworkSignalServer:FireAllClients(...)
	self._remote:FireAllClients(self._encodedRoute, ...)
end

function NetworkSignalServer:Connect(handler: (any) -> any)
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

function NetworkSignalServer:Once(handler: (any) -> any)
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

return NetworkSignalServer
