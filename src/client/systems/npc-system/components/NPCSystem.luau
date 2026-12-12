--!nonstrict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")


local Shared = ReplicatedStorage.Shared
local NetworkRemotes = shared("NetworkRemotes")
local CollectionService = game:GetService("CollectionService")

local NetworkSettings = shared("NetworkSettings")

local reverseMap = shared("reverseMap")
local EnemyModels = reverseMap(shared("EnemyModels"))
local EnemyStates = reverseMap(shared("EnemyStates"))
local EnemyTypes = reverseMap(shared("EnemyTypes"))

local withMob = shared("withMob")
local BaseRenderer = shared("BaseRenderer")
local zombieSounds = shared("zombieSounds")
local worldClock = shared("worldClock")
-- The Cutscene place's lift: its first zombies, out before its cutscene ends,
-- kept up out of its shots with the props until they come down (_BuildModel)
local propLift = shared("propLift")

-- Workspace folder the rendered NPC models are parented into
local MOB_FOLDER_NAME = "Zombies"

-- The debug profiler: the update times each kind of zombie's OnMove, under a
-- name made once per kind
local PROFILING = Profiler.enabled
local moveLabels = {}

-- Building a zombie's model -- the clone, its renderer, putting it in the
-- world -- is well over a millisecond each, and a wave's second arrives as
-- one burst. So spawns are queued and built a few a frame, up to this many
-- seconds of work a frame (always at least one), rather than all in the
-- frame they arrive in. Each comes up out of the ground over seconds anyway;
-- a few frames' wait for its model cannot be seen.
local SPAWN_BUDGET = 0.004

-- Snapshot interpolation. Rather than driving NPCs at a fixed speed toward the
-- last position received -- which stalls the moment they arrive and jerks again
-- when the next packet lands -- each NPC lerps from where it was to where the
-- server last put it, across the measured gap between updates. Motion is smooth
-- and tracks the server exactly, with no speed constant to keep in sync.
--
-- The measured gap is clamped: a dropped packet would otherwise stretch one
-- interpolation over a long window and make the NPC crawl.
local INTERP_MIN_INTERVAL = 1 / 60
local INTERP_MAX_INTERVAL = NetworkSettings.FLUSH_RATE * 3

-- Distance and view LOD. Posing an NPC costs a ground raycast, a nearest-player
-- scan, the facing and the gait, and none of that is worth doing every frame
-- for something the player can barely make out -- or cannot see at all.
-- Positions still advance every frame -- that is a handful of arithmetic --
-- but the renderer is only asked for a pose once every interval below, with
-- the time since handed over so motion stays smooth.
--
-- In seconds rather than frames, so the work holds steady whatever the frame
-- rate: at 200 frames a second a zombie close by is still posed 60 times a
-- second, not 200. And in steps of distance fine enough that the horde a few
-- dozen studs off -- most of a big wave -- is not posed every frame along
-- with the ones at arm's length.
local LOD_CLOSE_DISTANCE = 40
local LOD_NEAR_DISTANCE = 90
local LOD_MID_DISTANCE = 180
local POSE_CLOSE_INTERVAL = 1 / 60 -- on screen, inside LOD_CLOSE_DISTANCE
local POSE_NEAR_INTERVAL = 1 / 24 -- on screen, out to LOD_NEAR_DISTANCE
local POSE_MID_INTERVAL = 1 / 12 -- on screen, out to LOD_MID_DISTANCE
local POSE_FAR_INTERVAL = 1 / 8 -- on screen, beyond that
local POSE_HIDDEN_INTERVAL = 1 / 8 -- off screen, wherever it is
-- Closer than this, it counts as on screen whichever way the camera faces: the
-- smallest turn brings it into view
local POSE_ALWAYS_NEAR = 12

-- A horde too big for the LOD alone -- hundreds of zombies inside 90 studs,
-- all due every frame -- would still pose more a frame than the frame can
-- afford. So the time posing takes is held to POSE_BUDGET seconds a frame:
-- over it, every interval above is stretched (by up to POSE_SCALE_MAX),
-- easing back as the horde thins. Inside POSE_UNSCALED studs a zombie is
-- never slowed, and inside LOD_CLOSE_DISTANCE never below
-- POSE_CLOSE_MIN_RATE poses a second.
local POSE_BUDGET = 0.005
local POSE_SCALE_MAX = 4
local POSE_SCALE_EASE = 0.05 -- share of the way to where it wants to be, a frame
local POSE_UNSCALED = 15
local POSE_CLOSE_MIN_RATE = 20

