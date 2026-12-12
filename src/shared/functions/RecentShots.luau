--!nonstrict

--[=[
	The tier V gun bullets that just went into the zombies, so a zombie one
	kills is blown up the way a mortar shell blows one up (RenderDestroy's
	"Blasted" death) -- but thrown along the bullet's path, away from whoever
	fired it, rather than straight away from where a blast went off. Client
	side, drawing only. The boss dies its own way whatever kills it
	(BaseRenderer's DeathStyle).

	Nothing here knows which bullet killed which zombie: the server does not
	say. As with RecentBlasts, a death soon after a tier V bullet went into it
	is taken to be that bullet's.

	- This client's own shots say exactly which zombie each bullet went into
	  (BlasterController, Hit), remembered long enough for the shot to reach
	  the server and the death to come back.
	- Another player's arrive as the line each bullet flew along, from their
	  eye to where it stopped (ShotReplication, Ray). A death on that line is
	  its. The line can get here just after the death it caused, so a death
	  no bullet accounted for yet is watched a moment (Watch).
]=]

local reticleShapes = shared("reticleShapes")

-- The gun tier whose kills throw (the user, 11-21: "when you kill them with
-- tier 5 guns"). A gun's tier is in its name (reticleShapes.tierOf).
local TIER = 5

-- How hard a bullet throws what it kills, 0 to 1, as for a blast: 1 is a
-- shell landing at its feet, 0.35 one at the edge of its reach (RecentBlasts)
local POWER = 0.7

-- How far off the bullet's line it is thrown, either way, at most. A blast
-- scatters a crowd 25° either way (RenderDestroy's BLAST_SPREAD), which would
-- lose the line the bullet came in on.
local SPREAD = math.rad(8)

-- How long one of this client's own hits still counts for the zombie's
-- death, in seconds: the shot has to reach the server, and the death come back
local OWN_MEMORY = 0.8

-- How long another player's bullet still counts, in seconds. The server sends
-- the shot and the death separately, a few frames either way.
local MEMORY = 0.6

-- How far off a bullet's line a death still counts as its, in studs across
-- the ground: the zombie's own width, and how far apart where this client
-- draws it and where the server had it when the shot was taken can be
local REACH = 4

-- And how far above or below it the line can pass, in studs: anywhere on a
-- zombie, but not a bullet flying over its head at something further off. A
-- line runs on to whatever stopped it, as much as a gun's range (1000 studs
-- for every tier V gun).
local HEIGHT_REACH = 6

-- How long a death can still be claimed by a bullet heard after it, in
-- seconds. Short, so it happens before the body has gone anywhere much.
local LATE = 0.3

local RecentShots = {}

RecentShots.SPREAD = SPREAD

-- [npc id] = { heading, at }: this client's own hits
local hits = {}

-- { from, to, heading, at }: other players' bullets, newest last
local rays = {}

-- { position, death, at }: deaths no bullet accounted for yet
local waiting = {}

-- Which way across the ground `vector` goes, or nil for straight up or down
local function flatUnit(vector: Vector3): Vector3?
	local flat = Vector3.new(vector.X, 0, vector.Z)
	return if flat.Magnitude > 1e-3 then flat.Unit else nil
end

-- Whether a bullet's line, from `from` to `to`, went through a zombie at
-- `position`: within REACH of it across the ground where it passes closest,
-- and within HEIGHT_REACH of it up or down there
local function onLine(position: Vector3, from: Vector3, to: Vector3): boolean
	local line = to - from
	local flatLine = Vector3.new(line.X, 0, line.Z)
	local length2 = flatLine:Dot(flatLine)
	if length2 < 1e-6 then
		return false
	end

	local offset = position - from
	local along = math.clamp(Vector3.new(offset.X, 0, offset.Z):Dot(flatLine) / length2, 0, 1)
	local apart = position - (from + line * along)
	return Vector3.new(apart.X, 0, apart.Z).Magnitude <= REACH and math.abs(apart.Y) <= HEIGHT_REACH
end

--[=[
	Claims a death for a bullet heard after it. Not under way yet, it is blown
	up instead; already under way as a knockback, that knockback is at least
	turned along the bullet's path.
]=]
local function claim(death, away: Vector3)
	death.away = away
	death.power = POWER
	death.spread = SPREAD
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
	Whether a kill by `gun` throws the zombie: a tier V gun's does. The Tesla
	gun, named otherwise, has no tier.
]=]
function RecentShots.Throws(gun: Instance?): boolean
	return reticleShapes.tierOf(gun) == TIER
end

--[=[
	One of this client's own bullets going into the zombie `npcId`, heading
	`heading` -- the shot's ray, any length.
]=]
function RecentShots.Hit(npcId: number, heading: Vector3)
	local away = flatUnit(heading)
	if not away then
		return
	end

	-- Forget the old ones while here, so the list never grows
	local now = os.clock()
	for id, hit in hits do
		if now - hit.at > OWN_MEMORY then
			hits[id] = nil
		end
	end

	hits[npcId] = { heading = away, at = now }
end

--[=[
	Another player's bullet, flown from `from` -- their eye, where the server
	cast it from -- to `to`, where it stopped. It went through anything in
	between: whatever dies on that line is its.
]=]
function RecentShots.Ray(from: Vector3, to: Vector3)
	local heading = flatUnit(to - from)
	if not heading then
		return
	end

	local now = os.clock()
	while rays[1] and now - rays[1].at > MEMORY do
		table.remove(rays, 1)
	end
	table.insert(rays, { from = from, to = to, heading = heading, at = now })

	-- The deaths it caused that got here before it did
	for index = #waiting, 1, -1 do
		local entry = waiting[index]
		if now - entry.at > LATE then
			table.remove(waiting, index)
		elseif onLine(entry.position, from, to) then
			table.remove(waiting, index)
			claim(entry.death, heading)
		end
	end
end

--[=[
	A death at `position` that no bullet has accounted for yet. If another
	player's goes through there in the next moment, `death` is claimed for it.
]=]
function RecentShots.Watch(position: Vector3, death)
	local now = os.clock()
	for index = #waiting, 1, -1 do
		if now - waiting[index].at > LATE then
			table.remove(waiting, index)
		end
	end
	table.insert(waiting, { position = position, death = death, at = now })
end

--[=[
	The tier V bullet that just went into a zombie dying at `position` --
	`npcId`, when known -- if any: which way across the ground it is thrown,
	along the bullet's path, and how hard, 0 to 1. Nil when no bullet accounts
	for the death.
]=]
function RecentShots.Near(npcId: number?, position: Vector3): (Vector3?, number)
	local now = os.clock()

	local hit = npcId and hits[npcId]
	if hit then
		hits[npcId] = nil
		if now - hit.at <= OWN_MEMORY then
			return hit.heading, POWER
		end
	end

	-- The newest bullet whose line it is on. Newest last, so the first one
	-- too old means every one before it is too.
	for index = #rays, 1, -1 do
		local ray = rays[index]
		if now - ray.at > MEMORY then
			break
		end
		if onLine(position, ray.from, ray.to) then
			return ray.heading, POWER
		end
	end

	return nil, 0
end

return RecentShots
