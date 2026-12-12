--!nonstrict

local CollectionService = game:GetService("CollectionService")

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsBarrack = Net.Server("BarracksIncrease")
local increaseBarrackModel = nsBarrack:Event("IncreaseBarrackModel")

-- Same namespace TycoonService uses -- Net caches namespaces by name
local nsTycoon = Net.Server("Tycoon")
local replicateUnlock = nsTycoon:Event("UnlockButton")

-- Tagging a button model with this is what makes TycoonController build and
-- show it, so adding the tag at runtime is how a locked button gets revealed.
local BUTTON_TAG = "TycoonButton"


local canUpgradeTree = shared("canUpgradeTree")
local DollarsService = shared("DollarsService")

local BarrackConfig = shared("BarrackConfig")
local grantDefenceLevel = shared("grantDefenceLevel")

-- Reveals the tycoon button this barrack level unlocks. The button model sits in
-- the world untagged until here; its name is the upgrade id the rest of the
-- tycoon flow keys off ("Fence" unlocks the "UpgradeFence" button).
local function unlockButton(unclock)
        if not unclock then
                return
        end

        local buttonName = "Upgrade" .. unclock
        local button = workspace.Buttons:FindFirstChild(buttonName, true)
        if not button then
                warn("increaseLevel: no button named " .. buttonName .. " found in workspace")
                return
        end

        if not CollectionService:HasTag(button, BUTTON_TAG) then
                CollectionService:AddTag(button, BUTTON_TAG)
        end

        -- The tag alone makes every client build the button, but it spawns grey
        -- and inactive until updateButton runs against the current dollars.
        replicateUnlock:FireAll(buttonName)
end

return function(self, user)

        if not canUpgradeTree(self._barrackLevel, self._barrackLevel + 1, BarrackConfig.MaxLevel) then 
            return false
        end
        
        if BarrackConfig.Capacity[self._barrackLevel + 1].price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._barrackLevel  = self._barrackLevel + 1

        local unclock = BarrackConfig.Capacity[self._barrackLevel].unclock
        table.insert(self._items,unclock)

        unlockButton(unclock)

        -- The defence arrives already built rather than at level 0 waiting to be
        -- bought. The button revealed above is what takes it from 1 to 2 now.
        grantDefenceLevel(self, unclock)

        workspace:SetAttribute("BarrackLevel",self._barrackLevel)

        DollarsService:SpendDollars(BarrackConfig.Capacity[self._barrackLevel].price)
        
		increaseBarrackModel:FireAll(self._barrackLevel)

        return self._barrackLevel
end