-- And however the intervals stand, no one frame spends more than
-- POSE_FRAME_CAP seconds posing. The budget above only stretches the
-- intervals, a little a frame, so it cannot stop a burst: the camera turning
-- onto a horde that was out of view, every one of them overdue at once, or one
-- slow frame leaving the whole horde due on the next and making that one slow
-- too. Past the cap the rest wait a frame, most overdue first.
local POSE_FRAME_CAP = 0.008
-- How quickly the estimate of what a pose costs follows the measurements
local POSE_COST_EASE = 0.1
-- Added to the camera's view on every side, so a zombie at the edge is posed
-- as on screen a little before it comes into view
local VIEW_MARGIN = math.rad(10)

local NPC_SETTINGS = {}
for _, v in pairs(script.Parent.Parent.settings:GetChildren()) do
	NPC_SETTINGS[v.Name] = require(v)
end

local NPCRenderersFolder = script.Parent.Parent.renders
local NPCRenderers = {}
for _, moduleScript in ipairs(NPCRenderersFolder:GetChildren()) do
	if moduleScript:IsA("ModuleScript") then
		NPCRenderers[moduleScript.Name] = require(moduleScript)
	end
end

local NPCSystem = {}
NPCSystem.__index = NPCSystem

export type EntityHashIndex = {
	render: any,
	model: Model,
	position: Vector3,
	targetPosition: Vector3,
	target: Model?,
	lastUpdateTime: number,
	speed: number,
}

export type EntityHashmap = { [number | string]: EntityHashIndex }
local NETWORK_SYNC_REMOTE_FOLDER_NAME = NetworkSettings.NETWORK_SYNC_REMOTE_FOLDER_NAME

local NETWORK_ID_BYTES = NetworkSettings.NETWORK_ID_BYTES
local NPC_TAG = NetworkSettings.NPC_TAG
local BYTES_PER_NPC = NetworkSettings.BYTES_PER_NPC
local POSITION_QUANTIZATION_SCALAR = NetworkSettings.POSITION_QUANTIZATION_SCALAR

-- The remotes this client subscribes to, which is also exactly the set the
-- server creates. NetworkRemotes additionally declares UpdateNPC, which nothing
-- creates -- waiting on the whole table would hang forever on that one.
local REQUIRED_REMOTES = {
	NetworkRemotes.SpawnNPC,
	NetworkRemotes.RemoveNPC,
	NetworkRemotes.InitialSync,
	NetworkRemotes.StateChanged,
	NetworkRemotes.OnTargetUpdated,
	NetworkRemotes.CustomDataChanged,
	NetworkRemotes.RequestInitialSync,
	NetworkRemotes.UnreliablePositionUpdate,
	NetworkRemotes.FullPositionSync,
}

-- How long the remotes can take to come before it is said (waitQuietly), in
-- seconds -- not Roblox's five. In a Studio playtest the server's systems can
-- start well after the client's: on 12-07 the wait passed five seconds while
-- Studio loaded its plugins into the test server, and that is no fault.
local REMOTES_WARN_AFTER = 30

-- `parent`'s child `name`, waited for as long as it takes but quietly: the
-- timeout keeps Roblox's "Infinite yield possible" out of the output, and a
-- warning of its own says so once if it has not come in REMOTES_WARN_AFTER
local function waitQuietly(parent: Instance, name: string): Instance
	local child = parent:FindFirstChild(name)
	local warned = false
	while not child do
		child = parent:WaitForChild(name, REMOTES_WARN_AFTER)
		if not child and not warned then
			warned = true
			warn(
				("NPCSystem: no %s in %s after %d seconds -- has NPCService started on the server? Still waiting")
					:format(name, parent:GetFullName(), REMOTES_WARN_AFTER)
			)
		end
	end
	return child
end

function NPCSystem:_GetRemotes(): { [string]: RemoteEvent | UnreliableRemoteEvent }
	-- The server builds this folder in NetworkSync:_InitializeRemotes, which the
	-- client cannot win a race against -- NPCService waits a second before Init.
	-- Wait for the folder and each remote instead of assuming they replicated,
	-- quietly (waitQuietly).
	local remotesFolder = waitQuietly(ReplicatedStorage, NETWORK_SYNC_REMOTE_FOLDER_NAME)
	local remoteHashmap = {}

	for _, remoteName in REQUIRED_REMOTES do
		remoteHashmap[remoteName] = waitQuietly(remotesFolder, remoteName)
	end

	return remoteHashmap
end

function NPCSystem:_GetDir()
	if self._mobDir then
		return self._mobDir
	end

	-- Reuse the folder if it is already in the place; only create one when it
	-- is missing, so a Studio-authored Zombies folder keeps its contents.
	local mobDir = workspace:FindFirstChild(MOB_FOLDER_NAME)
	if not mobDir then
		mobDir = Instance.new("Folder")
		mobDir.Name = MOB_FOLDER_NAME
		mobDir.Parent = workspace
	end

	self._mobDir = mobDir

	return mobDir
end

