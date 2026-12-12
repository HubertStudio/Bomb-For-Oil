--!nonstrict

-- GunTier upgrades from the tree. The rule is shared -- see increasePerk -- so this
-- is only which prices to read and which request applies them. What a tier does --
-- the gun swapped for the next one -- is GunsService's, off the GunTier attribute.

local Net = shared("Net")
local increasePerk = shared("increasePerk")
local GunTierConfig = shared("GunTierConfig")
local GunTierPassConfig = shared("GunTierPassConfig")
local GunTierPassService = shared("GunTierPassService")

local ns = Net.Server("PerksIncrease")
local request = ns:Rpc("IncreaseGunTier")

return function(self)
	increasePerk(self, {
		config = GunTierConfig,
		request = request,
		key = "GunTier",
		-- Gun Tier V only with the Tier V Pass (GunTierPassConfig): the tree
		-- offers the pass instead, but a press that gets here anyway is refused
		allowed = function(player: Player, id: string): boolean
			return not GunTierPassConfig.Perks[id] or GunTierPassService:Owns(player)
		end,
	})
end
