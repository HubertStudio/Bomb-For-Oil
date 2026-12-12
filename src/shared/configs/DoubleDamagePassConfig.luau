--!strict

--[=[
	The 2x Bullet Damage pass (the user, 11-21: "2092247123 this is the
	gamepass for 2x bullet damage, implement that for all the guns").

	Every gun an owner fires does twice the damage it would without the pass.
	A gun's shot is its damage with every boost added on (Bullet Power, the
	class), and that whole shot is doubled: whatever they hit for, they hit for
	twice that. A crit and a headshot then multiply the doubled shot, as they
	do any other (BlasterService). The Tesla gun's strike is doubled too, all
	the way down its chain (TeslaGunService).

	The server looks the pass up as the player joins, and again the moment
	they buy it, and publishes it on the Player as Attribute
	(DoubleDamagePassService).
]=]

return {
	PassId = 2092247123,

	-- What it is called
	Name = "2x Bullet Damage",

	-- On the Player, true once the pass is owned
	Attribute = "DoubleDamagePass",

	-- How many times the damage an owner's guns do
	Multiplier = 2,
}
