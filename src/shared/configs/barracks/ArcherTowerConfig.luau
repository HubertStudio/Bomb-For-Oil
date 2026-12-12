return {
	Init = { damage = 0, radius = 0, hitpoints = 0, price = 0 },
	-- price: what placing one at that level costs. upgradeCost: what
	-- levelling it up from that level to the next costs (0 on the last: unused).
	-- Its first level is the unlock, at the barracks' price (BarrackConfig).
	Capacity = {
		[1] = { damage = 30, firerate = 0.6, radius = 60, hitpoints = 100, price = 100, upgradeCost = 7500 },
		[2] = { damage = 40, firerate = 0.8, radius = 65, hitpoints = 200, price = 300, upgradeCost = 12500 },
		[3] = { damage = 50, firerate = 1, radius = 70, hitpoints = 300, price = 450, upgradeCost = 20000 },
		[4] = { damage = 60, firerate = 1, radius = 80, hitpoints = 300, price = 750, upgradeCost = 0 },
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
