--!nonstrict
-- The totems shop, in the new UI's Totems screen (ReplicatedStorage.UI.Screens.Totems) instead of the old
-- Hud.Totems frame: a row per totem with its 3D model, what it gives once placed -- its buffs, from TotemConfig, in
-- place of the screen's power and cooldown (the user, 11-22: "it should write the buff that each totem gives") --
-- and its price, EQUIP or EQUIPPED. The TotemPrompt opens it; the podium shows the totem in place of the clone
-- (gearShop). Buying and equipping go through the Totems RPCs as before. Pressing a totem's picture puts it on the
-- podium without equipping it (the old Inspect).
--
-- Premium totems (IsPremium on their Tool, the catalog's Premium), as the premium bombs and guns are: first
-- (gearShop.sorted), on rows of gold with a shining frame, PREMIUM over their names (GearPanel), each sold by a game
-- pass of its own (its Id attribute) -- its Robux price, read from Roblox, on a gold button by the Robux icon that
-- opens the pass's purchase prompt. Once the pass is theirs the server puts the totem in their OwnedTotems
-- (TotemsService), and its row shows EQUIP.
-- The list goes premium first, then cheapest first (gearShop.order, the user, 12-04).

local Totems = shared("Totems")
local Me = shared("Data")
local Meteor = shared("Meteor")
local itemViewport = shared("itemViewport")
local gearShop = shared("gearShop")
local Net = shared("Net")
local Store = shared("Store")
local MarketplaceService = game:GetService("MarketplaceService")

local ns = Net.Client("Totems")
local buyTotemRpc = ns:Rpc("BuyTotem")
local equipTotemRpc = ns:Rpc("EquipTotem")

-- PREMIUM over a premium totem's name, and the glow behind it, in the UI's gold (Draw.Colors.Gold)
local PREMIUM_COLOR = Color3.fromRGB(246, 200, 100)

-- Each premium totem's pass price, as its button shows it: false while it's being read, then the price in Robux
-- ("?" when Roblox wouldn't say)
local passPrices: { [string]: string | boolean } = {}

-- What each totem gives once placed (the gameplay place's TotemConfig, the same file here: percents that add), and
-- how each buff reads on a row, in this order: its word, its icon (the screens' Art) and the icon's tint
local TotemConfig = shared("TotemConfig")
local BUFFS = {
	{ Key = "Dollars", Label = "Dollars", Icon = "g_bag", Color = Color3.fromRGB(120, 220, 110) },
	{ Key = "Bones", Label = "Bones", Icon = "ic_bones", Color = Color3.new(1, 1, 1) }, -- (the bone's own colours)
	{ Key = "Petrol", Label = "Petrol", Icon = "derrick", Color = Color3.new(1, 1, 1) },
	{ Key = "CriticalChance", Label = "Critical", Icon = "g_star", Color = Color3.fromRGB(255, 214, 90) },
	{ Key = "Defences", Label = "Defences", Icon = "ic_shield", Color = Color3.new(1, 1, 1) },
}

-- 2 -> "+2%", 2.5 -> "+2.5%"
local function percent(amount: number): string
	return "+" .. string.gsub(string.format("%.1f", amount), "%.0$", "") .. "%"
end

-- The buffs totem `totemId` gives, as its row shows them in its two stat slots (GearPanel's Stats): none for one
-- TotemConfig doesn't know
local function buffsOf(totemId: string)
	local buffs = TotemConfig[totemId]
	local stats = {}
	for _, buff in BUFFS do
		local amount = type(buffs) == "table" and buffs[buff.Key]
		if type(amount) == "number" and amount ~= 0 then
			table.insert(stats, { Label = buff.Label, Value = percent(amount), Icon = buff.Icon, Color = buff.Color })
		end
	end
	return stats
end

-- The totem on the podium (nothing for "")
local function show(totemId: string?)
	if totemId and totemId ~= "" then
		Meteor:Fire("ShowTotemOnPodium", totemId)
	end
end

-- The shop's rows, in the list's order
local function items()
	local items = {}
	for _, entry in gearShop.sorted(Totems) do
		local totem = entry.Entry
		table.insert(items, {
			Id = entry.Id,
			Name = totem.Name or entry.Id,
			-- What it gives once placed, in place of power and cooldown
			Stats = buffsOf(entry.Id),
			-- (none on a premium totem: it isn't sold for tickets)
			Price = totem.Price,
			-- A premium totem: its pass's Robux price on a gold button, PREMIUM over its name, its row gold with
			-- a shining frame (GearPanel)
			Robux = if totem.Premium then true else nil,
			PassId = totem.PassId,
			Label = if totem.Premium then "Premium" else nil,
			Color = if totem.Premium then PREMIUM_COLOR else nil,
			Premium = if totem.Premium then true else nil,
		})
	end
	return gearShop.order(items)
end

-- The totem the podium shows when the shop opens: the equipped one; with none equipped (a new player's, Schema),
-- the first one owned in the list's order, else the list's first row. The Totems shop always shows a totem, never
-- the player (Axel, 12-04).
local function openingTotem(): string?
	local equipped = Me:get("EquippedTotem")
	if equipped and equipped ~= "" then
		return equipped
	end
	local rows = items()
	for _, item in rows do
		if gearShop.has(Me:get("OwnedTotems"), item.Id) then
			return item.Id
		end
	end
	return rows[1] and rows[1].Id
end

local shop = gearShop.new({
	Screen = "Totems",
	PromptTag = "TotemPrompt",
	Kind = "Totem",
	Items = items,
	Source = {
		owns = function(item)
			return gearShop.has(Me:get("OwnedTotems"), item.Id)
		end,
		equipped = function(item)
			return Me:get("EquippedTotem") == item.Id
		end,
		money = function()
			return Me:get("Tickets")
		end,
		-- A premium totem's button: its pass's price once read; "-" with no pass to sell it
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
					warn(("[Totems] %s is premium but has no game pass id in its Id attribute"):format(item.Id))
				end
				return
			end
			gearShop.request(buyTotemRpc, nil, item.Id)
		end,
		equip = function(item)
			gearShop.request(equipTotemRpc, function()
				show(item.Id)
			end, item.Id)
		end,
		inspect = function(item)
			show(item.Id)
		end,
		preview = function(row, item)
			-- itemViewport draws into the row's "Icon" image, turning while the mouse is over the row.
			gearShop.iconOf(row)
			itemViewport.totem(row, item.Id)
		end,
	},
	OnOpen = function()
		show(openingTotem())
	end,
	OnClose = function()
		Meteor:Fire("HideTotemOnPodium")
	end,
})

-- Reads each premium totem's pass price from Roblox (changing it on the Creator Dashboard changes the button), and
-- shows it as it comes in
local function fetchPassPrices()
	for totemId, totem in Totems do
		if totem.Premium and totem.PassId and passPrices[totemId] == nil then
			passPrices[totemId] = false
			task.spawn(function()
				local ok, info = pcall(function()
					return MarketplaceService:GetProductInfo(totem.PassId, Enum.InfoType.GamePass)
				end)
				passPrices[totemId] = if ok and info and info.PriceInRobux then tostring(info.PriceInRobux) else "?"
				shop:refresh()
			end)
		end
	end
end

local TotemsController = {}

function TotemsController:onInit()
	shop:init()
end

function TotemsController:onStart()
	shop:start()
	fetchPassPrices()
	for _, key in { "OwnedTotems", "EquippedTotem", "Tickets" } do
		Me:observe(key, function()
			shop:refresh()
		end)
	end
end

return TotemsController
