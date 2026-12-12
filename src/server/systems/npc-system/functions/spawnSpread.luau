--!nonstrict

--[=[
	Where on a zombie pad a zombie comes out: as near the base as there is
	room for (the user, 12-02: "all the zombies should be spawned as close to
	the base possible, respecting a specific density, it there are too many it
	can start spawning from behind"). The 11-16 thirds -- 60/30/10 at first,
	40/40/20 and then even as they filled -- are gone with it.

	  local spread = spawnSpread.measure(pad, towards, density, positions)
	  spawnSpread.nearestFree(spread)  -> how near `towards` its next zombie
	                                       would come out (math.huge: full)
	  spawnSpread.point(spread)        -> where the next zombie comes out

	The pad is cut into spots, each as wide and deep as the zombies stand apart
	at `density` -- room for one: about 7 studs at 2 -- and the spots ordered
	by how near `towards` (the oil tank) they are, along the ground. A zombie
	comes out in the nearest spot with room for one more: `density` zombies to
	a 10 by 10 stud patch, counted on the zombies standing in it (`positions`)
	and each one let out since. So a few come out bunched at the middle of the
	pad's edge nearest the base, and more spread out from there -- along it,
	then behind it (rows only along the pad's whole width spread even the
	first wave's few over its 353 studs, 12-02: "why are still some of them
	very very far away, on the other edge?"). With every spot full, anywhere on
	the pad. No `towards`, or a `density` of 0, spreads them evenly over it.
]=]

local Randomize = Random.new()

-- How far above the pad's top face a zombie is put, the same as the boss is
local SPAWN_HEIGHT = 2

-- The patch `density` is counted over, in square studs: 10 by 10
local DENSITY_AREA = 100

-- No spot narrower than this, in studs, however dense they may stand
local MIN_SPOT = 2

export type Spot = {
	-- Its middle, at spawn height, and how far that is from `towards`
	at: Vector3,
	distance: number,
}

export type Spread = {
	-- The middle of the pad's edge nearest `towards`, at spawn height
	front: Vector3,
	-- Unit vectors: from that edge towards the back, and across the pad
	back: Vector3,
	across: Vector3,
	length: number,
	width: number,
	-- Its spots, nearest `towards` first, how deep and wide each is, and how
	-- many zombies one holds -- nil spots for an even spread over the pad
	spots: { Spot }?,
	spotDepth: number,
	spotWidth: number,
	capacity: number,
	-- The zombies standing in each spot, counting the ones let out since it
	-- was measured; and the first spot that may still have room
	counts: { number },
	nextFree: number,
}

local spawnSpread = {}

function spawnSpread.measure(pad: BasePart, towards: Vector3?, density: number, positions: { Vector3 }?): Spread
	local cframe, size = pad.CFrame, pad.Size

	-- Along whichever flat axis runs closer to `towards`, pointing away from it
	local alongX = true
	local back = cframe.XVector
	if towards then
		local toward = towards - cframe.Position
		alongX = math.abs(cframe.XVector:Dot(toward)) >= math.abs(cframe.ZVector:Dot(toward))
		back = if alongX then cframe.XVector else cframe.ZVector
		if back:Dot(toward) > 0 then
			back = -back
		end
	end
	local across = if alongX then cframe.ZVector else cframe.XVector
	local length = if alongX then size.X else size.Z
	local width = if alongX then size.Z else size.X

	local spread: Spread = {
		front = cframe.Position - back * (length / 2) + cframe.YVector * (size.Y / 2 + SPAWN_HEIGHT),
		back = back,
		across = across,
		length = length,
		width = width,
		spots = nil,
		spotDepth = length,
		spotWidth = width,
		capacity = math.huge,
		counts = {},
		nextFree = 1,
	}
	if not towards or density <= 0 then
		return spread
	end

	-- Spots a zombie's spacing across at this density, the pad shared out
	-- between as many as fit each way
	local spacing = math.max(MIN_SPOT, math.sqrt(DENSITY_AREA / density))
	local rows = math.max(1, math.floor(length / spacing))
	local columns = math.max(1, math.floor(width / spacing))
	local spotDepth, spotWidth = length / rows, width / columns
	local flatTowards = Vector3.new(towards.X, 0, towards.Z)
	local spots = {}
	local cellOf = {}
	for row = 1, rows do
		for column = 1, columns do
			local at = spread.front
				+ back * ((row - 0.5) * spotDepth)
				+ across * ((column - 0.5) * spotWidth - width / 2)
			local spot = { at = at, distance = (Vector3.new(at.X, 0, at.Z) - flatTowards).Magnitude }
			table.insert(spots, spot)
			cellOf[spot] = (row - 1) * columns + column
		end
	end
	table.sort(spots, function(a, b)
		return a.distance < b.distance
	end)
	-- [row and column, as one number] = the spot's place in that order
	local orderOf = {}
	for index, spot in spots do
		orderOf[cellOf[spot]] = index
	end

	local counts = table.create(#spots, 0)
	for _, position in positions or {} do
		local offset = position - cframe.Position
		local depth = offset:Dot(back) + length / 2
		local side = offset:Dot(across) + width / 2
		if depth >= 0 and depth <= length and side >= 0 and side <= width then
			local row = math.min(rows, math.floor(depth / spotDepth) + 1)
			local column = math.min(columns, math.floor(side / spotWidth) + 1)
			local index = orderOf[(row - 1) * columns + column]
			counts[index] += 1
		end
	end

	spread.spots = spots
	spread.spotDepth = spotDepth
	spread.spotWidth = spotWidth
	spread.capacity = density / DENSITY_AREA * spotDepth * spotWidth
	spread.counts = counts
	return spread
end

--[=[
	The nearest spot of `spread` with room for one more, and how far it is
	from `towards` -- nil and math.huge when every spot is full, or the pad
	has none (an even spread).
]=]
function spawnSpread.nearestFree(spread: Spread): (number?, number)
	local spots = spread.spots
	if not spots then
		return nil, math.huge
	end
	-- Spots only ever fill up while a spread is in use: the first with room
	-- never moves back
	for index = spread.nextFree, #spots do
		if spread.counts[index] + 1 <= spread.capacity + 1e-9 then
			spread.nextFree = index
			return index, spots[index].distance
		end
	end
	spread.nextFree = #spots + 1
	return nil, math.huge
end

function spawnSpread.point(spread: Spread): Vector3
	local index = spawnSpread.nearestFree(spread)
	if index then
		local spot = (spread.spots :: { Spot })[index]
		spread.counts[index] += 1
		return spot.at
			+ spread.back * ((Randomize:NextNumber() - 0.5) * spread.spotDepth)
			+ spread.across * ((Randomize:NextNumber() - 0.5) * spread.spotWidth)
	end

	-- Every spot full, or none: anywhere on the pad
	local depth = Randomize:NextNumber(0, spread.length)
	local side = Randomize:NextNumber(-spread.width / 2, spread.width / 2)
	return spread.front + spread.back * depth + spread.across * side
end

return spawnSpread
