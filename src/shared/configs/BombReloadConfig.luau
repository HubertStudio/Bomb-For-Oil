return {
    -- How much quicker bombs come back.
    --
    -- A percentage taken *off* the bomb's own ReloadTime attribute, the mirror
    -- of BombPower adding a percentage on: 25 means the wait is 75% of what that
    -- bomb normally has. Reduction rather than a number of seconds, so one perk
    -- works for a bomb that reloads in one second and a bomb that takes five.
    --
    -- PLACEHOLDER BALANCE: the amounts are a plausible curve and the prices are
    -- a shared schedule, not tuned against what a night of bones actually pays.

    -- No reduction before the first tier: a bomb waits exactly what its own
    -- attribute says
    Init = 0,

    -- amount is the percentage taken off the bomb's own reload time
    Capacity = {
        [1] = {amount = 10, price = 75},
        [2] = {amount = 25, price = 500},
        [3] = {amount = 50, price = 2000},
    },

    -- Keyed by the perk id the tree publishes. These must match perklist and
    -- callHandle exactly -- an id with no entry here has no price, and the
    -- purchase stops before it starts.
    Dictionary = {
        ["BombReload1"] = 1,
        ["BombReload2"] = 2,
        ["BombReload3"] = 3,
    },

    MaxLevel = 3,
}
