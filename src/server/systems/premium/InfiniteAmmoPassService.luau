--!nonstrict

--[=[
	Who owns the Infinite Ammo pass (InfiniteAmmoPassConfig), published on the
	Player as InfiniteAmmoPassConfig.Attribute -- true once owned
	(publishGamePass). Their own client reads it to stop counting and
	reloading (BlasterController), and BlasterService reads it back to take
	no ammo off their shots. Only the server writes it, so a client setting it
	on its own copy still runs dry on the server.
]=]

local InfiniteAmmoPassConfig = shared("InfiniteAmmoPassConfig")
local publishGamePass = shared("publishGamePass")

local InfiniteAmmoPassService = {}

-- Whether `player` owns the Infinite Ammo pass, as far as this server knows
function InfiniteAmmoPassService:Owns(player: Player): boolean
	return player:GetAttribute(InfiniteAmmoPassConfig.Attribute) == true
end

function InfiniteAmmoPassService:onStart()
	publishGamePass(InfiniteAmmoPassConfig.PassId, InfiniteAmmoPassConfig.Attribute, "InfiniteAmmoPass")
end

return InfiniteAmmoPassService
