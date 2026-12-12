--!nonstrict

--[=[
	Tells the player, on screen and with the error sound, that what they just
	tried is not allowed -- and why, in a few words: "Not enough tickets!"
	rather than a bare "No".

	Used wherever the client refuses an action itself (it can see the reason:
	the tickets, the room) or the server says no to one; the screens' own
	refusals (Toasts.error) come here too (NotificationController).

	The same message again within REPEAT_AFTER seconds is dropped, so a prompt
	pressed over and over, or a refusal that arrives twice, shows once.
]=]

local NotificationController = shared("NotificationController")

local REPEAT_AFTER = 1

-- [message] = os.clock() it was last shown
local lastShown = {}

return function(message: string)
	local now = os.clock()
	local last = lastShown[message]
	if last and now - last < REPEAT_AFTER then
		return
	end
	lastShown[message] = now

	NotificationController:playErrorSound()
	NotificationController:notify(message, nil, "error")
end
