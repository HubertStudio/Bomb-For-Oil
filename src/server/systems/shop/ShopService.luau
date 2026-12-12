

--!nonstrict
local Players = game:GetService("Players")

local Shop = shared("Shop")
local Store = shared("Store")
local ShopConfig = shared("ShopConfig")
local TrainService = shared("TrainService")
local GameplayService = shared("GameplayService")
local toPlayer = shared("toPlayer")
local BarracksService = shared("BarracksService")
local DollarsService = shared("DollarsService")
-- The dollars sold in the HUD's shop
local DollarPacksConfig = shared("DollarPacksConfig")
-- The revives and rebuilds, three of each, bought in turn
local RespawnProducts = shared("RespawnProducts")

-- Empties the oil tank at the train's best price
local EMPTY_TANK_PRODUCT = 3716697496
-- A new oil price at the train now, its countdown starting over (the NEW
-- PRICE button on the station's board)
local NEW_PRICE_PRODUCT = 3733892158

-- This game's counts, as RespawnProducts tells them: the highest revive each
-- player has used, by UserId -- kept after they leave, so one back in the
-- same game does not start again from Revive 1 -- and the highest rebuild
-- anyone has
local revivesUsed: { [number]: number } = {}
local rebuildsUsed = 0

local function reviveUsed(player: Player, revive: number)
	local used = math.max(revivesUsed[player.UserId] or 0, revive)
	revivesUsed[player.UserId] = used
	player:SetAttribute(RespawnProducts.RevivesUsed, used)
end

local function rebuildUsed(rebuild: number)
	rebuildsUsed = math.max(rebuildsUsed, rebuild)
	workspace:SetAttribute(RespawnProducts.RebuildsUsed, rebuildsUsed)
end

local ShopService = {}

function ShopService:onInit() end

function ShopService:onStart()
	local tesla = Store.product(3710270757):grant(function(user)
		-- Bought once, available to everyone: a tesla tower belongs to the base,
		-- not to whoever paid for it, so it is counted on workspace rather than
		-- on a player. Same place the barrack levels live, and it replicates to
		-- every client the same way. Through BarracksService, which keeps the
		-- order they went on in (last in, first out), so a new whole one is
		-- the next taken.
		BarracksService:AddStock("TeslaTowers")
	end)

	

	-- Every drop in the tank sold at the train's best price, paid to whoever
	-- bought it. A consumable: it can be bought again whenever the tank refills.
	Store.product(EMPTY_TANK_PRODUCT):grant(function(user)
		local player = toPlayer(user)
		if not player then
			return
		end

		local payout = TrainService:EmptyTankAtBestPrice(player)
		-- print(("[Shop] %s emptied the tank for $%s"):format(player.Name, tostring(payout)))
	end)

	-- The respawn screen's two ways back, three products each, bought in turn
	-- (RespawnProducts): Revive brings a dead player back while the tank
	-- stands, alone or not; Rebuild puts the oil tank back up once it has
	-- fallen, and brings back the dead. Which way is offered is the client's
	-- call (the tank down means Rebuild); any of them works whenever bought.
	-- Past the third, the screen sells none; one already paid for -- two
	-- players buying the last rebuild at the same moment -- still works,
	-- rather than taking their Robux for nothing. A revive is used only if it
	-- brought its buyer back: one bought as they were brought back for free
	-- leaves their next one where it was.
	for revive, productId in RespawnProducts.Revive do
		Store.product(productId):grant(function(user)
			local player = toPlayer(user)
			if player and GameplayService:RespawnPlayer(player) then
				reviveUsed(player, revive)
			end
		end)
	end

	for rebuild, productId in RespawnProducts.Rebuild do
		Store.product(productId):grant(function(user)
			local player = toPlayer(user)
			if player then
				GameplayService:Rebuild(player)
				rebuildUsed(rebuild)
			end
		end)
	end

	-- Back in the same game: the revives they had used come back with them
	Players.PlayerAdded:Connect(function(player)
		local used = revivesUsed[player.UserId]
		if used then
			player:SetAttribute(RespawnProducts.RevivesUsed, used)
		end
	end)

	-- The train at the station prices its oil again now (the user, 11-20: "a
	-- new developer product ... that resets time on oil price"). The board only
	-- offers it while a train waits; one gone in the moment the purchase took
	-- has nothing to price, and the next train comes with a new price anyway --
	-- granted all the same, so the receipt is not handed back again and again.
	Store.product(NEW_PRICE_PRODUCT):grant(function(user)
		local player = toPlayer(user)
		if player and not TrainService:NewPrice() then
			warn(("[Shop] %s bought a new oil price with no train at the station"):format(player.Name))
		end
	end)

	-- Dollars, bought in the HUD's shop (the user, 12-03: "instead of tickets
	-- i want to buy dollars"): each pack's Amount added to the base's money --
	-- everyone's, as all of it is (DollarsService)
	for _, pack in DollarPacksConfig.Packs do
		Store.product(pack.ProductId):grant(function()
			DollarsService:AddDollars(pack.Amount)
		end)
	end

	Shop.define({
		rotations = {
			main = Shop.static({ "Buyable"}),
		},
		items = {
			Buyable = Shop.item(tesla),
		
		},
	})
end

return ShopService
