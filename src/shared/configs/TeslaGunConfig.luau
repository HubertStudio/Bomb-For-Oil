--!nonstrict

--[=[
	The premium Tesla gun's Game Pass, as the lobby sells it (Lobby branch,
	its TeslaGunConfig: the same pass, words, image and colour), sold here too
	on the HUD shop's featured banner (PassShopConfig, PassShopController).

	  GamePassId  the Game Pass that sells it. Owning it sets the player's saved
	              TeslaGun, which this place hands the gun out by
	              (TeslaGunService)
	  Description the line under its name on the shop's featured banner
	  Icon        the image on that banner: the pass's own image on Roblox
	              (its IconImageAssetId)
	  Color       the banner's colour: its badge's storm blue
]=]

return {
	GamePassId = 2056895594,
	Description = "Chain lightning that leaps from enemy to enemy, and never runs out of ammo.",
	Icon = "rbxassetid://104413639869074",
	Color = Color3.fromRGB(22, 63, 138),
}
