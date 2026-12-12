--!nonstrict

-- << Services >> --
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

-- << Imports >> --
local NetworkSettings = shared("NetworkSettings")
local Signal = shared("Signal")
local NetworkIdPool = shared("NetworkIdPool")
local NetworkSync = shared("NetworkSync")
local Jecs = shared("Jecs")
local EnemyCombatConfig = shared("EnemyCombatConfig")
local Observers = shared("Observers")
local npcCollision = shared("npcCollision")
local worldClock = shared("worldClock")

-- The debug profiler: each state's update is timed, under a name made once
-- per state
local PROFILING = Profiler.enabled
local stateLabels = {}
local stateTime = {}
local stateCalls = {}

--[=[
	Squared horizontal distance from a point to the nearest point on a part,
	given as its box: its CFrame and half its size.

	To the nearest point on it, not to its centre: a fence is a long thin wall,
	and a zombie standing against the middle of one is inches from it but a long
	way from where a centre-to-centre check would put it -- so it would press
	into the wall forever, never in range to break it. Clamping into the part's
	own space handles a rotated one for free.

	Horizontal for the same reason every other distance here is: server NPCs
	never leave the height they spawned at.

	Squared, because the callers only ever compare it.

	The box rather than the part, so the tank and the defences -- anchored,
	never moving -- are read off the engine once, when they appear, and not
	again by every NPC on every tick (_BoxOf).
]=]
local function flatDistanceSquaredToBox(fromPos: Vector3, cframe: CFrame, half: Vector3): number
	local inPart = cframe:PointToObjectSpace(fromPos)

	local closest = cframe * Vector3.new(
		math.clamp(inPart.X, -half.X, half.X),
		math.clamp(inPart.Y, -half.Y, half.Y),
		math.clamp(inPart.Z, -half.Z, half.Z)
	)

	local dx = closest.X - fromPos.X
	local dz = closest.Z - fromPos.Z
	return dx * dx + dz * dz
end

-- << Class >> --
local NPCSystem = {}
NPCSystem.__index = NPCSystem

-- << Constants >> --
local FLUSH_RATE = NetworkSettings.FLUSH_RATE
local POSITION_QUANTIZATION_SCALAR = NetworkSettings.POSITION_QUANTIZATION_SCALAR

-- The state machine runs at its own rate rather than once per Heartbeat. At 6
-- studs/s a 60Hz step moves an NPC a tenth of a stud, so most of that work is
-- wasted precision. Everything slows together -- the same distance is covered in
-- fewer, larger steps -- so movement speed, separation and the collision check
-- are all unchanged in behaviour, and the network flush is already 20Hz.
local STATE_TICK_RATE = 30
local STATE_TICK_INTERVAL = 1 / STATE_TICK_RATE

-- A tick is not run whole on the frame it falls due: its NPCs are spread over
-- the frames until the next one (_BeginPass, _RunPass). At 60 frames a second
-- that is half the horde on one frame and half on the next, where it used to be
-- all of it on one frame and none on the other -- the same work a second,
-- without the hitch every other frame. How many frames that is comes from the
-- frame time, smoothed by this share a frame so one slow frame does not set it.
local FRAME_TIME_EASE = 0.1

-- Attack range for an NPC created without one. Melee: close enough that it has
-- to be standing over its target. Anything that fights from further off says so
-- with a Range attribute on its Configuration.
local DEFAULT_ATTACK_RANGE = 3

-- Damage per attack for an NPC created without one. The value Attack used to
-- hardcode for every enemy in the game, before the Damage attribute was wired
-- through -- so an enemy whose Configuration says nothing is unchanged.
local DEFAULT_ATTACK_DAMAGE = 1

-- The tag BarracksService puts on a placed defence. Duplicated as a string
-- rather than required from there, because BarracksService requires NPCService
-- to hand its towers a system to shoot at -- reaching back the other way would
-- close the loop. This side only ever reads the tag.
local PLACED_DEFENCE_TAG = "PlacedDefence"

-- A trap's Defence attribute (BarracksService's canonical name). Zombies never
-- target one -- see the defence list below.
local TRAP_NAME = "Trap"

-- Once per bad Type rather than once per zombie: a wave is several hundred, and
-- one typo would otherwise be several hundred identical lines a night.
local warnedUnknownType = {}

-- The tag on the petrol tank's marker in the world. Same tag the client watches
-- to build the tank model on it.
local PETROL_TANK_TAG = "PetrolTankModel"

-- A hitch would otherwise hand the states one enormous dt and teleport the wave
-- forward, skipping the ground the collision ray needed to see.
local MAX_STATE_STEP = 0.25

-- How close two NPCs may get before they push apart. Roughly a body width.
local SEPARATION_RADIUS = 4
-- Grid cells are the separation radius, so a lookup only ever touches the 3x3
-- block of cells around an NPC.
local GRID_CELL_SIZE = SEPARATION_RADIUS



