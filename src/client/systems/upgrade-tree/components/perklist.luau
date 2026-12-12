--!strict
local PerkTypes = require(script.Parent.PerkTypes)

--[=[
	Where each perk sits, relative to its parent.

	Six faces around every perk, so a position is its parent's position plus one
	step. Two rules keep the tree from folding onto itself, because a perk that
	repeats its parent's cell does not fail -- it just lands on top of whatever
	is already there and looks like one button:

	  * a line continues in its own direction, each perk parented to the one
	    before it -- not all of them to the first, which stacks them all on one
	    cell
	  * a new line branches off the first perk of its parent line, on a face no
	    neighbour already occupies

	The root's six children take the six faces; everything else grows outward
	from those.
]=]
local Direction = {
	down = Vector2.new(0, 2),
	up = Vector2.new(0, -2),
	downLeft = Vector2.new(-1, 1),
	downRight = Vector2.new(1, 1),
	upLeft = Vector2.new(-1, -1),
	upRight = Vector2.new(1, -1),
}

local Perks: PerkTypes.PerkTable = {
	root = {
		icon = "rbxassetid://",
		text = "Root",
	},


	Close = {
		backgroundIcon = "rbxassetid://132193925471429",
		parentPerkId = "root",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "Close",
		inheritVisibility = true,
	},


	BarrelSize1 = {
		parentPerkId = "root",
		direction = Direction.upLeft,
		icon = "rbxassetid://",
		text = "BarrelSize1",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = true,
	},

	BarrelSize2 = {
		parentPerkId = "BarrelSize1",
		direction = Direction.upLeft,
		icon = "rbxassetid://",
		text = "BarrelSize2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
	},

	BarrelSize3 = {
		parentPerkId = "BarrelSize2",
		direction = Direction.upLeft,
		icon = "rbxassetid://",
		text = "BarrelSize3",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
	},


	BarrelSize4 = {
		parentPerkId = "BarrelSize3",
		direction = Direction.upLeft,
		icon = "rbxassetid://",
		text = "BarrelSize4",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
	},


	BarrelSize5 = {
		parentPerkId = "BarrelSize4",
		direction = Direction.upLeft,
		icon = "rbxassetid://",
		text = "BarrelSize5",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
	},

	BarrelReload1 = {
		parentPerkId = "BarrelSize1",
		direction = Direction.up,
		icon = "rbxassetid://",
		text = "BarrelReload1",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
	},

	BarrelReload2 = {
		parentPerkId = "BarrelReload1",
		direction = Direction.up,
		icon = "rbxassetid://",
		text = "BarrelReload2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
	},

	BarrelReload3 = {
		parentPerkId = "BarrelReload2",
		direction = Direction.up,
		icon = "rbxassetid://",
		text = "BarrelReload3",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
	},

	BarrelReload4 = {
		parentPerkId = "BarrelReload3",
		direction = Direction.up,
		icon = "rbxassetid://",
		text = "BarrelReload4",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
	},

	BombPower1 = {
		parentPerkId = "root",
		direction = Direction.up,
		icon = "rbxassetid://",
		text = "BombPower1",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = true,
	},

	BombPower2 = {
		parentPerkId = "BombPower1",
		direction = Direction.up,
		icon = "rbxassetid://",
		text = "BombPower2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	BombPower3 = {
		parentPerkId = "BombPower2",
		direction = Direction.up,
		icon = "rbxassetid://",
		text = "BombPower3",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},


	BombPower4 = {
		parentPerkId = "BombPower3",
		direction = Direction.up,
		icon = "rbxassetid://",
		text = "BombPower4",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	BombPower5 = {
		parentPerkId = "BombPower4",
		direction = Direction.up,
		icon = "rbxassetid://",
		text = "BombPower5",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},


	BombReload1 = {
		parentPerkId = "BombPower1",
		direction = Direction.upRight,
		icon = "rbxassetid://",
		text = "BombReload1",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	BombReload2 = {
		parentPerkId = "BombReload1",
		direction = Direction.upRight,
		icon = "rbxassetid://",
		text = "BombReload2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	BombReload3 = {
		parentPerkId = "BombReload2",
		direction = Direction.upRight,
		icon = "rbxassetid://",
		text = "BombReload3",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},


	-- The gun's tier: T1 to start with, each of these swapping it for the next
	-- tier's (GunsService, GunTierConfig -- whose prices these must match). On
	-- the root's down-right face; Bullet Power branches off its first perk.
	GunTier2 = {
		parentPerkId = "root",
		direction = Direction.downRight,
		icon = "rbxassetid://",
		text = "GunTier2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = true,
	},

	GunTier3 = {
		parentPerkId = "GunTier2",
		direction = Direction.downRight,
		icon = "rbxassetid://",
		text = "GunTier3",
		cost = {
			amount = 400,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	GunTier4 = {
		parentPerkId = "GunTier3",
		direction = Direction.downRight,
		icon = "rbxassetid://",
		text = "GunTier4",
		cost = {
			amount = 900,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	GunTier5 = {
		parentPerkId = "GunTier4",
		direction = Direction.downRight,
		icon = "rbxassetid://",
		text = "GunTier5",
		cost = {
			amount = 1800,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	-- Off the first gun tier, going down. Following its visibility rather than
	-- waiting for it to be bought, so Bullet Power is there from the start as it
	-- was when it had the root's face itself.
	BulletPower1 = {
		parentPerkId = "GunTier2",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "BulletPower1",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = true,
	},

	BulletPower2 = {
		parentPerkId = "BulletPower1",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "BulletPower2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	BulletPower3 = {
		parentPerkId = "BulletPower2",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "BulletPower3",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	BulletPower4 = {
		parentPerkId = "BulletPower3",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "BulletPower4",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	BulletPower5 = {
		parentPerkId = "BulletPower4",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "BulletPower5",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},


	Armour1 = {
		parentPerkId = "root",
		direction = Direction.upRight,
		icon = "rbxassetid://",
		text = "Armour1",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = true,
	},

	Armour2 = {
		parentPerkId = "Armour1",
		direction = Direction.upRight,
		icon = "rbxassetid://",
		text = "Armour2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},


	Armour3 = {
		parentPerkId = "Armour2",
		direction = Direction.upRight,
		icon = "rbxassetid://",
		text = "Armour3",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},


	TothemBoost1 = {
		parentPerkId = "Armour1",
		direction = Direction.downRight,
		icon = "rbxassetid://",
		text = "TothemBoost1",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	TothemBoost2 = {
		parentPerkId = "TothemBoost1",
		direction = Direction.downRight,
		icon = "rbxassetid://",
		text = "TothemBoost2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	TothemBoost3 = {
		parentPerkId = "TothemBoost2",
		direction = Direction.downRight,
		icon = "rbxassetid://",
		text = "TothemBoost3",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	TothemBoost4 = {
		parentPerkId = "TothemBoost3",
		direction = Direction.downRight,
		icon = "rbxassetid://",
		text = "TothemBoost4",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	TothemBoost5 = {
		parentPerkId = "TothemBoost4",
		direction = Direction.downRight,
		icon = "rbxassetid://",
		text = "TothemBoost5",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	ClassBoost1 = {
		parentPerkId = "TothemBoost1",
		direction = Direction.upRight,
		icon = "rbxassetid://",
		text = "ClassBoost1",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	ClassBoost2 = {
		parentPerkId = "ClassBoost1",
		direction = Direction.upRight,
		icon = "rbxassetid://",
		text = "ClassBoost2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	ClassBoost3 = {
		parentPerkId = "ClassBoost2",
		direction = Direction.upRight,
		icon = "rbxassetid://",
		text = "ClassBoost3",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	ClassBoost4 = {
		parentPerkId = "ClassBoost3",
		direction = Direction.upRight,
		icon = "rbxassetid://",
		text = "ClassBoost4",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	ClassBoost5 = {
		parentPerkId = "ClassBoost4",
		direction = Direction.upRight,
		icon = "rbxassetid://",
		text = "ClassBoost5",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},



	Speed1 = {
		parentPerkId = "root",
		direction = Direction.downLeft,
		icon = "rbxassetid://",
		text = "Speed1",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = true,
	},

	Speed2 = {
		parentPerkId = "Speed1",
		direction = Direction.downLeft,
		icon = "rbxassetid://",
		text = "Speed2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	Speed3 = {
		parentPerkId = "Speed2",
		direction = Direction.downLeft,
		icon = "rbxassetid://",
		text = "Speed3",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	Health1 = {
		parentPerkId = "Speed1",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "Health1",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	Health2 = {
		parentPerkId = "Health1",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "Health2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	Health3 = {
		parentPerkId = "Health2",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "Health3",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	Health4 = {
		parentPerkId = "Health3",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "Health4",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},


	Health5 = {
		parentPerkId = "Health4",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "Health5",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	Health6 = {
		parentPerkId = "Health4",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "Health6",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},


	Health7 = {
		parentPerkId = "Health4",
		direction = Direction.down,
		icon = "rbxassetid://",
		text = "Health7",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	Jump1 = {
		parentPerkId = "Speed1",
		direction = Direction.upLeft,
		icon = "rbxassetid://",
		text = "Jump1",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},

	Jump2 = {
		parentPerkId = "Jump1",
		direction = Direction.upLeft,
		icon = "rbxassetid://",
		text = "Jump2",
		cost = {
			amount = 50,
			currencyIcon = "",
		},
		inheritVisibility = false,
	},


}

return Perks
