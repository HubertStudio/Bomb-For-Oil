

-- The tank upgrade. Each level raises what the tank holds (amount), how much
-- punishment it takes (hp), and how fast it mends itself (regen) -- there is
-- no separate hitpoints upgrade.
--
-- regen is hitpoints per minute, given back one at a time, evenly spaced: 5
-- is +1 every 12 seconds, 60 is +1 every second. Never past the tank's hp,
-- and never once it has been destroyed.
return {
    Init = 500,
    -- The tank's hitpoints and regen before its first upgrade
    InitHP = 100,
    -- PLACEHOLDER regen values throughout: starting numbers, not tuned
    InitRegen = 5,
    Capacity = {
        [1] = {amount = 2000, hp = 200, regen = 10, price = 900},
        [2] = {amount = 8000, hp = 500, regen = 20, price = 5000},
        [3] = {amount = 30000, hp = 1000, regen = 40, price = 50000},
        -- PLACEHOLDER: the old hitpoints upgrade stopped at level 3, so this
        -- level's hp is a guess on the same curve
        [4] = {amount = 100000, hp = 2000, regen = 60, price = 250000},
    },
    Dictionary = {
        ["TankStorage1"] = 1,
        ["TankStorage2"] = 2,
        ["TankStorage3"] = 3,
        ["TankStorage4"] = 4,
    },
    MaxLevel = 4,
    Title = "Update Tank Storage"
}