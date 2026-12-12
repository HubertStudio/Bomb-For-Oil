
-- deadrange: studs from the mortar inside which it cannot shoot at all -- it
-- lobs its shells over anything nearer. It only fires at zombies between
-- deadrange and radius away.
return {
    Init = {damage = 0, radius = 0, hitpoints = 0, price = 0},
    -- price: what placing one at that level costs. upgradeCost: what
    -- levelling it up from that level to the next costs (0 on the last: unused).
    -- Its first level is the unlock, at the barracks' price (BarrackConfig).
    Capacity = {
        -- (11-23, the user: "make mortars 2x more expensive and 2x less
        -- damage": damage halved from 50/70/100/150, price doubled from
        -- 500/700/2000/5000)
        -- (12-06, the user: "increase the mortar fire rate ... +1 second, so it
        -- takes 1 more second to fire"). Damage here is per second and a shot
        -- lands damage / firerate (Turret), so both move together: firerate
        -- r becomes r / (1 + r) (one more second between shots) and damage d
        -- becomes d / (1 + r), which keeps every shell as strong as before
        -- (125 / 140 / 152 / 227) but fires it a second later.
        -- Before: firerate 0.2 / 0.25 / 0.33 / 0.33, damage 25 / 35 / 50 / 75.
        -- (12-07, the user: "halve the damage and HP for all defences except tesla
        -- tower") Before: damage 25/1.2, 35/1.25, 50/1.33, 75/1.33, hitpoints 500 / 1000 / 1300 / 1300.
        [1] = {damage = 12.5 / 1.2, firerate = 0.2 / 1.2, blast = 9, radius = 80, deadrange = 15, hitpoints = 250, price = 1000, upgradeCost = 20000},
        [2] = {damage = 17.5 / 1.25, firerate = 0.25 / 1.25, blast = 9, radius = 84, deadrange = 16, hitpoints = 500, price = 1400, upgradeCost = 30000},
        [3] = {damage = 25 / 1.33, firerate = 0.33 / 1.33, blast = 10, radius = 90, deadrange = 17, hitpoints = 650, price = 4000, upgradeCost = 50000},
        [4] = {damage = 37.5 / 1.33, firerate = 0.33 / 1.33, blast = 10, radius = 100, deadrange = 18, hitpoints = 650, price = 10000, upgradeCost = 0},

    },
    Attack = 2,
    Dictionary = {
        ["Mortar1"] = 1,
        ["Mortar2"] = 2,
        ["Mortar3"] = 3,
        ["Mortar4"] = 4,
    
    },
    MaxLevel = 4,
    Title = "Update Mortar"
}