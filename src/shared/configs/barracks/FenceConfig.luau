
return {
    Init = {damage = 0, radius = 0, hitpoints = 0, price = 0},
    -- price: what placing one at that level costs. upgradeCost: what
    -- levelling it up from that level to the next costs (0 on the last: unused).
    -- Its first level is the unlock, at the barracks' price (BarrackConfig).
    Capacity = {
        -- (12-07, the user: "halve the damage and HP for all defences except tesla
        -- tower") Before: hitpoints 500 / 1200 / 2000 / 3500.
        [1] = {damage = 0, radius = 0, hitpoints = 250, price = 10, upgradeCost = 200},
        [2] = {damage = 0, radius = 0, hitpoints = 600, price = 50, upgradeCost = 1000},
        [3] = {damage = 0, radius = 0, hitpoints = 1000, price = 100, upgradeCost = 2500},
        [4] = {damage = 0, radius = 0, hitpoints = 1750, price = 300, upgradeCost = 0},
    
    },
    Attack = 0,
    Dictionary = {
        ["Fence1"] = 1,
        ["Fence2"] = 2,
        ["Fence3"] = 3,
        ["Fence4"] = 4,
    
    },
    MaxLevel = 4,
    Title = "Update Fence"
}