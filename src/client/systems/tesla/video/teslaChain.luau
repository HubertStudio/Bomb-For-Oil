--!nonstrict

--[=[
	The Tesla gun's fork, as TeslaGunService strikes it in the gameplay place:
	the zombie aimed at first, then from every zombie hit the `branches`
	nearest ones not hit yet within `jump` studs of it (flat, across X and Z),
	tier after tier down to `depth` -- the strike itself the first -- the
	damage multiplied by `falloff` at every tier.

	`candidates` is every zombie that can be struck, as { id, position }, in a
	fixed order so the same horde forks the same way every time. Returns the
	links -- { from, to, tier }, a `from` of 0 being the gun -- and the damage
	each zombie struck takes, by id.

	The tesla tower's fork is the same (Turret). Only a copy, for the tower's
	video on its sign's card (TeslaTowerVideo; the lobby's, 12-03): the real
	strikes are the server's.
]=]

export type Stats = {
	damage: number,
	branches: number,
	depth: number,
	falloff: number,
	jump: number,
}

return function(candidates: { { id: any, position: Vector3 } }, target: any, stats: Stats)
	local positions = {}
	for _, candidate in candidates do
		positions[candidate.id] = candidate.position
	end
	if not positions[target] then
		return {}, {}
	end

	local hit = { [target] = true }
	local links = { { 0, target, 1 } }
	local damage = { [target] = stats.damage }

	local tier = { target }
	local amount = stats.damage
	local jumpSq = stats.jump * stats.jump

	for depth = 2, stats.depth do
		amount *= stats.falloff
		local nextTier = {}

		for _, fromId in tier do
			local fromPos = positions[fromId]
			for _ = 1, stats.branches do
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
				damage[best] = amount
				table.insert(links, { fromId, best, depth })
				table.insert(nextTier, best)
			end
		end

		if #nextTier == 0 then
			break
		end
		tier = nextTier
	end

	return links, damage
end
