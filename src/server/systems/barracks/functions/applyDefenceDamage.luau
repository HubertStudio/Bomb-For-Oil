--!nonstrict

--[=[
	Deals a defence's damage to what is standing in its range.

	`attack` is the config's Attack field: 0 hits nothing, 1 hits a single
	zombie, 2 hits every zombie in range. Shared because a trap detonating and a
	tower loosing an arrow differ only in when they fire, not in how they pick
	what to hit.

	Returns how many were hit, so a caller can tell an empty range from a shot
	that landed.

	`owner` is the UserId of whoever placed the defence: what it kills are
	theirs (NPCSystem:RegisterDamage's killer).
]=]

local ATTACK_NONE = 0
local ATTACK_SINGLE = 1

--[=[
	The net id nearest `position`, measured on the ground plane.

	Flat for the same reason the range query is: a server NPC keeps the Y it
	spawned with, so height differences are noise rather than distance.
]=]
local function nearest(npcSystem, position: Vector3, netIds: { number }): number?
	local best, bestDistance = nil, math.huge

	for _, netId in netIds do
		local pos = npcSystem:QueryPosition(netId)
		if pos then
			local dx, dz = pos.X - position.X, pos.Z - position.Z
			local distance = dx * dx + dz * dz

			if distance < bestDistance then
				best, bestDistance = netId, distance
			end
		end
	end

	return best
end

return function(npcSystem, position: Vector3, netIds: { number }, attack: number, damage: number, owner: number?): number
	if not npcSystem or attack == ATTACK_NONE or damage <= 0 or #netIds == 0 then
		return 0
	end

	if attack == ATTACK_SINGLE then
		-- One target only: the closest, so a single-shot defence spends its
		-- damage on whatever reached it first rather than an arbitrary one
		local target = nearest(npcSystem, position, netIds)
		if not target then
			return 0
		end

		npcSystem:RegisterDamage(target, damage, nil, owner)
		return 1
	end

	for _, netId in netIds do
		npcSystem:RegisterDamage(netId, damage, nil, owner)
	end

	return #netIds
end
