--!nonstrict

local NetworkSettings = shared("NetworkSettings")
local EnemyCombatConfig = shared("EnemyCombatConfig")
local npcCollision = shared("npcCollision")
local Profiler = shared("Profiler")

-- Every move is clipped against the world through here (npcCollision).
-- Measured apart from Attack's, so each shows on its own in the profiler.
local resolveMove = Profiler.wrapInner("NPC.Server > wall check: walking", npcCollision.ResolveMove)

-- Shared with the client, which interpolates movement at the same speed
local CHASE_SPEED_MULTIPLIER = NetworkSettings.NPC_CHASE_SPEED_MULTIPLIER
local REACHED_THRESHOLD = 2 -- How close to consider "reached"

-- Defences are dealt with in two quite different ways, and which one applies is
-- decided by the defence rather than by the zombie.
--
-- A defence that shoots -- a tower, anything with a Range of its own -- takes
-- priority the moment a zombie walks into its radius. The zombie stops going for
-- the player, walks to the tower and stays on it until it is rubble. Something
-- that is shooting you is the thing to deal with.
--
-- A fence has no range, so it never provokes anything at a distance. It is dealt
-- with by walking into it: touch a wall and the NPC stops and breaks it, then
-- carries on. Nothing at arm's length counts, and nothing across the room does
-- either -- only what it has actually run into.
--
-- Both scans are on a timer and staggered like the avoidance ray, because each
-- walks every defence in the world and a wave is several hundred NPCs. A quarter
-- of a second of walking is under two studs at chase speed, so nothing is missed.
local DEFENCE_SCAN_INTERVAL = 0.25

-- How far a Tank, or a bomber with no player in its band, looks for a defence
-- to walk to. Wide enough to cover the map, so the nearest defence is found
-- wherever it is; the oil tank is compared against it separately.
local STRUCTURE_SEARCH_RADIUS = 2000

-- How close counts as touching a wall. resolveMove clips a move when a surface
-- is within BODY_RADIUS of it, so an NPC that has run into something ends up
-- roughly that far off its face -- this is that, plus enough slack that arriving
-- at an angle still registers.
local WALL_CONTACT_DISTANCE = 2.5

-- Everyone heads straight for the player. Stacking is prevented by pushing off
-- whichever NPCs are already nearby, so the next position depends on where the
-- others currently are rather than on an assigned slot. Higher weights spread
-- the crowd wider; too high and they stop closing in at all.
local SEPARATION_WEIGHT = 1.4

-- Boids alignment: how strongly an NPC matches its neighbours' average heading,
-- relative to the pull toward the player at weight 1. This is what makes the
-- horde stream as a mass instead of jostling. Too high and they school like
-- fish, overshooting turns; too low and it does nothing visible.
local ALIGNMENT_WEIGHT = 0.6

-- Obstacle avoidance. A ray is cast along the direction of travel; if something
-- blocks it, the NPC follows the surface it hit until the way opens up. Cheaper
-- than pathfinding, which at these counts is not affordable.
--
-- The server has no physical NPC parts -- it is pure ECS -- so these rays only
-- ever hit map geometry and player characters, and the crowd cannot block itself.
local AVOID_DISTANCE = 8 -- studs ahead the NPC looks
-- Relative to the pull toward the player, which is weight 1. Enough to lean
-- round an obstacle; push it much past 2 and the sidestep drowns out the seek,
-- so they slide along walls instead of closing in.
local AVOID_WEIGHT = 1.8
local AVOID_INTERVAL = 0.15 -- seconds between casts, per NPC
local RAY_HEIGHT = npcCollision.RAY_HEIGHT -- studs above the NPC's own Y to cast from

-- When the look-ahead ray finds nothing, the NPC has AVOID_DISTANCE of open
-- ground in front of it -- so the per-tick collision check can be skipped until
-- that clearance is used up. Held back by this margin, since the clearance was
-- measured from where the NPC was standing at the time, not where it is now.
local CLEARANCE_MARGIN = 2
-- The clearance is only valid along the direction it was measured in. Steering
-- further off that heading than this invalidates it and forces a check.
local CLEARANCE_MIN_DOT = math.cos(math.rad(20))