--[=[
	A zombie the server has spawned. Its entity is there at once -- positions,
	states and its removal all find it from now on -- but its model is only
	built from the spawn queue (_BuildQueued), a few a frame, so a whole
	second of a wave does not land in one frame.
]=]
function NPCSystem:_CreateNPC(
	hashId: number,
	npcType: string,
	renderIndex: string,
	newPosition: Vector3,
	fireRate: number?,
	maxHealth: number?,
	spawnYaw: number?,
	scale: number?,
	standing: boolean?
)
	local entity = {
		-- How many times bigger than its rig to draw it: mini bosses and bosses
		-- (server NPCService, 12-06). Nil draws it at the rig's own size.
		scale = scale,

		targetPosition = newPosition,
		prevPosition = newPosition,
		interpStart = os.clock(),
		interpInterval = NetworkSettings.FLUSH_RATE,
		-- Both set once its model is built
		render = nil,
		model = nil,
		position = newPosition,
		lastUpdateTime = tick(),
		target = nil,
		speed = 6,

		-- Seconds between this NPC's attacks, from the server. The renderer
		-- reads it in OnSpawn to time its attack animation against the ticks
		-- the server actually deals damage on.
		fireRate = fireRate,

		-- The facing the server spawned it with, toward the oil tank. The
		-- renderer holds it while the NPC rises out of the ground. Nil for
		-- NPCs that arrive by the initial sync rather than a spawn.
		spawnYaw = spawnYaw,

		-- Already out of the ground when it spawned (the Cutscene place's
		-- start): built standing, with no rise and no emerge
		standing = standing == true,

		-- What the Informator shows. The name is the enemy's own -- the
		-- model it was built from -- and health starts full at the max the
		-- server sent with the spawn. A late joiner's NPCs arrive without
		-- one, and learn it from their first CustomDataChanged.
		name = renderIndex,
		maxHealth = maxHealth,
		health = maxHealth,

		-- How long since it was last posed (see POSE_*). Started somewhere in
		-- the slowest interval, so a wave spawned together is not posed all on
		-- the same frames.
		lodAccum = math.random() * POSE_HIDDEN_INTERVAL,
	}
	self.entities[hashId] = entity

	table.insert(self._buildQueue, {
		hashId = hashId,
		entity = entity,
		renderIndex = renderIndex,
		-- The only height the server ever sends, for the renderer's OnSpawn
		spawnPosition = newPosition,
	})
end

-- Builds queued zombies' models until SPAWN_BUDGET is spent, at least one a
-- frame, oldest first. The queue is only ever added to at the end, and the
-- built ones are left in place -- an array with holes at the front has no
-- reliable length -- until it is all built or has run on long enough to be
-- worth closing up.
function NPCSystem:_BuildQueued()
	local queue = self._buildQueue
	local head = self._buildHead
	local count = #queue
	if head > count then
		return
	end

	local deadline = os.clock() + SPAWN_BUDGET
	repeat
		local item = queue[head]
		head += 1
		self:_BuildModel(item)
	until head > count or os.clock() >= deadline

	if head > count then
		table.clear(queue)
		head = 1
	elseif head > 256 then
		-- Still going after a long run of spawns: the built ones dropped off
		-- the front, the rest moved up
		table.move(queue, head, count, 1)
		for index = count - head + 2, count do
			queue[index] = nil
		end
		head = 1
	end
	self._buildHead = head
end

