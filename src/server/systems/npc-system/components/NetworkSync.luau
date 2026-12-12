--!nonstrict

-- << Services >> --
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- << Imports >> --
local NetworkRemotes = shared("NetworkRemotes") ---@module NetworkRemotes
local NetworkSettings = shared("NetworkSettings")

local EnemyModels = shared("EnemyModels")
local EnemyStates = shared("EnemyStates")
local EnemyTypes = shared("EnemyTypes")

-- << Constants >> --
local NETWORK_SYNC_REMOTE_FOLDER_NAME = NetworkSettings.NETWORK_SYNC_REMOTE_FOLDER_NAME
local FULL_SYNC_INTERVAL = NetworkSettings.FULL_SYNC_INTERVAL
local NETWORK_ID_BYTES = NetworkSettings.NETWORK_ID_BYTES

-- UnreliableRemoteEvent payloads are capped at 900 bytes; 800 leaves room for
-- Roblox's own framing.
local MAX_NPCS_PER_PACKET = math.max(1, math.floor(800 / NetworkSettings.BYTES_PER_NPC))
local BYTES_PER_NPC = NetworkSettings.BYTES_PER_NPC

type InitialNPC = {
	networkId: number,
	npcType: string,
	renderIndex: string,
	position: Vector3,
	state: string,
	fireRate: number,
}

type InitialData = { InitialNPC }

-- << Class >> --
local NetworkSync = {}
NetworkSync.__index = NetworkSync

function NetworkSync.new(npcSystem)
	local self = setmetatable({}, NetworkSync)

	self._npcSystem = npcSystem
	self._syncTimer = 0
	self._remotes = {}
	self._lastFullSync = tick()

	self._world = self._npcSystem:GetWorld()
	self._components = self._npcSystem:GetComponents()

	self:_InitializeRemotes()

	return self
end

function NetworkSync:_InitializeRemotes()
	local RemoteFolder = ReplicatedStorage:FindFirstChild(NETWORK_SYNC_REMOTE_FOLDER_NAME)

	if not RemoteFolder then
		RemoteFolder = Instance.new("Folder")
		RemoteFolder.Name = NETWORK_SYNC_REMOTE_FOLDER_NAME
		RemoteFolder.Parent = ReplicatedStorage
	end

	self._remotesFolder = RemoteFolder

	local function getOrCreateRemote(name: string, remoteType: string)
		local remote = RemoteFolder:FindFirstChild(name)

		if not remote then
			remote = Instance.new(remoteType)
			remote.Name = name
			remote.Parent = RemoteFolder
		end

		return remote
	end

	self._remotes.SpawnNPC = getOrCreateRemote(NetworkRemotes.SpawnNPC, "RemoteEvent")
	self._remotes.RemoveNPC = getOrCreateRemote(NetworkRemotes.RemoveNPC, "RemoteEvent")
	self._remotes.InitialSync = getOrCreateRemote(NetworkRemotes.InitialSync, "RemoteEvent")
	self._remotes.StateChanged = getOrCreateRemote(NetworkRemotes.StateChanged, "RemoteEvent")
	self._remotes.OnTargetUpdated = getOrCreateRemote(NetworkRemotes.OnTargetUpdated, "RemoteEvent")
	self._remotes.OnCustomDataChanged = getOrCreateRemote(NetworkRemotes.CustomDataChanged, "RemoteEvent")
	self._remotes.RequestInitialSync = getOrCreateRemote(NetworkRemotes.RequestInitialSync, "RemoteEvent")

	self._remotes.UnreliablePositionUpdate =
		getOrCreateRemote(NetworkRemotes.UnreliablePositionUpdate, "UnreliableRemoteEvent")
	self._remotes.FullPositionSync = getOrCreateRemote(NetworkRemotes.FullPositionSync, "RemoteEvent")
end

function NetworkSync:OnRequestInitialSync(callback)
	self._remotes.RequestInitialSync.OnServerEvent:Connect(callback)
end

