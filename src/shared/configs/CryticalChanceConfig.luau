return {
-- Critical hits: the rare shot that hits far harder than it should.
    --
    -- Two separate numbers. How often a shot crits is fixed, and the perk
    -- upgrades how much a crit is worth -- so buying a tier does not make crits
    -- more frequent, it makes the ones you get matter more.
    --
    -- PLACEHOLDER BALANCE: the amounts are a plausible curve and the prices are
    -- a shared schedule, not tuned against what a night of bones actually pays.

    -- Percent of shots that crit. One roll per trigger pull, not per pellet, so
    -- a shotgun's spread lands as one crit rather than a fraction of one.
    Chance = 50,

    -- A multiplier of one before the first tier: crits still roll, and still do
    -- exactly normal damage, so nothing happens until the perk is bought
    Init = 1,

    Capacity = {
        [1] = {amount = 2, price = 50},
        [2] = {amount = 3, price = 150},
        [3] = {amount = 5, price = 400},
    },

    -- Keyed by the perk id the tree publishes. These must match perklist and
    -- callHandle exactly -- an id with no entry here has no price, and the
    -- purchase stops before it starts.
    Dictionary = {
        ["CryticalChance1"] = 1,
        ["CryticalChance2"] = 2,
        ["CryticalChance3"] = 3,
    },

    MaxLevel = 3,
}
