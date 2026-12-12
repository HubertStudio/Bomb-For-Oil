--!nonstrict

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsTrap = Net.Server("TrapsIncrease")
local increaseTrapModel = nsTrap:Event("IncreaseTrapModel")


local canUpgradeTree = shared("canUpgradeTree")
local DollarsService = shared("DollarsService")
local defenceLevelPrice = shared("defenceLevelPrice")

-- Its own levels and prices -- but for its first, the unlock, which the
-- barracks price (defenceLevelPrice)
local TrapConfig = shared("TrapConfig")

return function(self, user)

        if not canUpgradeTree(self._trapLevel, self._trapLevel + 1, TrapConfig.MaxLevel) then 
            return false
        end
        
        -- Its first level is its unlock, priced by the barracks (defenceLevelPrice)
        local price = defenceLevelPrice.of("Trap", TrapConfig, self._trapLevel + 1)
        if not price or price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._trapLevel  = self._trapLevel + 1
        local newval = {}

        newval = TrapConfig.Capacity[self._trapLevel]
        self._trap = newval

        workspace:SetAttribute("TrapLevel",self._trapLevel)

        DollarsService:SpendDollars(price)

		increaseTrapModel:FireAll(self._trapLevel)

        return self._trapLevel
end