function NetworkSync:OnCustomDataChanged(hashId: number, newData)
	self._remotes.OnCustomDataChanged:FireAllClients(hashId, newData)
end

--[=[
	What an NPC has fixed on, when that is something other than a player -- a
	defence it is walking to or breaking. Nil when it is back on the player.

	Sent on change and never per tick. A wave turning on a tower sends one of
	these each as they commit and one each when it falls, and nothing in between.

	This remote was already declared, created, required and handled on both sides
	and never once fired: it was built to replicate a chase target by name, and
	nothing ever wanted a name. It carries the instance instead, which is what
	both callers actually have.
]=]
function NetworkSync:OnFocusChanged(hashId: number, target: Instance?)
	self._remotes.OnTargetUpdated:FireAllClients(hashId, target)
end

function NetworkSync:PerformInitialSync(player: Player, initialData: InitialData)
	local npcCount = #initialData

	-- Count is u16: a wave of 300 does not fit in a byte.
	-- Counted out rather than derived from BYTES_PER_NPC, which was wrong here:
	-- that constant covers a network id plus TWO quantised axes, because ordinary
	-- position updates send X and Z and leave Y to the client. This packet sends
	-- all three, so every NPC was two bytes longer than the space allotted to it
	-- and the very first one wrote off the end of the buffer.
	--
	--   id             NETWORK_ID_BYTES
	--   npcType        1
	--   renderIndex    1
	--   state          1
	--   position       6   (i16 x3)
	--   fireRate       2   (u16, hundredths of a second)
	local BYTES_PER_ENTRY = NetworkSettings.NETWORK_ID_BYTES + 3 + 6 + 2
	local bufferSize = 2 + npcCount * BYTES_PER_ENTRY
	local buf: buffer = buffer.create(bufferSize)
	local offset = 0

	buffer.writeu16(buf, offset, npcCount)
	offset += 2

	for _, npcInfo in initialData do
		local npcType = EnemyTypes[npcInfo.npcType]
		if not npcType then
			continue
		end

		local renderIndex = EnemyModels[npcInfo.renderIndex]
		if not renderIndex then
			continue
		end

		local state = EnemyStates[npcInfo.state]
		if not state then
			continue
		end

		local pos = npcInfo.position
		if not pos then
			continue
		end

		if NETWORK_ID_BYTES == 1 then
			buffer.writeu8(buf, offset, npcInfo.networkId)
		else
			buffer.writeu16(buf, offset, npcInfo.networkId)
		end
		offset += NETWORK_ID_BYTES

		buffer.writeu8(buf, offset, npcType)
		offset += 1

		buffer.writeu8(buf, offset, renderIndex)
		offset += 1

		buffer.writeu8(buf, offset, state)
		offset += 1

		buffer.writei16(
			buf,
			offset,
			math.clamp(math.floor(NetworkSettings.POSITION_QUANTIZATION_SCALAR * pos.X + 0.5), -32768, 32767)
		)
		buffer.writei16(
			buf,
			offset + 2,
			math.clamp(math.floor(NetworkSettings.POSITION_QUANTIZATION_SCALAR * pos.Y + 0.5), -32768, 32767)
		)
		buffer.writei16(
			buf,
			offset + 4,
			math.clamp(math.floor(NetworkSettings.POSITION_QUANTIZATION_SCALAR * pos.Z + 0.5), -32768, 32767)
		)
		offset += 6

		-- Hundredths of a second. The state machine ticks at 30Hz, so 10ms of
		-- resolution is finer than anything that can actually be timed, and u16
		-- carries intervals out to eleven minutes -- no cap worth hitting.
		buffer.writeu16(
			buf,
			offset,
			math.clamp(math.floor((npcInfo.fireRate or 0) * 100 + 0.5), 0, 65535)
		)
		offset += 2
	end

	self._remotes.InitialSync:FireClient(player, buf)
end

