--!nonstrict

--[=[
	Tells the player something worth knowing that is not an error -- an
	upgrade they can now afford, the tank filling up -- in the same place as
	the errors (NotificationController), lamp yellow with a star, and without
	the error sound.

	Every one is shown, the same message again included: they stack.

	A chime goes with it (ALERT_SOUND), once however many come together --
	heard as the message comes up, by InstantSound, fetched ahead
	(AlertsController). `sound` names another sound to play instead
	(SoundCatalog: WaveStart, say), or is false for none; `volume` is how
	much louder (or quieter) than the catalog plays it, 1 by default.
]=]

local InstantSound = shared("InstantSound")
local NotificationController = shared("NotificationController")
local SoundController = shared("SoundController")

local ALERT_SOUND = "UIAlert"

-- Seconds within which more alerts make no more sound
local SOUND_GAP = 1

return function(message: string, sound: (string | false)?, volume: number?)
	-- Not shown (NotificationController:SetErrorsOnly): not heard either
	if not NotificationController:notify(message, nil, "alert") then
		return
	end
	if sound == nil or sound == ALERT_SOUND then
		InstantSound.play(ALERT_SOUND, { gap = SOUND_GAP, volume = volume })
	elseif sound then
		SoundController:Play(sound, nil, { gap = SOUND_GAP, volume = volume })
	end
end
