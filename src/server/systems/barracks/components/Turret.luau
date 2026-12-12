--!nonstrict

--[=[
	A placed defence that shoots: an archer tower or a canon.

	The two behave identically here -- hold a mark, fire on a cadence, damage it
	-- and differ only in their numbers and in how the client draws the shot. An
	arrow lobs, a cannonball goes flat, and neither of those is the server's
	business.

	Shoots whatever comes into range, forever -- unlike a trap, which is spent
	by going off. Nothing here ends, so Update only reports finished if the part
	it belongs to has been taken away.

	Damage in the config is per second and firerate is shots per second, so a
	shot lands damage / firerate every 1 / firerate seconds. Raising firerate
	makes the tower shoot faster for smaller hits without changing what it does
	over a second.
]=]

local Net = shared("Net")
local applyDefenceDamage = shared("applyDefenceDamage")
local ShotConfig = shared("ShotConfig")
local TotemsService = shared("TotemsService")

-- Same namespace BarracksService opens -- Net caches namespaces by name
local ns = Net.Server("Defence")
local defenceTarget = ns:Event("DefenceTarget")

-- Every link of a chain strike, sent per shot. Unlike a plain shot the clients
-- cannot work this out themselves -- which zombies it forks to is decided here.
local defenceChain = ns:Event("DefenceChain")

-- A mortar's shell, sent the moment it is thrown, so every client draws it in
-- step with the damage it does on landing. Only the mortar: its shots are few
-- and slow enough for drawing them on a guessed cadence to visibly miss.
local defenceShot = ns:Event("DefenceShot")
local SYNCED_SHOTS = { Mortar = true }

local Turret = {}
Turret.__index = Turret

-- Attack semantics from the defence configs: 0 hits nothing, 1 hits a single
-- zombie, 2 hits every zombie in range. A tower is 1.
local ATTACK_NONE = 0
local ATTACK_SINGLE = 1

-- A lag spike would otherwise leave enough on the accumulator to loose a dozen
-- arrows in one frame. Past this many intervals behind, the backlog is dropped.
local MAX_BACKLOG = 2

-- How often a tower may run a full scan of the wave. Each scan walks every live
-- NPC, so this is a hard ceiling independent of firerate: a machine gun fires
-- sixteen times a second, and without this every one of those was a full walk.
--
-- Only reached when the tower has no mark. While it holds one, checking that
-- mark is two lookups and it never scans at all.
local SCAN_INTERVAL = 0.25

--[=[
	Wraps the part the server stood where the tower was placed.

	Stats come off the part's attributes, frozen at what the player paid for, so
	upgrading the tower type later does not retune the ones already built.
]=]
function Turret.new(part: BasePart, npcSystem)
	local fireRate = part:GetAttribute("FireRate") or 0
	local damage = part:GetAttribute("Damage") or 0

	return setmetatable({
		_part = part,
		_npcSystem = npcSystem,

		_range = part:GetAttribute("Range") or 0,
		-- Nearer than this it cannot shoot at all: a mortar lobs its shells over
		-- anything closer. It only ever marks what is between the two.
		_deadRange = part:GetAttribute("DeadRange") or 0,
		_attack = part:GetAttribute("Attack") or ATTACK_NONE,

		-- Kept for the shared flight profile, which is keyed by defence name
		_defenceName = part:GetAttribute("Defence"),

		-- Whoever placed it, by UserId: what it kills are theirs (KillsService)
		_owner = part:GetAttribute("Owner"),

		-- Chain lightning. Branches of zero means it does not fork, and the shot
		-- simply hits its mark.
		_chainBranches = part:GetAttribute("ChainBranches") or 0,
		_chainDepth = part:GetAttribute("ChainDepth") or 1,
		_chainFalloff = part:GetAttribute("ChainFalloff") or 1,
		_chainRange = part:GetAttribute("ChainRange") or 0,

		-- How wide the splash is where a shell lands. Range is how far it can
		-- throw; this is what the throw catches. A defence with no blast falls
		-- back to its range, which is the old behaviour of hitting everything
		-- it can see.
		_blast = (part:GetAttribute("Blast") or 0) > 0
			and part:GetAttribute("Blast")
			or (part:GetAttribute("Range") or 0),

		-- Per shot, not per second: the config's damage spread across the
		-- shots that fit in a second
		_shotDamage = if fireRate > 0 then damage / fireRate else 0,
		_interval = if fireRate > 0 then 1 / fireRate else math.huge,

		_sinceShot = 0,

		-- Time since the last full scan, so they can be rate limited apart from
		-- the firing cadence
		_sinceScan = SCAN_INTERVAL,

		-- Who it is shooting at, held between shots. Announced to the clients
		-- only when it changes, which is what lets them draw every arrow from
		-- one message instead of one per shot.
		_targetId = nil,
	}, Turret)
end

