--!nonstrict

local EnemyCombatConfig = shared("EnemyCombatConfig")
local enemyBlast = shared("enemyBlast")
local npcCollision = shared("npcCollision")
local Profiler = shared("Profiler")

local isBreakable = enemyBlast.IsBreakable
local damageStructure = enemyBlast.DamageStructure
local damagePlayer = enemyBlast.DamagePlayer

-- The shove off the crowd is clipped against the world as Chase's walking is
-- (npcCollision). Measured on its own, so its cost shows apart from Chase's.
local resolveMove = Profiler.wrapInner("NPC.Server > wall check: attack push", npcCollision.ResolveMove)

local LOSE_TARGET_DISTANCE = 50      -- Beyond this, stop attacking and chase again

-- Slack on top of the NPC's own range before it gives up and chases again. An
-- attacker holds still while its target does not, so without a margin a player
-- shuffling on the spot flips it between Chase and Attack every few ticks --
-- which resets the swing timer each way and stops it ever landing a hit.
local RANGE_MARGIN = 2
local SEPARATION_SPEED_FACTOR = 0.5  -- Fraction of base speed used to shove off crowding NPCs

--[=[
	A Bomber going off: everything in its blast takes its Damage (see
	enemyBlast) -- the players caught in it only BomberPlayerDamageShare of it
	-- and then it is spent -- killed through the ordinary damage path, so it
	dies the way anything else does: the clients get the state change and
	whatever counts defeated enemies counts this one.
]=]
local function detonate(npcSystem, entity, npcPos: Vector3, npcData, reach: number)
	-- Never smaller than the reach it went off at, so whatever set it off is
	-- always inside the blast
	enemyBlast.Apply(
		npcSystem,
		npcPos,
		enemyBlast.Radius(npcData, reach),
		npcData.damage,
		npcData.damage * EnemyCombatConfig.BomberPlayerDamageShare
	)

	local netId = npcSystem:GetNetId(entity)
	if netId then
		npcSystem:RegisterDamage(netId, math.huge)
	end
end

local State = {}
State.__index = State

function State.new(context)
	local self = setmetatable({
		-- One timer, not two. There used to be an _attackTimer and a
		-- _cooldownTimer, both started at zero and both advanced by the same dt
		-- every tick and never reset independently -- so they always held the
		-- same value, and the "duration" was never added to the "cooldown". The
		-- hit landed partway through a cycle whose length was the cooldown
		-- alone, which is what this keeps doing, with one timer saying so.
		_attackTimer = 0,
		_hasDealtDamage = false,
		-- The defence this NPC broke off to hit, if it is hitting one rather
		-- than a player. Handed over by Chase.
		_defence = nil,
		context = context,
	}, State)
	return self
end

function State:enter(_, _, _, defence: BasePart?)
	-- Holding ground: neighbours should not align to this NPC's old heading
	local context = self.context
	context.npcSystem:SetMoveDirection(context.entity, 0, 0)

	self._attackTimer = 0
	self._hasDealtDamage = false

	-- Nil for the ordinary case of attacking a player
	self._defence = defence
end

