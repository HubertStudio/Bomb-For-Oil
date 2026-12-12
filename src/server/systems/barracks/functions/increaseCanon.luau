--!nonstrict

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsCanon = Net.Server("CanonsIncrease")
local increaseCanonModel = nsCanon:Event("IncreaseCanonModel")


local canUpgradeTree = shared("canUpgradeTree")
local DollarsService = shared("DollarsService")
local defenceLevelPrice = shared("defenceLevelPrice")

-- Its own levels and prices -- but for its first, the unlock, which the
-- barracks price (defenceLevelPrice)
local CanonConfig = shared("CanonConfig")

return function(self, user)

        if not canUpgradeTree(self._canonLevel, self._canonLevel + 1, CanonConfig.MaxLevel) then 
            return false
        end
        
        -- Its first level is its unlock, priced by the barracks (defenceLevelPrice)
        local price = defenceLevelPrice.of("Canon", CanonConfig, self._canonLevel + 1)
        if not price or price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._canonLevel  = self._canonLevel + 1
        local newval = {}

        newval = CanonConfig.Capacity[self._canonLevel]
        self._canon = newval

        workspace:SetAttribute("CanonLevel",self._canonLevel)

        DollarsService:SpendDollars(price)

		increaseCanonModel:FireAll(self._canonLevel)

        return self._canonLevel
end
