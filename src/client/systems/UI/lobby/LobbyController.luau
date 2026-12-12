--!nonstrict
-- LobbyController — client-side lobby state cache, zone detection, and UI signalling.
--
-- Zone detection runs every Heartbeat using a local AABB check against each
-- LOBBY_ROOM model's space (roomZone: its glowing square, as high as a party's walls -- the box itself ends
-- under the top of a jump, which took the player out of the room and let it go: the user, 12-09) — no extra dependencies required.
--
-- The room menu is the new UI's Create Lobby screen (ReplicatedStorage.UI.Screens.CreateLobby): it opens while
-- the player stands in an empty room, and CREATE confirms the room with the players and difficulty picked.
-- CANCEL (or its X) keeps it closed until the player steps off the room and back on.
--
-- Once the player is in a room's party (their id in its Party, while it counts down or launches), the party panel
-- (ReplicatedStorage.UI.Screens.Party) shows on the right: the party's seats, its size and difficulty, the
-- countdown, START for its owner (the run starts now: StartRoom), INVITE while it has open seats (Roblox's invite
-- prompt) and LEAVE (off the room; its owner also lets the room go), until it launches. A solo room counts down as
-- briefly as a full one, so LEAVE can still let it go (START to go at once). It comes back when another popup over
-- the HUD closes, and goes when the party does.
--
-- While the player is in a room's party they are walled in on its square (the user, 12-06): walking off it no longer
-- leaves the party, LEAVE does (it takes the walls down and puts the player out). The walls are this client's own,
-- so only the party's players bump into them -- anyone else still walks in to join: invisible, untouchable to rays
-- and the camera, on the edges of the square's glow (its ZoneVFX: the map's WALLS stood two studs out past it, so a
-- player could stand off the square still in the party -- the user, 12-06), all four sides, and too tall to jump. They go up only round a player standing in the square, and come down
-- when the party goes (launched, let go, or left).
--
-- With no server running the rooms (a Studio test of the file: the server stops at DataStore, so no room has a
-- LobbyRoomId), CREATE starts the party on this client by itself (_startOffline): the room's model gets the
-- attributes the server would publish (Countdown, the player alone in it as owner, the size and difficulty picked),
-- so the sign and the party panel show as they will live. Stepping off the room, or LEAVE, empties it again.
--
-- The single onPromptUpdate signal drives all lobby UI:
--   action = "Create"  → player is in an empty room, show "Create Room"
--   action = "Join"    → room has an owner and has space, show "Join Room"
--   action = "Full"    → room is at capacity
--   action = nil       → player is not in any room zone, hide UI

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local SocialService = game:GetService("SocialService")

local Network = shared("Network")
local Signal = shared("Signal")
local Trove = shared("Trove")
local Net = shared("Net")
local notifyError = shared("notifyError")
local roomZone = shared("roomZone")

local RoomEvents = Network.Room

local SCREEN = "CreateLobby"
local PARTY_SCREEN = "Party"
-- How often the party panel is checked against the rooms, in seconds
local PARTY_EVERY = 0.25
-- A party started with no server running: how long its countdown runs, in seconds (a solo one's as briefly as
-- the server runs it)
local OFFLINE_COUNTDOWN = 30
local OFFLINE_SOLO_COUNTDOWN = 5
-- The difficulties by the server's numbers, as the panel names them
local DIFFICULTY_NAMES = { "Easy", "Medium", "Hard" }
-- The difficulty names on the screen's cards, as the server numbers them.
local DIFFICULTY = { Easy = 1, Medium = 2, Hard = 3 }
-- The walls round a party's square: how thick, how tall from the square's foot (as high as the room reaches:
-- roomZone), and how far in from its edge when the square has no WALLS of its own
local CAGE_THICKNESS = 1
local CAGE_HEIGHT = roomZone.HEIGHT
local CAGE_INSET = 1

export type RoomData = {
	RoomId: string,
	state: string,
	ownerUserId: number?,
	currentPlayers: number,
	maxPlayers: number,
}

export type PromptAction = "Create" | "Join" | "Full"

-- ─────────────────────────────────────────────────────────────────
local LobbyController = {}

-- Fires (roomId: string, data: RoomData) on any server state update.
LobbyController.onRoomChanged = Signal.new()

