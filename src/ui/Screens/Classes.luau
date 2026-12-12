-- Class shop (StarterGui > Classes), laid out round the podium in the middle of the screen, so the character
-- wearing the picked class stands between the panels:
--   ListHolder (left)    CLASSES: a row per class (the Template, cloned): its name, its rarity (in the rarity's
--                        colour) and role, its price or OWNED / EQUIPPED, and its emblem. Pressing a row picks it.
--   Stage (middle)       the picked class's name and whether it's owned, the balance, and one action: a green
--                        button with the price (buy), a gold EQUIP, or an EQUIPPED badge; CLOSE under it
--   Details (right)      the picked class: its tags (rarity first), what it does in a sentence or two, its perk
--                        on a card, and its power and cooldown (where it has them)
-- Open it with manager:Show("Classes"); it hides the HUD while it is open.
--
-- Items: { Id, Name, Price, Perk, Rarity, Role, Tags, Description, Power?, Cooldown?, Color, Art? (an image in
-- Assets), Icon? (an image id) }. Rarity is one of RarityConfig's (Common ... Mythic; RARITY: its colour).
-- The classes below are the game's seven, with their prices and perks, owned and equipped through Player attributes
-- (Owns<Id>, EquippedClass) and paid for from Cash. Game code swaps in its data with
-- Classes.Panel:Load({ Items = ..., Source = ... }), the GearPanel Source (owns, equipped, money, buy, equip, and
-- inspect: a class was picked, to show it off), and calls Classes.Panel:Refresh() when the data changes and
-- Classes.Panel:Select(id) to pick one.

local Players = game:GetService("Players")

local UI = script.Parent.Parent
local Draw = require(UI.Draw)
local Art = require(UI.Art)
local Sound = require(UI.Sound)
local GameButton = require(UI.Components.GameButton)
local GearPanel = require(UI.Components.GearPanel)
local Toasts = require(UI.Components.Toasts)

local Classes = { Name = "Classes", Overlay = true, Blur = false, HideBehind = true }

local C = Draw.Colors
local rgb = Color3.fromRGB

-- The rarities' colours: the one list every shop uses (Shared.configs.RarityConfig)
local RARITY = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("configs"):WaitForChild("RarityConfig")).Colors
Classes.Rarity = RARITY

-- Stand-ins: the game's classes, with the labels and words its class shop uses (ClassesController)
local ITEMS = {
	{ Id = "Class1", Name = "Athletic", Price = 500, Perk = "+20% walk speed", Color = rgb(0, 225, 255),
		Rarity = "Common", Role = "Mobility", Tags = { "Speed", "Scout" },
		Description = "Light on their feet: first to the oil, first back to base, first out of trouble." },
	{ Id = "Class2", Name = "Engineer", Price = 1000, Perk = "-40% defence prices", Color = rgb(255, 140, 0),
		Rarity = "Uncommon", Role = "Defense", Tags = { "Builder", "Defense" },
		Description = "Builds the base for less, so the walls and turrets go up sooner and hold longer." },
	{ Id = "Class3", Name = "Strong Man", Price = 1500, Perk = "x2 barrel filling", Color = rgb(255, 40, 40),
		Rarity = "Uncommon", Role = "Gathering", Tags = { "Oil", "Strength" },
		Description = "Fills whole barrels in one go. More oil every trip, and fewer trips." },
	{ Id = "Class4", Name = "Entrepreneur", Price = 2000, Perk = "+20% dollars earned", Color = rgb(255, 205, 40),
		Rarity = "Rare", Role = "Economy", Tags = { "Money", "Economy" },
		Description = "Makes more dollars from everything they do, and the team spends them." },
	{ Id = "Class5", Name = "Medic", Price = 2500, Perk = "x2 health regen, whole server", Color = rgb(60, 255, 120),
		Rarity = "Rare", Role = "Support", Tags = { "Support", "Team" },
		Description = "Everyone in the server heals twice as fast while a Medic is around." },
	{ Id = "Class6", Name = "Tank", Price = 3000, Perk = "+20% max health", Color = rgb(140, 80, 255),
		Rarity = "Epic", Role = "Defense", Tags = { "Health", "Frontline" },
		Description = "More health than anyone: the one who holds the line when the night gets bad." },
	{ Id = "Class7", Name = "Sniper", Price = 3500, Perk = "+20% bullet damage", Color = rgb(255, 40, 180),
		Rarity = "Epic", Role = "Offense", Tags = { "Damage", "Range" },
		Description = "Every bullet hits harder. Picks threats off from range before they reach the base." },
}
Classes.Items = ITEMS
Classes.Panel = nil -- the shop, once the screen is bound