-- Nobody alive in the server (NPCSystem:SetRoaming): no one to chase and
-- nothing to break, so it wanders -- the user, 11-21, rather than the zombies
-- dying: "just free roam". From one spot to the next within ROAM_RADIUS studs
-- of where it was when the roam began, at its usual pace and never standing
-- still: the renderers swing the legs on the clock all through Chase, so any
-- slower, or stopped, and the feet would slide.
local ROAM_RADIUS = 16
-- A new spot closer than this to where it stands is no walk: picked again
local ROAM_MIN_STEP = 6
-- A spot it has not reached in this many seconds -- held back by the crowd,
-- or a wall -- is given up for another
local ROAM_GIVE_UP = 5


-- The same raycast settings the wall check uses, players already left out --
-- once a tick, by NPCSystem (npcCollision.SetIgnored)
local avoidParams = npcCollision.Params

-- Steepest surface an NPC walks up rather than treats as a wall (npcCollision)
local WALKABLE_NORMAL_Y = npcCollision.WALKABLE_NORMAL_Y

local State = {}
State.__index = State

function State.new(context)
	local self = setmetatable({
		context = context,
		-- Avoidance is refreshed on a timer and reused in between, so a wave of
		-- hundreds is not casting three rays each every tick. Staggered start so
		-- they do not all refresh on the same frame.
		_avoidTimer = math.random() * AVOID_INTERVAL,
		-- Staggered too, so a wave does not scan the defence list in lockstep
		_defenceTimer = math.random() * DEFENCE_SCAN_INTERVAL,
		-- The tower this NPC has turned on, if one is shooting at it. Held across
		-- ticks -- and across trips through Attack and back -- because the point
		-- of it is that the NPC commits: it walks to this and does not go back to
		-- the player until it is gone.
		_targetDefence = nil,
		-- The building a Tank (or a bomber with no player in its band) walks to:
		-- the closer of the nearest defence and the oil tank, re-picked on the
		-- scan timer
		_closestStructure = nil,
		_avoidDir = Vector3.zero,
		-- Which way round it committed last time, so it does not dither at the
		-- midpoint of an obstacle and stall
		_avoidSide = nil,
		-- Studs of open ground known to be ahead, and the heading that was
		-- measured along. Spent down as the NPC moves; while positive the
		-- collision check is skipped.
		_clearFor = 0,
		_clearHeading = nil,
		-- Wandering (ROAM_RADIUS): where this roam began, the spot it is
		-- walking to, and how long it has been on the way there
		_roamHome = nil,
		_roamSpot = nil,
		_roamTime = 0,
	}, State)
	return self
end

--[=[
	Works out which way to go round whatever is in front of the NPC.

	Whiskers at a fixed angle were the previous approach and they fail on
	anything large: every ray hits the same flat face, so the sidestep is weak
	and the NPC presses into the wall. This instead takes the surface normal of
	whatever is hit and follows the wall -- the tangent is always parallel to the
	face however big it is, so the NPC tracks along it until it runs out.

	Of the two tangents, the one making more progress toward the target wins, and
	the choice is then held until the way ahead is clear so it does not reverse
	halfway along.
]=]
function State:_refreshAvoidance(pos: Vector3, heading: Vector3)
	local origin = pos + Vector3.new(0, RAY_HEIGHT, 0)
	local hit = workspace:Raycast(origin, heading * AVOID_DISTANCE, avoidParams)

	-- A ramp ahead is not something to go around. Treated exactly as open ground,
	-- clearance and all, or the crowd would spend the length of the slope
	-- sidestepping the thing it is supposed to be walking up.
	if hit and hit.Normal.Y >= WALKABLE_NORMAL_Y then
		hit = nil
	end
	if not hit then
		self._avoidDir = Vector3.zero
		self._avoidSide = nil
		-- Nothing within AVOID_DISTANCE along this heading: bank the clearance
		self._clearFor = AVOID_DISTANCE - CLEARANCE_MARGIN
		self._clearHeading = heading
		return
	end

	-- Something ahead, so nothing may be assumed about the way being open
	self._clearFor = 0
	self._clearHeading = nil

	-- Flatten the normal: following a wall is a horizontal manoeuvre
	local normal = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
	if normal.Magnitude < 1e-4 then
		self._avoidDir = Vector3.zero
		return
	end
	normal = normal.Unit

	-- The two ways along the face
	local tangent = Vector3.new(-normal.Z, 0, normal.X)

	local goPositive
	if self._avoidSide ~= nil then
		goPositive = self._avoidSide
	else
		-- Whichever direction along the wall heads more toward the target
		goPositive = tangent:Dot(heading) >= 0
		self._avoidSide = goPositive
	end

	if not goPositive then
		tangent = -tangent
	end

	-- Closer wall, harder push. Kept at least half strength so a wall reached
	-- head-on still produces a decisive sidestep rather than a nudge.
	local urgency = math.max(0.5, 1 - (hit.Distance / AVOID_DISTANCE))
	self._avoidDir = tangent * urgency
