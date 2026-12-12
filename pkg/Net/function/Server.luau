local Promise = require(script:FindFirstAncestor("Packages").Promise)

local function isPromise(value)
    return type(value) == "table"
        and type((value :: any).andThen) == "function"
        and type((value :: any).catch) == "function"
end

local function composeMiddlewares(middlewares, base, ctx)
    local pipeline = base
    for i = #middlewares, 1, -1 do
        pipeline = middlewares[i](pipeline, ctx)
    end
    return pipeline
end

-- ── inbound identity (Aether user-swap + R3 fix) ─────────────────
-- See event/Server.luau. Identity is thread-local so a yielding middleware can't
-- clobber the player/user of a concurrent dispatch.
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
    sendToClient,
    timeoutSeconds: number,
    getNamespaceMiddleware,
    getGlobalMiddleware,
    getNamespaceMiddlewareVersion,
    getGlobalMiddlewareVersion
)
    local handlers = {}
    local functions = {}
    local pendingCalls = {}
    local nextCallId = 0

    getNamespaceMiddleware = getNamespaceMiddleware or function()
        return {}
    end
    getGlobalMiddleware = getGlobalMiddleware or function()
        return {}
    end
    getNamespaceMiddlewareVersion = getNamespaceMiddlewareVersion
        or function()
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
        cache.pipeline =
            composeMiddlewares(getCombinedMiddleware(endpointMiddleware), base, cache.ctx)
        return cache.pipeline, cache.ctx
    end

    function manager:createFunction(functionName: string)
        local existing = functions[functionName]
        if existing then
            return existing
        end

        local rpc = {}
        local endpointMiddleware = {}
        local endpointMiddlewareVersion = 0
        local invokePipelineCache = {}

        function rpc:Use(...)
            for _, middleware in { ... } do
                table.insert(endpointMiddleware, middleware)
            end
            endpointMiddlewareVersion += 1
            return self
        end

        function rpc:On(callback)
            handlers[functionName] = {
                callback = callback,
                middleware = endpointMiddleware,
                middlewareVersion = endpointMiddlewareVersion,
                inboundPipelineCache = {},
            }
            return self
        end

        function rpc:Invoke(player: Player, ...)
            player = toPlayer(player) -- accept a wrapped user as the target
            nextCallId += 1
            local callId = tostring(nextCallId)
            local args = table.pack(...)

            local invokePipeline, ctx = getOrBuildPipeline(
                invokePipelineCache,
                endpointMiddleware,
                endpointMiddlewareVersion,
                function(...)
                    local outgoing = table.pack(...)
                    return Promise.new(function(resolve, reject)
                        pendingCalls[callId] = {
                            resolved = false,
                            player = player,
                            resolve = resolve,
                            reject = reject,
                        }

                        task.delay(timeoutSeconds, function()
                            local pending = pendingCalls[callId]
                            if pending == nil or pending.resolved then
                                return
                            end

                            pendingCalls[callId] = nil
                            reject("RPC timeout")
                        end)

                        sendToClient(player, {
                            t = "q",
                            n = namespaceName,
                            k = functionName,
                            id = callId,
                            a = { table.unpack(outgoing, 1, outgoing.n) },
                        })
                    end)
                end,
                function()
                    return {
                        kind = "function",
                        namespace = namespaceName,
                        name = functionName,
                        direction = "out",
                        player = nil,
                    }
                end
            )

            ctx.player = player
            return invokePipeline(table.unpack(args, 1, args.n))
        end

        rpc.Request = rpc.Invoke
        rpc.OnRequest = rpc.On

        functions[functionName] = rpc
        return rpc
    end

    function manager:dispatchRequest(player: Player, functionName: string, callId: string, args)
        local handler = handlers[functionName]
        if handler == nil then
            sendToClient(player, {
                t = "r",
                n = namespaceName,
                id = callId,
                ok = false,
                a = { "RPC not found" },
            })
            return
        end

        local requestPipeline = getOrBuildPipeline(
            handler.inboundPipelineCache,
            handler.middleware,
            handler.middlewareVersion,
            function(targetPlayer, ...)
                -- deliver the resolved user (falls back to the raw player pre-ready)
                return handler.callback(_currentUser[coroutine.running()] or targetPlayer, ...)
            end,
            function()
                return setmetatable({
                    kind = "function",
                    namespace = namespaceName,
                    name = functionName,
                    direction = "in",
                }, _ctxIdentityMeta)
            end
        )

        task.spawn(function()
            local running = coroutine.running()
            _currentPlayer[running] = player
            _currentUser[running] = if _userResolver then _userResolver(player) else nil
            local response = table.pack(pcall(requestPipeline, player, table.unpack(args or {})))
            _currentPlayer[running] = nil
            _currentUser[running] = nil
            local success = response[1]
            if not success then
                sendToClient(player, {
                    t = "r",
                    n = namespaceName,
                    id = callId,
                    ok = false,
                    a = { response[2] },
                })
                return
            end

            local result = response[2]
            if response.n == 2 and isPromise(result) then
                result:andThen(function(...)
                    sendToClient(player, {
                        t = "r",
                        n = namespaceName,
                        id = callId,
                        ok = true,
                        a = table.pack(...),
                    })
                end, function(errorMessage)
                    sendToClient(player, {
                        t = "r",
                        n = namespaceName,
                        id = callId,
                        ok = false,
                        a = { errorMessage },
                    })
                end)
            else
                local values = table.pack(table.unpack(response, 2, response.n))
                sendToClient(player, {
                    t = "r",
                    n = namespaceName,
                    id = callId,
                    ok = true,
                    a = values,
                })
            end
        end)
    end

    function manager:dispatchResponse(sender: Player, callId: string, ok: boolean, args)
        local pending = pendingCalls[callId]
        if pending == nil then
            return
        end

        if pending.player ~= sender then
            return
        end

        pending.resolved = true
        pendingCalls[callId] = nil
        if ok then
            pending.resolve(table.unpack(args or {}))
        else
            pending.reject((args and args[1]) or "RPC failed")
        end
    end

    function manager:clearPlayer(player: Player)
        for callId, pending in pendingCalls do
            if pending.player == player then
                pending.resolved = true
                pendingCalls[callId] = nil
                pending.reject("RPC caller disconnected")
            end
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
