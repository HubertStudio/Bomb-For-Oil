return {
-- How much harder a blaster round hits.
    --
    -- A percentage added to the blaster's own Damage attribute, not a damage
    -- number: 20 means the shot does 120% of what that weapon normally does. So
    -- the perk is worth more on a strong weapon than a weak one, and a new
    -- weapon does not have to be re-balanced against a flat bonus.
    --
    -- PLACEHOLDER BALANCE: the amounts are a plausible curve and the prices are
    -- a shared schedule, not tuned against what a night of bones actually pays.

    -- No bonus before the first tier is bought: the weapon does exactly what its
    -- own attribute says
    Init = 0,

    Capacity = {
        [1] = {amount = 10, price = 50},
        [2] = {amount = 25, price = 250},
        [3] = {amount = 50, price = 500},
        [4] = {amount = 100, price = 1500},
        [5] = {amount = 200, price = 3000},
    },

    -- Keyed by the perk id the tree publishes. These must match perklist and
    -- callHandle exactly -- an id with no entry here has no price, and the
    -- purchase stops before it starts.
    Dictionary = {
        ["BulletPower1"] = 1,
        ["BulletPower2"] = 2,
        ["BulletPower3"] = 3,
        ["BulletPower4"] = 4,
        ["BulletPower5"] = 5,
    },

    MaxLevel = 5,
}
