--!nonstrict

--[=[
	Sends each player's scores to the global leaderboards as they leave this place (submitScores, LeaderboardsConfig)
	-- the same file in every place, the gameplay place and the tutorial too, so the waves of a run they quit or
	leave from count without coming back to the lobby (the user, 11-22: "the values are not send if the player
	exits the game in gameplay or tutorial places"). The lobby's boards also write their scores as they join it
	(LeaderboardService, RedisLeaderboardService).

	Their scores are read as they leave, while their data is still theirs (Data:onLeaving, which runs before it is
	saved and let go), and sent in the background, so the save does not wait on them. A server closing waits for
	what is still being sent, up to CLOSE_WAIT seconds.
]=]

local Data = shared("Data")
local LeaderboardsConfig = shared("LeaderboardsConfig")
local submitScores = shared("submitScores")

-- The longest a closing server waits for scores still being sent
local CLOSE_WAIT = 25

local LeaderboardSubmitService = {}

-- How many players' scores are being sent now
local sending = 0

function LeaderboardSubmitService:onInit() end

function LeaderboardSubmitService:onStart()
	Data:onLeaving(function(user)
		local player = user:getInstance()
		local userId = player and player.UserId
		-- (Studio's test players have ids below 1: nobody's to rank)
		if type(userId) ~= "number" or userId < 1 then
			return
		end
		local scores = {}
		for _, board in LeaderboardsConfig.Boards do
			scores[board.Field] = user:get(board.Field)
		end
		sending += 1
		task.spawn(function()
			local ok, err = pcall(submitScores, userId, scores)
			if not ok then
				warn("[Leaderboards] sending scores failed: " .. tostring(err))
			end
			sending -= 1
		end)
	end)

	game:BindToClose(function()
		local deadline = os.clock() + CLOSE_WAIT
		while sending > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

return LeaderboardSubmitService
