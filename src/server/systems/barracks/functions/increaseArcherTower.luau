--!nonstrict

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsArcher = Net.Server("ArchersIncrease")
local increaseArcherModel = nsArcher:Event("IncreaseArcherModel")


local canUpgradeTree = shared("canUpgradeTree")
local DollarsService = shared("DollarsService")
local defenceLevelPrice = shared("defenceLevelPrice")

-- Its own levels and prices -- but for its first, the unlock, which the
-- barracks price (defenceLevelPrice)
local ArcherTowerConfig = shared("ArcherTowerConfig")

return function(self, user)

        if not canUpgradeTree(self._archerTowerLevel, self._archerTowerLevel + 1, ArcherTowerConfig.MaxLevel) then 
            return false
        end
        
        -- Its first level is its unlock, priced by the barracks (defenceLevelPrice)
        local price = defenceLevelPrice.of("ArcherTower", ArcherTowerConfig, self._archerTowerLevel + 1)
        if not price or price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._archerTowerLevel  = self._archerTowerLevel + 1
        local newval = {}

        newval = ArcherTowerConfig.Capacity[self._archerTowerLevel]
        self._archerTower = newval

        workspace:SetAttribute("ArcherTowerLevel",self._archerTowerLevel)

        DollarsService:SpendDollars(price)

		increaseArcherModel:FireAll(self._archerTowerLevel)

        return self._archerTowerLevel
end
