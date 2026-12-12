--!nonstrict
-- The class shop, in the new UI's Classes screen (ReplicatedStorage.UI.Screens.Classes) instead of the old
-- Hud.Classes frame: the classes listed on the left, cheapest first, the picked one's name, price and buy / EQUIP
-- button in the middle over the podium (where the clone wears its aura), and its perk and stats on the right. The
-- ClassPrompt and the HUD's CLASSES button open it (gearShop); buying and equipping go through the Classes RPCs as
-- before.
--
-- Each class's perk is worked out from its Multiplicator in configs.Classes and what that multiplies (PERKS, from
-- the notes in that config): 1.2 on walk speed reads "+20% walk speed". Its rarity, role, tags and description are
-- in CLASS_INFO below until configs.Classes has them (the same field names: move them there and this reads them).

local Classes = shared("Classes")
local Me = shared("Data")
local Meteor = shared("Meteor")
local gearShop = shared("gearShop")
local Net = shared("Net")

local ns = Net.Client("Classes")
local buyClassRpc = ns:Rpc("BuyClass")
local equipClassRpc = ns:Rpc("EquipClass")

-- What each class's Multiplicator multiplies (ClassService in the game place applies it in a round)
local PERKS = {
	Class1 = "walk speed",
	Class2 = "defence prices",
	Class3 = "barrel filling",
	Class4 = "dollars earned",
	Class5 = "health regen, whole server",
	Class6 = "max health",
	Class7 = "bullet damage",
}

-- The shop's labels and words for each class (a class's own Rarity / Role / Tags / Description in configs.Classes
-- win over these). Rarity: one of RarityConfig's (Common, Uncommon, Rare, Epic, Legendary, Mythic).
local CLASS_INFO = {
	Class1 = { Rarity = "Common", Role = "Mobility", Tags = { "Speed", "Scout" },
		Description = "Light on their feet: first to the oil, first back to base, first out of trouble." },
	Class2 = { Rarity = "Uncommon", Role = "Defense", Tags = { "Builder", "Defense" },
		Description = "Builds the base for less, so the walls and turrets go up sooner and hold longer." },
	Class3 = { Rarity = "Uncommon", Role = "Gathering", Tags = { "Oil", "Strength" },
		Description = "Fills whole barrels in one go. More oil every trip, and fewer trips." },
	Class4 = { Rarity = "Rare", Role = "Economy", Tags = { "Money", "Economy" },
		Description = "Makes more dollars from everything they do, and the team spends them." },
	Class5 = { Rarity = "Rare", Role = "Support", Tags = { "Support", "Team" },
		Description = "Everyone in the server heals twice as fast while a Medic is around." },
	Class6 = { Rarity = "Epic", Role = "Defense", Tags = { "Health", "Frontline" },
		Description = "More health than anyone: the one who holds the line when the night gets bad." },
	Class7 = { Rarity = "Epic", Role = "Offense", Tags = { "Damage", "Range" },
		Description = "Every bullet hits harder. Picks threats off from range before they reach the base." },
}

-- 1.2 -> "+20% walk speed", 0.6 -> "-40% defence prices", 2 -> "x2 barrel filling"
local function perkOf(id: string, multiplier: number?): string?
	local what = PERKS[id]
	if not what or type(multiplier) ~= "number" then
		return what
	end
	if multiplier >= 1.5 then
		return string.format("x%s %s", (string.gsub(string.format("%.2f", multiplier), "%.?0+$", "")), what)
	elseif multiplier >= 1 then
		return string.format("+%d%% %s", math.round((multiplier - 1) * 100), what)
	end
	return string.format("-%d%% %s", math.round((1 - multiplier) * 100), what)
end

-- The class's aura on the clone -- none for "": a player with no class yet (a new player's, Schema)
local function aura(classId: string?)
	if classId and classId ~= "" then
		Meteor:Fire("ShowClassAura", classId)
	end
end

local shop
shop = gearShop.new({
	Screen = "Classes",
	PromptTag = "ClassPrompt",
	Kind = "Class",
	Badge = "Classes",
	-- Walked up to the stand: its Noob (tag ClassesNPC) raises its bomb and spins it (AnimNpcController)
	PromptEvents = "Classes",
	-- Between the class's name at the top and the buttons at the bottom
	Fill = 0.48,
	FigureY = 0.47,
	Items = function()
		local items = {}
		for _, entry in gearShop.sorted(Classes) do
			local class = entry.Entry
			local icon = class.Icon
			local info = CLASS_INFO[entry.Id] or {}
			table.insert(items, {
				Rarity = class.Rarity or info.Rarity,
				Role = class.Role or info.Role,
				Tags = class.Tags or info.Tags,
				Description = class.Description or info.Description,
				Id = entry.Id,
				Name = class.Name or entry.Id,
				Price = class.Price,
				Perk = perkOf(entry.Id, class.Multiplicator),
				-- (no power or cooldown: a class has neither, so the screen puts that section away)
				Color = class.Color,
				-- Roblox's placeholder image isn't an emblem: the shop's own stands in until there's a real one
				Icon = if type(icon) == "string" and not string.find(icon, "Placeholder", 1, true) then icon else nil,
			})
		end
		-- Common to Mythic, then cheapest first (the user, 12-04; before, 11-22, by price alone): the same rarity and
		-- price in the classes' own order (gearShop.sorted's), and anything not for sale -- no price -- last
		return gearShop.order(items, true)
	end,
	Source = {
		owns = function(item)
			return gearShop.has(Me:get("OwnedClasses"), item.Id)
		end,
		equipped = function(item)
			return Me:get("EquippedClass") == item.Id
		end,
		money = function()
			return Me:get("Tickets")
		end,
		buy = function(item)
			gearShop.request(buyClassRpc, nil, item.Id)
		end,
		equip = function(item)
			gearShop.request(equipClassRpc, function()
				aura(item.Id)
			end, item.Id)
		end,
		-- Picked in the list: its aura on the clone, without equipping it
		inspect = function(item)
			aura(item.Id)
		end,
	},
	OnOpen = function(panel)
		local equipped = Me:get("EquippedClass")
		if panel and equipped and equipped ~= "" then
			panel:Select(equipped)
		end
		aura(equipped)
	end,
	OnClose = function()
		Meteor:Fire("HideClassAura")
	end,
})

local ClassesController = {}

function ClassesController:onInit()
	shop:init()
end

function ClassesController:onStart()
	shop:start()
	for _, key in { "OwnedClasses", "EquippedClass", "Tickets" } do
		Me:observe(key, function()
			shop:refresh()
		end)
	end
end

return ClassesController