function NetworkSync:OnNPCSpawned(
	networkId: number,
	npcType: string,
	renderIndex: string,
	position: Vector3,
	fireRate: number,
	maxHealth: number?,
	spawnYaw: number?,
	-- How many times bigger to draw it (mini bosses, bosses); nil for normal.
	-- Only sent with the spawn: a late joiner's initial sync draws it normal size.
	scale: number?,
	-- Already out of the ground (the cutscene's start): no rise, no emerge.
	-- Nil when not.
	standing: boolean?
)
	self._remotes.SpawnNPC:FireAllClients(
		networkId,
		npcType,
		renderIndex,
		position,
		fireRate,
		maxHealth,
		spawnYaw,
		scale,
		if standing then true else nil
	)
end

function NetworkSync:OnNPCRemoved(networkId: number)
	self._remotes.RemoveNPC:FireAllClients(networkId)
end

function NetworkSync:OnStateChanged(networkId: number, newState: string)
	self._remotes.StateChanged:FireAllClients(networkId, newState)
end

function NetworkSync:OnFlushNetworkReplicationPacket(replicationQueue: { [any]: Vector3int16 })
	local npcCount = 0
	for _ in replicationQueue do
		npcCount += 1
	end

	if npcCount == 0 then
		warn("[NetworkSync] OnFlushNetworkReplicationPacket called with empty replication queue")
		return
	end

	-- Periodic reliable full sync to correct drift
	if tick() - self._lastFullSync >= FULL_SYNC_INTERVAL then
		self:_SendFullPositionSync()
		self._lastFullSync = tick()
		return
	end

	-- Collect the writable entries first. Sizing the buffer from the queue count
	-- and then skipping entries mid-loop left a zero-filled tail, which the
	-- client decodes as phantom NPCs with id 0.
	local entries = {}
	for entity, quantizedPos in replicationQueue do
		local replicationData = self._world:get(entity, self._components.NPCReplicationData)
		local networkId = replicationData and replicationData.netId

		if not networkId then
			warn("[NetworkSync] Entity has no replication data or netId:", entity)
			continue
		end

		table.insert(entries, { id = networkId, pos = quantizedPos })
	end

	local total = #entries
	if total == 0 then
		return
	end

	-- One packet per chunk: an UnreliableRemoteEvent payload is capped, and a
	-- wave of several hundred NPCs is far past it in a single buffer. The client
	-- derives its read count from buffer.len, so each chunk stands alone.
	local sent = 0
	while sent < total do
		local count = math.min(MAX_NPCS_PER_PACKET, total - sent)
		local buf = buffer.create(count * BYTES_PER_NPC)
		local offset = 0

		for i = sent + 1, sent + count do
			local entry = entries[i]

			-- Write networkId
			if NETWORK_ID_BYTES == 1 then
				buffer.writeu8(buf, offset, entry.id)
			elseif NETWORK_ID_BYTES == 2 then
				buffer.writeu16(buf, offset, entry.id)
			end
			offset += NETWORK_ID_BYTES

			-- X and Z only (2 x i16). The client owns Y from the spawn onward.
			buffer.writei16(buf, offset, entry.pos.X)
			buffer.writei16(buf, offset + 2, entry.pos.Z)
			offset += 4
		end

		self._remotes.UnreliablePositionUpdate:FireAllClients(buf)
		sent += count
	end
end

function NetworkSync:_SendFullPositionSync()
	local world = self._npcSystem:GetWorld()
	local fullSyncData = {}

	for _, replicationData in world:query(self._components.NPCReplicationData):iter() do
		local networkId = replicationData.netId
		-- Vector2 rather than Vector3: Y is not the server's to correct
		local position = replicationData.position
		fullSyncData[networkId] = {
			position = Vector2.new(position.X, position.Z),
			target = replicationData.target and tostring(replicationData.target) or nil,
		}
	end

	if next(fullSyncData) then
		self._remotes.FullPositionSync:FireAllClients(fullSyncData)
	end
end

function NetworkSync:Destroy()
	if self._remotesFolder then
		self._remotesFolder:Destroy()
	end

	self._remotes = {}
	self._npcSystem = nil
end

return NetworkSync