end

function State:enter(...) end

function State:update(_, _, _, dt: number)
	local context = self.context
	local world = context.world
	local npcSystem = context.npcSystem
	local entity = context.entity
	local comps = npcSystem:GetComponents()

	local transform = world:get(entity, comps.Transform)
	if not transform then
		return
	end

	local pos = transform.Position

	-- Nobody alive to fight: it only wanders, until someone is back
	if npcSystem:IsRoaming() then
		self:_roam(pos, dt)
		return
	end
	-- The next roam begins from wherever it is then
	self._roamHome = nil

	local range = context.npcData.range
	local isBomber = context.npcData.kind == EnemyCombatConfig.Types.Bomber
	local isTankType = context.npcData.kind == EnemyCombatConfig.Types.Tank
	-- A Venomous targets exactly like a Bomber; only what it does on arrival
	-- (hit in melee, rather than go off) differs, and that is Attack's business
	local isVenomous = context.npcData.kind == EnemyCombatConfig.Types.Venomous
	local bomberLike = isBomber or isVenomous

	self._defenceTimer += dt
	local scanDue = self._defenceTimer >= DEFENCE_SCAN_INTERVAL
	if scanDue then
		self._defenceTimer -= DEFENCE_SCAN_INTERVAL
	end

	-- The cutscene's zombies (NPCService, customData.cutscene): every one is
	-- after the player, whatever its type -- a Tank and a bomber too, which
	-- elsewhere go for the buildings
	if context.npcData.cutscene then
		self:_chasePlayer(pos, dt, range, bomberLike, scanDue)
		return
	end

	-- A tower this NPC has already committed to, while it still stands. Dropped
	-- the moment it does not, so a wave that has just finished one turns straight
	-- back to the player rather than walking at rubble.
	local committed = self._targetDefence
	if committed and (committed.Parent == nil or (committed:GetAttribute("Hitpoints") or 0) <= 0) then
		committed = nil
		self._targetDefence = nil
	end

	-- Nothing committed yet: is anything shooting at this NPC? Checked before the
	-- player, because a tower that has this NPC in its radius is what it should be
	-- dealing with -- that is the whole difference between a defence and scenery.
	-- Both types turn on a defence on the same terms: one that is shooting at
	-- them. A bomber does not go hunting buildings across the map -- what makes
	-- it a bomber is that it never turns on a person, and that is the whole of
	-- the difference.
	if not committed and scanDue then
		committed = npcSystem:GetThreateningDefence(pos)
		self._targetDefence = committed
	end

	-- The tank, and whether this NPC is one that cares about it from here.
	--
	-- A bomber is coming for it from wherever it happens to be standing: the tank
	-- is what a bomber is for, and there is no distance at which it stops being
	-- the plan. A generalist is after the players and only notices the tank once
	-- it is nearly on top of it.
	--
	-- Checked every tick rather than on the scan timer. It is one distance
	-- against one part, and reaching the tank is the moment that matters most in
	-- the game -- a quarter second of walking past it is not a saving worth
	-- making.
	local tank = npcSystem:GetTank()
	-- The tank wherever it is, for a generalist with nothing else left to go for
	local anyTank = tank
	if tank and not bomberLike and not isTankType then
		if npcSystem:GetPartDistance(pos, tank) > EnemyCombatConfig.TankAggroRange then
			tank = nil
		end
	end

	-- The nearest player, for everyone. Re-picked every update, so the NPC
	-- follows whoever is nearest right now rather than whoever it first locked
	-- on to. Reads NPCSystem's per-tick character cache: asking
	-- Players:GetPlayers() from here allocated a table for every NPC, every tick.
	local target, distToTarget = npcSystem:GetNearestCharacter(pos)

	-- A Tank ignores players completely: as far as it is concerned there is
	-- nobody here, so nothing below can walk it to one or attack one
	if isTankType then
		target, distToTarget = nil, math.huge
	end

	-- A bomber with PlayerMinDistance and PlayerMaxDistance on its Configuration
	-- picks its target by how far the nearest player is:
	--
	--   inside Min        -> blows up on them (Attack does the rest)
	--   between Min, Max  -> follows them
	--   past Max, or none -> walks to the nearest defence or the tank, whichever
	--                        is closer
	--
	-- Without both attributes it keeps the old rule and never turns on a player.
	local npcData = context.npcData
	local playerMin, playerMax = npcData.playerMinDistance, npcData.playerMaxDistance
	local bands = bomberLike and type(playerMin) == "number" and type(playerMax) == "number"
	local followPlayer = false

	if bands and target then
		if distToTarget <= playerMin then
			world:set(entity, comps.Target, target)
			npcSystem:SetFocus(entity, nil)
			npcSystem:RequestStateChange(entity, "Attack")
			return
		elseif distToTarget <= playerMax then
			followPlayer = true
		end
	end

	-- What this NPC is walking to, when that is a building rather than a person.
	-- Which of the two comes first is the difference between the types.
	local structure
	if bands or isTankType then
		-- A Tank never follows anyone, so it always lands in the branch below
		if followPlayer then
			-- Walking after the player: no building, so the move below heads
			-- for them
			structure = nil
		else
			-- The closer of the nearest standing defence and the tank. Looked
			-- up on the scan timer, since it walks every defence on the map,
			-- and held between scans while it still stands.
			local held = self._closestStructure
			if held and (held.Parent == nil
				or (not npcSystem:IsTank(held) and (held:GetAttribute("Hitpoints") or 0) <= 0))
			then
				held = nil
			end

			if scanDue or not held then
				local defence, defenceDist = npcSystem:GetNearestDefence(pos, STRUCTURE_SEARCH_RADIUS)
				if defence and (defence:GetAttribute("Hitpoints") or 0) <= 0 then
					defence = nil
				end

				held = defence
				if tank and (not defence or npcSystem:GetPartDistance(pos, tank) < defenceDist) then
					held = tank
				end
			end

			self._closestStructure = held
			structure = held
		end
	elseif bomberLike then
		-- A defence that has opened fire comes before the tank. It is standing
		-- between this bomber and where it was going, and it is doing damage in
		-- the meantime -- so it is dealt with first and the tank is what it goes
		-- back to afterwards.
		structure = committed or tank
	else
		-- A generalist this close to the tank is past everything that was meant
		-- to stop it, so nothing else is looked at. Dropped outright rather than
		-- parked: whatever it was committed to is no longer what it is doing.
		structure = tank or committed

		if tank and committed then
			committed = nil
			self._targetDefence = nil
		end

		-- Nobody to go after -- every player in a safe zone, dead or gone --
		-- and nothing near to break: it goes for the nearest standing defence
		-- and, with none left, the tank wherever it is, rather than standing
		-- about. Looked up on the scan timer and held between scans while it
		-- still stands, as the Tank type's is. The moment a player can be gone
		-- after again, they come first once more.
		if not structure and not target then
			local held = self._closestStructure
			if held and (held.Parent == nil
				or (not npcSystem:IsTank(held) and (held:GetAttribute("Hitpoints") or 0) <= 0))
			then
				held = nil
			end

			if scanDue or not held then
				local defence = npcSystem:GetNearestDefence(pos, STRUCTURE_SEARCH_RADIUS)
				if defence and (defence:GetAttribute("Hitpoints") or 0) <= 0 then
					defence = nil
				end
				held = defence or anyTank
			end

			self._closestStructure = held
			structure = held
		end
	end

	-- Run into a wall? Then that is what this NPC is doing now. Checked before
	-- the tower it may be walking to and before the player, because neither is
	-- reachable through a wall -- whatever it was heading for, this is in the
	-- way of it.
	--
	-- Contact rather than attack range: a wall is not something an NPC picks out
	-- and goes for, it is something it runs into. Attack holds position and stays
	-- on it until it comes down, so touching one is a commitment to breaking it.
	if scanDue then
		local touching = npcSystem:GetNearestDefence(pos, WALL_CONTACT_DISTANCE)
		if touching and (touching:GetAttribute("Hitpoints") or 0) > 0 then
			npcSystem:RequestStateChange(entity, "Attack", touching)
			return
		end
	end

	if not target and not structure then
		-- Nobody to chase and nothing to break. Hold position and try again next
		-- update rather than dropping to Idle, which the NPC is never meant to
		-- re-enter.
		world:set(entity, comps.Target, nil)
		npcSystem:SetFocus(entity, nil)
		return
	end

	-- A committed tower is the target outright -- not merely what this NPC is
	-- walking to while still nominally after the player. It has stopped going for
	-- the player, so nothing here should still say that it is.
	world:set(entity, comps.Target, structure or target)

	-- And the clients are told, so the model turns to face the tower on the way
	-- across rather than walking at it sideways while staring at the player.
	-- Deduplicated inside SetFocus, so this costs nothing per tick.
	npcSystem:SetFocus(entity, structure)

	-- Where this NPC is walking, and what it attacks when it gets there. A
	-- committed tower wins over the player outright: it is being shot at, and
	-- walking off to the player leaves it being shot at from behind.
	local goalPos
	if structure then
		goalPos = npcSystem:GetStructurePosition(structure)

		-- Measured to the nearest face rather than the centre, so it stops at the
		-- building rather than trying to stand inside it
		if npcSystem:GetPartDistance(pos, structure) <= range then
			npcSystem:RequestStateChange(entity, "Attack", structure)
			return
		end
	else
		-- Where they stood at this tick's refresh, not an engine read per NPC
		goalPos = npcSystem:GetCharacterPosition(target) or target.PrimaryPart.Position

		-- Close enough to attack? How close that is belongs to the enemy, not to
		-- this state: melee has to be standing over the player, while a ranged one
		-- stops short here and opens fire from where it is. Stopping is the whole
		-- of being ranged -- Attack holds position, so nothing else has to change.
		--
		-- The distance is horizontal, which is what makes a range mean what it
		-- says: see GetNearestCharacter.
		--
		-- Never for a bomber. With nothing to blow up it still walks along with
		-- the crowd -- so it is where the buildings are once any go up -- but it
		-- does not turn on the player however close they get. Skipping the check
		-- rather than returning here: it still has to reach the movement below.
		if not bomberLike and distToTarget <= range then
			npcSystem:RequestStateChange(entity, "Attack")
			return
		end
	end

	self:_walkToward(pos, goalPos, dt, true)
