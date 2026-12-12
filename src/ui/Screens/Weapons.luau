-- Weapons loadout (StarterGui > Weapons), docked on the right over the game (see Components/GearPanel.luau):
-- five tier slots, and a row per gun with its damage, cooldown, fire rate and buy / equip / equipped state.
-- Open it with manager:Show("Weapons"). It hides the HUD while it is open, so nothing covers the character -- all
-- but the wallet (KeepBehind), down in its corner, so the player's tickets stay in view.
--
-- The tier slots are the tier tabs drawn as the gameplay hotbar's slots: a wooden tile with a dark rim, the tier's
-- number in its color in the corner, lit warmer under a gold ring while its tier shows. Game code puts in each the
-- gun equipped for that tier (Weapons.tierSlot(i): the card to draw it into with itemViewport); a tier the player
-- hasn't unlocked shows a padlock in its slot instead (GearPanel's LockMark).
--
-- The guns below are placeholders built from four kinds per tier (ids follow the game's G<gun>T<tier> naming),
-- owned and equipped through Player attributes (see GearPanel). Game code swaps in its real guns and data with
-- Weapons.Panel:Load({ Items = ..., Tiers = Weapons.Tiers, Source = ... }).

local TweenService = game:GetService("TweenService")

local UI = script.Parent.Parent
local Draw = require(UI.Draw)
local GearPanel = require(UI.Components.GearPanel)
local GameButton = require(UI.Components.GameButton)

local rgb = Color3.fromRGB
local C = Draw.Colors

-- The gameplay hotbar's slot (its HotbarSkinController): wood, lighter at the top, with a dark rim; warmer in hand,
-- under a gold ring
local WOOD = rgb(84, 54, 32)
local WOOD_HELD = rgb(132, 84, 40)
local SHADE = ColorSequence.new(Color3.new(1, 1, 1), rgb(140, 132, 126))
local RIM = rgb(20, 11, 6)
local LIGHT = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local Weapons = { Name = "Weapons", Overlay = true, Blur = false, HideBehind = true, KeepBehind = { "Wallet" } }

-- Tier colors run grey, green, blue, purple, gold, the order players know from other games.
local TIERS = {
	{ Name = "Tier 1", Word = "Rusty", Color = rgb(206, 194, 178) },
	{ Name = "Tier 2", Word = "Iron", Color = rgb(126, 226, 106) },
	{ Name = "Tier 3", Word = "Steel", Color = rgb(110, 180, 255) },
	{ Name = "Tier 4", Word = "Silver", Color = rgb(200, 146, 255) },
	{ Name = "Tier 5", Word = "Golden", Color = rgb(255, 200, 80) },
}

-- { name, art, damage at tier 1, cooldown in seconds, shots a second }
local GUNS = {
	{ "Revolver", "revolver", 35, 1.0, 8 },
	{ "Six-Shooter", "revolver_gold", 26, 0.6, 10 },
	{ "Rifle", "rifle", 60, 1.6, 2 },
	{ "Tesla Gun", "tesla_gun", 45, 1.2, 5 },
}

local ITEMS = {}
for t, tier in TIERS do
	for g, gun in GUNS do
		table.insert(ITEMS, {
			Id = string.format("G%dT%d", g, t),
			Name = tier.Word .. " " .. gun[1],
			Art = gun[2],
			Damage = math.round(gun[3] * (1 + (t - 1) * 0.4)),
			Cooldown = gun[4],
			FireRate = gun[5],
			Price = if t == 1 and g == 1 then 0 else 100 * t * g,
			Tier = t,
		})
	end
end

-- The skins page (Window.SkinsPage), in the window in place of the guns while one gun's skins show: BACK, the
-- gun's name, and a row per skin with a Robux price, EQUIP or EQUIPPED. Opened by a gun row's SKINS button when
-- the game's Source handles skins (customize): game code calls Weapons.showSkins(gunName) and loads the skins into
-- Weapons.SkinsPanel. The placeholders below show the page's layout until it does.
local SKINS = {
	{ Id = "Default", Name = "Default", Art = "revolver", Label = "Original", Price = 0 },
	{ Id = "skin1", Name = "Skin 1", Art = "revolver_gold", Label = "Skin", Robux = true },
	{ Id = "skin2", Name = "Skin 2", Art = "revolver_gold", Label = "Skin", Robux = true },
}

Weapons.Items = ITEMS
Weapons.Tiers = TIERS
Weapons.Panel = nil -- the GearPanel, once the screen is bound
Weapons.SkinsPanel = nil -- the skins page's GearPanel
Weapons.onBack = nil -- called when BACK leaves the skins page

local window, header
local slots = {} -- tier index -> its tab, drawn as a hotbar slot

-- The card tier `index`'s slot shows its gun in (its tab: the gun goes in the slot's Icon), once the screen is bound
function Weapons.tierSlot(index: number): GuiObject?
	return slots[index]
