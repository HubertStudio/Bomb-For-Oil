--!nonstrict

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsBombs = Net.Server("BombsIncrease")
local increaseBombTier = nsBombs:Rpc("IncreaseBombTier")


local canUpgradeTree = shared("canUpgradeTree")
local BonesService = shared("BonesService")

local BombTierConfig = shared("BombTierConfig")

return function(self)
	increaseBombTier:OnRequest(function(user, id)
        -- The Player instance behind the request. Net hands the callback a
        -- wrapped user, and everything keyed by player -- the level tables here,
        -- the bone balance in BonesService -- is keyed by the raw instance.
        local player = toPlayer(user)

        if not canUpgradeTree(self._playerTierLevels[player], BombTierConfig.Dictionary[id], BombTierConfig.MaxLevel) then
            return false
        end

        local price = BombTierConfig.Capacity[BombTierConfig.Dictionary[id]].price

        -- Charged here, before anything is applied, and by the same call that
        -- tests the balance. Asking "can they afford it" and spending as two
        -- steps lets two purchases made in the same moment both pass the test
        -- and only one of them be paid for.
        if price > 0 and not BonesService:SpendBones(player, price) then
            return false
        end


        self._playerTierLevels[player] = self._playerTierLevels[player] + 1
        self._playerTier[player] = BombTierConfig.Capacity[BombTierConfig.Dictionary[id]].amount

        -- Published, so the stats readout can show which layers are open
        if player.Parent then
            player:SetAttribute("BombTier", self._playerTier[player])
        end

        return self._playerTier[player]
	end)
end
