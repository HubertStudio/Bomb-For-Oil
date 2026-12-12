--!nonstrict

--[=[
	Where barrels are sold: the platform on the train, tagged TrainSell (the
	user, 12-02: "now i have a platform in the train model that will do the
	selling of the barrels. It is tagged TrainSell"). Its Sell prompt is
	TrainController's; the barrels are thrown onto it (BarrelSell).

	Only the one in the train being drawn: TrainController marks the visual
	it puts out (LIVE_ATTRIBUTE). The level models that visual is cloned from
	carry the tag as well, out in ReplicatedStorage, as can a copy of a train
	left standing in the map -- neither is where anything is sold.

	The old sell stand, the price board and the stacker that stood with it
	(Assets.TrainPanel) are no longer built: the stacker stands in the map
	(StackerController), and the map's SELL OIL board is the price board
	(SellOilPanelController).

	  trainSell.TAG              the platform's tag
	  trainSell.LIVE_ATTRIBUTE   on the train visual TrainController draws
	  trainSell.isLive(tagged)   whether a tagged one is on the train drawn
	  trainSell.find()           the platform on the train drawn, or nil
	  trainSell.partOf(tagged)   the part of it a prompt goes on, or nil
]=]

local CollectionService = game:GetService("CollectionService")

local trainSell = {}

trainSell.TAG = "TrainSell"
trainSell.LIVE_ATTRIBUTE = "LiveTrainVisual"

function trainSell.isLive(tagged: Instance): boolean
	if not tagged:IsDescendantOf(workspace) then
		return false
	end
	local node: Instance? = tagged
	while node and node ~= workspace do
		if node:GetAttribute(trainSell.LIVE_ATTRIBUTE) == true then
			return true
		end
		node = node.Parent
	end
	return false
end

function trainSell.find(): Instance?
	for _, tagged in CollectionService:GetTagged(trainSell.TAG) do
		if trainSell.isLive(tagged) then
			return tagged
		end
	end
	return nil
end

-- The part itself when the tag is on a part; a model's PrimaryPart, or else
-- its first part
function trainSell.partOf(tagged: Instance): BasePart?
	if tagged:IsA("BasePart") then
		return tagged
	end
	if tagged:IsA("Model") and tagged.PrimaryPart then
		return tagged.PrimaryPart
	end
	return tagged:FindFirstChildWhichIsA("BasePart", true)
end

return trainSell
