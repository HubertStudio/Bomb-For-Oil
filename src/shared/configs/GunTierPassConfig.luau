--!strict

--[=[
	The Tier V Pass: the game pass Gun Tier 5 needs (the user, 11-22: "only
	players that own tier 5 gamepass can access it"). In the lobby, without
	it, the guns shop's Tier 5 slot shows a padlock and its guns are all under
	a lock with the pass's price, none of their buttons showing -- a press
	anywhere on it offers the pass (GunsController, GearPanel) -- and the
	server neither sells nor equips its guns, nor puts one in the hotbar
	(GunsService). In the gameplay place it unlocks the upgrade tree's Gun
	Tier V.

	The server looks the pass up as the player joins, and again the moment
	they buy it, and publishes it on the Player as Attribute
	(GunTierPassService).
]=]

return {
	PassId = 2094011030,

	-- What the shop calls it
	Name = "Tier V Pass",

	-- The guns' tier it unlocks, by its key in Guns
	Tier = "T5",

	-- On the Player, true once the pass is owned
	Attribute = "GunTier5Pass",

	-- In Studio only: Tier 5 locked for everyone, owners too -- to see the padlock from an account that owns the
	-- pass. Live servers ignore it.
	PreviewLocked = false,
}
