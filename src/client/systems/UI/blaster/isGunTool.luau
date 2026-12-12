--!nonstrict

--[=[
	Whether a tool is a gun -- a blaster or the Tesla gun -- with screens of its
	own (its ammo box, its crosshair, a touch screen's Shoot and Aim), which
	only its own code may put up or take down: put the gun away to take them
	down (uiCurtain, RespawnController).

	  isGunTool(tool) -> boolean

	By its magazine (every blaster's tool has one, the Tesla gun's 0 or none),
	its Tesla mark, or a gun controller made for it.
]=]

local BlasterController = shared("BlasterController")
local Constants = shared("Constants")
local TeslaGunController = shared("TeslaGunController")

local function isGunTool(tool: Instance?): boolean
	if not (tool and tool:IsA("Tool")) then
		return false
	end
	if
		tool:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE) ~= nil
		or tool:GetAttribute("IsTeslaGun")
		or tool.Name == "TeslaGun"
	then
		return true
	end
	for _, list in { BlasterController.all(), TeslaGunController.all() } do
		for _, controller in list do
			if controller.blaster == tool then
				return true
			end
		end
	end
	return false
end

return isGunTool
