--!nonstrict

-- BarrelReload upgrades from the tree. The flow is shared -- see purchasePerk -- so this
-- is only which prices to read and which RPC applies them.

local Net = shared("Net")
local purchasePerk = shared("purchasePerk")
local BarrelReloadConfig = shared("BarrelReloadConfig")

local ns = Net.Client("BarrelsIncrease")

local spec = {
	config = BarrelReloadConfig,
	request = ns:Rpc("IncreaseBarrelReload"),
	label = "BarrelReload",
}

return function(id, element)
	purchasePerk(spec, id, element)
end
