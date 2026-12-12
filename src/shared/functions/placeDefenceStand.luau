--!strict

--[=[
	A bought defence's stand stood on its spot: the six bought in their order
	(BarrackConfig.Unlocks -- fence, trap, machine gun, archer tower, cannon,
	mortar), each placed by its own controller, still -- no float, no turn.

	SCALE times the size it is built at, then RISE studs over the spot,
	facing the way the spot faces (alignModelToMarker). The user, 12-04: "for
	the unlocked defences rise them 1 studs upwards, but no animation, just
	place them 1 studs above"; then "increase the unlocked defences height
	pos by 2 studs and make them (the unlocked stand ones defences) 1.5x time
	bigger"; and 12-07: "lower 1 studs the unlocked defences in the stand".

	Scaled before it is placed: scaling moves its Attachment with it, and
	placing measures from where that ends up. Marked with the share it is
	shown at (DISPLAY_SCALE_ATTRIBUTE, times any share it already had: the
	archer tower stands at half), because the stand is also what a player
	picks a defence up from -- DefenceController puts the copy back to its
	real size before it is carried and placed.

	A level-up grows the next stand in to whatever size it is given
	(playUpgradeSwap), so it arrives this size too. A locked one's ghost
	(UnlockGhostController) is neither: it floats by its own amount, at the
	size it is built at. The tesla tower's stand, the barracks and the
	grinder stand on their spots as they did.

	Picked up from further off, too: PICKUP_REACH times the reach of every
	prompt (PromptConfig.MaxDistance), the look highlight's with it -- marked
	on the stand (PICKUP_REACH_ATTRIBUTE), and pickupDefence puts it on the
	stand's prompt as its ReachMultiplier (PromptSetup). The user, 12-04:
	"increase the distance for interacting with unlocked defences by 1.5x for
	proximity/highlight (only for the stand defences that are unlocked)". A
	copy picked up loses the stand's prompt and tag (DefenceController), so
	nothing it is built into reaches further.

	Returns false if either attachment is missing, as alignModelToMarker.
]=]

local alignModelToMarker = shared("alignModelToMarker")

local SCALE = 1.5
local RISE = 2
local PICKUP_REACH = 1.5
-- Read by DefenceController, set first by ArchersController's half-size tower
local DISPLAY_SCALE_ATTRIBUTE = "DisplayScale"
-- Read by pickupDefence
local PICKUP_REACH_ATTRIBUTE = "PickupReach"

return function(model: Model, marker: Instance): boolean
	model:ScaleTo(model:GetScale() * SCALE)
	local shown = model:GetAttribute(DISPLAY_SCALE_ATTRIBUTE)
	local before = if type(shown) == "number" and shown > 0 then shown else 1
	model:SetAttribute(DISPLAY_SCALE_ATTRIBUTE, before * SCALE)
	model:SetAttribute(PICKUP_REACH_ATTRIBUTE, PICKUP_REACH)
	return alignModelToMarker(model, marker, RISE)
end
