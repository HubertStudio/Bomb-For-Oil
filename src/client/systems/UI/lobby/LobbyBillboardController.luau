--!nonstrict

--[=[
	Every lobby room's billboard on this client (RoomBillboard): made as a room
	appears -- in the place or streamed in -- and gone with it, and all of them
	moved along together each frame.
]=]

local RunService = game:GetService("RunService")

local Observers = shared("Observers")
local RoomBillboard = shared("RoomBillboard")

-- The rooms' tag (LobbyRoom)
local TAG = "LOBBY_ROOM"

local LobbyBillboardController = {
	-- [board] = true
	_boards = {},
}

function LobbyBillboardController:onInit() end

function LobbyBillboardController:onStart()
	Observers.observeTag(TAG, function(model: Instance)
		if not model:IsA("Model") then
			return nil
		end
		local board = RoomBillboard.new(model)
		self._boards[board] = true
		return function()
			self._boards[board] = nil
			board:Destroy()
		end
	end, { workspace })

	RunService.RenderStepped:Connect(function(dt: number)
		local now = os.clock()
		local serverNow = workspace:GetServerTimeNow()
		for board in self._boards do
			board:Update(dt, now, serverNow)
		end
	end)
end

return LobbyBillboardController
