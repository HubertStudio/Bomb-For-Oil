--[[
	Aether.Guards  (server-only inbound protection)

	Middleware for the Net layer. Installed globally by Aether.Launch with a 30 Hz
	per-player default, and available as shared("Guards") for per-namespace or
	per-endpoint tightening:

	  shared("Net").Server("Combat"):Use(shared("Guards").rateLimit({ hz = 10 }))

	rateLimit(opts?) → middleware
	  opts.hz        — sustained inbound requests/sec per player (default 30)
	  opts.burst     — bucket capacity / max burst (default = hz)
	  opts.kickAfter — consecutive denials before the player is kicked (default 300)

	Only inbound (client → server) traffic is limited; outbound is untouched. Over-
	limit events are dropped; over-limit RPCs error back to the caller.
]]

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

assert(RunService:IsServer(), "Aether.Guards can only be used on the server")

local Guards = {}

function Guards.rateLimit(opts: { hz: number?, burst: number?, kickAfter: number? }?)
	opts = opts or {}
	local hz = opts.hz or 30
	local burst = opts.burst or hz
	local kickAfter = opts.kickAfter or 300

	-- token bucket per player, keyed by UserId
	local buckets: { [number]: { tokens: number, last: number, violations: number, lastWarned: number? } } = {}

	-- Free a player's bucket when they leave so the table can't grow unbounded.
	Players.PlayerRemoving:Connect(function(player)
		buckets[player.UserId] = nil
	end)

	return function(nextFn, ctx)
		return function(...)
			-- only limit inbound client→server traffic
			if ctx.direction ~= "in" then
				return nextFn(...)
			end
			local player = ctx.player
			if not player then
				return nextFn(...)
			end

			local userId = player.UserId
			local now = os.clock()
			local bucket = buckets[userId]
			if not bucket then
				bucket = { tokens = burst, last = now, violations = 0 }
				buckets[userId] = bucket
			end

			-- refill based on elapsed time, capped at burst
			bucket.tokens = math.min(burst, bucket.tokens + (now - bucket.last) * hz)
			bucket.last = now

			if bucket.tokens >= 1 then
				bucket.tokens -= 1
				bucket.violations = 0
				return nextFn(...)
			end

			-- over limit
			bucket.violations += 1
			if bucket.violations >= kickAfter then
				buckets[userId] = nil
				player:Kick("[Aether] Too many requests — please rejoin.")
				return
			end

			-- Said once per player every few seconds: a dropped event is otherwise
			-- invisible, and looks like the feature behind it being broken
			if now - (bucket.lastWarned or -math.huge) >= 5 then
				bucket.lastWarned = now
				warn(("[Aether.Guards] rate limited %s at %d Hz: dropped %s %s/%s"):format(
					player.Name,
					hz,
					tostring(ctx.kind),
					tostring(ctx.namespace),
					tostring(ctx.name)
				))
			end

			if ctx.kind == "function" then
				-- RPCs surface an error so the caller's promise rejects
				error("Aether.Guards: rate limited")
			end
			-- events are dropped silently
			return
		end
	end
end

return Guards
