--!nonstrict

-- Jump upgrades from the tree. The flow is shared -- see purchasePerk -- so this
-- is only which prices to read and which RPC applies them.

local Net = shared("Net")
local purchasePerk = shared("purchasePerk")
local JumpConfig = shared("JumpConfig")

local ns = Net.Client("PerksIncrease")

local spec = {
	config = JumpConfig,
	request = ns:Rpc("IncreaseJump"),
	label = "Jump",
}

return function(id, element)
	purchasePerk(spec, id, element)
end
