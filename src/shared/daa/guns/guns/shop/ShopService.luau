--!nonstrict
local Shop = shared("Shop")
local Store = shared("Store")
local ShopConfig = shared("ShopConfig")

local ShopService = {}

function ShopService:onInit() end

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
