--!nonstrict
-- The gun skins, bought one gun at a time. A skin with a Price is sold for that many Tickets (BuySkin, ShopService,
-- like the guns' Price); one with a ProductId instead is sold for Robux (a Developer Product: its price is whatever
-- the Creator Dashboard says). Each has a Rarity (Common, Uncommon, Rare, Epic, Legendary or Mythic:
-- configs.RarityConfig), shown over the skin's name in its colour; the skins page lists them Common to Mythic, then
-- by price (GunsController).
return {
	["skin1"] = {
		Title = "Military",
		Rarity = "Common",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Price = 250,
	},

	["skin2"] = {
		Title = "Outlaw",
		Rarity = "Rare",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Price = 500,
	},

	["skin3"] = {
		Title = "Neon",
		Rarity = "Rare",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Price = 600,
	},

	["skin4"] = {
		Title = "Arctic",
		Rarity = "Epic",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Price = 900,
	},

	["skin5"] = {
		Title = "Inferno",
		Rarity = "Epic",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Price = 1100,
	},

	["skin6"] = {
		Title = "Gold",
		Rarity = "Legendary",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		ProductId = 3712773135,
	},

	["skin7"] = {
		Title = "Cosmic",
		Rarity = "Mythic",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		ProductId = 3712773175,
	},
}
