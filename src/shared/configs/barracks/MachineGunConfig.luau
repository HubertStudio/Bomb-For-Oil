return {
	Init = { damage = 0, radius = 0, hitpoints = 0, price = 0 },
	-- price: what placing one at that level costs. upgradeCost: what
	-- levelling it up from that level to the next costs (0 on the last: unused).
	-- Its first level is the unlock, at the barracks' price (BarrackConfig).
	Capacity = {
		-- (12-07, the user: "halve the damage and HP for all defences except tesla
		-- tower") Before: damage 40 / 50 / 60 / 70, hitpoints 120 / 240 / 380 / 380.
		[1] = { damage = 20, firerate = 10, radius = 35, hitpoints = 60, price = 50, upgradeCost = 2500 },
		[2] = { damage = 25, firerate = 13, radius = 38, hitpoints = 120, price = 150, upgradeCost = 5000 },
		[3] = { damage = 30, firerate = 16, radius = 42, hitpoints = 190, price = 250, upgradeCost = 10000 },
		[4] = { damage = 35, firerate = 16, radius = 45, hitpoints = 190, price = 500, upgradeCost = 0 },
	},
	Attack = 1,
	Dictionary = {
		["MachineGun1"] = 1,
		["MachineGun2"] = 2,
		["MachineGun3"] = 3,
		["MachineGun4"] = 4,
	},
	MaxLevel = 4,
	Title = "Update Machine Gun",
}