-- Player attributes, for when no game data is hooked up
local function attributeSource()
	local player = Players.LocalPlayer
	local source = {}
	function source.owns(item)
		return item.Id == ITEMS[1].Id or player:GetAttribute("Owns" .. item.Id) == true
	end
	function source.equipped(item)
		return (player:GetAttribute("EquippedClass") or ITEMS[1].Id) == item.Id
	end
	function source.money()
		local cash = player:GetAttribute("Cash")
		return if typeof(cash) == "number" then cash else nil
	end
	function source.buy(item)
		print(string.format("Buy the %s class for %s%s: needs server code", item.Name, Draw.Currency, Draw.commas(item.Price)))
		local cash = source.money()
		if cash then
			player:SetAttribute("Cash", cash - item.Price)
		end
		player:SetAttribute("Owns" .. item.Id, true)
	end
	function source.equip(item)
		print("Equip the " .. item.Name .. " class")
		player:SetAttribute("EquippedClass", item.Id)
	end
	return source
end

-- The class's emblem in a box lit in its colour
local function drawEmblem(art: Instance, item)
	art.Inside.glow.ImageColor3 = item.Color or C.Gold
	local picture = art:FindFirstChild("Item") or art:FindFirstChild("Icon")
	if item.Icon then
		picture.Image = item.Icon
	else
		Art.swap(picture, item.Art or "g_user")
		picture.ImageColor3 = item.Color or C.White
	end
end

