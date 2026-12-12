--!nonstrict

--[=[
	A trap that has been placed in the world.

	Armed on creation. Once any zombie comes within its range it commits: a fuse
	runs for a fixed time and then it explodes, whether or not anything is still
	standing there. A trap is spent by going off -- there is no rearming, and
	the service destroys the part afterwards.

	Owns no placement bookkeeping. Update returns true when it has gone off, and
	whoever created it is responsible for releasing the cells and removing the
	part -- this only knows how to wait, damage, and bang.
]=]

local Net = shared("Net")
local applyDefenceDamage = shared("applyDefenceDamage")
local TotemsService = shared("TotemsService")

-- Same namespace BarracksService opens -- Net caches namespaces by name
local ns = Net.Server("Defence")
local defenceExploded = ns:Event("DefenceExploded")

local Trap = {}
Trap.__index = Trap

-- Seconds between a zombie entering the range and the explosion
Trap.FUSE_TIME = 2

-- How often an armed trap looks for a zombie. Well below the fuse, and far
-- cheaper than checking every heartbeat: each check walks every live NPC.
Trap.CHECK_INTERVAL = 0.2

-- Attack semantics from the defence configs: 0 hits nothing, 1 hits a single
-- zombie, 2 hits every zombie in range.
local ATTACK_NONE = 0

--[=[
	Wraps the part the server stood where the trap was placed.

	Stats are read once, off the part's attributes, which were frozen at what
	the player paid for -- so upgrading traps later does not retune the ones
	already in the ground.
]=]
function Trap.new(part: BasePart, npcSystem)
	return setmetatable({
		_part = part,
		_npcSystem = npcSystem,

		_range = part:GetAttribute("Range") or 0,
		_damage = part:GetAttribute("Damage") or 0,
		_attack = part:GetAttribute("Attack") or ATTACK_NONE,

		-- Whoever placed it, by UserId: what it kills are theirs (KillsService)
		_owner = part:GetAttribute("Owner"),

		-- Seconds left on the fuse, or nil while still waiting for a target
		_fuse = nil,
		_sinceCheck = 0,
		_spent = false,
	}, Trap)
end

--[=[
	Its damage read again off the part: a barracks boost coming or going
	changes what a trap already in the ground does
	(BarracksService:_applyBoost).
]=]
function Trap:Retune()
	self._damage = self._part:GetAttribute("Damage") or 0
end

function Trap:IsSpent(): boolean
	return self._spent
end

-- Net ids of every zombie standing in the trap's range
function Trap:_targets(): { number }
	if not self._npcSystem or self._range <= 0 then
		return {}
	end

	-- Flat, not spherical: a server NPC keeps the Y it spawned with, so a
	-- height difference between the spawn pad and wherever this was placed
	-- would put every zombie permanently out of a 3D range check.
	return self._npcSystem:QueryInRangeFlat(self._part.Position, self._range)
end

--[=[
	Starts the fuse.

	Committed from here on: zombies wandering back out do not disarm it, which
	is what makes a trap something to lure things onto rather than a turret.
]=]
function Trap:_startFuse()
	self._fuse = Trap.FUSE_TIME

	-- Replicates, so a client can play a blinking or beeping tell off it
	self._part:SetAttribute("Triggered", true)
end

--[=[
	Advances the trap, and says whether it is finished.

	Returns true once it has gone off, or if the part has been taken out from
	under it -- either way the caller should stop updating it.
]=]
function Trap:Update(dt: number): boolean
	if self._spent then
		return true
	end

	-- Destroyed by something else while it sat there
	if not self._part.Parent then
		self._spent = true
		return true
	end

	if self._fuse then
		self._fuse -= dt
		if self._fuse <= 0 then
			self:Explode()
			return true
		end
		return false
	end

	self._sinceCheck += dt
	if self._sinceCheck < Trap.CHECK_INTERVAL then
		return false
	end
	self._sinceCheck = 0

	if #self:_targets() > 0 then
		self:_startFuse()
	end

	return false
end

--[=[
	Damages what is in range and marks the trap spent.

	Targets are re-queried here rather than remembered from the trigger, so what
	takes the blast is what is standing there when it goes off.
]=]
function Trap:Explode()
	if self._spent then
		return
	end
	self._spent = true

	-- With the placed totems' Defences percent on top (TotemsService; Totem8's +20%), as it stands when it goes off
	applyDefenceDamage(
		self._npcSystem,
		self._part.Position,
		self:_targets(),
		self._attack,
		TotemsService:Apply("Defences", self._damage),
		self._owner
	)

	self:_playEffect()
end

--[=[
	The bang.

	Sent to the clients rather than made here: the effect is the bomb VFX and
	its sound, both of which are client-side, and a trap going off should look
	like everything else in this game that explodes.

	No Roblox Explosion instance -- the damage has already been dealt through the
	NPC system, and a real blast would fling players and unweld whatever it
	caught.
]=]
function Trap:_playEffect()
	defenceExploded:FireAll(self._part.Position)
end

return Trap
