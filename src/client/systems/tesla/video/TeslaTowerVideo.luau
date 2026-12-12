--!nonstrict

--[=[
	The tesla tower's video, on the left of its sign's card (upgradeDetailCard,
	info.video; the user, 12-03: "on that info sign i should have the video on
	the left side of that panel" -- "bring from lobby that video style of tesla
	gun, and reuse it for tesla tower"). Made the way the lobby's Tesla gun
	video is: played live on a stage of its own in the world, with the round's
	own zombies (VideoHorde: the Blime, drawn by its own renderer) and the
	tower's own arcs (teslaArcs), and filmed into the card (TeslaVideoFeed).

	One take, over and over, filmed from low at the tower's right, drifting
	in through the take (view), the tower big on the left of the picture and
	the horde walking in from the right:
	  1. The tower -- the place's own model, ReplicatedStorage.Assets
	     .TeslaTowers.TeslaTowerModel -- stands on the stage's floor.
	  2. COUNT level-1 zombies appear one after another SPAWN_NEAR to SPAWN_FAR
	     ahead of it, up to SPAWN_SPREAD either side, and walk at it.
	  3. It strikes as a placed one does in a round (Turret): every
	     1 / firerate seconds, at the zombie it is on while that one is in
	     range, otherwise the nearest in range, held ready while there is
	     none; damage / firerate a strike, forking through the horde the
	     tower's way (teslaChain) out of its Shooting attachment. Every zombie
	     struck shakes, takes the damage, and dies of the shock when its
	     health is gone.
	  4. With the last one down, HOLD, and again.

	Its numbers are the tower's level 1 (TeslaTowerConfig) and the zombies'
	are the Blime's, so it shows the tower as it really is. What keeps them off
	it is the scene -- how many come and how quickly -- never the tower.
	Simulated over 300 takes at these numbers (the lobby's, 12-03): none
	reached it, the nearest came about 13 studs off, a strike forked through 4
	to 5 of them, a take ran about 10 s.

	The stage is an invisible floor, as the lobby's is (its picture shows the
	tower and the horde over the card's own box), at STAGE_AT: far off the map
	and out of everyone's sight. It is made for the video and goes with it, and
	nothing of it is heard: no sound is played for it.

	Purely on this client: nothing in it is anyone else's, and it is all gone
	again with Destroy.

	  local video = TeslaTowerVideo.show(container)
	                                  playing in `container`, filling it, from
	                                  the top of a take; nil, with a warning, if
	                                  there is nothing to show it with
	  video:Destroy()                 stopped and gone
	  TeslaTowerVideo.preload()       its models fetched ahead of time
]=]

local RunService = shared("RunService")
local Profiler = shared("Profiler")
local ReplicatedStorage = shared("ReplicatedStorage")
local ContentProvider = game:GetService("ContentProvider")
local TeslaTowerConfig = shared("TeslaTowerConfig")
local TeslaVideoFeed = shared("TeslaVideoFeed")
local VideoHorde = shared("VideoHorde")
local teslaChain = shared("teslaChain")
local teslaArcs = shared("teslaArcs")

-- The tower: the place's model, where every client finds it
local TOWER_FOLDER = "TeslaTowers"
local TOWER_MODEL = "TeslaTowerModel"
-- The attachment its arcs leave from (Projectile's muzzle); without one,
-- the top of the model
local MUZZLE = "Shooting"

-- A strike stored up for no more than this many, as the Turret's cadence is
local MAX_BACKLOG = 2

-- The zombies: the level-1 rig, its health and walking speed (its
-- Configuration in ServerStorage.Enemies)
local RIG = "Blime"
local HEALTH = 200
local SPEED = 6
local COUNT = 12
-- Seconds between one appearing and the next
local SPAWN_STAGGER = 0.6
-- Where they appear, ahead of the tower in studs: SPAWN_NEAR to SPAWN_FAR
-- down the floor, and up to SPAWN_SPREAD either side -- a narrow lane, so
-- the close camera has all of them where they go down (12-03; simulated:
-- none reach the tower at 6 to 12 either side alike). Nearer than 32 they
-- reach it nearly every take, at its real numbers.
local SPAWN_NEAR = 32
local SPAWN_FAR = 44
local SPAWN_SPREAD = 7
-- Studs past the tower's base a zombie stops to swing at it
local REACH_PAST = 1.6

-- The stage: where the first one up stands, far off the map and out of sight
-- (the middle of its floor), how far along X another up at once stands from
-- it, and its floor's size across (studs), round the take
local STAGE_AT = Vector3.new(20000, 600, 20000)
local STAGE_APART = 400
local FLOOR_SIZE = 140
local FLOOR_THICKNESS = 1

--[=[
	The camera (the user, 12-03: "change the camera position to make it look
	cooler" -- "the zombies are too far"): low at the tower's right, a little
	ahead of it, looking across the lane and on down it -- the tower big at
	the picture's left, its orb near the top; the zombies walking in past
	the right edge and going down in the middle, near and big (about 8 pixels
	a stud of the box there, against 5 from behind the tower). Through a take
	it drifts in, eased in and out over PUSH_TIME, from CAMERA_FROM to
	CAMERA_TO -- { ahead, right, up } of the tower's base, in studs -- and
	cuts back with the next take; looking all the while at the point LOOK --
	{ ahead, left, up } -- at this field of view.

	Picked by a search over camera spots for the card's 280 x 154 box
	(scratchpad search.py, frame3.py), held at both ends of the drift: the
	orb and the column in it, and everywhere they go down (12 to 22 ahead,
	across the lane) in it, clear of the edges. Further in than CAMERA_TO
	the orb goes out of the picture.
]=]
local CAMERA_FROM = { ahead = 5, right = 22, up = 6.5 }
local CAMERA_TO = { ahead = 8, right = 20, up = 6 }
local LOOK = { ahead = 12, left = 4, up = 4 }
local PUSH_TIME = 12
local FIELD_OF_VIEW = 45

-- Studs round where the take plays that its feed still shows arcs and damage
-- numbers in (area): the round's own, in the world too, never in it
local AREA_MARGIN = 8

-- Seconds held on the bodies after the last one is down, before the next take
local HOLD = 2.5
-- A take that has gone on this long, whatever is left of it, starts over
local TAKE_LIMIT = 45

-- Its level 1, as a placed one strikes (Turret): damage a strike, the fork,
-- reach and cadence
local LEVEL = TeslaTowerConfig.Capacity[1]
local CHAIN = TeslaTowerConfig.Chain
local STATS = {
	damage = LEVEL.damage / LEVEL.firerate,
	branches = CHAIN.branches,
	depth = CHAIN.depth,
	falloff = CHAIN.falloff,
	jump = CHAIN.range,
}
local RANGE = LEVEL.radius
local INTERVAL = 1 / LEVEL.firerate

-- The stages up now, by their slot along X (STAGE_APART)
local slots: { [number]: boolean } = {}

-- The tower's model in Assets, or nil
local function towerTemplate(): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild(TOWER_FOLDER)
	local model = folder and folder:FindFirstChild(TOWER_MODEL)
	return if model and model:IsA("Model") then model else nil
end

local TeslaTowerVideo = {}
TeslaTowerVideo.__index = TeslaTowerVideo

-- The tower's and the zombie's models fetched ahead of time, as the sign goes
-- up (TeslaTowerController), so the first take has nothing still arriving
function TeslaTowerVideo.preload()
	local assets = {}
	local template = towerTemplate()
	if template then
		table.insert(assets, template)
	end
	local rig = VideoHorde.rigTemplate(RIG)
	if rig then
		table.insert(assets, rig)
	end
	if #assets > 0 then
		ContentProvider:PreloadAsync(assets)
	end
end

--[=[
	The video playing in `container` from now until Destroy: its stage put up,
	the first take started and filmed into it. Nil, with a warning, if the
	place has no tower to show.
]=]
function TeslaTowerVideo.show(container: GuiObject)
	local template = towerTemplate()
	if not template then
		warn(("[TeslaVideo] no ReplicatedStorage.Assets.%s.%s for the tower's video"):format(TOWER_FOLDER, TOWER_MODEL))
		return nil
	end

	local slot = 1
	while slots[slot] do
		slot += 1
	end
	slots[slot] = true

	local self = setmetatable({ slot = slot, playing = true }, TeslaTowerVideo)
	self:_buildStage(STAGE_AT + Vector3.new(STAGE_APART * (slot - 1), 0, 0), template)

	local folder = Instance.new("Folder")
	folder.Name = "TeslaTowerVideoTake"
	folder.Parent = workspace
	self.folder = folder

	task.spawn(function()
		self:_run()
	end)

	local middle, radius = self:area()
	self.feed = TeslaVideoFeed.new(self.stage, folder, function()
		return self:view()
	end, container, middle, radius)
	return self
end

--[=[
	The stage round `middle`: its invisible floor -- what the zombies' renderer
	finds the ground by -- and the tower on it, a copy of the place's in nobody's
	way, its base on the floor, facing down it toward where the horde comes
	from; and what the take needs of the tower -- the part the zombies go for,
	how close they come, where its arcs leave.
]=]
function TeslaTowerVideo:_buildStage(middle: Vector3, template: Model)
	local stage = Instance.new("Model")
	stage.Name = "TeslaTowerVideoStage"

	local floor = Instance.new("Part")
	floor.Name = "Floor"
	floor.Anchored = true
	floor.CanCollide = false
	floor.CanTouch = false
	floor.CastShadow = false
	floor.Transparency = 1
	floor.Size = Vector3.new(FLOOR_SIZE, FLOOR_THICKNESS, FLOOR_SIZE)
	floor.CFrame = CFrame.new(middle - Vector3.new(0, FLOOR_THICKNESS / 2, 0))
	floor.Parent = stage

	-- Facing down the floor (-Z), standing back from its middle by half the
	-- take's length, so the take is in the middle of it
	local front = -Vector3.zAxis
	local base = middle - front * (SPAWN_FAR / 2)

	local model = template:Clone()
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BaseScript") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
		end
	end
	model:PivotTo(CFrame.lookAt(base, base + front))
	-- Lifted until its lowest point is on the floor
	local box, boxSize = model:GetBoundingBox()
	model:PivotTo(model:GetPivot() + Vector3.new(0, base.Y - (box.Position.Y - boxSize.Y / 2), 0))
	model.Parent = stage

	stage.Parent = workspace

	self.stage = stage
	self.floor = floor
	self.front = front
	self.base = base
	self.towerTop = base + Vector3.new(0, boxSize.Y, 0)
	self.reach = math.max(boxSize.X, boxSize.Z) / 2 + REACH_PAST
	self.chase = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
	local muzzle = model:FindFirstChild(MUZZLE, true)
	self.muzzle = if muzzle and muzzle:IsA("Attachment") then muzzle else nil
end

-- Where its arcs leave from right now
function TeslaTowerVideo:_muzzlePosition(): Vector3
	local muzzle = self.muzzle
	if muzzle and muzzle.Parent then
		return muzzle.WorldPosition
	end
	return self.towerTop
end

-- Where the video is filmed from now, and its field of view
-- (TeslaVideoFeed): low at the tower's right, drifted in as far as the take
-- has run (PUSH_TIME)
function TeslaTowerVideo:view(): (CFrame, number)
	local base, front = self.base, self.front
	-- (front across up)
	local right = Vector3.new(-front.Z, 0, front.X)

	local t = if self.takeStartedAt then math.clamp((os.clock() - self.takeStartedAt) / PUSH_TIME, 0, 1) else 0
	local eased = (1 - math.cos(math.pi * t)) / 2
	local function at(key: string): number
		return CAMERA_FROM[key] + (CAMERA_TO[key] - CAMERA_FROM[key]) * eased
	end

	local eye = base + front * at("ahead") + right * at("right") + Vector3.yAxis * at("up")
	local look = base + front * LOOK.ahead - right * LOOK.left + Vector3.yAxis * LOOK.up
	return CFrame.lookAt(eye, look), FIELD_OF_VIEW
end

-- Where the take plays, as a middle and the studs round it (TeslaVideoFeed
-- shows no arc or damage number further off)
function TeslaTowerVideo:area(): (Vector3, number)
	local middle = self.base + self.front * (SPAWN_FAR / 2)
	local radius = math.sqrt((SPAWN_FAR / 2) ^ 2 + SPAWN_SPREAD ^ 2) + AREA_MARGIN
	return middle, radius
end

-- Every zombie's place to appear, anywhere at random ahead of the tower and
-- across, new every take
function TeslaTowerVideo:_spawnPoints(): { Vector3 }
	local random = Random.new()
	local front = self.front
	local side = Vector3.new(-front.Z, 0, front.X)
	local points = {}
	for _ = 1, COUNT do
		local ahead = random:NextNumber(SPAWN_NEAR, SPAWN_FAR)
		local across = random:NextNumber(-SPAWN_SPREAD, SPAWN_SPREAD)
		table.insert(points, self.base + front * ahead + side * across)
	end
	return points
end

-- Takes, one after another, until Destroy
function TeslaTowerVideo:_run()
	while self.playing do
		local horde = VideoHorde.new(self.folder, RIG, HEALTH, SPEED, self.reach)
		if not horde:ready() then
			-- Nothing to show it with (VideoHorde has said why)
			self.playing = false
			break
		end
		self:_playTake(horde)
		horde:clear()
	end
end

-- One take, start to finish; returns once it is over or the video is stopped
function TeslaTowerVideo:_playTake(horde)
	local points = self:_spawnPoints()
	local spawned = 0
	local started = os.clock()
	-- The camera's push starts over with it (view)
	self.takeStartedAt = started
	local nextSpawnAt = started
	-- Loaded from the start: it strikes the moment one walks into range
	local sinceStrike = INTERVAL
	local endsAt = nil
	local done = false
	local base = self.base
	local rangeSq = RANGE * RANGE

	local function distanceSq(entity): number
		local at = VideoHorde.drawnAt(entity)
		local dx, dz = at.X - base.X, at.Z - base.Z
		return dx * dx + dz * dz
	end

	-- The zombie it is on: the same one while it is up and in range, then
	-- the nearest in range (Turret:_acquire)
	local onTarget = nil
	local function acquire(out)
		if onTarget and not onTarget.dead and distanceSq(onTarget) <= rangeSq then
			return onTarget
		end
		onTarget = nil
		local best = rangeSq
		for _, entity in out do
			local distance = distanceSq(entity)
			if distance <= best then
				onTarget, best = entity, distance
			end
		end
		return onTarget
	end

	-- One strike, forking through the rest; whether there was anything to strike
	local function strike(): boolean
		local out = horde:out()
		local first = acquire(out)
		if not first then
			return false
		end

		local candidates = {}
		for _, entity in out do
			table.insert(candidates, { id = entity, position = VideoHorde.drawnAt(entity) })
		end
		local links, damage = teslaChain(candidates, first, STATS)

		local function muzzle()
			return self:_muzzlePosition()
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

		for _, link in links do
			local entity = link[2]
			horde:strike(entity, damage[entity])
		end
		return true
	end

	local connection = RunService.RenderStepped:Connect(Profiler.wrap("TeslaVideo.TowerTake", function(dt)
		if not self.playing then
			done = true
			return
		end
		local now = os.clock()

		-- The next one appearing, on the stagger, facing the tower
		while spawned < COUNT and now >= nextSpawnAt do
			spawned += 1
			local at = points[spawned]
			horde:spawn(at, Vector3.new(base.X - at.X, 0, base.Z - at.Z), self.chase)
			nextSpawnAt += SPAWN_STAGGER
		end

		horde:step(dt)

		-- Its cadence, as the Turret keeps it: carried over rather than
		-- zeroed, but never more than MAX_BACKLOG strikes owed; with nothing in
		-- range, held ready
		sinceStrike += dt
		if sinceStrike >= INTERVAL then
			if strike() then
				sinceStrike -= INTERVAL
				if sinceStrike > INTERVAL * MAX_BACKLOG then
					sinceStrike = 0
				end
			else
				sinceStrike = INTERVAL
			end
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

function TeslaTowerVideo:Destroy()
	if not self.playing and not self.feed then
		return
	end
	self.playing = false
	if self.feed then
		self.feed:Destroy()
		self.feed = nil
	end
	-- The take's own loop takes its horde away as it stops; the stage and the
	-- take's folder go after it, with anything left in them, and its slot
	-- with them
	task.delay(0.1, function()
		self.folder:Destroy()
		self.stage:Destroy()
		slots[self.slot] = nil
	end)
end

return TeslaTowerVideo
