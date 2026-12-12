--!nonstrict

--[=[
	The zombies of the tesla tower's video on its sign's card
	(TeslaTowerVideo; the lobby's Tesla video's, 12-03): the round's own,
	drawn by their own renderer, with nothing behind them but this.

	Each is the rig from Assets.Rigs and the renderer the gameplay place draws
	that rig with (BaseRenderer and its kind), driven the way NPCSystem drives
	it there -- OnSpawn, OnStateChanged, OnMove every frame with the parts all
	moved by one BulkMoveTo, OnCustomDataChanged for a hit, Electrocute for an
	arc, OnDespawn to die -- so it walks, flinches, shakes and goes down
	exactly as it does in a round. Not its climb out of the ground: it just
	appears, standing, and sets off. Where NPCSystem takes all that from the
	server, this works it out: it walks straight at what it is told to go for,
	and stops to swing at it once it is there.

	Purely a picture, on this client alone: nothing in it collides, no raycast
	finds it -- the renderer's own ground rays and the guns among them -- and
	NPCSystem knows nothing of it.
]=]

local ReplicatedStorage = shared("ReplicatedStorage")
local viewCamera = shared("viewCamera")

-- Where the rigs are: ReplicatedStorage.Rigs (withMob), or Assets.Rigs as
-- the lobby keeps them
local RIGS_FOLDER = "Rigs"

local function rigsFolder(): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	return (assets and assets:FindFirstChild(RIGS_FOLDER)) or ReplicatedStorage:FindFirstChild(RIGS_FOLDER)
end

-- How close, in studs, one walks before stopping to swing
local REACH = 3.5
-- How close two may walk, in studs, before they are pushed apart: the server
-- keeps its zombies from walking through each other too (npcCollision)
local PERSONAL_SPACE = 2.6

local VideoHorde = {}
VideoHorde.__index = VideoHorde

-- The rig `rigName` the zombies are copied from, or nil
function VideoHorde.rigTemplate(rigName: string): Model?
	local rigs = rigsFolder()
	local rig = rigs and rigs:FindFirstChild(rigName)
	return if rig and rig:IsA("Model") then rig else nil
end

--[=[
	A horde of the rig `rigName` -- each `health` strong and walking `speed`
	studs a second -- drawn in `parent`. Each stops to swing `reach` studs
	from the middle of what it goes for (REACH, unless told: the tower is
	wider than a player).
]=]
function VideoHorde.new(parent: Instance, rigName: string, health: number, speed: number, reach: number?)
	local rig = VideoHorde.rigTemplate(rigName)
	if not rig then
		warn(("[TeslaVideo] no ReplicatedStorage.%s.%s for the video's zombies"):format(RIGS_FOLDER, rigName))
	end
	local renderer = shared(rigName)

	return setmetatable({
		parent = parent,
		rig = rig,
		renderer = renderer,
		health = health,
		speed = speed,
		reach = reach or REACH,
		-- In the order they came, the dead left out
		living = {},
		-- Reused every frame for the BulkMoveTo
		parts = {},
		cframes = {},
	}, VideoHorde)
end

-- Whether it has a rig and a renderer to make zombies with
function VideoHorde:ready(): boolean
	return self.rig ~= nil and type(self.renderer) == "table" and self.renderer.new ~= nil
end

--[=[
	One zombie, climbing out of the ground at `position` -- on the floor --
	facing along `facing`. It goes for `chase` (a part) once it is out.
]=]
function VideoHorde:spawn(position: Vector3, facing: Vector3, chase: BasePart?)
	if not self:ready() then
		return nil
	end

	local model = self.rig:Clone()
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
		end
	end

	-- CFrame.Angles(0, yaw, 0) looks along (-sin yaw, 0, -cos yaw), as the
	-- server works the spawn facing out
	local yaw = math.atan2(-facing.X, -facing.Z)

	-- What NPCSystem keeps for each NPC, as much of it as the renderer reads
	local entity = {
		model = model,
		position = position,
		lastPosedPosition = position,
		state = "Chase",
		spawnYaw = yaw,
		chase = chase,
		health = self.health,
		maxHealth = self.health,
		cameraDistSq = 0,
		dead = false,
	}

	local render = self.renderer.new(model)
	entity.render = render
	-- Already up: no climb out of the ground (BaseRenderer's rise is over
	-- before it starts), walking from the first frame
	render.spawnStart = false
	render:OnSpawn(position, entity)
	render:OnStateChanged("Chase", entity)

	-- Standing on the floor where it appears, facing the way it will walk
	local standing = position + Vector3.new(0, render.groundOffset or 0, 0)
	model:PivotTo(CFrame.new(standing) * CFrame.Angles(0, yaw + (render.yawOffset or 0), 0))
	model.Parent = self.parent

	table.insert(self.living, entity)
	return entity
