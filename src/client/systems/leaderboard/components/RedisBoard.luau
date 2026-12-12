--!nonstrict

--[=[
	The board around the player (a model tagged Redis, drawn for RedisLeaderboardController): our board
	(ReplicatedStorage.Assets.Primitives.Leaderboard, dressed by LeaderboardLook as "... NEAR YOU / YOUR RANK"),
	the rows above and below the player, theirs lit gold and scrolled to the middle. When they aren't among the rows
	(outside the top 100k, or not on the board yet) the dots follow the rows, then their own.

	  RedisBoard.new(model) -> board?
	  board:Render(data)   a board's rows from RedisLeaderboardService ({ rows = { id, name?, score }, first, rank,
	                       score, full }), nil for none
	  board:Destroy()
]=]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LeaderboardLook = shared("LeaderboardLook")

local LocalPlayer = Players.LocalPlayer
local primitives = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Primitives"):WaitForChild("Leaderboard")
local SurfaceGuiTemplate = primitives:WaitForChild("SurfaceGui")
local EntryTemplate = primitives:WaitForChild("Entry")
local GapTemplate = primitives:WaitForChild("Gap")

-- The player's rank below a full board's top 100k, and when they aren't on it
local OUTSIDE_RANK = "100k+"
local UNRANKED = "-"

-- [userId] = their name, for rows the server had none for; false while asked
local names = {}
local nameWaiters = {}
local function lookUpName(id: number, callback: (string) -> ())
	local known = names[id]
	if type(known) == "string" then
		callback(known)
		return
	end
	nameWaiters[id] = nameWaiters[id] or {}
	table.insert(nameWaiters[id], callback)
	if known == false then
		return
	end
	names[id] = false
	task.spawn(function()
		local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, id)
		local found = if ok and name then name else ("#" .. id)
		names[id] = found
		local waiting = nameWaiters[id]
		nameWaiters[id] = nil
		for _, waiter in waiting or {} do
			waiter(found)
		end
	end)
end

local function makeRow(id: number, name: string?, rank: number | string, score: number?): GuiObject
	local row = EntryTemplate:Clone()
	LeaderboardLook.face(row, id)
	LeaderboardLook.fill(row, rank, score, id == LocalPlayer.UserId)
	if name then
		LeaderboardLook.name(row, name)
	else
		LeaderboardLook.name(row, "...")
		lookUpName(id, function(found)
			if row.Parent then
				LeaderboardLook.name(row, found)
			end
		end)
	end
	return row
end

local RedisBoard = {}
RedisBoard.__index = RedisBoard

function RedisBoard.new(model: Model)
	local part = model.PrimaryPart
	if not part then
		warn(("[RedisBoard] %s has no PrimaryPart to draw on"):format(model:GetFullName()))
		return nil
	end
	local gui = SurfaceGuiTemplate:Clone()
	gui.Adornee = part
	LeaderboardLook.dress(gui, model, true)
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	return setmetatable({ model = model, _gui = gui, _list = gui:WaitForChild("Frame"), _rows = {} }, RedisBoard)
end

function RedisBoard:Render(data)
	for _, row in self._rows do
		row:Destroy()
	end
	table.clear(self._rows)
	local empty = self._gui:FindFirstChild("Empty")
	if empty then
		empty.Visible = not (data and (#data.rows > 0 or data.rank == 0))
	end
	if not data then
		return
	end

	local list = self._list
	local layout = list:FindFirstChildOfClass("UIListLayout")
	local gap = if layout then layout.Padding.Offset else 0
	local order, bottom, selfTop = 0, 0, nil
	local function add(row: GuiObject, isSelf: boolean?)
		order += 1
		row.LayoutOrder = order
		row.Parent = list
		table.insert(self._rows, row)
		if isSelf then
			selfTop = bottom
		end
		bottom += row.Size.Y.Offset + gap
	end

	for index, row in data.rows do
		add(makeRow(row.id, row.name, data.first + index - 1, row.score), row.id == LocalPlayer.UserId)
	end
	-- Not among them: the dots, then their own row
	if data.rank == 0 then
		add(GapTemplate:Clone())
		local rank = if data.score and data.full then OUTSIDE_RANK else UNRANKED
		add(makeRow(LocalPlayer.UserId, LocalPlayer.Name, rank, data.score), true)
	end

	list.CanvasSize = UDim2.fromOffset(0, math.max(0, bottom - gap))
	if selfTop then
		local height = EntryTemplate.Size.Y.Offset
		list.CanvasPosition = Vector2.new(0, math.max(0, selfTop - (list.AbsoluteWindowSize.Y - height) / 2))
	end
end

function RedisBoard:Destroy()
	self._gui:Destroy()
end

return RedisBoard
