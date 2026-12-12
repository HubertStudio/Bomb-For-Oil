--!nonstrict

local ServerStorage = game:GetService("ServerStorage")
local Profiler = shared("Profiler")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")


-- local BrainrotService = require(Server.systems.project.gameplay.brainrot.BrainrotService)

local toPlayer = shared("toPlayer")
local Signal = shared("Signal")
local Generator = shared("MineGenerator")
local Progress = shared("MineProgress")
local PetrolService = shared("PetrolService")
local BombTierConfig = shared("BombTierConfig")

local increaseTier = shared("increaseTier")
local increaseReload = shared("increaseReload")
local BombReloadConfig = shared("BombReloadConfig")
local bombDamage = shared("bombDamage")
local bombReload = shared("bombReload")
local bombZombies = shared("bombZombies")

-- Slack on the server's reload check, in seconds. Covers the wire, not the
-- cadence: a throw that took an unusually long time to arrive must not be
-- refused for it.
local THROW_GRACE = 0.2

-- How far from the thrower (a point 6 studs in front of them) a blast may be
-- and still dig, in studs, measured in 3D -- so a throw down into a deep part
-- of the pit counts its drop too
local DIG_RANGE = 70

-- Longest a thrower's hand is shown empty to everyone else after a throw.
-- The thrower says how long; this keeps a bad figure from hiding the bomb for
-- good.
local MAX_EMPTY_HAND = 10

-- The bombs themselves, for reading a thrown bomb's Damage back
local BOMB_ASSETS = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
BOMB_ASSETS = BOMB_ASSETS and BOMB_ASSETS:FindFirstChild("Bombs")
local Net = shared("Net")

local ns = Net.Server("Mine")
local dig = ns:Event("Dig")
local replicate = ns:Event("ReplicateBomb")
local runBomb = ns:Event("RunBomb")

-- The mine is built and carved by each client; the server only keeps the
-- numbers. The spec is in ReplicatedStorage.MineState (attributes and a Layers
-- folder), so a joining player builds the whole mine the moment they arrive.
-- The blasts stay here: a client that has finished loading says MineReady and
-- is sent MineHistory -- every blast so far, in order -- to carve its mine to
-- where everyone else's is. MineBlast then tells everyone each new one.
local MINE_STATE_NAME = "MineState"
local mineReady = ns:Event("MineReady")
local mineHistory = ns:Event("MineHistory")
local mineBlast = ns:Event("MineBlast")

-- The pit, in one place. Every one of these was written out a second and third
-- time further down -- the generator built the mine from one copy while the
-- petrol generator scattered pockets using another, and the two only had to
-- disagree once for pockets to land outside the walls.
-- (29.2 studs towards -X from 42.573 and 1 lower, the user, 12-02: "move the
-- mine 10 studs towards -X pos", then "move it 20 more studs on -X ... and you
-- can lower it by 1 studs", then "move the mine 1 studs to +X now", then
-- "move 0.2 studs on -X" -- the pockets, the lava and every client's mine
-- follow)
local PIT_MAX = Vector3.new(13.373, -55.1, 78.816)
local PIT_MIN = Vector3.new(13.373, -411.099, 78.816)
local LAVA_SPAWN = Vector3.new(13.373, -202.247, 78.816)
local PIT_LENGTH =  250 -- X
local PIT_WIDTH = 250 -- Z

-- A blast further than this below the top of the mine is down in it, in studs:
-- out of reach of any zombie on the surface above it (bombZombies)
local UNDERGROUND = 3

-- Whether a blast at `pos` went off down in the mine: inside the pit's
-- footprint (centred on PIT_MAX, as MineGenerator lays it) and more than
-- UNDERGROUND below its top
local function underground(pos: Vector3): boolean
	return math.abs(pos.X - PIT_MAX.X) <= PIT_LENGTH / 2
		and math.abs(pos.Z - PIT_MAX.Z) <= PIT_WIDTH / 2
		and pos.Y < PIT_MAX.Y - UNDERGROUND
end

-- How far in from the walls a pocket has to sit. Its centre is what gets placed,
-- so the margin has to cover the largest radius a pocket can roll or the far
-- side of a big one ends up buried in the wall.
local POCKET_WALL_MARGIN = 2

-- How much petrol a pocket holds against its size: size^2 x 5 x this.
-- 7 gives ~2 hours to pump the whole mine dry in pure tycoon play, with the
-- oil upgrades done at ~90 min (balance/tycoon_sim.py)
local POCKET_VOLUME_MULTIPLIER = 7

