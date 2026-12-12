--!nonstrict
--[=[
	A UI button hovered (select) and left (deselect): the whooshes of looking
	at the calculator or the petrol tank (PromptHighlightController's
	Proximity), at VOLUME of their own, as those are. For the HUD's and the
	menus' buttons (UIButtonBinder) and the upgrade tree's
	(UpgradeTreeController).

	A deselect comes only once the last select has finished and
	DESELECT_AFTER_SELECT more has gone by; left sooner, a button is left in
	silence. So going from one button straight onto the next is only the
	select -- a deselect waits for the next frame, where the next one's hover
	comes. Neither plays again within GAP, so a sweep across a row is one
	whoosh. Nor is a button heard left that has gone from the screen under the
	mouse -- its menu closed, which is no leaving it.
]=]

local InstantSound = shared("InstantSound")

local SELECT_SOUND = "ProximitySelect"
local DESELECT_SOUND = "ProximityDeselect"
local VOLUME = 0.75
local GAP = 0.06
local DESELECT_AFTER_SELECT = 0.25

-- When the last select heard finishes
local selectEndsAt = -math.huge

local UIHoverSounds = {}

-- Makes and fetches both ahead (client), so even the first hover is at once
function UIHoverSounds.preload()
	InstantSound.preload({ SELECT_SOUND, DESELECT_SOUND })
end

function UIHoverSounds.select()
	if InstantSound.play(SELECT_SOUND, { volume = VOLUME, gap = GAP }) then
		selectEndsAt = os.clock() + InstantSound.length(SELECT_SOUND)
	end
end

-- Whether `button` is still on the screen: it and every frame round it
-- visible, its ScreenGui on
local function shown(button: Instance): boolean
	local node = button
	while node and not node:IsA("PlayerGui") do
		if node:IsA("GuiObject") and not node.Visible then
			return false
		end
		if node:IsA("LayerCollector") and not node.Enabled then
			return false
		end
		node = node.Parent
	end
	return node ~= nil
end

function UIHoverSounds.deselect(button: Instance)
	task.delay(0, function()
		if os.clock() >= selectEndsAt + DESELECT_AFTER_SELECT and shown(button) then
			InstantSound.play(DESELECT_SOUND, { volume = VOLUME, gap = GAP })
		end
	end)
end

return UIHoverSounds
