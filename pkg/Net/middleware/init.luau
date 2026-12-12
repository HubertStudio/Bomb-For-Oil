local ReplicatedStorage = game:GetService("ReplicatedStorage")
local packages = ReplicatedStorage:FindFirstChild("Packages") or ReplicatedStorage
local Bufferize = require(packages:WaitForChild("Bufferize"))

local function logger(next, ctx)
	return function(...)
		print(string.format("[Net] %s %s.%s (%s)", ctx.kind, ctx.namespace, ctx.name, ctx.direction))
		return next(...)
	end
end

local function throttle(seconds: any)
	local limit = 0.1
	local allowEvent = true
	local allowFunction = false

	if type(seconds) == "number" then
		limit = seconds
	elseif type(seconds) == "table" then
		local options = seconds
		if type(options.seconds) == "number" then
			limit = options.seconds
		elseif type(options.throttle) == "number" then
			limit = options.throttle
		end

		if options.event ~= nil then
			allowEvent = options.event == true
		end
		if options["function"] ~= nil then
			allowFunction = options["function"] == true
		end
	end

	local lastByKey = {}

	return function(next, ctx)
		return function(...)
			if (ctx.kind == "event" and not allowEvent) or (ctx.kind == "function" and not allowFunction) then
				return next(...)
			end

			local playerId = if ctx.player and ctx.player.UserId then tostring(ctx.player.UserId) else "global"
			local key = string.format("%s|%s|%s|%s", ctx.kind, ctx.namespace, ctx.name, playerId)
			local now = os.clock()
			local last = lastByKey[key]
			if last and (now - last) < limit then
				if ctx.kind == "function" then
					error("Net throttle: function call throttled")
				end
				return
			end

			lastByKey[key] = now
			return next(...)
		end
	end
end

local function bufferize(next, ctx)
	return function(...)
		if ctx.direction == "out" then
			local encoded = Bufferize.encode(...)
			return next({
				__netb = true,
				b = encoded,
			})
		end

		local first = select(1, ...)
		if
			ctx.direction == "in"
			and select("#", ...) == 1
			and type(first) == "table"
			and first.__netb == true
			and typeof(first.b) == "buffer"
		then
			local ok, decodedOrError = pcall(Bufferize.decode, first.b)
			if not ok then
				if ctx.kind == "function" then
					error("Net.bufferize decode failed: " .. tostring(decodedOrError))
				end
				return
			end

			local decoded = table.pack(decodedOrError)
			return next(table.unpack(decoded, 1, decoded.n))
		end

		return next(...)
	end
end

return {
	logger = logger,
	throttle = throttle,
	bufferize = bufferize,
}
