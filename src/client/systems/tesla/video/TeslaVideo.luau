--!nonstrict

--[=[
	The Tesla gun's video, played live on a stage in the lobby: a model tagged
	TeslaVideo (TeslaVideoController), whose floor it plays on.

	One take, over and over, filmed in first person (view):
	  1. The shooter (VideoShooter) -- the player's own avatar, holding the
	     Tesla gun -- stands at one end of the floor, facing down it, and draws
	     the gun.
	  2. COUNT level-1 zombies (VideoHorde: the gameplay place's Blime, drawn by
	     its own renderer) appear one after another, each somewhere at random
	     down the far end, and walk at it.
	  3. Once they have come on a few steps (HOLD_FIRE) and the nearest is
	     within OPEN_FIRE, the shooter strikes the one it has its eye on at
	     the gun's own cadence, turning onto it, each strike forking
	     through the horde the way the gun's does in a round (teslaChain), drawn
	     with the tower's arcs (teslaArcs). Every zombie struck shakes, takes
	     the damage, and dies of the shock when its health is gone.
	  4. With the last one down, HOLD for the bodies to fall, and again.

	The gun's numbers are its Tool's (damage, range, rateOfFire, and the
	ChainBranches/ChainDepth/ChainFalloff/ChainRange the gameplay place reads),
	and the zombies' are the Blime's -- so it shows the gun as it really is.

	The floor is the stage's part named Floor, otherwise its PrimaryPart,
	otherwise its biggest part across. A part named Shooter in the stage, if
	there is one, says where the shooter stands and which way it faces (its
	front); otherwise it is SHOOTER_INSET in from one end of the floor's long
	side, facing down it.

	Purely on this client: nothing in it is anyone else's, and it is all gone
	again with Destroy.
]=]

local RunService = shared("RunService")
local Profiler = shared("Profiler")
local ContentProvider = game:GetService("ContentProvider")
local VideoHorde = shared("VideoHorde")
local VideoShooter = shared("VideoShooter")
local teslaChain = shared("teslaChain")
local teslaArcs = shared("teslaArcs")