--[=[
	Its damage and cadence read again off the part. Built frozen at what was
	paid for, but a barracks boost coming or going -- a player joining or
	leaving -- changes what a tower already standing does
	(BarracksService:_applyBoost).
]=]
function Turret:Retune()
	local part = self._part
	local fireRate = part:GetAttribute("FireRate") or 0
	local damage = part:GetAttribute("Damage") or 0
	self._shotDamage = if fireRate > 0 then damage / fireRate else 0
	self._interval = if fireRate > 0 then 1 / fireRate else math.huge
end

--[=[
	Points the tower at `netId`, or at nothing, and tells the clients.

	Only sends on an actual change. A tower firing ten times a second at the
	same zombie is one message, not ten -- the clients run the cadence
	themselves off the FireRate attribute.
]=]
function Turret:_setTarget(netId: number?)
	if self._targetId == netId then
		return
	end

	self._targetId = netId
	defenceTarget:FireAll(self._part, netId)
end

--[=[
	What a shot does now: the tower's own shot, with the placed totems'
	Defences percent added on top (TotemsService; Totem8's +20%, and they add
	like every totem's buff). Read at every shot rather than kept from when the
	tower was built, so a totem put down or picked up counts from the next one.
]=]
function Turret:_hit(): number
	return TotemsService:Apply("Defences", self._shotDamage)
end

--[=[
	Whether the zombie already marked is still worth shooting.

	Two table lookups and a distance compare, against a scan that walks every
	live NPC. This is the whole reason a machine gun at sixteen shots a second
	is affordable: while it holds a mark, it never scans at all.
]=]
function Turret:_stillValid(): boolean
	local netId = self._targetId
	if not netId then
		return false
	end

	local system = self._npcSystem
	if not system:IsAlive(netId) then
		return false
	end

	local pos = system:QueryPosition(netId)
	if not pos then
		return false
	end

	local base = self._part.Position
	local dx, dz = pos.X - base.X, pos.Z - base.Z
	local distance = dx * dx + dz * dz

	-- Walked in too close is as lost as walked out of range
	return distance <= self._range * self._range and distance >= self._deadRange * self._deadRange
end

--[=[
	The zombie to shoot at now: the one already being shot at if it is still
	worth shooting, otherwise the closest that is.

	Held rather than re-picked every shot so the tower focuses fire, which both
	looks deliberate and keeps the target messages rare -- and, far more
	importantly, keeps the scan off the hot path.

	The scan itself is rate limited on top of that. A tower with an empty range
	would otherwise run one every time its cadence came round, which for a
	machine gun is sixteen full walks of the wave every second.
]=]
function Turret:_acquire(): number?
	-- Nothing to do: still shooting what it was shooting
	if self:_stillValid() then
		return self._targetId
	end

	if self._sinceScan < SCAN_INTERVAL then
		-- Not allowed to look again yet. The mark is dropped either way, so the
		-- clients stop drawing shots at something no longer being shot at.
		self:_setTarget(nil)
		return nil
	end
	self._sinceScan = 0

	-- One pass: the nearest comes back directly rather than a list to walk again
	-- -- the nearest it can shoot, past its dead range
	local closest = self._npcSystem:QueryNearestFlat(self._part.Position, self._range, self._deadRange)

	self:_setTarget(closest)
	return closest
end

--[=[
	Advances the tower, and says whether it is finished.

	Only ever finished by its part going away -- a tower is not consumed by
	firing, so this otherwise returns false for the life of the round.
]=]
function Turret:Update(dt: number): boolean
	if not self._part.Parent then
		return true
	end

	-- Nothing to shoot with: no range, no damage, or a firerate of zero
	if self._range <= 0 or self._shotDamage <= 0 or self._attack == ATTACK_NONE then
		return false
	end

	self._sinceShot += dt
	self._sinceScan += dt

	if self._sinceShot < self._interval then
		return false
	end

	if self:_fire() then
		-- Carried rather than zeroed, so the cadence holds instead of drifting a
		-- little later every frame -- but capped, or a stall banks a burst
		self._sinceShot -= self._interval
		if self._sinceShot > self._interval * MAX_BACKLOG then
			self._sinceShot = 0
		end
	else
		-- Nothing in range, so nothing was spent. The tower stays loaded and
		-- shoots the moment something arrives, instead of making it wait out a
		-- cadence it was not there for -- at a firerate of 0.5 that wait would
		-- be two seconds, long enough for a zombie to cross the range untouched.
		--
		-- Held ready, so a zombie walking in is shot at once. Re-checking costs
		-- nothing now: _acquire refuses to scan more often than SCAN_INTERVAL,
		-- so an idle tower running this every frame is a handful of compares.
		self._sinceShot = self._interval
	end

	return false
end

--[=[
	One shot at whatever is in range, and whether it hit anything.

	Targets are picked fresh each shot rather than held, so a tower follows
	whatever is closest now instead of emptying itself into something that has
	already walked past.

	Returning false is what tells Update the shot was not spent, so the tower
	stays loaded rather than burning its cadence on an empty range.
]=]
function Turret:_fire(): boolean
	local system = self._npcSystem
	if not system then
		return false
	end

	-- A mark is picked whatever the attack mode, not only for single-target
	-- defences. A mortar damages everything in range, but its shell still has to
	-- be thrown at something -- this is what the clients draw it flying toward.
	local targetId = self:_acquire()
	if not targetId then
		return false
	end

	-- Forks from the zombie it struck to the ones around it
	if self._chainBranches > 0 and self._chainDepth > 1 then
		self:_chainFrom(targetId)
		return true
	end

	-- Single target: the mark is the whole of it, and it is the same zombie the
	-- clients were told about, so their arrows land on the thing that took the
	-- damage.
	if self._attack == ATTACK_SINGLE then
		system:RegisterDamage(targetId, self:_hit(), nil, self._owner)
		return true
	end

	self:_lobAt(targetId)
	return true
end

--[=[
	Strikes `targetId`, then forks from it through the wave.

	Each tier arcs to the nearest unhit zombies within jump range of the one it
	came from, halving the damage as it goes. A zombie is only ever hit once --
	without that the chain doubles back and pours every tier into the same two.

	One range query for the whole strike. The candidates are collected once
	around the tower, wide enough to cover every jump the chain could make, and
	the forking is then done over that short list rather than walking the wave
	again per node.

	The links go out to the clients because they cannot be derived: which
	zombies a chain reaches is decided here and nowhere else.
]=]
function Turret:_chainFrom(targetId: number)
	local system = self._npcSystem

	-- The tower's own range, and nothing beyond it. Every zombie the chain
	-- touches has to be one the tower could have shot at directly -- the fork
	-- spreads the damage around inside that circle, it does not carry it out
	-- past the edge.
	local candidates = system:QueryInRangeDetailed(self._part.Position, self._range)

	local positions = {}
	for _, candidate in candidates do
		positions[candidate.id] = candidate.position
	end

	local hit = { [targetId] = true }

	-- Link 0 is the tower itself, so the clients know where the first arc starts.
	-- The third value is the tier, which is what lets the clients fade each fork
	-- the same way the damage falls off.
	local links = { { 0, targetId, 1 } }

	-- (the totems' boost on the first link, and so on every fork after it, falling off as they do)
	local damage = self:_hit()
	system:RegisterDamage(targetId, damage, nil, self._owner)

	local tier = { targetId }
	local jumpSq = self._chainRange * self._chainRange

	for depth = 2, self._chainDepth do
		damage *= self._chainFalloff

		local nextTier = {}

		for _, fromId in tier do
			local fromPos = positions[fromId]
			if not fromPos then
				continue
			end

			-- The nearest unhit zombies within a jump, `branches` of them.
			-- Selection sort over a short list: the branch count is a handful,
			-- so this beats sorting every candidate to take two.
			for _ = 1, self._chainBranches do
				local best, bestDistance = nil, jumpSq

				for _, candidate in candidates do
					if hit[candidate.id] then
						continue
					end

					local dx = candidate.position.X - fromPos.X
					local dz = candidate.position.Z - fromPos.Z
					local distance = dx * dx + dz * dz

					if distance <= bestDistance then
						best, bestDistance = candidate.id, distance
					end
				end

				if not best then
					break
				end

				hit[best] = true
				system:RegisterDamage(best, damage, nil, self._owner)
				table.insert(links, { fromId, best, depth })
				table.insert(nextTier, best)
			end
		end

		if #nextTier == 0 then
			break
		end

		tier = nextTier
	end

	defenceChain:FireAll(self._part, links)
end

--[=[
	Throws a shell at the marked zombie, landing after its flight.

	The damage waits for the shell rather than going off when the trigger is
	pulled: a mortar is up to two and a half seconds in the air, and killing
	everything before the shell arrives would make the projectile a lie.

	It also lands where the shell lands -- around the target, in the defence's
	blast radius -- not around the mortar. Range is how far it can throw; blast
	is what the throw actually catches.
]=]
function Turret:_lobAt(targetId: number)
	local system = self._npcSystem
	local origin = self._part.Position
	local aimedAt = system:QueryPosition(targetId) or origin

	local flight = ShotConfig.flightTime(self._defenceName, (aimedAt - origin).Magnitude)

	-- Where it is aimed goes too, for a client that cannot see the target
	if SYNCED_SHOTS[self._defenceName] then
		defenceShot:FireAll(self._part, targetId, aimedAt)
	end

	task.delay(flight, function()
		-- Torn down while the shell was still in the air
		if not self._part.Parent then
			return
		end

		-- Where the shell actually comes down. The client's shell homes on the
		-- target, so it follows it: reading the position again here is what
		-- keeps the blast under the shell rather than where it was aimed.
		local impact = system:QueryPosition(targetId) or aimedAt

		local caught = system:QueryInRangeFlat(impact, self._blast)
		if #caught == 0 then
			return
		end

		applyDefenceDamage(system, impact, caught, self._attack, self:_hit(), self._owner)
	end)
end

return Turret