end

--[=[
	The cutscene's chase (customData.cutscene): the nearest player, re-picked
	every update, and nothing else -- not the oil tank, not a tower shooting
	at it. But a wall it has run into comes first -- a fence on the grid, say:
	whoever it is after is not reachable through it. Contact rather than
	attack range: Attack stays on it until it comes down, then hands it back
	to the chase. Close enough to attack is as close as Attack holds it to --
	a bomber's PlayerMinDistance where it has one, anyone else's Range -- or
	the two would hand it back and forth without it ever moving.
]=]
function State:_chasePlayer(pos: Vector3, dt: number, range: number, bomberLike: boolean, scanDue: boolean)
	local context = self.context
	local world = context.world
	local npcSystem = context.npcSystem
	local entity = context.entity
	local comps = npcSystem:GetComponents()

	if scanDue then
		local touching = npcSystem:GetNearestDefence(pos, WALL_CONTACT_DISTANCE)
		if touching and (touching:GetAttribute("Hitpoints") or 0) > 0 then
			npcSystem:RequestStateChange(entity, "Attack", touching)
			return
		end
	end

	local target, distToTarget = npcSystem:GetNearestCharacter(pos)
	if not target then
		-- Nobody to chase -- every player dead or gone. Hold position and try
		-- again next update rather than dropping to Idle.
		world:set(entity, comps.Target, nil)
		npcSystem:SetFocus(entity, nil)
		return
	end

	world:set(entity, comps.Target, target)
	npcSystem:SetFocus(entity, nil)

	-- Where they stood at this tick's refresh, not an engine read per NPC
	local goalPos = npcSystem:GetCharacterPosition(target) or target.PrimaryPart.Position

	local playerMin = context.npcData.playerMinDistance
	local reach = if bomberLike and type(playerMin) == "number" then playerMin else range
	if distToTarget <= reach then
		npcSystem:RequestStateChange(entity, "Attack")
		return
	end

	self:_walkToward(pos, goalPos, dt, true)
