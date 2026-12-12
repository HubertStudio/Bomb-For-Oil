--!nonstrict

--[=[
	Who owns the No Barrel Fill pass (NoBarrelFillPassConfig), published on the
	Player as NoBarrelFillPassConfig.Attribute -- true once owned
	(publishGamePass). BarrelService reads it back to hand an owner their
	barrel without the fill, and every client to show no fill for them. Only
	the server writes it, so a client setting it on its own copy still waits.
]=]

local NoBarrelFillPassConfig = shared("NoBarrelFillPassConfig")
local publishGamePass = shared("publishGamePass")

local NoBarrelFillPassService = {}

-- Whether `player` owns the No Barrel Fill pass, as far as this server knows
function NoBarrelFillPassService:Owns(player: Player): boolean
	return player:GetAttribute(NoBarrelFillPassConfig.Attribute) == true
end

function NoBarrelFillPassService:onStart()
	publishGamePass(NoBarrelFillPassConfig.PassId, NoBarrelFillPassConfig.Attribute, "NoBarrelFillPass")
end

return NoBarrelFillPassService
