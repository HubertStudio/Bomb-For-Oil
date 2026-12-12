--!nonstrict

--[=[
	Tells the player that something they did went through -- a barrel sold, an
	upgrade bought -- in the same place as the errors and alerts
	(NotificationController), cream with a tick, and without a sound.

	  notifyError  red, with the error sound: what you tried is not allowed
	  notifyAlert  lamp yellow: something worth knowing that nobody asked about
	  notifyInfo   cream: what you did, done
]=]

local NotificationController = shared("NotificationController")

return function(message: string)
	NotificationController:notify(message, nil, "info")
end
