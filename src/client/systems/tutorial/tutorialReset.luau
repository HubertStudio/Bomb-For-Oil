--!nonstrict

--[=[
	The Reset button in Roblox's menu, off while the tutorial holds it back
	(TutorialLockReset on the workspace, TutorialService): a reset is a death,
	and dying in the Tutorial place is the way out to the Lobby
	(GameplayService) -- the tutorial over for good, their save's TutorialDone
	set as they die. A player stuck, or lost, is just the one to press it.
	Back on once it is let go, as the last step ends.

	Left alone everywhere it is never held: nothing else sets it, and this
	does not set it back to what it already is.

	  tutorialReset.start()
]=]

local StarterGui = game:GetService("StarterGui")

-- On the workspace while Reset is held back (TutorialService's LOCKS)
local LOCK_ATTRIBUTE = "TutorialLockReset"

-- SetCore throws until the CoreScripts have registered what it sets, a moment
-- into the game: tried this many times, this far apart
local TRIES = 20
local RETRY_DELAY = 0.5

local tutorialReset = {}

-- Whether it has been turned off here, and which turning is the latest, so a
-- retry still going for an older one gives up
local off = false
local token = 0

local function setEnabled(enabled: boolean)
	token += 1
	local mine = token
	task.spawn(function()
		for _ = 1, TRIES do
			if token ~= mine then
				return
			end
			if pcall(StarterGui.SetCore, StarterGui, "ResetButtonCallback", enabled) then
				return
			end
			task.wait(RETRY_DELAY)
		end
		warn(("[Tutorial] could not turn Reset %s"):format(if enabled then "back on" else "off"))
	end)
end

function tutorialReset.start()
	local function refresh()
		local held = workspace:GetAttribute(LOCK_ATTRIBUTE) == true
		if held ~= off then
			off = held
			setEnabled(not held)
		end
	end
	workspace:GetAttributeChangedSignal(LOCK_ATTRIBUTE):Connect(refresh)
	refresh()
end

return tutorialReset
