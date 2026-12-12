--!nonstrict

-- Speed upgrades from the tree. The flow is shared -- see purchasePerk -- so this
-- is only which prices to read and which RPC applies them.

local Net = shared("Net")
local purchasePerk = shared("purchasePerk")
local SpeedConfig = shared("SpeedConfig")

local ns = Net.Client("PerksIncrease")

local spec = {
	config = SpeedConfig,
	request = ns:Rpc("IncreaseSpeed"),
	label = "Speed",
}

return function(id, element)
	purchasePerk(spec, id, element)
end