function State:update(_, _, _, dt: number)
	self._attackTimer += dt

	local context = self.context
	local world = context.world
	local npcSystem = context.npcSystem
	local entity = context.entity
	local comps = npcSystem:GetComponents()

	-- Nobody alive in the server: whatever it was hitting is let go, and it
	-- wanders with the rest (Chase) until someone is back
	if npcSystem:IsRoaming() then
		npcSystem:RequestStateChange(entity, "Chase")
		return
	end

	-- Get NPC position
	local transform = world:get(entity, comps.Transform)
	if not transform or typeof(transform) ~= "CFrame" then
		return
	end
	local npcPos = transform.Position

	-- All of these read per tick rather than cached on entry, so an enemy retuned
	-- mid-night picks the change up on its next swing.
	local npcData = context.npcData

	local isBomber = npcData.kind == EnemyCombatConfig.Types.Bomber
	-- Targets like a Bomber, but hits in melee and keeps hitting
	local isVenomous = npcData.kind == EnemyCombatConfig.Types.Venomous
	local bomberLike = isBomber or isVenomous
	local isTankType = npcData.kind == EnemyCombatConfig.Types.Tank
	-- The cutscene's zombies (NPCService, customData.cutscene) are all here for
	-- the player -- a Tank and a bomber too, which elsewhere are only ever here
	-- for a building (Chase)
	local forPlayer = npcData.cutscene == true

	-- How far this one reaches
	local reach = npcData.range + RANGE_MARGIN

	-- The defence this NPC came here to break, while it is still worth hitting.
	-- Re-checked every tick rather than trusted: another zombie may have finished
	-- it off, or the owner may have picked it back up mid-swing.
	local defence = self._defence
	if defence and not isBreakable(npcSystem, defence) then
		defence = nil
		self._defence = nil
	end

	-- Measured the same way Chase ranked it, so an NPC cannot be close enough to
	-- choose a wall and too far to hit it
	if defence and npcSystem:GetPartDistance(npcPos, defence) > reach then
		defence = nil
		self._defence = nil
	end

	-- Find nearest player
	-- Per-tick cache on NPCSystem rather than a Players:GetPlayers() per NPC
	local targetChar, distance = npcSystem:GetNearestCharacter(npcPos)

	-- A bomber with PlayerMinDistance on its Configuration blows up on a player
	-- who comes inside it -- Chase sends it here when one does. Its reach on a
	-- player is that distance, not its Range, which is how near it has to get
	-- to a building. A player who backs off past it before the blast sends it
	-- back to Chase, which follows them again.
	local playerMin = npcData.playerMinDistance
	local bomberOnPlayer = bomberLike and not defence and type(playerMin) == "number"
	if bomberOnPlayer then
		reach = playerMin + RANGE_MARGIN
	end

	-- Otherwise a bomber is only ever here for a building. Whatever it came for
	-- has gone, so it has nothing to do here -- and it must not fall through to
	-- hitting whoever happens to be standing next to it.
	if not defence and bomberLike and not bomberOnPlayer and not forPlayer then
		npcSystem:RequestStateChange(entity, "Chase")
		return
	end

	-- Nor does a Tank stay here once its building is gone: players do not exist
	-- to it, so it goes straight back to walking to the next one rather than
	-- hitting whoever is standing next to it
	if not defence and isTankType and not forPlayer then
		npcSystem:RequestStateChange(entity, "Chase")
		return
	end

	-- Nothing to hit and nobody to hit: back to chasing. Idle is spawn-only now.
	-- A live defence is reason enough to stay, even with no player anywhere near
	-- -- the wall between the wave and the base is worth breaking on its own.
	if not defence and (not targetChar or distance > LOSE_TARGET_DISTANCE) then
		npcSystem:RequestStateChange(entity, "Chase")
		return
	end

	-- What this NPC is on. A defence outright rather than the player it happens
	-- to be nearest: it is not chasing anyone while it is breaking something, and
	-- the moment the defence goes the player takes over again on its own.
	local focus = defence or targetChar

	local target = world:get(entity, comps.Target)
	if target ~= focus then
		world:set(entity, comps.Target, focus)
	end

	-- Only defences are sent -- the client picks the nearest player itself, by the
	-- same rule the server does, so the two agree without anything on the wire
	npcSystem:SetFocus(entity, defence)

	-- Attackers hold position, so arrivals would walk straight into them. Keep
	-- shoving off nearby NPCs while attacking, at a fraction of chase speed --
	-- through the same wall check Chase walks by. A horde piled on a fence is all
	-- in here, and unchecked, the crowd behind shoved the front of it straight
	-- through the fence, or into the wall beside the player it was hitting.
	local separation = npcSystem:ComputeSeparation(entity, npcPos)
	if separation.Magnitude > 0 then
		local baseSpeed = world:get(entity, comps.Speed) or 16
		local shove = resolveMove(npcPos, separation.Unit * baseSpeed * SEPARATION_SPEED_FACTOR * dt)

		-- Pinned against a wall with nowhere to slide: it stays put, and there is
		-- nothing to send
		if shove.Magnitude > 1e-4 then
			local newPos = npcPos + shove

			world:set(entity, comps.Transform, CFrame.new(newPos, newPos + transform.LookVector))

			local repl = world:get(entity, comps.NPCReplicationData)
			if repl then
				repl.position = newPos
				world:set(entity, comps.NPCReplicationData, repl)
			end

			if npcSystem._EnqueueReplicationUpdate then
				npcSystem:_EnqueueReplicationUpdate(entity, newPos)
			end
		end
	end

	-- Seconds between its attacks -- an interval, so smaller is faster. See
	-- EnemyCombatConfig; note it is the inverse of the defences' FireRate.
	local interval = npcData.fireRate

	-- Where in that interval the hit lands. A share of the interval rather than
	-- a fixed wind-up, because a fixed one longer than the interval would never
	-- elapse before the cycle restarted -- a fast enemy would deal no damage at
	-- all, which is the wrong way round for the attribute that makes it fast.
	local windup = interval * EnemyCombatConfig.WindupShare

	-- A defence in reach is hit in preference to a player. It is the thing
	-- physically between this NPC and where it wants to be, so walking off to the
	-- player instead would only be blocked by it again.
	local inReach = if defence then true else distance <= reach

	-- Attack logic
	if inReach then
		-- Deal damage once the wind-up has played out
		if self._attackTimer >= windup and not self._hasDealtDamage then
			-- A bomber does not land a hit: it goes off, and everything in range
			-- takes it -- the building or player it came for along with whatever
			-- else is standing near. Then it is gone, so nothing after this
			-- belongs to it.
			if isBomber then
				detonate(npcSystem, entity, npcPos, npcData, reach)
				return
			end

			-- Per hit, not per second: an enemy's damage per second is its
			-- Damage over its FireRate. The defences go the other way, so do not
			-- carry the reasoning across.
			if defence then
				damageStructure(npcSystem, defence, npcData.damage)
			else
				-- `distance` is this tick's, measured to this same character, so
				-- there is nothing a second measurement here would catch
				damagePlayer(targetChar, npcData.damage)
			end
			self._hasDealtDamage = true
		end

		-- Cycle complete. The remainder is carried rather than zeroed, so a fast
		-- attacker keeps its cadence instead of losing part of a tick every time
		-- and drifting slower than its FireRate says.
		if self._hasDealtDamage and self._attackTimer >= interval then
			self._attackTimer -= interval
			self._hasDealtDamage = false
		end
	else
		-- Target moved out of range during attack, chase them
		npcSystem:RequestStateChange(entity, "Chase")
	end
end

function State:exit()
end

return State
