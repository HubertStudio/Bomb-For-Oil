return {
-- What each totem gives once it is placed on the ground.
    --
    -- Keyed by the totem tool's name in ReplicatedStorage.Assets.Totems. Every
    -- buff is a percent, and they add: two +2% Dollars totems placed are +4%.
    --
    -- Dollars: dollars earned (train sales, grinder)
    -- Bones: bones picked up
    -- Petrol: petrol each drilling tick gives (the pocket drains at the normal rate)
    -- CriticalChance: percent points added to the crit roll's chance
    -- Defences: damage every placed defence deals -- towers, the machine gun, the
    --   mortar, the tesla tower's chain and the traps -- counted at each shot, so
    --   a totem put down or picked up counts from the next one (Turret, Trap)

    ["Totem1"] = { Dollars = 2 },
    ["Totem2"] = { Dollars = 5 },
    ["Totem3"] = { Bones = 2 },
    ["Totem4"] = { Bones = 5 },
    ["Totem5"] = { Bones = 5, Dollars = 5 },
    ["Totem6"] = { Bones = 10, Dollars = 10 },
    ["Totem7"] = { Petrol = 10 },
    ["Totem8"] = { Defences = 20 },
}
