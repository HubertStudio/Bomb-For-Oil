--!nonstrict

-- Armour upgrades from the tree. The flow is shared -- see purchasePerk -- so this
-- is only which prices to read and which RPC applies them.

local Net = shared("Net")
local purchasePerk = shared("purchasePerk")
local ArmourConfig = shared("ArmourConfig")

local ns = Net.Client("PerksIncrease")

local spec = {
	config = ArmourConfig,
	request = ns:Rpc("IncreaseArmour"),
	label = "Armour",
}

return function(id, element)
	purchasePerk(spec, id, element)
end