-- Builds one queued zombie's model and puts it in the world -- unless the
-- zombie is gone already, or died before it could be seen
function NPCSystem:_BuildModel(item)
	local hashId, entity = item.hashId, item.entity
	if self.entities[hashId] ~= entity or entity.dead then
		return
	end

	local renderIndex = item.renderIndex
	local RendererClass = NPCRenderers[renderIndex]
	if not RendererClass then
		warn(("[NPC][C]   no render class for '%s' -- have: %s")
			:format(tostring(renderIndex), table.concat((function()
				local names = {}
				for name in NPCRenderers do
					table.insert(names, name)
				end
				return names
			end)(), ", ")))
		return
	end

	withMob(renderIndex, function(renderPrefab)
		-- The rig had to be waited for: the zombie may be gone meanwhile
		if self.entities[hashId] ~= entity or entity.dead then
			return
		end

		local startedAt = if PROFILING then os.clock() else 0
		local renderInstance = renderPrefab:Clone()

		-- The name is the network id, and it is how a hit gets reported back to
		-- the server: nothing else about the model identifies which NPC it is.
		renderInstance.Name = tostring(hashId)

		-- Tagged so anything casting a ray can tell in one call that what it hit
		-- belongs to an NPC. Cheaper and less brittle than checking the model's
		-- parent folder.
		CollectionService:AddTag(renderInstance, NPC_TAG)

		-- Bigger before the renderer measures it, so its ground offset, joints
		-- and hit boxes all come out at the new size
		local scale = entity.scale
		if type(scale) == "number" and scale > 0 and math.abs(scale - 1) > 1e-3 then
			renderInstance:ScaleTo(renderInstance:GetScale() * scale)
		end
		local clonedAt = if PROFILING then os.clock() else 0

		local renderController = RendererClass.new(renderInstance)
		entity.render = renderController
		entity.model = renderInstance

		if renderController.OnSpawn then
			renderController:OnSpawn(item.spawnPosition, entity)
		end
		-- Already out: its rise counted as done before it starts
		if entity.standing then
			renderController.spawnStart = false
		end

		-- Anything the server said about it while the model was waiting
		if entity.state and renderController.OnStateChanged then
			renderController:OnStateChanged(entity.state, entity)
		end
		if entity.attackTarget and renderController.OnTargetUpdated then
			renderController:OnTargetUpdated(entity.attackTarget, entity)
		end
		local readyAt = if PROFILING then os.clock() else 0

		-- Buried, where its spawn rise starts -- and where the zombie is now,
		-- not where it spawned: it may have moved on while it waited -- so it
		-- never shows a frame standing before climbing out
		--
		-- One already out stands on the ground there instead, facing the way the
		-- server spawned it -- lifted, while the Cutscene place's props are lifted
		-- out of its cutscene's shots (propLift): out before it ends, it is kept up
		-- there with them, not posed, until they come down (_moveLifted)
		if entity.standing then
			local lift = propLift.offset
			if lift ~= Vector3.zero then
				entity.lift = lift
			end
			renderInstance:PivotTo(CFrame.new(entity.position + lift)
				* CFrame.Angles(0, (entity.spawnYaw or 0) + (renderController.yawOffset or 0), 0))
		else
			renderInstance:PivotTo(if renderController.SpawnCFrame
				then renderController:SpawnCFrame(entity.position)
				else CFrame.new(entity.position))
		end
		renderInstance.Parent = self:_GetDir()

		if PROFILING then
			local parentedAt = os.clock()
			Profiler.addInner("NPC.Spawn > clone", clonedAt - startedAt)
			Profiler.addInner("NPC.Spawn > renderer", readyAt - clonedAt)
			Profiler.addInner("NPC.Spawn > into the world", parentedAt - readyAt)
		end
	end)
end

--[=[
	The Cutscene place's props moved by `delta` (propLift): every zombie lifted
	with them (_BuildModel) moved the same. Back down, each is let go of the
	lift and posed the next frame, on the ground at the spawn.
]=]
function NPCSystem:_moveLifted(delta: Vector3)
	local offset = propLift.offset
	for _, entity in self.entities do
		if not entity.lift then
			continue
		end
		local model = entity.model
		if model and model.Parent then
			model:PivotTo(model:GetPivot() + delta)
		end
		if offset == Vector3.zero then
			entity.lift = nil
			-- Due at once (_Update), its first pose covering the slowest interval
			entity.lodAccum = POSE_HIDDEN_INTERVAL * POSE_SCALE_MAX
		else
			entity.lift = offset
		end
	end
end

