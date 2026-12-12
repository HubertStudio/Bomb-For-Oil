--!nonstrict

-- Barrel Size from the upgrade tree, per player like every perk there: each
-- player's barrels take their own amount from the tank (BarrelService). The
-- level has to be the next one, and the bones are charged before anything is
-- applied.

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsBarrels = Net.Server("BarrelsIncrease")
local increaseBarrels = nsBarrels:Rpc("IncreaseBarrels")

local canUpgradeTree = shared("canUpgradeTree")
local BonesService = shared("BonesService")

local BarrelConfig = shared("BarrelConfig")

return function(self)
	increaseBarrels:OnRequest(function(user, id)
		-- The Player instance behind the request: Net hands the callback a
		-- wrapped user, and BonesService is keyed by the raw instance
		local player = toPlayer(user)
		if not player then
			return false
		end

		local wanted = BarrelConfig.Dictionary[id]
		if not wanted then
			warn(("[Barrel] no level for perk %q -- BarrelConfig.Dictionary has no entry"):format(tostring(id)))
			return false
		end

		if not canUpgradeTree(self._barrelLevel[player] or 0, wanted, BarrelConfig.MaxLevel) then
			return false
		end

		local tier = BarrelConfig.Capacity[wanted]

		-- Charged here, before anything is applied, and by the same call that
		-- tests the balance. Asking "can they afford it" and spending as two
		-- steps lets two purchases made in the same moment both pass the test
		-- and only one of them be paid for.
		if tier.price > 0 and not BonesService:SpendBones(player, tier.price) then
			return false
		end

		self._barrelLevel[player] = wanted
		self._barrelAmount[player] = tier.amount
		self:_publish(player)

		return true
	end)
end
