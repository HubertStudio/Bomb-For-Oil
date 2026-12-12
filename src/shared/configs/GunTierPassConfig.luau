--!strict

--[=[
	The Tier V Pass: the game pass that has to be owned before the upgrade
	tree sells Gun Tier V (the user, 11-21: "tier 5 guns should be locked
	unless you have tier five gamepass").

	Without it the perk shows a gold padlock where its price goes and its card
	says what it needs (treeSkin, perkInfoCard), a press on it offers the pass
	(GunTierIncrease), and the server refuses it all the same (increaseGunTier).
	With it, it is bought with bones like any other tier.

	The server looks the pass up as the player joins, and again the moment they
	buy it, and publishes it on the Player as Attribute (GunTierPassService).
]=]

return {
	PassId = 2094011030,

	-- What the tree calls it
	Name = "Tier V Pass",

	-- The perks it unlocks, by the tree's perk id
	Perks = {
		GunTier5 = true,
	},

	-- On the Player, true once the pass is owned
	Attribute = "GunTier5Pass",
}