end

-- A tier tab made a hotbar slot: its button's cap and lip put away for a wooden tile, with an Icon for the gun, the
-- tier's number in its color, and the gold ring it wears while picked (StyleTab)
local function makeSlot(tab: GuiButton, index: number, tier)
	tab.Cap.Visible = false
	tab.Base.Visible = false

	local tile = Instance.new("Frame")
	tile.Name = "Slot"
	tile.Size = UDim2.fromScale(1, 1)
	tile.BackgroundColor3 = WOOD
	tile.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.15, 0)
	corner.Parent = tile
	local shade = Instance.new("UIGradient")
	shade.Color = SHADE
	shade.Rotation = 90
	shade.Parent = tile
	local rim = Instance.new("UIStroke")
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Color = RIM
	rim.Transparency = 0.15
	rim:SetAttribute("PxThickness", 2)
	rim.Parent = tile

	local icon = Instance.new("ImageLabel")
	icon.Name = "Icon"
	icon.BackgroundTransparency = 1
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.Size = UDim2.fromScale(0.92, 0.88)
	icon.ZIndex = 1
	icon.Parent = tile

	local number = Instance.new("TextLabel")
	number.Name = "Number"
	number.BackgroundTransparency = 1
	number.Position = UDim2.fromScale(0.07, 0.04)
	number.Size = UDim2.fromScale(0.2, 0.38)
	number.Text = tostring(index)
	number.TextXAlignment = Enum.TextXAlignment.Left
	number.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
	number.TextColor3 = tier.Color
	number.TextSize = 15
	number:SetAttribute("PxTextSize", 15)
	number.ZIndex = 2
	local outline = Instance.new("UIStroke")
	outline.Color = C.Ink
	outline.LineJoinMode = Enum.LineJoinMode.Round
	outline:SetAttribute("PxThickness", 1.5)
	outline.Parent = number
	number.Parent = tile

	local ring = Instance.new("Frame")
	ring.Name = "Ring"
	ring.BackgroundTransparency = 1
	ring.Size = UDim2.fromScale(1, 1)
	ring.ZIndex = 3
	ring.Visible = false
	local ringCorner = Instance.new("UICorner")
	ringCorner.CornerRadius = corner.CornerRadius
	ringCorner.Parent = ring
	local gold = Instance.new("UIStroke")
	gold.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	gold.Color = C.Gold
	gold:SetAttribute("PxThickness", 3)
	gold.Parent = ring
	ring.Parent = tile

	tile.Parent = tab
	slots[index] = tab
end

-- The SKINS button an owned gun's row has, made plain to see: the template's small square with only a palette on
-- it, beside the gun's name, becomes a wide gold button -- the palette and the word SKINS side by side -- under
-- EQUIP in the row's right column, as wide as it. EQUIP, and the EQUIPPED badge in its place, move up to make
-- room; a gun not owned yet shows its price in the middle of the column alone, as before (no SKINS then). Done to
-- the row template, so every row has it.
local SKINS_STYLE = "Gold"
local SKINS_TEXT = 20 -- the word's size, in design pixels
-- The right column, as shares of the row's height: where the top one's middle is and how tall it is (EQUIP, or
-- the EQUIPPED badge), and SKINS's under it
local TOP_Y, TOP_H, BADGE_H = 0.3, 0.4, 0.36
local SKINS_Y, SKINS_H = 0.75, 0.36

