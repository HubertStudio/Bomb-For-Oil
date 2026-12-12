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
	-- Not shown (NotificationController:SetErrorsOnly): not heard either
	if not NotificationController:notify(message, nil, "achievement") then
		return
	end
	SoundController:Play("Achievement", nil, { gap = 0.5 })
end
