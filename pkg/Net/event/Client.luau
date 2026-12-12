local function composeMiddlewares(middlewares, base, ctx)
	local pipeline = base
	for i = #middlewares, 1, -1 do
		pipeline = middlewares[i](pipeline, ctx)
	end
	return pipeline
end

local function new(
	namespaceName: string,
	fireReliableServer,
	fireUnreliableServer,
	getNamespaceMiddleware,
	getGlobalMiddleware,
	getNamespaceMiddlewareVersion,
	getGlobalMiddlewareVersion
)
	local handlers = {}
	local events = {}

	getNamespaceMiddleware = getNamespaceMiddleware or function()
		return {}
	end
	getGlobalMiddleware = getGlobalMiddleware or function()
		return {}
	end
	getNamespaceMiddlewareVersion = getNamespaceMiddlewareVersion or function()
		return 0
	end
	getGlobalMiddlewareVersion = getGlobalMiddlewareVersion or function()
		return 0
	end

	local manager = {
		handlers = handlers,
	}

	local function getCombinedMiddleware(endpointMiddleware)
		local middleware = {}
		for _, entry in getGlobalMiddleware() do
			table.insert(middleware, entry)
		end
		for _, entry in getNamespaceMiddleware() do
			table.insert(middleware, entry)
		end
		for _, entry in endpointMiddleware do
			table.insert(middleware, entry)
		end
		return middleware
	end

	local function getOrBuildPipeline(cache, endpointMiddleware, endpointVersion, base, ctxFactory)
		local globalVersion = getGlobalMiddlewareVersion()
		local namespaceVersion = getNamespaceMiddlewareVersion()

		if
			cache.pipeline
			and cache.globalVersion == globalVersion
			and cache.namespaceVersion == namespaceVersion
			and cache.endpointVersion == endpointVersion
		then
			return cache.pipeline, cache.ctx
		end

		cache.globalVersion = globalVersion
		cache.namespaceVersion = namespaceVersion
		cache.endpointVersion = endpointVersion
		cache.ctx = ctxFactory()
		cache.pipeline = composeMiddlewares(getCombinedMiddleware(endpointMiddleware), base, cache.ctx)
		return cache.pipeline, cache.ctx
	end

	function manager:createEvent(eventName: string, unreliable: boolean?)
		local cacheKey = (if unreliable then "u:" else "e:") .. eventName
		local existing = events[cacheKey]
		if existing then
			return existing
		end

		local event = {}
		local endpointMiddleware = {}
		local endpointMiddlewareVersion = 0
		local firePipelineCache = {}

		function event:Use(...)
			for _, middleware in { ... } do
				table.insert(endpointMiddleware, middleware)
			end
			endpointMiddlewareVersion += 1
			return self
		end

		function event:Fire(...)
			local pipeline = getOrBuildPipeline(
				firePipelineCache,
				endpointMiddleware,
				endpointMiddlewareVersion,
				function(...)
					(if unreliable then fireUnreliableServer else fireReliableServer)({
						t = if unreliable then "u" else "e",
						n = namespaceName,
						k = eventName,
						a = { ... },
					})
				end,
				function()
					return {
						kind = "event",
						namespace = namespaceName,
						name = eventName,
						direction = "out",
						unreliable = unreliable == true,
					}
				end
			)

			pipeline(...)
		end

		function event:On(callback)
			handlers[cacheKey] = {
				callback = callback,
				middleware = endpointMiddleware,
				middlewareVersion = endpointMiddlewareVersion,
				unreliable = unreliable == true,
				inboundPipelineCache = {},
			}
			return self
		end

		event.OnClientEvent = event.On
		event.Connect = event.On

		events[cacheKey] = event
		return event
	end

	function manager:dispatchFromServer(eventName: string, args, unreliable: boolean?)
		local cacheKey = (if unreliable then "u:" else "e:") .. eventName
		local handler = handlers[cacheKey]
		if handler then
			local pipeline = getOrBuildPipeline(
				handler.inboundPipelineCache,
				handler.middleware,
				handler.middlewareVersion,
				function(...)
					handler.callback(...)
				end,
				function()
					return {
						kind = "event",
						namespace = namespaceName,
						name = eventName,
						direction = "in",
						unreliable = handler.unreliable,
					}
				end
			)

			task.spawn(function()
				pipeline(table.unpack(args or {}))
			end)
		end
	end

	return manager
end

return {
	new = new,
}