end

-- The zombies still standing, walking or swinging, in the order they came
function VideoHorde:out(): { any }
	return table.clone(self.living)
end

-- How many are still standing
function VideoHorde:count(): number
	return #self.living
end

-- Where `entity` is drawn right now: the pivot its renderer last put it at
function VideoHorde.drawnAt(entity): Vector3
	local render = entity.render
	return (render and render.lastPosition) or entity.position
end

function VideoHorde:_setState(entity, state: string)
	entity.state = state
	entity.render:OnStateChanged(state, entity)
end

-- One frame: each walks on toward what it is after, and is posed
function VideoHorde:step(dt: number)
	local living = self.living

	-- Walking: straight at its target, until in reach
	local reach = self.reach
	for _, entity in living do
		local chase = entity.chase
		if not (chase and chase.Parent) then
			continue
		end
		local to = Vector3.new(chase.Position.X - entity.position.X, 0, chase.Position.Z - entity.position.Z)
		local distance = to.Magnitude
		if distance > reach then
			local stride = math.min(self.speed * dt, distance - reach)
			entity.position += to.Unit * stride
			if entity.state ~= "Chase" then
				self:_setState(entity, "Chase")
			end
		elseif entity.state ~= "Attack" then
			self:_setState(entity, "Attack")
		end
	end

	-- Kept out of each other's way: two too close are pushed apart, half each
	for i = 1, #living do
		local a = living[i]
		for j = i + 1, #living do
			local b = living[j]
			local apart = Vector3.new(b.position.X - a.position.X, 0, b.position.Z - a.position.Z)
			local distance = apart.Magnitude
			if distance < PERSONAL_SPACE then
				local push = if distance > 1e-3 then apart.Unit else Vector3.xAxis
				local overlap = (PERSONAL_SPACE - distance) / 2
				a.position -= push * overlap
				b.position += push * overlap
			end
		end
	end

	-- Posed, and all moved at once, as NPCSystem does -- how near each is
	-- judged from whatever is showing it (viewCamera: the camera nearest it)
	local parts, cframes = self.parts, self.cframes
	local count = 0
	for _, entity in living do
		local toCamera = entity.position - (viewCamera.position(entity.position) or Vector3.zero)
		entity.cameraDistSq = toCamera:Dot(toCamera)

		local part, cframe = entity.render:OnMove(entity.lastPosedPosition, entity.position, dt, entity)
		entity.lastPosedPosition = entity.position
		if part and cframe then
			count += 1
			parts[count] = part
			cframes[count] = cframe
		end
	end
	for index = count + 1, #parts do
		parts[index] = nil
		cframes[index] = nil
	end
	if count > 0 then
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

--[=[
	An arc lands on `entity` for `damage`: it shakes with the shock, takes the
	hit -- the number, the flash, the flinch, as the server's health update
	brings them in a round -- and, out of health, dies of it (the renderer's
	shocked death). Returns whether that killed it.
]=]
function VideoHorde:strike(entity, damage: number): boolean
	if entity.dead then
		return false
	end
	local render = entity.render

	render:Electrocute()
	entity.health = math.max(entity.health - damage, 0)
	if render.OnCustomDataChanged then
		render:OnCustomDataChanged({ health = entity.health, lastDamage = damage })
	end

	if entity.health > 0 then
		return false
	end

	-- Dead, as NPCSystem kills one: out of the living, its state Death, then
	-- handed to its death -- killed, so it goes down rather than vanishing
	entity.dead = true
	local index = table.find(self.living, entity)
	if index then
		table.remove(self.living, index)
	end
	entity.state = "Death"
	render:OnStateChanged("Death", entity)
	render.killed = true
	render:OnDespawn()
	return true
end

-- Every zombie still standing taken away at once
function VideoHorde:clear()
	for _, entity in self.living do
		entity.dead = true
		entity.render:OnDespawn()
	end
	table.clear(self.living)
end

return VideoHorde
