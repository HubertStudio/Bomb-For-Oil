--!nonstrict
local Shop = shared("Shop")
local Store = shared("Store")
local ShopConfig = shared("ShopConfig")
local Skins = shared("Skins")
local BombVFX = shared("BombVFX")
local TeslaGunConfig = shared("TeslaGunConfig")
local GunsService = shared("GunsService")
local Net = shared("Net")

local skinsNs = Net.Server("Skins")
local selectSkinGunRpc = skinsNs:Rpc("SelectSkinGun")
local equipSkinRpc = skinsNs:Rpc("EquipSkin")
local unequipSkinRpc = skinsNs:Rpc("UnequipSkin")
-- Skins with a Price (configs.Skins) are bought with Tickets, for one gun, here rather than with a product
local buySkinRpc = skinsNs:Rpc("BuySkin")

local vfxNs = Net.Server("BombsVFX")
local selectBombVFXRpc = vfxNs:Rpc("SelectBombVFX")
local equipBombVFXRpc = vfxNs:Rpc("EquipBombVFX")

local ShopService = {}

function ShopService:onInit() end

-- Whether `user` owns the gun `gunId` (in any tier's OwnedGuns)
local function ownsGun(user, gunId: string): boolean
	for _, guns in user:get("OwnedGuns") do
		if table.find(guns, gunId) then
			return true
		end
	end
	return false
end

--[=[
	Gives `user` the skin `skinId` for the gun `gunId` and puts it straight on
	that gun -- any other skin on it taken off in the same write, as EquipSkin
	does -- then on the gun in their hands. The same for a skin bought with Robux
	(its product's grant) or with Tickets (BuySkin).
]=]
local function grantSkin(user, skinId: string, gunId: string)
	if not table.find(user:get("OwnedSkins/" .. skinId), gunId) then
		user:push("OwnedSkins/" .. skinId, gunId)
	end

	user:transaction(function(tx)
		for otherId in Skins do
			if otherId ~= skinId and tx:get("EquippedSkins/" .. otherId) == gunId then
				tx:set("EquippedSkins/" .. otherId, "")
			end
		end
		tx:set("EquippedSkins/" .. skinId, gunId)
	end)

	-- And on the gun in their hands -- deferred, so nothing here can hold up a
	-- purchase being marked delivered
	task.defer(function()
		GunsService:RefreshSkins(user)
	end)
end

function ShopService:onStart()
	local product1 = Store.product(3610125283):grant(function(user)
		user:set("Tickets", user:get("Tickets") + ShopConfig.Tickets.CashPack1.Amount)
	end)

	local product2 = Store.product(3610125322):grant(function(user)
		user:set("Tickets", user:get("Tickets") + ShopConfig.Tickets.CashPack2.Amount)
	end)

	local product3 = Store.product(3610125332):grant(function(user)
		user:set("Tickets", user:get("Tickets") + ShopConfig.Tickets.CashPack3.Amount)
	end)

	-- Robux skins (a ProductId in configs.Skins): one Developer Product each. Not
	-- put on the shop shelf -- they're bought from the Skins UI, for a specific
	-- gun. Ticket skins (a Price) have none: BuySkin sells them.
	for skinId, skin in Skins do
		if not skin.ProductId then
			continue
		end
		Store.product(skin.ProductId):grant(function(user)
			local gunId = user:get("SkinIntent/" .. skinId)

			if not gunId or gunId == "" then
				-- No gun recorded for this purchase. Erroring leaves the receipt
				-- unprocessed, so Roblox delivers it again later instead of the
				-- Robux being spent on nothing.
				error(("no gun recorded for %s"):format(skinId))
			end

			user:set("SkinIntent/" .. skinId, "")

			-- Bought, it goes straight on the gun it was bought for
			grantSkin(user, skinId, gunId)
		end)
	end

	-- A ticket skin bought for one gun. Everything is checked here, none of it
	-- taken from the client: the skin exists and is sold for Tickets, the player
	-- owns the gun, hasn't this skin on it yet, and has the Tickets. Then the
	-- Tickets are taken and the skin given as a Robux one is (grantSkin).
	buySkinRpc:OnRequest(function(user, skinId, gunId)
		if type(user) ~= "table" or type(skinId) ~= "string" or type(gunId) ~= "string" then
			return false
		end
		local skin = Skins[skinId]
		if not skin or type(skin.Price) ~= "number" or skin.ProductId then
			return false
		end
		if not ownsGun(user, gunId) then
			return false
		end
		if table.find(user:get("OwnedSkins/" .. skinId), gunId) then
			return false
		end
		local tickets = user:get("Tickets")
		if type(tickets) ~= "number" or tickets < skin.Price then
			return false
		end

		user:take("Tickets", skin.Price)
		grantSkin(user, skinId, gunId)
		return true
	end)

	-- The client says which gun it's about to buy a skin for, right before the
	-- prompt opens. Checked here: the skin exists, the player owns the gun, and
	-- doesn't already have this skin on it.
	selectSkinGunRpc:OnRequest(function(user, skinId, gunId)
		-- (only a Robux skin: a ticket skin is bought with BuySkin)
		if type(skinId) ~= "string" or not Skins[skinId] or not Skins[skinId].ProductId then
			return false
		end
		if type(gunId) ~= "string" then
			return false
		end

		if not ownsGun(user, gunId) then
			return false
		end

		if table.find(user:get("OwnedSkins/" .. skinId), gunId) then
			return false
		end

		user:set("SkinIntent/" .. skinId, gunId)

		-- Saved now, not at the next autosave: the purchase can finish after a
		-- crash or a rejoin, and the grant needs this to still be there
		user:save()

		return true
	end)

	-- Put an owned skin on a gun
	equipSkinRpc:OnRequest(function(user, skinId, gunId)
		if type(skinId) ~= "string" or not Skins[skinId] then
			return false
		end
		if type(gunId) ~= "string" then
			return false
		end

		-- Only a skin bought for this gun
		if not table.find(user:get("OwnedSkins/" .. skinId), gunId) then
			return false
		end

		-- One write for both halves: taking the gun's old skin off and putting
		-- the new one on either both happen or neither does, so a gun can never
		-- end up wearing two skins
		local equipped = user:transaction(function(tx)
			for otherId in Skins do
				if otherId ~= skinId and tx:get("EquippedSkins/" .. otherId) == gunId then
					tx:set("EquippedSkins/" .. otherId, "")
				end
			end

			tx:set("EquippedSkins/" .. skinId, gunId)
		end)

		-- The guns they have now show it straight away, not at their next spawn:
		-- put on by the server, from what was just saved (GunsService)
		if equipped then
			GunsService:RefreshSkins(user)
		end
		return equipped
	end)

	-- Back to the gun's own look (the Skins UI's Default): whatever skin is on
	-- it comes off, in one write. Nothing to own for that, and nothing it can
	-- give -- it only ever takes a skin off the player's own gun.
	unequipSkinRpc:OnRequest(function(user, gunId)
		if type(user) ~= "table" or type(gunId) ~= "string" then
			return false
		end

		local unequipped = user:transaction(function(tx)
			for skinId in Skins do
				if tx:get("EquippedSkins/" .. skinId) == gunId then
					tx:set("EquippedSkins/" .. skinId, "")
				end
			end
		end)

		if unequipped then
			GunsService:RefreshSkins(user)
		end
		return unequipped
	end)

	-- Bomb VFX: the same flow as skins, for bombs instead of guns. One Developer
	-- Product each, bought from the BombsVFX UI for a specific bomb.
	for vfxId, vfx in BombVFX do
		Store.product(vfx.ProductId):grant(function(user)
			local bombId = user:get("BombVFXIntent/" .. vfxId)

			if not bombId or bombId == "" then
				-- No bomb recorded for this purchase: leave the receipt unprocessed
				-- so Roblox delivers it again, instead of spending the Robux on nothing
				error(("no bomb recorded for %s"):format(vfxId))
			end

			if not table.find(user:get("OwnedBombVFX/" .. vfxId), bombId) then
				user:push("OwnedBombVFX/" .. vfxId, bombId)
			end

			user:set("BombVFXIntent/" .. vfxId, "")
		end)
	end

	-- Which bomb the client is about to buy a VFX for. Checked: the VFX exists,
	-- the player owns the bomb, and it doesn't already have this VFX.
	selectBombVFXRpc:OnRequest(function(user, vfxId, bombId)
		if type(vfxId) ~= "string" or not BombVFX[vfxId] then
			return false
		end
		if type(bombId) ~= "string" then
			return false
		end

		if not table.find(user:get("OwnedBombs"), bombId) then
			return false
		end

		if table.find(user:get("OwnedBombVFX/" .. vfxId), bombId) then
			return false
		end

		user:set("BombVFXIntent/" .. vfxId, bombId)

		-- Saved now: the purchase can finish after a crash or a rejoin
		user:save()

		return true
	end)

	-- Put an owned VFX on a bomb. A bomb wears one VFX at a time, so any other
	-- VFX on it comes off in the same write.
	equipBombVFXRpc:OnRequest(function(user, vfxId, bombId)
		if type(vfxId) ~= "string" or not BombVFX[vfxId] then
			return false
		end
		if type(bombId) ~= "string" then
			return false
		end

		if not table.find(user:get("OwnedBombVFX/" .. vfxId), bombId) then
			return false
		end

		return user:transaction(function(tx)
			for otherId in BombVFX do
				if otherId ~= vfxId and tx:get("EquippedBombVFX/" .. otherId) == bombId then
					tx:set("EquippedBombVFX/" .. otherId, "")
				end
			end

			tx:set("EquippedBombVFX/" .. vfxId, bombId)
		end)
	end)

	-- The Tesla gun: a Game Pass, bought from the Tesla panel. Owned -- bought
	-- just now, or found owned when the player joins -- it is saved as TeslaGun
	-- on their data, which the gameplay place hands the gun out by
	-- (TeslaGunService). Checked again on every join, so a pass bought anywhere
	-- else still counts.
	if TeslaGunConfig.GamePassId then
		Store.gamepass(TeslaGunConfig.GamePassId):onOwned(function(user)
			if user:get("TeslaGun") ~= true then
				user:set("TeslaGun", true)
			end
		end)
	else
		warn("[Shop] TeslaGunConfig.GamePassId is not set: the Tesla gun cannot be bought yet")
	end

	Shop.define({
		rotations = {
			main = Shop.static({ "cashpack1", "cashpack2", "cashpack3" }),
		},
		items = {
			cashpack1 = Shop.item(product1),
			cashpack2 = Shop.item(product2),
			cashpack3 = Shop.item(product3),
		},
	})
end

return ShopService
