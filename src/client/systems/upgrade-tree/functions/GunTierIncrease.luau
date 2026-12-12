--!nonstrict

-- GunTier upgrades from the tree. The flow is shared -- see purchasePerk -- so this
-- is only which prices to read and which RPC applies them.

local Players = game:GetService("Players")

local Net = shared("Net")
local Store = shared("Store")
local purchasePerk = shared("purchasePerk")
local GunTierConfig = shared("GunTierConfig")
local GunTierPassConfig = shared("GunTierPassConfig")

local ns = Net.Client("PerksIncrease")

local spec = {
	config = GunTierConfig,
	request = ns:Rpc("IncreaseGunTier"),
	label = "GunTier",
}

return function(id, element)
	-- Gun Tier V wants the Tier V Pass (GunTierPassConfig): pressed without
	-- it, the pass is offered; bought, the padlock goes and the tier is
	-- bought with bones from then on
	if GunTierPassConfig.Perks[id] and Players.LocalPlayer:GetAttribute(GunTierPassConfig.Attribute) ~= true then
		Store:promptGamepass(GunTierPassConfig.PassId)
		return
	end
	purchasePerk(spec, id, element)
end
