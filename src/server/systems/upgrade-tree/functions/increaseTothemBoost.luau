--!nonstrict

-- TothemBoost upgrades from the tree. The rule is shared -- see increasePerk -- so this
-- is only which prices to read and which request applies them.

local Net = shared("Net")
local increasePerk = shared("increasePerk")
local TothemBoostConfig = shared("TothemBoostConfig")

local ns = Net.Server("PerksIncrease")
local request = ns:Rpc("IncreaseTothemBoost")

return function(self)
	increasePerk(self, {
		config = TothemBoostConfig,
		request = request,
		key = "TothemBoost",
	})
end
