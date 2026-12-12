

return {
    Init = {damage = 0, radius = 0, hitpoints = 0, price = 0},
    -- price: what placing one at that level costs. upgradeCost: what
    -- levelling it up from that level to the next costs (0 on the last: unused).
    -- Its first level is the unlock, at the barracks' price (BarrackConfig).
    Capacity = {
        -- (12-07, the user: "halve the damage and HP for all defences except tesla
        -- tower") Before: damage 200 / 500 / 3000 / 5000.
        [1] = {damage = 100, radius = 10, hitpoints = 0, price = 20, upgradeCost = 500},
        [2] = {damage = 250, radius = 11, hitpoints = 0, price = 75, upgradeCost = 1500},
        [3] = {damage = 1500, radius = 12, hitpoints = 0, price = 250, upgradeCost = 3000},
        [4] = {damage = 2500, radius = 13, hitpoints = 0, price = 500, upgradeCost = 0},
    },
    Attack = 2,
    Dictionary = {
        ["Trap1"] = 1,
        ["Trap2"] = 2,
        ["Trap3"] = 3,
        ["Trap4"] = 4,
    },
    MaxLevel = 4,
    Title = "Update Trap"
}