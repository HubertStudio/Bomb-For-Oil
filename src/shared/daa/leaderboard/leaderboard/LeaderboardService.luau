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

local ns        = Net.Server("Leaderboard")
local updateEvt = ns:Event("OnUpdate")
local reqRpc    = ns:Rpc("ReqLeaderboard")

local LeaderboardService = {
	_leaderboards = {},
}

function LeaderboardService:onStart()
	local updateHooks = {
		DaysLeaderboard    = shared("MaxDays"),
		KillsLeaderboard   = shared("MaxKills"),
		TicketsLeaderboard = shared("MaxTickets"),
	}

	

	Observers.observeTag("Leaderboard", function(leaderboardModel) 
		local leaderboardDomain = leaderboardModel:GetAttribute("Domain")
		local leaderboardType = leaderboardModel:GetAttribute("Type")

		local leaderboardId = assingId(leaderboardModel)
		local leaderboardStore: string = leaderboardDomain .. leaderboardType
		local leaderboard = Leaderboard.new(leaderboardStore)
		self._leaderboards[leaderboardId] = leaderboard

		local function refresh()
			if canGet() then
				leaderboard:Refresh()
				
				updateEvt:FireAll(leaderboardId, leaderboard:Get())
			end
		end
		task.spawn(refresh)
		loop(20, refresh)

		local hook = updateHooks[leaderboardDomain]
		if not hook then
			warn("NO HOOK FOR", leaderboardDomain)
			return
		end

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

	reqRpc:OnRequest(function(player: Player, id)
		local leaderboard = self._leaderboards[id]
		if leaderboard then
			return leaderboard:Get()
		end
		return nil
	end)
end

return LeaderboardService
