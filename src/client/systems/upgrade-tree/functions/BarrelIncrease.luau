--!nonstrict

-- BarrelSize upgrades from the tree. The flow is shared -- see purchasePerk -- so this
-- is only which prices to read and which RPC applies them.

local Net = shared("Net")
local purchasePerk = shared("purchasePerk")
local BarrelConfig = shared("BarrelConfig")

local ns = Net.Client("BarrelsIncrease")

local spec = {
	config = BarrelConfig,
	request = ns:Rpc("IncreaseBarrels"),
	label = "BarrelSize",
}

return function(id, element)
	purchasePerk(spec, id, element)
end
