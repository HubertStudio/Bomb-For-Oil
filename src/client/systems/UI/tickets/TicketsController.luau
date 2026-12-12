--!nonstrict
-- The player's tickets and friend boost, shown by the new UI's HUD (ReplicatedStorage.UI.Screens.HUD): its
-- wallet reads the Player attributes Cash (here, the tickets) and FriendBoost (a percent, shown only while it's
-- above 0), so this mirrors the saved data into them on this client. The wallet's + opens the Shop on its ticket
-- packs.
--
-- The screens draw the game's money as banknotes (their "cash" art); everywhere here it is tickets instead (the
-- user, 11-22): drawn from the UI's own shapes in each banknote's place (drawTickets) -- the wallet's icon, the
-- shop's three ticket packs, every price on a buy button, the stats -- now, in what is added later (a shop's rows),
-- and wherever code swaps one in (Art.onSwap). Where a ticket picture has been uploaded (ShopConfig.TicketArt),
-- the wallet and the packs show it instead.

local Me = shared("Data")
local Players = shared("Players")
local ShopConfig = shared("ShopConfig")
local drawTickets = shared("drawTickets")

-- Spots with their own tickets: the screen, the path to its image there, its uploaded picture (TicketArt's key),
-- and drawn instead, how many tickets and how thick their outlines (design pixels)
local SPOTS = {
	{ Screen = "HUD", Path = { "Fade", "Root", "Wallet", "Cash", "Icon" }, Art = "Icon", Count = 2, Outline = 1.5 },
	{ Screen = "Shop", Path = { "Fade", "Root", "Store", "Scroll", "Cash", "Cards", "Cash500", "Art", "Item" }, Art = "Icon", Count = 2, Outline = 3 },
	{ Screen = "Shop", Path = { "Fade", "Root", "Store", "Scroll", "Cash", "Cards", "Cash1500", "Art", "Item" }, Art = "Medium", Count = 3, Outline = 3 },
	{ Screen = "Shop", Path = { "Fade", "Root", "Store", "Scroll", "Cash", "Cards", "Cash5000", "Art", "Item" }, Art = "Large", Count = 5, Outline = 3 },
}

local TicketsController = {}

-- An image of the screens' (an ImageLabel or ImageButton) showing banknotes: tickets drawn over it
local function convert(image: Instance)
	if (image:IsA("ImageLabel") or image:IsA("ImageButton")) and drawTickets.isMoney(image:GetAttribute("Art")) then
		drawTickets(image)
	end
end

-- The tickets in place of the banknotes everywhere in the screens
local function showTickets()
	local art = ShopConfig.TicketArt or {}
	local UI = game:GetService("ReplicatedStorage"):WaitForChild("UI")
	local Art = require(UI:WaitForChild("Art"))
	local manager = require(UI:WaitForChild("App")).await()

	-- The spots with their own: an uploaded picture, or their own number of tickets
	for _, spot in SPOTS do
		local node = manager:Get(spot.Screen)
		for _, name in spot.Path do
			node = node and node:FindFirstChild(name)
		end
		if node and node:IsA("ImageLabel") then
			local image = art[spot.Art]
			if image then
				node.Image = image
				node.ScaleType = Enum.ScaleType.Fit
				-- (its Art names the screen's banknotes, which it no longer shows)
				node:SetAttribute("Art", nil)
			else
				drawTickets(node, spot.Count, spot.Outline)
			end
		end
	end

	-- Every other banknote in the screens, and in all that is added to them from now on (a shop's rows, copied
	-- from a template)
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	for _, descendant in playerGui:GetDescendants() do
		convert(descendant)
	end
	playerGui.DescendantAdded:Connect(function(descendant)
		task.defer(convert, descendant)
	end)

	-- Code swapping an image to the banknotes later on gets tickets; to anything else, the tickets go
	Art.onSwap(function(label, name)
		if drawTickets.isMoney(name) then
			drawTickets(label)
		else
			drawTickets.clear(label)
		end
	end)
end

function TicketsController:onInit() end

function TicketsController:onStart()
	local player = Players.LocalPlayer
	Me:observe("Tickets", function(value)
		if typeof(value) == "number" then
			player:SetAttribute("Cash", value)
		end
	end)
	Me:observe("FriendBoost", function(value)
		if typeof(value) == "number" then
			player:SetAttribute("FriendBoost", value)
		end
	end)
	task.spawn(showTickets)
end

return TicketsController
