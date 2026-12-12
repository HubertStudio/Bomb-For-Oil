--!nonstrict

--[=[
	Keeping NPCs out of walls.

	The server has no physical NPC parts -- it is pure ECS -- so nothing stops
	one walking through anything unless every move it makes is clipped against
	the world first. Chase's walking and Attack's shoving off the crowd both go
	through ResolveMove here: a move that skips it can carry an NPC into a wall,
	and once its centre is inside one, no ray from it ever finds that wall again.
]=]

local npcCollision = {}

-- Studs above the NPC's own Y its rays are cast from
npcCollision.RAY_HEIGHT = 2

-- Half the NPC's width: how far ahead of its centre a wall counts as reached
npcCollision.BODY_RADIUS = 2

-- Steepest surface an NPC will walk up rather than treat as a wall, and the
-- upward component of a normal at that angle.
--
-- This exists because the server never changes an NPC's height: it keeps the Y
-- it spawned at for its whole life, while the client raycasts the ground and
-- draws it climbing. So on a ramp the two drift apart, and the collision ray --
-- cast horizontally from RAY_HEIGHT above a Y that never rose -- eventually
-- meets the slope face-on and reads it as a wall.
--
-- That is exactly what stops an NPC partway up a wedge: it climbs while the
-- slope is still below the ray, then hits "a wall" the moment the surface
-- overtakes it. A ramp is ground, so let it through.
local MAX_WALKABLE_SLOPE = 60
npcCollision.WALKABLE_NORMAL_Y = math.cos(math.rad(MAX_WALKABLE_SLOPE))

local RAY_HEIGHT = npcCollision.RAY_HEIGHT
local BODY_RADIUS = npcCollision.BODY_RADIUS
local WALKABLE_NORMAL_Y = npcCollision.WALKABLE_NORMAL_Y

-- One set of raycast settings for every NPC ray -- the wall check here and
-- Chase's look-ahead -- with the players' models left out. Handed the list once
-- a tick (SetIgnored) rather than before every ray: assigning it has the engine
-- copy and check the whole list, several hundred times a tick on a big night,
-- for a list that only changes once a tick.
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.IgnoreWater = true
npcCollision.Params = params

--[=[
	The players' models, left out of every NPC ray until the next call. Called
	once a tick, by NPCSystem as it refreshes the characters.
]=]
function npcCollision.SetIgnored(characters: { Model })
	params.FilterDescendantsInstances = characters
end

--[=[
	Clips an intended move against the world so the NPC cannot walk through
	anything. Whisker steering only nudges the heading, and the server has no
	physical NPC parts to collide with, so without this they pass straight
	through walls.

	On a hit the move is projected onto the surface, which slides the NPC along
	the wall instead of stopping dead against it. The slide is then re-tested,
	since sliding can push it into a second surface -- an inside corner.

	Players are left out (SetIgnored), so a player is never a wall.
]=]
function npcCollision.ResolveMove(pos: Vector3, moveDelta: Vector3): Vector3
	local distance = moveDelta.Magnitude
	if distance < 1e-4 then
		return moveDelta
	end

	local origin = pos + Vector3.new(0, RAY_HEIGHT, 0)
	local direction = moveDelta / distance

	local hit = workspace:Raycast(origin, direction * (distance + BODY_RADIUS), params)
	if not hit then
		return moveDelta
	end

	-- Ground, not an obstacle. Walked onto rather than slid along -- the client
	-- is what carries the NPC up it, and blocking here is what stalls a wave
	-- halfway up a ramp.
	if hit.Normal.Y >= WALKABLE_NORMAL_Y then
		return moveDelta
	end

	-- Flatten the normal: the NPC slides horizontally, never up a face
	local normal = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
	if normal.Magnitude < 1e-4 then
		return Vector3.zero
	end
	normal = normal.Unit

	local slide = moveDelta - normal * moveDelta:Dot(normal)
	if slide.Magnitude < 1e-4 then
		return Vector3.zero
	end

	-- Projecting drops the component that went into the wall, so a glancing
	-- approach barely moves. Restore the original length: they travel along the
	-- wall at full speed instead of crawling.
	slide = slide.Unit * distance

	-- The slide can run into a second surface at an inside corner. Returning zero
	-- there stalls the NPC dead against the wall, which is the thing that made
	-- big obstacles impassable -- so try the other way along the face first.
	local slideDistance = slide.Magnitude
	local slideHit = workspace:Raycast(
		origin,
		(slide / slideDistance) * (slideDistance + BODY_RADIUS),
		params
	)

	if not slideHit then
		return slide
	end

	local reverse = -slide
	local reverseHit = workspace:Raycast(
		origin,
		(reverse / slideDistance) * (slideDistance + BODY_RADIUS),
		params
	)

	if not reverseHit then
		return reverse
	end

	-- Boxed in on both sides: hold still this tick rather than pushing through
	return Vector3.zero
end

return npcCollision
