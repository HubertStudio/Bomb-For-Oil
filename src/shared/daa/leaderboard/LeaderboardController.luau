-- nonstrict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")


local Observers = shared("Observers")

local Net = shared("Net")
local Cache = shared("Cache")
local Leaderboard = shared("Leaderboard")

local ns         = Net.Client("Leaderboard")
local reqRpc     = ns:Rpc("ReqLeaderboard")
local updateEvt  = ns:Event("OnUpdate")

local LeaderboardController = {}
LeaderboardController.__index = LeaderboardController

function LeaderboardController:getName(userId: number)
	local success, result = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)

	if not success then
		--warn("[Leaderboard] Failed to get player name for", userId)
		return
	end

	return result
end

function LeaderboardController:getThumbnail(userId: number)
	local success, result = pcall(function()
		return Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size150x150)
	end)

	if not success then
		--warn("[Leaderboard] Failed to get player name for", userId)
		return
	end

	return result
end

function LeaderboardController:onStart(args)
	local activeLeaderboards = {}
	local activeCache = Cache.new()

	local function getPlayerData(userId: string, callback)
		local formattedId = tonumber(userId)
		if not formattedId then
			--warn("Invalid userId", userId)
			return
		end

		local cachedData = activeCache:Get(formattedId)
		if cachedData then
			callback(cachedData)
		end

		local name: string = self:getName(formattedId)
		if not name then
			--warn("Failed to get name for", formattedId)
			return
		end

		local thumbnail: string = self:getThumbnail(formattedId)
		if not thumbnail then
			--warn("Failed to get thumbnail for", formattedId)
			return
		end

		local dataSet = { Username = name, Thumbnail = thumbnail }
		activeCache:Set(formattedId, dataSet)
		callback(dataSet)
	end

	Observers.observeTag("Leaderboard", function(instance)
		local active = Leaderboard.new(instance, getPlayerData)
		local id: string = active:GetId()
		activeLeaderboards[id] = active

		reqRpc:Request(id):andThen(function(arg)
			active:Update(arg)
		end):catch(function() end)

	 	return function()
			active:Destroy()
		end 
	end)
	
	updateEvt:On(function(id, data)
		if not activeLeaderboards[id] then
			return
		end
		activeLeaderboards[id]:Update(data)
	end)
end

return LeaderboardController
