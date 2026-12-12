--!strict

--[=[
	The Magnet pass (the user, 11-21): "any bones in a range of 25 studs, will
	be attracted to him, also show above his head a magnet while bones are
	attracted to him".

	An owner picks up every bone within Range studs, not just the ones they
	walk over (RewardConfig.PickupRange): each is pulled in off the ground
	(RewardsController), with a magnet over their head while they come
	(MagnetOverhead) -- seen by everyone, not only the owner.

	The server looks the pass up as the player joins, and again the moment
	they buy it, and publishes it on the Player as Attribute
	(MagnetPassService). It lets an owner claim a bone from that far off
	(RewardsService).
]=]

return {
	PassId = 2093777146,

	-- What it is called
	Name = "Magnet",

	-- On the Player, true once the pass is owned
	Attribute = "MagnetPass",

	-- How far off, in studs, an owner's bones are pulled in from
	Range = 25,
}