-- Starter pockets (Axel, 12-06): the first minute of mining must find oil fast,
-- so every run puts 3 to 5 shallow top-layer pockets just inside the mine
-- entrance (the ramp on the pit's +X edge, at Z 74) before the rest are
-- scattered. A few throws from the edge of the ramp should hit the first one.
-- They count toward the top layer's pocket total, so the mine holds no more oil.
local STARTER_POCKETS = { 3, 5 }
-- Where they go: how far in from the entrance edge (X), how far either side of
-- the entrance (Z), and how far below the top of the mine, in studs
local STARTER_ENTRANCE_Z = 74
local STARTER_IN = { 8, 32 }
local STARTER_SIDE = 18
local STARTER_DEPTH = { 2, 7 }
-- Tries per pocket when one lands on another (SpawnPocket refuses overlaps)
local STARTER_TRIES = 20

local RNG = Random.new()
local POWER = 6


local MiningService = {
	_collapseLooping = false,

	-- [player] = the deepest mine layer their bombs can break, and how many tier
	-- upgrades they have bought to get there
	_playerTier = {},
	_playerTierLevels = {},

	-- Bomb reload is its own upgrade with its own prices. It shared the power
	-- tables before, so buying one moved the other's level and the two could
	-- never both be levelled.
	_playerReload = {},
	_playerReloadLevels = {},

	-- [player] = the name of the bomb they last threw
	_lastBombName = {},

	-- [player] = os.clock() of their last accepted throw, for the reload check
	_lastThrow = {},

	-- [player] = true while a throw that passed is still waiting for its dig.
	-- One throw earns one dig: without this a client could skip the throw event
	-- entirely and send nothing but digs.
	_digOwed = {},
	-- [player] = where they stood as that throw left their hand, for its dig
	_throwFrom = {},

	-- Every blast so far, in the order they happened: { pos, radius, tier }.
	-- Sent to each client as it finishes loading, which replays them in that
	-- order and carves its mine to the same shape as everyone else's.
	_blasts = {},

	-- Fired (player, position, radius) for every blast that dug the mine
	Blasted = Signal.new(),
}

function MiningService:IncreasePower()
	increaseTier(self)
end

--[=[
	The deepest layer this player's bombs can break. Layers below it are left
	standing however hard the bomb hits.
]=]
function MiningService:GetBombTier(player: Player): number
	return self._playerTier[player] or BombTierConfig.Init
end

--[=[
	What this player's bomb is worth: the thrown bomb's own Damage attribute.

	Priced from the bomb that was thrown where one is known, rather than from
	what is in hand at the moment it detonates -- a player can swap bombs, or be
	between tools, in the second a throw spends in the air.
]=]
function MiningService:GetBombPower(player: Player): number
	local name = self._lastBombName[player]
	local template = name and BOMB_ASSETS and BOMB_ASSETS:FindFirstChild(name)

	return bombDamage(player, template)
end

function MiningService:IncreaseReload()
	increaseReload(self)
end

function MiningService:getLayers()
	local layersFolder = ServerStorage.Assets.MineLayers
	local resLayers = {}
	for _, layer in layersFolder:GetChildren() do
		local layerIndex: number? = tonumber(layer.Name)
		if not layerIndex then
			warn("MiningService:getLayers - Invalid layer name:", layer.Name)
			continue
		end

		local thicknessY: number = layer:GetAttribute("Thickness")
		local colorValue: Color3 = layer:GetAttribute("LayerColor")

		local spawnChances = {}
		for rarity, chance in layer:FindFirstChild("SpawnChances"):GetAttributes() do
			--assert(Rarities[string.upper(rarity)], "Invalid rarity")
			spawnChances[rarity] = chance
		end

		-- print(spawnChances)

		resLayers[layerIndex] = {
			Name = layer.Name,
			ThicknessY = thicknessY,
			Color = colorValue,
			SpawnChances = spawnChances,
		}
	end
	return resLayers
end

-- The pocket made, or nil when it would have overlapped another
-- (PetrolService:SpawnPocket)
function MiningService:_createPetrol(position, pocketSize, volume)
	--BrainrotInstanceService:createMineBrainrot(spawnChances, position)
	return PetrolService:SpawnPocket(position, pocketSize, volume)
end

function MiningService:_collapseCheck()
	while self._collapseLooping do
		local progress = workspace:GetAttribute("Progress")

		if progress < 70 then
			self._collapseLooping = false
			return
		end

		local severity = math.clamp((progress - 70) / 30, 0, 1)
		local chance = 1 - math.exp(-3 * severity)

		if RNG:NextNumber() <= chance then
			self:_lavaEvent()
			return
		end

		task.wait(3)
	end
end

--[=[
	The starter pockets: STARTER_POCKETS of the top layer's size, shallow, just
	inside the mine entrance. Placed before any other pocket so none of them is
	refused for overlapping a random one. How many went in.
]=]
function MiningService:_placeStarterPockets(bound): number
	local sizeRange = bound.spawnChances.Size
	local edgeX = PIT_MAX.X + PIT_LENGTH / 2
	local wanted = RNG:NextInteger(STARTER_POCKETS[1], STARTER_POCKETS[2])
	local placed = 0

	for _ = 1, wanted do
		for _ = 1, STARTER_TRIES do
			local size = RNG:NextNumber(sizeRange.Min, sizeRange.Max)
			local radius = size / 2
			local x = edgeX - POCKET_WALL_MARGIN - radius - RNG:NextNumber(STARTER_IN[1], STARTER_IN[2])
			local z = STARTER_ENTRANCE_Z + RNG:NextNumber(-STARTER_SIDE, STARTER_SIDE)
			-- Its top kept under the surface, so it is found by digging, not seen
			local y = bound.yTop - radius - RNG:NextNumber(STARTER_DEPTH[1], STARTER_DEPTH[2])
			local volume = math.floor(size ^ 2 * 5 * POCKET_VOLUME_MULTIPLIER)
			if self:_createPetrol(Vector3.new(x, y, z), size, volume) then
				placed += 1
				break
			end
		end
	end
	return placed
end

function MiningService:generatePockets()
	local bounds = self._layerBounds
	if not bounds or #bounds == 0 then
		return
	end

	-- The same footprint loadMine hands the generator, rather than a copy of the
	-- numbers. This is what went wrong when the pit narrowed from 350 to 250:
	-- the mine got the new width and the pockets kept the old one, so every
	-- pocket rolled beyond +/-125 on X was generated outside the mine entirely.
	local halfX, halfZ = PIT_LENGTH / 2, PIT_WIDTH / 2

	-- The top layer is the one with the highest top
	local top = bounds[1]
	for _, bound in bounds do
		if bound.yTop > top.yTop then
			top = bound
		end
	end
	local starters = self:_placeStarterPockets(top)

	for _, bound in bounds do
		local chances = bound.spawnChances
		local pocketRange = chances.NumberOfPockets
		local sizeRange = chances.Size

		local count = math.floor(RNG:NextNumber(pocketRange.Min, pocketRange.Max))
		if bound == top then
			count -= starters
		end
		for _ = 1, count do
			local size = RNG:NextNumber(sizeRange.Min, sizeRange.Max)

			-- Rolled before the position, because how far off the wall a pocket
			-- has to start depends on how big it turned out to be. A fixed two
			-- studs was fine while the pit was wide enough to hide the overhang;
			-- at 250 across there is far less room to be sloppy in.
			local margin = POCKET_WALL_MARGIN + size

			-- A pocket bigger than the pit is not placeable at all. Clamped
			-- rather than skipped, so it lands in the middle instead of vanishing
			-- with no explanation.
			local spanX = math.max(halfX - margin, 0)
			local spanZ = math.max(halfZ - margin, 0)

			local x = PIT_MAX.X + RNG:NextNumber(-spanX, spanX)
			local z = PIT_MAX.Z + RNG:NextNumber(-spanZ, spanZ)
			local y = RNG:NextNumber(bound.yBottom + 2, bound.yTop - 2)

			local volume = math.floor(size ^ 2 * 5 * POCKET_VOLUME_MULTIPLIER)
			self:_createPetrol(Vector3.new(x, y, z), size, volume)
		end
	end
end

--[=[
	Works the mine out as numbers -- no parts on the server at all. The layers
	come from ServerStorage, which clients cannot see, so the spec handed to
	them is built here: the pit and each layer's name, thickness and colour.
	Where each layer sits is what the petrol pockets are placed by.
]=]
function MiningService:loadMine()
	local layers = self:getLayers()
	local config = {
		TopStartPos = PIT_MAX,
		SizeX = PIT_LENGTH,
		SizeZ = PIT_WIDTH,
		WallThickness = 3.78,
		BottomBlockThickness = 20,
		BottomBlockColor = Color3.fromRGB(0, 0, 0),
		Layers = layers,
	}

	self._layerBounds = Generator.Layout(config)
	self:_publishMine(config)
end

--[=[
	Puts what a client builds the mine from where every client already has it
	on arrival: the pit as attributes on ReplicatedStorage.MineState, and each
	layer's name, thickness and colour in its Layers folder (no spawn chances
	-- those are the server's business).
]=]
function MiningService:_publishMine(config)
	local old = ReplicatedStorage:FindFirstChild(MINE_STATE_NAME)
	if old then
		old:Destroy()
	end

	local state = Instance.new("Folder")
	state.Name = MINE_STATE_NAME
	state:SetAttribute("TopStartPos", config.TopStartPos)
	state:SetAttribute("SizeX", config.SizeX)
	state:SetAttribute("SizeZ", config.SizeZ)
	state:SetAttribute("WallThickness", config.WallThickness)
	state:SetAttribute("BottomBlockThickness", config.BottomBlockThickness)
	state:SetAttribute("BottomBlockColor", config.BottomBlockColor)

	local layersFolder = Instance.new("Folder")
	layersFolder.Name = "Layers"
	for index, layer in config.Layers do
		local entry = Instance.new("Configuration")
		entry.Name = tostring(index)
		entry:SetAttribute("Name", layer.Name)
		entry:SetAttribute("ThicknessY", layer.ThicknessY)
		entry:SetAttribute("Color", layer.Color)
		entry.Parent = layersFolder
	end
	layersFolder.Parent = state

	-- Parented last, so a client never sees it half filled in
	state.Parent = ReplicatedStorage
end

--[=[
	The mine's numbers, and the answer to a client asking for them, are ready
	before anything else starts: a client joining asks the moment it loads, and
	a request arriving before its handler exists is turned away outright.
]=]
function MiningService:onInit()
	self:loadMine()

	-- A client done loading: every blast so far, in order, as one flat list --
	-- position, radius, tier, position, radius, tier... -- so the whole night
	-- goes as a plain array
	mineReady:On(function(user)
		local player = toPlayer(user)
		if not player then
			return
		end

		local flat = table.create(#self._blasts * 3)
		for _, blast in self._blasts do
			table.insert(flat, blast.pos)
			table.insert(flat, blast.radius)
			table.insert(flat, blast.tier)
		end
		mineHistory:Fire(player, flat)
	end)
end

function MiningService:onStart()

	Players.PlayerAdded:Connect(function(plr)
		self._playerTier[plr] = BombTierConfig.Init
		self._playerTierLevels[plr] = 0
		plr:SetAttribute("BombTier", BombTierConfig.Init)
		self._playerReload[plr] = BombReloadConfig.Init
		self._playerReloadLevels[plr] = 0
	end)
	Players.PlayerRemoving:Connect(function(plr)
		self._playerTier[plr] = nil
		self._playerTierLevels[plr] = nil
		self._playerReload[plr] = nil
		self._playerReloadLevels[plr] = nil

		-- Keyed by player like the rest, so they go the same way
		self._lastThrow[plr] = nil
		self._digOwed[plr] = nil
		self._throwFrom[plr] = nil
		self._lastBombName[plr] = nil
	end)
	for _, plr in Players:GetPlayers() do
		self._playerTier[plr] = BombTierConfig.Init
		self._playerTierLevels[plr] = 0
		plr:SetAttribute("BombTier", BombTierConfig.Init)
		self._playerReload[plr] = BombReloadConfig.Init
		self._playerReloadLevels[plr] = 0
	end


	task.spawn(function()
		--while true do
		--	task.wait(1)
		self:generatePockets()
		--end
	end)

	--local history = History.new()

	local progress = Progress.new(PIT_MIN, PIT_MAX, PIT_LENGTH, PIT_WIDTH, {
		bucketSize = 12,
		innerKillMul = 0.9,
		fullCreditMul = 2.2,
		maxPointsPerBucket = 18,
		progressMultiplier = 20,
	})

	--[[ DataService:observePlayer(function(player: Player)
		-- task.wait(3)
		for _, pos in history:GetAllFromBeginning() do
			task.wait()
			MiningNetwork.Update:fire(player, pos, POWER)
		end
	end) ]]

	replicate:On(Profiler.wrap("Mining.Bomb", function(user, initialPosition, direction, power, bombName, emptyFor)
		local player = toPlayer(user)
		if not player then
			return
		end

		-- The reload the server believes in: the thrown bomb's own ReloadTime
		-- with this player's perk taken off it. Read from the asset rather than
		-- from the tool the client is holding, since a client can edit its own
		-- copy's attributes and a faster bomb is exactly what it would edit.
		local template = BOMB_ASSETS and BOMB_ASSETS:FindFirstChild(bombName)
		local required = bombReload(player, template)

		local now = os.clock()
		local last = self._lastThrow[player]

		-- The client runs its own Ratelimit on the same number, so an honest
		-- throw arrives a whole reload apart. The grace is for the wire, not for
		-- the cadence: a packet that took longer than usual must not cost a
		-- throw, and a fifth of a second buys nothing worth cheating for.
		if last and now - last < required - THROW_GRACE then
			return
		end

		self._lastThrow[player] = now
		self._digOwed[player] = true
		local thrower = player.Character
		self._throwFrom[player] = thrower and thrower.PrimaryPart and thrower.PrimaryPart.Position

		-- Which bomb is in the air, so the dig it causes is priced from that
		-- bomb rather than from whatever the player happens to be holding by
		-- the time it goes off
		self._lastBombName[player] = bombName

		-- Who threw it, and how long their hand stays empty after -- so everyone
		-- else takes the bomb out of their hand too. Only how it looks, so the
		-- client's figure is taken, kept to something sensible.
		emptyFor = math.clamp(tonumber(emptyFor) or required, 0, MAX_EMPTY_HAND)

		runBomb:FireExcept(player, initialPosition, direction, power, bombName, player, emptyFor)
	end))

	dig:On(Profiler.wrap("Mining.Dig", function(user, position)
		local player = toPlayer(user)
		if not player then
			return
		end

		-- Every dig belongs to a throw that passed the reload check. Spending it
		-- here is what stops a client sending digs on their own -- the throw
		-- event is where the cadence is enforced, and a dig with no throw behind
		-- it never went through it.
		if not self._digOwed[player] then
			return
		end

		self._digOwed[player] = nil
		local thrownFrom = self._throwFrom[player]
		self._throwFrom[player] = nil

		local char = player.Character
		if not char or not char.PrimaryPart then
			warn("MiningService: Character or PrimaryPart not found for player", player.Name)
			return
		end

		-- The blast has to be within DIG_RANGE of a point just in front of the
		-- thrower -- a bomb lands where it was thrown, not across the map. Where
		-- the thrower stands does not matter: mining from the edge of the pit, or
		-- from anywhere a bomb can reach it, counts.
		local pos = char.PrimaryPart.Position + (char.PrimaryPart.CFrame.LookVector.Unit * 6)

		-- Or of where they stood as the bomb left the hand: it flies to the spot
		-- the dot was on when the throw was asked for, however far the thrower
		-- has walked off since (the bomb scripts' lockAim)
		local nearThrow = thrownFrom ~= nil and (thrownFrom - position).Magnitude < DIG_RANGE

		if (pos - position).Magnitude < DIG_RANGE or nearThrow then
			pos = position
		else
			return
		end

		-- How much rock this throw clears is the bomb's own Damage -- the
		-- same number that damages anything caught in the blast, so one bomb
		-- is one strength whatever it hits.
		local power = self:GetBombPower(player)

		-- And it hurts the zombies round it: its power times 5, within 7 studs
		-- (bombZombies) -- unless it went off down in the mine, out of their
		-- reach
		if not underground(pos) then
			bombZombies(player, pos, power)
		end

		-- Which layers it can break: its tier and every layer above it.
		-- Deeper layers inside the blast are left as they are.
		local tier = self:GetBombTier(player)

		progress:RecordDig(pos, power)
		local collapseProgress = progress:GetPercent()
		workspace:SetAttribute("Progress", collapseProgress)

		-- Kept for whoever joins later, and sent to everyone: each client
		-- carves its own mine. The number is its place in the order, which
		-- is the order every client carves in.
		local index = #self._blasts + 1
		self._blasts[index] = { pos = pos, radius = power, tier = tier }
		mineBlast:FireAll(index, pos, power, tier)
		self.Blasted:Fire(player, pos, power)
		--if not self._collapseLooping and collapseProgress > 70 then
		--	self._collapseLooping = true
		--	self:_collapseCheck()
		--end
		return true
	end))
end

return MiningService
