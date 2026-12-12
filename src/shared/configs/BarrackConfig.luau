return {
    Init = 30,

    -- The barracks' own levels, bought from their panel and not by unlocking
    -- defences any more (the user, 11-16: "i want to be able to upgrade it
    -- independently of defences"). Each level gives the defence grid `cells`
    -- more lines: its pad (Placeble) grows that many cells on its +X side, the
    -- base's sand (BaseSand) grows with it, the Transition strip moves along
    -- with the sand's edge, and the zombies' pad (ZombiePart) gives up the
    -- same ground on the same side (growBarracksGround). A cell is 5 studs,
    -- so 3 cells are 15 studs.
    -- The prices are the barracks' old ones, from when they were bought level
    -- by level.
    Capacity = {
        [1] = {cells = 3, price = 50},
        [2] = {cells = 3, price = 100},
        [3] = {cells = 3, price = 1000},
        [4] = {cells = 3, price = 3000},
        [5] = {cells = 3, price = 5000},
        [6] = {cells = 3, price = 10000},
    },

    -- The order the defences are unlocked in, and what each unlock costs
    -- (defenceLevelPrice; the user, 11-14: "the unlock price for defences
    -- should be the one from barrack config"). A defence's panel comes out once
    -- the one before it is unlocked (BarracksService).
    Unlocks = {
        [1] = {unclock = "Fence", price = 50},
        [2] = {unclock = "Trap", price = 100},
        [3] = {unclock = "MachineGun", price = 1000},
        [4] = {unclock = "ArcherTower", price = 3000},
        [5] = {unclock = "Canon", price = 5000},
        [6] = {unclock = "Mortar", price = 10000},
    },
    Dictionary = {
        ["Barrack1"] = 1,
        ["Barrack2"] = 2,
        ["Barrack3"] = 3,
        ["Barrack4"] = 4,
        ["Barrack5"] = 5,
        ["Barrack6"] = 6,
    },
    MaxLevel = 6,
    Title = "Update Barracks",
    IntialTitle = "Build Barracks"
}
