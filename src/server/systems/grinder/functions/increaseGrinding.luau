--!nonstrict


local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsGrn= Net.Server("GrindingMachines")
local increaseGrinderModel = nsGrn:Event("IncreaseGrindingMachineModel")
local GrindingMachineConfig = shared("GrindingMachineConfig")



local canUpgradeTree = shared("canUpgradeTree")
local DollarsService = shared("DollarsService")


return function(self, user)

        if not canUpgradeTree(self._grinderLevel, self._grinderLevel + 1, GrindingMachineConfig.MaxLevel) then 
            return false
        end
        
        if GrindingMachineConfig.Capacity[self._grinderLevel + 1].price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._grinderLevel  = self._grinderLevel + 1

         self._grinderExchange  = GrindingMachineConfig.Capacity[self._grinderLevel].exchange

    
        workspace:SetAttribute("GrindingMachineLevel",self._grinderLevel)

        DollarsService:SpendDollars(GrindingMachineConfig.Capacity[self._grinderLevel].price)
        
		increaseGrinderModel:FireAll(self._grinderLevel)

        return self._grinderLevel
end
