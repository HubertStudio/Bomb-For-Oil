--!nonstrict
-- The bombs shop, in the new UI's Bombs screen (ReplicatedStorage.UI.Screens.Bombs) instead of the old Hud.Bombs
-- frame: a row per bomb with its 3D model, its damage (Power) and cooldown (ReloadTime), and its price, EQUIP or
-- EQUIPPED. The BombPrompt by the shop opens it and the podium shows the clone holding the bomb (gearShop);
-- buying and equipping go through the Bombs RPCs as before. Pressing a bomb's picture shows it in the clone's
-- hands without equipping it (the old Inspect).
--
-- Premium bombs (IsPremium on their Tool, the catalog's Premium) come first (gearShop.sorted), on rows of gold with a
-- shining frame, PREMIUM over their names (GearPanel): each is sold by a game pass of its own (its Id
-- attribute), so its row shows the pass's Robux price,
-- read from Roblox, on a gold button by the Robux icon (GearPanel), which opens the pass's purchase prompt. Once
-- the pass is theirs the server puts the bomb in their OwnedBombs (BombsService), and its row shows EQUIP.
--
-- Each row's small top label is the bomb's rarity in its colour (its Tool's Rarity attribute, RarityConfig), or
-- BOMB while it has none; the list goes premium first, then Common to Mythic, then cheapest first (gearShop.order).

local Bombs = shared("Bombs")
local Me = shared("Data")
local Meteor = shared("Meteor")
local itemViewport = shared("itemViewport")
local gearShop = shared("gearShop")
local Net = shared("Net")
local Store = shared("Store")
local MarketplaceService = game:GetService("MarketplaceService")

local ns = Net.Client("Bombs")
local buyBombRpc = ns:Rpc("BuyBomb")
local equipBombRpc = ns:Rpc("EquipBomb")

-- PREMIUM over a premium bomb's name, and the glow behind it, in the UI's gold (Draw.Colors.Gold)
local PREMIUM_COLOR = Color3.fromRGB(246, 200, 100)

-- Each premium bomb's pass price, as its button shows it: false while it's being read, then the price in Robux
-- ("?" when Roblox wouldn't say)
local passPrices: { [string]: string | boolean } = {}

local function hold(bombId: string?)
	if bombId then
		Meteor:Fire("EquipToolOnClone", bombId)
	end
end

local shop

-- Reads each premium bomb's pass price from Roblox (changing it on the Creator Dashboard changes the button), and
-- shows it as it comes in
local function fetchPassPrices()
	for bombId, bomb in Bombs do
		if bomb.Premium and bomb.PassId and passPrices[bombId] == nil then
			passPrices[bombId] = false
			task.spawn(function()
				local ok, info = pcall(function()
					return MarketplaceService:GetProductInfo(bomb.PassId, Enum.InfoType.GamePass)
				end)
				passPrices[bombId] = if ok and info and info.PriceInRobux then tostring(info.PriceInRobux) else "?"
				shop:refresh()
			end)
		end
	end
end

shop = gearShop.new({
	Screen = "Bombs",
	PromptTag = "BombPrompt",
	Kind = "Bomb",
	PromptEvents = "Bombs",
	-- The HUD play bar's BOMBS shows its up-arrow while there's a bomb the player can afford and doesn't own
	Badge = "Bombs",
	-- Room for a big bomb held up over the head
	Headroom = 2.2,
	Items = function()
		local items = {}
		for _, entry in gearShop.sorted(Bombs) do
			local bomb = entry.Entry
			table.insert(items, {
				Id = entry.Id,
				Name = bomb.Name or entry.Id,
				Damage = gearShop.number(bomb.Power),
				Cooldown = gearShop.number(bomb.ReloadTime),
				-- (none on a premium bomb: it isn't sold for tickets)
				Price = bomb.Price,
				Robux = if bomb.Premium then true else nil,
				PassId = bomb.PassId,
				Label = if bomb.Premium then "Premium" else nil,
				Color = if bomb.Premium then PREMIUM_COLOR else nil,
				-- Its row gold, with a light running round its frame (GearPanel's premiumRow)
				Premium = if bomb.Premium then true else nil,
				Rarity = bomb.Rarity,
			})
		end
		return gearShop.order(items, true)
	end,
	Source = {
		owns = function(item)
			return gearShop.has(Me:get("OwnedBombs"), item.Id)
		end,
		equipped = function(item)
			return Me:get("EquippedBomb") == item.Id
		end,
		money = function()
			return Me:get("Tickets")
		end,
		-- A premium bomb's button: its pass's price once read; "-" with no pass to sell it
		price = function(item)
			if not item.PassId then
				return "-"
			end
			local price = passPrices[item.Id]
			return if type(price) == "string" then price else nil
		end,
		buy = function(item)
			if item.Robux then
				if item.PassId then
					Store:promptGamepass(item.PassId)
				else
					warn(("[Bombs] %s is premium but has no game pass id in its Id attribute"):format(item.Id))
				end
				return
			end
			gearShop.request(buyBombRpc, nil, item.Id)
		end,
		equip = function(item)
			gearShop.request(equipBombRpc, function()
				hold(item.Id)
			end, item.Id)
		end,
		inspect = function(item)
			hold(item.Id)
		end,
		preview = function(row, item)
			-- itemViewport draws into the row's "Icon" image, turning while the mouse is over the row.
			gearShop.iconOf(row)
			itemViewport.bomb(row, item.Id)
		end,
	},
	OnOpen = function()
		hold(Me:get("EquippedBomb"))
	end,
	OnClose = function()
		Meteor:Fire("UnequipToolOnClone")
	end,
})

local BombsController = {}

function BombsController:onInit()
	shop:init()
end

function BombsController:onStart()
	shop:start()
	fetchPassPrices()
	for _, key in { "OwnedBombs", "EquippedBomb", "Tickets" } do
		Me:observe(key, function()
			shop:refresh()
		end)
	end
end

return BombsController
