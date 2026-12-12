--!nonstrict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")



local Player: Player = Players.LocalPlayer
local Packages = ReplicatedStorage.Packages


local Trove = shared("Trove")

local PlayerGui: PlayerGui = Player:WaitForChild("PlayerGui") :: PlayerGui


local SurfaceGui = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Primitives"):WaitForChild("Leaderboard"):WaitForChild("SurfaceGui")
local Entry = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Primitives"):WaitForChild("Leaderboard"):WaitForChild("Entry")
 
local LeaderboardClient = {}
LeaderboardClient.__index = LeaderboardClient

function LeaderboardClient.new(...)
	local self = setmetatable({
		_idStore = {},
		_order = {},
        _getPlayerData = nil,
        _id = nil,
	}, LeaderboardClient)
	self:Construct(...)
	return self
end

function LeaderboardClient:GetId()
	return self._id
end

function LeaderboardClient:CreateEntry(userId: string)
	local entry: Frame = Entry:Clone() :: Frame
	self._trove:Add(entry)
	entry.Parent = self._contentFrame

	local usernameLabel: TextLabel = entry:FindFirstChild("Username", true) :: TextLabel
	local thumbnail: ImageLabel = entry:FindFirstChild("Thumbnail", true) :: ImageLabel
	local scoreLabel: TextLabel = entry:FindFirstChild("Score", true) :: TextLabel

	local entryRes = {
		updateScore = function(score: number)
			if not scoreLabel then
				return
			end

			scoreLabel.Text = tostring(score)
			local textLabel: TextLabel? = scoreLabel:FindFirstChild("TextLabel") :: TextLabel?
			if textLabel then
				textLabel.Text = tostring(score)
			end
		end,
		updateUsername = function(username: string)
			if not usernameLabel then
				return
			end
            
			usernameLabel.Text = username
			local usernameTextLabel: TextLabel? = usernameLabel:FindFirstChild("TextLabel", true) :: TextLabel?
			if usernameTextLabel then
				usernameTextLabel.Text = username
			end
		end,
		updateThumbnail = function(thumbnailUrl: string)
			if not thumbnail then
				return
			end

			thumbnail.Image = thumbnailUrl
		end,
	}

	self._getPlayerData(userId, function(params)
		entryRes.updateUsername(params.Username)
		entryRes.updateThumbnail(params.Thumbnail)
	end)

	return entryRes
end

function LeaderboardClient:GetEntry(userId: string)
	if self._idStore[userId] then
		return self._idStore[userId]
	else
		self._idStore[userId] = self:CreateEntry(userId)
		return self._idStore[userId]
	end
end

function LeaderboardClient:Construct(rootModel: Model, getPlayerData)
    
	if not rootModel.PrimaryPart then
		--warn("Leaderboard model missing PrimaryPart")
		return
	end
    
	self._getPlayerData = getPlayerData
	self._id = rootModel.Name
	self._trove = Trove.new()

	local surfaceGui: SurfaceGui = SurfaceGui:Clone() :: SurfaceGui
	self._trove:Add(surfaceGui)
	surfaceGui.Adornee = rootModel.PrimaryPart
	surfaceGui.Parent = PlayerGui

	self._contentFrame = surfaceGui:WaitForChild("Frame") :: Frame
end

function LeaderboardClient:Update(data)
	if not data then
		--warn("Leaderboard data is nil", data)
		return
	end

	local currentEntries = self._idStore
	for index, props in data do
		-- table.remove(currentEntries, index)
		local entry = self:GetEntry(props.key)
		entry.updateScore(props.value)
	end
end

function LeaderboardClient:Destroy()
	if self._trove then
		self._trove:Destroy()
	end
end

return LeaderboardClient
