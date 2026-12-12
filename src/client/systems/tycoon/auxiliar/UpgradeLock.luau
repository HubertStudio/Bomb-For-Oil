--!nonstrict

--[=[
	Which tycoon buttons cannot be pressed right now, because what they upgrade
	is still in the middle of levelling up.

	Each level-up animation holds its button's lock for as long as it runs --
	from the old model starting to shrink until the new one is standing -- and
	TycoonController greys the button out while any hold on it is open. Holds
	are counted, so the press waiting on its reply and the animation that reply
	sets off can overlap without one releasing the other's.

	The last hold letting go does not unlock the button straight away: it stays
	locked UNLOCK_DELAY longer, so there is a beat after the new model appears
	before it can be upgraded again. A new hold taken during that beat keeps it
	locked.

	A hold that is never released -- an animation interrupted before it could
	finish -- lets go by itself after MAX_HOLD, so a button can never be stuck
	grey for the rest of the game.

	Keyed by the button's name in DictionaryTycoon: "UpgradeCanon", ...
]=]

local Signal = shared("Signal")

local MAX_HOLD = 5

-- Seconds a button stays locked after its last hold lets go
local UNLOCK_DELAY = 0.1

local holds: { [string]: number } = {}

-- Bumped by every hold and every pending unlock, so only the latest unlock
-- delay for a button may unlock it -- an older one running out after a newer
-- hold came and went would otherwise cut that hold's delay short
local generation: { [string]: number } = {}

local UpgradeLock = {
	-- (buttonName, locked) whenever a button becomes locked or unlocked
	Changed = Signal.new(),
}

-- A count of zero is a button inside its UNLOCK_DELAY: still locked
function UpgradeLock.isLocked(buttonName: string): boolean
	return holds[buttonName] ~= nil
end

--[=[
	Locks `buttonName` until the returned function is called. Calling that more
	than once does nothing past the first.
]=]
function UpgradeLock.hold(buttonName: string): () -> ()
	local wasLocked = UpgradeLock.isLocked(buttonName)
	holds[buttonName] = (holds[buttonName] or 0) + 1
	generation[buttonName] = (generation[buttonName] or 0) + 1

	if not wasLocked then
		UpgradeLock.Changed:Fire(buttonName, true)
	end

	local released = false
	local function release()
		if released then
			return
		end
		released = true

		holds[buttonName] -= 1
		if holds[buttonName] > 0 then
			return
		end

		-- Held at zero rather than cleared, so isLocked stays true through the
		-- delay; only unlocked if nothing took a new hold in the meantime
		generation[buttonName] = (generation[buttonName] or 0) + 1
		local pending = generation[buttonName]

		task.delay(UNLOCK_DELAY, function()
			if holds[buttonName] == 0 and generation[buttonName] == pending then
				holds[buttonName] = nil
				UpgradeLock.Changed:Fire(buttonName, false)
			end
		end)
	end

	task.delay(MAX_HOLD, release)
	return release
end

return UpgradeLock
