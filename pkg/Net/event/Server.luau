local function composeMiddlewares(middlewares, base, ctx)
	local pipeline = base
	for i = #middlewares, 1, -1 do
		pipeline = middlewares[i](pipeline, ctx)
	end
	return pipeline
end

-- ── inbound identity (Aether user-swap + R3 fix) ─────────────────
-- Identity is stored per running thread rather than on the shared, cached ctx, so
-- a yielding middleware in one dispatch can't clobber the player/user another
-- dispatch is mid-handling. `ctx.player` / `ctx.user` resolve to the current
-- thread's values via this metatable.
local _currentPlayer: { [thread]: Player } = {}
local _currentUser: { [thread]: any } = {}
local _userResolver: ((player: Player) -> any)? = nil

local _ctxIdentityMeta = {
	__index = function(_, key)
		if key == "player" then
			return _currentPlayer[coroutine.running()]
		elseif key == "user" then
			return _currentUser[coroutine.running()]
		end
		return nil
	end,
}

local function toPlayer(target: any): any
	if type(target) == "table" and type(target.getInstance) == "function" then
		return target:getInstance()
	end
	return target
end

local function new(
	namespaceName: string,
	fireReliableClient,
	fireReliableAll,
	fireUnreliableClient,
	fireUnreliableAll,
	getPlayers,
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
		local fireAllPipelineCache = {}

		function event:Use(...)
			for _, middleware in { ... } do
				table.insert(endpointMiddleware, middleware)
			end
			endpointMiddlewareVersion += 1
			return self
		end

		function event:Fire(player: Player, ...)
			player = toPlayer(player) -- accept a wrapped user as the target
			local fireCtxRef
			local pipeline, ctx = getOrBuildPipeline(
				firePipelineCache,
				endpointMiddleware,
				endpointMiddlewareVersion,
				function(...)
					local targetPlayer = fireCtxRef.player
					local sender = if unreliable then fireUnreliableClient else fireReliableClient
					sender(targetPlayer, {
						t = if unreliable then "u" else "e",
						n = namespaceName,
						k = eventName,
						a = { ... },
					})
				end,
				function()
					local created = {
						kind = "event",
						namespace = namespaceName,
						name = eventName,
						direction = "out",
						player = nil,
						unreliable = unreliable == true,
					}
					fireCtxRef = created
					return created
				end
			)

			ctx.player = player
			pipeline(...)
		end

		function event:FireAll(...)
			local pipeline, ctx = getOrBuildPipeline(
				fireAllPipelineCache,
				endpointMiddleware,
				endpointMiddlewareVersion,
				function(...)
					(if unreliable then fireUnreliableAll else fireReliableAll)({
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
						player = nil,
						unreliable = unreliable == true,
					}
				end
			)

			ctx.player = nil
			pipeline(...)
		end

		function event:FireExcept(excluded: Player, ...)
			excluded = toPlayer(excluded) -- accept a wrapped user
			local args = { ... }
			for _, player in getPlayers() do
				if player ~= excluded then
					self:Fire(player, table.unpack(args))
				end
			end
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

		event.OnServerEvent = event.On
		event.Connect = event.On

		events[cacheKey] = event
		return event
	end

	function manager:dispatchFromClient(player: Player, eventName: string, args, unreliable: boolean?)
		local cacheKey = (if unreliable then "u:" else "e:") .. eventName
		local handler = handlers[cacheKey]
		if handler then
			local pipeline = getOrBuildPipeline(
				handler.inboundPipelineCache,
				handler.middleware,
				handler.middlewareVersion,
				function(...)
					-- deliver the resolved user (falls back to the raw player before
					-- the user's data is ready). Identity is read per-thread so a
					-- yielding middleware can't attribute it to the wrong dispatch.
					local running = coroutine.running()
					handler.callback(_currentUser[running] or _currentPlayer[running], ...)
				end,
				function()
					-- static fields as raw keys; player/user resolve per running thread
					return setmetatable({
						kind = "event",
						namespace = namespaceName,
						name = eventName,
						direction = "in",
						unreliable = handler.unreliable,
					}, _ctxIdentityMeta)
				end
			)

			task.spawn(function()
				local running = coroutine.running()
				_currentPlayer[running] = player
				_currentUser[running] = if _userResolver then _userResolver(player) else nil
				local ok, err = pcall(pipeline, table.unpack(args or {}))
				_currentPlayer[running] = nil
				_currentUser[running] = nil
				if not ok then
					warn(("Net: inbound event '%s.%s' errored — %s"):format(namespaceName, eventName, tostring(err)))
				end
			end)
		end
	end

	return manager
end

return {
	new = new,
	setUserResolver = function(fn)
		_userResolver = fn
	end,
}
