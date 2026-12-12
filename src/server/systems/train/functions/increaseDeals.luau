--!nonstrict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local updateNs = Net.Server("Perks")
local updateTree = updateNs:Event("UpdateTree")
local nsTrain = Net.Server("TrainIncrease")
local increaseTrainModel = nsTrain:Event("IncreaseTrainModel")
local RNG = Random.new()
local canUpgradeTree = shared("canUpgradeTree")
local TrainConfig = shared("TrainConfig")
local DollarsService = shared("DollarsService")

return function(self,user)
		if not canUpgradeTree(self._trainLevel, self._trainLevel + 1, TrainConfig.MaxLevel) then
            return false
        end

        if TrainConfig.Capacity[self._trainLevel + 1].price > DollarsService:GetDollars() then
            return false
        end
        local player = toPlayer(user)

        self._trainLevel  = self._trainLevel + 1
        self._priceRange  = TrainConfig.Capacity[self._trainLevel].amount
        -- The level itself, as the barracks and grinder publish theirs: what a
        -- player joining later builds the train at
        workspace:SetAttribute("TrainLevel", self._trainLevel)
        self:_publishBestPrice()

        self._price = math.floor(RNG:NextNumber(self._priceRange.Min, self._priceRange.Max) * 100) / 100
        workspace:SetAttribute("TrainPrice", self._price)

        DollarsService:SpendDollars(TrainConfig.Capacity[self._trainLevel].price)


		updateTree:FireExcept(player, self._trainLevel)
		increaseTrainModel:FireAll(self._trainLevel)

        return self._trainLevel
end
