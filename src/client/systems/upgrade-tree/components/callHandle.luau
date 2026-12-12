local Meteor = shared("Meteor")

local BarrelIncrease = shared("BarrelIncrease")
local BarrelReload = shared("BarrelReload")
local BombTierIncrease = shared("BombTierIncrease")
local BombReloadIncrease = shared("BombReloadIncrease")
local BulletPowerIncrease = shared("BulletPowerIncrease")
local GunTierIncrease = shared("GunTierIncrease")
local ArmourIncrease = shared("ArmourIncrease")
local TothemBoostIncrease = shared("TothemBoostIncrease")
local ClassBoostIncrease = shared("ClassBoostIncrease")
local SpeedIncrease = shared("SpeedIncrease")
local HealthIncrease = shared("HealthIncrease")
local JumpIncrease = shared("JumpIncrease")

local BombTierConfig = shared("BombTierConfig")

-- One subscription per perk id.
--
-- The real perk list lives in Studio, not in this repo, so these ids are written
-- out rather than read from anything here -- there is nothing on this side that
-- can be trusted to still match it. Add a perk in Studio and it needs a line
-- here too, and its tier needs an entry in that family's config Dictionary.
--
-- A press on an id nothing subscribes to does nothing at all and says nothing,
-- which is what made the Barrel1/BarrelSize1 rename hard to see.

-- `stats` is the HUD's base card (GameHud.Base): the bomb tier goes on it.
return function(stats)

    Meteor:Subscribe("BarrelSize1", function(id, element)
        BarrelIncrease(id, element)
		-- print(element)
    end)

    Meteor:Subscribe("BarrelSize2", function(id, element)
        BarrelIncrease(id, element)
    end)

    Meteor:Subscribe("BarrelSize3", function(id, element)
        BarrelIncrease(id, element)
    end)

    Meteor:Subscribe("BarrelSize4", function(id, element)
        BarrelIncrease(id, element)
    end)

    Meteor:Subscribe("BarrelSize5", function(id, element)
        BarrelIncrease(id, element)
    end)

    Meteor:Subscribe("BarrelReload1", function(id, element)
        BarrelReload(id, element)
    end)

    Meteor:Subscribe("BarrelReload2", function(id, element)
        BarrelReload(id, element)
    end)

    Meteor:Subscribe("BarrelReload3", function(id, element)
        BarrelReload(id, element)
    end)

    Meteor:Subscribe("BarrelReload4", function(id, element)
        BarrelReload(id, element)
    end)

    Meteor:Subscribe("BombPower1", function(id, element)
        BombTierIncrease(id, element, stats.setBombTier)
    end)

    Meteor:Subscribe("BombPower2", function(id, element)
        BombTierIncrease(id, element, stats.setBombTier)
    end)

    Meteor:Subscribe("BombPower3", function(id, element)
        BombTierIncrease(id, element, stats.setBombTier)
    end)

    Meteor:Subscribe("BombPower4", function(id, element)
        BombTierIncrease(id, element, stats.setBombTier)
    end)

    Meteor:Subscribe("BombReload1", function(id, element)
        BombReloadIncrease(id, element)
    end)

    Meteor:Subscribe("BombReload2", function(id, element)
        BombReloadIncrease(id, element)
    end)

    Meteor:Subscribe("BombReload3", function(id, element)
        BombReloadIncrease(id, element)
    end)

    Meteor:Subscribe("BulletPower1", function(id, element)
        BulletPowerIncrease(id, element)
    end)

    Meteor:Subscribe("BulletPower2", function(id, element)
        BulletPowerIncrease(id, element)
    end)

    Meteor:Subscribe("BulletPower3", function(id, element)
        BulletPowerIncrease(id, element)
    end)

    Meteor:Subscribe("BulletPower4", function(id, element)
        BulletPowerIncrease(id, element)
    end)

    Meteor:Subscribe("BulletPower5", function(id, element)
        BulletPowerIncrease(id, element)
    end)

    Meteor:Subscribe("GunTier2", function(id, element)
        GunTierIncrease(id, element)
    end)

    Meteor:Subscribe("GunTier3", function(id, element)
        GunTierIncrease(id, element)
    end)

    Meteor:Subscribe("GunTier4", function(id, element)
        GunTierIncrease(id, element)
    end)

    Meteor:Subscribe("GunTier5", function(id, element)
        GunTierIncrease(id, element)
    end)

    Meteor:Subscribe("Armour1", function(id, element)
        ArmourIncrease(id, element)
    end)

    Meteor:Subscribe("Armour2", function(id, element)
        ArmourIncrease(id, element)
    end)

    Meteor:Subscribe("Armour3", function(id, element)
        ArmourIncrease(id, element)
    end)

    Meteor:Subscribe("TothemBoost1", function(id, element)
        TothemBoostIncrease(id, element)
    end)

    Meteor:Subscribe("TothemBoost2", function(id, element)
        TothemBoostIncrease(id, element)
    end)

    Meteor:Subscribe("TothemBoost3", function(id, element)
        TothemBoostIncrease(id, element)
    end)

    Meteor:Subscribe("TothemBoost4", function(id, element)
        TothemBoostIncrease(id, element)
    end)

    Meteor:Subscribe("TothemBoost5", function(id, element)
        TothemBoostIncrease(id, element)
    end)

    Meteor:Subscribe("ClassBoost1", function(id, element)
        ClassBoostIncrease(id, element)
    end)

    Meteor:Subscribe("ClassBoost2", function(id, element)
        ClassBoostIncrease(id, element)
    end)

    Meteor:Subscribe("ClassBoost3", function(id, element)
        ClassBoostIncrease(id, element)
    end)

    Meteor:Subscribe("ClassBoost4", function(id, element)
        ClassBoostIncrease(id, element)
    end)

    Meteor:Subscribe("ClassBoost5", function(id, element)
        ClassBoostIncrease(id, element)
    end)

    Meteor:Subscribe("Speed1", function(id, element)
        SpeedIncrease(id, element)
    end)

    Meteor:Subscribe("Speed2", function(id, element)
        SpeedIncrease(id, element)
    end)

    Meteor:Subscribe("Speed3", function(id, element)
        SpeedIncrease(id, element)
    end)

    Meteor:Subscribe("Health1", function(id, element)
        HealthIncrease(id, element)
    end)

    Meteor:Subscribe("Health2", function(id, element)
        HealthIncrease(id, element)
    end)

    Meteor:Subscribe("Health3", function(id, element)
        HealthIncrease(id, element)
    end)

    Meteor:Subscribe("Health4", function(id, element)
        HealthIncrease(id, element)
    end)

    Meteor:Subscribe("Health5", function(id, element)
        HealthIncrease(id, element)
    end)

    Meteor:Subscribe("Health6", function(id, element)
        HealthIncrease(id, element)
    end)

    Meteor:Subscribe("Health7", function(id, element)
        HealthIncrease(id, element)
    end)

    Meteor:Subscribe("Jump1", function(id, element)
        JumpIncrease(id, element)
    end)

    Meteor:Subscribe("Jump2", function(id, element)
        JumpIncrease(id, element)
    end)

    -- The base card's bomb tier (GameHud.Base), from the first tier on
    stats.setBombTier(BombTierConfig.Init)

end