-- The game's own icons, uploaded for it rather than built with the screens' art (Assets.luau, which
-- tools/upload-assets.luau writes): every name starts with ic_, so none clashes with that art, and Art.swap looks
-- names up in both. The gameplay places keep the same list (their src/shared/ui/UiIcons.luau).
--
-- Id is the image; Size its pixel size.

return {
	-- A bone, wherever bones are counted (the user's upload, 11-23): here, the totems' Bones buff
	ic_bones = { Id = "rbxassetid://104339801947232", Size = Vector2.new(512, 512) },
	-- A shield (the user's upload, 11-23): here, the totems' Defences buff; in the gameplay places, armour's badge
	ic_shield = { Id = "rbxassetid://119136973298518", Size = Vector2.new(512, 512) },
	-- A heart, health's (the user's upload, 11-23): the HUD's hotbar heart, where a place has one
	ic_heart = { Id = "rbxassetid://114200911906650", Size = Vector2.new(512, 512) },
	-- An oil barrel (the user's upload, 11-23): in the gameplay places, the upgrade tree's Barrel Size perk
	ic_barrel = { Id = "rbxassetid://120031341670986", Size = Vector2.new(512, 512) },
	-- A totem (the user's upload, 11-23): the Totems screen's stand-in rows; in the gameplay places, the upgrade
	-- tree's Totem Boost perk
	ic_totem = { Id = "rbxassetid://137402243247645", Size = Vector2.new(512, 512) },
}
