--!nonstrict

--[=[
	Who owns the Tier V Pass (GunTierPassConfig), which the guns of its tier
	want, published on the Player as GunTierPassConfig.Attribute -- true once
	owned (publishGamePass) -- for the guns shop to drop its padlock, and read
	back here by the server's own check (GunsService). Only the server writes
	it, so a client setting it on its own copy unlocks nothing.
]=]

local GunTierPassConfig = shared("GunTierPassConfig")
local publishGamePass = shared("publishGamePass")

local GunTierPassService = {}

-- Whether `player` owns the Tier V Pass, as far as this server knows
function GunTierPassService:Owns(player: Player?): boolean
	return player ~= nil and player:GetAttribute(GunTierPassConfig.Attribute) == true
end

-- Whether `player` may have the guns of `tier` (a key in Guns): every tier but the pass's, and that one with it
function GunTierPassService:Allows(player: Player?, tier: string): boolean
	return tier ~= GunTierPassConfig.Tier or self:Owns(player)
end

function GunTierPassService:onInit() end

function GunTierPassService:onStart()
	-- Previewing the padlock in Studio: no one is told they own it
	if GunTierPassConfig.PreviewLocked and game:GetService("RunService"):IsStudio() then
		warn("[GunTierPass] PreviewLocked: Tier 5 shows locked for everyone in this Studio session")
		return
	end
	-- Bought in the lobby too: the guns shop's padlock offers it
	publishGamePass(GunTierPassConfig.PassId, GunTierPassConfig.Attribute, "GunTierPass")
end

return GunTierPassService
