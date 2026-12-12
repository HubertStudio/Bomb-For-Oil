return {
-- How high a player jumps.
    --
    -- PLACEHOLDER BALANCE: the amounts are a plausible curve and the prices are
    -- a shared schedule, not tuned against what a night of bones actually pays.
    -- Both want revisiting once drops are earning at their real rate.

    -- The value before any upgrade
    Init = 50,

    -- amount is JumpPower
    Capacity = {
        [1] = {amount = 55, price = 50},
        [2] = {amount = 60, price = 150},
    },

    -- Keyed by the perk id the tree publishes. These must match perklist and
    -- callHandle exactly -- an id with no entry here has no price, and the
    -- purchase stops before it starts.
    Dictionary = {
        ["Jump1"] = 1,
        ["Jump2"] = 2,
    },

    MaxLevel = 2,
}
