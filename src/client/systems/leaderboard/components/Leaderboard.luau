--!nonstrict

--[=[
	One of the lobby's top-score boards (a model tagged Leaderboard, drawn for LeaderboardController): our board
	(ReplicatedStorage.Assets.Primitives.Leaderboard, dressed by LeaderboardLook) on the model's PrimaryPart, a row
	per player, best first, each with its rank, face, name and score; the player's own row lit gold.

	  Leaderboard.new(model, getPlayerData) -> board
	  board:GetId()          the board's id (the model's name), which the server's rows are sent under
	  board:Update(rows)     rows of { key = userId, value = score }, from the server, in any order
	  board:Destroy()
]=]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = shared("Trove")
local LeaderboardLook = shared("LeaderboardLook")

local LocalPlayer = Players.LocalPlayer
local primitives = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Primitives"):WaitForChild("Leaderboard")
local SurfaceGuiTemplate = primitives:WaitForChild("SurfaceGui")
local EntryTemplate = primitives:WaitForChild("Entry")

local LeaderboardClient = {}
LeaderboardClient.__index = LeaderboardClient

function LeaderboardClient.new(model: Model, getPlayerData)
	local self =
		setmetatable({ _rows = {}, _names = {}, _getPlayerData = getPlayerData, _id = model.Name }, LeaderboardClient)
	self._trove = Trove.new()
	local part = model.PrimaryPart
	if not part then
		return self
	end
	local gui = SurfaceGuiTemplate:Clone()
	self._trove:Add(gui)
	gui.Adornee = part
	LeaderboardLook.dress(gui, model, false)
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	self._gui = gui
	self._list = gui:WaitForChild("Frame")
	return self
end

function LeaderboardClient:GetId()
	return self._id
end

-- The row for `userId`, made the first time: its face at once, and its name when it's known (_askNames)
function LeaderboardClient:_row(userId: string)
	local row = self._rows[userId]
	if row then
		return row
	end
	row = EntryTemplate:Clone()
	row.Name = "Entry_" .. userId
	LeaderboardLook.name(row, "...")
	LeaderboardLook.face(row, userId)
	row.Parent = self._list
	self._rows[userId] = row
	self._trove:Add(row)
	if self._getPlayerData then
		table.insert(self._names, { userId = userId, row = row })
		self:_askNames()
	end
	return row
end

-- The new rows' names, asked one at a time as before, but behind the board: Update makes every row and sets the
-- list's length at once. Asked in Update, in turn, a hundred names kept a new board from scrolling until the last
-- came back, 15 to 75 seconds after joining (the user, 12-08)
function LeaderboardClient:_askNames()
	if self._asking then
		return
	end
	self._asking = true
	task.spawn(function()
		while #self._names > 0 do
			local ask = table.remove(self._names, 1)
			if ask.row.Parent then
				local ok, err = pcall(self._getPlayerData, ask.userId, function(data)
					if ask.row.Parent and data then
						LeaderboardLook.name(ask.row, data.Username)
					end
				end)
				if not ok then
					warn("[Leaderboard] name for " .. ask.userId .. ": " .. tostring(err))
				end
			end
		end
		self._asking = false
	end)
end

function LeaderboardClient:Update(data)
	if not (data and self._list) then
		return
	end
	local sorted = table.clone(data)
	table.sort(sorted, function(a, b)
		return (tonumber(a.value) or 0) > (tonumber(b.value) or 0)
	end)
	local seen = {}
	for rank, props in sorted do
		local userId = tostring(props.key)
		seen[userId] = true
		local row = self:_row(userId)
		row.LayoutOrder = rank
		LeaderboardLook.fill(row, rank, tonumber(props.value), userId == tostring(LocalPlayer.UserId))
	end
	for userId, row in self._rows do
		if not seen[userId] then
			row:Destroy()
			self._rows[userId] = nil
		end
	end
	-- The list's length, in the board's pixels
	local layout = self._list:FindFirstChildOfClass("UIListLayout")
	local gap = if layout then layout.Padding.Offset else 0
	local height = EntryTemplate.Size.Y.Offset
	self._list.CanvasSize = UDim2.fromOffset(0, math.max(0, #sorted * (height + gap) - gap))
	local empty = self._gui:FindFirstChild("Empty")
	if empty then
		empty.Visible = #sorted == 0
	end
end

function LeaderboardClient:Destroy()
	table.clear(self._names)
	self._trove:Destroy()
end

return LeaderboardClient
