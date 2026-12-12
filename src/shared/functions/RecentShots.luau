--!nonstrict

--[=[
	The tier II+ gun bullets that just went into the zombies, so a zombie one
	kills is blown up the way a mortar shell blows one up (RenderDestroy's
	"Blasted" death) -- but thrown along the bullet's path, away from whoever
	fired it, rather than straight away from where a blast went off. Each tier
	throws it higher than the last (LAUNCH_BY_TIER, the user 12-06: "tier 3
	even higher, tier 4 even higher..."); a tier I gun's kill dies as before.
	Client side, drawing only. The boss dies its own way whatever kills it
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

-- How a gun's kill throws the zombie, by the gun's tier (in its name,
-- reticleShapes.tierOf). A tier missing here (tier I, the Tesla gun) does not
-- throw. TUNE HERE.
-- - power, 0 to 1, as for a blast: how hard it is thrown out and how fast it
--   spins. 1 is a mortar shell landing at its feet, 0.35 one at the edge of
--   its reach (RecentBlasts).
-- - lift: its height times the mortar's at that power. A mortar throws one
--   5.5 + 5.5 * power studs up (RenderDestroy's BLAST_HEIGHT_*), so about
--   9, 16, 24 and 33 studs below. Over ~50 studs it no longer lands within
--   RenderDestroy's BLAST_MAX_FLIGHT (2.5 s).
local LAUNCH_BY_TIER = {
	[2] = { power = 0.7, lift = 1 }, -- a mortar kill
	[3] = { power = 0.8, lift = 1.6 },
	[4] = { power = 0.9, lift = 2.3 },
	[5] = { power = 1, lift = 3 },
}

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

-- [npc id] = { heading, launch, at }: this client's own hits
local hits = {}

-- { from, to, heading, launch, at }: other players' bullets, newest last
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
local function claim(death, away: Vector3, launch)
	death.away = away
	death.power = launch.power
	death.lift = launch.lift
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

-- How a kill by `gun` throws the zombie (LAUNCH_BY_TIER), or nil
local function launchOf(gun: Instance?)
	local tier = reticleShapes.tierOf(gun)
	return if tier then LAUNCH_BY_TIER[tier] else nil
end

--[=[
	Whether a kill by `gun` throws the zombie: a tier II to V gun's does. The
	Tesla gun, named otherwise, has no tier.
]=]
function RecentShots.Throws(gun: Instance?): boolean
	return launchOf(gun) ~= nil
end

--[=[
	One of this client's own bullets, fired by `gun`, going into the zombie
	`npcId`, heading `heading` -- the shot's ray, any length.
]=]
function RecentShots.Hit(npcId: number, heading: Vector3, gun: Instance?)
	local away = flatUnit(heading)
	local launch = launchOf(gun)
	if not away or not launch then
		return
	end

	-- Forget the old ones while here, so the list never grows
	local now = os.clock()
	for id, hit in hits do
		if now - hit.at > OWN_MEMORY then
			hits[id] = nil
		end
	end

	hits[npcId] = { heading = away, launch = launch, at = now }
end

--[=[
	Another player's bullet, fired by `gun`, flown from `from` -- their eye,
	where the server cast it from -- to `to`, where it stopped. It went through
	anything in between: whatever dies on that line is its.
]=]
function RecentShots.Ray(from: Vector3, to: Vector3, gun: Instance?)
	local heading = flatUnit(to - from)
	local launch = launchOf(gun)
	if not heading or not launch then
		return
	end

	local now = os.clock()
	while rays[1] and now - rays[1].at > MEMORY do
		table.remove(rays, 1)
	end
	table.insert(rays, { from = from, to = to, heading = heading, launch = launch, at = now })

	-- The deaths it caused that got here before it did
	for index = #waiting, 1, -1 do
		local entry = waiting[index]
		if now - entry.at > LATE then
			table.remove(waiting, index)
		elseif onLine(entry.position, from, to) then
			table.remove(waiting, index)
			claim(entry.death, heading, launch)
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
	The tier II+ bullet that just went into a zombie dying at `position` --
	`npcId`, when known -- if any: which way across the ground it is thrown,
	along the bullet's path, how hard, 0 to 1, and how much higher than a
	mortar throws it (lift). Nil when no bullet accounts for the death.
]=]
function RecentShots.Near(npcId: number?, position: Vector3): (Vector3?, number, number)
	local now = os.clock()

	local hit = npcId and hits[npcId]
	if hit then
		hits[npcId] = nil
		if now - hit.at <= OWN_MEMORY then
			return hit.heading, hit.launch.power, hit.launch.lift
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
			return ray.heading, ray.launch.power, ray.launch.lift
		end
	end

	return nil, 0, 1
end

return RecentShots
