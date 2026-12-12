--!nonstrict
-- LobbyRoom — pure zone component.
-- Owns the QuickZone/Observer setup and exposes onEnter/onExit signals.
-- No network, no game logic — LobbyService is the authority.
--
-- Its billboard is drawn by every client for itself (RoomBillboard), from
-- what LobbyService has it publish as attributes on the room's model.

local QuickZone = shared("QuickZone")
local Component = shared("Component")
local Attribute = shared("Attribute")
local Trove = shared("Trove")
local Signal = shared("Signal")
local roomZone = shared("roomZone")
local HttpService = game:GetService("HttpService")

local Zone, Group, Observer = QuickZone.Zone, QuickZone.Group, QuickZone.Observer
local allPlayers = Group.players()

local LobbyRoom = Component.new({
	Tag = "LOBBY_ROOM",
	Ancestors = { workspace },
})

function LobbyRoom:Start()
	self._trove = Trove.new()

	local model: Model = self.Instance :: Model

	if not model:IsA("Model") then
		warn("[LobbyRoom] Instance is not a Model.")
		return
	end

	local primaryPart = model.PrimaryPart
	if not primaryPart then
		warn("[LobbyRoom] Model does not have a PrimaryPart set.")
		return
	end

	-- Signals that LobbyService subscribes to (cleaned up by _trove on Stop)
	self.onEnter = self._trove:Add(Signal.new())
	self.onExit = self._trove:Add(Signal.new())

	-- Replicated attributes for client UI
	self.attrOwner = Attribute.new(model, "Owner", 0)
	self.attrMaxPlayers = Attribute.new(model, "MaxPlayers", 1) -- default: solo launch
	self.attrCurrentPlayers = Attribute.new(model, "CurrentPlayers", 0)

	-- Unique stable ID so server and client always agree on which room is which,
	-- even when multiple models share the same Name/parent path.
	if not model:GetAttribute("LobbyRoomId") then
		model:SetAttribute("LobbyRoomId", HttpService:GenerateGUID(false))
	end
	self.roomId = model:GetAttribute("LobbyRoomId") :: string

	-- Who is physically inside this room's zone right now
	self.playerList = {}

	-- The room's space rather than its box (roomZone): its glowing square, up to the top of the walls a party is
	-- held in, so that a jump never takes anyone out of the room -- out of the box's top it let the room go under
	-- its owner (the user, 12-09). Kept on the box should it ever be moved or resized, as the zone made straight
	-- from the part was (autoSync).
	local cframe, size = roomZone.box(primaryPart)
	local zone = self._trove:Add(Zone.new({
		cframe = cframe,
		size = size,
		isDynamic = true,
	}))
	local function follow()
		local newCFrame, newSize = roomZone.box(primaryPart)
		zone:setCFrame(newCFrame)
		zone:setSize(newSize)
	end
	self._trove:Add(primaryPart:GetPropertyChangedSignal("CFrame"):Connect(follow))
	self._trove:Add(primaryPart:GetPropertyChangedSignal("Size"):Connect(follow))

	local observer = self._trove:Add(Observer.new({
		updateRate = 35,
		precision = 1.0,
		priority = 5,
	}))

	observer:attach(zone)
	observer:subscribe(allPlayers)

	observer:onEnter(function(entity)
		table.insert(self.playerList, entity)
		self.onEnter:Fire(entity)
	end)

	observer:onExit(function(entity)
		local idx = table.find(self.playerList, entity)
		if idx then
			table.remove(self.playerList, idx)
		end
		self.onExit:Fire(entity)
	end)

end

--[=[
	What the room's billboard shows, published for every client to draw it
	(RoomBillboard): attributes on the room's model, beside its Owner and
	MaxPlayers.

	  State            the room's RoomState
	  Party            the user ids of who would go if it launched -- the owner
	                   first -- comma-separated ("" for nobody)
	  Difficulty       "Easy", "Medium" or "Hard"; none until it is set up
	  CountdownEnds    the server time (workspace:GetServerTimeNow()) its
	                   countdown reaches 0, so each client counts it down
	                   smoothly itself; none while it isn't counting down
	  CountdownLength  that countdown's whole length, in seconds
]=]
function LobbyRoom:publish(state: string, party: { Player }, difficulty: string?, countdownEnds: number?, countdownLength: number?)
	local model = self.Instance
	local ids = {}
	for _, player in party do
		table.insert(ids, tostring(player.UserId))
	end
	model:SetAttribute("State", state)
	model:SetAttribute("Party", table.concat(ids, ","))
	model:SetAttribute("Difficulty", difficulty)
	model:SetAttribute("CountdownEnds", countdownEnds)
	model:SetAttribute("CountdownLength", countdownLength)
end

function LobbyRoom:Stop()
	if self._trove then
		self._trove:Destroy()
	end
end

-- Returns true if `player` is currently inside this room's zone.
function LobbyRoom:IsPlayerInside(player: Player): boolean
	return table.find(self.playerList, player) ~= nil
end

return LobbyRoom
