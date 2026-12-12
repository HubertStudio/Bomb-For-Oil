--!nonstrict

--[=[
	The gameplay's own icons, drawn for this game rather than the lobby's art
	(UiAssets): every name starts with ic_, so none clashes with the lobby's
	art; UiBuild and UiArt look names up in both. (As the Tutorial branch
	has them.)

	Only the ones the code uses. Id is "" until that icon is uploaded: an
	image with nothing on it till then, the rest of the screen as it is.
]=]

return {
	-- A bone, wherever bones are counted: the HUD's wallet, the upgrade tree's
	-- prices and its bones (the user's upload, 11-23)
	ic_bones = { Id = "rbxassetid://104339801947232", Size = Vector2.new(512, 512) },
	-- A shield, armour's badge: on the HUD's armour bar and the upgrade tree's
	-- Armour perk (the user's upload, 11-23)
	ic_shield = { Id = "rbxassetid://119136973298518", Size = Vector2.new(512, 512) },
	-- A heart, health's: on the HUD's health bar and the upgrade tree's Health
	-- perk (the user's upload, 11-23)
	ic_heart = { Id = "rbxassetid://114200911906650", Size = Vector2.new(512, 512) },
	-- An oil barrel: the upgrade tree's Barrel Size perk (the user's upload,
	-- 11-23)
	ic_barrel = { Id = "rbxassetid://120031341670986", Size = Vector2.new(512, 512) },
	-- A totem: the upgrade tree's Totem Boost perk (the user's upload, 11-23)
	ic_totem = { Id = "rbxassetid://137402243247645", Size = Vector2.new(512, 512) },
}
