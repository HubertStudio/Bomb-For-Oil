return {
    -- Which layers of the mine a player's bombs can break.
    --
    -- The tier is the deepest layer a bomb fragments: tier 1 breaks only the
    -- first layer, tier 3 the first three, and so on. Layers below it are left
    -- standing. The mine has five layers, so four upgrades take a player from
    -- the first to all of them.
    --
    -- How hard a bomb hits is no longer upgraded here: it is the bomb's own
    -- Damage attribute, so a bomb is exactly as strong as the one thrown.
    --
    -- PLACEHOLDER BALANCE: the prices are the old bomb power schedule, not tuned
    -- against what a night of bones actually pays.

    -- The tier before any upgrade: only the first layer
    Init = 1,

    -- How much harder a bomb breaks each layer above its tier: this share of
    -- its power more for every tier past that layer (the user, 11-20: "when i
    -- upgrade a tier bomb, i want to give 10% more power to all previous mine
    -- layers"). At tier 3, layer 2 is broken at +10% and layer 1 at +20%; at
    -- tier 5, layer 1 at +40%. Its own layer, as ever, at the bomb's power.
    -- The blast reaches that much farther into that layer (MineController).
    LayerPowerBonus = 0.1,

    -- amount is the tier reached by buying that upgrade
    Capacity = {
        [1] = {amount = 2, price = 50},
        [2] = {amount = 3, price = 500},
        [3] = {amount = 4, price = 2000},
        [4] = {amount = 5, price = 5000},
    },

    -- Keyed by the perk id the tree publishes. The tree's buttons kept their
    -- BombPower names, which is what perklist, callHandle and the button colours
    -- all match on.
    Dictionary = {
        ["BombPower1"] = 1,
        ["BombPower2"] = 2,
        ["BombPower3"] = 3,
        ["BombPower4"] = 4,
    },
    MaxLevel = 4,
}
