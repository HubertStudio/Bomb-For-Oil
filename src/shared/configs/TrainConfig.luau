return {
	waitTime = 15, -- seconds the train stays at the station
	travelTime = 5, -- seconds to drive in / drive out
	gapBetweenTrains = 3, -- seconds between one train leaving and the next arriving
	travelDistance = 300, -- studs from spawn point to the stop (and stop to despawn)
	price = NumberRange.new(4, 8), -- each train pays a random price per unit of petrol
	-- Seconds between price re-rolls: 3 minutes (the user, 11-20), day and
	-- night alike -- the price runs on while the train is away (TrainService)
	priceRefreshInterval = 180,

	-- Dollars a bone at the last train's BonesSell platform -- one price, no
	-- levels (the user, 12-02); class and totems on top, as every sale
	-- (TrainService's SellBones)
	bonePrice = 3,

	Init = NumberRange.new(3, 6),
    -- Each level lifts the price range by 0.5 (balance/tycoon_design.py).
    -- The train's model (ReplicatedStorage.Assets.Train.<level>) only goes to
    -- 2: higher levels show the highest model there is.
    Capacity = {
        [1] = {amount = NumberRange.new(5, 9), price = 2500},
        [2] = {amount = NumberRange.new(6, 10), price = 15000},
        [3] = {amount = NumberRange.new(7, 11), price = 60000},
    },
    Dictionary = {
        ["Train1"] = 1,
        ["Train2"] = 2,
        ["Train3"] = 3,
    },
    MaxLevel = 3,
    Title = "Update Train"

}
