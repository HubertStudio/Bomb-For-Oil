--!strict

--[=[
	The Infinite Ammo pass (the user, 11-21): "a gamepass for infinite bullets
	for any gun (tesla gun already has it) so infinite ammo, exactly like the
	tesla gun".

	An owner's guns never run dry, the way the Tesla gun's never does. The ammo
	counter reads "inf" with no "/size" after it, and the gun never reloads: R
	does nothing and a touch screen has no Reload button (BlasterController,
	GuiController). The server takes no ammo off their shots
	(BlasterService).

	The server looks the pass up as the player joins, and again the moment
	they buy it, and publishes it on the Player as Attribute
	(InfiniteAmmoPassService).
]=]

return {
	PassId = 2092991077,

	-- What it is called
	Name = "Infinite Ammo",

	-- On the Player, true once the pass is owned
	Attribute = "InfiniteAmmoPass",
}
