return {
    Init = {damage = 0, radius = 0, hitpoints = 0, price = 0},
    -- price: what placing one at that level costs. upgradeCost: what
    -- levelling it up from that level to the next costs (0 on the last: unused).
    -- Its first level is the unlock, at the barracks' price (BarrackConfig).
    Capacity = {
        -- (12-07, the user: "halve the damage and HP for all defences except tesla
        -- tower") Before: damage 40 / 50 / 60 / 70, hitpoints 150 / 300 / 500 / 500.
        [1] = {damage = 20, firerate = 0.8, radius = 40, hitpoints = 75, price = 150, upgradeCost = 10000},
        [2] = {damage = 25, firerate = 1, radius = 44, hitpoints = 150, price = 300, upgradeCost = 17500},
        [3] = {damage = 30, firerate = 1.5, radius = 48, hitpoints = 250, price = 500, upgradeCost = 25000},
        [4] = {damage = 35, firerate = 2, radius = 52, hitpoints = 250, price = 900, upgradeCost = 0},
    
    },
    Attack = 1,
    Dictionary = {
        ["Canon1"] = 1,
        ["Canon2"] = 2,
        ["Canon3"] = 3,
        ["Canon4"] = 4,
    },
    MaxLevel = 4,
    Title = "Update Canon"
}