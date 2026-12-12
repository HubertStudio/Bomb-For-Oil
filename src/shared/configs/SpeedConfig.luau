return {
-- How fast a player walks.
    --
    -- PLACEHOLDER BALANCE: the amounts are a plausible curve and the prices are
    -- a shared schedule, not tuned against what a night of bones actually pays.
    -- Both want revisiting once drops are earning at their real rate.

    -- The value before any upgrade (the user, 12-03: "start with 25"; was 22)
    Init = 25,

    -- amount is WalkSpeed in studs per second: each level the same 4, 9 and
    -- 14 above Init as when it was Roblox's 16. Every amount must stay above
    -- Init and apart from the others -- the level is read back by matching it
    -- (AlertsController)
    Capacity = {
        [1] = {amount = 29, price = 50},
        [2] = {amount = 34, price = 150},
        [3] = {amount = 39, price = 400},
    },

    -- Keyed by the perk id the tree publishes. These must match perklist and
    -- callHandle exactly -- an id with no entry here has no price, and the
    -- purchase stops before it starts.
    Dictionary = {
        ["Speed1"] = 1,
        ["Speed2"] = 2,
        ["Speed3"] = 3,
    },

    MaxLevel = 3,
}
