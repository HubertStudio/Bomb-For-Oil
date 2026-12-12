--!nonstrict

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsFence = Net.Server("FencesIncrease")
local increaseFenceModel = nsFence:Event("IncreaseFenceModel")


local canUpgradeTree = shared("canUpgradeTree")
local DollarsService = shared("DollarsService")
local defenceLevelPrice = shared("defenceLevelPrice")

-- Its own levels and prices -- but for its first, the unlock, which the
-- barracks price (defenceLevelPrice)
local FenceConfig = shared("FenceConfig")

return function(self, user)

        if not canUpgradeTree(self._fenceLevel, self._fenceLevel + 1, FenceConfig.MaxLevel) then 
            return false
        end
        
        -- Its first level is its unlock, priced by the barracks (defenceLevelPrice)
        local price = defenceLevelPrice.of("Fence", FenceConfig, self._fenceLevel + 1)
        if not price or price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._fenceLevel  = self._fenceLevel + 1
        local newval = {}

        newval = FenceConfig.Capacity[self._fenceLevel]
        self._fence = newval

        workspace:SetAttribute("FenceLevel",self._fenceLevel)

        DollarsService:SpendDollars(price)

		increaseFenceModel:FireAll(self._fenceLevel)

        return self._fenceLevel
end