-- << Constructor >> --
function NPCSystem.new()






	local self = setmetatable({}, NPCSystem)

	self._world = Jecs.World.new()

	-- Jecs components (ids)
	self._components = {
		Transform = self._world:component(),
		Velocity = self._world:component(),
		Target = self._world:component(),
		RenderIndex = self._world:component(),
		Speed = self._world:component(),
		NPCType = self._world:component(),
		StateMachine = self._world:component(),
		NPCData = self._world:component(),
		NPCReplicationData = self._world:component(),
	}

	self._lastNetworkFlush = tick()

	-- Mapping between netId <-> entity
	self._entityByNetId = {} -- [netId] = entity
	self._netIdByEntity = {} -- [entity] = netId

	self._stateModules = {}
	self._stateMachine = {}
	self._transitioningEntities = {}

	self._networkReplicationPacket = {}

	self._heartbeatConnection = nil
	self._networkSync = NetworkSync.new(self)
	self._networkIdPool = NetworkIdPool.new()

	-- Spatial hash of NPC positions, rebuilt once per state-machine tick so
	-- separation checks stay local instead of comparing every pair.
	self._spatialGrid = {}

	-- NPCs held where they stand (CreateNPC, customData.held) until let go
	-- (ReleaseHeld): kept in Idle, and left out of every query, so nothing
	-- shoots at them meanwhile. The cutscene's first zombies, out a few
	-- seconds before it ends (NPCService:SpawnStart).
	self._held = {}

	-- Player characters, refreshed once per tick. Parallel arrays rather than a
	-- list of tables, so a refresh allocates nothing.
	self._characterModels = {}
	self._characterRoots = {}

	-- Parallel to the two above: whether that character is still alive. A body
	-- is kept in the lists, because the raycast filter still has to ignore it,
	-- but nothing chases it.
	self._characterAlive = {}

	-- character -> root, for the states to check in one lookup that the player
	-- they are holding on to is still someone worth chasing
	self._characterRootByModel = {}

	-- Where each root stood at the refresh: parallel to the lists above, and
	-- by character. Read once a tick, so the nearest-player search and the
	-- walk toward them are plain numbers rather than an engine read per NPC.
	self._characterX = {}
	self._characterZ = {}
	self._characterPosByModel = {}

	-- Counts state-machine ticks. States use it to spread per-NPC work that does
	-- not need doing every tick across several ticks instead.
	self._tick = 0

	-- Nobody alive to fight: every NPC only wanders (SetRoaming)
	self._roaming = false

	-- The tick under way (_BeginPass): the NPCs it updates, taken as it began,
	-- how far through them it has got, the step each is handed, and how many to
	-- update a frame so it is done as the next tick comes due
	self._passList = {}
	self._passCount = 0
	self._passIndex = 0
	self._passStep = 0
	self._passShare = 0

	-- The frame time, smoothed (FRAME_TIME_EASE)
	self._frameTime = 1 / 60

	-- Last movement direction per entity, written by the states as they move.
	-- Parallel number maps rather than Vector3s so the grid rebuild reads plain
	-- scalars. This is what neighbours align to.
	self._moveDirX = {}
	self._moveDirZ = {}

	-- Every placed defence in the world, as a set. Zombies attack whatever is in
	-- the way, so they need to be able to find these -- kept by tag rather than
	-- asked of BarracksService, which cannot be required from here.
	--
	-- A set rather than a list so removal is not a linear search: defences are
	-- destroyed one at a time as they are broken, and a wave being fought
	-- through a wall does that steadily.
	-- An array of records rather than a set of parts, and the position and radius
	-- are cached into them. Every chasing NPC scans this list several times a
	-- second, so what it costs per entry is multiplied by a few hundred: reading
	-- .Position and .Size off an instance per NPC per defence per scan is exactly
	-- the shape of the last thing that wrecked the frame rate here.
	--
	-- Safe to cache because a placed defence is anchored and never moves. One
	-- that could would have to re-register.
	-- What each NPC has fixed on, when that is a defence rather than a player.
	-- Held so the event only goes out when it changes, rather than on every tick
	-- the NPC keeps walking at the same tower.
	self._focus = {}

	-- The part every enemy is ultimately coming for. One in the world, so a single
	-- reference rather than a list.
	self._tankPart = nil
	-- And its box, read once: it is anchored and never moves (_BoxOf)
	self._tankCFrame = nil
	self._tankHalf = nil
	Observers.observeTag(PETROL_TANK_TAG, function(model)
		local part = if model:IsA("BasePart")
			then model
			else model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)

		if not part then
			warn(("[NPC][S] the %s has no BasePart -- nothing will come for it")
				:format(PETROL_TANK_TAG))
			return
		end

		self._tankPart = part
		self._tankCFrame = part.CFrame
		self._tankHalf = part.Size * 0.5

		return function()
			if self._tankPart == part then
				self._tankPart = nil
				self._tankCFrame = nil
				self._tankHalf = nil
			end
		end
	end)

	self._defenceList = {}
	self._defenceSlot = {} -- part -> its index, so removal is not a search

	Observers.observeTag(PLACED_DEFENCE_TAG, function(part)
		if not part:IsA("BasePart") then
			return
		end

		local list = self._defenceList
		local cframe = part.CFrame
		local size = part.Size

		table.insert(list, {
			part = part,
			x = cframe.X,
			z = cframe.Z,
			-- Half the diagonal: nothing on the part can be further from its
			-- centre than this, which is what makes the cheap reject below sound
			radius = size.Magnitude * 0.5,

			-- Its box, for the exact distance to its nearest face, so measuring
			-- never has to ask the part again (flatDistanceSquaredToBox)
			cframe = cframe,
			half = size * 0.5,

			-- How far this defence itself reaches. A zombie inside it is being
			-- shot at, and turns on the thing shooting it.
			--
			-- Cached with the rest: a placed part's Range is written once at
			-- placement and never changes, since upgrading builds a new part
			-- rather than retuning this one. A defence that could be retuned in
			-- place would have to re-register.
			range = part:GetAttribute("Range") or 0,

			-- A trap is not something a zombie goes for. Its Range is the radius
			-- it goes off in, not one it shoots across, and it has no hitpoints
			-- to break -- picked as a target, it was dropped again the next tick
			-- and picked again on the next scan, the zombie flicking between
			-- facing it and facing where it was going.
			ignored = part:GetAttribute("Defence") == TRAP_NAME,
		})
		self._defenceSlot[part] = #list

		return function()
			local slot = self._defenceSlot[part]
			if not slot then
				return
			end

			-- Swap-remove: the order of the list means nothing, and defences come
			-- out of it one at a time as the wave breaks them
			local last = #list
			local moved = list[last]
			list[slot] = moved
			list[last] = nil

			self._defenceSlot[part] = nil
			if moved and moved.part ~= part then
				self._defenceSlot[moved.part] = slot
			end
		end
	end)

	self._networkSync:OnRequestInitialSync(function(player: Player)
		local res = {}

		for netId, entity in pairs(self._entityByNetId) do
			if not self._world:contains(entity) then
				continue
			end

			local npcType = self._world:get(entity, self._components.NPCType)
			local renderIndex = self._world:get(entity, self._components.RenderIndex)
			local cframe = self._world:get(entity, self._components.Transform)
			local npcData = self._world:get(entity, self._components.NPCData)
			table.insert(res, {
				networkId = netId,
				npcType = npcType,
				renderIndex = renderIndex,
				position = cframe.Position,
				state = self._stateMachine[entity].currentState,

				-- Carried here as well as on the spawn event, so a player who
				-- joins mid-night animates the NPCs already fighting at the same
				-- cadence as everyone who watched them spawn
				fireRate = npcData and npcData.fireRate or EnemyCombatConfig.DefaultFireRate,
			})
		end

		self._networkSync:PerformInitialSync(player, res)
	end)

	self.EnemyDefeated = Signal.new()

	return self
end

-- << Public API >> --
-- All external code should use netId only.

local function getRandomElement(tbl)
	local count = 0
	for _ in pairs(tbl) do
		count = count + 1
	end

	local rand = math.random(1, count)

	local i = 0
	for k, v in pairs(tbl) do
		i = i + 1
		if i == rand then
			return v
		end
	end
	return
end

