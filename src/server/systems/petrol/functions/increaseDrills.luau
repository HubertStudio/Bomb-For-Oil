--!nonstrict

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsDrill = Net.Server("DrillsIncrease")
local increaseDrillModel = nsDrill:Event("IncreaseDrillModel")


local canUpgradeTree = shared("canUpgradeTree")
local DollarsService = shared("DollarsService")

local DrillConfig = shared("DrillConfig")

return function(self, user)

        if not canUpgradeTree(self._drillLevel, self._drillLevel + 1, DrillConfig.MaxLevel) then 
            return false
        end
        
        if DrillConfig.Capacity[self._drillLevel + 1].price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._drillLevel  = self._drillLevel + 1
        self._drillPower  = DrillConfig.Capacity[self._drillLevel].amount

        workspace:SetAttribute("DrillPower",self._drillPower)
        -- The level itself, as the barracks and grinder publish theirs: what a
        -- player joining later builds the drill at
        workspace:SetAttribute("DrillLevel", self._drillLevel)

        DollarsService:SpendDollars(DrillConfig.Capacity[self._drillLevel].price)

		increaseDrillModel:FireAll(self._drillLevel)

        return self._drillLevel
end
