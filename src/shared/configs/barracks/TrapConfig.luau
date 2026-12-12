

return {
    Init = {damage = 0, radius = 0, hitpoints = 0, price = 0},
    -- price: what placing one at that level costs. upgradeCost: what
    -- levelling it up from that level to the next costs (0 on the last: unused).
    -- Its first level is the unlock, at the barracks' price (BarrackConfig).
    Capacity = {
        [1] = {damage = 200, radius = 10, hitpoints = 0, price = 20, upgradeCost = 500},
        [2] = {damage = 500, radius = 11, hitpoints = 0, price = 75, upgradeCost = 1500},
        [3] = {damage = 3000, radius = 12, hitpoints = 0, price = 250, upgradeCost = 3000},
        [4] = {damage = 5000, radius = 13, hitpoints = 0, price = 500, upgradeCost = 0},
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