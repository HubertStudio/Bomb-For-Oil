return {
-- Which tier of gun the player has, upgraded from the tree.
    --
    -- Every round starts with the T1 gun. Each tier bought takes the gun the
    -- player has away and hands them that tier's in its place (GunsService) --
    -- the one they have equipped for that tier in the lobby's gun shop -- up to
    -- T5. One gun at a time, never two.
    --
    -- `amount` is the tier the player has once that level is bought; it is
    -- published as the GunTier attribute on the Player, which GunsService
    -- watches.
    --
    -- PLACEHOLDER BALANCE: the prices follow the shared schedule (BulletPower's
    -- from its second tier on), not tuned against what a night of bones pays.

    -- The T1 gun, before any tier is bought
    Init = 1,

    Capacity = {
        [1] = {amount = 2, price = 50},
        [2] = {amount = 3, price = 400},
        [3] = {amount = 4, price = 900},
        [4] = {amount = 5, price = 1800},
    },

    -- Keyed by the perk id the tree publishes, named by the tier it gives.
    -- These must match perklist and callHandle exactly -- an id with no entry
    -- here has no price, and the purchase stops before it starts.
    Dictionary = {
        ["GunTier2"] = 1,
        ["GunTier3"] = 2,
        ["GunTier4"] = 3,
        ["GunTier5"] = 4,
    },

    MaxLevel = 4,
}
