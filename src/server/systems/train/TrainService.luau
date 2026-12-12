--!nonstrict
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local toPlayer = shared("toPlayer")
local Observers = shared("Observers")
local trainMarkers = shared("trainMarkers")

local TrainConfig = shared("TrainConfig")
local PetrolService = shared("PetrolService")
local DollarsService = shared("DollarsService")
local ClassService = shared("ClassService")
local TotemsService = shared("TotemsService")
local BonesService = shared("BonesService")

local Net = shared("Net")

local ns = Net.Server("Train")
local sellBones = ns:Rpc("SellBones")

local increaseDeals =  shared("increaseDeals")
-- The level every client builds the train at (TrainController); the same
-- event increaseDeals fires on an upgrade
local increaseTrainModel = Net.Server("TrainIncrease"):Event("IncreaseTrainModel")

local RNG = Random.new()

-- How often the train at the station checks whether the day is over, seconds
local LEAVE_CHECK = 0.1

-- How long onStart waits for the track's markers (trainMarkers), seconds. The
-- server has the whole map from the start, so they are there at once or not
-- at all: this only covers a slow load.
local MARKER_WAIT = 10

--[=[
	The barrels sold onto the train on this visit (the user, 12-02: the barrels
	sold "to be stacked on the TrainSell taged model ... when night comes, the
	train goes away with all that barrels and when day comes, the train comes
	free load"). Every client stands that many on its platform's slots, the
	first sold on the first slot (TrainCargoController). None again as each
	day's train sets off (_runOneTrain).
]=]
local CARGO_ATTRIBUTE = "TrainCargo"
--[=[
	The sacks of bones sold onto the last train on this visit, on its BonesSell
	platform (the user, 12-02: "the last train has a platform for selling bones
	tagged BonesSell, use the actual grinding machine animations and the new
	stacking system for barrels to sell bones"), and who sold the newest --
	set first, so every client knows whose sack it is when the count goes up.
	None again as each day's train sets off, as the barrels.
]=]
local BONE_CARGO_ATTRIBUTE = "TrainBoneCargo"
local BONE_SELLER_ATTRIBUTE = "BoneCargoBy"
-- The platform's tag, on the train model it is part of (Assets.Train.<level>)
local BONES_TAG = "BonesSell"
-- A bought new price is rolled again, up to this many times, until it is not
-- the one it replaces (a range of a few cents can roll the same)
local NEW_PRICE_TRIES = 8

local TrainService = {
	_train = nil,
	_atStation = false,
	_running = false,
	-- Set when the day is over: the train at the station drives off
	_leave = false,
	-- Set when a new day starts while the last train is still driving off: it
	-- comes straight back in once gone
	_again = false,
	_trainLevel = 0,
	_priceRange = TrainConfig.Init,
	_price = 0, -- per-unit petrol price of the train currently at the station
	-- A new price bought (NewPrice): rolled at the price's next check
	_newPriceNow = false,
	-- The price rolling, day and night, once the first day has come (_runPrices)
	_pricing = false,
}

function TrainService:IsAtStation()
	return self._atStation
end

function TrainService:UpgradeTrain(...)
	return increaseDeals(self, ...)
end

function TrainService:_runOneTrain(template, startPart, stationPart, stopPart)
	-- Spawns at TrainStart, waits at TrainStation, drives on to TrainStop. Every
	-- position keeps the station's orientation, so the train faces the same way
	-- the whole run.
	local stationCF = stationPart.CFrame
	local enterCF = stationCF.Rotation + startPart.Position
	local exitCF = stationCF.Rotation + stopPart.Position

	-- Still "None" here, so clients snap their visual to the spawn instead of
	-- springing it back across the map from where the last train stopped
	workspace:SetAttribute("TrainState", "None")
	-- Each day's train comes in empty: what was sold onto the last one went
	-- away with it
	workspace:SetAttribute(CARGO_ATTRIBUTE, 0)
	workspace:SetAttribute(BONE_CARGO_ATTRIBUTE, 0)
	template:PivotTo(enterCF)
	-- The template itself is a permanent workspace marker tagged "Train" (used
	-- above just to capture self._template); tag the live clone differently so
	-- TrainController only builds a follow-visual for the actively running train
	

	-- Give clients a moment to see the train at its enter position, so their
	-- spring starts the drive-in from there instead of snapping to the stop
	task.wait(0.2)

	-- The client's spring animates the movement; the server only teleports
	-- between the key positions
	workspace:SetAttribute("TrainState", "Arriving")
	template:PivotTo(stationCF)
	task.wait(TrainConfig.travelTime)

	-- Wait at the station until the day is over (StopTrains). The price it pays
	-- runs on by itself, day and night (_runPrices): a train pulling in pays
	-- what it has come to.
	self._atStation = true
	workspace:SetAttribute("TrainState", "AtStation")

	while not self._leave do
		task.wait(LEAVE_CHECK)
	end

	self._atStation = false

	-- Drive on to the stop
	workspace:SetAttribute("TrainState", "Departing")
	template:PivotTo(exitCF)
	task.wait(TrainConfig.travelTime)

	-- Parked at TrainStop, not destroyed.
	--
	-- This is the model the "Train" tag is on: the one permanent marker in the
	-- world, captured into self._template on start. Destroying it took the tag
	-- with it, so every client tore down its follow-visual, and the next day's
	-- StartTrains drove a model that no longer existed -- the train came once and
	-- never again. The next run moves it back to TrainStart.
	workspace:SetAttribute("TrainState", "None")
end

--[=[
	The oil price, from the first day on: rolled every priceRefreshInterval
	whether a train is in or not -- its countdown kept through the night (the
	user, 11-20: "keep the timer during the night"). A bought new price
	(NewPrice) rolls it at once, never the one it replaces, and starts the
	wait over.
]=]
function TrainService:_runPrices()
	if self._pricing then
		return
	end
	self._pricing = true

	task.spawn(function()
		while true do
			local wasPrice = if self._newPriceNow then self._price else nil
			self._newPriceNow = false
			for _ = 1, NEW_PRICE_TRIES do
				self._price = math.floor(RNG:NextNumber(self._priceRange.Min, self._priceRange.Max) * 100) / 100
				if self._price ~= wasPrice then
					break
				end
			end
			-- When, first, so the station board counts to the next price from the
			-- moment this one was set, for a player joining later too
			workspace:SetAttribute("TrainPriceAt", workspace:GetServerTimeNow())
			workspace:SetAttribute("TrainPrice", self._price)

			local rolledAt = os.clock()
			while not self._newPriceNow and os.clock() - rolledAt < TrainConfig.priceRefreshInterval do
				task.wait(LEAVE_CHECK)
			end
		end
	end)
end

-- Runs a single train visit for the day: it comes in as the day dawns and
-- waits at the station until the day is over (StopTrains). The price runs from
-- the first day on, and keeps running (_runPrices).
function TrainService:StartTrains()
	self:_runPrices()
	if self._running then
		if self._leave then
			self._again = true
		end
		return
	end
	self._running = true

	task.spawn(function()
		if not (self._startPart and self._stationPart and self._stopPart) then
			warn("TrainService: the track's markers are missing (see onStart), so the train cannot run")
			self._running = false
			return
		end
		-- The train itself: the model tagged Train, found in onStart. With none
		-- in the workspace, _runOneTrain failed on it ("attempt to index nil
		-- with 'PivotTo'", reported 12-06) and left _running set, so no later
		-- day could bring a train either. Now said plainly, and the next day
		-- looks again.
		if not (self._template and self._template.Parent) then
			warn("TrainService: no model tagged Train in the workspace, so the train cannot run")
			self._running = false
			return
		end
		repeat
			self._again = false
			self._leave = false
			self:_runOneTrain(self._template, self._startPart, self._stationPart, self._stopPart)
		until not self._again
		self._running = false
	end)
end

--[=[
	A new oil price, bought (the New Price product: ShopService; the user,
	11-20: "a new developer product ... that resets time on oil price, when
	the button on the train panel is pressed" -- a fresh price at once): the
	train at the station rolls its price again now, and the board's countdown
	to the next starts over with it (TrainPriceAt). False with no train at the
	station to roll one.
]=]
function TrainService:NewPrice(): boolean
	if not self._atStation or self._leave then
		return false
	end
	self._newPriceNow = true
	return true
end

-- The day is over: the train at the station drives off
function TrainService:StopTrains()
	self._leave = true
	self._again = false
end

--[=[
	The train stood at the station for good, going nowhere: a prop for the
	cutscene, where there is no day and nothing is traded (CutsceneService).
	TrainState stays None, so every client snaps its visual there rather than
	driving it in. Where it stood before is kept, for ResetForTutorial. Waits
	for the station, as onStart does.

	The train is read straight off its tag: onStart's observer hands it over
	on a deferred thread, so self._template may not be set yet when this runs.
]=]
function TrainService:Park()
	local _, station = trainMarkers.waitAll(MARKER_WAIT)
	local train = self._template or CollectionService:GetTagged("Train")[1]
	if not train then
		warn("TrainService: nothing tagged Train to park")
		return
	elseif not station then
		warn(("TrainService: no TrainStation in a model tagged %s to park the train at"):format(trainMarkers.TAG))
		return
	end
	if not self._homePivot then
		self._homePivot = train:GetPivot()
	end
	workspace:SetAttribute("TrainState", "None")
	train:PivotTo(station.CFrame)
end

--[=[
	The train as it is when a server starts, for the tutorial that follows the
	cutscene on the same server (CutsceneService): level 0 -- its model, its
	price range and its best price -- no price rolled yet (the first day's
	train starts that, _runPrices), nothing on it, and stood back where it
	was before Park. Every client builds the level-0 train
	(IncreaseTrainModel, TrainLevel). Only while no train runs: the cutscene
	never starts one.
]=]
function TrainService:ResetForTutorial()
	self._trainLevel = 0
	self._priceRange = TrainConfig.Init
	self._price = 0
	self._newPriceNow = false
	self._leave = false
	self._again = false
	self:_publishBestPrice()
	workspace:SetAttribute("TrainLevel", 0)
	workspace:SetAttribute("TrainPrice", nil)
	workspace:SetAttribute("TrainPriceAt", nil)
	workspace:SetAttribute("TrainState", "None")
	workspace:SetAttribute(CARGO_ATTRIBUTE, 0)
	workspace:SetAttribute(BONE_CARGO_ATTRIBUTE, 0)
	workspace:SetAttribute(BONE_SELLER_ATTRIBUTE, nil)

	local train = self._template or CollectionService:GetTagged("Train")[1]
	if train and self._homePivot then
		train:PivotTo(self._homePivot)
	end
	self._homePivot = nil
	increaseTrainModel:FireAll(0)
end

-- What a sale pays before rounding: the class multiplier, then the totems
function TrainService:_withBonuses(dollars, player)
	return TotemsService:Apply("Dollars", dollars * ClassService:GetMultiplier(player, "Dollars"))
end

--[=[
	The best this train pays per unit: the top of its current price range,
	rather than whatever the price happens to have rolled. Published as
	TrainBestPrice: the top of the SELL OIL board's dial while it has no
	range (SellOilPanelController).
]=]
function TrainService:GetBestPrice(): number
	return self._priceRange.Max
end

function TrainService:_publishBestPrice()
	workspace:SetAttribute("TrainBestPrice", self:GetBestPrice())
	-- The whole range, lowest to highest, for the dial on the station board
	workspace:SetAttribute("TrainPriceRange", self._priceRange)
end

--[=[
	The Empty Tank product: every drop in the tank sold at once, at this
	train's best price, with the same class and totem bonuses as any sale.

	Paid for in Robux, so unlike the free sale it does not wait for a train to
	be at the station -- what was bought is the best price, whenever it is
	bought. Returns what it paid.

	No longer sold in the game: its prompt on the train is gone (the user,
	12-04: "remove the empty tank prompt on the train, i dont need this
	functionality anymore"). Kept so a purchase still pending is granted
	(ShopService).
]=]
function TrainService:EmptyTankAtBestPrice(player: Player): number
	local amount = PetrolService:EmptyTank()
	local payout = math.floor(self:_withBonuses(amount * self:GetBestPrice(), player) * 100) / 100

	if payout > 0 then
		DollarsService:AddDollars(payout)
	end

	return payout
end

-- How many barrels are on the train now (CARGO_ATTRIBUTE)
function TrainService:GetCargo(): number
	return tonumber(workspace:GetAttribute(CARGO_ATTRIBUTE)) or 0
end

-- `count` more barrels sold onto the train, on the slots after those already
-- taken
function TrainService:AddCargo(count: number)
	workspace:SetAttribute(CARGO_ATTRIBUTE, self:GetCargo() + count)
end

-- How many sacks of bones are on the train now (BONE_CARGO_ATTRIBUTE)
function TrainService:GetBoneCargo(): number
	return tonumber(workspace:GetAttribute(BONE_CARGO_ATTRIBUTE)) or 0
end

--[=[
	Whether the train has its BonesSell platform: only the last train has one
	(the user, 12-02). Read off the model every client draws for this level --
	the highest of Assets.Train's at or under it (TrainController's
	_spawnTrainVisual) -- so it is right however the models and the levels
	line up.
]=]
function TrainService:HasBonesPlatform(): boolean
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local models = assets and assets:FindFirstChild("Train")
	if not models then
		return false
	end
	for level = self._trainLevel, 0, -1 do
		local holder = models:FindFirstChild(tostring(level))
		if holder then
			for _, platform in CollectionService:GetTagged(BONES_TAG) do
				if platform:IsDescendantOf(holder) then
					return true
				end
			end
			return false
		end
	end
	return false
end

--[=[
	All of `player`'s bones sold at the last train's BonesSell platform, at
	TrainConfig.bonePrice a bone with their class's and every totem's bonus on
	top, as one sack onto the train's next free slot there. Answers what it
	paid and that slot; nothing when the train is not in, is not the last, or
	there is not a whole bone to sell.
]=]
function TrainService:SellBones(player: Player): (number?, number?)
	if not self._atStation or not self:HasBonesPlatform() then
		return nil, nil
	end
	local bones = BonesService:GetPlayerBones(player)
	if type(bones) ~= "number" or bones < 1 then
		return nil, nil
	end
	local base = math.floor(bones * TrainConfig.bonePrice * 100) / 100
	if base <= 0 or not BonesService:SpendBones(player, bones) then
		return nil, nil
	end
	local payout = math.floor(self:_withBonuses(base, player) * 100) / 100
	DollarsService:AddDollars(payout)

	-- Who sold it before the count goes up, so every client throws their sack
	local place = self:GetBoneCargo() + 1
	workspace:SetAttribute(BONE_SELLER_ATTRIBUTE, player.UserId)
	workspace:SetAttribute(BONE_CARGO_ATTRIBUTE, place)
	return payout, place
end

function TrainService:SellPetrol(amount, player)
	if not self._atStation then
			return
	end

	
	-- The entrepreneur earns more for the same petrol, and placed totems add
	-- their Dollars percent on top
	local payout = math.floor(self:_withBonuses(amount * self._price, player) * 100) / 100
	DollarsService:AddDollars(payout)
	return payout
end

function TrainService:onStart()
	self:_publishBestPrice()

	Observers.observeTag("Train", function(model)
		self._template = model
	end)
	
	-- The track's markers stand in the model tagged TrainPos (trainMarkers;
	-- the user moved them there from workspace.Base, 12-03). Timed: an endless
	-- wait would stall every service started after this one
	self._startPart, self._stationPart, self._stopPart = trainMarkers.waitAll(MARKER_WAIT)
	local missing = {}
	for name, part in { TrainStart = self._startPart, TrainStation = self._stationPart, TrainStop = self._stopPart } do
		if not part then
			table.insert(missing, name)
		end
	end
	if #missing > 0 then
		table.sort(missing)
		warn(
			("TrainService: no %s in a workspace model tagged %s (nor in workspace.Base) -- the train cannot run"):format(
				table.concat(missing, ", "),
				trainMarkers.TAG
			)
		)
	end
	workspace:SetAttribute("TrainState", "None")
	workspace:SetAttribute(CARGO_ATTRIBUTE, 0)
	workspace:SetAttribute(BONE_CARGO_ATTRIBUTE, 0)

	sellBones:OnRequest(function(user)
		local player = toPlayer(user)
		if not player then
			return nil, nil
		end
		return self:SellBones(player)
	end)
end

return TrainService
