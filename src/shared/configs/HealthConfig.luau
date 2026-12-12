return {
-- How much damage a player can take.
    --
    -- PLACEHOLDER BALANCE: the amounts are a plausible curve and the prices are
    -- a shared schedule, not tuned against what a night of bones actually pays.
    -- Both want revisiting once drops are earning at their real rate.

    -- The value before any upgrade
    Init = 100,

    -- amount is MaxHealth
    Capacity = {
        [1] = {amount = 120, price = 50},
        [2] = {amount = 140, price = 150},
        [3] = {amount = 160, price = 400},
        [4] = {amount = 180, price = 900},
        [5] = {amount = 200, price = 1800},
        [6] = {amount = 220, price = 3200},
        [7] = {amount = 250, price = 5000},
    },

    -- Keyed by the perk id the tree publishes. These must match perklist and
    -- callHandle exactly -- an id with no entry here has no price, and the
    -- purchase stops before it starts.
    Dictionary = {
        ["Health1"] = 1,
        ["Health2"] = 2,
        ["Health3"] = 3,
        ["Health4"] = 4,
        ["Health5"] = 5,
        ["Health6"] = 6,
        ["Health7"] = 7,
    },

    MaxLevel = 7,
}
