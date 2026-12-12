--!nonstrict

-- Jump upgrades from the tree. The rule is shared -- see increasePerk -- so this
-- is only which prices to read and which request applies them.

local Net = shared("Net")
local increasePerk = shared("increasePerk")
local JumpConfig = shared("JumpConfig")

local ns = Net.Server("PerksIncrease")
local request = ns:Rpc("IncreaseJump")

return function(self)
	increasePerk(self, {
		config = JumpConfig,
		request = request,
		key = "Jump",
	})
end
