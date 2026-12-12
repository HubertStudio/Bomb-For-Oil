--!nonstrict

--[=[
	A lobby room's sign, drawn on this client for itself from what the server publishes on the room's model
	(LobbyRoom:publish). The sign is our static template ReplicatedStorage.UI.Templates.RoomBoard (made by
	integration/to_replace/make-room-board.luau): just words floating over the pad, a headline and a line under it
	(the user asked for "something more simple, maybe just some text"). It changes with the room:

	  STEP IN / TO CREATE A ROOM          nobody has the room
	  12 / DUO 1/2 · EASY · STEP IN       a party gathering: the seconds to the run, popping as they change and red
	                                      in the last ones (the sign shakes then), the party's size and difficulty,
	                                      and STEP IN while it has room
	  12 / SQUAD 1/4 · EASY               while the player is in it: no STEP IN, and the line drawn bigger
	                                      (MINE_SUB_SCALE) to fill the sign's width
	  GOOD LUCK!                          launched

	  local board = RoomBillboard.new(model)
	  board:Update(dt, now, serverNow)   -- every frame
	  board:Destroy()
]=]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Spr = shared("Spr")

local UI = ReplicatedStorage:WaitForChild("UI")
local PixelScale = require(UI:WaitForChild("PixelScale"))
local Draw = require(UI:WaitForChild("Draw"))
local TEMPLATE = UI:WaitForChild("Templates"):WaitForChild("RoomBoard")

local C = Draw.Colors

local SIZE_NAMES = { "SOLO", "DUO", "TRIO", "SQUAD" }
local DIFFICULTY_COLOURS = { Easy = "#7ee26a", Medium = "#ffaa28", Hard = "#ff5a4a" }