function Classes.Bind(manager, gui: ScreenGui)
	local player = Players.LocalPlayer
	local root = gui.Fade.Root
	local list = root.ListHolder.Window.Content.List :: ScrollingFrame
	local template = list.Template
	local stage = root.Stage
	-- The buy button's own style, for a price there is enough to pay (Gray while there isn't)
	local buyStyle = stage.Buy:GetAttribute("Style") or "Gold"
	local details = root.Details.Window
	local card = details.Content.PerkCard
	-- A perk too long for one line (the Medic's "x1.75 health regen, whole server") wraps onto a second in the room
	-- under it on the card, at the same size: its box made twice as tall, its words set from the top, and its
	-- shadow's drop kept as it was
	do
		local title = card.Title
		local oldH = title.Size.Y.Scale
		local newH = oldH * 2.1
		title.Size = UDim2.new(title.Size.X.Scale, title.Size.X.Offset, newH, 0)
		for _, label in title:GetChildren() do
			if label:IsA("TextLabel") then
				label.TextWrapped = true
				label.TextYAlignment = Enum.TextYAlignment.Top
				local at = label.Position
				label.Position = UDim2.new(at.X.Scale, at.X.Offset, at.Y.Scale * oldH / newH, at.Y.Offset)
			end
		end
	end
	local stats = details.Content.Stats
	local tags = details.Content.Tags
	local tagTemplate = tags.Tag

	local panel = { Tier = nil }
	Classes.Panel = panel
	local items, source = ITEMS, attributeSource()
	local rows = {} -- id -> row
	local picked = nil

	local function money(): number?
		return source.money()
	end

	-- The middle and the right: what the picked class is, and what can be done with it
	local function showPicked()
		local item = picked
		if not item then
			return
		end
		local owned, equipped = source.owns(item), source.equipped(item)
		Draw.setText(stage.Title, item.Name)
		Draw.setText(stage.Status, if equipped then "EQUIPPED" elseif owned then "OWNED" else "NOT OWNED")
		Draw.setColor(stage.Status, if equipped then C.Gold elseif owned then C.Green else C.Muted)
		local cash = money()
		stage.Balance.Visible = cash ~= nil
		if cash then
			Draw.setText(stage.Balance, "BALANCE  " .. Draw.Currency .. Draw.commas(cash))
		end
		stage.Buy.Visible = not owned
		stage.Equip.Visible = owned and not equipped
		stage.Equipped.Visible = equipped
		stage.Buy.Cap.Face.Content.Word.Text = if item.Price then Draw.Currency .. Draw.commas(item.Price) else "-"
		-- Grey while there isn't enough to pay it (GameButton's Gray), its own style once there is
		local style = if type(cash) == "number" and type(item.Price) == "number" and cash < item.Price
			then "Gray"
			else buyStyle
		if stage.Buy:GetAttribute("Style") ~= style then
			GameButton.setStyle(stage.Buy, style)
		end

		Draw.setText(details.Header.Title, item.Name)
		-- The tags, the rarity first in its colour (chips cloned from Tag)
		for _, chip in tags:GetChildren() do
			if chip:IsA("ImageLabel") and chip ~= tagTemplate then
				chip:Destroy()
			end
		end
		local words = {}
		if item.Rarity then
			table.insert(words, { item.Rarity, RARITY[item.Rarity] or C.Title })
		end
		for _, tag in item.Tags or {} do
			table.insert(words, { tag, C.Title })
		end
		for i, word in words do
			local chip = tagTemplate:Clone()
			chip.Name = "Tag" .. i
			chip.LayoutOrder = i
			chip.Word.Text = string.upper(word[1])
			chip.Word.TextColor3 = word[2]
			chip.Visible = true
			chip.Parent = tags
		end
		details.Content.Description.Text = item.Description or ""
		details.Header.Icon.ImageColor3 = item.Color or C.White
		drawEmblem(card.Art, item)
		Draw.setText(card.Title, item.Perk or "")
		stats.Visible = item.Power ~= nil or item.Cooldown ~= nil
		stats.Damage.Row.Word.Text = if item.Power then tostring(item.Power) else "-"
		stats.Cooldown.Row.Word.Text = if item.Cooldown then string.format("%.1fs", item.Cooldown) else "-"
	end

	-- The rows: the picked one framed in gold, each saying its price or that it's owned
	function panel:Refresh()
		for _, item in items do
			local row = rows[item.Id]
			if row then
				local owned, equipped = source.owns(item), source.equipped(item)
				Art.swap(row, if picked == item then "plate_on" else "plate")
				row.Price.Visible = not owned
				row.Status.Visible = owned
				row.Status.Row.Word.Text = if equipped then "EQUIPPED" else "OWNED"
			end
		end
		showPicked()
	end

	function panel:Select(id: string, fromPlayer: boolean?)
		for _, item in items do
			if item.Id == id then
				picked = item
				if fromPlayer and source.inspect then
					source.inspect(item)
				end
			end
		end
		panel:Refresh()
	end

	function panel:Load(def)
		items = def.Items
		source = def.Source or attributeSource()
		for _, row in rows do
			row:Destroy()
		end
		table.clear(rows)
		local frames = {}
		for i, item in items do
			local row = template:Clone()
			row.Name = item.Id
			row.LayoutOrder = i
			row.Visible = true
			Draw.setText(row.Title, item.Name)
			Draw.setText(row.Rarity, string.upper(item.Rarity or ""))
			Draw.setColor(row.Rarity, RARITY[item.Rarity] or C.Muted)
			Draw.setText(row.Role, string.upper(item.Role or ""))
			Draw.setColor(row.Role, C.Muted)
			row.Price.Row.Word.Text = if item.Price then Draw.Currency .. Draw.commas(item.Price) else "-"
			drawEmblem(row.Art, item)
			Draw.hoverable(row.Hit, function()
				if picked ~= item then
					panel:Select(item.Id, true)
				end
			end)
			row.Parent = list
			rows[item.Id] = row
			table.insert(frames, row)
		end
		GearPanel.stack(list, frames)
		-- Starts on whatever is equipped
		picked = items[1]
		for _, item in items do
			if source.equipped(item) then
				picked = item
			end
		end
		panel:Refresh()
	end

	GameButton.bind(stage.Buy, function()
		local item = picked
		local cash = money()
		-- Not enough tickets: said on screen, with the error sound (Toasts, as the gear shops do)
		if item and item.Price and cash and cash < item.Price then
			Toasts.cantAfford()
			return
		end
		if not item or item.Price == nil then
			Sound.play("denied")
			print(string.format("Can't buy %s: not for sale", item and item.Name or "?"))
			return
		end
		-- (the button's own click is the press's one sound)
		source.buy(item)
	end)
	GameButton.bind(stage.Equip, function()
		if picked then
			source.equip(picked)
		end
	end)
	GameButton.bind(stage.Close, function()
		manager:Close()
	end)

	panel:Load({ Items = ITEMS })
	-- The stand-in data changes through Player attributes
	player.AttributeChanged:Connect(function(name: string)
		if name == "Cash" or name == "EquippedClass" or string.sub(name, 1, 4) == "Owns" then
			panel:Refresh()
		end
	end)
end

return Classes
