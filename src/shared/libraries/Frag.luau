--!nonstrict

--[=[
	Breaks a model of parts apart where blasts hit it: the mine.

	Each blast splits the parts it reaches in half, again and again, until the
	pieces inside the blast can be taken away and the ones just outside it are
	left standing. Two things keep that from wearing the mine down over a night:

	  - Blasts queue. One that lands while another is still being carved waits
	    its turn rather than cutting the first one off -- cancelling left the
	    first blast's half-split pieces out of the world, which is what punched
	    holes bigger than any bomb. Each blast looks up its rock when its turn
	    comes, so it carves what the ones before it left.

	  - Pieces merge back. A blast leaves hundreds of small pieces round its
	    edge, and left alone they pile up all night. Once the blasts have settled,
	    pieces around where they landed are joined back into bigger blocks
	    wherever two of them share a whole face and are alike in every way --
	    the same look, the same layer. Fewer parts, same shape.
]=]

local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")

local VOXEL_SIZE = 1.1
local EPSILON = 0.001

-- Parts carved per frame, across every queued blast
local PARTS_PER_FRAME = 100

-- How long the blasts must have been quiet before merging starts, in seconds
local MERGE_DELAY = 2
-- How far past a blast's edge pieces are looked at for merging, in studs
local MERGE_MARGIN = VOXEL_SIZE * 4
-- Merging's share of a frame, in seconds: it gives the frame back after this
-- and carries on in the next one
local MERGE_FRAME_BUDGET = 0.002
-- Merging rounds per pass. Each round joins pairs, so pieces regrow by
-- doubling: enough rounds to rebuild a block from the smallest pieces.
local MERGE_MAX_ROUNDS = 24

-- Positions and sizes from repeated halving carry rounding error; compared at
-- this many studs
local KEY_PRECISION = 1000

local FragmentationClass = {}
FragmentationClass.__index = FragmentationClass

