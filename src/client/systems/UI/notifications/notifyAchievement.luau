--!nonstrict

--[=[
	An achievement: something unlocked for the first time -- a defence, a
	drill, the grinder. Gold on a gold-rimmed plate with a sparkle, so it
	stands out from the confirmations (notifyInfo) -- and its own fanfare
	(Achievement).
]=]

local NotificationController = shared("NotificationController")
local SoundController = shared("SoundController")

return function(message: string)
	NotificationController:notify(message, nil, "achievement")
	SoundController:Play("Achievement", nil, { gap = 0.5 })
end
