--!nonstrict

-- Barrel Reload from the upgrade tree, per player like every perk there: how
-- long this player stands at the tank filling a barrel (BarrelService). The
-- level has to be the next one, and the bones are charged before anything is
-- applied.

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsBarrels = Net.Server("BarrelsIncrease")
local increaseBarrelReload = nsBarrels:Rpc("IncreaseBarrelReload")

local canUpgradeTree = shared("canUpgradeTree")
local BonesService = shared("BonesService")

local BarrelReloadConfig = shared("BarrelReloadConfig")

return function(self)
	increaseBarrelReload:OnRequest(function(user, id)
		-- The Player instance behind the request: Net hands the callback a
		-- wrapped user, and BonesService is keyed by the raw instance
		local player = toPlayer(user)
		if not player then
			return false
		end

		local wanted = BarrelReloadConfig.Dictionary[id]
		if not wanted then
			warn(("[BarrelReload] no level for perk %q -- BarrelReloadConfig.Dictionary has no entry")
				:format(tostring(id)))
			return false
		end

		if not canUpgradeTree(self._barrelReloadLevel[player] or 0, wanted, BarrelReloadConfig.MaxLevel) then
			return false
		end

		local tier = BarrelReloadConfig.Capacity[wanted]

		-- Charged before anything is applied, and by the same call that tests the
		-- balance -- a separate check and spend lets two purchases made in the
		-- same moment both pass and only one be paid for
		if tier.price > 0 and not BonesService:SpendBones(player, tier.price) then
			return false
		end

		self._barrelReloadLevel[player] = wanted
		self._barrelReloadTime[player] = tier.amount
		-- On the player, for the clients: the fill, the bar, the tree's stats
		self:_publish(player)

		return wanted
	end)
end
