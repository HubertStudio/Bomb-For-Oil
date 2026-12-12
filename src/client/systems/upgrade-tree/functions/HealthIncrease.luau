--!nonstrict

-- Health upgrades from the tree. The flow is shared -- see purchasePerk -- so this
-- is only which prices to read and which RPC applies them.

local Net = shared("Net")
local purchasePerk = shared("purchasePerk")
local HealthConfig = shared("HealthConfig")

local ns = Net.Client("PerksIncrease")

local spec = {
	config = HealthConfig,
	request = ns:Rpc("IncreaseHealth"),
	label = "Health",
}

return function(id, element)
	purchasePerk(spec, id, element)
end