end

--[=[
	One tick's walk toward `goalPos`: round anything in the way, pushed off
	the NPCs close by -- and, with `align`, matching their heading, so a horde
	streams as one -- and clipped against the world. Whether it moved: not
	once it is there, or with nowhere to go.
]=]
function State:_walkToward(pos: Vector3, goalPos: Vector3, dt: number, align: boolean): boolean
	local context = self.context
	local world = context.world
	local npcSystem = context.npcSystem
	local entity = context.entity
	local comps = npcSystem:GetComponents()

	local repl = world:get(entity, comps.NPCReplicationData)

	-- Head straight at whatever this NPC is going for, on the ground plane only.
	-- Y is the client's from the spawn position onward, so the server never moves
	-- it -- a goal at a different height must not drag the NPC up or down to it.
	local toTarget = goalPos - pos
	local direction = Vector3.new(toTarget.X, 0, toTarget.Z)
	if direction.Magnitude > REACHED_THRESHOLD then
		local seekDir = direction.Unit

		-- Look ahead for anything in the way, on a timer rather than every tick
		self._avoidTimer += dt
		if self._avoidTimer >= AVOID_INTERVAL then
			self._avoidTimer -= AVOID_INTERVAL
			self:_refreshAvoidance(pos, seekDir)
		end

		-- ...but blend in a push away from whichever NPCs are already close, so
		-- the next position depends on where everyone else is right now and two
		-- of them cannot settle onto the same CFrame -- plus the pack's average
		-- heading, so neighbours agree on a direction instead of cutting across
		-- each other.
		local separation, alignment = npcSystem:ComputeSeparation(entity, pos)
		local steer = seekDir
		if separation.Magnitude > 0 then
			steer = seekDir + separation.Unit * SEPARATION_WEIGHT
			if steer.Magnitude < 1e-4 then
				-- Seek and separation cancelled out; keep pushing off the crowd
				steer = separation
			end
		end

		if align and alignment.Magnitude > 0 then
			steer += alignment * ALIGNMENT_WEIGHT
		end

		-- Sidestep whatever is blocking the way. Added after separation so an
		-- obstacle wins over crowd pressure -- being shoved into a wall by the
		-- NPCs behind should not stop the sidestep.
		if self._avoidDir.Magnitude > 0 then
			steer += self._avoidDir * AVOID_WEIGHT
		end

		if steer.Magnitude < 1e-4 then
			steer = seekDir
		end

		local moveDir = steer.Unit
		local baseSpeed = world:get(entity, comps.Speed) or 16
		local chaseSpeed = baseSpeed * CHASE_SPEED_MULTIPLIER
		local moveDelta = moveDir * chaseSpeed * dt

		-- Don't overshoot the target
		if moveDelta.Magnitude > direction.Magnitude then
			moveDelta = direction
		end

		-- Clip the move against the world. This is what actually stops them
		-- walking through walls, so it cannot be put on a timer -- but it can be
		-- skipped while the look-ahead ray has already proven the way is open for
		-- longer than this step, and the NPC is still heading that way.
		local step = moveDelta.Magnitude
		local coasting = self._clearFor > step
			and self._clearHeading ~= nil
			and moveDir:Dot(self._clearHeading) >= CLEARANCE_MIN_DOT

		-- Not staggered across ticks, and it cannot be: resolveMove clips the move
		-- but never pushes an NPC back out of something. Skipping a tick lets the
		-- full move into the wall land and stay, so an NPC pressed against a wall
		-- would creep through it at a fraction of its speed per second.
		--
		-- Skipping while coasting is safe by contrast, because that rests on the
		-- look-ahead ray having positively proven the ground ahead is empty.
		if coasting then
			self._clearFor -= step
		else
			self._clearFor = 0
			moveDelta = resolveMove(pos, moveDelta)
		end

		if moveDelta.Magnitude < 1e-4 then
			-- Blocked: stop broadcasting a heading, or neighbours would keep
			-- aligning to motion that is no longer happening
			npcSystem:SetMoveDirection(entity, 0, 0)
			return false
		end

		-- Publish the heading this NPC actually moved along -- post-clip, so
		-- neighbours align to real motion, not to an intent a wall rejected
		local finalDir = moveDelta.Unit
		npcSystem:SetMoveDirection(entity, finalDir.X, finalDir.Z)

		local newPos = pos + moveDelta
		local newCFrame = CFrame.new(newPos, newPos + finalDir)

		-- Update transform
		world:set(entity, comps.Transform, newCFrame)

		-- Update replication data
		if repl then
			repl.position = newPos
			world:set(entity, comps.NPCReplicationData, repl)
		end

		-- Enqueue network update
		if npcSystem._EnqueueReplicationUpdate then
			npcSystem:_EnqueueReplicationUpdate(entity, newPos)
		end
		return true
	end
	return false
