--!nonstrict

--[=[
	Lets every client draw Tesla gun strikes, not only those holding one.

	The strike listener lives in TeslaGunController, which otherwise is only
	loaded by a Tesla gun's own tool script -- so a player who does not own the
	gun never loaded it and never saw anyone else's lightning. Requiring it
	here, on every client, is what registers that listener.
]=]

local TeslaGunEffectsController = {}

function TeslaGunEffectsController:onInit() end

function TeslaGunEffectsController:onStart()
	shared("TeslaGunController")
end

return TeslaGunEffectsController
