return {
-- Strength of the class speciality bonus.
    --
    -- PLACEHOLDER BALANCE: the amounts are a plausible curve and the prices are
    -- a shared schedule, not tuned against what a night of bones actually pays.
    -- Both want revisiting once drops are earning at their real rate.

    -- The value before any upgrade
    Init = 0,

    -- amount is the boost as a percentage
    Capacity = {
        [1] = {amount = 5, price = 50},
        [2] = {amount = 10, price = 300},
        [3] = {amount = 15, price = 750},
        [4] = {amount = 20, price = 1200},
        [5] = {amount = 25, price = 2500},
    },

    -- Keyed by the perk id the tree publishes. These must match perklist and
    -- callHandle exactly -- an id with no entry here has no price, and the
    -- purchase stops before it starts.
    Dictionary = {
        ["ClassBoost1"] = 1,
        ["ClassBoost2"] = 2,
        ["ClassBoost3"] = 3,
        ["ClassBoost4"] = 4,
        ["ClassBoost5"] = 5,
    },

    MaxLevel = 5,
}
