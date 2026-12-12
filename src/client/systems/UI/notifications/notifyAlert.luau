--!nonstrict

--[=[
	Tells the player something worth knowing that is not an error -- an
	upgrade they can now afford, the tank filling up -- in the same place as
	the errors (NotificationController), lamp yellow with a star, and without
	the error sound.

	Every one is shown, the same message again included: they stack.

	A chime goes with it (UIAlert), once however many come together.
	`sound` is false for none. (Lobby) Any other sound named there plays the
	chime too: the lobby has no SoundCatalog to find another by.
]=]

local NotificationController = shared("NotificationController")

return function(message: string, sound: (string | false)?)
	NotificationController:notify(message, nil, "alert")
	if sound ~= false then
		NotificationController:playAlertSound()
	end
end
