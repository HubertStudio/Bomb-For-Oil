return {
    -- The one drill is on the map from the start, at level 1 -- never unlocked
    -- -- and its button upgrades it from there, so level 1's price is never
    -- paid. Every connected hose pumps Init plus the drill's level's amount a
    -- second: exactly the level, 1/s at level 1 up to 20/s at level 20.
    --
    -- Balanced with balance/tycoon_design.py: everything bought at ~2h20 of
    -- pure tycoon, and the full setup (16 hoses x 20/s = 320/s) just under what
    -- the biggest barrel can carry (~333/s), so no level is wasted.
    Init = 0,
    Capacity = {
        [1] = {amount = 1, price = 0},
        [2] = {amount = 2, price = 50},
        [3] = {amount = 3, price = 250},
        [4] = {amount = 4, price = 450},
        [5] = {amount = 5, price = 900},
        [6] = {amount = 6, price = 1500},
        [7] = {amount = 7, price = 2250},
        [8] = {amount = 8, price = 3500},
        [9] = {amount = 9, price = 5000},
        [10] = {amount = 10, price = 7000},
        [11] = {amount = 11, price = 10000},
        [12] = {amount = 12, price = 14000},
        [13] = {amount = 13, price = 30000},
        [14] = {amount = 14, price = 55000},
        [15] = {amount = 15, price = 95000},
        [16] = {amount = 16, price = 160000},
        [17] = {amount = 17, price = 220000},
        [18] = {amount = 18, price = 300000},
        [19] = {amount = 19, price = 375000},
        [20] = {amount = 20, price = 475000},
    },
    Dictionary = {
        ["Drill1"] = 1,
        ["Drill2"] = 2,
        ["Drill3"] = 3,
        ["Drill4"] = 4,
        ["Drill5"] = 5,
        ["Drill6"] = 6,
        ["Drill7"] = 7,
        ["Drill8"] = 8,
        ["Drill9"] = 9,
        ["Drill10"] = 10,
        ["Drill11"] = 11,
        ["Drill12"] = 12,
        ["Drill13"] = 13,
        ["Drill14"] = 14,
        ["Drill15"] = 15,
        ["Drill16"] = 16,
        ["Drill17"] = 17,
        ["Drill18"] = 18,
        ["Drill19"] = 19,
        ["Drill20"] = 20,
    },
    MaxLevel = 20,
    -- How fast the drill's hammer pumps at each level, against level 1's
    -- stroke: 0.5 is half as fast, 2 twice as fast. A level missing here
    -- pumps at the speed of the highest one below it -- so with only level 1
    -- here, every level pumps at the same speed.
    SwingSpeed = {
        [1] = 1,
    },
    Title = "Update Drill"
}
