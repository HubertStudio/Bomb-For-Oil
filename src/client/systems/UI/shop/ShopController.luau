--!nonstrict
-- What the new UI's Shop (ReplicatedStorage.UI.Screens.Shop) sells in this game: its three ticket cards are the
-- ticket packs in ShopConfig.Tickets (granted by ShopService on the server), its Tesla Gun card is the game pass
-- in TeslaGunConfig (also sold at the Tesla stand), and the game passes in ShopConfig.Gamepasses follow it, each
-- on a card the Shop makes for it. The Shop reads their Robux prices from Roblox and works out how much better
-- value the bigger packs are.

local ShopConfig = shared("ShopConfig")
local TeslaGunConfig = shared("TeslaGunConfig")

-- The Shop's ticket cards, smallest first, and the packs they sell.
local CARDS = {
	{ Card = "Cash500", Pack = "CashPack1" },
	{ Card = "Cash1500", Pack = "CashPack2" },
	{ Card = "Cash5000", Pack = "CashPack3" },
}

local ShopController = {}

function ShopController:onInit() end

function ShopController:onStart()
	local UI = game:GetService("ReplicatedStorage"):WaitForChild("UI")
	require(UI:WaitForChild("App")).await()
	local Shop = require(UI.Screens:WaitForChild("Shop"))

	local products = {}
	for _, entry in CARDS do
		local pack = ShopConfig.Tickets[entry.Pack]
		if pack then
			products[entry.Card] = { Id = pack.ProductId, Amount = pack.Amount }
		end
	end
	-- The Tesla gun on the screen's own card, made the banner across the top of the passes, then the rest in order
	local passes = {
		{
			Card = "TeslaGun",
			Id = TeslaGunConfig.GamePassId,
			Featured = true,
			Description = TeslaGunConfig.Description,
			Icon = TeslaGunConfig.Icon,
			Color = TeslaGunConfig.Color,
		},
	}
	for _, pass in ShopConfig.Gamepasses or {} do
		table.insert(passes, {
			Card = pass.Card,
			Title = pass.Title,
			Tagline = pass.Tagline,
			Icon = pass.Icon,
			Color = pass.Color,
			Id = pass.PassId,
		})
	end
	Shop.configure({
		Products = products,
		Passes = passes,
	})
end

return ShopController
