return {
	-- Amount at ~600 Tickets an hour of play: Small ~40 min, bigger packs a
	-- bulk bonus (balance/lobby_balance.py). Price is what the shop shows --
	-- the real one is set on each Developer Product in the Creator Dashboard.
	["Tickets"] = {
		["CashPack1"] = {
			Title = "SmallPack",
			Icon = "rbxassetid://93076076489323",
			Amount = 400,
			Price = 49,
			ProductId = 3610125283, -- replace with real Developer Product ID
		},
		["CashPack2"] = {
			Title = "MediumPack",
			Icon = "rbxassetid://93076076489323",
			Amount = 1400,
			Price = 149,
			ProductId = 3610125322, -- replace with real Developer Product ID
		},
		["CashPack3"] = {
			Title = "BigPack",
			Icon = "rbxassetid://93076076489323",
			Amount = 4200,
			Price = 399,
			ProductId = 3610125332, -- replace with real Developer Product ID
		},
	},

	-- The tickets' pictures, drawn in art/ui (make_tickets.py), in place of the screens' cash art -- upload each
	-- and put its "rbxassetid://..." here; nil keeps the cash art there (TicketsController)
	--   Icon     the HUD wallet's ticket count, and the shop's smallest ticket pack (Tickets.png)
	--   Medium   the shop's middle pack (TicketsMedium.png)
	--   Large    the shop's biggest pack (TicketsLarge.png)
	["TicketArt"] = {
		Icon = nil,
		Medium = nil,
		Large = nil,
	},

	["Packs"] = {
        ["Pack1"] = {
            Title = "ProPack",
			Description = "lalalala",
			Price = 10,
        }
    },

	-- The game passes the shop's Passes section sells after the Tesla gun (TeslaGunConfig), in the order their
	-- cards show: the ones the gameplay place added on 11-21 (its *PassConfig files say what each does). Owning
	-- one does its work in the gameplay place, which looks each up as a player joins (its *PassService); the
	-- lobby sells them and shows which are owned, and 2x Speed and Infinite Ammo work here too (SpeedPassService,
	-- InfiniteAmmoPassService: the user, 11-22). Their cards are built in their colours, with the pass's
	-- price read from Roblox (ShopController, Shop.luau).
	--   Card     the card's name in the Shop screen
	--   Title    the name on the card
	--   Tagline  the small words over the name: what it does
	--   PassId   the Game Pass
	--   Color    the card's colour: its badge's disc (art/gamepasses)
	--   Icon     the picture on the card: the pass's own image on Roblox (its IconImageAssetId), the badge from
	--            art/gamepasses; nil reads it from Roblox as the shop opens
	["Gamepasses"] = {
		{
			Card = "DoubleDamage",
			Title = "2x Bullet Damage",
			Tagline = "EVERY GUN HITS 2X",
			PassId = 2092247123,
			Color = Color3.fromRGB(212, 42, 24),
			Icon = "rbxassetid://128216189889099",
		},
		{
			Card = "InfiniteAmmo",
			Title = "Infinite Ammo",
			Tagline = "NEVER RELOAD",
			PassId = 2092991077,
			Color = Color3.fromRGB(20, 165, 150),
			Icon = "rbxassetid://103025716783314",
		},
		{
			Card = "Speed",
			Title = "2x Speed",
			Tagline = "DOUBLE WALK SPEED",
			PassId = 2096379057,
			Color = Color3.fromRGB(63, 174, 34),
			Icon = "rbxassetid://125418054860927",
		},
		{
			Card = "Magnet",
			Title = "Magnet",
			Tagline = "PULLS IN BONES",
			PassId = 2093777146,
			Color = Color3.fromRGB(138, 48, 212),
			Icon = "rbxassetid://133338550660657",
		},
		{
			Card = "NoBarrelFill",
			Title = "No Barrel Fill",
			Tagline = "INSTANT BARRELS",
			PassId = 2093591010,
			Color = Color3.fromRGB(240, 122, 20),
			Icon = "rbxassetid://94702375144168",
		},
		{
			Card = "GunTier5",
			Title = "Tier V Pass",
			Tagline = "UNLOCKS TIER 5 GUNS",
			PassId = 2094011030,
			Color = Color3.fromRGB(47, 69, 208),
			Icon = "rbxassetid://110817490486406",
		},
	},
}