function NPCSystem:_InitializeRemotes()
	self.remotes[NetworkRemotes.SpawnNPC].OnClientEvent:Connect(
		
		function(
			hashId: number,
			npcType: string,
			renderIndex: string,
			newPosition: Vector3,
			fireRate: number?,
			maxHealth: number?,
			spawnYaw: number?,
			scale: number?,
			standing: boolean?
		)
			self:_CreateNPC(hashId, npcType, renderIndex, newPosition, fireRate, maxHealth, spawnYaw, scale, standing)
			-- Spawned now, not one already out there that a late joiner is told
			-- about -- and climbing out, not already standing
			if not standing then
				zombieSounds.spawned(self.entities[hashId])
			end
		end
	)

	 self.remotes[NetworkRemotes.InitialSync].OnClientEvent:Connect(function(buf: buffer)
		local offset = 0
		local count: number = buffer.readu16(buf, offset)
		offset += 2

		for _ = 1, count do
			local networkId
			if NETWORK_ID_BYTES == 1 then
				networkId = buffer.readu8(buf, offset)
			else
				networkId = buffer.readu16(buf, offset)
			end
			offset += NETWORK_ID_BYTES

			local npcTypeId = buffer.readu8(buf, offset)
			offset += 1

			local renderIndexId = buffer.readu8(buf, offset)
			offset += 1

			local stateId = buffer.readu8(buf, offset)
			offset += 1

			local qx = buffer.readi16(buf, offset)
			local qy = buffer.readi16(buf, offset + 2)
			local qz = buffer.readi16(buf, offset + 4)
			offset += 6

			local newPosition = Vector3.new(
				qx / POSITION_QUANTIZATION_SCALAR,
				qy / POSITION_QUANTIZATION_SCALAR,
				qz / POSITION_QUANTIZATION_SCALAR
			)

			-- Hundredths of a second, written by PerformInitialSync. Zero means
			-- the server had nothing to send, so leave it nil and let the
			-- renderer fall back to its default.
			local fireRateHundredths = buffer.readu16(buf, offset)
			offset += 2

			local fireRate = if fireRateHundredths > 0 then fireRateHundredths / 100 else nil

			local state = EnemyStates[stateId]
			local npcType = EnemyTypes[npcTypeId]
			local renderIndex = EnemyModels[renderIndexId]

			if not newPosition then
				warn("No position")
				continue
			end

			if not state then
				warn("No state")
				continue
			end

			if not renderIndex then
				warn("No renderIndex")
				continue
			end

			if not npcType then
				warn("No NPC type")
				continue
			end
			self:_CreateNPC(networkId, npcType, renderIndex, newPosition, fireRate)
		end
	end) 

	self.remotes[NetworkRemotes.StateChanged].OnClientEvent:Connect(
		Profiler.wrap("NPC.StateChanged", function(hashId: number, newState: string)
			local entity = self.entities[hashId]
			if not entity then
				return
			end

			-- Store the state on the entity
			entity.state = newState
			zombieSounds.stateChanged(entity, newState)

			-- Killed before its model was built: it never will be
			if newState == "Death" and not entity.model then
				entity.dead = true
			end

			-- A dead zombie stays on screen for its death animation, and for that
			-- half second it would still soak up shots meant for whatever is
			-- behind it. Every part goes out of queries the moment it dies, so the
			-- blaster's raycast passes straight through.
			--
			-- CanCollide goes off with it: a part that can collide is always
			-- found by raycasts, whatever its CanQuery says.
			if newState == "Death" and entity.model then
				for _, part in entity.model:GetDescendants() do
					if part:IsA("BasePart") then
						part.CanCollide = false
						part.CanQuery = false
					end
				end
			end

			-- Tell the renderer, if it has a callback for this
			if entity.render and entity.render.OnStateChanged then
				entity.render:OnStateChanged(newState, entity)
			end

			-- The death animation starts now, not when the server removes it half
			-- a second later. Despawning here hands the model straight to
			-- RenderDestroy and stops the walk and every limb spring on the
			-- spot, before the rest pose the renderer just asked for gets a
			-- single step -- so it dies from whatever it was doing. The removal
			-- that follows finds the model already gone and does nothing more.
			if newState == "Death" and entity.render and entity.render.OnDespawn then
				-- Killed, not just removed: it goes down with a knockback
				entity.render.killed = true
				entity.render:OnDespawn()
			end
		end)
	)

	self.remotes[NetworkRemotes.CustomDataChanged].OnClientEvent:Connect(Profiler.wrap("NPC.CustomData", function(hashId: number, ...)
		local entity = self.entities[hashId]
		if entity then
			-- Kept on the entity as well as handed to the renderer, so anything
			-- reading an NPC's health -- the Informator -- has one place to look
			local data = ...
			if type(data) == "table" then
				if type(data.health) == "number" then
					if type(entity.health) == "number" and data.health < entity.health then
						zombieSounds.hurt(entity, data.health)
					end
					entity.health = data.health
				end
				if type(data.maxHealth) == "number" then
					entity.maxHealth = data.maxHealth
				end
			end

			if entity.render and entity.render.OnCustomDataChanged then
				entity.render:OnCustomDataChanged(...)
			end
		end
	end))

	self.remotes[NetworkRemotes.RemoveNPC].OnClientEvent:Connect(Profiler.wrap("NPC.Remove", function(hashId: number)
		local entity = self.entities[hashId]
		if entity then
			if entity.render and entity.render.OnDespawn then
				entity.render:OnDespawn()
			elseif entity.model then
				entity.model:Destroy()
			end
		end

		self.entities[hashId] = nil
	end))

	-- What this NPC has fixed on, when that is a defence rather than a player.
	-- Nil is meaningful -- it is how the NPC goes back to looking at the player --
	-- so unlike the name lookup this used to do, there is nothing to guard.
	self.remotes[NetworkRemotes.OnTargetUpdated].OnClientEvent:Connect(
		Profiler.wrap("NPC.TargetUpdated", function(hashId: number | string, target: Instance?)
			local entity = self.entities[hashId]
			if not entity then
				return
			end

			entity.attackTarget = target

			if entity.render and entity.render.OnTargetUpdated then
				entity.render:OnTargetUpdated(target, entity)
			end
		end)
	)

	self.remotes[NetworkRemotes.UnreliablePositionUpdate].OnClientEvent:Connect(Profiler.wrap("NPC.PositionPacket", function(buf: buffer)
		local bufferSize = buffer.len(buf)
		if bufferSize == 0 then
			return
		end

		local npcCount = bufferSize / BYTES_PER_NPC
		if npcCount ~= math.floor(npcCount) then
			return
		end

		local offset = 0

		for _ = 1, npcCount do
			local networkId
			if NETWORK_ID_BYTES == 1 then
				networkId = buffer.readu8(buf, offset)
			elseif NETWORK_ID_BYTES == 2 then
				networkId = buffer.readu16(buf, offset)
			else
				return
			end
			offset += NETWORK_ID_BYTES

			local qx = buffer.readi16(buf, offset)
			local qz = buffer.readi16(buf, offset + 2)
			offset += 4

			local entity = self.entities[networkId]
			if entity then
				-- Y is not replicated: keep whatever the renderer settled on.
				-- Interpolate from wherever it is now, not from the previous
				-- target: if the last leg was cut short the model is mid-way, and
				-- starting from the old target would snap it backwards.
				local now = os.clock()
				entity.prevPosition = entity.position
				entity.targetPosition = Vector3.new(
					qx / POSITION_QUANTIZATION_SCALAR,
					entity.targetPosition.Y,
					qz / POSITION_QUANTIZATION_SCALAR
				)
				entity.interpInterval =
					math.clamp(now - entity.interpStart, INTERP_MIN_INTERVAL, INTERP_MAX_INTERVAL)
				entity.interpStart = now
				entity.lastUpdateTime = tick()
			end
		end
	end))

	self.remotes[NetworkRemotes.FullPositionSync].OnClientEvent:Connect(Profiler.wrap("NPC.FullSync", function(fullSyncData: {
		[number]: {
			position: Vector3,
			target: string?,
		},
	})
		for networkId, data in fullSyncData do
			local entity = self.entities[networkId]

			if not entity then
				continue
			end

			-- data.position is a Vector2 of X/Z; Y stays whatever the client has
			local correctedPosition =
				Vector3.new(data.position.X, entity.position.Y, data.position.Y)

			-- A full sync is a correction rather than a step, so it lands rather
			-- than interpolating from a position already known to be wrong
			entity.targetPosition = correctedPosition
			entity.position = correctedPosition
			entity.prevPosition = correctedPosition
			entity.interpStart = os.clock()

			if data.target then
				local character = workspace:FindFirstChild(data.target)
				if character then
					entity.target = character
					if entity.render and entity.render.OnTargetUpdated then
						entity.render:OnTargetUpdated(character, entity)
					end
				end
			end
		end
	end))
