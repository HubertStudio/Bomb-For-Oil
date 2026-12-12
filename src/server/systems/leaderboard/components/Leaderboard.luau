local DataStoreService = game:GetService("DataStoreService")

--[=[
	One leaderboard in Roblox's ordered data stores: its top 100, read now and then (Refresh, Get), and a player's
	score raised on it (UpdateScore) -- never lowered, as every place's leave also writes it (submitScores), so a
	board keeps each player's best whichever place wrote it last.
]=]

local Leaderboard = {}
Leaderboard.__index = Leaderboard

function Leaderboard.new(storeName: string)
	local self = setmetatable({}, Leaderboard)
	self._store = DataStoreService:GetOrderedDataStore(storeName .. "_v2")
	-- The top of the board as last read: { { key = "<userId>", value = score } }, best first
	self._cache = {}
	-- [userId] = the score the board has for them: from that read, and from this server's own writes since
	self._scores = {}
	return self
end

-- Whether `score` is worth writing for `userId`: above what the board is known to have for them
function Leaderboard:_ShouldUpdate(userId: number, score: number)
	local currentScore = self._scores[userId]

	if not currentScore then
		return true
	end

	return score > currentScore
end

-- Raises a player's score on the board to `score`, if it is higher than what the board has for them
function Leaderboard:UpdateScore(userId: number, score: number)
	if not self:_ShouldUpdate(userId, score) then
		return
	end

	local success, err = pcall(function()
		self._store:UpdateAsync(tostring(userId), function(old)
			if type(old) == "number" and old >= score then
				return nil
			end
			return score
		end)
	end)

	if success then
		self._scores[userId] = math.max(self._scores[userId] or score, score)
	else
		warn(`[Leaderboard] Failed to update score for {userId}: {err}`)
	end
end

-- Retrieves and caches the top players from the datastore
function Leaderboard:Refresh()
	local success, result = pcall(function()
		return self._store:GetSortedAsync(false, 100) :: DataStorePages
	end)

	if success then
		self._cache = result:GetCurrentPage()
		for _, entry in self._cache do
			local userId = tonumber(entry.key)
			if userId then
				self._scores[userId] = math.max(self._scores[userId] or entry.value, entry.value)
			end
		end
	else
		warn("[Leaderboard] Failed to fetch leaderboard data:", result)
	end
end

-- Gets the leaderboard data from the cache
function Leaderboard:Get()
	return self._cache
end

return Leaderboard
