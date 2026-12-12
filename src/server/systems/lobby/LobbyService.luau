--!nonstrict
-- LobbyService — sole authority over room state.
-- Handles all network events, drives the room state machine, and integrates
-- with PartyService to form parties before launching players.

local Network = shared("Network")
local PartyService = shared("PartyService")
local RoomState = shared("RoomState")
local roomZone = shared("roomZone")
local toPlayer = shared("toPlayer")

local RoomEvents = Network.Room

local COUNTDOWN_FULL = 5 -- seconds when party is at max capacity (an open countdown is cut to this the moment the room fills)
local COUNTDOWN_OPEN = 30 -- seconds when owner confirms with empty slots
-- DEVELOPMENT PLACE ID (Gameplay): the place a party is sent to. This is the
-- development Gameplay place, NOT the live game. Before merging into
-- production, put the production Gameplay id back: 137761954657217.
-- See the note at the top of src/shared/configs/LobbyConfig.luau.
local PLACE_ID = 73923614219118

-- The difficulties a room can be set to, by the number the client's menu
-- sends (1 Easy, 2 Medium, 3 Hard); the name is what the game is told
local DIFFICULTIES = { "Easy", "Medium", "Hard" }

-- How far past the room's zone box a player may stand and still count as in
-- it, in studs: where the server last had them can trail the step they took
-- onto the pad by a moment of latency
local PRESENCE_SLACK = 2

type RoomEntry = {
	component: any, -- LobbyRoom component instance
	state: string, -- RoomState constant
	owner: Player?,
	countdownThread: thread?,
	secondsLeft: number?, -- what the running countdown has left, nil when none is running
	difficulty: string?, -- the DIFFICULTIES name the owner set the room to
	launch: {}?, -- the launch under way, told apart from a later one by identity
	countdownEnds: number?, -- the server time the running countdown reaches 0
	countdownLength: number?, -- and its whole length, in seconds
}

local LobbyService = {
	_rooms = {} :: { [string]: RoomEntry },
}

-- ── helpers ───────────────────────────────────────────────────────

local function getRoomId(component: any): string
	return component.roomId
end

--[=[
	Who stands in the room and may go with it: everyone in its zone. (Not a
	player who hadn't been through the Tutorial, till 12-09: it is played in
	the Cutscene place now, before the Lobby, and nothing here waits on it --
	the user, 12-09.)
]=]
local function eligible(entry: RoomEntry): { Player }
	local list = {}
	for _, player in entry.component.playerList do
		table.insert(list, player)
	end
	return list
end

--[=[
	Who goes when the room launches: its owner, and after them the players who
	stepped in first (and may go, eligible), up to the size the owner picked --
	never more. Anyone past that stays in the lobby. Before anyone owns the
	room, simply whoever may go of those standing in it.
]=]
local function partyOf(entry: RoomEntry): { Player }
	local owner = entry.owner
	local standing = eligible(entry)
	if not owner then
		return standing
	end
	local party = { owner }
	local size = entry.component.attrMaxPlayers.Value
	for _, player in standing do
		if #party >= size then
			break
		end
		if player ~= owner then
			table.insert(party, player)
		end
	end
	return party
end

--[=[
	Whether `player` stands in the room: in its zone's list -- or, since that
	updates at 35 Hz and may not have caught up with someone who has only just
	stepped in, inside the room's space, the one the client opens the room's
	menu on (roomZone: its glowing square, as high as a party's walls --
	in the air over it too, so mid-jump), give or take PRESENCE_SLACK.
]=]
local function standsIn(player: Player, component: any): boolean
	if component:IsPlayerInside(player) then
		return true
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local box = component.Instance.PrimaryPart
	if not (root and box) then
		return false
	end
	return roomZone.contains(box, root.Position, PRESENCE_SLACK)
end

-- A whole number from 1 to `most` out of whatever a client sent, `fallback`
-- for anything that is not a number (NaN included)
local function pick(value: any, most: number, fallback: number): number
	local number = tonumber(value)
	if not number or number ~= number then
		return fallback
	end
	return math.clamp(math.floor(number), 1, most)
