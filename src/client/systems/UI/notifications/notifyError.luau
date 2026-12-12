--!nonstrict

--[=[
	Tells the player, on screen and with the error sound, that what they just
	tried is not allowed -- and why, in a few words: "Not enough money! You
	need $250." rather than a bare "No".

	Used wherever the client refuses an action itself (it can see the reason:
	the money, the hands, the tank) or the server says no to one.

	The same message again within REPEAT_AFTER seconds is dropped, so a prompt
	pressed over and over, or a refusal that arrives twice, shows once.
]=]

local NotificationController = shared("NotificationController")

local REPEAT_AFTER = 1

-- [message] = os.clock() it was last shown
local lastShown = {}

return function(message: string)
	-- Held back (NotificationController:Hold): not shown, so not counted as
	-- shown either
	if NotificationController:IsHeld() then
		return
	end

	local now = os.clock()
	local last = lastShown[message]
	if last and now - last < REPEAT_AFTER then
		return
	end
	lastShown[message] = now

	NotificationController:playErrorSound()
	NotificationController:notify(message, nil, "error")
end