-- Fires (action: PromptAction?, roomId: string?, data: RoomData?) whenever
-- the player's zone or the active room's state changes.
-- Subscribe here to drive your lobby UI.
LobbyController.onPromptUpdate = Signal.new()

LobbyController._rooms = {} :: { [string]: RoomData }
LobbyController._activeRoomId = nil :: string?

-- ── internal ──────────────────────────────────────────────────────

local function deriveAction(data: RoomData): PromptAction?
	if data.state == "Empty" then
		return "Create"
	elseif data.state == "Launched" then
		return nil
	elseif data.currentPlayers < data.maxPlayers then
		return "Join"
	else
		return "Full"
	end
end

-- What a room is doing when the server hasn't said yet (it hasn't sent an update, or isn't running, as in a
-- Studio test of a file): what the room publishes on its model (LobbyRoom:publish), an empty room if nothing.
local function publishedData(model: Model?, roomId: string): RoomData
	local party = 0
	for _, id in string.split(if model then model:GetAttribute("Party") or "" else "", ",") do
		if tonumber(id) then
			party += 1
		end
	end
	return {
		RoomId = roomId,
		state = if model then model:GetAttribute("State") or "Empty" else "Empty",
		ownerUserId = if model then tonumber(model:GetAttribute("Owner")) else nil,
		currentPlayers = party,
		maxPlayers = if model then tonumber(model:GetAttribute("MaxPlayers")) or 1 else 1,
	}
end

function LobbyController:_emitPrompt()
	local roomId = self._activeRoomId
	if not roomId then
		self.onPromptUpdate:Fire(nil, nil, nil)
		return
	end
	local data = self._rooms[roomId] or publishedData(self._activeModel, roomId)
	self.onPromptUpdate:Fire(deriveAction(data), roomId, data)
end

-- Closes the room menu (when the player steps off, or the room is taken).
function LobbyController:CloseUI()
	if self._manager and self._manager:IsOpen(SCREEN) then
		self._closing = true
		self._manager:Close()
		self._closing = false
	end
end

-- Opens the room menu, unless the player closed it on this room.
function LobbyController:OpenUI(roomId)
	if self._manager and roomId ~= self._dismissed and not self._manager:IsOpen(SCREEN) then
		self._manager:Show(SCREEN)
	end
end

-- ── lifecycle ─────────────────────────────────────────────────────

