--!nonstrict

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsMachineGun = Net.Server("MachineGunsIncrease")
local increaseMachineGunModel = nsMachineGun:Event("IncreaseMachineGunModel")


local canUpgradeTree = shared("canUpgradeTree")
local DollarsService = shared("DollarsService")
local defenceLevelPrice = shared("defenceLevelPrice")

-- Its own levels and prices -- but for its first, the unlock, which the
-- barracks price (defenceLevelPrice)
local MachineGunConfig = shared("MachineGunConfig")

return function(self, user)

        if not canUpgradeTree(self._machineGunLevel, self._machineGunLevel + 1, MachineGunConfig.MaxLevel) then
            return false
        end

        -- Its first level is its unlock, priced by the barracks (defenceLevelPrice)
        local price = defenceLevelPrice.of("MachineGun", MachineGunConfig, self._machineGunLevel + 1)
        if not price or price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._machineGunLevel  = self._machineGunLevel + 1
        local newval = {}

        newval = MachineGunConfig.Capacity[self._machineGunLevel]
        self._machineGun = newval

        workspace:SetAttribute("MachineGunLevel",self._machineGunLevel)

        DollarsService:SpendDollars(price)

		increaseMachineGunModel:FireAll(self._machineGunLevel)

        return self._machineGunLevel
end
