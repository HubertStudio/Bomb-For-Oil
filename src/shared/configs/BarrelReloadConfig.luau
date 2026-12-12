return {
    -- How long filling a barrel takes, in seconds.
    --
    -- The player stands at the tank for this long and cannot move or jump, and
    -- only gets the barrel when it is over -- so the upgrade buys back time
    -- spent standing still, not a shorter cooldown between runs.
    --
    -- The pair to BarrelSize the way BombReload is to BombPower: size is what a
    -- barrel is worth, this is how long it costs to fill. Both raise petrol per
    -- minute, and they are worth buying in either order.
    --
    -- NOTE: filling was instant before this, so Init is a delay the base game
    -- did not have. Lower it if the walk back is already the real limit.
    Init = 3,

    -- amount is the wait in seconds, so it falls as the level rises
    Capacity = {
        [1] = {amount = 2, price = 50},
        [2] = {amount = 1, price = 150},
        [3] = {amount = 0.5, price = 500},
        [4] = {amount = 0, price = 1000},
    },

    -- Keyed by the perk id the tree publishes. These have to match the Studio
    -- PerkTree ids exactly -- an id with no entry here has no price, and the
    -- purchase stops before it starts.
    Dictionary = {
        ["BarrelReload1"] = 1,
        ["BarrelReload2"] = 2,
        ["BarrelReload3"] = 3,
        ["BarrelReload4"] = 4,
    },

    MaxLevel = 4,
}
