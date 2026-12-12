--!nonstrict

--[=[
	Buying one perk, server-side, for every perk.

	The families differ only in which config holds the prices and what the value
	is called, so the rule lives here once: the level has to be the next one, the
	bones have to be there, and the charge happens before anything is applied.

	Levels are per player. These are things a player carries -- how hard they
	hit, how much they can take -- unlike the site equipment the tycoon pads
	upgrade, which everyone shares.
]=]

local toPlayer = shared("toPlayer")
local canUpgradeTree = shared("canUpgradeTree")
local BonesService = shared("BonesService")

export type PerkSpec = {
	config: any, -- the family's config: Dictionary, Capacity, MaxLevel
	request: any, -- the Net Rpc the client calls
	key: string, -- what the value is stored and published as
	-- Whether `player` may buy perk `id` at all, for one not everyone may:
	-- Gun Tier V wants the Tier V Pass (increaseGunTier). Nil for none.
	allowed: ((player: Player, id: string) -> boolean)?,
}

return function(self, spec: PerkSpec)
	spec.request:OnRequest(function(user, id)
		-- Net hands the callback a wrapped user; everything keyed by player --
		-- the level tables here, the balance in BonesService -- uses the raw one
		local player = toPlayer(user)
		if not player then
			return false
		end

		local wanted = spec.config.Dictionary[id]
		if not wanted then
			warn(("[%s] no level for perk %q -- the config's Dictionary has no entry for it")
				:format(spec.key, tostring(id)))
			return false
		end

		if spec.allowed and not spec.allowed(player, id) then
			return false
		end

		local levels = self:GetLevels(player)

		if not canUpgradeTree(levels[spec.key] or 0, wanted, spec.config.MaxLevel) then
			return false
		end

		local tier = spec.config.Capacity[wanted]

		-- Charged before anything is applied, and by the same call that tests the
		-- balance: a separate check and spend lets two purchases made in the same
		-- moment both pass and only one be paid for
		if tier.price > 0 and not BonesService:SpendBones(player, tier.price) then
			return false
		end

		levels[spec.key] = wanted
		self:SetValue(player, spec.key, tier.amount)

		-- The new value, which the client shows
		return tier.amount
	end)
end
