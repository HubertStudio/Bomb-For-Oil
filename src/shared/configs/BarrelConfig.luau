return {
    Init = 50,

    -- One entry per level, and the keys must run 1..MaxLevel with no repeats.
    -- A repeated key is not an error in Lua -- the later one silently replaces
    -- the earlier, so three entries written as [3] leave levels 4 and 5 missing
    -- and the tree's top perks unbuyable.
    -- Sizes grow with the drill: the biggest barrel carries ~333 a second
    -- (3600 over a ~10.8 s trip), just over the full pumping setup's 320
    -- (balance/tycoon_design.py). Prices are in bones.
    Capacity = {
        [1] = {amount = 100, price = 50},
        [2] = {amount = 300, price = 250},
        [3] = {amount = 800, price = 600},
        [4] = {amount = 1800, price = 1200},
        [5] = {amount = 3600, price = 3000},
    },

    -- Keyed by the perk id the tree publishes, which is what both the button
    -- and the server look an upgrade up by. These must match perklist exactly --
    -- an id with no entry here has no price, and the purchase stops before it
    -- starts.
    Dictionary = {
        ["BarrelSize1"] = 1,
        ["BarrelSize2"] = 2,
        ["BarrelSize3"] = 3,
        ["BarrelSize4"] = 4,
        ["BarrelSize5"] = 5,
    },

    MaxLevel = 5,
}