end

-- Most overdue first, for a frame with more due than it can pose (_Update)
local function moreOverdue(a, b): boolean
	return a.poseUrgency > b.poseUrgency
end

function NPCSystem:_Update(dt: number)
	-- Renderers return the part and CFrame they want rather than moving anything,
	-- and the whole frame's worth goes out in one BulkMoveTo below. Reused across
	-- frames so the batching itself does not allocate.
	local parts = self._bulkParts
	local cframes = self._bulkCFrames
	local bulkCount = 0

	-- Strikes, groans and fuses (zombieSounds)
	zombieSounds.tick(self.entities, dt)

	local now = os.clock()
	-- How far the intervals are stretched this frame (POSE_BUDGET)
	local poseScale = self._poseScale

	local camera = workspace.CurrentCamera
	local cameraCFrame = if camera then camera.CFrame else CFrame.identity
	local cameraPos = cameraCFrame.Position
	local cameraLook = cameraCFrame.LookVector

	-- How far off the camera's look a zombie can be and still be on screen --
	-- to the corners, with VIEW_MARGIN -- as a cosine, so the test needs no
	-- square root. Nil when the view is that wide or wider than a half-turn.
	local viewCos = nil
	if camera then
		local viewport = camera.ViewportSize
		local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
		local tanV = math.tan(math.rad(camera.FieldOfView) / 2)
		local tanH = tanV * aspect
		local half = math.atan(math.sqrt(tanV * tanV + tanH * tanH)) + VIEW_MARGIN
		if half < math.pi / 2 then
			viewCos = math.cos(half)
		end
	end
	local viewCosSq = if viewCos then viewCos * viewCos else 0

	-- Seconds and calls of OnMove this frame, by kind of zombie (PROFILING)
	local moveTime = self._moveTime
	local moveCalls = self._moveCalls

	-- Who is due a pose this frame. Gathered first and posed after, so a frame
	-- with more due than it can afford (POSE_FRAME_CAP) can choose who goes
	-- first.
	local due = self._due
	local dueCount = 0

	for hashId, entity in self.entities do
		local currentPos = entity.position
		local targetPos = entity.targetPosition

		-- The position advances every frame whatever the LOD: it is a handful of
		-- arithmetic, and letting it lag would make distant NPCs lurch when they
		-- are finally posed.
		--
		-- Lerp across the measured gap between the last two updates. Alpha holds
		-- at 1 once the leg is complete, so a late packet leaves the NPC waiting
		-- at the last known position rather than overshooting past it.
		local alpha = math.clamp((now - entity.interpStart) / entity.interpInterval, 0, 1)
		entity.position = entity.prevPosition:Lerp(targetPos, alpha)
		local newPos = entity.position

		-- Its model still waiting in the spawn queue: only the position moves on.
		-- The same while it is lifted out of the cutscene's shots (_BuildModel):
		-- left as it was built until it comes down
		if not entity.render or not entity.render.OnMove or entity.lift then
			continue
		end

		-- Time since this NPC was last posed, so an update that skips frames
		-- covers the whole gap rather than a single frame of it
		entity.lodAccum = (entity.lodAccum or 0) + dt

		local toCamera = newPos - cameraPos
		local cameraDistSq = toCamera.X * toCamera.X
			+ toCamera.Y * toCamera.Y
			+ toCamera.Z * toCamera.Z
		-- For the renderer's own distance rules (the gait's limbs)
		entity.cameraDistSq = cameraDistSq

		-- On screen: in front of the camera and inside its view, or so close a
		-- turn would bring it in
		local onScreen = true
		if viewCos and cameraDistSq > POSE_ALWAYS_NEAR * POSE_ALWAYS_NEAR then
			local along = toCamera.X * cameraLook.X + toCamera.Y * cameraLook.Y + toCamera.Z * cameraLook.Z
			onScreen = along > 0 and along * along >= viewCosSq * cameraDistSq
		end

		local interval
		if entity.render.AlwaysAnimate then
			-- Shown in full wherever it is (a boss): posed every frame
			interval = 0
		elseif not onScreen then
			interval = POSE_HIDDEN_INTERVAL * poseScale
		elseif cameraDistSq > LOD_MID_DISTANCE * LOD_MID_DISTANCE then
			interval = POSE_FAR_INTERVAL * poseScale
		elseif cameraDistSq > LOD_NEAR_DISTANCE * LOD_NEAR_DISTANCE then
			interval = POSE_MID_INTERVAL * poseScale
		elseif cameraDistSq > LOD_CLOSE_DISTANCE * LOD_CLOSE_DISTANCE then
			interval = POSE_NEAR_INTERVAL * poseScale
		elseif cameraDistSq > POSE_UNSCALED * POSE_UNSCALED then
			interval = math.min(POSE_CLOSE_INTERVAL * poseScale, 1 / POSE_CLOSE_MIN_RATE)
		else
			interval = POSE_CLOSE_INTERVAL
		end

		-- Due when the interval is up, to the nearest frame: at 60 frames a
		-- second one due every 24th of a second is posed every third frame,
		-- and at 30 every other one
		if entity.lodAccum < interval - dt * 0.5 then
			continue
		end

		-- Posed from where it was last drawn rather than from last frame, so the
		-- facing slerp sees the real movement across the whole gap
		if not entity.lastPosedPosition then
			entity.lastPosedPosition = currentPos
		end

		-- How many of its own intervals it has waited, for who goes first -- and
		-- one posed every frame always first
		entity.poseUrgency = if interval > 0 then entity.lodAccum / interval else math.huge

		dueCount += 1
		due[dueCount] = entity
	end

	-- The tail left by a bigger frame, so the sort sees only this one's
	for index = dueCount + 1, #due do
		due[index] = nil
	end

	-- More due than one frame can pose: the most overdue first. For the same
	-- wait that is the nearer ones, whose intervals are shortest -- the ones a
	-- turn of the camera has just brought into view -- and whoever is put off
	-- is further overdue next frame, so nobody is put off for long.
	if dueCount > 1 and dueCount * (self._moveCost + self._bulkCost) > POSE_FRAME_CAP then
		table.sort(due, moreOverdue)
	end

	local closeSq = POSE_UNSCALED * POSE_UNSCALED
	local bulkCost = self._bulkCost
	local poseStart = os.clock()
	local posed = 0

	for index = 1, dueCount do
		local entity = due[index]

		-- Out of POSE_FRAME_CAP, counting what moving them all will take: the
		-- rest wait a frame, keeping the time they have waited. Never one
		-- inside POSE_UNSCALED, one shown in full wherever it is
		-- (AlwaysAnimate), or the first.
		if posed > 0
			and entity.cameraDistSq > closeSq
			and not entity.render.AlwaysAnimate
			and os.clock() - poseStart + bulkCount * bulkCost >= POSE_FRAME_CAP
		then
			continue
		end

		local newPos = entity.position
		local moveStart = if PROFILING then os.clock() else 0
		-- The time since its last pose as the world has it: less of it in slow
		-- motion (worldClock), so it walks, swings and flinches slowed -- what
		-- it is drawn following, the server's point, is slowed there already
		local worldTime = entity.lodAccum * worldClock.scale()
		local part, cframe = entity.render:OnMove(entity.lastPosedPosition, newPos, worldTime, entity)
		if PROFILING then
			local kind = entity.name or "?"
			moveTime[kind] = (moveTime[kind] or 0) + (os.clock() - moveStart)
			moveCalls[kind] = (moveCalls[kind] or 0) + 1
		end

		entity.lastPosedPosition = newPos
		entity.lodAccum = 0
		posed += 1

		if part and cframe then
			bulkCount += 1
			parts[bulkCount] = part
			cframes[bulkCount] = cframe
		end
	end

	-- What a pose has been costing, for next frame's cap
	if posed > 0 then
		self._moveCost += ((os.clock() - poseStart) / posed - self._moveCost) * POSE_COST_EASE
	end

	if bulkCount > 0 then
		-- BulkMoveTo reads the whole array, so trim the tail left by a larger
		-- previous frame rather than moving stale parts to stale CFrames.
		for i = bulkCount + 1, #parts do
			parts[i] = nil
			cframes[i] = nil
		end

		-- FireCFrameChanged skips the per-part Changed signals; nothing listens
		-- to those on NPC parts, and they are the bulk of the saving.
		local moveStart = os.clock()
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		local moveSpent = os.clock() - moveStart

		-- And what moving one costs, for the same
		self._bulkCost += (moveSpent / bulkCount - self._bulkCost) * POSE_COST_EASE

		if PROFILING then
			Profiler.addInner("NPC.Update > BulkMoveTo", moveSpent, bulkCount)
		end
	end

	-- Over POSE_BUDGET: stretch the intervals as far as it takes to fit, if
	-- the cost falls with them as it should; under it, ease them back
	local spent = os.clock() - now
	local want = math.clamp(poseScale * spent / POSE_BUDGET, 1, POSE_SCALE_MAX)
	self._poseScale = poseScale + (want - poseScale) * POSE_SCALE_EASE

	if PROFILING then
		-- What each part of OnMove took, over every zombie posed this frame
		BaseRenderer.FlushProfile()

		for kind, spent in moveTime do
			if spent > 0 then
				local label = moveLabels[kind]
				if not label then
					label = "NPC.Update > OnMove " .. kind
					moveLabels[kind] = label
				end
				Profiler.addInner(label, spent, moveCalls[kind])
				moveTime[kind] = 0
				moveCalls[kind] = 0
			end
		end
	end
