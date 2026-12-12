--!nonstrict

--[=[
	Who owns the 2x Bullet Damage pass (DoubleDamagePassConfig), published on
	the Player as DoubleDamagePassConfig.Attribute -- true once owned
	(publishGamePass) -- and what it multiplies their guns' damage by
	(Multiplier): every blaster's shot (BlasterService) and the Tesla gun's
	strike (TeslaGunService). Only the server writes it, so a client setting
	it on its own copy hits no harder.
]=]

local DoubleDamagePassConfig = shared("DoubleDamagePassConfig")
local publishGamePass = shared("publishGamePass")

local DoubleDamagePassService = {}

-- Whether `player` owns the 2x Bullet Damage pass, as far as this server knows
function DoubleDamagePassService:Owns(player: Player): boolean
	return player:GetAttribute(DoubleDamagePassConfig.Attribute) == true
end

-- What `player`'s gun damage is multiplied by: the pass's for an owner, 1 for
-- anyone else
function DoubleDamagePassService:Multiplier(player: Player): number
	return if self:Owns(player) then DoubleDamagePassConfig.Multiplier else 1
end

function DoubleDamagePassService:onStart()
	publishGamePass(DoubleDamagePassConfig.PassId, DoubleDamagePassConfig.Attribute, "DoubleDamagePass")
end

return DoubleDamagePassService
