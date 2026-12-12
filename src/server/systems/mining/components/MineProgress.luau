--!nonstrict

local MineProgressOverlap = {}
MineProgressOverlap.__index = MineProgressOverlap

local function clamp(x, a, b)
	if x < a then
		return a
	end
	if x > b then
		return b
	end
	return x
end

local function sphereVolume(r)
	return (4 / 3) * math.pi * r * r * r
end

local function key(ix, iy, iz)
	return ix .. ":" .. iy .. ":" .. iz
end

local function toBucket(pos, bucketSize)
	return math.floor(pos.X / bucketSize), math.floor(pos.Y / bucketSize), math.floor(pos.Z / bucketSize)
end

local function creditFromMinDist(minDist, radius, innerKillMul, fullCreditMul)
	local d0 = innerKillMul * radius
	local d1 = fullCreditMul * radius
	if minDist <= d0 then
		return 0
	end
	if minDist >= d1 then
		return 1
	end
	local t = (minDist - d0) / (d1 - d0)
	t = clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

function MineProgressOverlap.new(pitMin: Vector3, pitMax: Vector3, length: number, width: number, opts: any)
	opts = opts or {}

	local self = setmetatable({}, MineProgressOverlap)

	self.PitMin = pitMin
	self.PitMax = pitMax
	self.Length = length
	self.Width = width
	self.Height = math.abs(pitMax.Y - pitMin.Y)

	self.TotalVolume = self.Length * self.Width * self.Height
	self.RemovedVolume = 0

	self.InnerKillMul = opts.innerKillMul or 0.9
	self.FullCreditMul = opts.fullCreditMul or 2.2
	self.BucketSize = opts.bucketSize or 12
	self.MaxPointsPerBucket = opts.maxPointsPerBucket or 18

	self.ProgressMultiplier = opts.progressMultiplier or 300

	self.Hash = {}
	self.PointCount = 0

	return self
end

function MineProgressOverlap:_addPoint(pos: Vector3)
	local bs = self.BucketSize
	local ix, iy, iz = toBucket(pos, bs)
	local k = key(ix, iy, iz)

	local bucket = self.Hash[k]
	if not bucket then
		bucket = {}
		self.Hash[k] = bucket
	end

	local n = #bucket
	if n < self.MaxPointsPerBucket then
		bucket[n + 1] = pos
	else
		local idx = (self.PointCount % self.MaxPointsPerBucket) + 1
		bucket[idx] = pos
	end

	self.PointCount += 1
end

function MineProgressOverlap:_minDistToNearby(pos: Vector3)
	local bs = self.BucketSize
	local ix, iy, iz = toBucket(pos, bs)

	local best = math.huge

	for dx = -1, 1 do
		for dy = -1, 1 do
			for dz = -1, 1 do
				local bucket = self.Hash[key(ix + dx, iy + dy, iz + dz)]
				if bucket then
					for i = 1, #bucket do
						local d = (bucket[i] - pos).Magnitude
						if d < best then
							best = d
						end
					end
				end
			end
		end
	end

	return best
end

function MineProgressOverlap:RecordDig(pos: Vector3, radius: number): number
	local minDist = self:_minDistToNearby(pos)
	if minDist == math.huge then
		minDist = 1e9
	end

	local c = creditFromMinDist(minDist, radius, self.InnerKillMul, self.FullCreditMul)

	-- multiplier so progress is visible
	self.RemovedVolume += sphereVolume(radius) * c * self.ProgressMultiplier

	if self.RemovedVolume > self.TotalVolume then
		self.RemovedVolume = self.TotalVolume
	end

	self:_addPoint(pos)

	return c
end

function MineProgressOverlap:GetPercent(): number
	if self.TotalVolume <= 0 then
		return 0
	end
	return clamp((self.RemovedVolume / self.TotalVolume) * 100, 0, 100)
end

return MineProgressOverlap
