--!nonstrict

--[=[
	The boards tagged Redis: each shows where this player stands on its
	leaderboard -- the 25 above them, them, the 25 below -- read once, as they
	joined (RedisLeaderboardService), and drawn by RedisBoard. Not refreshed
	after: asked for once a session, to keep the traffic down.

	A board is matched to its rows by the RedisKey the server gives it.
]=]

local Observers = shared("Observers")
local Net = shared("Net")
local RedisBoard = shared("RedisBoard")

local getWindowRpc = Net.Client("RedisLeaderboard"):Rpc("GetWindow")

local TAG = "Redis"

-- Tries at the rows, and seconds between them: on joining, the server may
-- still be loading this player's data, or reading the rows
local ATTEMPTS = 4
local RETRY_DELAY = 3

local RedisLeaderboardController = {
	-- [Redis key] = that board's rows, once read
	_window = nil,
	-- Every board in the map, drawn or waiting to be
	_boards = {},
}

function RedisLeaderboardController:_draw(board)
	local key = board.model:GetAttribute("RedisKey")
	if self._window and key then
		board:Render(self._window[key])
	end
end

function RedisLeaderboardController:_request(attempt: number)
	local function retry()
		if attempt < ATTEMPTS then
			task.delay(RETRY_DELAY, self._request, self, attempt + 1)
		end
	end

	getWindowRpc:Request():andThen(function(window)
		if type(window) ~= "table" then
			retry()
			return
		end
		self._window = window
		for board in self._boards do
			self:_draw(board)
		end
	end):catch(retry)
end

function RedisLeaderboardController:onStart()
	Observers.observeTag(TAG, function(model)
		local board = RedisBoard.new(model)
		if not board then
			return function() end
		end
		self._boards[board] = true
		self:_draw(board)

		-- Which leaderboard it is comes from the server, maybe after the board
		local keyChanged = model:GetAttributeChangedSignal("RedisKey"):Connect(function()
			self:_draw(board)
		end)

		return function()
			keyChanged:Disconnect()
			self._boards[board] = nil
			board:Destroy()
		end
	end)

	self:_request(1)
end

return RedisLeaderboardController
