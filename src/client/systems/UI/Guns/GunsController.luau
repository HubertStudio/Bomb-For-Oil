--!nonstrict
-- The guns shop, in the new UI's Weapons screen (ReplicatedStorage.UI.Screens.Weapons) instead of the old
-- Hud.Guns frame: five tier slots (T1 to T5), a row per gun with its 3D model wearing the player's skin for it,
-- its damage (Power), reload time and fire rate (shots a second, from the catalog's shots a minute; the user, 12-08),
-- and its price, EQUIP or EQUIPPED. One gun is equipped per tier.
-- The tier slots are drawn as the gameplay hotbar's: each always shows the gun equipped for its tier, in the
-- player's skin for it (drawTierSlots); pressing one shows that tier's guns, and its gun does the hotbar's equip
-- turn (itemViewport.flourish).
-- The GunPrompt by the shop opens it and the podium shows the clone holding the gun (gearShop); buying and
-- equipping go through the Guns RPCs as before. Pressing a gun's picture shows it in the clone's hands without
-- equipping it (the old Inspect).
-- Each owned gun's row has a SKINS button: the window turns to that gun's skins (Weapons.showSkins), one row per
-- skin with the gun wearing it, its price, EQUIP or EQUIPPED, and Default for the gun as it comes. A skin with a Price
-- (configs.Skins) is bought with Tickets (BuySkin, the ticket icon and grey button as for guns); one with a ProductId
-- with Robux (SelectSkinGun then its product). Equipping goes through the game's Skins RPCs.
-- Premium guns (IsPremium on their Tool, the catalog's Premium), as the premium bombs are (BombsController): first in
-- their tier (gearShop.sorted), on rows of gold with a shining frame, PREMIUM over their names (GearPanel),
-- each sold by a game pass of its own (its Id attribute) -- its Robux price, read from Roblox, on a gold button by
-- the Robux icon that opens the pass's purchase prompt. Once the pass is theirs the server puts the gun in their
-- OwnedGuns (GunsService), and its row shows EQUIP. A premium gun of Tier 5 is under the Tier V lock with the rest.

local Guns = shared("Guns")
local Me = shared("Data")
local Meteor = shared("Meteor")
local itemViewport = shared("itemViewport")
local equippedSkin = shared("equippedSkin")
local gearShop = shared("gearShop")
local Net = shared("Net")

local ns = Net.Client("Guns")
local buyGunRpc = ns:Rpc("BuyGun")
local equipGunRpc = ns:Rpc("EquipGun")

-- Skins (the game's skin system, as its SkinsController uses it): each skin is bought for one gun with Robux (a
-- Developer Product), after telling the server which gun (SelectSkinGun); EquipSkin puts an owned skin on its gun
-- and UnequipSkin takes it off (the gun as it comes, "Default").
local Skins = shared("Skins")
local Store = shared("Store")
local skinsNs = Net.Client("Skins")
local selectSkinGunRpc = skinsNs:Rpc("SelectSkinGun")
local equipSkinRpc = skinsNs:Rpc("EquipSkin")
local unequipSkinRpc = skinsNs:Rpc("UnequipSkin")
local buySkinRpc = skinsNs:Rpc("BuySkin")
local MarketplaceService = game:GetService("MarketplaceService")

-- The shop's tabs, in order. The Premium Tesla gun isn't sold here: its stand sells it (TeslaController).
local TIERS = { "T1", "T2", "T3", "T4", "T5" }

-- Tier 5 is the Tier V Pass's (the user, 11-22): without it its slot shows a padlock instead of its gun, and its
-- guns are all under a lock, none of their buttons showing -- a big padlock with the pass's Robux price under it --
-- a press anywhere on it offering the pass (GearPanel). Who owns it is the server's word, a Player attribute
-- (GunTierPassService); the server refuses the tier's guns without it all the same, and keeps its gun out of the
-- hotbar (GunsService).
local GunTierPassConfig = shared("GunTierPassConfig")
local Players = game:GetService("Players")
local passPrice = nil -- the pass's Robux price, once read
-- What the locked Tier 5 says over its padlock
local LOCKED_TITLE = "Buy Tier 5"

local function ownsTierPass(): boolean
	return Players.LocalPlayer:GetAttribute(GunTierPassConfig.Attribute) == true
end

-- Whether the shop's tier `index` is the pass's, and the player hasn't the pass
local function tierLocked(index: number): boolean
	return TIERS[index] == GunTierPassConfig.Tier and not ownsTierPass()
end

-- PREMIUM over a premium gun's name, and the glow behind it, in the UI's gold (Draw.Colors.Gold)
local PREMIUM_COLOR = Color3.fromRGB(246, 200, 100)

-- Each premium gun's pass price, as its button shows it: false while it's being read, then the price in Robux ("?"
-- when Roblox wouldn't say)
local gunPassPrices: { [string]: string | boolean } = {}

local function tierList(key: string, data: string)
	local all = Me:get(data)
	return if type(all) == "table" then all[key] else nil
end

-- The gun in the clone's hands, wearing the player's skin for it.
local function hold(gunId: string?)
	if gunId then
		Meteor:Fire("EquipToolOnClone", gunId, equippedSkin(gunId))
	end
end

local rows = {} -- gun id -> its row, to redraw when skins change

-------------------------------------------------------------------------------- skins

local Weapons -- the Weapons screen module (onStart)
local skinGun = nil -- the gun whose skins the skins page shows
local skinPrices = {} -- skin id -> its Robux price, once fetched
local buying = nil -- { skinId, gunId, productId } while a skin's purchase is in flight

-- The skins page's rows: the gun as it comes, then each skin, Common to Mythic (its Rarity in configs.Skins, shown
-- as its row's label in its colour; SKIN while it has none), then in their number order (gearShop.order: their
-- Robux prices aren't known yet when the page opens)
local function skinItems()
	local items = {}
	local ids = {}
	for id in Skins do
		table.insert(ids, id)
	end
	table.sort(ids, function(a, b)
		return (tonumber(string.match(a, "%d+")) or 0) < (tonumber(string.match(b, "%d+")) or 0)
	end)
	for _, id in ids do
		local rarity = Skins[id].Rarity
		local price = Skins[id].Price -- Tickets; none for a Robux skin
		table.insert(items, {
			Id = id,
			Name = Skins[id].Title or id,
			Label = if rarity then nil else "Skin",
			Rarity = rarity,
			Price = price,
			Robux = if price then nil else true,
		})
	end
	gearShop.order(items, true)
	table.insert(items, 1, { Id = "Default", Name = "Default", Label = "Original", Price = 0 })
	return items
end

local function ownsSkin(skinId: string, gunId: string): boolean
	local owned = Me:get("OwnedSkins")
	return type(owned) == "table" and type(owned[skinId]) == "table" and table.find(owned[skinId], gunId) ~= nil
end

-- Each skin's Robux price, read from its product (as the game's skins shop does): changing it on the Creator
-- Dashboard changes the button
local function fetchPrices()
	for id, skin in Skins do
		if skinPrices[id] == nil and skin.ProductId then
			skinPrices[id] = false -- asked
			task.spawn(function()
				local ok, info = pcall(function()
					return MarketplaceService:GetProductInfo(skin.ProductId, Enum.InfoType.Product)
				end)
				skinPrices[id] = if ok and info and info.PriceInRobux then tostring(info.PriceInRobux) else "?"
				if Weapons and Weapons.SkinsPanel then
					Weapons.SkinsPanel:Refresh()
				end
			end)
		end
	end
end

local skinSource = {
	owns = function(item)
		return item.Id == "Default" or (skinGun ~= nil and ownsSkin(item.Id, skinGun))
	end,
	equipped = function(item)
		local on = skinGun and equippedSkin(skinGun)
		return if item.Id == "Default" then on == nil else on == item.Id
	end,
	-- (for the ticket skins: their buttons grey when the Tickets aren't enough)
	money = function()
		return Me:get("Tickets")
	end,
	price = function(item)
		local price = skinPrices[item.Id]
		return if type(price) == "string" then price else nil
	end,
	buy = function(item)
		local gunId, skin = skinGun, Skins[item.Id]
		if not gunId or not skin then
			return
		end
		-- A ticket skin: bought outright, checked and paid on the server, then the clone wears it
		if not item.Robux then
			gearShop.request(buySkinRpc, function()
				if skinGun == gunId then
					Meteor:Fire("EquipToolOnClone", gunId, item.Id)
				end
			end, item.Id, gunId)
			return
		end
		-- The server is told which gun first: the purchase itself only carries who paid
		selectSkinGunRpc
			:Request(item.Id, gunId)
			:andThen(function(ok)
				if ok then
					buying = { skinId = item.Id, gunId = gunId, productId = skin.ProductId }
					Store:promptProduct(skin.ProductId)
				else
					warn("[Skins] purchase refused for", item.Id, gunId)
				end
			end)
			:catch(function(err)
				warn("[Skins] SelectSkinGun failed:", err)
			end)
	end,
	equip = function(item)
		local gunId = skinGun
		if not gunId then
			return
		end
		local rpc, args = equipSkinRpc, { item.Id, gunId }
		if item.Id == "Default" then
			rpc, args = unequipSkinRpc, { gunId }
		end
		rpc:Request(table.unpack(args))
			:andThen(function(ok)
				if ok then
					Meteor:Fire("EquipToolOnClone", gunId, if item.Id == "Default" then nil else item.Id)
				end
			end)
			:catch(function(err)
				warn("[Skins] equip failed:", err)
			end)
	end,
	-- Pressing a skin's picture: the clone holds the gun wearing it, only to look at
	inspect = function(item)
		if skinGun then
			Meteor:Fire("EquipToolOnClone", skinGun, if item.Id == "Default" then nil else item.Id)
		end
	end,
	preview = function(row, item)
		gearShop.iconOf(row)
		if skinGun then
			itemViewport.skin(row, skinGun, if item.Id == "Default" then nil else item.Id)
		end
	end,
}

-- A gun row's SKINS button: the window turns to that gun's skins, the clone holding it as the player has it
local function openSkins(item)
	skinGun = item.Id
	fetchPrices()
	Weapons.SkinsPanel:Load({ Kind = "Skin", Items = skinItems(), Source = skinSource })
	Weapons.showSkins(item.Name)
	hold(item.Id)
end

local shop
shop = gearShop.new({
	Screen = "Weapons",
	PromptTag = "GunPrompt",
	Kind = "Weapon",
	PromptEvents = "Guns",
	Badge = "Weapons",
	-- The podium's lights on the gun, not the player holding it (Axel, 12-04: the player was lit, the gun dark):
	-- the key comes from lower in front, so the raised arm doesn't shade the gun, in a narrower beam, and
	-- without shadows; the glows sit just above and below the gun (gearShop LIGHTS for the rest)
	HeldLights = {
		Key = { Side = 1.5, Up = 2.5, Front = 6, Angle = 40, Shadows = false },
		Top = { Up = 3 },
		Base = { Up = -2.5 },
	},
	Tiers = nil, -- the Weapons screen's own (set in onStart)
	Items = function()
		local items = {}
		for t, key in TIERS do
			for _, entry in gearShop.sorted(Guns[key] or {}) do
				local gun = entry.Entry
				-- (the catalog's FireRate is the gun's rateOfFire, shots a minute; the row's FIRE RATE is a second's)
				local perMinute = gearShop.number(gun.FireRate)
				table.insert(items, {
					Id = entry.Id,
					Name = gun.Name or entry.Id,
					Damage = gearShop.number(gun.Power),
					Cooldown = gearShop.number(gun.ReloadTime),
					FireRate = if perMinute and perMinute > 0 then perMinute / 60 else nil,
					-- (none on a premium gun: it isn't sold for tickets)
					Price = gun.Price,
					Tier = t,
					TierKey = key,
					-- A premium gun: its pass's Robux price on a gold button, PREMIUM over its name, its row gold with
					-- a shining frame (GearPanel)
					Robux = if gun.Premium then true else nil,
					PassId = gun.PassId,
					Label = if gun.Premium then "Premium" else nil,
					Color = if gun.Premium then PREMIUM_COLOR else nil,
					Premium = if gun.Premium then true else nil,
				})
			end
		end
		return items
	end,
	Source = {
		owns = function(item)
			return gearShop.has(tierList(item.TierKey, "OwnedGuns"), item.Id)
		end,
		equipped = function(item)
			return tierList(item.TierKey, "EquippedGuns") == item.Id
		end,
		money = function()
			return Me:get("Tickets")
		end,
		-- A premium gun's button: its pass's price once read; "-" with no pass to sell it
		price = function(item)
			if not item.PassId then
				return "-"
			end
			local price = gunPassPrices[item.Id]
			return if type(price) == "string" then price else nil
		end,
		buy = function(item)
			if item.Robux then
				if item.PassId then
					Store:promptGamepass(item.PassId)
				else
					warn(("[Guns] %s is premium but has no game pass id in its Id attribute"):format(item.Id))
				end
				return
			end
			gearShop.request(buyGunRpc, nil, item.Id)
		end,
		equip = function(item)
			gearShop.request(equipGunRpc, function()
				hold(item.Id)
			end, item.Id)
		end,
		inspect = function(item)
			hold(item.Id)
		end,
		customize = function(item)
			openSkins(item)
		end,
		locked = function(index)
			if not tierLocked(index) then
				return nil
			end
			-- (on the gold button under the lock's padlock: the pass's price by the Robux icon, once read; over the
			-- padlock, centred, BUY TIER 5 -- the user, 12-04 -- the whole lock a button offering the pass: unlock)
			return { Call = passPrice or "UNLOCK", Robux = passPrice ~= nil, Title = LOCKED_TITLE }
		end,
		unlock = function(index)
			if tierLocked(index) then
				MarketplaceService:PromptGamePassPurchase(Players.LocalPlayer, GunTierPassConfig.PassId)
			end
		end,
		tier = function(index)
			hold(tierList(TIERS[index], "EquippedGuns"))
			-- Its slot's gun turns once round, as the hotbar's does when taken up
			local slot = Weapons and Weapons.tierSlot(index)
			if slot then
				itemViewport.flourish(slot)
			end
		end,
		preview = function(row, item)
			-- itemViewport draws into the row's "Icon" image, turning while the mouse is over the row.
			gearShop.iconOf(row)
			rows[item.Id] = row
			local skin = equippedSkin(item.Id) or ""
			row:SetAttribute("ShownSkin", skin)
			itemViewport.skin(row, item.Id, if skin ~= "" then skin else nil)
		end,
	},
	OnOpen = function(panel)
		hold(tierList(TIERS[panel.Tier or 1], "EquippedGuns"))
	end,
	OnClose = function()
		Meteor:Fire("UnequipToolOnClone")
	end,
})

local tierShown = {} -- tier index -> what its slot shows ("<gun>|<skin>", "" for nothing), to redraw only changes

-- Each tier slot's gun: the one equipped for that tier, wearing the player's skin for it, or nothing while none is
-- -- or while the tier is locked, its padlock alone in the slot (GearPanel) (Weapons.tierSlot). Redrawn only where
-- that changed.
local function drawTierSlots()
	if not (Weapons and Weapons.tierSlot) then
		return
	end
	for t, key in TIERS do
		local slot = Weapons.tierSlot(t)
		if slot then
			local gunId = tierList(key, "EquippedGuns")
			local skin = equippedSkin(gunId)
			local shown = if type(gunId) == "string" and not tierLocked(t) then gunId .. "|" .. (skin or "") else ""
			if tierShown[t] ~= shown then
				tierShown[t] = shown
				if shown ~= "" then
					itemViewport.skin(slot, gunId, skin)
				else
					itemViewport.clear(slot)
				end
			end
		end
	end
end

-- Each row's gun wearing the player's skin for it: redrawn only where that changed.
local function drawSkins()
	for gunId, row in rows do
		local skin = equippedSkin(gunId) or ""
		if row.Parent and row:GetAttribute("ShownSkin") ~= skin then
			row:SetAttribute("ShownSkin", skin)
			itemViewport.skin(row, gunId, if skin ~= "" then skin else nil)
		end
	end
end

-- Reads each premium gun's pass price from Roblox (changing it on the Creator Dashboard changes the button), and
-- shows it as it comes in
local function fetchGunPassPrices()
	for _, key in TIERS do
		for gunId, gun in Guns[key] or {} do
			if gun.Premium and gun.PassId and gunPassPrices[gunId] == nil then
				gunPassPrices[gunId] = false
				task.spawn(function()
					local ok, info = pcall(function()
						return MarketplaceService:GetProductInfo(gun.PassId, Enum.InfoType.GamePass)
					end)
					gunPassPrices[gunId] = if ok and info and info.PriceInRobux then tostring(info.PriceInRobux) else "?"
					shop:refresh()
				end)
			end
		end
	end
end

local GunsController = {}

function GunsController:onInit()
	shop:init()
end

function GunsController:onStart()
	Weapons = require(game:GetService("ReplicatedStorage"):WaitForChild("UI").Screens:WaitForChild("Weapons"))
	shop._def.Tiers = Weapons.Tiers
	shop:start()
	fetchGunPassPrices()
	drawTierSlots()
	for _, key in { "OwnedGuns", "EquippedGuns", "Tickets" } do
		Me:observe(key, function()
			shop:refresh()
			drawTierSlots()
			if key == "Tickets" and Weapons.SkinsPanel then
				Weapons.SkinsPanel:Refresh()
			end
		end)
	end
	for _, key in { "OwnedSkins", "EquippedSkins" } do
		Me:observe(key, function()
			drawSkins()
			drawTierSlots()
			if Weapons.SkinsPanel then
				Weapons.SkinsPanel:Refresh()
			end
		end)
	end
	-- The Tier V Pass: Tier 5 unlocks the moment the server has it as theirs (bought here, say) -- its guns, and its
	-- slot's gun -- and the lock's button shows its price once read
	Players.LocalPlayer:GetAttributeChangedSignal(GunTierPassConfig.Attribute):Connect(function()
		shop:refresh()
		drawTierSlots()
	end)
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(GunTierPassConfig.PassId, Enum.InfoType.GamePass)
		end)
		if ok and type(info) == "table" and typeof(info.PriceInRobux) == "number" then
			passPrice = tostring(info.PriceInRobux)
			shop:refresh()
		end
	end)
	-- BACK from a gun's skins: the guns again, the clone holding that gun as the player now has it
	Weapons.onBack = function()
		local gunId = skinGun
		skinGun = nil
		hold(gunId)
	end
	-- A skin just bought is put on by the server: the clone wears it too, if that gun's skins are still showing
	Store:observeFlow(function(state, info)
		if not buying or info.productId ~= buying.productId then
			return
		end
		if state == "success" then
			if skinGun == buying.gunId then
				Meteor:Fire("EquipToolOnClone", buying.gunId, buying.skinId)
			end
			buying = nil
		elseif state == "declined" or state == "failed" then
			buying = nil
		end
	end)
end

return GunsController
