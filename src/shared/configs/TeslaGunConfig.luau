--!nonstrict

--[=[
	The premium Tesla gun, as the lobby sells it (TeslaController, ShopService).

	  GamePassId  the Game Pass that sells it. Owning it sets the player's saved
	              TeslaGun, which the gameplay place hands the gun out by
	              (TeslaGunService). nil until the pass is made: until then the
	              panel's button only warns, and nothing is granted.
	  Video       an uploaded demo video's asset id, played in the panel's
	              VideoFrame instead of the live one. nil films the Tesla
	              video's stage into it live (TeslaVideoController).
	  Description the line under its name on the shop's featured banner
	              (ShopController, the Shop screen)
	  Icon        the image on that banner, as "rbxassetid://...": the
	              pass's own image on Roblox (its IconImageAssetId), the
	              badge in art/gamepasses/TeslaGun.png; nil reads it from
	              Roblox as the shop opens
	  Color       the banner's colour: its badge's storm blue
]=]

return {
	GamePassId = 2056895594,
	Video = nil,
	Description = "Chain lightning that leaps from enemy to enemy, and never runs out of ammo.",
	Icon = "rbxassetid://104413639869074",
	Color = Color3.fromRGB(22, 63, 138),
}