-- The zombies: the level-1 rig, as many as COUNT, and its health and walking
-- speed (its Configuration in the gameplay place's ServerStorage.Enemies)
local RIG = "Blime"
local COUNT = 18
local HEALTH = 200
local SPEED = 6

-- Seconds between one zombie appearing and the next: a stream rather than a
-- wall, which the gun keeps up with at its own rate (see FIRE_CONE)
local SPAWN_STAGGER = 0.2
-- Where they appear, ahead of the shooter in studs: anywhere from SPAWN_NEAR
-- to SPAWN_FAR down the floor, and up to SPAWN_SPREAD either side -- less
-- where the floor is shorter or narrower than that
local SPAWN_NEAR = 18
local SPAWN_FAR = 30
local SPAWN_SPREAD = 12
-- Studs kept clear of the floor's edges
local EDGE = 2

-- Without a Shooter part: how far in from the end of the floor it stands
local SHOOTER_INSET = 6

-- Filmed in first person at the game's first-person field of view
-- (CameraFovController), which the gun's first-person model is placed for
local FIELD_OF_VIEW = 60
-- Between takes, with no shooter up: from this high over its spot (studs),
-- looking down the floor
local EYE_HEIGHT = 4.5

-- The shooter holds fire until the nearest zombie is this close (studs), or
-- the gun's range if that is less; from then on it shoots at anything in range
local OPEN_FIRE = 24
-- And only once its view has come round onto the zombie it is after: within
-- this many degrees of it -- the most the gun allows in a round, where the
-- server turns down a strike further off the aim than this (TeslaGunService's
-- AIM_CONE). Not tighter: the eased view trails a zombie walking straight at
-- it, and a tight cone stops it firing just as one gets close.
local FIRE_CONE = 35
-- A zombie this close (studs) is the one it turns to, whoever it had its eye on
local POINT_BLANK = 7
-- Nor before this many seconds into the take: the horde comes on a few steps
-- first -- the nearest from about 21 studs to about 13
local HOLD_FIRE = 1.5

-- The gun fires at its own rate, does its own damage and forks its own way:
-- everything the video shows of it is its Tool's (gunStats). What keeps the
-- horde from reaching the shooter is the scene -- how they come
-- (SPAWN_STAGGER) and when it opens fire (HOLD_FIRE) -- never the gun.
-- Simulated over hundreds of takes (spawns, walk, chain, the eased aim, every
-- strike within FIRE_CONE): the nearest any zombie came was about 6 studs,
-- usually around 9 to 10.

-- Seconds held on the bodies after the last one is down, before the next take
local HOLD = 2.5
-- A take that has gone on this long, whatever is left of it, starts over
local TAKE_LIMIT = 45
-- Seconds before trying again when there is no avatar to copy yet
local RETRY = 1

-- The Tesla gun's numbers where its Tool does not say: the gameplay place's
-- Tool (damage, range, rateOfFire shots a minute) and the tesla tower's chain
-- (TeslaTowerConfig.Chain), which the gun falls back on there too
local GUN_DEFAULTS = {
	damage = 80,
	range = 50,
	rateOfFire = 300,
	ChainBranches = 2,
	ChainDepth = 3,
	ChainFalloff = 0.5,
	ChainRange = 18,
}

-- The crackle where a strike lands (the gameplay place's TeslaZap)
local ZAP_SOUNDS = {
	{ id = "rbxassetid://95169822874712", volume = 0.35 },
	{ id = "rbxassetid://125576399558398", volume = 0.32 },
	{ id = "rbxassetid://73618077785883", volume = 0.33 },
	{ id = "rbxassetid://123486321037748", volume = 0.35 },
}
local ZAP_ROLL_OFF = { 8, 150 }

-- The stage's floor: its part named Floor, its PrimaryPart, or its biggest
-- part across
local function floorOf(stage: Instance): BasePart?
	local named = stage:FindFirstChild("Floor", true)
	if named and named:IsA("BasePart") then
		return named
	end
	if stage:IsA("BasePart") then
		return stage
	end
	if stage:IsA("Model") and stage.PrimaryPart then
		return stage.PrimaryPart
	end
	local best, bestArea = nil, 0
	for _, part in stage:GetDescendants() do
		if part:IsA("BasePart") and part.Size.X * part.Size.Z > bestArea then
			best, bestArea = part, part.Size.X * part.Size.Z
		end
	end
	return best
end

-- The Tesla gun's numbers, off its Tool where it says them
local function gunStats()
	local template = VideoShooter.gunTemplate()
	local function number(name: string): number
		local value = template and template:GetAttribute(name)
		return if type(value) == "number" then value else GUN_DEFAULTS[name]
	end
	return {
		damage = number("damage"),
		range = number("range"),
		interval = 60 / math.max(number("rateOfFire"), 1),
		branches = number("ChainBranches"),
		depth = number("ChainDepth"),
		falloff = number("ChainFalloff"),
		jump = number("ChainRange"),
	}
end

local zapRandom = Random.new()

-- The crackle of a strike landing at `position`
local function zapAt(position: Vector3)
	local pick = ZAP_SOUNDS[zapRandom:NextInteger(1, #ZAP_SOUNDS)]
	local holder = Instance.new("Attachment")
	holder.Name = "TeslaZap"
	holder.WorldPosition = position
	holder.Parent = workspace.Terrain

	local sound = Instance.new("Sound")
	sound.SoundId = pick.id
	sound.Volume = pick.volume
	sound.RollOffMinDistance = ZAP_ROLL_OFF[1]
	sound.RollOffMaxDistance = ZAP_ROLL_OFF[2]
	sound.Parent = holder
	sound.Ended:Once(function()
		holder:Destroy()
	end)
	sound:Play()
	-- Gone even if it never plays to its end
	task.delay(5, function()
		holder:Destroy()
	end)
end

local TeslaVideo = {}
TeslaVideo.__index = TeslaVideo

--[=[
	Everything the video shows, made ready ahead of time -- as the player
	joins (TeslaVideoController) -- so the first time it plays nothing is still
	arriving mid-take: the zombies' renderer and all it needs, loaded; and the
	zombie's rig, the gun, its first-person model, the stage and every sound,
	fetched. Yields until they are in.
]=]
function TeslaVideo.preload(stage: Instance?)
	-- The renderer's code, loaded now rather than with the first zombie
	shared(RIG)

	local assets = {}
	local rig = VideoHorde.rigTemplate(RIG)
	if rig then
		table.insert(assets, rig)
	end
	for _, asset in VideoShooter.assets() do
		table.insert(assets, asset)
	end
	if stage then
		table.insert(assets, stage)
	end
	for _, zap in ZAP_SOUNDS do
		local sound = Instance.new("Sound")
		sound.SoundId = zap.id
		table.insert(assets, sound)
	end
	ContentProvider:PreloadAsync(assets)
end

-- The video on `stage`, playing from now until Destroy; nil, with a warning,
-- if the stage has no floor
function TeslaVideo.new(stage: Instance)
	local floor = floorOf(stage)
	if not floor then
		warn(("[TeslaVideo] %s has no part to play the video on"):format(stage:GetFullName()))
		return nil
	end

	local folder = Instance.new("Folder")
	folder.Name = "TeslaVideoTake"
	folder.Parent = workspace

	local self = setmetatable({
		stage = stage,
		floor = floor,
		folder = folder,
		playing = true,
		stats = gunStats(),
		-- The take's shooter, while it is up: what the video is filmed through
		shooter = nil,
	}, TeslaVideo)

	self:_layOut()
	task.spawn(function()
		self:_run()
	end)
	return self
end

--[=[
	Where the shooter stands and faces, and the floor's bounds to keep the
	horde inside. In the floor's own space, so a turned floor works the same.
]=]
function TeslaVideo:_layOut()
	local floor = self.floor
	local size = floor.Size
	local top = size.Y / 2

	local marker = self.stage:FindFirstChild("Shooter", true)
	local standLocal, faceLocal
	if marker and marker:IsA("BasePart") then
		standLocal = floor.CFrame:PointToObjectSpace(marker.Position)
		faceLocal = floor.CFrame:VectorToObjectSpace(marker.CFrame.LookVector)
	else
		-- In from the end of the floor's long side, facing down it
		local alongX = size.X >= size.Z
		local length = if alongX then size.X else size.Z
		local inset = math.min(SHOOTER_INSET, length * 0.15)
		standLocal = if alongX
			then Vector3.new(-length / 2 + inset, 0, 0)
			else Vector3.new(0, 0, -length / 2 + inset)
		faceLocal = if alongX then Vector3.xAxis else Vector3.zAxis
	end
	faceLocal = Vector3.new(faceLocal.X, 0, faceLocal.Z)
	faceLocal = if faceLocal.Magnitude > 1e-3 then faceLocal.Unit else Vector3.xAxis

	self.top = top
	self.half = Vector3.new(size.X / 2 - EDGE, 0, size.Z / 2 - EDGE)
	self.standLocal = Vector3.new(standLocal.X, top, standLocal.Z)
	self.faceLocal = faceLocal
end

--[=[
	Where the video is filmed from right now, and its field of view
	(TeslaVideoFeed): through the shooter's eyes (VideoShooter:eye) -- or,
	between takes with no shooter up, from about where its eyes will be,
	looking down the floor.
]=]
function TeslaVideo:view(): (CFrame, number)
	local shooter = self.shooter
	if shooter and shooter.model.Parent then
		return shooter:eye(), FIELD_OF_VIEW
	end

	local cframe = self.floor.CFrame
	local eye = cframe:PointToWorldSpace(self.standLocal + Vector3.yAxis * EYE_HEIGHT)
	local ahead = cframe:VectorToWorldSpace(self.faceLocal)
	return CFrame.lookAt(eye, eye + ahead), FIELD_OF_VIEW
end

-- A point of the floor's own space, kept inside its edges, on its top, in
-- the world
function TeslaVideo:_onFloor(localPoint: Vector3): Vector3
	local half = self.half
	local clamped = Vector3.new(
		math.clamp(localPoint.X, -math.max(half.X, 0), math.max(half.X, 0)),
		self.top,
		math.clamp(localPoint.Z, -math.max(half.Z, 0), math.max(half.Z, 0))
	)
	return self.floor.CFrame:PointToWorldSpace(clamped)
end

-- Every zombie's place to appear, anywhere at random down the floor from the
-- shooter and across it, new every take
function TeslaVideo:_spawnPoints(): { Vector3 }
	local random = Random.new()
	local face = self.faceLocal
	local side = Vector3.new(-face.Z, 0, face.X)
	local points = {}
	for _ = 1, COUNT do
		local ahead = random:NextNumber(SPAWN_NEAR, SPAWN_FAR)
		local across = random:NextNumber(-SPAWN_SPREAD, SPAWN_SPREAD)
		table.insert(points, self:_onFloor(self.standLocal + face * ahead + side * across))
	end
	return points
end

-- Takes, one after another, until Destroy. The one shooter for them all,
-- made once and set back at the start of each, rather than the avatar, the
-- gun and its first-person model copied again every few seconds.
function TeslaVideo:_run()
	local shooter = nil
	while self.playing do
		local stand = self:_onFloor(self.standLocal)
		local face = self.floor.CFrame:VectorToWorldSpace(self.faceLocal)
		local place = CFrame.lookAt(stand, stand + face)
		if shooter and shooter.model.Parent then
			shooter:reset(place)
		else
			shooter = VideoShooter.new(self.folder, place)
			if not (shooter and shooter:target()) then
				if shooter then
					shooter:Destroy()
					shooter = nil
				end
				task.wait(RETRY)
				continue
			end
		end

		local horde = VideoHorde.new(self.folder, RIG, HEALTH, SPEED)
		if not horde:ready() then
			-- Nothing to show it with (VideoHorde has said why)
			self.playing = false
			break
		end

		-- Filmed through its eyes (view)
		self.shooter = shooter
		self:_playTake(shooter, horde)
		horde:clear()
	end

	self.shooter = nil
	if shooter then
		shooter:Destroy()
	end
end

-- One take, start to finish; returns once it is over or the video is stopped
function TeslaVideo:_playTake(shooter, horde)
	local stats = self.stats
	local points = self:_spawnPoints()
	local spawned = 0
	local started = os.clock()
	local nextSpawnAt = started
	local nextShotAt = started
	local firing = false
	local endsAt = nil
	local done = false

	local openFire = math.min(OPEN_FIRE, stats.range)
	local target = shooter:target()

	-- The nearest zombie out of the ground within `reach` of the shooter
	local function nearest(out, reach: number)
		local best, bestDistance = nil, reach * reach
		local from = shooter.at
		for _, entity in out do
			local at = VideoHorde.drawnAt(entity)
			local dx, dz = at.X - from.X, at.Z - from.Z
			local distance = dx * dx + dz * dz
			if distance <= bestDistance then
				best, bestDistance = entity, distance
			end
		end
		return best
	end

	-- Whether `entity` is still up and within `reach` of the shooter
	local function inReach(entity, reach: number): boolean
		if entity.dead then
			return false
		end
		local at = VideoHorde.drawnAt(entity)
		local dx, dz = at.X - shooter.at.X, at.Z - shooter.at.Z
		return dx * dx + dz * dz <= reach * reach
	end

	-- The zombie it has its eye on: kept until it is down or out of reach, so
	-- the view settles on one and stays, rather than darting to whichever is
	-- nearest at every strike
	local aimedAt = nil

	-- Every frame: once it has opened fire, its eye on a zombie -- the same
	-- one while it lasts, then the nearest -- and turning to follow it
	local function aim()
		local out = horde:out()
		if not firing then
			if os.clock() - started < HOLD_FIRE or not nearest(out, openFire) then
				return
			end
			firing = true
		end
		if not (aimedAt and inReach(aimedAt, stats.range)) then
			aimedAt = nearest(out, stats.range)
		end
		-- One right up close comes first, whoever it had its eye on
		local close = nearest(out, POINT_BLANK)
		if close then
			aimedAt = close
		end
		if aimedAt then
			shooter:faceToward(VideoHorde.drawnAt(aimedAt))
		end
	end

	-- One strike: at the zombie it has its eye on, once the view has come
	-- round onto it (FIRE_CONE), forking through the rest
	local function strike(): boolean
		local first = aimedAt
		if not (first and inReach(first, stats.range)) then
			return false
		end
		if shooter:aimError(VideoHorde.drawnAt(first)) > FIRE_CONE then
			return false
		end

		local out = horde:out()
		shooter:shoot()

		local candidates = {}
		for _, entity in out do
			table.insert(candidates, { id = entity, position = VideoHorde.drawnAt(entity) })
		end
		local links, damage = teslaChain(candidates, first, stats)

		local function muzzle()
			return shooter:muzzlePosition()
		end
		for _, link in links do
			local fromEntity, toEntity, tier = link[1], link[2], link[3]
			local from = if fromEntity == 0 then muzzle else function()
				return VideoHorde.drawnAt(fromEntity)
			end
			teslaArcs.draw(from, function()
				return VideoHorde.drawnAt(toEntity)
			end, tier)
		end
		zapAt(VideoHorde.drawnAt(first))

		for _, link in links do
			local entity = link[2]
			horde:strike(entity, damage[entity])
		end
		return true
	end

	local connection = RunService.RenderStepped:Connect(Profiler.wrap("TeslaVideo.Take", function(dt)
		if not self.playing then
			done = true
			return
		end
		local now = os.clock()

		-- The next one appearing, on the stagger
		while spawned < COUNT and now >= nextSpawnAt do
			spawned += 1
			local at = points[spawned]
			horde:spawn(at, Vector3.new(target.Position.X - at.X, 0, target.Position.Z - at.Z), target)
			nextSpawnAt += SPAWN_STAGGER
		end

		horde:step(dt)
		aim()
		shooter:step(dt)

		if now >= nextShotAt then
			nextShotAt = if strike() then now + stats.interval else now
		end

		-- All up and all down: held on the bodies, then over
		if spawned >= COUNT and horde:count() == 0 then
			endsAt = endsAt or now + HOLD
		end
		if (endsAt and now >= endsAt) or now - started >= TAKE_LIMIT then
			done = true
		end
	end))

	while not done do
		task.wait()
	end
	connection:Disconnect()
end

function TeslaVideo:Destroy()
	self.playing = false
	-- The take's own loop takes its shooter and horde away as it stops; the
	-- folder goes after it, with anything left in it
	task.delay(0.1, function()
		self.folder:Destroy()
	end)
end

return TeslaVideo
