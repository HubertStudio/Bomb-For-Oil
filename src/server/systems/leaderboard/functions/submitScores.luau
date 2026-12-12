--!nonstrict

--[=[
	submitScores(userId, scores)

	Sends a player's scores -- { [Field] = value }, LeaderboardsConfig's fields -- to every global leaderboard,
	where the lobby's boards read them:

	  Roblox's ordered data stores   raised to the score, never lowered: what the lobby's boards write as players
	                                 join (LeaderboardService, Leaderboard:UpdateScore)
	  Upstash Redis                  set to it, every board in one request: as the lobby's Redis boards write as
	                                 players join (RedisLeaderboardService)

	A score of 0 or less is left out, as the lobby's hooks leave it (MaxWaves, MaxKills, MaxTickets). Yields until
	both are done. A failure is warned about once per reason on this server, never thrown -- without the Redis
	token or HTTP requests (Upstash), every leave would say so again.
]=]

local DataStoreService = game:GetService("DataStoreService")

local LeaderboardsConfig = shared("LeaderboardsConfig")
local Upstash = shared("Upstash")

-- Each board's ordered data store, once opened
local stores = {}
-- Every reason already warned about
local warned = {}

local function warnOnce(reason: string)
	if not warned[reason] then
		warned[reason] = true
		warn("[Leaderboards] " .. reason)
	end
end

local function storeOf(name: string): OrderedDataStore
	local store = stores[name]
	if not store then
		store = DataStoreService:GetOrderedDataStore(name)
		stores[name] = store
	end
	return store
end

return function(userId: number, scores: { [string]: any })
	local key = tostring(userId)
	local commands = {}
	for _, board in LeaderboardsConfig.Boards do
		local value = scores[board.Field]
		if type(value) == "number" and value > 0 then
			-- (an ordered data store keeps whole numbers)
			value = math.floor(value)
			local name = board.Domain .. LeaderboardsConfig.Type
			local ok, err = pcall(function()
				storeOf(name .. "_v2"):UpdateAsync(key, function(old)
					if type(old) == "number" and old >= value then
						return nil
					end
					return value
				end)
			end)
			if not ok then
				warnOnce(("writing %s to %s_v2 failed: %s"):format(board.Field, name, tostring(err)))
			end
			table.insert(commands, { "ZADD", "lb:" .. name, tostring(value), key })
		end
	end
	if #commands > 0 then
		local _, why = Upstash.pipeline(commands)
		if why then
			warnOnce(("sending scores to Redis failed: %s"):format(tostring(why)))
		end
	end
end
