--!nonstrict

-- Speed upgrades from the tree. The rule is shared -- see increasePerk -- so this
-- is only which prices to read and which request applies them.

local Net = shared("Net")
local increasePerk = shared("increasePerk")
local SpeedConfig = shared("SpeedConfig")

local ns = Net.Server("PerksIncrease")
local request = ns:Rpc("IncreaseSpeed")

return function(self)
	increasePerk(self, {
		config = SpeedConfig,
		request = request,
		key = "Speed",
	})
end