function LobbyController:onStart()
	local localPlayer = Players.LocalPlayer
	local UI = game:GetService("ReplicatedStorage"):WaitForChild("UI")
	self._manager = require(UI:WaitForChild("App")).await()
	local CreateLobby = require(UI.Screens:WaitForChild(SCREEN))

	-- CREATE: the room, with the party size and difficulty picked (one player and Easy unless changed)
	CreateLobby.onCreated(function(players, difficulty)
		if self._activeRoomId then
			LobbyController:ConfirmRoom(self._activeRoomId, players, DIFFICULTY[difficulty] or 1)
			local model = self._activeModel
			if model and model:GetAttribute("LobbyRoomId") == nil then
				self:_startOffline(model, players, difficulty)
			end
		end
	end)
	-- Closed by the player (CANCEL, its X): it stays closed until they step off this room.
	self._manager:Watch(SCREEN, function(open)
		if not open and not self._closing then
			self._dismissed = self._activeRoomId
		end
	end)

	-- Only the prospective owner needs the count-selector/confirm menu —
	-- joining an existing room is automatic via zone presence server-side.
	self.onPromptUpdate:Connect(function(action, roomId)
		if action == "Create" and roomId then
			self:OpenUI(roomId)
		else
			self:CloseUI()
		end
	end)

	-- Receive authoritative room state from server
	RoomEvents.RoomUpdate:On(function(data: RoomData)
		if not data or not data.RoomId then
			return
		end
		self._rooms[data.RoomId] = data
		self.onRoomChanged:Fire(data.RoomId, data)
		-- Re-evaluate the prompt if this is the room the player is standing in
		if data.RoomId == self._activeRoomId then
			self:_emitPrompt()
		end
	end)

	-- A teleport to the game that failed for good (PartyService gave up on
	-- it): said on screen, rather than the player just being left standing
	Net.Client("Party"):Event("error"):On(function(info)
		warn("[Lobby] teleport failed:", if type(info) == "table" then info.detail else info)
		notifyError("Couldn't get you into the game! Step onto a room to try again.")
	end)

	-- The party panel
	local Party = require(UI.Screens:WaitForChild(PARTY_SCREEN))
	Party.onInvite(function()
		local ok, can = pcall(SocialService.CanSendGameInviteAsync, SocialService, localPlayer)
		if ok and can then
			pcall(SocialService.PromptGameInvite, SocialService, localPlayer)
		end
	end)
	Party.onLeave(function()
		self:_leaveParty()
	end)
	Party.onStart(function()
		self:_startNow()
	end)
	local sinceParty = 0
	RunService.Heartbeat:Connect(function(dt)
		sinceParty += dt
		if sinceParty >= PARTY_EVERY then
			sinceParty = 0
			self:_refreshParty(Party)
		end
	end)

	-- AABB zone detection: fires whenever the active room changes
	RunService.Heartbeat:Connect(function()
		local character = localPlayer.Character
		if not character then
			return
		end
		local hrp = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not hrp then
			return
		end

		local detected: string? = nil
		local detectedModel: Model? = nil

		for _, model in CollectionService:GetTagged("LOBBY_ROOM") do
			if not model:IsA("Model") then
				continue
			end
			local primary = (model :: Model).PrimaryPart
			if not primary then
				continue
			end

			-- (in the room's space, not only its box: the air over the square too, so a jump stays in the room)
			if roomZone.contains(primary, hrp.Position) then
				-- The server names each room (LobbyRoomId); until it has, the room is still told apart from the others
				detected = model:GetAttribute("LobbyRoomId") or self:_localId(model)
				detectedModel = model
				break
			end
		end

		if detected ~= self._activeRoomId then
			-- Off a party started with no server: the room empties again
			if self._offline and self._offline ~= detectedModel then
				self:_endOffline()
			end
			self._activeRoomId = detected
			self._activeModel = detectedModel
			if detected == nil then
				self._dismissed = nil
			end
			self:_emitPrompt()
		end
	end)

end

-- CREATE with no server running: the party started on this client, the room's model published as the server would
function LobbyController:_startOffline(model: Model, players: number, difficulty: string)
	local me = Players.LocalPlayer.UserId
	self._offline = model
	model:SetAttribute("Owner", me)
	model:SetAttribute("Party", tostring(me))
	model:SetAttribute("MaxPlayers", players)
	model:SetAttribute("Difficulty", difficulty)
	local seconds = if players == 1 then OFFLINE_SOLO_COUNTDOWN else OFFLINE_COUNTDOWN
	model:SetAttribute("CountdownLength", seconds)
	model:SetAttribute("CountdownEnds", workspace:GetServerTimeNow() + seconds)
	model:SetAttribute("State", "Countdown")
	self:_emitPrompt()
end

-- That party over: the room empty again
function LobbyController:_endOffline()
	local model = self._offline
	self._offline = nil
	if not model then
		return
	end
	model:SetAttribute("State", "Empty")
	model:SetAttribute("Party", "")
	model:SetAttribute("Owner", nil)
	model:SetAttribute("CountdownEnds", nil)
	model:SetAttribute("Difficulty", nil)
end

-- The room whose party the player is in (counting down or launched), and its party
function LobbyController:_myParty()
	local me = Players.LocalPlayer.UserId
	for _, model in CollectionService:GetTagged("LOBBY_ROOM") do
		local state = model:GetAttribute("State")
		if state == "Countdown" or state == "Launched" then
			local seats = {}
			local mine = false
			for _, id in string.split(model:GetAttribute("Party") or "", ",") do
				local userId = tonumber(id)
				if userId then
					table.insert(seats, userId)
					mine = mine or userId == me
				end
			end
			if mine then
				local difficulty = model:GetAttribute("Difficulty")
				return model, {
					seats = seats,
					owner = tonumber(model:GetAttribute("Owner")),
					max = tonumber(model:GetAttribute("MaxPlayers")) or #seats,
					difficulty = if type(difficulty) == "number" then DIFFICULTY_NAMES[difficulty] else difficulty,
					ends = model:GetAttribute("CountdownEnds"),
					launched = state == "Launched",
				}
			end
		end
	end
	return nil, nil
end

-- The party panel up to date: shown when the party changes, and again once nothing else is open over the HUD
function LobbyController:_refreshParty(Party)
	-- A party started with no server: once its countdown runs out it launches, and a moment later the room empties
	local offline = self._offline
	if offline and offline:GetAttribute("State") == "Countdown" then
		local ends = offline:GetAttribute("CountdownEnds")
		if ends and workspace:GetServerTimeNow() >= ends then
			offline:SetAttribute("State", "Launched")
			task.delay(4, function()
				if self._offline == offline then
					self:_endOffline()
				end
			end)
		end
	end
	local model, party = self:_myParty()
	self._partyModel = model
	-- Out of the party the player left: walled in again only once they're in another one
	if self._leftModel and self._leftModel ~= model then
		self._leftModel = nil
	end
	self:_updateCage(if party and model ~= self._leftModel then model else nil)
	if not party then
		if self._partyKey then
			self._partyKey = nil
			Party.hide()
		end
		return
	end
	local key = table.concat(party.seats, ",") .. "|" .. tostring(party.owner) .. "|" .. tostring(party.max) .. "|"
		.. tostring(party.difficulty) .. "|" .. tostring(party.ends) .. "|" .. tostring(party.launched)
	local manager = self._manager
	local free = manager.Popup == nil and manager.Current == "HUD"
	if key ~= self._partyKey or (free and not manager:IsOpen(PARTY_SCREEN)) then
		self._partyKey = key
		Party.show(party)
	end
end

-- START (the room's owner): the run starts now
function LobbyController:_startNow()
	local model = self._partyModel
	if not model then
		return
	end
	local roomId = model:GetAttribute("LobbyRoomId")
	if roomId and RoomEvents.StartRoom then
		RoomEvents.StartRoom:Fire({ RoomId = roomId })
	elseif model == self._offline then
		model:SetAttribute("CountdownEnds", workspace:GetServerTimeNow())
	end
end

-- What the walls go round, the first a square has: the glowing square players see (ZoneVFX), else the map's inner
-- or outer walls
local CAGE_OUTLINES = { "ZoneVFX", "internalWALLS", "WALLS" }

-- The square's walls as a rectangle in its zone's space (x and z, from and to): round the first of its
-- CAGE_OUTLINES it has, all four sides, else just inside the zone
local function cageRect(zone: BasePart, model: Model)
	local minX, maxX, minZ, maxZ
	local outline
	for _, name in CAGE_OUTLINES do
		outline = model:FindFirstChild(name)
		if outline and outline:FindFirstChildWhichIsA("BasePart", true) then
			break
		end
		outline = nil
	end
	for _, part in (if outline then outline:GetDescendants() else {}) do
		if part:IsA("BasePart") then
			local rel = zone.CFrame:ToObjectSpace(part.CFrame)
			-- the part's box seen from the zone, whatever way it is turned
			local r, s = rel.Position, part.Size / 2
			local ex = math.abs(rel.XVector.X) * s.X + math.abs(rel.YVector.X) * s.Y + math.abs(rel.ZVector.X) * s.Z
			local ez = math.abs(rel.XVector.Z) * s.X + math.abs(rel.YVector.Z) * s.Y + math.abs(rel.ZVector.Z) * s.Z
			minX, maxX = math.min(minX or math.huge, r.X - ex), math.max(maxX or -math.huge, r.X + ex)
			minZ, maxZ = math.min(minZ or math.huge, r.Z - ez), math.max(maxZ or -math.huge, r.Z + ez)
		end
	end
	local half = zone.Size / 2
	if not minX then
		return -half.X + CAGE_INSET, half.X - CAGE_INSET, -half.Z + CAGE_INSET, half.Z - CAGE_INSET
	end
	-- (never out past the zone: a player held in it stays in the room)
	return math.max(minX, -half.X), math.min(maxX, half.X), math.max(minZ, -half.Z), math.min(maxZ, half.Z)
end

-- Whether `position` is in the room's zone (the same space the zone detection uses)
local function inZone(model: Model, position: Vector3): boolean
	local zone = model.PrimaryPart
	return zone ~= nil and roomZone.contains(zone, position)
end

-- Walls round `model`'s square on this client (nil: none). Put up only round a player standing in it, so no one
-- is ever walled out of where they are.
function LobbyController:_updateCage(model: Model?)
	local cage = self._cage
	if cage and cage.Model == model and cage.Folder.Parent then
		return
	end
	if cage then
		self._cage = nil
		cage.Folder:Destroy()
	end
	local zone = model and model.PrimaryPart
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (zone and root and inZone(model, root.Position)) then
		return
	end
	local minX, maxX, minZ, maxZ = cageRect(zone, model)
	local foot = -zone.Size.Y / 2
	local midY = foot + CAGE_HEIGHT / 2
	local t = CAGE_THICKNESS
	local folder = Instance.new("Folder")
	folder.Name = "LobbyCage"
	-- each wall just outside the rectangle, its inside face on the edge; the ends overlap at the corners
	local sides = {
		{ CFrame.new(minX - t / 2, midY, (minZ + maxZ) / 2), Vector3.new(t, CAGE_HEIGHT, maxZ - minZ + 2 * t) },
		{ CFrame.new(maxX + t / 2, midY, (minZ + maxZ) / 2), Vector3.new(t, CAGE_HEIGHT, maxZ - minZ + 2 * t) },
		{ CFrame.new((minX + maxX) / 2, midY, minZ - t / 2), Vector3.new(maxX - minX + 2 * t, CAGE_HEIGHT, t) },
		{ CFrame.new((minX + maxX) / 2, midY, maxZ + t / 2), Vector3.new(maxX - minX + 2 * t, CAGE_HEIGHT, t) },
	}
	for i, side in sides do
		local wall = Instance.new("Part")
		wall.Name = "Wall" .. i
		wall.Anchored = true
		wall.CanCollide = true
		wall.CanQuery = false
		wall.CanTouch = false
		wall.CastShadow = false
		wall.Transparency = 1
		wall.Size = side[2]
		wall.CFrame = zone.CFrame * side[1]
		wall.Parent = folder
	end
	folder.Parent = workspace
	self._cage = { Model = model, Folder = folder }
end

-- LEAVE: the walls down, off the room, a few studs out towards the plaza; its owner also lets the room go
function LobbyController:_leaveParty()
	local model = self._partyModel
	local character = Players.LocalPlayer.Character
	if not model then
		return
	end
	-- (not walled in again while the server still has them in this party)
	self._leftModel = model
	self:_updateCage(nil)
	local roomId = model:GetAttribute("LobbyRoomId")
	if roomId and tonumber(model:GetAttribute("Owner")) == Players.LocalPlayer.UserId then
		self:LeaveRoom(roomId)
	end
	if model == self._offline then
		self:_endOffline()
	end
	local zone = model.PrimaryPart
	if character and zone then
		local out = zone.Position - Vector3.new(zone.Size.X / 2 + 5, 0, 0)
		character:PivotTo(CFrame.lookAt(Vector3.new(out.X, character:GetPivot().Y, out.Z), Vector3.new(out.X - 1, character:GetPivot().Y, out.Z)))
	end
end

-- A name for a room the server hasn't named (yet): the same one each time for the same room
LobbyController._localIds = setmetatable({}, { __mode = "k" }) :: { [Instance]: string }
function LobbyController:_localId(model: Instance): string
	local id = self._localIds[model]
	if not id then
		self._count = (self._count or 0) + 1
		id = "local" .. self._count
		self._localIds[model] = id
	end
	return id
end

-- ── public API ────────────────────────────────────────────────────

-- Returns the latest cached state for a room, or nil if not yet received.
function LobbyController:GetRoom(roomId: string): RoomData?
	return self._rooms[roomId]
end

-- Ask the server to claim an empty room. Server validates zone presence.
function LobbyController:ClaimRoom(roomId: string)
	RoomEvents.CreateRoom:Fire({ RoomId = roomId })
end

-- Ask the server to release a room you own.
function LobbyController:LeaveRoom(roomId: string)
	RoomEvents.LeaveRoom:Fire({ RoomId = roomId })
end

-- Owner manually confirms launch (starts the open-slot countdown), with the
-- party size and the difficulty (1 Easy, 2 Medium, 3 Hard) picked in the menu
function LobbyController:ConfirmRoom(roomId: string, maxPlayers: number, difficulty: number?)
	RoomEvents.ConfirmRoom:Fire({ RoomId = roomId, maxPlayers = maxPlayers, difficulty = difficulty })
end

return LobbyController