end

local function broadcastRoom(roomId: string, entry: RoomEntry)
	RoomEvents.RoomUpdate:FireAll({
		RoomId = roomId,
		state = entry.state,
		ownerUserId = entry.owner and entry.owner.UserId or nil,
		currentPlayers = #eligible(entry),
		maxPlayers = entry.component.attrMaxPlayers.Value,
	})
	-- And for the billboard every client draws (RoomBillboard): its faces are
	-- the party that would go (partyOf), not everyone on the pad, and its
	-- countdown is counted down by each client itself from when it ends
	entry.component:publish(entry.state, partyOf(entry), entry.difficulty, entry.countdownEnds, entry.countdownLength)
end

local function cancelCountdown(entry: RoomEntry)
	if entry.countdownThread then
		task.cancel(entry.countdownThread)
		entry.countdownThread = nil
	end
	entry.secondsLeft = nil
	entry.countdownEnds = nil
	entry.countdownLength = nil
end

-- Whether everyone the room was set up for is standing in it (of those who may go)
local function isFull(entry: RoomEntry): boolean
	return #eligible(entry) >= entry.component.attrMaxPlayers.Value
end

local function resetRoom(entry: RoomEntry)
	cancelCountdown(entry)
	entry.owner = nil
	entry.difficulty = nil
	entry.launch = nil
	entry.state = RoomState.Empty
	entry.component.attrOwner.Value = 0
	-- Back to the default size: whoever takes the room next sets their own,
	-- and its billboard shows none meanwhile
	entry.component.attrMaxPlayers.Value = 1
	entry.component.attrCurrentPlayers.Value = 0
end

