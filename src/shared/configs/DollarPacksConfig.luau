--!strict

--[=[
	The dollars sold for Robux in the HUD's shop (the user, 12-03: "instead of
	tickets i want to buy dollars"): a developer product each, granted on the
	server -- its Amount added to the base's money, everyone's, as all of it is
	(ShopService, DollarsService) -- and drawn on the shop's cash cards
	(PassShopController, passShop), smallest first: Card names the screen's
	card (the lobby's ticket packs'), Amount the dollars it gives, Icon the
	picture on it -- the user's own art (12-04): two bundles of bills, a pile
	of them, an oil barrel stuffed with them, growing with the pack (12-03:
	"change the icons they are shiiit"; the lobby's cash_small and cash_large
	were muddy, and the large one looked the smaller). A pack with no Icon
	keeps the card's own picture.
]=]

export type Pack = {
	Card: string,
	ProductId: number,
	Amount: number,
	Icon: string?,
}

local Packs: { Pack } = {
	-- Amounts: the user, 12-03: "the dollar packs should be 10k, 100k and 1 mil"
	-- (were 50K and 250K). Pictures: the user's uploads, 12-04 ("use this for
	-- 10k ... for 100k ... for 1 mil"), from claudelucra\icons dollar_pack_*.png
	{ Card = "Cash500", ProductId = 3738992902, Amount = 10000, Icon = "rbxassetid://105801200237707" },
	{ Card = "Cash1500", ProductId = 3738992971, Amount = 100000, Icon = "rbxassetid://98632480469934" },
	{ Card = "Cash5000", ProductId = 3738993043, Amount = 1000000, Icon = "rbxassetid://85780385409994" },
}

return {
	Packs = Packs,
}
