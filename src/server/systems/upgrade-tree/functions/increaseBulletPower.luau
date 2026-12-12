--!nonstrict

-- BulletPower upgrades from the tree. The rule is shared -- see increasePerk -- so this
-- is only which prices to read and which request applies them.

local Net = shared("Net")
local increasePerk = shared("increasePerk")
local BulletPowerConfig = shared("BulletPowerConfig")

local ns = Net.Server("PerksIncrease")
local request = ns:Rpc("IncreaseBulletPower")

return function(self)
	increasePerk(self, {
		config = BulletPowerConfig,
		request = request,
		key = "BulletPower",
	})
end