end

-- A spot to wander to: anywhere within ROAM_RADIUS of `home`, and at least
-- ROAM_MIN_STEP from `from` when a few tries find one
local function pickSpot(home: Vector3, from: Vector3): Vector3
	local spot = home
	for _ = 1, 4 do
		local angle = math.random() * 2 * math.pi
		local distance = ROAM_RADIUS * math.sqrt(math.random())
		spot = home + Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance)
		local dx, dz = spot.X - from.X, spot.Z - from.Z
		if dx * dx + dz * dz >= ROAM_MIN_STEP * ROAM_MIN_STEP then
			break
		end
	end
	return spot
end

--[=[
	A tick of wandering, while nobody is alive to fight: after nothing and
	facing nothing, it walks from spot to spot around where this roam began --
	a new one when it gets there, runs into something, or takes too long.
]=]
function State:_roam(pos: Vector3, dt: number)
	local context = self.context
	local npcSystem = context.npcSystem
	local entity = context.entity

	context.world:set(entity, npcSystem:GetComponents().Target, nil)
	npcSystem:SetFocus(entity, nil)

	local home = self._roamHome
	if not home then
		home = pos
		self._roamHome = home
		self._roamSpot = nil
	end

	self._roamTime += dt
	if not self._roamSpot or self._roamTime >= ROAM_GIVE_UP then
		self._roamSpot = pickSpot(home, pos)
		self._roamTime = 0
	end

	-- There, or stopped by something: another spot next tick
	if not self:_walkToward(pos, self._roamSpot, dt, false) then
		self._roamSpot = nil
	end
end

function State:exit() end

return State
