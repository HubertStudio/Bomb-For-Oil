--!nonstrict

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsMortar = Net.Server("MortarsIncrease")
local increaseMortarModel = nsMortar:Event("IncreaseMortarModel")


local canUpgradeTree = shared("canUpgradeTree")
local DollarsService = shared("DollarsService")
local defenceLevelPrice = shared("defenceLevelPrice")

-- Its own levels and prices -- but for its first, the unlock, which the
-- barracks price (defenceLevelPrice)
local MortarConfig = shared("MortarConfig")

return function(self, user)

        if not canUpgradeTree(self._mortarLevel, self._mortarLevel + 1, MortarConfig.MaxLevel) then 
            return false
        end
        
        -- Its first level is its unlock, priced by the barracks (defenceLevelPrice)
        local price = defenceLevelPrice.of("Mortar", MortarConfig, self._mortarLevel + 1)
        if not price or price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._mortarLevel  = self._mortarLevel + 1
        self._mortar = MortarConfig.Capacity[self._mortarLevel]

        workspace:SetAttribute("MortarLevel",self._mortarLevel)

        DollarsService:SpendDollars(price)

		increaseMortarModel:FireAll(self._mortarLevel)

        return self._mortarLevel
end
