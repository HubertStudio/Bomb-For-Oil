return {
	Init = { damage = 0, radius = 0, hitpoints = 0, price = 0 },
	-- price: what placing one at that level costs. upgradeCost: what
	-- levelling it up from that level to the next costs (0 on the last: unused).
	-- Its first level is the unlock, at the barracks' price (BarrackConfig).
	Capacity = {
		-- (12-07, the user: "halve the damage and HP for all defences except tesla
		-- tower") Before: damage 30 / 40 / 50 / 60, hitpoints 100 / 200 / 300 / 300.
		[1] = { damage = 15, firerate = 0.6, radius = 60, hitpoints = 50, price = 100, upgradeCost = 7500 },
		[2] = { damage = 20, firerate = 0.8, radius = 65, hitpoints = 100, price = 300, upgradeCost = 12500 },
		[3] = { damage = 25, firerate = 1, radius = 70, hitpoints = 150, price = 450, upgradeCost = 20000 },
		[4] = { damage = 30, firerate = 1, radius = 80, hitpoints = 150, price = 750, upgradeCost = 0 },
	},
	Attack = 1,
	Dictionary = {
		["ArcherTower1"] = 1,
		["ArcherTower2"] = 2,
		["ArcherTower3"] = 3,
		["ArcherTower4"] = 4,
	},
	MaxLevel = 4,
	Title = "Update Archer Tower",
}
