local DataStoreService = game:GetService("DataStoreService")

local Leaderboard = {}
Leaderboard.__index = Leaderboard

function Leaderboard.new(storeName: string)
	local self = setmetatable({}, Leaderboard)
	self._store = DataStoreService:GetOrderedDataStore(storeName .. "_v2")
	self._cache = {}
	return self
end

function Leaderboard:_ShouldUpdate(userId: number, score: number)
	local currentScore = self._cache[userId]

	if not currentScore then
		return true
	end

	return score > currentScore
end

-- Sets or updates a player's score in the datastore
function Leaderboard:UpdateScore(userId: number, score: number)
	if not self:_ShouldUpdate(userId, score) then
		warn("[Leaderboard] Score is not higher than current score, skipping update")
		return
	end

	local success, err = pcall(function()
		self._store:SetAsync(userId, score)
	end)

	if not success then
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
	else
		warn("[Leaderboard] Failed to fetch leaderboard data:", result)
	end
end

-- Gets the leaderboard data from the cache
function Leaderboard:Get()
	return self._cache
end

return Leaderboard
