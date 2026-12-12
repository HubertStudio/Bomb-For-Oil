--!nonstrict

-- Armour upgrades from the tree. The rule is shared -- see increasePerk -- so this
-- is only which prices to read and which request applies them.

local Net = shared("Net")
local increasePerk = shared("increasePerk")
local ArmourConfig = shared("ArmourConfig")

local ns = Net.Server("PerksIncrease")
local request = ns:Rpc("IncreaseArmour")

return function(self)
	increasePerk(self, {
		config = ArmourConfig,
		request = request,
		key = "Armour",
	})
end
