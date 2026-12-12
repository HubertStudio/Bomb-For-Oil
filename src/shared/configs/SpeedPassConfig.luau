--!strict

--[=[
	The 2x Speed pass (the user, 11-21: "2096379057 this is for 2x base speed
	gamepass").

	An owner's base walk speed -- the speed before any Speed upgrade,
	SpeedConfig.Init -- is doubled: 25 becomes 50. The tree's Speed upgrades
	still add what they add on top (+4, +9, +14: 54, 59, 64), and the athletic
	class multiplies the lot as it does without the pass.

	Applied on the server wherever a walk speed is set from the Speed perk
	(UpgradeTreeService, BarrelService), through SpeedPassService:BaseBonus.
	The server looks the pass up as the player joins, and again the moment
	they buy it, and publishes it on the Player as Attribute.
]=]

return {
	PassId = 2096379057,

	-- What it is called
	Name = "2x Speed",

	-- On the Player, true once the pass is owned
	Attribute = "SpeedPass",

	-- How many times the base walk speed an owner has
	BaseMultiplier = 2,
}
