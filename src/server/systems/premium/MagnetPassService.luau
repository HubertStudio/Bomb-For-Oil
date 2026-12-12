--!nonstrict

--[=[
	Who owns the Magnet pass (MagnetPassConfig), published on the Player as
	MagnetPassConfig.Attribute -- true once owned (publishGamePass). Every
	client reads it, to pull that player's bones in from further off and draw
	the magnet over their head, and RewardsService reads it back to let them
	claim a bone from that far. Only the server writes it, so a client setting
	it on its own copy is paid for nothing.
]=]

local MagnetPassConfig = shared("MagnetPassConfig")
local publishGamePass = shared("publishGamePass")

local MagnetPassService = {}

-- Whether `player` owns the Magnet pass, as far as this server knows
function MagnetPassService:Owns(player: Player): boolean
	return player:GetAttribute(MagnetPassConfig.Attribute) == true
end

function MagnetPassService:onStart()
	publishGamePass(MagnetPassConfig.PassId, MagnetPassConfig.Attribute, "MagnetPass")
end

return MagnetPassService
