--!nonstrict

local toPlayer = shared("toPlayer")
local Net = shared("Net")

local Bones = shared("BonesService")
local DollarsService = shared("DollarsService")
local ClassService = shared("ClassService")
local TotemsService = shared("TotemsService")

-- Both bones and dollars are stored to 2 decimals, so the exchange rounds the
-- same way rather than handing out value the balance can't represent.
local function roundToCents(value: number): number
        return math.floor(value * 100) / 100
end



local GrindingMachineConfig = shared("GrindingMachineConfig")
local increaseGrinding = shared("increaseGrinding")

local ns = Net.Server("GrindingMachines")
local grind = ns:Rpc("Grind")

local GrindingMachineService = {
    
    _grinderExchange = GrindingMachineConfig.Init,
    _grinderLevel = 0,

}

function GrindingMachineService:UpgradeGrindingMachine(...)
        return increaseGrinding(self, ...)
end

function GrindingMachineService:onInit()

end

function GrindingMachineService:onStart()
    grind:OnRequest(function(user)
        local player = toPlayer(user)
        if self._grinderLevel == 0 then 
            return false
        end
        local bones = Bones:GetPlayerBones(player)
        if not bones or bones < 1 then
            return false
        end

        local rate = self._grinderExchange
        if not rate or rate <= 0 then
            return false
        end

        local dollars = roundToCents(bones / rate)
        if dollars <= 0 then
            return false
        end

        local spent = roundToCents(dollars * rate)
        if not Bones:SpendBones(player, spent) then
            return false
        end

        -- The entrepreneur earns more for the same bones; the bones spent stay
        -- what the base rate charged
        -- Placed totems add their Dollars percent on top, for everyone
        dollars = roundToCents(TotemsService:Apply("Dollars", dollars * ClassService:GetMultiplier(player, "Dollars")))
        DollarsService:AddDollars(dollars)

        return dollars
    end)
end

return GrindingMachineService