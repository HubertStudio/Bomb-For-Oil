--!nonstrict

--[=[
	How far the base's big props -- the drill, its hose machine and the petrol
	tank -- are lifted out of the way while the cutscene plays, so its shots
	have the ground to themselves (the cutscene has props of its own there):
	LIFT straight up from the moment the player arrives (CutsceneController),
	and back to nothing as the cutscene ends or is skipped, under its black
	(CutsceneClient). Nothing the rest of the time.

	Each prop's controller builds its model lifted by `offset` -- one rebuilt
	while the cutscene plays stays out of the way too -- and moves the one
	standing by however much it changes (`changed`, with the change):
	DrillController, MiningController, PetrolController.

	The first zombies too (the client's NPCSystem): out a few seconds before
	the end, standing at the spawn already, each is built lifted by `offset`
	and comes down with the props, under the black -- there as it lifts.

	  propLift.offset            what to add to where a prop is built
	  propLift.set(offset)       lifted by this from now on
	  propLift.changed           (delta: Vector3)
]=]

local Signal = shared("Signal")

-- High enough to be out of every shot, and far enough off for no shadow of
-- theirs to reach the ground
local LIFT = Vector3.new(0, 2000, 0)

local propLift = {
	LIFT = LIFT,
	offset = Vector3.zero,
	changed = Signal.new(),
}

function propLift.set(offset: Vector3)
	if offset == propLift.offset then
		return
	end
	local delta = offset - propLift.offset
	propLift.offset = offset
	propLift.changed:Fire(delta)
end

return propLift