function FragmentationClass.new(baseInstance: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "_FRAGMENTS_"
	folder.Parent = baseInstance.Parent

	local fragments = baseInstance:Clone()
	fragments.Parent = folder

	baseInstance.Parent = nil

	local self = setmetatable({
		BaseInstance = baseInstance,
		BaseFolder = folder,
		Fragments = fragments,

		TotalVolume = 0,
		SectionVolumes = {},

		_params = nil,

		-- Blasts waiting their turn, oldest first, and the one being carved
		_jobs = {},
		_current = nil,
		_runner = nil,

		-- Where blasts have landed since the last merge: { { pos, radius } }
		_dirty = {},
		-- Bumped whenever a blast arrives, so a merge waiting to start -- or
		-- one under way -- can tell it has been overtaken and stand down
		_mergeToken = 0,
	}, FragmentationClass)

	for _, v in ipairs(self.BaseInstance:GetDescendants()) do
		if v:IsA("BasePart") and v.Transparency < 1 then
			self.TotalVolume += v.Size.X * v.Size.Y * v.Size.Z
		end
	end

	for _, child in ipairs(self.BaseInstance:GetChildren()) do
		local volume = 0
		for _, part in ipairs(child:GetDescendants()) do
			if part:IsA("BasePart") and part.Transparency < 1 then
				volume += part.Size.X * part.Size.Y * part.Size.Z
			end
		end
		local idx = tonumber(child.Name)
		if idx then
			self.SectionVolumes[idx] = volume
		end
	end

	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { folder }
	self._params = params

	return self
end

function FragmentationClass:GetTotalVolume()
	return self.TotalVolume
end

function FragmentationClass:GetSectionVolume(sectionIndex: number)
	return self.SectionVolumes[sectionIndex]
end

-- Splits a part along its longest axis
local function BinarySplitPart(part: BasePart): { BasePart }
	local size = part.Size
	local maxSize = math.max(size.X, size.Y, size.Z)

	local maxAxis
	if math.abs(maxSize - size.X) <= EPSILON then
		maxAxis = Vector3.new(1, 0, 0)
	elseif math.abs(maxSize - size.Y) <= EPSILON then
		maxAxis = Vector3.new(0, 1, 0)
	else
		maxAxis = Vector3.new(0, 0, 1)
	end

	local partA = part:Clone()
	local partB = part:Clone()

	partA.Size = partA.Size - (partA.Size * maxAxis) / 2
	partB.Size = partB.Size - (partB.Size * maxAxis) / 2

	partA.CFrame = partA.CFrame * CFrame.new(maxAxis * (partA.Size / 2))
	partB.CFrame = partB.CFrame * CFrame.new(-maxAxis * (partB.Size / 2))

	return { partA, partB }
end

-- Takes item `index` out of a list in one step, by moving the last item into
-- its place. The order of what is left does not matter to the carve, and
-- shifting everything down -- table.remove -- made a big blast quadratic.
local function swapRemove(list: { any }, index: number)
	local last = #list
	list[index] = list[last]
	list[last] = nil
end

--[=[
	Starts the blast at the front of the queue: looks up the rock in it now,
	after every blast before it has been carved.
]=]
function FragmentationClass:_startJob(job)
	local queue = workspace:GetPartBoundsInRadius(job.pos, job.radius, self._params)

	for i = #queue, 1, -1 do
		local p = queue[i]
		if not p:IsA("BasePart") or p.Transparency >= 1 or p.CanQuery == false then
			swapRemove(queue, i)
		elseif job.canBreak and not job.canBreak(p) then
			swapRemove(queue, i)
		end
	end

	job.queue = queue
	job.idx = 1
	job.particles = {}
	job.volume = 0
	self._current = job
end

--[=[
	Carves up to `budget` parts of the current blast. Returns how many it got
	through, and whether the blast is finished.
]=]
function FragmentationClass:_stepJob(job, budget: number): (number, boolean)
	local queue = job.queue
	local pos = job.pos
	local reachOf = job.radiusOf
	local processed = 0

	while job.idx <= #queue and processed < budget do
		processed += 1

		local idx = job.idx
		local currentPart = queue[idx]
		local currentSize = currentPart.Size
		local currentCF = currentPart.CFrame
		-- How far the blast reaches into this part's rock: the same for all of
		-- it, or its own (radiusOf) -- never past where the blast looked
		local radius = if reachOf then math.min(reachOf(currentPart), job.radius) else job.radius

		local centerDist = (currentPart.Position - pos).Magnitude
		local maxExtent = currentSize.Magnitude * 0.5
		if centerDist > radius + maxExtent + EPSILON then
			job.idx += 1
			continue
		end

		local isInside = true
		local halfSize = currentSize * 0.5

		for x = -1, 1, 2 do
			for y = -1, 1, 2 do
				for z = -1, 1, 2 do
					local cornerWorld = currentCF:PointToWorldSpace(
						Vector3.new(x * halfSize.X, y * halfSize.Y, z * halfSize.Z)
					)
					if (cornerWorld - pos).Magnitude >= radius + EPSILON + VOXEL_SIZE * 2 then
						isInside = false
						break
					end
				end
				if not isInside then
					break
				end
			end
			if not isInside then
				break
			end
		end

		local isVoxel = currentSize.X <= VOXEL_SIZE and currentSize.Y <= VOXEL_SIZE and currentSize.Z <= VOXEL_SIZE

		if isInside or isVoxel then
			swapRemove(queue, idx)
			currentPart.Parent = nil
			job.particles[#job.particles + 1] = currentPart
			job.volume += currentSize.X * currentSize.Y * currentSize.Z
		else
			swapRemove(queue, idx)

			local newParts = BinarySplitPart(currentPart)
			for _, newPart in ipairs(newParts) do
				local cf = newPart.CFrame
				local size = newPart.Size
				local localPos = cf:PointToObjectSpace(pos)
				localPos = Vector3.new(
					math.clamp(localPos.X, -size.X / 2, size.X / 2),
					math.clamp(localPos.Y, -size.Y / 2, size.Y / 2),
					math.clamp(localPos.Z, -size.Z / 2, size.Z / 2)
				)
				if (cf:PointToWorldSpace(localPos) - pos).Magnitude <= radius then
					queue[#queue + 1] = newPart
				else
					newPart.Parent = self.BaseFolder
				end
			end

			currentPart:Destroy()
		end
	end

	return processed, job.idx > #queue
end

-- Rounds the blast off: what it never needed to cut is put back, and the
-- caller hears how much it cleared
function FragmentationClass:_finishJob(job)
	for _, leftover in ipairs(job.queue) do
		leftover.Parent = self.BaseFolder
	end

	table.insert(self._dirty, { pos = job.pos, radius = job.radius })

	if job.callback then
		task.spawn(job.callback, job.particles, job.volume)
	end
end

--[=[
	The one runner for every queued blast: carves PARTS_PER_FRAME parts a
	frame, finishing blasts in the order they landed, and goes quiet -- then
	schedules a merge -- once the queue is empty.
]=]
function FragmentationClass:_ensureRunner()
	if self._runner then
		return
	end

	self._runner = RunService.Heartbeat:Connect(Profiler.wrap("FX.Frag", function()
		local budget = PARTS_PER_FRAME

		while budget > 0 do
			local job = self._current
			if not job then
				job = table.remove(self._jobs, 1)
				if not job then
					break
				end
				self:_startJob(job)
			end

			local used, done = self:_stepJob(job, budget)
			budget -= used

			if done then
				self._current = nil
				self:_finishJob(job)
			elseif used == 0 then
				break
			end
		end

		if not self._current and #self._jobs == 0 then
			self._runner:Disconnect()
			self._runner = nil
			self:_scheduleMerge()
		end
	end))
end

-- callback(particles, volume) fires when the explosion sphere has been fully
-- carved. canBreak, when given, decides which parts the blast may touch at all;
-- the rest are left whole even inside the sphere. radiusOf, when given, is how
-- far the blast reaches into each part it may break, at most `radius` (how far
-- it looks): a blast stronger in some rock than in other -- a bomb's tier in
-- the layers above it (MineController). Pieces split off a part are clones of
-- it, so they answer the same way the part did.
--
-- A blast that lands while another is still being carved waits its turn.
function FragmentationClass:FragmentAsync(
	pos: Vector3,
	radius: number,
	callback: (particles: { BasePart }, volume: number) -> (),
	canBreak: ((part: BasePart) -> boolean)?,
	radiusOf: ((part: BasePart) -> number)?
)
	-- A merge waiting or under way stands down: the rock is about to change
	self._mergeToken += 1

	table.insert(self._jobs, {
		pos = pos,
		radius = radius,
		callback = callback,
		canBreak = canBreak,
		radiusOf = radiusOf,
	})
	self:_ensureRunner()
end

--[=[
	Carves every queued blast now, in one go, instead of a budget a frame. For
	building a mine to where it already is -- a player joining after a night of
	bombing -- where seeing it carved bit by bit would be wrong, and a single
	longer frame at load is not.
]=]
function FragmentationClass:Flush()
	while true do
		local job = self._current
		if not job then
			job = table.remove(self._jobs, 1)
			if not job then
				break
			end
			self:_startJob(job)
		end

		local _, done = self:_stepJob(job, math.huge)
		if done then
			self._current = nil
			self:_finishJob(job)
		end
	end

	if self._runner then
		self._runner:Disconnect()
		self._runner = nil
	end
	self:_scheduleMerge()
end

-- Blocking version (waits across frames — use FragmentAsync where possible)
function FragmentationClass:Fragment(pos: Vector3, radius: number): ({ BasePart }, number)
	local completed = false
	local resultParticles, resultVolume

	self:FragmentAsync(pos, radius, function(particles, volume)
		resultParticles = particles
		resultVolume = volume
		completed = true
	end)

	while not completed do
		task.wait()
	end

	return resultParticles, resultVolume
end

-- ── merging ──────────────────────────────────────────────────────────

local function q(value: number): number
	return math.round(value * KEY_PRECISION)
end

local AXES = { "X", "Y", "Z" }
-- For each axis, the two that run across it
local ACROSS = { X = { "Y", "Z" }, Y = { "X", "Z" }, Z = { "X", "Y" } }

--[=[
	Everything two pieces must share to be one part: how they look, how they
	behave, their attributes (the layer), and which way they are turned. Nil
	for a part that is not to be merged at all -- one with anything inside it.
]=]
local function signatureOf(part: BasePart): string?
	if #part:GetChildren() > 0 then
		return nil
	end

	local attributes = {}
	for name, value in part:GetAttributes() do
		table.insert(attributes, name .. "=" .. tostring(value))
	end
	table.sort(attributes)

	local rotation = part.CFrame
	return table.concat({
		part.ClassName,
		part.Color:ToHex(),
		part.Material.Name,
		part.MaterialVariant,
		tostring(part.Transparency),
		tostring(part.Reflectance),
		tostring(part.CanCollide),
		tostring(part.CanQuery),
		tostring(part.CanTouch),
		tostring(part.CastShadow),
		tostring(part.Anchored),
		part.CollisionGroup,
		-- Which way it is turned, so only pieces facing the same way are laid
		-- side by side in the same frame below
		("%d,%d,%d,%d,%d,%d"):format(
			q(rotation.RightVector.X),
			q(rotation.RightVector.Y),
			q(rotation.RightVector.Z),
			q(rotation.UpVector.X),
			q(rotation.UpVector.Y),
			q(rotation.UpVector.Z)
		),
		table.concat(attributes, ";"),
	}, "|")
end

--[=[
	One round of merging over `parts`: every pair that shares a whole face --
	one's far end exactly where the other's near end is, the same size across
	it and lined up -- and is alike in every way becomes one part. Each part
	joins at most one other per round; the rounds repeat for the rest.

	Worked in each piece's own turned frame, so it holds for rock at any angle.
	The first of each pair is grown to cover both and the second destroyed:
	two changes to replicate rather than three.

	Returns how many pairs it joined.
]=]
local function mergeRound(parts: { BasePart }, folder: Instance, yield: () -> boolean): number?
	local lowEnds = {}
	local info = {}

	for _, part in parts do
		if part.Parent ~= folder then
			continue
		end
		local signature = signatureOf(part)
		if not signature then
			continue
		end

		local rotation = part.CFrame.Rotation
		local center = rotation:PointToObjectSpace(part.Position)
		local size = part.Size
		local entry = { part = part, signature = signature, rotation = rotation, center = center, size = size }
		info[part] = entry

		for _, axis in AXES do
			local across = ACROSS[axis]
			local a, b = across[1], across[2]
			local key = ("%s|%s|%d|%d|%d|%d|%d"):format(
				signature,
				axis,
				q((center :: any)[a]),
				q((center :: any)[b]),
				q((size :: any)[a]),
				q((size :: any)[b]),
				q((center :: any)[axis] - (size :: any)[axis] / 2)
			)
			lowEnds[key] = part
		end

		if yield() then
			return nil
		end
	end

	local joined = 0
	local used = {}

	for _, part in parts do
		local entry = info[part]
		if not entry or used[part] then
			continue
		end

		local center, size = entry.center, entry.size
		for _, axis in AXES do
			local across = ACROSS[axis]
			local a, b = across[1], across[2]
			local key = ("%s|%s|%d|%d|%d|%d|%d"):format(
				entry.signature,
				axis,
				q((center :: any)[a]),
				q((center :: any)[b]),
				q((size :: any)[a]),
				q((size :: any)[b]),
				q((center :: any)[axis] + (size :: any)[axis] / 2)
			)
			local other = lowEnds[key]
			if other and other ~= part and not used[other] and info[other] then
				local otherSize = info[other].size

				-- From this one's near end to the other's far end
				local low = (center :: any)[axis] - (size :: any)[axis] / 2
				local high = (info[other].center :: any)[axis] + (otherSize :: any)[axis] / 2
				local length = high - low

				local newSize = Vector3.new(
					if axis == "X" then length else size.X,
					if axis == "Y" then length else size.Y,
					if axis == "Z" then length else size.Z
				)
				local newCenter = Vector3.new(
					if axis == "X" then (low + high) / 2 else center.X,
					if axis == "Y" then (low + high) / 2 else center.Y,
					if axis == "Z" then (low + high) / 2 else center.Z
				)

				part.Size = newSize
				part.CFrame = entry.rotation + entry.rotation:PointToWorldSpace(newCenter)
				other:Destroy()

				used[part] = true
				used[other] = true
				joined += 1
				break
			end
		end

		if yield() then
			return nil
		end
	end

	return joined
end

--[=[
	Once the blasts have been quiet for MERGE_DELAY, merges the pieces around
	where they landed. Any blast arriving meanwhile cancels it, and its
	places are kept for the next try.
]=]
function FragmentationClass:_scheduleMerge()
	if #self._dirty == 0 then
		return
	end

	local token = self._mergeToken
	task.delay(MERGE_DELAY, function()
		if self._mergeToken ~= token or self._runner then
			return
		end
		self:_merge(token)
	end)
end

function FragmentationClass:_merge(token: number)
	local regions = self._dirty
	self._dirty = {}

	local folder = self.BaseFolder
	if not folder.Parent then
		return
	end

	-- Every loose piece around the places the blasts landed, once each
	local seen = {}
	local parts = {}
	for _, region in regions do
		for _, part in workspace:GetPartBoundsInRadius(region.pos, region.radius + MERGE_MARGIN, self._params) do
			if part.Parent == folder and not seen[part] then
				seen[part] = true
				table.insert(parts, part)
			end
		end
	end
	if #parts < 2 then
		return
	end

	-- Gives the frame back once merging has had its share of it. True means a
	-- blast has come in since: stop, and leave these places for later.
	local frameStart = os.clock()
	local function yield(): boolean
		if os.clock() - frameStart < MERGE_FRAME_BUDGET then
			return self._mergeToken ~= token
		end
		RunService.Heartbeat:Wait()
		frameStart = os.clock()
		return self._mergeToken ~= token or not folder.Parent
	end

	for _ = 1, MERGE_MAX_ROUNDS do
		local joined = mergeRound(parts, folder, yield)
		if joined == nil then
			-- Overtaken by a blast: these places still want merging
			for _, region in regions do
				table.insert(self._dirty, region)
			end
			return
		end
		if joined == 0 then
			break
		end

		-- What is left for the next round: the pieces still standing
		local remaining = {}
		for _, part in parts do
			if part.Parent == folder then
				table.insert(remaining, part)
			end
		end
		parts = remaining
	end
end

function FragmentationClass:_stop()
	self._mergeToken += 1
	if self._runner then
		self._runner:Disconnect()
		self._runner = nil
	end
	self._current = nil
	table.clear(self._jobs)
	table.clear(self._dirty)
end

function FragmentationClass:ResetFragments()
	self:_stop()

	self.BaseFolder:ClearAllChildren()

	local fragments = self.BaseInstance:Clone()
	fragments.Parent = self.BaseFolder
	self.Fragments = fragments

	self._params.FilterDescendantsInstances = { self.BaseFolder }
end

function FragmentationClass:Destroy()
	self:_stop()
	self.BaseFolder:Destroy()
end

return FragmentationClass
