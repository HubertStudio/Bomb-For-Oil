--!nonstrict

--[=[
	The blasts that just went off near the zombies -- a trap going off, a mortar
	shell landing -- so a zombie killed by one is blown up by it (RenderDestroy's
	"Blasted" death): thrown into the air away from where it went off, harder
	the closer it stood. Client side, drawing only.

	A zombie standing behind a trap that goes off is thrown forward; one a shell
	lands right on top of is thrown the way the shell was travelling.

	Nothing here knows which blast killed which zombie: the server does not say.
	A death close to a blast, soon after it, is taken to be that blast's.
]=]

-- How long a blast still counts for a death, in seconds. The death notice and
-- the blast arrive separately, a few frames either way.
local MEMORY = 0.6

-- How far from a blast a death still counts as its, in studs (across the
-- ground). Generous: a blast's real radius lives on the server.
local REACH = 20

-- Closer than this to the middle of the blast and there is no telling which
-- way is away, so the blast's own heading is used instead -- or, a trap's,
-- which has none, any way at all
local DEAD_CENTRE = 0.75

-- How hard a blast throws what it kills, 0 to 1: all of it at the blast's
-- heart, falling away to MIN_POWER at the edge of REACH
local MIN_POWER = 0.35

local RecentBlasts = {}

-- { position, heading?, at } -- newest last, and only ever a handful long
local blasts = {}

-- Shells on their way: where they will land, and when (Expect). A mortar's
-- damage lands on the server the moment its shell lands here, so its deaths
-- arrive within a frame of the bang either way -- and one that started its fall
-- in that frame could no longer be blown up. Expected, a death near where one
-- is about to land, about then, is its from the start.
local expected = {}

-- How long before its expected landing a shell already counts for a death
local EXPECT_EARLY = 0.35

-- How long a death can still be claimed by a blast heard after it, in
-- seconds. The server deals a blast's damage before it sends the bang, so the
-- death usually arrives first. Short, so it happens before the body has gone
-- anywhere much.
local LATE = 0.3

-- { position, death, at } -- deaths no blast accounted for yet
local waiting = {}

local random = Random.new()

local function flat(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

-- Away from a blast at `blast` for something at `position`: the blast's
-- heading when it is dead on top of it, any way at all when there is none
local function awayFrom(position: Vector3, blast: Vector3, heading: Vector3?): Vector3
	local away = flat(position - blast)
	if away.Magnitude >= DEAD_CENTRE then
		return away.Unit
	end
	if heading then
		return heading
	end
	local yaw = random:NextNumber(0, math.pi * 2)
	return Vector3.new(math.cos(yaw), 0, math.sin(yaw))
end

local function powerAt(distance: number): number
	return MIN_POWER + (1 - MIN_POWER) * (1 - math.clamp(distance / REACH, 0, 1))
end

--[=[
	Claims a death for a blast heard after it. Not under way yet, it is blown
	up instead; already under way as a knockback, that knockback is at least
	turned away from the blast.
]=]
local function claim(death, away: Vector3, power: number)
	death.away = away
	death.power = power
	death.blast = true
	if not death.started then
		death.style = "Blasted"
	end

	local knock = death.knock
	if knock then
		knock.away = away
		knock.axis = Vector3.yAxis:Cross(away)
	end
end

--[=[
	A blast going off at `position`. `heading` is which way whatever caused it
	was travelling -- a shell's flight -- for a zombie it lands dead on.
]=]
function RecentBlasts.Record(position: Vector3, heading: Vector3?)
	local now = os.clock()

	-- Forget the old ones while here, so the list never grows
	for index = #blasts, 1, -1 do
		if now - blasts[index].at > MEMORY then
			table.remove(blasts, index)
		end
	end

	if heading then
		heading = flat(heading)
		heading = if heading.Magnitude > 1e-3 then heading.Unit else nil
	end

	table.insert(blasts, { position = position, heading = heading, at = now })

	-- The deaths it caused that got here before it did
	for index = #waiting, 1, -1 do
		local entry = waiting[index]
		if now - entry.at > LATE then
			table.remove(waiting, index)
		else
			local distance = flat(entry.position - position).Magnitude
			if distance <= REACH then
				table.remove(waiting, index)
				claim(entry.death, awayFrom(entry.position, position, heading), powerAt(distance))
			end
		end
	end
end

--[=[
	A shell that will land at `position` in `landsIn` seconds: deaths near
	there, around then, are its (see `expected`). `heading` as for Record.
]=]
function RecentBlasts.Expect(position: Vector3, heading: Vector3?, landsIn: number)
	local now = os.clock()

	for index = #expected, 1, -1 do
		if now - expected[index].at > MEMORY then
			table.remove(expected, index)
		end
	end

	if heading then
		heading = flat(heading)
		heading = if heading.Magnitude > 1e-3 then heading.Unit else nil
	end

	table.insert(expected, { position = position, heading = heading, at = now + landsIn })
end

--[=[
	A death at `position` that no blast has accounted for yet. If one goes off
	near it in the next moment, `death` is claimed for it.
]=]
function RecentBlasts.Watch(position: Vector3, death)
	local now = os.clock()
	for index = #waiting, 1, -1 do
		if now - waiting[index].at > LATE then
			table.remove(waiting, index)
		end
	end
	table.insert(waiting, { position = position, death = death, at = now })
end

--[=[
	The blast that just went off nearest a zombie dying at `position`, if any:
	which way across the ground it is thrown -- straight away from where it went
	off -- and how hard, 0 to 1. Nil when no blast accounts for the death.
]=]
function RecentBlasts.Near(position: Vector3): (Vector3?, number)
	local now = os.clock()

	local best, bestDistance = nil, REACH
	for _, blast in blasts do
		if now - blast.at <= MEMORY then
			local distance = flat(position - blast.position).Magnitude
			if distance <= bestDistance then
				best, bestDistance = blast, distance
			end
		end
	end

	-- And the shells just about to land, or just landed
	for _, blast in expected do
		if now >= blast.at - EXPECT_EARLY and now - blast.at <= MEMORY then
			local distance = flat(position - blast.position).Magnitude
			if distance <= bestDistance then
				best, bestDistance = blast, distance
			end
		end
	end

	if not best then
		return nil, 0
	end

	return awayFrom(position, best.position, best.heading), powerAt(bestDistance)
end

-- Which way across the ground a zombie dying at `position` is thrown, if a
-- blast just went off near it (Near, without how hard)
function RecentBlasts.AwayFrom(position: Vector3): Vector3?
	return (RecentBlasts.Near(position))
end

return RecentBlasts