end

function NPCSystem.new()
	local self = setmetatable({}, NPCSystem)

	self.remotes = self:_GetRemotes()
	self.entities = {} :: EntityHashmap
	-- Scratch arrays for the per-frame BulkMoveTo
	self._bulkParts = {}
	self._bulkCFrames = {}
	-- Scratch for the profiler's OnMove timings, by kind of zombie
	self._moveTime = {}
	self._moveCalls = {}
	-- How far the pose intervals are stretched to keep posing in budget
	-- (POSE_BUDGET); 1 is not at all
	self._poseScale = 1
	-- Zombies due a pose this frame (scratch), and what one pose has been
	-- costing -- its OnMove, and its share of the BulkMoveTo -- for
	-- POSE_FRAME_CAP
	self._due = {}
	self._moveCost = 0
	self._bulkCost = 0
	-- Zombies whose models are still to be built, oldest first, and where the
	-- next one to build is (_BuildQueued)
	self._buildQueue = {}
	self._buildHead = 1
	self.renderAssetDirectory = ReplicatedStorage.Rigs
	self._updateConnection = nil

	return self
end

function NPCSystem:Start()
	self:_InitializeRemotes()

	-- Heartbeat, not RenderStepped: RenderStepped blocks the frame from being
	-- drawn until it returns, so several hundred NPCs of interpolation there sat
	-- directly in the render path. Heartbeat runs after physics and gates nothing.
	self._updateConnection = RunService.Heartbeat:Connect(Profiler.wrap("NPC.Update", function(dt)
		self:_Update(dt)
	end))
	-- The models of zombies just spawned, a few a frame
	self._buildConnection = RunService.Heartbeat:Connect(Profiler.wrap("NPC.Spawn", function()
		self:_BuildQueued()
	end))
	-- The Cutscene place's first zombies, lifted out of its shots, brought down
	-- with its props (_moveLifted)
	self._liftConnection = propLift.changed:Connect(function(delta: Vector3)
		self:_moveLifted(delta)
	end)

	self.remotes[NetworkRemotes.RequestInitialSync]:FireServer()
end

function NPCSystem:Stop()
	if self._updateConnection then
		self._updateConnection:Disconnect()
		self._updateConnection = nil
	end
	if self._buildConnection then
		self._buildConnection:Disconnect()
		self._buildConnection = nil
	end
	if self._liftConnection then
		self._liftConnection:Disconnect()
		self._liftConnection = nil
	end
end

function NPCSystem:Destroy()
	self:Stop()
	table.clear(self._buildQueue)
	self._buildHead = 1
	for _, entity in self.entities do
		if entity.render and entity.render.OnDespawn then
			entity.render:OnDespawn()
		elseif entity.model then
			entity.model:Destroy()
		end
	end

	self.entities = {}
end

return NPCSystem
