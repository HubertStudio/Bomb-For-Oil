--!strict

--[=[
	The No Barrel Fill pass (the user, 11-21: "the player that owns this
	gamepass has no barrel filling, its just happens to have instantly a
	barrel above his head").

	An owner who takes a barrel at the tank is not held there while it fills
	and waits out no fill time: the barrel is over their head the moment the
	server answers (BarrelService). No one sees a fill for it -- no barrel held
	out, no pipe, no "FILLING BARREL" bar (PetrolController,
	BarrelReloadController). The tank still has to have petrol, and the
	barrel takes as much of it as anyone's would.

	With no fill left to make faster, Barrel Reload is out of an owner's
	upgrade tree: its perks, its row of the stats and its "you can buy"
	alerts (passHiddenPerks).

	The server looks the pass up as the player joins, and again the moment
	they buy it, and publishes it on the Player as Attribute
	(NoBarrelFillPassService).
]=]

return {
	PassId = 2093591010,

	-- What it is called
	Name = "No Barrel Fill",

	-- On the Player, true once the pass is owned
	Attribute = "NoBarrelFillPass",
}
