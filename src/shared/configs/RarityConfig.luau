--!nonstrict
--[=[
	RarityConfig: the one list of item rarities and their colours, for every shop.

	Classes (configs.Classes / ClassesController), bombs (a Rarity attribute on each bomb Tool, read by
	catalog.Bombs) and gun skins (a Rarity field per skin in configs.Skins) name their rarity with one of the
	words in ORDER. The shop rows show it as their small top label in its colour (GearPanel, Screens.Classes),
	and the lists are sorted by it, commonest first (gearShop.order).

	The colours are the weapons' tier colours (grey, green, blue, purple, gold), as the classes shop used,
	plus red for Mythic.
]=]

local rgb = Color3.fromRGB

-- Commonest first: the order the shops list them in
local ORDER = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic" }

local COLORS = {
	Common = rgb(206, 194, 178),
	Uncommon = rgb(126, 226, 106),
	Rare = rgb(110, 180, 255),
	Epic = rgb(200, 146, 255),
	Legendary = rgb(255, 200, 80),
	Mythic = rgb(255, 92, 92),
}

local RarityConfig = {
	Order = ORDER,
	Colors = COLORS,
}

-- Where a rarity sits in ORDER (1 = Common); an unknown or missing rarity comes after them all
function RarityConfig.rank(rarity: string?): number
	local index = rarity and table.find(ORDER, rarity)
	return index or #ORDER + 1
end

-- A rarity's colour, or nil when it isn't one of ORDER
function RarityConfig.color(rarity: string?): Color3?
	return rarity and COLORS[rarity] or nil
end

return RarityConfig