local function layoutSkins(list: Instance)
	local template = list:FindFirstChild("Template")
	local button = template and template:FindFirstChild("Skins")
	local equip = template and template:FindFirstChild("Equip")
	local face = button and button:FindFirstChild("Face", true)
	local content = face and face:FindFirstChild("Content")
	local layout = content and content:FindFirstChildOfClass("UIListLayout")
	if not (equip and content and layout) or content:FindFirstChild("Word") then
		return
	end
	-- The row's height in design pixels: a button's press sinks a share of its own (its DesignHeight)
	local rowH = list:GetAttribute("RowHeight")
	rowH = if type(rowH) == "number" then rowH else 116

	-- `item` at `y` in the column, `h` of the row tall
	local function place(item: Instance?, y: number, h: number)
		if not (item and item:IsA("GuiObject")) then
			return
		end
		item.Position = UDim2.new(item.Position.X.Scale, item.Position.X.Offset, y, 0)
		item.Size = UDim2.new(item.Size.X.Scale, item.Size.X.Offset, h, 0)
		if item:GetAttribute("DesignHeight") then
			item:SetAttribute("DesignHeight", h * rowH)
		end
	end
	place(equip, TOP_Y, TOP_H)
	place(template:FindFirstChild("Equipped"), TOP_Y, BADGE_H)
	button.AnchorPoint = equip.AnchorPoint
	button.Position = UDim2.new(equip.Position.X.Scale, equip.Position.X.Offset, SKINS_Y, 0)
	button.Size = UDim2.new(equip.Size.X.Scale, equip.Size.X.Offset, SKINS_H, 0)
	button:SetAttribute("DesignHeight", SKINS_H * rowH)

	-- The palette and SKINS side by side, in the middle
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0.04, 0)
	-- The palette as it was, cream, on a round of dark wood: tinted the gold style's dark brown it was only a dark
	-- blob, and cream on gold barely shows
	local icon = content:FindFirstChildWhichIsA("ImageLabel")
	if icon then
		local disc = Instance.new("Frame")
		disc.Name = "IconSlot"
		disc.LayoutOrder = 1
		disc.Size = UDim2.fromScale(0.78, 0.78)
		disc.SizeConstraint = Enum.SizeConstraint.RelativeYY
		disc.BackgroundColor3 = C.Dark
		disc.BorderSizePixel = 0
		local round = Instance.new("UICorner")
		round.CornerRadius = UDim.new(0.5, 0)
		round.Parent = disc
		icon.AnchorPoint = Vector2.new(0.5, 0.5)
		icon.Position = UDim2.fromScale(0.5, 0.5)
		icon.Size = UDim2.fromScale(0.7, 0.7)
		icon.SizeConstraint = Enum.SizeConstraint.RelativeXY
		icon.Parent = disc
		disc.Parent = content
	end
	local word = Instance.new("TextLabel")
	word.Name = "Word" -- (so the button's style colors and outlines it, as the other buttons' words)
	word.LayoutOrder = 2
	word.BackgroundTransparency = 1
	word.AutomaticSize = Enum.AutomaticSize.X
	word.Size = UDim2.fromScale(0, 1)
	word.Text = "SKINS"
	word.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
	word.TextSize = SKINS_TEXT
	word:SetAttribute("PxTextSize", SKINS_TEXT)
	word.Parent = content
	GameButton.setStyle(button, SKINS_STYLE)
end

-- A slot picked (its tier showing) or not: warmer wood under the gold ring, as the hotbar's slot in hand
local function styleSlot(tab: GuiObject, picked: boolean)
	local tile = tab:FindFirstChild("Slot")
	if not tile then
		return
	end
	TweenService:Create(tile, LIGHT, { BackgroundColor3 = if picked then WOOD_HELD else WOOD }):Play()
	tile.Ring.Visible = picked
end
local function setTitle(text: string)
	for _, label in header.Title:GetChildren() do
		if label:IsA("TextLabel") then
			label.Text = text
		end
	end
end

-- Shows one gun's skins (its name over the list), or the guns again.
function Weapons.showSkins(gunName: string)
	for _, label in window.SkinsPage.Gun:GetChildren() do
		if label:IsA("TextLabel") then
			label.Text = gunName
		end
	end
	setTitle("SKINS")
	window.Content.Visible = false
	window.SkinsPage.Visible = true
end

function Weapons.showGuns()
	setTitle("WEAPONS")
	window.SkinsPage.Visible = false
	window.Content.Visible = true
end

function Weapons.Bind(manager, gui)
	window = gui.Fade.Root.Holder.Window
	header = window.Header
	layoutSkins(window.Content.List)
	for index, tier in TIERS do
		local tab = window.Content:FindFirstChild("Tier" .. index .. "Tab")
		if tab then
			makeSlot(tab, index, tier)
		end
	end
	Weapons.Panel = GearPanel.bind(manager, gui, {
		Kind = "Weapon",
		Items = ITEMS,
		Tiers = TIERS,
		StyleTab = styleSlot,
		-- A locked tier's padlock in the middle of its slot, where its gun would be (game code leaves the slot
		-- empty while the tier is locked)
		LockMark = {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.62, 0.62),
		},
	})
	if window:FindFirstChild("SkinsPage") then
		Weapons.SkinsPanel = GearPanel.bind(manager, gui, {
			Kind = "Skin",
			Items = SKINS,
			Content = window.SkinsPage,
		})
		GameButton.bind(window.SkinsPage.Back, function()
			Weapons.showGuns()
			if Weapons.onBack then
				Weapons.onBack()
			end
		end)
		-- Opens on the guns each time
		manager:Watch("Weapons", function(open: boolean)
			if not open then
				Weapons.showGuns()
			end
		end)
	end
end

return Weapons
