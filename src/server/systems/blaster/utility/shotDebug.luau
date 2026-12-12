local Players = game:GetService("Players")

local Constants = shared("Constants")

-- A shot the server refuses is otherwise silent: the shooter's hitmarker still
-- shows and no damage lands. This says why, in the server log.
--
-- Throttled per player and per reason, so a machine gun with a broken check
-- prints one line every few seconds -- with how many it held back -- rather
-- than one per bullet. Switched off with Constants.DEBUG_SHOTS.
local INTERVAL = 2

local lastPrinted: { [Player]: { [string]: number } } = {}
local suppressed: { [Player]: { [string]: number } } = {}

Players.PlayerRemoving:Connect(function(player)
	lastPrinted[player] = nil
	suppressed[player] = nil
end)

--[=[
	Logs why `player`'s shot, or one hit in it, did no damage. `reason` is a
	format string and the throttle key, so keep the varying numbers in `...`.
]=]
local function shotDebug(player: Player, reason: string, ...: any)
	if not Constants.DEBUG_SHOTS then
		return
	end

	local now = os.clock()
	local printed = lastPrinted[player] or {}
	local held = suppressed[player] or {}
	lastPrinted[player] = printed
	suppressed[player] = held

	if now - (printed[reason] or -math.huge) < INTERVAL then
		held[reason] = (held[reason] or 0) + 1
		return
	end

	local extra = held[reason]
	printed[reason] = now
	held[reason] = nil

	local ok, message = pcall(string.format, reason, ...)
	if not ok then
		message = reason
	end

	warn(("[Blaster] %s: %s%s"):format(
		player.Name,
		message,
		if extra then (" (+%d more like this)"):format(extra) else ""
	))
end

return shotDebug
