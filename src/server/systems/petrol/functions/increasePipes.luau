--!nonstrict

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsHoses = Net.Server("PipesIncrease")
local increasePipeLevel = nsHoses:Event("IncreasePipeLevel")

local canUpgradeTree = shared("canUpgradeTree")
local PipesConfig = shared("PipesConfig")
local DollarsService = shared("DollarsService")

return function(self, user)

        local boll = canUpgradeTree(self._pipeLevel, self._pipeLevel + 1, PipesConfig.MaxLevel)
		if not boll then 
            return false
        end
        

        if PipesConfig.Capacity[self._pipeLevel + 1].price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._pipeLevel  = self._pipeLevel + 1
        self._numberOfHoses  = PipesConfig.Capacity[self._pipeLevel].amount


        workspace:SetAttribute("NumberOfPipes", self._numberOfHoses)
        DollarsService:SpendDollars(PipesConfig.Capacity[self._pipeLevel].price)

		increasePipeLevel:FireAll(self._pipeLevel)

        return self._pipeLevel
end
