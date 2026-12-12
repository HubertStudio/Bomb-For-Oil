--!nonstrict

--[=[
	Who owns the Tier V Pass (GunTierPassConfig), which the tree's Gun Tier V
	wants, published on the Player as GunTierPassConfig.Attribute -- true once
	owned (publishGamePass) -- for the tree to drop its padlock, and read back
	here by the server's own check (increaseGunTier). Only the server writes
	it, so a client setting it on its own copy unlocks nothing.
]=]

local GunTierPassConfig = shared("GunTierPassConfig")
local publishGamePass = shared("publishGamePass")

local GunTierPassService = {}

-- Whether `player` owns the Tier V Pass, as far as this server knows
function GunTierPassService:Owns(player: Player): boolean
	return player:GetAttribute(GunTierPassConfig.Attribute) == true
end

function GunTierPassService:onStart()
	-- Bought in this game too: the tree's padlock offers it
	publishGamePass(GunTierPassConfig.PassId, GunTierPassConfig.Attribute, "GunTierPass")
end

return GunTierPassService
