--!nonstrict

-- Health upgrades from the tree. The rule is shared -- see increasePerk -- so this
-- is only which prices to read and which request applies them.

local Net = shared("Net")
local increasePerk = shared("increasePerk")
local HealthConfig = shared("HealthConfig")

local ns = Net.Server("PerksIncrease")
local request = ns:Rpc("IncreaseHealth")

return function(self)
	increasePerk(self, {
		config = HealthConfig,
		request = request,
		key = "Health",
	})
end
