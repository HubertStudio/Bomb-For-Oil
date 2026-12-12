--!nonstrict

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsTankStorage = Net.Server("TankStorageIncrease")
local increaseTankStorage = nsTankStorage:Event("IncreaseTankStorage")

local canUpgradeTree = shared("canUpgradeTree")
local TankStorageConfig = shared("TankStorageConfig")
local DollarsService = shared("DollarsService")

return function(self,user)
		if not canUpgradeTree(self._tankStorageLevel, self._tankStorageLevel + 1, TankStorageConfig.MaxLevel) then 
            return false
        end
        
        if TankStorageConfig.Capacity[self._tankStorageLevel + 1].price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._tankStorageLevel  = self._tankStorageLevel + 1
        self._tankCapacity  = TankStorageConfig.Capacity[self._tankStorageLevel].amount

        workspace:SetAttribute("TankCapacity", self._tankCapacity)
        -- The level itself, as the barracks and grinder publish theirs: what a
        -- player joining later builds the tank at
        workspace:SetAttribute("TankStorageLevel", self._tankStorageLevel)

        -- The same upgrade makes the tank tougher. Refilled to its new maximum,
        -- as the separate hitpoints upgrade this replaces always did.
        local hp = TankStorageConfig.Capacity[self._tankStorageLevel].hp
        if type(hp) == "number" then
            self._tankHP = hp
            self._tankCurrentHP = hp
            workspace:SetAttribute("CurrentHP", self._tankCurrentHP)
            workspace:SetAttribute("MaxHP", self._tankHP)
        end

        -- And faster to mend
        local regen = TankStorageConfig.Capacity[self._tankStorageLevel].regen
        if type(regen) == "number" then
            self._tankRegen = regen
            workspace:SetAttribute("TankRegen", self._tankRegen)
        end

        DollarsService:SpendDollars(TankStorageConfig.Capacity[self._tankStorageLevel].price)

		increaseTankStorage:FireAll(self._tankStorageLevel)

        return self._tankStorageLevel
end
