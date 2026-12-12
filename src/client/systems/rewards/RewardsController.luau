--!nonstrict

--[=[
	The bones a dead zombie leaves on the floor.

	Entirely local. The server keeps a record of what each drop is worth and who
	took it, and never builds anything -- the bone is drawn here, on every
	client, from the position the drop arrived with.

	Collecting is claimed rather than granted: this decides the player has
	touched a bone, takes it off the ground, and asks the server to pay. If the
	server disagrees -- someone else reached it first, it had expired, it was
	claimed from too far off -- the bone stays gone, because whether or not it
	paid out it is not on the floor in front of this player any more.

	Losing a race that way costs a bone that was already flying into the player,
	which is the price of picking up on the client: the alternative is waiting a
	round trip before reacting to a bone you are standing on.

	With the Magnet pass (MagnetPassConfig) a player takes every bone within its
	Range, not just the ones they walk over, and each is pulled in to them
	rather than flown straight there, with a magnet over their head while it
	comes (MagnetOverhead). That is how every client draws a bone that player
	takes, not only their own.

	The bones taken are asked for together, a few times a second at most
	(_queueClaim, CollectRewards): every request this client sends -- its gun's
	shots too -- comes out of one budget of 30 a second (Aether.Guards), and a
	pile pulled in at once used to ask for every bone on its own, in a few
	frames: the claims over the budget were refused, their bones lost, and
	shots fired meanwhile dropped (the user's log, 12-04: "rate limited ...
	dropped function Rewards/CollectReward").
]=]

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = shared("Net")
local RewardConfig = shared("RewardConfig")
-- A bone's rise, bob and spin, and its flight to whoever takes it, on the
-- world's clock: slowed in slow motion
local worldClock = shared("worldClock")
local MagnetPassConfig = shared("MagnetPassConfig")
local MagnetOverhead = shared("MagnetOverhead")

local LocalPlayer = Players.LocalPlayer

local ns = Net.Client("Rewards")
local rewardDropped = ns:Event("RewardDropped")
local rewardExpired = ns:Event("RewardExpired")
local rewardCollected = ns:Event("RewardCollected")
local collectRewards = ns:Rpc("CollectRewards")

-- Where the bones live, so they are not loose children of workspace
local FOLDER_NAME = "BoneRewards"

local ASSET_PATH = { "Assets", "Bones", "BoneModel" }

-- A bone is drawn as big as the bones it is worth (sizeFor): SIZE_LEAST times
-- the model's own size for FEWEST_BONES or fewer, SIZE_MOST times for
-- MOST_BONES or more, and in between a straight line from one to the other --
-- most zombies' (4 to 9) a little over half size, the boss's 300 twice
local FEWEST_BONES, MOST_BONES = 1, 300
local SIZE_LEAST, SIZE_MOST = 0.5, 2

-- How many times the model's own size a bone worth `amount` bones is drawn:
-- its own size if the drop came with no amount
local function sizeFor(amount: number?): number
	if type(amount) ~= "number" then
		return 1
	end
	local share = math.clamp((amount - FEWEST_BONES) / (MOST_BONES - FEWEST_BONES), 0, 1)
	return SIZE_LEAST + (SIZE_MOST - SIZE_LEAST) * share
end

-- The sound of picking one up, COLLECT_VOLUME times as loud as the catalog
-- plays it -- which turns this dense one well down: as loud as the ones
-- before it, made louder by asking
local COLLECT_SOUND = "RewardCollect"
local COLLECT_VOLUME = 3.5

-- A bone the Magnet pass pulls in (MagnetPassConfig). The magnet snatches it up
-- off the ground and it hangs there a moment, then shoots into the player
-- faster and faster, swinging out a little to one side on the way, so a pile
-- pulled at once streams in rather than flying in straight lines.
local PULL_LIFT = 1.6 -- studs it jumps up off the ground as the magnet takes it
local PULL_LIFT_TIME = 0.14 -- seconds that jump takes
local PULL_TIME = 0.2 -- seconds the flight in takes from right next to the player...
local PULL_TIME_PER_STUD = 0.02 -- ...and this much longer for every stud further off (25 studs: 0.7)
local PULL_SWING = 2.2 -- studs it swings out to the side on the way, at most, either way...
local PULL_SWING_SHARE = 0.2 -- ...and at most this share of how far it has to come, so a close one does not hook
local PULL_TUMBLE = math.rad(200) -- how far it turns end over end on the way, at most, either way

-- The most bones the pass pulls in a frame: a crowd of them goes up as a quick
-- stream rather than all at once, and the server is asked for them a few at a
-- time
local PULLS_PER_FRAME = 6

-- Bones taken are asked for together (CollectRewards), up to CLAIM_BATCH in a
-- request -- the server looks at no more than its MAX_BATCH (RewardsService),
-- so keep this at or under it -- and CLAIM_BURST requests at once, then
-- CLAIM_RATE a second, well inside the 30 a second the server takes from this
-- client in all (Aether.Guards), shots and every other request included. The
-- bones are taken off the ground at once all the same; only the paying waits,
-- a tenth of a second at most.
local CLAIM_BATCH = 64
local CLAIM_RATE = 10
local CLAIM_BURST = 4
-- Bones whose request was turned away for being over that budget after all
-- (something else spent it) are asked for again this much later, this many
-- times at most
local CLAIM_RETRY = 0.5
local CLAIM_TRIES = 5

local random = Random.new()

-- A run over a pile of them is a quick patter, not one per bone
local function playCollectSound()
	shared("SoundController"):Play(COLLECT_SOUND, nil, {
		gap = 0.07,
		max = 3,
		pitch = 0.05,
		volume = COLLECT_VOLUME,
	})
end

-- Must match NPCSystem's, so a bone does not land on the zombie that dropped it
local MOB_FOLDER_NAME = "Zombies"

-- Finding the floor under a drop.
--
-- The X and Z of a death are exact, but the Y is not: a server NPC keeps the
-- height it spawned at for its whole life -- only X and Z are replicated, and
-- the renderer resolves the height itself by raycasting. So the position a drop
-- arrives with is the right column of the map at the wrong height, and the
-- ground has to be found the same way the renderer finds it.
local GROUND_RAY_UP = 8
local GROUND_RAY_DOWN = 400 -- deep, because a zombie that spawned on the rim dies at the bottom of the pit

-- Second cast, for the other direction: a zombie that spawned in the pit and
-- died up on the rim has ground *above* its spawn height, which a ray starting
-- just above that height passes straight under.
local GROUND_RAY_HIGH = 300

-- What counts as the floor is only what a player could stand on, and what will
-- still be there later. A bone is laid once, so one left on something that
-- goes away -- a defence's box when the defence is destroyed or sold, a bomb
-- rolling past -- hangs in the air where that thing was. So the ray passes
-- through:
--   * anything without collision: every effect and VFX (a defence's too),
--     dying zombies, debris, the defence models, other bones
--   * whatever players walk through, by casting in their collision group: the
--     box the server stands where a defence was placed, the tycoon's models
--   * anything loose, not held in place by an anchored part: a thrown bomb, a
--     barrel being carried (LOOSE_SKIPS of them)
--   * players, and living zombies
local PLAYERS_GROUP = "Players" -- every character's (CollisionGroupsService)
local LOOSE_SKIPS = 4

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.IgnoreWater = true
groundParams.RespectCanCollide = true

-- How much of the floor's bones are kept turning. Every bone a kill nobody has
-- walked over leaves lies there for minutes, and turning them all every frame
-- was a frame's millisecond or two on its own late in a night. On screen and
-- within SPIN_NEAR studs of the camera they turn every frame; out to
-- SPIN_FAR, SPIN_FAR_RATE times a second; further off or out of view they lie
-- still where they were until they are looked at again.
local SPIN_NEAR = 60
local SPIN_FAR = 100
local SPIN_FAR_RATE = 10
-- Added to the camera's view on every side, so a bone turns a little before it
-- comes into view
local VIEW_MARGIN = math.rad(10)

local ignoreList = {}

-- How stale the ignore list is allowed to get. Drops arrive in bursts -- a bomb
-- or a mortar shell kills a crowd at once -- and rebuilding the list per bone
-- means a Players:GetPlayers() table per bone, thrown away immediately, for a
-- list that is the same every time within a frame.
local IGNORE_CACHE_INTERVAL = 0.2

local ignoreRefreshedAt = -math.huge

--[=[
	Keeps the ground cast from landing on things standing on the ground.
]=]
local function refreshIgnoreList()
	local now = os.clock()
	if now - ignoreRefreshedAt < IGNORE_CACHE_INTERVAL then
		return
	end

	ignoreRefreshedAt = now
	table.clear(ignoreList)

	local mobFolder = workspace:FindFirstChild(MOB_FOLDER_NAME)
	if mobFolder then
		table.insert(ignoreList, mobFolder)
	end

	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignoreList, player.Character)
		end
	end

	-- Reassigned, not just mutated: RaycastParams copies the table it is given,
	-- so editing ignoreList in place would not reach the params
	groundParams.FilterDescendantsInstances = ignoreList

	-- Cast as a player's body, once the server's group for them exists here
	if groundParams.CollisionGroup ~= PLAYERS_GROUP and PhysicsService:IsCollisionGroupRegistered(PLAYERS_GROUP) then
		groundParams.CollisionGroup = PLAYERS_GROUP
	end
end

--[=[
	The first floor straight down from `origin`, within `length` studs, passing
	through anything loose on the way.
]=]
local function castDown(origin: Vector3, length: number): RaycastResult?
	for _ = 0, LOOSE_SKIPS do
		local hit = workspace:Raycast(origin, Vector3.new(0, -length, 0), groundParams)
		if not hit or hit.Instance.Anchored or hit.Instance:IsGrounded() then
			return hit
		end

		-- On down from just inside it: a ray never hits the part it starts in
		local below = hit.Position.Y - 0.05
		length -= origin.Y - below
		if length <= 0 then
			return nil
		end
		origin = Vector3.new(origin.X, below, origin.Z)
	end
	return nil
end

--[=[
	The floor under a drop, and which way is up there.
]=]
local function findGround(position: Vector3): (Vector3, Vector3)
	refreshIgnoreList()

	local hit = castDown(position + Vector3.new(0, GROUND_RAY_UP, 0), GROUND_RAY_UP + GROUND_RAY_DOWN)

	if not hit then
		-- Nothing below: the ground must be above the height this arrived with
		hit = castDown(position + Vector3.new(0, GROUND_RAY_HIGH, 0), GROUND_RAY_HIGH + GROUND_RAY_DOWN)
	end

	if not hit then
		-- Off the map, or over a hole. Leave it where it died rather than
		-- dropping it out of the world.
		return position, Vector3.yAxis
	end

	return hit.Position, hit.Normal
end

--[=[
	Lays a bone on a surface: sitting on it, and tilted along it.

	Built about the model's bounding box rather than its pivot, so the bone rests
	on the ground whatever the pivot was authored at, and turns in place instead
	of orbiting a point off to one side.
]=]
local function restingFrame(model: Model, ground: Vector3, normal: Vector3): CFrame
	local _, size = model:GetBoundingBox()

	-- Any direction along the surface will do for a bone that spins anyway; this
	-- just needs to not be parallel to the normal, or the cross product is zero
	local forward = if math.abs(normal.Y) > 0.99 then Vector3.zAxis else Vector3.yAxis
	local right = forward:Cross(normal).Unit

	return CFrame.fromMatrix(
		ground + normal * (size.Y / 2 + RewardConfig.GroundClearance),
		right,
		normal
	)
end

--[=[
	Where a bone the Magnet pass is pulling in is at `now`. First it is lifted
	off the ground. Then it heads for `destination`, slow at first and quicker
	and quicker, swinging out to one side and back as it comes, turning end
	over end.
]=]
local function pulledFrame(flight, now: number, destination: Vector3): CFrame
	local pull = flight.pull
	local elapsed = now - flight.startedAt
	local lifted = flight.from + Vector3.new(0, PULL_LIFT, 0)
	local spin = CFrame.Angles(0, now * RewardConfig.SpinSpeed * 4, 0)

	if elapsed < PULL_LIFT_TIME then
		local u = elapsed / PULL_LIFT_TIME
		return CFrame.new(flight.from:Lerp(lifted, 1 - (1 - u) * (1 - u))) * spin * flight.pivotOffset
	end

	local u = math.clamp((elapsed - PULL_LIFT_TIME) / pull.time, 0, 1)
	local eased = u * u
	local position = lifted:Lerp(destination, eased)
	local across = Vector3.new(destination.X - lifted.X, 0, destination.Z - lifted.Z)
	if across.Magnitude > 1e-3 then
		-- Furthest out halfway along the way, not halfway through the time
		position += Vector3.yAxis:Cross(across.Unit) * (pull.swing * math.sin(math.pi * eased))
	end

	return CFrame.new(position) * CFrame.Angles(pull.tumble * eased, 0, 0) * spin * flight.pivotOffset
end

local RewardsController = {
	-- [id] = { model, position, resting, pivotOffset, centre, spawnedAt }
	_drops = {},

	-- Bones already claimed, flying to whoever claimed them -- this player or
	-- another. Kept apart from _drops so a bone in the air is out of the running
	-- for a second pickup.
	_collecting = {},

	-- Claims waiting to be sent ({ id, tries }), oldest first, and how many
	-- requests may go now (CLAIM_RATE, CLAIM_BURST) as of when that was last
	-- worked out
	_claims = {},
	_claimTokens = CLAIM_BURST,
	_claimClock = 0,

	_folder = nil,
	_template = nil,
}

function RewardsController:_getFolder(): Folder
	if self._folder and self._folder.Parent then
		return self._folder
	end

	local folder = workspace:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = workspace
	end

	self._folder = folder
	return folder
end

--[=[
	The bone model, looked up once.

	Bounded waits rather than open ones: a missing asset should be a message, not
	a system that silently never runs.
]=]
function RewardsController:_getTemplate(): Model?
	if self._template then
		return self._template
	end

	local node: Instance? = ReplicatedStorage

	for _, name in ASSET_PATH do
		node = node and node:WaitForChild(name, 10)
	end

	if not node then
		warn(("RewardsController: no ReplicatedStorage.%s -- no bones will be drawn")
			:format(table.concat(ASSET_PATH, ".")))
		return nil
	end

	self._template = node
	return node
end

--[=[
	Builds the bone for a drop worth `amount` bones, as big as that (sizeFor).
]=]
function RewardsController:_spawn(id: number, position: Vector3, amount: number?)
	if self._drops[id] then
		return
	end

	local template = self:_getTemplate()
	if not template then
		return
	end

	local model = template:Clone()
	-- Sized before it is laid down, so it rests on the ground at that size
	model:ScaleTo(model:GetScale() * sizeFor(amount))

	-- Scenery: it must not collide with the player who is running at it, block
	-- an aim ray, or fire touch events
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
		end
	end

	local ground, normal = findGround(position)
	local resting = restingFrame(model, ground, normal)

	-- Where the pivot sits relative to the box centre, so the model can be spun
	-- about its centre and still be pivoted into place
	local boxCF = model:GetBoundingBox()
	local pivotOffset = boxCF:ToObjectSpace(model:GetPivot())

	model:PivotTo(resting * pivotOffset)
	model.Parent = self:_getFolder()

	-- Its parts, and where each sits from the pivot: turned by moving them all
	-- in one BulkMoveTo with every other bone, not a PivotTo each
	local pivot = model:GetPivot()
	local parts, offsets = {}, {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
			table.insert(offsets, pivot:ToObjectSpace(descendant.CFrame))
		end
	end

	self._drops[id] = {
		model = model,
		parts = parts,
		offsets = offsets,
		-- When it was last turned (SPIN_FAR_RATE)
		turnedAt = 0,
		position = resting.Position,
		resting = resting,
		pivotOffset = pivotOffset,

		-- Where it actually is this frame, bob and all, so a bone collected
		-- mid-rise flies off from where it is rather than from the floor
		centre = resting.Position,

		spawnedAt = worldClock.now(),
	}
end

function RewardsController:_remove(id: number)
	local drop = self._drops[id]
	if not drop then
		return
	end

	self._drops[id] = nil

	if drop.model then
		drop.model:Destroy()
	end
end

--[=[
	Sends a bone flying to the player who took it.

	The bone leaves the ground here whoever collected it, so what the collector
	sees and what everyone else sees is the same animation played toward a
	different person. `pulled`: by the Magnet pass, pulled in from where it
	lies, with the magnet over the collector's head while it comes.
]=]
function RewardsController:_beginFlight(id: number, collector: Player, pulled: boolean?)
	local drop = self._drops[id]
	if not drop then
		return
	end

	self._drops[id] = nil

	-- On the world's clock, as the flight is stepped (_stepCollecting)
	local now = worldClock.now()
	local flight = {
		model = drop.model,

		-- Where the bone is on this screen, bob and all, rather than where it
		-- was resting -- the flight should start from what is being looked at
		from = drop.centre,

		pivotOffset = drop.pivotOffset,

		-- The player, not their position: a 0.25s flight is long enough for the
		-- collector to keep running, and the bone should follow them
		collector = collector,

		startedAt = now,
	}

	if pulled then
		-- Longer the further it has to come, each one swinging its own way
		local character = collector.Character
		local root = character and character.PrimaryPart
		local distance = if root then (root.Position - drop.centre).Magnitude else 0
		flight.pull = {
			time = PULL_TIME + distance * PULL_TIME_PER_STUD,
			swing = random:NextNumber(-1, 1) * math.min(PULL_SWING, distance * PULL_SWING_SHARE),
			tumble = random:NextNumber(-PULL_TUMBLE, PULL_TUMBLE),
		}
		flight.landsAt = now + PULL_LIFT_TIME + flight.pull.time

		MagnetOverhead.pull(collector, flight.landsAt)
	end

	table.insert(self._collecting, flight)
end

--[=[
	Takes a bone, and asks to be paid for it.

	Claimed on the spot rather than on the server's answer: the bone is gone for
	this player the moment they touch it, and waiting on a round trip to react
	means running through a bone that is still sitting there. The server can
	still refuse to pay -- it just does not get a say in the animation.
	`pulled` as for _beginFlight.
]=]
function RewardsController:_collect(id: number, pulled: boolean?)
	if not self._drops[id] then
		return
	end

	-- Taking it off the ground is what stops it being collected twice: a bone in
	-- flight is out of _drops, so the next frame does not see it to walk into
	self:_beginFlight(id, LocalPlayer, pulled)

	-- Heard as it is touched; one pulled in from further off as it lands
	-- (_stepCollecting)
	if not pulled then
		playCollectSound()
	end

	self:_queueClaim({ id = id, tries = 0 })
end

-- `claim` in line to be asked for (_sendClaims)
function RewardsController:_queueClaim(claim)
	table.insert(self._claims, claim)
end

--[=[
	Asks the server to pay for the claims waiting, CLAIM_BATCH to a request, as
	many requests as the pace allows now (CLAIM_RATE, CLAIM_BURST). A request
	turned away for being over the budget is asked again CLAIM_RETRY later; a
	bone refused (taken first, expired, too far off), or a request timed out,
	is let go -- its bone is off the ground either way.
]=]
function RewardsController:_sendClaims(now: number)
	self._claimTokens = math.min(CLAIM_BURST, self._claimTokens + (now - self._claimClock) * CLAIM_RATE)
	self._claimClock = now

	while self._claimTokens >= 1 and #self._claims > 0 do
		self._claimTokens -= 1
		local batch, ids = {}, {}
		while #batch < CLAIM_BATCH and #self._claims > 0 do
			local claim = table.remove(self._claims, 1)
			claim.tries += 1
			table.insert(batch, claim)
			table.insert(ids, claim.id)
		end
		collectRewards:Request(ids):catch(function(problem)
			if not string.find(tostring(problem), "rate limited", 1, true) then
				return
			end
			task.delay(CLAIM_RETRY, function()
				for _, claim in batch do
					if claim.tries < CLAIM_TRIES then
						self:_queueClaim(claim)
					end
				end
			end)
		end)
	end
end

--[=[
	Flies claimed bones into whoever collected them, and clears them up.
]=]
function RewardsController:_stepCollecting(now: number)
	for index = #self._collecting, 1, -1 do
		local flight = self._collecting[index]

		-- Read fresh each frame: the collector is still moving, and on another
		-- client they may be some way off
		local character = flight.collector and flight.collector.Character
		local root = character and character.PrimaryPart

		-- Chest height, so it reads as being taken rather than stepped on. With
		-- nobody to fly to -- left the game, or too far to be streamed in -- it
		-- stays where it is and vanishes at the end of the same interval.
		local destination = if root then root.Position + Vector3.new(0, 1, 0) else flight.from

		-- Pulled in by the Magnet pass
		if flight.pull then
			if now >= flight.landsAt then
				flight.model:Destroy()
				table.remove(self._collecting, index)

				-- Its collector hears it land
				if flight.collector == LocalPlayer then
					playCollectSound()
				end
			else
				flight.model:PivotTo(pulledFrame(flight, now, destination))
			end
			continue
		end

		local alpha = (now - flight.startedAt) / RewardConfig.CollectTime
		if alpha >= 1 then
			flight.model:Destroy()
			table.remove(self._collecting, index)
		else
			-- Eased out, so it leaves the ground quickly and settles into the
			-- player rather than arriving at full speed
			local eased = 1 - (1 - alpha) * (1 - alpha)
			local position = flight.from:Lerp(destination, eased)

			-- Same centre-then-pivot order it was resting with, so it lifts off
			-- from exactly where it lay instead of jumping on the first frame
			flight.model:PivotTo(
				CFrame.new(position)
					* CFrame.Angles(0, now * RewardConfig.SpinSpeed * 4, 0)
					* flight.pivotOffset
			)
		end
	end
end

function RewardsController:onInit() end

function RewardsController:onStart()
	rewardDropped:On(Profiler.wrap("Rewards.Drop", function(id, position, amount)
		if type(id) ~= "number" or typeof(position) ~= "Vector3" then
			return
		end

		self:_spawn(id, position, tonumber(amount))
	end))

	rewardCollected:On(Profiler.wrap("Rewards.Collect", function(id, collector)
		if type(id) ~= "number" or typeof(collector) ~= "Instance" or not collector:IsA("Player") then
			return
		end

		-- With the Magnet pass, pulled in to them, magnet and all, the way
		-- their own screen shows it
		self:_beginFlight(id, collector, collector:GetAttribute(MagnetPassConfig.Attribute) == true)
	end))

	rewardExpired:On(Profiler.wrap("Rewards.Expire", function(id)
		if type(id) == "number" then
			self:_remove(id)
		end
	end))

	local pickupRangeSquared = RewardConfig.PickupRange * RewardConfig.PickupRange
	local magnetRange = math.max(MagnetPassConfig.Range, RewardConfig.PickupRange)
	local magnetRangeSquared = magnetRange * magnetRange

	-- This frame's bone parts and where they go, all moved in one BulkMoveTo
	local bulkParts, bulkCFrames = {}, {}

	RunService.Heartbeat:Connect(Profiler.wrap("Rewards", function()
		local character = LocalPlayer.Character
		local root = character and character.PrimaryPart
		local rootPosition = root and root.Position

		local now = worldClock.now()
		-- How often a far one is turned keeps real time
		local real = os.clock()

		self:_stepCollecting(now)
		self:_sendClaims(now)

		-- With the Magnet pass, every bone within its range is pulled in, a
		-- few a frame (PULLS_PER_FRAME)
		local magnet = LocalPlayer:GetAttribute(MagnetPassConfig.Attribute) == true
		local reachSquared = if magnet then magnetRangeSquared else pickupRangeSquared
		local pulls = 0

		-- Which bones are on screen: in front of the camera and inside its view
		-- to the corners, with VIEW_MARGIN, as a cosine (no square roots)
		local camera = workspace.CurrentCamera
		local cameraCFrame = if camera then camera.CFrame else CFrame.identity
		local cameraPos, cameraLook = cameraCFrame.Position, cameraCFrame.LookVector
		local viewCosSq = 0
		if camera then
			local viewport = camera.ViewportSize
			local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
			local tanV = math.tan(math.rad(camera.FieldOfView) / 2)
			local tanH = tanV * aspect
			local half = math.atan(math.sqrt(tanV * tanV + tanH * tanH)) + VIEW_MARGIN
			viewCosSq = if half < math.pi / 2 then math.cos(half) ^ 2 else 0
		end

		local count = 0
		for id, drop in self._drops do
			-- Close enough to have walked over it. Compared squared, so a bone
			-- nobody is near costs a subtraction and a dot product a frame.
			--
			-- Removing the current key mid-traversal is allowed; _collect only
			-- ever clears the entry it was handed, and never adds one.
			if rootPosition and not (magnet and pulls >= PULLS_PER_FRAME) then
				local offset = rootPosition - drop.position

				if offset:Dot(offset) <= reachSquared then
					if magnet then
						pulls += 1
					end
					self:_collect(id, magnet)
					continue
				end
			end

			-- Turned as often as it can be seen (SPIN_NEAR, SPIN_FAR)
			local toBone = drop.position - cameraPos
			local distSq = toBone:Dot(toBone)
			if distSq > SPIN_FAR * SPIN_FAR then
				continue
			end
			if viewCosSq > 0 then
				local along = toBone:Dot(cameraLook)
				if along <= 0 or along * along < viewCosSq * distSq then
					continue
				end
			end
			if distSq > SPIN_NEAR * SPIN_NEAR and real - drop.turnedAt < 1 / SPIN_FAR_RATE then
				continue
			end
			drop.turnedAt = real

			-- Turns in place and breathes off the floor
			local elapsed = now - drop.spawnedAt

			-- Cosine rather than sine, and off zero rather than about it: the
			-- ground is the bottom of the travel, so the bone rises from resting
			-- on it and settles back onto it instead of passing through it. It
			-- also touches down softly, where an absolute sine would land on a
			-- point and bounce.
			local bob = (1 - math.cos(elapsed * RewardConfig.BobSpeed)) / 2 * RewardConfig.BobHeight

			-- Up the surface's normal, not the world's, so a bone on a slope
			-- lifts off the slope squarely
			local hover = drop.resting * CFrame.new(0, bob, 0)
			drop.centre = hover.Position

			local pivot = hover * CFrame.Angles(0, elapsed * RewardConfig.SpinSpeed, 0) * drop.pivotOffset
			local offsets = drop.offsets
			for index, part in drop.parts do
				count += 1
				bulkParts[count] = part
				bulkCFrames[count] = pivot * offsets[index]
			end
		end

		if count > 0 then
			-- BulkMoveTo reads the whole array: the tail left by a bigger frame
			-- goes first
			for index = count + 1, #bulkParts do
				bulkParts[index] = nil
				bulkCFrames[index] = nil
			end
			workspace:BulkMoveTo(bulkParts, bulkCFrames, Enum.BulkMoveMode.FireCFrameChanged)
		end
	end))
end

return RewardsController
