return {
-- How much incoming damage a player shrugs off.
    --
    -- PLACEHOLDER BALANCE: the amounts are a plausible curve and the prices are
    -- a shared schedule, not tuned against what a night of bones actually pays.
    -- Both want revisiting once drops are earning at their real rate.

    -- The value before any upgrade
    Init = 0,

    -- amount is damage taken, as a percentage removed
    Capacity = {
        [1] = {amount = 5, price = 50},
        [2] = {amount = 10, price = 150},
        [3] = {amount = 15, price = 400},
    },

    -- Keyed by the perk id the tree publishes. These must match perklist and
    -- callHandle exactly -- an id with no entry here has no price, and the
    -- purchase stops before it starts.
    Dictionary = {
        ["Armour1"] = 1,
        ["Armour2"] = 2,
        ["Armour3"] = 3,
    },

    -- Seconds a player must go without being hit before armour starts coming
    -- back. Long enough that it does not refill between two swings of the same
    -- zombie, short enough to be back before the next push.
    RegenDelay = 5,

    -- Armour restored per second once regen starts. At 5 a full set of plates is
    -- back a second after the delay ends; lower it to make armour something you
    -- retreat to recover rather than something you always have.
    RegenRate = 5,

    MaxLevel = 3,
}
