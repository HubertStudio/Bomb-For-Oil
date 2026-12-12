-- The classes, as the gameplay place has them (its Classes.luau): the same
-- ids, names and Multiplicators, which its ClassService applies in a round.
-- The lobby's own on top: Price, what the shop sells it for; Color, the
-- colour of the class's aura round the character on the shop's podium
-- (ClassAura) when it is inspected or equipped; and Aura, the class's own
-- touch on the aura's burst as it is picked (one of ClassAura's SIGNATURES:
-- Whirlwind, Blueprint, Slam, Jackpot, Heal, Shield, LockOn).
return {
	-- Walk speed
	["Class1"] = {
		Name = "Athletic",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Multiplicator = 1.2,
		Price = 500,
		Color = Color3.fromRGB(0, 225, 255), -- cyan: wind, speed
		Aura = "Whirlwind",
	},

	-- The price defences are bought at
	["Class2"] = {
		Name = "Engineer",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Multiplicator = 0.8,
		Price = 2000,
		Color = Color3.fromRGB(255, 140, 0), -- orange: hazard paint, building
		Aura = "Blueprint",
	},

	-- Whole barrels filled at once
	["Class3"] = {
		Name = "Strong Man",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Multiplicator = 2,
		Price = 2400,
		Color = Color3.fromRGB(255, 40, 40), -- red: raw strength
		Aura = "Slam",
	},

	-- Dollars earned
	["Class4"] = {
		Name = "Entrepreneur",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Multiplicator = 1.25,
		Price = 800,
		Color = Color3.fromRGB(255, 205, 40), -- gold: money
		Aura = "Jackpot",
	},

	-- Health regen for every player in the server
	["Class5"] = {
		Name = "Medic",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Multiplicator = 1.75,
		Price = 1200,
		Color = Color3.fromRGB(60, 255, 120), -- green: healing
		Aura = "Heal",
	},

	-- Max health
	["Class6"] = {
		Name = "Tank",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Multiplicator = 1.3,
		Price = 500,
		Color = Color3.fromRGB(140, 80, 255), -- violet: a shield's glow, armour
		Aura = "Shield",
	},

	-- Bullet damage
	["Class7"] = {
		Name = "Sniper",
		Icon = "rbxasset://textures/ui/GuiImagePlaceholder.png",
		Multiplicator = 1.2,
		Price = 1600,
		Color = Color3.fromRGB(255, 40, 180), -- magenta: a laser sight, precision
		Aura = "LockOn",
	},
}