function NPCSystem:CreateNPC(npcType: string, renderIndex: string, position: Vector3, config, agentParams, att, graph, canDoTasks)
	config = config or {}
	-- Allocate network id (used ONLY for networking / external refs)
	local netId = self._networkIdPool:allocate()
	if not netId then
		warn("[NPC][S] CreateNPC: network id pool exhausted")
		return nil
	end
	-- Create ECS entity (internal id, unrelated to netId)
	local entity = self._world:entity()
	local stateModule = self._stateModules[npcType]
	if not stateModule then
		warn(("[NPC][S] CreateNPC: no state module '%s'"):format(tostring(npcType)))
		self._networkIdPool:free(netId)
		return nil
	end
	-- Basic components
	local comps = self._components
	self._world:set(entity, comps.RenderIndex, renderIndex)

	-- Spawns facing the oil tank, flat. The angle goes out with the spawn so
	-- every client starts it facing the same way; it holds that facing while
	-- it rises out of the ground, since Idle never turns it.
	local spawnYaw = nil
	local tankPart = self._tankPart
	if tankPart then
		local toTank = tankPart.Position - position
		if toTank.X * toTank.X + toTank.Z * toTank.Z > 1e-6 then
			-- CFrame.Angles(0, yaw, 0) looks along (-sin yaw, 0, -cos yaw)
			spawnYaw = math.atan2(-toTank.X, -toTank.Z)
		end
	end
	self._world:set(entity, comps.Transform, if spawnYaw
		then CFrame.new(position) * CFrame.Angles(0, spawnYaw, 0)
		else CFrame.new(position))
	self._world:set(entity, comps.Velocity, Vector3.zero)
	self._world:set(entity, comps.Speed, config.speed or 16)
	self._world:set(entity, comps.NPCType, npcType)
	-- Per-NPC data (clone so we don't share tables)
	local baseData = config.customData or {}
	local npcData = {}
	for k, v in pairs(baseData) do
		npcData[k] = v
	end
	if type(npcData.health) ~= "number" then
		npcData.health = 100
	end
	-- How close this NPC has to be before it attacks. A melee enemy walks right
	-- up to its target; a ranged one stops short and hits from where it stands,
	-- so this is the whole difference between the two.
	--
	-- Normalised here rather than at each caller, so every state can read it as
	-- a number. Falls back to the melee range the states used to hardcode, which
	-- is what an enemy whose Configuration says nothing should still behave as.
	if type(npcData.range) ~= "number" then
		npcData.range = DEFAULT_ATTACK_RANGE
	end
	-- What one of its attacks takes off a player. Per hit, not per second.
	-- Normalised because Attack now reads it directly rather than using a
	-- constant of its own -- a Configuration missing Damage would otherwise
	-- reach TakeDamage as nil and throw on the first swing of the night.
	if type(npcData.damage) ~= "number" then
		npcData.damage = DEFAULT_ATTACK_DAMAGE
	end
	-- What this one drops when it dies. Zero for an enemy whose Configuration
	-- says nothing, which is simply worth nothing.
	if type(npcData.reward) ~= "number" then
		npcData.reward = 0
	end

	-- What this one is for. Checked against the known types rather than taken on
	-- trust: a Type nobody recognises is a typo in a Configuration, and left
	-- alone it would read as "not a bomber" everywhere and quietly behave like a
	-- generalist for the whole game.
	if npcData.kind ~= nil and EnemyCombatConfig.Types[npcData.kind] == nil then
		if not warnedUnknownType[npcData.kind] then
			warnedUnknownType[npcData.kind] = true
			warn(("[NPC][S] enemy Type '%s' is not one this understands -- treating it as %s")
				:format(tostring(npcData.kind), EnemyCombatConfig.DefaultType))
		end
		npcData.kind = nil
	end

	if npcData.kind == nil then
		npcData.kind = EnemyCombatConfig.DefaultType
	end

	-- Seconds between this NPC's attacks. An interval, not a frequency -- see
	-- EnemyCombatConfig. Normalised here so every state, and the spawn packet
	-- that carries it to the clients, can treat it as a positive number.
	--
	-- Floored as well as defaulted: a Configuration set to 0 would otherwise
	-- mean an attack every tick, which is a typo away from a zombie that kills
	-- a player instantly.
	if type(npcData.fireRate) ~= "number" or npcData.fireRate <= 0 then
		npcData.fireRate = EnemyCombatConfig.DefaultFireRate
	end
	npcData.fireRate = math.max(npcData.fireRate, EnemyCombatConfig.MinFireRate)
	-- Remembered so effects can work off the health an NPC started with rather
	-- than whatever is left of it
	npcData.maxHealth = npcData.maxHealth or npcData.health
	npcData.isDead = npcData.isDead or false
	npcData.spawnPosition = position -- Store spawn position for wandering
	npcData.pathGraph = graph
	npcData.currentAttachment = att
	npcData.canDoTasks = canDoTasks
	-- pathGraph is nil now that the per-map graph modules are gone, so guard it
	-- rather than indexing straight into it.
	local allowed = npcData.pathGraph and npcData.pathGraph[npcData.currentAttachment]
	if allowed and #allowed > 0 then
		npcData.nextAttachment = allowed[math.random(1, #allowed)]
	end

	self._world:set(entity, comps.NPCData, npcData)
	self._world:set(entity, comps.NPCReplicationData, {
		netId = netId,
		position = position,
		lastUpdate = tick(),
		target = nil,
	})

	local context = {
		entity = entity,
		world = self._world,
		npcSystem = self,
		npcData = npcData,
	}

	local states = stateModule.states
	local newStates = {}
	for name, stateClass in states do
		newStates[name] = stateClass.new(context)
	end
	-- Idle is only the wait while the clients play the rise out of the ground.
	-- One already out (the cutscene's start, standing) has none to wait for,
	-- so it starts walking at once -- unless it is held (customData.held, out
	-- before the cutscene ends): that one stands in Idle until let go
	-- (ReleaseHeld), and no query finds it meanwhile.
	local initialState = if npcData.standing and not npcData.held and newStates.Chase
		then "Chase"
		else stateModule.initialState
	self._stateMachine[entity] = {
		currentState = initialState,
		states = newStates,
		context = context,
		isTransitioning = false,
		queue = {},
	}
	self._entityByNetId[netId] = entity
	self._netIdByEntity[entity] = netId
	if npcData.held then
		self._held[entity] = true
	end

	self:_QueueStateTransition(entity, initialState, {})
	-- The fire rate rides along with the spawn: the client animates the attack
	-- and has to run it at the same cadence the server damages at, and the stats
	-- it comes from live in ServerStorage where no client can read them.
	-- Max health rides along too, so a client can draw this NPC's health bar
	-- before the first hit tells it anything. And the facing it spawns with,
	-- toward the oil tank (nil when the map has no tank).
	-- And how big to draw it (mini bosses and bosses: NPCService customData.scale).
	-- And, for one already out of the ground (the cutscene's start), that it
	-- is: no rise, no emerge
	self._networkSync:OnNPCSpawned(
		netId,
		npcType,
		renderIndex,
		position,
		npcData.fireRate,
		npcData.maxHealth,
		spawnYaw,
		npcData.scale,
		npcData.standing == true
	)
	-- And one already out (standing) is sent its state again, now that the
	-- clients know of it. The first went out as the state was entered, above --
	-- before the spawn, to clients with no such zombie yet, who drop it. One
	-- that rises gets its Chase once it is out; one standing had nothing after
	-- it to go by, and walked with its walk never started on the clients, arms
	-- hanging.
	if npcData.standing == true then
		self._networkSync:OnStateChanged(netId, self._stateMachine[entity].currentState)
	end
	return netId
end

function NPCSystem:DestroyNPC(netId: number)
	local entity = self._entityByNetId[netId]
	if not entity then
		-- Already destroyed or invalid; safe to ignore
		return
	end

	-- Or the entry outlives the NPC. Entity ids are recycled, so a stale one here
	-- would make the next NPC to take this id look like it was already fixed on
	-- the defence this one died at, and its first real focus would be swallowed
	-- as a no-change.
	self._focus[entity] = nil
	self._held[entity] = nil
	-- Nor a position still queued for it (_EnqueueReplicationUpdate): the
	-- flush would find no entity there and warn for it -- once for every
	-- zombie DestroyAll takes off together as the world is put back for the
	-- tutorial (the user, 12-09: a hundred "[NetworkSync] Entity has no
	-- replication data or netId" at the switch)
	self._networkReplicationPacket[entity] = nil

	-- Network cleanup
	self._networkSync:OnNPCRemoved(netId)

	-- Clear mappings + free id
	self._entityByNetId[netId] = nil
	self._netIdByEntity[entity] = nil
	self._moveDirX[entity] = nil
	self._moveDirZ[entity] = nil
	self._networkIdPool:free(netId)

	-- And out of the state machine, or every tick goes on running it: Death's
	-- update for every zombie killed all night, thousands a tick by the end of
	-- one, each still holding its states and data in memory. Entity ids come
	-- back with a new generation, so a later NPC never overwrites the entry --
	-- nothing but this ever clears it. A transition still queued for it finds
	-- nothing and is dropped.
	self._stateMachine[entity] = nil

	-- Delete entity from ECS world
	self._world:delete(entity)
end

--[=[
	How many NPCs are still alive: in the world, with health left, and not
	already marked dead. One that has died but is still playing out its death
	does not count -- it is no longer anything to fight. Second, how many of
	those are bosses (customData.boss).
]=]
function NPCSystem:CountAlive(): (number, number)
	local alive = 0
	local bosses = 0

	for _, entity in self._entityByNetId do
		if not self._world:contains(entity) then
			continue
		end

		local data = self._world:get(entity, self._components.NPCData)
		if data and (data.isDead or (type(data.health) == "number" and data.health <= 0)) then
			continue
		end

		alive += 1
		if data and data.boss then
			bosses += 1
		end
	end

	return alive, bosses
end

function NPCSystem:IsAlive(netId: number): boolean
	local entity = self._entityByNetId[netId]
	if not entity then
		return false
	end

	if not self._world:contains(entity) then
		-- Entity got deleted somehow, clean up
		self._entityByNetId[netId] = nil
		self._netIdByEntity[entity] = nil
		return false
	end

	local data = self._world:get(entity, self._components.NPCData)
	if not data or type(data.health) ~= "number" then
		return true
	end

	return data.health > 0 and not data.isDead
end

function NPCSystem:QueryInRange(basePos: Vector3, range: number)
	if not (basePos and typeof(basePos) == "Vector3") then
		warn("Invalid basePos provided to NPCSystem:QueryInRange")
		return {}
	end

	if not range or range <= 0 then
		warn("Invalid range provided to NPCSystem:QueryInRange")
		return {}
	end

	local mobs = {}
	local held = self._held

	for entityId: number, cframe: CFrame in self._world:query(self._components.Transform) do
		if held[entityId] then
			continue
		end
		if (cframe.Position - basePos).Magnitude <= range then
			local netId = self._netIdByEntity[entityId]
			if not netId then
				continue
			end
			table.insert(mobs, netId)
		end
	end

	return mobs
end

--[=[
	Every NPC within `range` of `basePos`, measured on the ground plane.

	Y is deliberately ignored. A server NPC's Transform keeps the Y it spawned
	with -- movement only ever integrates a horizontal delta, and height is the
	client's business, worked out per frame from a ground raycast. So the server
	believes every zombie is floating at spawn-pad height, and a 3D distance to
	anything standing on a platform is off by the difference between the two.

	Returns net ids, in no particular order.
]=]
function NPCSystem:QueryInRangeFlat(basePos: Vector3, range: number): { number }
	if typeof(basePos) ~= "Vector3" or type(range) ~= "number" or range <= 0 then
		return {}
	end

	local found = {}
	local rangeSq = range * range
	local held = self._held

	for entityId: number, cframe: CFrame in self._world:query(self._components.Transform) do
		if held[entityId] then
			continue
		end
		local pos = cframe.Position
		local dx = pos.X - basePos.X
		local dz = pos.Z - basePos.Z

		if dx * dx + dz * dz <= rangeSq then
			local netId = self._netIdByEntity[entityId]
			if netId then
				table.insert(found, netId)
			end
		end
	end

	return found
end

--[=[
	The nearest NPC to `basePos` within `range`, on the ground plane.

	One pass. Callers that only want something to shoot at were building a list
	of every NPC in range and then asking for each one's position again to find
	the closest -- two walks and a table, several times a second per defence.
	The distances are already known here, so the nearest falls out for free.

	With `inner`, nothing nearer than that counts either: the nearest in the
	ring between the two -- what a mortar, which cannot drop a shell on what is
	right beside it, can shoot at.

	Returns the net id, or nil if the range is empty.
]=]
function NPCSystem:QueryNearestFlat(basePos: Vector3, range: number, inner: number?): number?
	if typeof(basePos) ~= "Vector3" or type(range) ~= "number" or range <= 0 then
		return nil
	end

	local best, bestDistance = nil, range * range
	local innerSq = if type(inner) == "number" and inner > 0 then inner * inner else 0
	local held = self._held

	for entityId: number, cframe: CFrame in self._world:query(self._components.Transform) do
		if held[entityId] then
			continue
		end
		local pos = cframe.Position
		local dx = pos.X - basePos.X
		local dz = pos.Z - basePos.Z
		local distance = dx * dx + dz * dz

		if distance <= bestDistance and distance >= innerSq then
			local netId = self._netIdByEntity[entityId]
			if netId then
				best, bestDistance = netId, distance
			end
		end
	end

	return best
end

--[=[
	Every NPC within `range` of `basePos`, with its position, on the ground
	plane.

	For callers that need to measure between the results rather than just
	against the centre -- chain lightning jumping from one zombie to the next.
	Fetching each position afterwards would be a second lookup per candidate,
	and the whole point of one pass is not doing that.
]=]
function NPCSystem:QueryInRangeDetailed(basePos: Vector3, range: number): { { id: number, position: Vector3 } }
	if typeof(basePos) ~= "Vector3" or type(range) ~= "number" or range <= 0 then
		return {}
	end

	local found = {}
	local rangeSq = range * range
	local held = self._held

	for entityId: number, cframe: CFrame in self._world:query(self._components.Transform) do
		if held[entityId] then
			continue
		end
		local pos = cframe.Position
		local dx = pos.X - basePos.X
		local dz = pos.Z - basePos.Z

		if dx * dx + dz * dz <= rangeSq then
			local netId = self._netIdByEntity[entityId]
			if netId then
				table.insert(found, { id = netId, position = pos })
			end
		end
	end

	return found
end

--[=[
	The network id for an entity, or nil if it has none.

	The damage path is addressed by network id while the states work in entities,
	so anything that wants to hurt the NPC it is running on needs this to get
	from one to the other.
]=]
function NPCSystem:GetNetId(entity): number?
	return self._netIdByEntity[entity]
end

-- `source` says where the hit came from when that changes how it looks on
-- the clients (EnemyCombatConfig.SunDamageSource); nil for an ordinary hit.
-- `killer` is the UserId of the player owed the kill if this is the hit that
-- kills it -- whoever fired the gun, or placed the defence, that dealt it
-- (KillsService) -- and nil for a death nobody is owed: the sun, a bomber
-- going off.
function NPCSystem:RegisterDamage(netId: number, damage: number, source: string?, killer: number?)
	local entity = self._entityByNetId[netId]
	if not entity then
		return
	end

	if not self._world:contains(entity) then
		self._entityByNetId[netId] = nil
		self._netIdByEntity[entity] = nil
		return
	end

	local comps = self._components
	local data = self._world:get(entity, comps.NPCData) or {}

	if type(data.health) ~= "number" then
		data.health = 100
	end

	if data.isDead or data.health <= 0 then
		return
	end

	damage = tonumber(damage) or 0
	if damage <= 0 then
		return
	end

	local oldHealth = data.health
	local newHealth = math.max(0, oldHealth - damage)
	data.health = newHealth

	-- The hit's full damage, for the clients' damage numbers. Health stops at
	-- zero, so the difference in health would cut a killing blow short; this is
	-- what was actually dealt. Sent with the update below, one per hit.
	data.lastDamage = damage
	-- And where it came from, set (or cleared) on every hit so it always
	-- describes this one
	data.lastDamageSource = source

	self._world:set(entity, comps.NPCData, data)
	self._networkSync:OnCustomDataChanged(netId, data)

	if newHealth <= 0 then
		data.isDead = true
		local cframe = self._world:get(entity, self._components.Transform)
		local npcType = self._world:get(entity, self._components.NPCType)
		self._world:set(entity, comps.NPCData, data)

		-- Enter Death so the state stops running Chase/Attack logic and the
		-- clients get a StateChanged to play the defeat animation on, during the
		-- half second before the entity is destroyed.
		self:RequestStateChange(entity, "Death")

		local idCopy = netId
		local reward = data.reward or 0

		task.delay(0.5, function()
			self.EnemyDefeated:Fire(idCopy, {
				CFrame = cframe,
				Type = npcType,
				Reward = reward,
				-- Who dealt the killing blow, as a UserId: nil when nobody did
				KillerId = killer,
			})

			self:DestroyNPC(idCopy)
		end)
	end
end

function NPCSystem:QueryPosition(netId: number): Vector3?
	local entity = self._entityByNetId[netId]
	if not entity then
		return nil
	end

	if not self._world:contains(entity) then
		self._entityByNetId[netId] = nil
		self._netIdByEntity[entity] = nil
		return nil
	end

	local cframe = self._world:get(entity, self._components.Transform)
	if typeof(cframe) ~= "CFrame" then
		return nil
	end

	return cframe.Position
end

function NPCSystem:GetWorld()
	return self._world
end

function NPCSystem:GetComponents()
	return self._components
end

function NPCSystem:GetEntity(netId: number)
	return self._entityByNetId[netId]
end

function NPCSystem:RequestStateChange(entity, newState, ...)
	self:_QueueStateTransition(entity, newState, ...)
end

--[=[
	Lets every held NPC go (CreateNPC, customData.held): each leaves Idle for
	Chase at its next step, and the queries find it from then on.
]=]
function NPCSystem:ReleaseHeld()
	for entity in self._held do
		local machine = self._stateMachine[entity]
		if machine then
			machine.context.npcData.held = nil
		end
	end
	table.clear(self._held)
end

--[=[
	Every NPC taken off the field at once, with no death played and nothing
	dropped: the cutscene's zombies, as the world is put back for the
	tutorial under the black (NPCService:ResetForTutorial).
]=]
function NPCSystem:DestroyAll()
	local ids = {}
	for netId in self._entityByNetId do
		table.insert(ids, netId)
	end
	for _, netId in ids do
		self:DestroyNPC(netId)
	end
	table.clear(self._held)
end

function NPCSystem:_EnqueueReplicationUpdate(entity, position: Vector3)
	if not entity or not position then
		return
	end
	-- Nor for an NPC already taken off (DestroyNPC): the flush would find no
	-- replication data for it and warn ("[NetworkSync] Entity has no
	-- replication data or netId", live on the cutscene place, 12-09)
	if not self._netIdByEntity[entity] then
		return
	end

	-- Quantize for transmission. Only X and Z travel: the client owns Y from the
	-- spawn position onward, so the Y slot is left at zero and never read.
	self._networkReplicationPacket[entity] = Vector3int16.new(
		math.floor(POSITION_QUANTIZATION_SCALAR * position.X + 0.5),
		0,
		math.floor(POSITION_QUANTIZATION_SCALAR * position.Z + 0.5)
	)
end

-- << Private State Machine / Systems >> --

function NPCSystem:_LoadStateModules()
	local StateModules = script.Parent.Parent.states
	for _, module in StateModules:GetChildren() do
		if module:IsA("ModuleScript") then
			self._stateModules[module.Name] = require(module)
		end
	end
end

function NPCSystem:_QueueStateTransition(entity, newState, ...)
	local stateMachine = self._stateMachine[entity]

	if stateMachine then
		table.insert(stateMachine.queue, {
			entity = entity,
			newState = newState,
			params = { ... },
		})

		if not stateMachine.isTransitioning then
			stateMachine.isTransitioning = true
			self:_ProcessStateQueue(stateMachine)
		end
	end
end

function NPCSystem:_ProcessStateQueue(stateMachine)
	while #stateMachine.queue > 0 do
		local transition = table.remove(stateMachine.queue, 1)
		self:_ExecuteStateTransition(stateMachine, transition)
	end
	stateMachine.isTransitioning = false
end

local warnedMissingState = {}

function NPCSystem:_ExecuteStateTransition(stateMachine, transition)
	local oldState = stateMachine.currentState

	-- A state name with no registered module would otherwise nil-index below and
	-- throw every frame. Bail before running exit, so a rejected transition does
	-- not tear down a state the NPC is in fact staying in.
	local newState = stateMachine.states[transition.newState]
	if not newState then
		if not warnedMissingState[transition.newState] then
			warnedMissingState[transition.newState] = true
			warn(("[NPC][S] no state module registered for '%s' -- staying in '%s'")
				:format(tostring(transition.newState), tostring(oldState)))
		end
		return
	end

	if stateMachine.states[oldState] and stateMachine.states[oldState].exit then
		stateMachine.states[oldState]:exit(stateMachine.context, transition.entity, self._world)
	end

	stateMachine.currentState = transition.newState
	if newState.enter then
		newState:enter(
			stateMachine.context,
			transition.entity,
			self._world,
			table.unpack(transition.params)
		)
	end

	-- notify network of state change
	local netId = self._netIdByEntity[transition.entity]
	if netId then
		self._networkSync:OnStateChanged(netId, transition.newState)
	end
end

-- Rebuilds the spatial hash from every NPC's current Transform. Cells are
-- nested tables (grid[cx][cz]) rather than string keys, so a tick does not
-- allocate several hundred strings.
function NPCSystem:_RebuildSpatialGrid()
	local grid = self._spatialGrid

	-- Reset the counts rather than clearing the arrays: the slots past `count`
	-- are simply never read, so the storage is reused tick after tick.
	for _, column in grid do
		for _, cell in column do
			cell.count = 0
		end
	end

	for entity, cframe in self._world:query(self._components.Transform) do
		local pos = cframe.Position
		local cx = math.floor(pos.X / GRID_CELL_SIZE)
		local cz = math.floor(pos.Z / GRID_CELL_SIZE)

		local column = grid[cx]
		if not column then
			column = {}
			grid[cx] = column
		end

		local cell = column[cz]
		if not cell then
			-- Parallel arrays rather than a list of {entity, position} tables:
			-- one table per NPC per tick was hundreds of allocations a frame.
			-- Positions are split into x/z components so nothing boxes a Vector3
			-- either, and separation only ever reads those two.
			cell = { entities = {}, x = {}, z = {}, dirX = {}, dirZ = {}, count = 0 }
			column[cz] = cell
		end

		local n = cell.count + 1
		cell.count = n
		cell.entities[n] = entity
		cell.x[n] = pos.X
		cell.z[n] = pos.Z
		cell.dirX[n] = self._moveDirX[entity] or 0
		cell.dirZ[n] = self._moveDirZ[entity] or 0
	end
end

--[=[
	Two steering vectors from one pass over the neighbours:

	separation -- pushes away from any NPC within SEPARATION_RADIUS, weighted so
	the closest shove hardest. Zero when nothing is nearby.

	alignment -- the averaged heading of every neighbour in the scanned cells
	(the boids alignment rule). Blending it in makes a crowd stream as a mass
	instead of jostling: neighbours stop cutting across each other because they
	agree on a direction. Zero when alone or when neighbours cancel out.

	Only the 3x3 block of cells around the position is scanned, so cost is
	proportional to local crowding rather than to the total NPC count.
]=]
function NPCSystem:ComputeSeparation(entity, pos: Vector3): (Vector3, Vector3)
	local grid = self._spatialGrid
	local cx = math.floor(pos.X / GRID_CELL_SIZE)
	local cz = math.floor(pos.Z / GRID_CELL_SIZE)

	local pushX, pushZ = 0, 0
	local alignX, alignZ = 0, 0
	local neighbours = 0

	for ox = -1, 1 do
		local column = grid[cx + ox]
		if not column then
			continue
		end

		for oz = -1, 1 do
			local cell = column[cz + oz]
			if not cell then
				continue
			end

			local entities, cellX, cellZ = cell.entities, cell.x, cell.z
			local dirX, dirZ = cell.dirX, cell.dirZ

			for i = 1, cell.count do
				if entities[i] == entity then
					continue
				end

				-- Every neighbour in the block contributes to alignment, even the
				-- ones outside the separation radius -- agreeing on a heading with
				-- the wider pack is the point.
				alignX += dirX[i]
				alignZ += dirZ[i]
				neighbours += 1

				local dx = pos.X - cellX[i]
				local dz = pos.Z - cellZ[i]
				local distSq = dx * dx + dz * dz

				if distSq >= SEPARATION_RADIUS * SEPARATION_RADIUS then
					continue
				end

				if distSq < 1e-6 then
					-- Exactly overlapping: shove apart along a fixed per-entity
					-- direction so the pair cannot stay locked together.
					local angle = (entity % 360) * (math.pi / 180)
					pushX += math.cos(angle)
					pushZ += math.sin(angle)
					continue
				end

				local dist = math.sqrt(distSq)
				local strength = 1 - dist / SEPARATION_RADIUS
				pushX += (dx / dist) * strength
				pushZ += (dz / dist) * strength
			end
		end
	end

	local separation = if pushX == 0 and pushZ == 0
		then Vector3.zero
		else Vector3.new(pushX, 0, pushZ)

	local alignment = Vector3.zero
	if neighbours > 0 then
		local magnitude = math.sqrt(alignX * alignX + alignZ * alignZ)
		-- Below this the pack has no consensus heading worth following
		if magnitude > 1e-3 then
			alignment = Vector3.new(alignX / magnitude, 0, alignZ / magnitude)
		end
	end

	return separation, alignment
end

--[=[
	Refreshes the cached player characters.

	Players:GetPlayers() allocates a fresh table on every call, so having each
	NPC's state ask for it was hundreds of throwaway tables per tick. Doing it
	once here costs one call regardless of how many NPCs are alive.
]=]
function NPCSystem:_RefreshCharacters()
	local models = self._characterModels
	local roots = self._characterRoots
	local alive = self._characterAlive
	local rootByModel = self._characterRootByModel
	local xs, zs = self._characterX, self._characterZ
	local posByModel = self._characterPosByModel

	table.clear(models)
	table.clear(roots)
	table.clear(alive)
	table.clear(rootByModel)
	table.clear(xs)
	table.clear(zs)
	table.clear(posByModel)

	for _, player in Players:GetPlayers() do
		local character = player.Character

		if character then
			-- PrimaryPart is what Roblox sets on a standard rig, but it is not
			-- guaranteed: a custom StarterCharacter arrives with whatever was
			-- saved in Studio, and one saved without a PrimaryPart would be
			-- skipped here and then chased by nothing for the whole round, while
			-- every zombie in the game walked at whoever was left.
			local root = character.PrimaryPart or character:FindFirstChild("HumanoidRootPart")

			if root and root:IsA("BasePart") then
				local index = #models + 1
				models[index] = character
				roots[index] = root

				local rootPos = root.Position
				xs[index] = rootPos.X
				zs[index] = rootPos.Z
				posByModel[character] = rootPos

				local humanoid = character:FindFirstChildOfClass("Humanoid")
				local isAlive = humanoid == nil or humanoid.Health > 0

				-- Standing in a safe zone (SafeZoneService), they are no target:
				-- not chased, not attacked, not caught in a blast. Still listed
				-- among the models, so the zombies' obstacle rays pass through
				-- them as through anyone else.
				local targetable = isAlive and player:GetAttribute("InSafeZone") ~= true

				alive[index] = targetable

				if targetable then
					rootByModel[character] = root
				end
			end
		end
	end

	-- Every NPC ray leaves the players out: handed the list here, once a tick,
	-- rather than by each ray as it is cast
	npcCollision.SetIgnored(models)
end

-- Records the direction an entity moved this tick, for neighbours to align to.
function NPCSystem:SetMoveDirection(entity, dirX: number, dirZ: number)
	self._moveDirX[entity] = dirX
	self._moveDirZ[entity] = dirZ
end

-- The cached character models, for callers that need them as a raycast filter.
-- Live array -- treat it as read-only.
function NPCSystem:GetCharacterModels(): { Model }
	return self._characterModels
end

--[=[
	Closest player character to a position, and how far away it is across the
	ground. Reads the per-tick cache, so it is just a loop over however many
	players are in the server.

	The distance is horizontal -- X and Z, never Y. Server NPCs keep the height
	they spawned at for their whole life, since the states only ever move them
	sideways and the height a client shows is that client's own ground ray. A
	spawn pad a few studs above the ground the players walk on would otherwise
	put a floor under every distance in the game, and an NPC standing right on
	top of someone would still read as being several studs from them.

	That gap is why the attack range used to be written as ten studs to make
	melee connect at all. With the distance flat, a range means what it says.

	Compared squared and rooted once, since this runs per NPC per tick.

	Returns nil when nobody has a character.
]=]
function NPCSystem:GetNearestCharacter(fromPos: Vector3): (Model?, number)
	local zs = self._characterZ
	local alive = self._characterAlive
	local fromX, fromZ = fromPos.X, fromPos.Z
	local nearest, nearestSquared = nil, math.huge

	-- Where each stood at this tick's refresh, not asked of the engine again
	-- for every NPC (_RefreshCharacters)
	for i, x in self._characterX do
		-- A body on the floor is not a target. Without this the wave keeps
		-- walking at whoever died and stands over the corpse.
		if not alive[i] then
			continue
		end

		local dx = x - fromX
		local dz = zs[i] - fromZ
		local squared = dx * dx + dz * dz

		if squared < nearestSquared then
			nearest = self._characterModels[i]
			nearestSquared = squared
		end
	end

	if not nearest then
		return nil, math.huge
	end

	return nearest, math.sqrt(nearestSquared)
end

--[=[
	The root of a character this NPC is holding on to, or nil if it is no longer
	worth holding -- gone from the game, respawned into a new model, or dead.

	One hash lookup, so a state can check the player it picked is still there on
	every tick while only re-picking once a second.
]=]
function NPCSystem:GetCharacterRoot(character: Model?): BasePart?
	if not character then
		return nil
	end

	return self._characterRootByModel[character]
end

--[=[
	Where a character's root stood at this tick's refresh, read without asking
	the engine again (_RefreshCharacters). Nil for one not in the lists.
]=]
function NPCSystem:GetCharacterPosition(character: Model): Vector3?
	return self._characterPosByModel[character]
end

--[=[
	Nearest placed defence to a position within `maxDistance`, and how far away
	it is. Nil when there is nothing that close.

	Measured to the nearest point on each part, horizontally -- see
	flatDistanceSquaredToBox.

	Callers are expected to throttle: this walks every defence in the world, and
	a wave is several hundred NPCs.
]=]
function NPCSystem:GetNearestDefence(fromPos: Vector3, maxDistance: number): (BasePart?, number)
	local nearest, nearestSquared = nil, maxDistance * maxDistance
	local fromX, fromZ = fromPos.X, fromPos.Z

	for _, record in self._defenceList do
		if record.ignored then
			continue
		end

		-- Cheap reject first, on cached scalars: no point on the part can be
		-- nearer than its centre distance less its radius, so anything further
		-- out than that cannot be in range and never touches the exact box
		-- maths. Most of the map is further out than that.
		local dx = record.x - fromX
		local dz = record.z - fromZ
		local bound = maxDistance + record.radius

		if dx * dx + dz * dz > bound * bound then
			continue
		end

		local part = record.part

		-- Destroyed parts are cleared by the tag observer, but a part can also be
		-- taken out of the world without losing its tag
		if part.Parent == nil then
			continue
		end

		local squared = flatDistanceSquaredToBox(fromPos, record.cframe, record.half)
		if squared < nearestSquared then
			nearest = part
			nearestSquared = squared
		end
	end

	if not nearest then
		return nil, math.huge
	end

	return nearest, math.sqrt(nearestSquared)
end

--[=[
	Every living character within `radius` of a point, measured flat on the
	ground the way GetNearestCharacter measures. For a blast, which hits
	everyone in it rather than the nearest.
]=]
function NPCSystem:GetCharactersInRadius(fromPos: Vector3, radius: number): { Model }
	local found = {}
	local radiusSquared = radius * radius

	for i, root in self._characterRoots do
		if not self._characterAlive[i] then
			continue
		end

		local rootPos = root.Position
		local dx = rootPos.X - fromPos.X
		local dz = rootPos.Z - fromPos.Z

		if dx * dx + dz * dz <= radiusSquared then
			table.insert(found, self._characterModels[i])
		end
	end

	return found
end

--[=[
	Every defence within `radius` of a point, measured to its nearest face the
	way GetNearestDefence measures, so a wide one is caught by its edge. For a
	blast, which hits all of them rather than the nearest.
]=]
function NPCSystem:GetDefencesInRadius(fromPos: Vector3, radius: number): { BasePart }
	local found = {}
	local radiusSquared = radius * radius
	local fromX, fromZ = fromPos.X, fromPos.Z

	for _, record in self._defenceList do
		local dx = record.x - fromX
		local dz = record.z - fromZ
		local bound = radius + record.radius

		if dx * dx + dz * dz > bound * bound then
			continue
		end

		local part = record.part
		if part.Parent == nil then
			continue
		end

		if flatDistanceSquaredToBox(fromPos, record.cframe, record.half) <= radiusSquared then
			table.insert(found, part)
		end
	end

	return found
end

--[=[
	Records what an NPC has fixed on, and tells the clients when it changes.

	Nil means it is back on the player, which the client works out for itself --
	so only defences are ever sent, and only on the tick they change.

	Both states call this every tick with whatever they are dealing with, so the
	comparison here is what keeps a wave of several hundred from sending an event
	each, thirty times a second, for as long as they are all on the same wall.
]=]
function NPCSystem:SetFocus(entity, target: Instance?)
	if self._focus[entity] == target then
		return
	end

	self._focus[entity] = target

	local netId = self._netIdByEntity[entity]
	if netId then
		self._networkSync:OnFocusChanged(netId, target)
	end
end

--[=[
	The nearest defence that is shooting at this position -- one whose own Range
	covers it -- or nil if nothing here is under fire.

	This is what makes a zombie turn on a tower. A defence that can reach it is
	one that is hurting it, so it stops going for the player and deals with that
	first; one it merely happens to walk past is not its problem.

	Defences with no range of their own are skipped entirely. A fence does not
	shoot, so nothing is ever provoked by one -- it gets hit only when it is
	physically in the way, which Chase handles separately.
]=]
function NPCSystem:GetThreateningDefence(fromPos: Vector3): (BasePart?, number)
	local nearest, nearestSquared = nil, math.huge
	local fromX, fromZ = fromPos.X, fromPos.Z

	for _, record in self._defenceList do
		local range = record.range
		if range <= 0 or record.ignored then
			continue
		end

		-- Same cheap reject as GetNearestDefence, against this defence's own
		-- range rather than a range passed in
		local dx = record.x - fromX
		local dz = record.z - fromZ
		local bound = range + record.radius

		if dx * dx + dz * dz > bound * bound then
			continue
		end

		local part = record.part
		if part.Parent == nil then
			continue
		end

		local squared = flatDistanceSquaredToBox(fromPos, record.cframe, record.half)
		if squared <= range * range and squared < nearestSquared then
			nearest = part
			nearestSquared = squared
		end
	end

	if not nearest then
		return nil, math.huge
	end

	return nearest, math.sqrt(nearestSquared)
end

--[=[
	How far a position is from one particular part, by the same measure
	GetNearestDefence ranks by -- to its nearest face, horizontally.

	An NPC that has already picked something to hit re-checks that one rather
	than searching again, so the two have to agree: measured any other way, a
	zombie could be in range to choose a wall and out of range to hit it, and
	stand there swinging at nothing.

	Any part, not only a defence -- the tank is asked about the same way.
]=]
function NPCSystem:GetPartDistance(fromPos: Vector3, part: BasePart): number
	local cframe, half = self:_BoxOf(part)
	return math.sqrt(flatDistanceSquaredToBox(fromPos, cframe, half))
end

--[=[
	Where a structure stands -- the tank, a defence -- from the same box
	GetPartDistance measures to, rather than asking the part every tick.
]=]
function NPCSystem:GetStructurePosition(part: BasePart): Vector3
	local cframe = self:_BoxOf(part)
	return cframe.Position
end

--[=[
	A part's box, its CFrame and half its size: as cached when it appeared for
	the tank and every placed defence, which are anchored and never move, or
	read off the part for anything else.
]=]
function NPCSystem:_BoxOf(part: BasePart): (CFrame, Vector3)
	if part == self._tankPart and self._tankCFrame then
		return self._tankCFrame, self._tankHalf
	end

	local slot = self._defenceSlot[part]
	local record = slot and self._defenceList[slot]
	if record then
		return record.cframe, record.half
	end

	return part.CFrame, part.Size * 0.5
end

--[=[
	The petrol tank, if there is one in the world yet.
]=]
function NPCSystem:GetTank(): BasePart?
	return self._tankPart
end

--[=[
	Whether a part is the tank rather than a defence.

	Asked because the two are damaged through completely different doors: a
	defence carries its own Hitpoints attribute, while the tank's health belongs
	to PetrolService.
]=]
function NPCSystem:IsTank(part: BasePart): boolean
	return self._tankPart ~= nil and part == self._tankPart
end

--[=[
	Whether every NPC only wanders: nobody in the server is alive to fight
	(GameplayService, through NPCService). Chase walks each one about instead
	of after anyone, and Attack lets go of whatever it was hitting, so nothing
	-- not the tank, not a defence -- is touched until it is set back.
]=]
function NPCSystem:SetRoaming(roaming: boolean)
	self._roaming = roaming
end

function NPCSystem:IsRoaming(): boolean
	return self._roaming
end


-- Number of state-machine ticks since startup, for work that is staggered
-- across ticks rather than run for every NPC every time.
function NPCSystem:GetTick(): number
	return self._tick
end

--[=[
	Starts a state-machine tick: refreshes what every NPC reads -- the players,
	the spatial grid -- and takes the list of NPCs to update. The updates
	themselves are spread over the frames until the next tick (_RunPass).
]=]
function NPCSystem:_BeginPass(step: number)
	self._tick += 1
	self:_RefreshCharacters()
	self:_RebuildSpatialGrid()

	-- Taken now rather than walked frame by frame: NPCs are added while a pass
	-- is under way, and a table that grows mid-walk cannot be picked up again
	-- where it was left. One made since waits for the next tick; one gone
	-- since is skipped.
	local list = self._passList
	local count = 0
	for entity in self._stateMachine do
		count += 1
		list[count] = entity
	end
	for index = count + 1, #list do
		list[index] = nil
	end

	self._passCount = count
	self._passIndex = 0
	self._passStep = step

	-- As many frames as the next tick is away at the current frame time, each
	-- taking an even share. Leaned toward fewer: finishing a frame early costs
	-- nothing, while a tick that comes due first has to catch up the rest at once.
	local frames = math.max(1, math.ceil(STATE_TICK_INTERVAL / self._frameTime - 0.1))
	self._passShare = math.ceil(count / frames)
end

--[=[
	Updates the pass's NPCs up to `upTo`, each by the step the pass began with.
	Every NPC still gets one update a tick, covering the same time as before --
	they just do not all get it on the same frame.
]=]
function NPCSystem:_RunPass(upTo: number)
	local list = self._passList
	local stateMachines = self._stateMachine
	local world = self._world
	local step = self._passStep

	for index = self._passIndex + 1, upTo do
		local entity = list[index]
		local sm = stateMachines[entity]
		-- Destroyed since the pass began, or in the middle of a transition
		if not sm or sm.isTransitioning then
			continue
		end

		local currentState = sm.states[sm.currentState]
		if currentState and currentState.update then
			local startedAt = if PROFILING then os.clock() else 0
			currentState:update(sm.context, entity, world, step)
			if PROFILING then
				local name = sm.currentState
				stateTime[name] = (stateTime[name] or 0) + (os.clock() - startedAt)
				stateCalls[name] = (stateCalls[name] or 0) + 1
			end
		end
	end

	self._passIndex = upTo

	if PROFILING then
		for name, spent in stateTime do
			if spent > 0 then
				local label = stateLabels[name]
				if not label then
					label = "NPC.Server > state " .. tostring(name)
					stateLabels[name] = label
				end
				Profiler.addInner(label, spent, stateCalls[name])
				stateTime[name] = 0
				stateCalls[name] = 0
			end
		end
	end
end

function NPCSystem:_FlushNetworkPacket()
	local packetCount = 0
	for _ in self._networkReplicationPacket do
		packetCount += 1
	end

	if packetCount == 0 then
	else
	end

	self._networkSync:OnFlushNetworkReplicationPacket(self._networkReplicationPacket)
	table.clear(self._networkReplicationPacket)
	self._lastNetworkFlush = tick()
end

function NPCSystem:Init()
	if self._heartbeatConnection then
		return
	end

	self:_LoadStateModules()

	self._stateAccumulator = 0

	self._heartbeatConnection = RunService.Heartbeat:Connect(Profiler.wrap("NPC.Server", function(dt)
		self._frameTime += (dt - self._frameTime) * FRAME_TIME_EASE
		self._stateAccumulator += dt

		if self._stateAccumulator >= STATE_TICK_INTERVAL then
			-- Whoever the last tick has not reached yet goes first -- the frames
			-- came slower than it was spread for -- so no NPC misses one
			if self._passIndex < self._passCount then
				self:_RunPass(self._passCount)
			end

			-- Hand the states the whole accumulated time, so they cover the same
			-- ground per second as before -- just in fewer, larger steps. Less of
			-- it with the world in slow motion (worldClock): walking, swinging
			-- and every timer of theirs slowed together, at the same ticks.
			local step = math.min(self._stateAccumulator, MAX_STATE_STEP) * worldClock.scale()
			self._stateAccumulator = 0
			self:_BeginPass(step)
		end

		-- This frame's share of the tick under way
		if self._passIndex < self._passCount then
			self:_RunPass(math.min(self._passIndex + self._passShare, self._passCount))
		end

		-- Replication keeps its own cadence, independent of the state rate
		if next(self._networkReplicationPacket) ~= nil and (tick() - self._lastNetworkFlush >= FLUSH_RATE) then
			self:_FlushNetworkPacket()
		end
	end))
end

function NPCSystem:Cleanup()
	for idCopy , v in self._entityByNetId do
		self:DestroyNPC(idCopy)
	end
end

--[=[
	Damages every live NPC. Unlike Cleanup this takes them through the normal
	death path -- Death state, EnemyDefeated, the delayed destroy -- so clients
	see them die rather than vanish.
]=]
function NPCSystem:DamageAll(damage: number)
	-- Snapshot the ids first: RegisterDamage can retire an entity, and mutating
	-- the map mid-iteration would skip entries.
	local netIds = {}
	for netId in self._entityByNetId do
		table.insert(netIds, netId)
	end

	for _, netId in netIds do
		self:RegisterDamage(netId, damage)
	end
end

--[=[
	Damages every live NPC by a random fraction of the health it spawned with,
	each one rolling separately so a wave does not drop in lockstep.

	The fraction is of maxHealth, not current health -- a percentage of what is
	left only ever approaches zero, so a wave would never actually finish dying.

	Returns how many NPCs were damaged, so a caller ticking this on a timer can
	tell when the wave is gone.
]=]
function NPCSystem:DamageAllPercent(minPercent: number, maxPercent: number): number
	local netIds = {}
	for netId in self._entityByNetId do
		table.insert(netIds, netId)
	end

	local damaged = 0

	for _, netId in netIds do
		local entity = self._entityByNetId[netId]
		if not entity or not self._world:contains(entity) then
			continue
		end

		local data = self._world:get(entity, self._components.NPCData)
		local health = data and data.health
		if type(health) ~= "number" or health <= 0 or data.isDead then
			continue
		end

		-- Fall back to current health for anything spawned before maxHealth was
		-- recorded, so an in-flight wave is not skipped.
		local baseHealth = data.maxHealth or health

		local percent = minPercent + math.random() * (maxPercent - minPercent)
		-- The sun: no flinch, and a tired death rather than a knock-down
		self:RegisterDamage(netId, baseHealth * percent, EnemyCombatConfig.SunDamageSource)
		damaged += 1
	end

	return damaged
end

function NPCSystem:Destroy()
	if self._heartbeatConnection then
		self._heartbeatConnection:Disconnect()
		self._heartbeatConnection = nil
	end

	self._networkSync:Destroy()

	-- Delete all entities we own
	for netId, entity in pairs(self._entityByNetId) do
		if self._world:contains(entity) then
			self._world:delete(entity)
		end
		self._networkIdPool:free(netId)
	end

	self._entityByNetId = {}
	self._netIdByEntity = {}
	self._stateQueue = {}
	self._transitioningEntities = {}
	self._stateModules = {}
end

-- The pieces of the update worth seeing apart, for the debug profiler. Inner:
-- they run inside NPC.Server, already measured as a whole. Separation runs
-- inside a state's update, so it is part of that state's time as well.
NPCSystem._RefreshCharacters = Profiler.wrapInner("NPC.Server > characters", NPCSystem._RefreshCharacters)
NPCSystem._RebuildSpatialGrid = Profiler.wrapInner("NPC.Server > spatial grid", NPCSystem._RebuildSpatialGrid)
NPCSystem.ComputeSeparation = Profiler.wrapInner("NPC.Server > separation", NPCSystem.ComputeSeparation)
NPCSystem._FlushNetworkPacket = Profiler.wrapInner("NPC.Server > network flush", NPCSystem._FlushNetworkPacket)
-- Called from the waves' own thread, outside the update
NPCSystem.CountAlive = Profiler.wrap("NPC.CountAlive", NPCSystem.CountAlive)

return NPCSystem
