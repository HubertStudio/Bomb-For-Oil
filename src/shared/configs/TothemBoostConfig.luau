return {
-- Strength of the totem's effect.
    --
    -- PLACEHOLDER BALANCE: the amounts are a plausible curve and the prices are
    -- a shared schedule, not tuned against what a night of bones actually pays.
    -- Both want revisiting once drops are earning at their real rate.

    -- The value before any upgrade
    Init = 0,

    -- amount is the boost as a percentage
    Capacity = {
        [1] = {amount = 5, price = 50},
        [2] = {amount = 10, price = 150},
        [3] = {amount = 15, price = 400},
        [4] = {amount = 20, price = 900},
        [5] = {amount = 25, price = 1800},
    },

    -- Keyed by the perk id the tree publishes. These must match perklist and
    -- callHandle exactly -- an id with no entry here has no price, and the
    -- purchase stops before it starts.
    Dictionary = {
        ["TothemBoost1"] = 1,
        ["TothemBoost2"] = 2,
        ["TothemBoost3"] = 3,
        ["TothemBoost4"] = 4,
        ["TothemBoost5"] = 5,
    },

    MaxLevel = 5,
}
