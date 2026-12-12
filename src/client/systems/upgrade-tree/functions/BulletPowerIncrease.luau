--!nonstrict

-- BulletPower upgrades from the tree. The flow is shared -- see purchasePerk -- so this
-- is only which prices to read and which RPC applies them.

local Net = shared("Net")
local purchasePerk = shared("purchasePerk")
local BulletPowerConfig = shared("BulletPowerConfig")

local ns = Net.Client("PerksIncrease")

local spec = {
	config = BulletPowerConfig,
	request = ns:Rpc("IncreaseBulletPower"),
	label = "BulletPower",
}

return function(id, element)
	purchasePerk(spec, id, element)
end