-- The sign's width, in studs: BOARD_SPAN of the room's zone across, kept between BOARD_MIN and BOARD_MAX, its
-- height following the template's shape; and how far over the top of the zone it floats
local BOARD_SPAN = 0.8
local BOARD_MIN = 8
local BOARD_MAX = 16
local LIFT = 1.2
-- Its float: this far up and down, at this many radians a second
local BOB_HEIGHT = 0.12
local BOB_SPEED = 1.5
-- How hard it shakes, in degrees, in the last seconds; the number turns red in the last FINAL_AT seconds
local SHAKE = 1.3
local FINAL_AT = 3
-- How quickly the headline's colour follows: the share of the way it closes a second
local COLOR_EASE = 8
-- How much bigger the second line is drawn on the player's own room's sign (the party's size and difficulty)
local MINE_SUB_SCALE = 1.25

-- The room's attributes the sign is drawn from (LobbyRoom:publish, and its Owner and MaxPlayers)
local WATCHED = { "State", "Party", "Difficulty", "CountdownEnds", "CountdownLength", "MaxPlayers", "Owner" }

local RoomBillboard = {}
RoomBillboard.__index = RoomBillboard

function RoomBillboard.new(model: Model)
	local self = setmetatable({}, RoomBillboard)
	self._model = model
	self._random = Random.new()
	self._phase = self._random:NextNumber(0, math.pi * 2)
	self._color = C.Title
	self._target = C.Title
	self._dirty = true
	self._connections = {}

	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui") or Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = TEMPLATE:Clone()
	gui.Name = "LobbyRoomBoard"
	gui.Parent = playerGui
	self._gui = gui
	PixelScale.watch(gui)

	local root = gui.Root
	self._root = root
	self._rootScale = root:FindFirstChildOfClass("UIScale")
	self._headline = root.Headline
	self._headlineScale = root.Headline:FindFirstChildOfClass("UIScale")
	self._sub = root.Sub
	self._subScale = root.Sub:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	self._subScale.Parent = root.Sub

	for _, name in WATCHED do
		table.insert(self._connections, model:GetAttributeChangedSignal(name):Connect(function()
			self._dirty = true
		end))
	end
	return self
end

-- Redraws what changed with the room's attributes
function RoomBillboard:_refresh()
	local model = self._model
	local state = model:GetAttribute("State") or "Empty"
	local max = math.clamp(tonumber(model:GetAttribute("MaxPlayers")) or 1, 1, #SIZE_NAMES)
	local difficulty = model:GetAttribute("Difficulty")
	local party = {}
	local mine = false
	for _, id in string.split(model:GetAttribute("Party") or "", ",") do
		local userId = tonumber(id)
		if userId then
			table.insert(party, userId)
			mine = mine or userId == Players.LocalPlayer.UserId
		end
	end
	self._ends = model:GetAttribute("CountdownEnds")

	-- A new state: the sign pops, and the number is shown afresh
	if state ~= self._state then
		self._state = state
		self._rootScale.Scale = 0.9
		Spr.target(self._rootScale, 0.5, 4, { Scale = 1 })
		Spr.stop(self._headlineScale)
		self._headlineScale.Scale = 1
		self._seconds = nil
	end

	if state ~= "Countdown" then
		self._subScale.Scale = 1
	end
	if state == "Empty" then
		self._headline.Text = "STEP IN"
		self._sub.Text = "TO CREATE A ROOM"
		self._target = C.Title
	elseif state == "Countdown" then
		-- (the number itself is put up each second, in Update)
		local line = ("%s %d/%d"):format(SIZE_NAMES[max], #party, max)
		if difficulty then
			line ..= (' · <font color="%s">%s</font>'):format(DIFFICULTY_COLOURS[difficulty] or "#ffffff", string.upper(difficulty))
		end
		if mine then
			-- (the player's own party: just its size and difficulty, bigger, below)
		elseif #party < max then
			line ..= " · STEP IN"
		end
		self._sub.Text = line
		self._subScale.Scale = if mine then MINE_SUB_SCALE else 1
	elseif state == "Launched" then
		self._headline.Text = "GOOD LUCK!"
		self._sub.Text = ""
		self._target = C.Title
	else
		self._headline.Text = "..."
		self._sub.Text = ""
		self._target = C.Title
	end
end

--[=[
	A frame of it: the sign hung on the room once its zone is there (it can stream in after the room), redrawn if
	the room changed, the countdown run down, and everything that moves moved -- `now` being os.clock() and
	`serverNow` the server's time (workspace:GetServerTimeNow()).
]=]
function RoomBillboard:Update(dt: number, now: number, serverNow: number)
	local gui = self._gui
	if not gui.Adornee then
		local zone = self._model.PrimaryPart
		if not zone then
			return
		end
		local design = self._root:GetAttribute("DesignSize") :: Vector2
		local width = math.clamp(math.max(zone.Size.X, zone.Size.Z) * BOARD_SPAN, BOARD_MIN, BOARD_MAX)
		local height = width * design.Y / design.X
		gui.Size = UDim2.fromScale(width, height)
		gui.Adornee = zone
		self._offset = Vector3.new(0, zone.Size.Y / 2 + LIFT + height / 2, 0)
	end

	if self._dirty then
		self._dirty = false
		self:_refresh()
	end

	-- The countdown: the number when it changes, popping (harder in the last seconds)
	local final = false
	if self._state == "Countdown" and self._ends then
		local seconds = math.max(1, math.ceil(self._ends - serverNow))
		if seconds ~= self._seconds then
			self._seconds = seconds
			self._headline.Text = tostring(seconds)
			self._headlineScale.Scale = if seconds <= FINAL_AT then 1.45 else 1.22
			Spr.target(self._headlineScale, 0.45, 5, { Scale = 1 })
			self._target = if seconds <= FINAL_AT then C.Red else C.Title
		end
		final = seconds <= FINAL_AT
	end

	-- The headline's colour following where the room is at
	self._color = self._color:Lerp(self._target, 1 - math.exp(-dt * COLOR_EASE))
	self._headline.TextColor3 = self._color

	-- Floating, and shaking as time runs out
	self._root.Rotation = if final then (self._random:NextNumber() * 2 - 1) * SHAKE else 0
	gui.StudsOffsetWorldSpace = self._offset + Vector3.new(0, math.sin(now * BOB_SPEED + self._phase) * BOB_HEIGHT, 0)
	if self._state == "Launched" then
		self._headlineScale.Scale = 1 + 0.05 * math.sin(now * 9)
	end
end

function RoomBillboard:Destroy()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	Spr.stop(self._rootScale)
	Spr.stop(self._headlineScale)
	self._gui:Destroy()
end

return RoomBillboard
