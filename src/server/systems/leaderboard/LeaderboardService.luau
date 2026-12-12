local Players = game:GetService("Players")
local Observers = shared("Observers")
-- Services

-- Libraries
local Leaderboard = shared("Leaderboard")
local loop = shared("loop")
local assingId = shared("assignId")

local canSet = shared("canSet")
local canGet = shared("canGet")

local Net = shared("Net")
local Users = shared("Data")

local ns        = Net.Server("Leaderboard")
local updateEvt = ns:Event("OnUpdate")
local reqRpc    = ns:Rpc("ReqLeaderboard")

-- The Days board ranks Waves now, in a store of its own: a board in the map
-- still marked with the old Domain is taken as the new one
local RENAMED_DOMAINS = {
	DaysLeaderboard = "WavesLeaderboard",
}

-- Seconds between a board's reads. A server's sorted-read budget is 5 + 2 per
-- player a minute: three boards read once a minute fit in a lone player's 7,
-- where every 20 seconds (9 a minute) ran it dry
local REFRESH_EVERY = 60

local LeaderboardService = {
	_leaderboards = {},
	-- Every board with what it ranks: { leaderboard, hook }
	_scored = {},
}

-- `player`'s scores onto every board, each its hook's (userId, value) for them,
-- as far as the write budget allows
function LeaderboardService:_score(player: Player)
	for _, board in self._scored do
		if not canSet() then
			warn("SET BUDGET EXCEEDED")
			return
		end
		local id, value = board.hook(player)
		if id and value then
			board.leaderboard:UpdateScore(id, value)
		end
	end
end

function LeaderboardService:onStart()
	local updateHooks = {
		WavesLeaderboard   = shared("MaxWaves"),
		KillsLeaderboard   = shared("MaxKills"),
		TicketsLeaderboard = shared("MaxTickets"),
	}

	

	Observers.observeTag("Leaderboard", function(leaderboardModel) 
		local leaderboardDomain = leaderboardModel:GetAttribute("Domain")
		leaderboardDomain = RENAMED_DOMAINS[leaderboardDomain] or leaderboardDomain
		local leaderboardType = leaderboardModel:GetAttribute("Type")

		local leaderboardId = assingId(leaderboardModel)
		-- The id told to the clients as an attribute, which they watch: one that
		-- sees the board before its rename gets here still finds it by this
		-- (LeaderboardController)
		leaderboardModel:SetAttribute("LeaderboardId", leaderboardId)
		local leaderboardStore: string = leaderboardDomain .. leaderboardType
		local leaderboard = Leaderboard.new(leaderboardStore)
		self._leaderboards[leaderboardId] = leaderboard

		local function read()
			leaderboard:Refresh()
			updateEvt:FireAll(leaderboardId, leaderboard:Get())
		end
		-- Read once as the server starts, whatever the budget, so a board is never
		-- left empty; then every REFRESH_EVERY while the budget allows
		task.spawn(read)
		loop(REFRESH_EVERY, function()
			if canGet() then
				read()
			end
		end)

		local hook = updateHooks[leaderboardDomain]
		if not hook then
			warn("NO HOOK FOR", leaderboardDomain)
			return
		end
		table.insert(self._scored, { leaderboard = leaderboard, hook = hook })

		-- Everyone still here, every two minutes: the lobby's own changes (Tickets
		-- spent in its shops). Each player is written as they join too (_score).
		local function updatePlayers()
			for index, player: Player in Players:GetPlayers() do
				if canSet() then
					local id, value = hook(player)
					if id and value then
						leaderboard:UpdateScore(id, value)
					end
				else
					warn("SET BUDGET EXCEEDED")
				end
			end
		end

		task.delay(5, function()
			updatePlayers()
			loop(60 * 2, updatePlayers)
		end)
	end)

	-- Each player's scores onto the boards as they join, their data loaded: the
	-- Kills and Waves they bring from their last game. A lobby visit is a minute
	-- or two before a room teleports them out, which the two-minute round above
	-- mostly misses -- the Redis boards write on joining the same way
	-- (RedisLeaderboardService).
	Users:onReady(function(user)
		local player = user:getInstance()
		if player then
			self:_score(player)
		end
	end)

	reqRpc:OnRequest(function(player: Player, id)
		local leaderboard = self._leaderboards[id]
		if leaderboard then
			return leaderboard:Get()
		end
		return nil
	end)
end

return LeaderboardService
