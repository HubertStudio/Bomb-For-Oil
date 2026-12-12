--!nonstrict

-- TothemBoost upgrades from the tree. The flow is shared -- see purchasePerk -- so this
-- is only which prices to read and which RPC applies them.

local Net = shared("Net")
local purchasePerk = shared("purchasePerk")
local TothemBoostConfig = shared("TothemBoostConfig")

local ns = Net.Client("PerksIncrease")

local spec = {
	config = TothemBoostConfig,
	request = ns:Rpc("IncreaseTothemBoost"),
	label = "TothemBoost",
}

return function(id, element)
	purchasePerk(spec, id, element)
end
