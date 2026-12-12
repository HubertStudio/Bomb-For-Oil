--!nonstrict

--[=[
	The game passes the HUD's shop sells (PassShopController), a card each, in
	this order: the lobby's shop's own (Lobby branch, ShopConfig.Gamepasses),
	with the same names, taglines, colours and icons.

	A pass's id is its own config's (Config: that module's name; its PassId,
	or GamePassId) -- the one its service goes by -- so it lives in one place.
	Its Description, Icon and Color are its config's too where it gives them
	and the entry does not.

	The Tesla Gun first, the lobby shop's featured pass: the banner across the
	top (Featured), its words, image and colour its TeslaGunConfig's (the
	user, 12-03: "tesla gun is missing from shop").
]=]

return {
	Passes = {
		{
			Card = "TeslaGun",
			Config = "TeslaGunConfig",
			Title = "Tesla Gun",
			Featured = true,
		},
		{
			Card = "DoubleDamage",
			Config = "DoubleDamagePassConfig",
			Title = "2x Bullet Damage",
			Tagline = "EVERY GUN HITS 2X",
			Color = Color3.fromRGB(212, 42, 24),
			Icon = "rbxassetid://128216189889099",
		},
		{
			Card = "InfiniteAmmo",
			Config = "InfiniteAmmoPassConfig",
			Title = "Infinite Ammo",
			Tagline = "NEVER RELOAD",
			Color = Color3.fromRGB(20, 165, 150),
			Icon = "rbxassetid://103025716783314",
		},
		{
			Card = "Speed",
			Config = "SpeedPassConfig",
			Title = "2x Speed",
			Tagline = "DOUBLE WALK SPEED",
			Color = Color3.fromRGB(63, 174, 34),
			Icon = "rbxassetid://125418054860927",
		},
		{
			Card = "Magnet",
			Config = "MagnetPassConfig",
			Title = "Magnet",
			Tagline = "PULLS IN BONES",
			Color = Color3.fromRGB(138, 48, 212),
			Icon = "rbxassetid://133338550660657",
		},
		{
			Card = "NoBarrelFill",
			Config = "NoBarrelFillPassConfig",
			Title = "No Barrel Fill",
			Tagline = "INSTANT BARRELS",
			Color = Color3.fromRGB(240, 122, 20),
			Icon = "rbxassetid://94702375144168",
		},
		{
			Card = "GunTier5",
			Config = "GunTierPassConfig",
			Title = "Tier V Pass",
			Tagline = "UNLOCKS TIER 5 GUNS",
			Color = Color3.fromRGB(47, 69, 208),
			Icon = "rbxassetid://110817490486406",
		},
	},
}