local function startCountdown(roomId: string, entry: RoomEntry, seconds: number)
	cancelCountdown(entry)
	entry.state = RoomState.Countdown
	entry.countdownEnds = workspace:GetServerTimeNow() + seconds
	entry.countdownLength = seconds
	broadcastRoom(roomId, entry)

	print(("[LobbyService] Countdown started for room %s — %ds"):format(roomId, seconds))

	-- Deferred, so the handle is stored before the thread runs: a countdown of
	-- none (START) goes straight on to the launch, and the handle -- cleared as
	-- the launch begins -- must never be the launch's own, or letting the room
	-- go mid-teleport would cancel the teleport's thread half way through
	entry.countdownThread = task.defer(function()
		for tick = seconds, 1, -1 do
			entry.secondsLeft = tick
			print(("[LobbyService] Room %s launching in %ds..."):format(roomId, tick))
			task.wait(1)
		end

		if entry.state ~= RoomState.Countdown then
			return
		end

		entry.countdownThread = nil
		entry.secondsLeft = nil
		entry.countdownEnds = nil
		entry.countdownLength = nil
		print(("[LobbyService] Launching room %s now!"):format(roomId))
		entry.state = RoomState.Launched
		-- This launch: the room can be reset and taken by someone else while
		-- its teleport below is still trying, and a failure then is not theirs
		local launch = {}
		entry.launch = launch
		broadcastRoom(roomId, entry)
		local owner = entry.owner
		if not owner then
			return
		end

		-- The owner and, up to the room's size, those who joined them
		-- (partyOf): anyone past that, or off the pad by now, stays here
		local party = partyOf(entry)
		warn("[LobbyService] Launching room:", roomId, "| players:", #party)

		-- Form a party from them, then teleport together.
		local partyId = PartyService.create(owner.UserId, { maxSize = #party })
		for _, player in party do
			if player ~= owner then
				PartyService.invite(owner.UserId, player.UserId)
				PartyService.accept(player.UserId, partyId)
			end
		end

		-- With the difficulty the room was set to, for the game to start on it
		local ok, reason = PartyService.teleport(partyId, PLACE_ID, {
			difficulty = entry.difficulty or DIFFICULTIES[1],
		})
		if not ok then
			warn("[LobbyService] Teleport failed for room", roomId, "-", reason)
			PartyService.disband(partyId)
			-- Roll back so the room can be used again -- unless it has been
			-- already, and is someone else's by now
			if entry.launch == launch then
				resetRoom(entry)
				broadcastRoom(roomId, entry)
			end
		end
	end)
end

-- ── room binding ──────────────────────────────────────────────────

function LobbyService:_bindRoom(component: any)
	local roomId = getRoomId(component)

	local entry: RoomEntry = {
		component = component,
		state = RoomState.Empty,
		owner = nil,
		countdownThread = nil,
	}

	self._rooms[roomId] = entry

	component.onEnter:Connect(function(player: Player)
		component.attrCurrentPlayers.Value = #eligible(entry)

		if entry.state == RoomState.Claimed then
			local max = component.attrMaxPlayers.Value
			if max > 1 and isFull(entry) then
				entry.state = RoomState.Full
				startCountdown(roomId, entry, COUNTDOWN_FULL)
				return -- startCountdown already broadcasts
			end
		elseif entry.state == RoomState.Countdown then
			-- Filled up during the open countdown: nobody left to wait for, so
			-- the rest of it is cut short to the full room's. Never lengthened:
			-- one already under that runs on as it is.
			if isFull(entry) and entry.secondsLeft and entry.secondsLeft > COUNTDOWN_FULL then
				startCountdown(roomId, entry, COUNTDOWN_FULL)
				return -- startCountdown already broadcasts
			end
		end
		broadcastRoom(roomId, entry)
	end)

	component.onExit:Connect(function(player: Player)
		component.attrCurrentPlayers.Value = #eligible(entry)

		if player == entry.owner then
			-- Owner left: reset everything
			resetRoom(entry)
		end
		-- Anyone else coming or going never stops a countdown: it only ever
		-- counts down, so stepping off the pad just leaves a player out of the
		-- launch (and stepping back on before it ends puts them in it again)
		broadcastRoom(roomId, entry)
	end)
end

function LobbyService:_unbindRoom(component: any)
	local roomId = getRoomId(component)
	local entry = self._rooms[roomId]
	if entry then
		cancelCountdown(entry)
		self._rooms[roomId] = nil
	end
end

-- ── lifecycle ─────────────────────────────────────────────────────

function LobbyService:onInit()
	print("[LobbyService] onInit")
end

function LobbyService:onStart()
	local LobbyRoom = require(script.Parent.components.LobbyRoom)

	-- Bind rooms that already exist
	for _, comp in LobbyRoom:GetAll() do
		self:_bindRoom(comp)
	end

	-- Bind/unbind as tagged instances appear or disappear
	LobbyRoom.Started:Connect(function(comp)
		self:_bindRoom(comp)
	end)

	LobbyRoom.Stopped:Connect(function(comp)
		self:_unbindRoom(comp)
	end)

	-- A player whose own teleport failed for good after their party's went
	-- through (PartyService gave up on them, and told them) is still here: a
	-- room they own and launched is theirs to use again, rather than left
	-- "Launched" until they step off it
	PartyService.onTeleportFailed(function(player: Player)
		for roomId, entry in self._rooms do
			if entry.owner == player and entry.state == RoomState.Launched then
				resetRoom(entry)
				broadcastRoom(roomId, entry)
			end
		end
	end)

	-- ── Network handlers ──────────────────────────────────────────

	RoomEvents.CreateRoom:On(function(user, roomParams)
		-- The Player either way: Net hands over the raw Player until their data
		-- has loaded, which has no getInstance (toPlayer)
		local player = toPlayer(user)
		if not player then
			return
		end
		if not roomParams or not roomParams.RoomId then
			warn("[LobbyService] CreateRoom: missing RoomId.")
			return
		end

		local entry = self._rooms[roomParams.RoomId]

		if not entry then
			warn("[LobbyService] CreateRoom: unknown room:", roomParams.RoomId)
			return
		end

		if entry.state ~= RoomState.Empty then
			warn("[LobbyService] CreateRoom: room already in use:", roomParams.RoomId, entry.state)
			return
		end

		-- Zone-gated: reject if the player is not physically inside
		if not entry.component:IsPlayerInside(player) then
			warn("[LobbyService] CreateRoom: player not inside zone:", roomParams.RoomId)
			return
		end

		entry.owner = player
		entry.state = RoomState.Claimed
		entry.component.attrOwner.Value = player.UserId
		broadcastRoom(roomParams.RoomId, entry)
	end)

	RoomEvents.LeaveRoom:On(function(user, roomParams)
		-- The Player either way: Net hands over the raw Player until their data
		-- has loaded, which has no getInstance (toPlayer)
		local player = toPlayer(user)
		if not player then
			return
		end
		if not roomParams or not roomParams.RoomId then
			warn("[LobbyService] LeaveRoom: missing RoomId.")
			return
		end

		local entry = self._rooms[roomParams.RoomId]

		if not entry then
			warn("[LobbyService] LeaveRoom: unknown room:", roomParams.RoomId)
			return
		end

		if entry.owner ~= player then
			warn("[LobbyService] LeaveRoom: player is not the owner:", roomParams.RoomId)
			return
		end

		resetRoom(entry)
		broadcastRoom(roomParams.RoomId, entry)
	end)

	RoomEvents.ConfirmRoom:On(function(user, roomParams)
		-- The Player either way: Net hands over the raw Player until their data
		-- has loaded, which has no getInstance (toPlayer)
		local player = toPlayer(user)
		if not player then
			return
		end
		if not roomParams or not roomParams.RoomId then
			warn("[LobbyService] ConfirmRoom: missing RoomId.")
			return
		end

		local roomId = roomParams.RoomId
		local entry = self._rooms[roomId]
		if not entry then
			warn("[LobbyService] ConfirmRoom: unknown room:", roomId)
			return
		end

		-- Zone-gated, as claiming is: only someone standing in the room can set
		-- it off -- by where they stand as well as the zone's own list, which
		-- runs at 35 Hz and may not have caught up with them yet (standsIn)
		if not standsIn(player, entry.component) then
			warn("[LobbyService] ConfirmRoom: player not inside zone:", roomId)
			return
		end

		if entry.state == RoomState.Empty then
			-- Claim the room on the player's behalf, then start the countdown.
			entry.owner = player
			entry.component.attrOwner.Value = player.UserId
		elseif entry.owner ~= player then
			warn("[LobbyService] ConfirmRoom: player is not the owner:", roomId)
			return
		elseif entry.state ~= RoomState.Claimed then
			warn("[LobbyService] ConfirmRoom: room not in Claimed state:", roomId, entry.state)
			return
		end

		-- Apply the player-selected max party size, clamped to a sane range
		local maxPlayers = pick(roomParams.maxPlayers, 4, 1)
		entry.component.attrMaxPlayers.Value = maxPlayers
		-- And the difficulty picked with it, which the game is told (Easy
		-- unless another was picked)
		entry.difficulty = DIFFICULTIES[pick(roomParams.difficulty, #DIFFICULTIES, 1)]

		-- Solo rooms are immediately full, and so is a room whose whole party is
		-- already standing in it when it is confirmed: use the short countdown --
		-- never none, so LEAVE can still let the room go (START is for at once)
		local full = maxPlayers == 1 or isFull(entry)
		local countdown = if full then COUNTDOWN_FULL else COUNTDOWN_OPEN
		startCountdown(roomId, entry, countdown)
	end)

	-- The owner starts the room now (the party panel's START): a countdown of none, so it launches at once
	RoomEvents.StartRoom:On(function(user, roomParams)
		local player = toPlayer(user)
		local entry = player and roomParams and self._rooms[roomParams.RoomId]
		if not entry or entry.owner ~= player or not standsIn(player, entry.component) then
			return
		end
		if entry.state == RoomState.Countdown or entry.state == RoomState.Claimed or entry.state == RoomState.Full then
			startCountdown(roomParams.RoomId, entry, 0)
		end
	end)
end

return LobbyService
