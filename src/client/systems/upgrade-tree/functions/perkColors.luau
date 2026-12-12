--!nonstrict

--[=[
	A colour per perk category, so the arms of the tree can be told apart.

	Fixed, not random. A colour that changed between sessions -- or that shifted
	when a new family was added -- would stop being a way to recognise an arm,
	which is the whole point of colouring them.

	Green is reserved: a bought perk's chip turns green (treeSkin), so no
	category may be green or a whole arm reads as already bought. The colours are
	the lobby's warm, slightly dusty ones rather than neon, and neighbours on the
	tree are kept apart: Barrel, Bomb and Bullet sound alike, so they are amber,
	red and blue, and each arm's branches differ from the arm (Gun Tier pink,
	Bullet Power blue off it).

	Every tier of a family shares one colour: that is what makes an arm read as
	one thing. The ring in the middle (root) is red: it is the tree's close
	button (treeSkin), the bones it used to show in the bottom left now.
]=]

local COLORS = {
	BarrelSize = Color3.fromRGB(232, 168, 48), -- amber
	BarrelReload = Color3.fromRGB(200, 88, 184), -- magenta
	BombPower = Color3.fromRGB(216, 64, 58), -- red
	BombReload = Color3.fromRGB(232, 116, 44), -- orange
	Armour = Color3.fromRGB(184, 194, 204), -- steel
	TothemBoost = Color3.fromRGB(216, 192, 64), -- yellow
	ClassBoost = Color3.fromRGB(154, 98, 216), -- violet
	GunTier = Color3.fromRGB(224, 96, 156), -- pink
	BulletPower = Color3.fromRGB(74, 134, 224), -- blue
	Speed = Color3.fromRGB(52, 184, 168), -- teal
	Health = Color3.fromRGB(224, 72, 100), -- rose
	Jump = Color3.fromRGB(106, 106, 224), -- indigo
	Close = Color3.fromRGB(255, 16, 16), -- red: the way out
	-- A hot, pure red: the middle is the way out now (treeSkin), and has to
	-- stand apart from Health's rose and Bomb Tier's red (the user, 11-21:
	-- "just make the color more strident")
	root = Color3.fromRGB(255, 16, 16),
}

-- For a category with no entry: grey, which is obviously "unassigned" rather
-- than quietly borrowing another family's colour
local UNASSIGNED = Color3.fromRGB(170, 170, 170)

local PerkColors = {}

--[=[
	The category a perk id belongs to: the id without its tier number.
]=]
function PerkColors.categoryOf(perkId: string): string
	return string.match(perkId, "^(%a+)%d+$") or perkId
end

--[=[
	The colour for a perk id, or grey if its family has none.
]=]
function PerkColors.forPerk(perkId: string): Color3
	return COLORS[PerkColors.categoryOf(perkId)] or UNASSIGNED
end

function PerkColors.forCategory(category: string): Color3
	return COLORS[category] or UNASSIGNED
end

return PerkColors
