--!nonstrict

--[=[
	The skin the local player has on the gun `gunId`, or nil: the one their
	EquippedSkins puts on it, and only if they own it for this gun -- the same
	rule the server skins a gun by when it hands it out (GunsService), here
	for the shops to show each gun as the player has it. Only ever for
	showing: the gun in their hands is skinned by the server alone.
]=]

local Me = shared("Data")
local Skins = shared("Skins")

return function(gunId: string?): string?
	if type(gunId) ~= "string" then
		return nil
	end
	local equipped = Me:get("EquippedSkins")
	local owned = Me:get("OwnedSkins")
	if type(equipped) ~= "table" or type(owned) ~= "table" then
		return nil
	end
	for skinId in Skins do
		local forGuns = owned[skinId]
		if equipped[skinId] == gunId and type(forGuns) == "table" and table.find(forGuns, gunId) then
			return skinId
		end
	end
	return nil
end
