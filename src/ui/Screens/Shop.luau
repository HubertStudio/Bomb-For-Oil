-- Premium shop (StarterGui > Shop), opened over the HUD as a full-screen store: the game blurs behind it, a rail
-- of category tabs sits on the left (Featured, Passes, Crates, Cash), and one scrolling column of sections fills
-- the rest. The rail jumps to a section and lights up as you scroll past them.
-- The cards, their art, names and shown prices are in the screen; edit them in Studio. A place's shop can leave
-- out sections and cards it doesn't sell: only what's there is bound.
-- Robux buttons prompt MarketplaceService with the ids in PRODUCTS and GAME_PASSES; while an id is 0 they only
-- print. Cash-priced crates, odds and gifting print placeholders: granting anything needs server code.
-- Game code can fill in its own ids (and what each cash pack gives) with Shop.configure; prices are then read
-- from Roblox, and each bigger pack's tag shows how much more it gives per Robux than the smallest. The game passes
-- it sells are drawn on cards built for them, each in its own colour: a featured pass's a banner across the whole
-- section, first, and the rest three to a row under it.
-- Other screens open the shop on a section by setting the ScreenGui's Tab attribute (the HUD's + buttons do).

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local UI = script.Parent.Parent
local Draw = require(UI.Draw)
local Sound = require(UI.Sound)
local Art = require(UI.Art)
local GameButton = require(UI.Components.GameButton)

local Shop = { Name = "Shop", Overlay = true }

-- Developer product ids from the Creator Dashboard (your experience > Monetization). 0 = not set up yet.
-- Amount: what a cash pack gives.
local PRODUCTS = {
	Vip30 = { Robux = 160, Id = 0 },
	Vip7 = { Robux = 80, Id = 0 },
	LuckyX10 = { Robux = 720, Id = 0 },
	LuckyX1 = { Robux = 80, Id = 0 },
	Cash500 = { Robux = 40, Id = 0, Amount = 500 },
	Cash1500 = { Robux = 104, Id = 0, Amount = 1500 },
	Cash5000 = { Robux = 300, Id = 0, Amount = 5000 },
}
local CASH_PACKS = { "Cash500", "Cash1500", "Cash5000" }

-- Game passes, by the name of their card in the screen. 0 = not set up yet.
local GAME_PASSES = {
	{ Card = "TeslaGun", Title = "Tesla Gun", Id = 0 },
	{ Card = "TotemPack", Title = "Totem Pack", Id = 0 },
	{ Card = "DoubleCash", Title = "Double Cash", Id = 0 },
	{ Card = "DoubleXP", Title = "Double XP", Id = 0 },
}

local CRATE_PRICE = 100 -- in-game cash per crate; ten cost ten times as much
local CRATES = { { Card = "WeaponSkins", Name = "Weapon Skins" }, { Card = "SurvivorSkins", Name = "Survivor Skins" } }
local SECTIONS = { "Featured", "Passes", "Crates", "Cash" }

local SCROLL = TweenInfo.new(0.45, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

local applyConfig = nil -- set once the screen is bound

-- Game code: { Products = { Cash500 = { Id = 123, Amount = 500 }, ... }, Passes = { TeslaGun = 456 } }.
-- Passes can instead be a list, in the order their cards show:
--   { { Card = "TeslaGun", Id = 456 }, { Card = "Magnet", Id = 789, Title = "Magnet", Tagline = "PULLS IN BONES" } }
-- A pass in it given a Title, or Featured, is drawn on a card built for it in its Color (see Game passes, in Bind),
-- showing its icon on Roblox -- or Icon, an image, in its place. Featured = true makes it the banner across the top
-- of the section, with its Description.
function Shop.configure(config)
	for key, product in config.Products or {} do
		PRODUCTS[key] = PRODUCTS[key] or { Robux = 0, Id = 0 }
		for field, value in product do
			PRODUCTS[key][field] = value
		end
	end
	local passes = config.Passes or {}
	if #passes > 0 then
		for _, given in passes do
			local pass = nil
			for _, known in GAME_PASSES do
				if known.Card == given.Card then
					pass = known
				end
			end
			if not pass then
				pass = { Card = given.Card, Title = given.Title or given.Card, Id = 0 }
				table.insert(GAME_PASSES, pass)
			end
			pass.Id = given.Id or pass.Id
			pass.Title = given.Title or pass.Title
			pass.Tagline = given.Tagline or pass.Tagline
			pass.Icon = given.Icon or pass.Icon
			pass.Description = given.Description or pass.Description
			pass.Color = given.Color or pass.Color
			pass.Featured = pass.Featured or given.Featured == true
			pass.Make = pass.Make or given.Title ~= nil
		end
	else
		for card, id in passes do
			for _, pass in GAME_PASSES do
				if pass.Card == card then
					pass.Id = id
				end
			end
		end
	end
	if applyConfig then
		applyConfig()
	end
end

-- Follows a path of names from root, or nil where something along it isn't in this place's shop.
local function find(root: Instance, ...: string): Instance?
	local node = root
	for _, name in { ... } do
		node = node and node:FindFirstChild(name)
	end
	return node
end

-- A game pass's own icon, as Roblox shows it
local PASS_ICON = "rbxthumb://type=GamePass&id=%d&w=150&h=150"

-- The words in a text label (its Text and Shadow) kept inside it: at the size PixelScale gives them where they
-- fit, smaller where they are longer than the screen was laid out for -- a made card's name or tagline.
local function fitText(label: Instance)
	for _, text in label:GetChildren() do
		if text:IsA("TextLabel") then
			local limit = Instance.new("UITextSizeConstraint")
			local function follow()
				limit.MaxTextSize = math.max(1, math.floor(text.TextSize))
			end
			follow()
			text:GetPropertyChangedSignal("TextSize"):Connect(follow)
			limit.Parent = text
			text.TextScaled = true
		end
	end
end

-- The pass's own icon on its card: the pass's Icon where it has one, else its icon on Roblox (a thumbnail, swapped
-- for the full-size image once that is read, applyConfig)
local function showPassIcon(card: Instance, pass)
	local item = find(card, "Art", "Item")
	if item and item:IsA("ImageLabel") then
		item.Image = pass.Icon or (if pass.Id ~= 0 then string.format(PASS_ICON, pass.Id) else "")
	end
end

-- The Passes section's cards: a featured pass's banner first, FEATURED_HEIGHT of a card's height, and the rest
-- PASSES_PER_ROW to a row under it
local PASSES_PER_ROW = 3
local FEATURED_HEIGHT = 0.62

-- A pass card, in design pixels: how tall it is drawn (its width follows from its place in the section), and a
-- featured one's banner
local CARD_HEIGHT = 376
local BANNER_HEIGHT = 236
-- A card's colour where its pass gives none (its Color, as the disc of its badge is)
local CARD_COLOR = Color3.fromRGB(110, 70, 40)
-- The gold of the rim inside every card's edge, light at the top and darker down it, as the badges' rims are
local RIM_GOLD = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 246, 204)),
	ColorSequenceKeypoint.new(0.45, Color3.fromRGB(246, 200, 100)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(150, 90, 22)),
})
-- Owned: the green of the pill in the button's place
local OWNED_GREEN = Color3.fromRGB(86, 186, 74)

local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
local TITLE_FONT = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Heavy)
local LABEL_FONT = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
local LINE_FONT = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Medium)

-- `object` at x, y, w by h design pixels in its parent, `boxW` by `boxH` of them, anchored at `anchor`
local function place(object: GuiObject, x: number, y: number, w: number, h: number, boxW: number, boxH: number, anchor: Vector2?)
	object.AnchorPoint = anchor or Vector2.zero
	object.Position = UDim2.fromScale(x / boxW, y / boxH)
	object.Size = UDim2.fromScale(w / boxW, h / boxH)
end

-- Corners `radius` design pixels round on an object whose shorter side is `side` of them (a share of that side,
-- so it stays as round at every size); a circle or a pill with no `side`
local function round(object: GuiObject, radius: number?, side: number?)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(if radius and side then radius / side else 0.5, 0)
	corner.Parent = object
end

-- An outline `thickness` design pixels thick, kept in proportion (PixelScale)
local function outline(object: GuiObject, color: Color3, thickness: number): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = color
	stroke.Thickness = thickness
	stroke:SetAttribute("PxThickness", thickness)
	stroke.Parent = object
	return stroke
end

-- A shading down `object`, from `top` to `bottom`
local function shade(object: Instance, top: Color3, bottom: Color3)
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new(top, bottom)
	gradient.Parent = object
end

-- A plain frame for a card's parts: no border, `color` (none at all without one), drawn at `z`
local function piece(name: string, color: Color3?, transparency: number?, z: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BorderSizePixel = 0
	frame.BackgroundColor3 = color or WHITE
	frame.BackgroundTransparency = if color then transparency or 0 else 1
	frame.ZIndex = z
	return frame
end

--[=[
	Words on a card: a frame `name` holding a TextLabel "Text", as the screens' labels are (Draw.setText), in
	`font` at `size` design pixels (PixelScale), at x, y, w by h of the card's `boxW` by `boxH` -- centred, or as
	`style` says (Align, Top, Wrap), outlined in ink `style.Outline` thick where it says.
]=]
local function words(parent: Instance, name: string, font: Font, size: number, color: Color3, x: number, y: number, w: number, h: number, boxW: number, boxH: number, style)
	style = style or {}
	local frame = piece(name, nil, nil, 6)
	place(frame, x, y, w, h, boxW, boxH)
	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.ZIndex = 6
	text.FontFace = font
	text.TextColor3 = color
	text.TextSize = size
	text:SetAttribute("PxTextSize", size)
	text.TextXAlignment = style.Align or Enum.TextXAlignment.Center
	text.TextYAlignment = if style.Top then Enum.TextYAlignment.Top else Enum.TextYAlignment.Center
	text.TextWrapped = style.Wrap == true
	if style.Outline then
		local stroke = Instance.new("UIStroke")
		stroke.Color = Draw.Colors.Ink
		stroke.Thickness = style.Outline
		stroke.LineJoinMode = Enum.LineJoinMode.Round
		stroke:SetAttribute("PxThickness", style.Outline)
		stroke.Parent = text
	end
	text.Parent = frame
	frame.Parent = parent
	return frame
end

--[=[
	A pass's card, built in its own colours -- its Color, the disc of its badge: rounded, shading down from that
	colour to dark, a dark outline round it and a gold rim just inside it, a gloss over its top and a soft light
	behind the pass's icon. Under the icon, on a dark band, its tagline, its name and the gold buy button (a copy
	of the screen's, `buyTemplate`) -- or, once owned, a green OWNED in its place. A featured pass's is a banner
	instead: its icon on the left, FEATURED GAME PASS over its name, large, and what it does (its Description)
	across the middle, the button at the far end.

	The card keeps the parts the rest of the shop looks for: its Art's Item (the icon), its Plate's Buy, the price
	on it (Buy.Cap.Face.Row.Word) and Owned. `aspect` is its width over its height where it stands.
]=]
local function buildPassCard(pass, buyTemplate: GuiObject, aspect: number, banner: boolean): Frame
	local C = Draw.Colors
	local H = if banner then BANNER_HEIGHT else CARD_HEIGHT
	local W = H * aspect
	local short = math.min(W, H)
	local color = pass.Color or CARD_COLOR
	local inset = 7

	local card = piece(pass.Card, WHITE, 0, 1)
	round(card, 20, short)
	shade(card, color:Lerp(WHITE, 0.12), color:Lerp(BLACK, 0.55))
	outline(card, C.Ink, 4)

	local gloss = piece("Gloss", WHITE, 0, 2)
	place(gloss, inset, inset, W - inset * 2, H * 0.45, W, H)
	round(gloss, 14, math.min(W - inset * 2, H * 0.45))
	local fade = Instance.new("UIGradient")
	fade.Rotation = 90
	fade.Transparency = NumberSequence.new(0.82, 1)
	fade.Parent = gloss
	gloss.Parent = card

	local rim = piece("Rim", nil, nil, 9)
	place(rim, inset, inset, W - inset * 2, H - inset * 2, W, H)
	round(rim, 14, short - inset * 2)
	local gold = outline(rim, WHITE, 3)
	local goldShade = Instance.new("UIGradient")
	goldShade.Rotation = 90
	goldShade.Color = RIM_GOLD
	goldShade.Parent = gold
	rim.Parent = card

	-- The icon, a soft light round it
	local icon = if banner then H - 36 else 212
	local cx = if banner then 28 + icon / 2 else W / 2
	local cy = if banner then H / 2 else 142
	for _, light in { { 1.3, 0.82 }, { 1.05, 0.74 } } do
		local halo = piece("Halo", color:Lerp(WHITE, 0.55), light[2], 2)
		place(halo, cx, cy, icon * light[1], icon * light[1], W, H, Vector2.new(0.5, 0.5))
		round(halo)
		halo.Parent = card
	end
	local art = piece("Art", nil, nil, 3)
	place(art, cx, cy, icon, icon, W, H, Vector2.new(0.5, 0.5))
	local item = Instance.new("ImageLabel")
	item.Name = "Item"
	item.BackgroundTransparency = 1
	item.Size = UDim2.fromScale(1, 1)
	item.ScaleType = Enum.ScaleType.Fit
	item.ZIndex = 3
	item.Parent = art
	art.Parent = card

	-- What it says, and its button
	local plate = piece("Plate", nil, nil, 4)
	plate.Size = UDim2.fromScale(1, 1)
	plate.Parent = card
	local buy = buyTemplate:Clone()
	buy.Name = "Buy"
	buy.Visible = true
	local buyW, buyH, priceSize
	if banner then
		buyW, buyH, priceSize = 280, 88, 40
		local textX = cx + icon / 2 + 34
		local textW = W - textX - buyW - 64
		words(plate, "Label", LABEL_FONT, 17, C.Gold, textX, 36, textW, 22, W, H, { Align = Enum.TextXAlignment.Left })
		words(plate, "Title", TITLE_FONT, 46, C.White, textX, 58, textW, 58, W, H, { Align = Enum.TextXAlignment.Left, Outline = 3 })
		words(plate, "Description", LINE_FONT, 20, Color3.fromRGB(238, 244, 255), textX, 124, textW, 78, W, H, {
			Align = Enum.TextXAlignment.Left,
			Top = true,
			Wrap = true,
		})
		place(buy, W - 34 - buyW / 2, H / 2, buyW, buyH, W, H, Vector2.new(0.5, 0.5))
	else
		buyW, buyH, priceSize = W - 92, 44, 22
		local band = piece("Band", C.Ink, 0.5, 3)
		place(band, inset + 6, 246, W - (inset + 6) * 2, H - 246 - inset - 6, W, H)
		round(band, 12, H - 246 - inset - 6)
		band.Parent = card
		words(plate, "Label", LABEL_FONT, 15, C.Gold, 20, 252, W - 40, 20, W, H)
		words(plate, "Title", TITLE_FONT, 26, C.White, 20, 271, W - 40, 34, W, H, { Outline = 2.5 })
		place(buy, W / 2, 334, buyW, buyH, W, H, Vector2.new(0.5, 0.5))
	end
	local price = find(buy, "Cap", "Face", "Row", "Word")
	if price and price:IsA("TextLabel") then
		price.Text = "..."
		price:SetAttribute("PxTextSize", priceSize)
	end
	buy.Parent = plate

	-- Owned: a green pill with a check in the button's place
	local owned = piece("Owned", OWNED_GREEN, 0, 7)
	owned.Visible = false
	owned.AnchorPoint, owned.Position, owned.Size = buy.AnchorPoint, buy.Position, buy.Size
	round(owned)
	shade(owned, WHITE, Color3.fromRGB(170, 200, 160))
	outline(owned, C.Ink, 3)
	local check = Instance.new("ImageLabel")
	check.Name = "Check"
	check.BackgroundTransparency = 1
	check.ScaleType = Enum.ScaleType.Fit
	check.ZIndex = 7
	place(check, buyH * 0.55, buyH / 2, buyH * 0.62, buyH * 0.62, buyW, buyH, Vector2.new(0.5, 0.5))
	pcall(Art.swap, check, "g_check")
	check.Parent = owned
	words(owned, "Word", LABEL_FONT, math.floor(priceSize * 0.9), C.White, buyH, 0, buyW - buyH * 1.4, buyH, buyW, buyH, {
		Outline = 2,
	})
	owned.Parent = plate

	-- Its words
	Draw.setText(plate.Label, if banner then "FEATURED GAME PASS" else pass.Tagline or "GAME PASS")
	Draw.setText(plate.Title, pass.Title)
	if banner then
		Draw.setText(plate.Description, pass.Description or "")
	end
	Draw.setText(owned.Word, "OWNED")
	fitText(plate.Label)
	fitText(plate.Title)
	return card
end

function Shop.Bind(manager, gui: ScreenGui)
	local player = Players.LocalPlayer
	local store = gui.Fade.Root.Store
	local scroller = store.Scroll
	local sections = {}
	for _, name in SECTIONS do
		if scroller:FindFirstChild(name) then
			table.insert(sections, name)
		end
	end

	local function buy(key: string)
		local product = PRODUCTS[key]
		if product.Id == 0 then
			print(string.format("Set PRODUCTS.%s.Id in Shop.luau to sell this (%d Robux)", key, product.Robux))
			return
		end
		MarketplaceService:PromptProductPurchase(player, product.Id)
	end
	local function buyPass(pass)
		if pass.Id == 0 then
			print(string.format("Set the Id for the %s game pass in Shop.luau to sell it", pass.Title))
			return
		end
		MarketplaceService:PromptGamePassPurchase(player, pass.Id)
	end
	local function openCrate(crate: string, count: number)
		Sound.play("buy")
		print(string.format("Open %d %s crate(s) for $%s: needs server code", count, crate, Draw.commas(CRATE_PRICE * count)))
	end
	local function showOdds(crate: string)
		print("Odds for " .. crate .. " aren't set up yet")
	end
	local function bind(button: Instance?, onClick: () -> ())
		if button then
			GameButton.bind(button, onClick)
		end
	end

	-------------------------------------------------------------------------------- Featured: VIP

	local vip = find(scroller, "Featured", "Cards", "VIP")
	if vip then
		bind(vip:FindFirstChild("Vip30"), function()
			buy("Vip30")
		end)
		bind(vip:FindFirstChild("Vip7"), function()
			buy("Vip7")
		end)
		bind(vip:FindFirstChild("Gift"), function()
			print("Gifting VIP isn't set up yet")
		end)
	end

	-------------------------------------------------------------------------------- Game passes

	-- Passes you already own show a green check and lose their buy button. A pass the game sells (Shop.configure,
	-- with a Title, or Featured) is drawn on a card built for it in its own colours (buildPassCard) -- in place of
	-- the screen's own card where the screen has one. The cards are then laid out again (layoutPassCards): a
	-- featured pass's banner across the whole section first, and the rest PASSES_PER_ROW to a row under it, rows
	-- and cards the same gap apart as the screen's own row of cards has them -- the section and the scrolling
	-- canvas growing to hold them all.
	local passes = scroller:FindFirstChild("Passes")
	local passCards = passes and passes:FindFirstChild("Cards")
	-- The screen's own first pass card, as it is laid out (what the cards are measured by), and its buy button as
	-- it was before anything was bound on it: what a built card's button is copied from
	local passTemplate, buyTemplate = nil, nil
	for _, pass in GAME_PASSES do
		local card = passCards and passCards:FindFirstChild(pass.Card)
		local button = card and find(card, "Plate", "Buy")
		if card and card:IsA("GuiObject") and button then
			passTemplate, buyTemplate = card:Clone(), button:Clone()
			break
		end
	end
	local shownPasses = {}
	local function showPass(pass, card: GuiObject, built: boolean?)
		local plate = card.Plate
		table.insert(shownPasses, { Pass = pass, Plate = plate, Card = card, Built = built == true })
		bind(plate.Buy, function()
			buyPass(pass)
		end)
	end
	for _, pass in GAME_PASSES do
		local card = passCards and passCards:FindFirstChild(pass.Card)
		if card and card:IsA("GuiObject") and card:FindFirstChild("Plate") then
			showPass(pass, card)
		end
	end

	-- The layout as the screen has it, in heights of the scrolling frame: in a scrolling frame every size is a
	-- share of the canvas, so growing it means working every share out again from these.
	local canvas = scroller.CanvasSize
	local canvasHeight = canvas.Y.Scale
	local list = scroller:FindFirstChildOfClass("UIListLayout")
	local listGap = if list then list.Padding.Scale * canvasHeight else 0
	local sectionHeight = {}
	for _, section in scroller:GetChildren() do
		if section:IsA("GuiObject") then
			sectionHeight[section] = section.Size.Y.Scale * canvasHeight
		end
	end
	-- The shapes of a card in a row and of the banner (width over height) where they stand, for laying out what is
	-- on them: worked out below from the window's design size
	local cardAspect, bannerAspect = 0.98, 4.9
	local layoutPassCards = nil
	if passes and passCards and passTemplate and sectionHeight[passes] then
		local passesHeight = sectionHeight[passes]
		-- The section's parts (its heading, its cards): where each starts, and its height
		local partTop, partHeight = {}, {}
		for _, part in passes:GetChildren() do
			if part:IsA("GuiObject") then
				partTop[part] = part.Position.Y.Scale * passesHeight
				partHeight[part] = part.Size.Y.Scale * passesHeight
			end
		end
		local cardsTop, cardsHeight = partTop[passCards], partHeight[passCards]
		local cardWidth = passTemplate.Size.X.Scale
		local cardHeight = cardsHeight * passTemplate.Size.Y.Scale
		-- Room the cards' frame has under its row of cards, kept under the last row
		local slack = cardsHeight - cardHeight
		-- The gap between two cards in a row: what the screen's card leaves when as many as fit stand in a row
		local perRow = math.max(1, math.floor(1 / cardWidth + 1e-3))
		local columnGap = if perRow > 1 then (1 - perRow * cardWidth) / (perRow - 1) else 0
		local rowWidth = (1 - (PASSES_PER_ROW - 1) * columnGap) / PASSES_PER_ROW
		local bannerHeight = cardHeight * FEATURED_HEIGHT
		-- Between two rows, the same gap: the cards' width over the frame's height, by the design size of the
		-- window they are in -- and by it too, the cards' and the banner's shapes
		local rowGap = listGap
		local design = store:GetAttribute("DesignSize")
		if typeof(design) == "Vector2" and scroller.Size.Y.Scale > 0 then
			local frameWidth = scroller.Size.X.Scale * design.X
			local frameHeight = scroller.Size.Y.Scale * design.Y
			local canvasWidth = if canvas.X.Scale > 0 then canvas.X.Scale * frameWidth else frameWidth
			local cardsWidth = passCards.Size.X.Scale * passes.Size.X.Scale * canvasWidth
			rowGap = columnGap * cardsWidth / frameHeight
			cardAspect = rowWidth * cardsWidth / (cardHeight * frameHeight)
			bannerAspect = cardsWidth / (bannerHeight * frameHeight)
		end

		layoutPassCards = function()
			-- The featured card, and the rest in order -- the screen's own first, the built ones after -- with any
			-- other showing there after them (not the screen's cards a built one stands in for, hidden)
			local featured, rest, placed = nil, {}, {}
			for _, entry in shownPasses do
				placed[entry.Card] = true
				if entry.Pass.Featured and not featured then
					featured = entry
				else
					table.insert(rest, entry.Card)
				end
			end
			for _, card in passCards:GetChildren() do
				if card:IsA("GuiObject") and card.Visible and not placed[card] then
					table.insert(rest, card)
				end
			end
			if not featured and #rest == 0 then
				return
			end
			local rows = math.ceil(#rest / PASSES_PER_ROW)
			local rowsTop = if featured then bannerHeight + (if rows > 0 then rowGap else 0) else 0
			local newCardsHeight = rowsTop + rows * cardHeight + math.max(rows - 1, 0) * rowGap + slack
			local grown = newCardsHeight - cardsHeight
			local newPassesHeight = passesHeight + grown
			local total = canvasHeight + grown

			scroller.CanvasSize = UDim2.new(canvas.X.Scale, canvas.X.Offset, total, canvas.Y.Offset)
			for section, height in sectionHeight do
				local size = section.Size
				local new = if section == passes then newPassesHeight else height
				section.Size = UDim2.new(size.X.Scale, size.X.Offset, new / total, size.Y.Offset)
			end
			if list then
				list.Padding = UDim.new(listGap / total, list.Padding.Offset)
			end
			for part, top in partTop do
				-- What stands under the cards moves down with them
				local newTop = if top >= cardsTop + cardsHeight - 1e-6 then top + grown else top
				local height = if part == passCards then newCardsHeight else partHeight[part]
				local position, size = part.Position, part.Size
				part.Position = UDim2.new(position.X.Scale, position.X.Offset, newTop / newPassesHeight, position.Y.Offset)
				part.Size = UDim2.new(size.X.Scale, size.X.Offset, height / newPassesHeight, size.Y.Offset)
			end
			if featured then
				featured.Card.Position = UDim2.fromScale(0, 0)
				featured.Card.Size = UDim2.fromScale(1, bannerHeight / newCardsHeight)
			end
			for index, card in rest do
				local column, row = (index - 1) % PASSES_PER_ROW, (index - 1) // PASSES_PER_ROW
				card.Size = UDim2.fromScale(rowWidth, cardHeight / newCardsHeight)
				card.Position = UDim2.fromScale(
					column * (rowWidth + columnGap),
					(rowsTop + row * (cardHeight + rowGap)) / newCardsHeight
				)
			end
		end
	end

	-- A card built for every pass the game sells that has none yet -- standing in for the screen's own card where
	-- it had one, hidden -- and all of them laid out again
	local function addPassCards()
		if not (buyTemplate and passCards) then
			return
		end
		local built = false
		for _, pass in GAME_PASSES do
			if pass.Make or pass.Featured then
				local entry = nil
				for _, shown in shownPasses do
					if shown.Pass == pass then
						entry = shown
					end
				end
				if not (entry and entry.Built) then
					local banner = pass.Featured == true
					local card = buildPassCard(pass, buyTemplate, if banner then bannerAspect else cardAspect, banner)
					showPassIcon(card, pass)
					card.Parent = passCards
					if entry then
						entry.Card.Visible = false
						entry.Card, entry.Plate, entry.Built = card, card.Plate, true
						bind(card.Plate.Buy, function()
							buyPass(pass)
						end)
					else
						showPass(pass, card, true)
					end
					built = true
				end
			end
		end
		if built and layoutPassCards then
			layoutPassCards()
		end
	end

	local function showOwned()
		if not passes then
			return
		end
		local owned = 0
		for _, entry in shownPasses do
			if entry.Plate.Owned.Visible then
				owned += 1
			end
		end
		passes.Heading.Owned.Text = string.format("OWNED %d / %d", owned, #shownPasses)
	end
	local function markOwned(entry)
		entry.Plate.Owned.Visible = true
		entry.Plate.Buy.Visible = false
		showOwned()
	end
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(who, passId, purchased)
		if who ~= player or not purchased then
			return
		end
		for _, entry in shownPasses do
			if entry.Pass.Id == passId then
				markOwned(entry)
			end
		end
	end)

	-------------------------------------------------------------------------------- Crates

	local crates = find(scroller, "Crates", "Cards")
	if crates then
		for _, crate in CRATES do
			local card = crates:FindFirstChild(crate.Card)
			if card then
				bind(find(card, "Plate", "Buy", "OpenOne"), function()
					openCrate(crate.Name, 1)
				end)
				bind(find(card, "Plate", "Buy", "OpenTen"), function()
					openCrate(crate.Name, 10)
				end)
				bind(find(card, "Art", "Odds"), function()
					showOdds(crate.Name)
				end)
			end
		end
		local lucky = crates:FindFirstChild("LuckyWeaponSkins")
		if lucky then
			bind(find(lucky, "Plate", "Buy", "LuckyX1"), function()
				buy("LuckyX1")
			end)
			bind(find(lucky, "Plate", "Buy", "LuckyX10"), function()
				buy("LuckyX10")
			end)
			bind(find(lucky, "Art", "ViewOdds"), function()
				showOdds("Lucky Weapon Skins")
			end)
		end
	end

	-------------------------------------------------------------------------------- Cash

	local cashCards = find(scroller, "Cash", "Cards")
	for _, key in CASH_PACKS do
		bind(cashCards and find(cashCards, key, "Plate", "Buy"), function()
			buy(key)
		end)
	end

	-------------------------------------------------------------------------------- Real ids and prices

	-- Reads the Robux price of each set-up product and pass into its button, shows what each cash pack gives and
	-- how much better value the bigger ones are, and checks which passes the player owns -- every pass at once. A
	-- built card whose pass has no Icon given shows the pass's own image, read from Roblox (its
	-- IconImageAssetId), in place of the thumbnail it starts with: a thumbnail can be Roblox's old placeholder
	-- for a while after a pass's image is changed.
	local function infoOf(id: number, kind: Enum.InfoType)
		local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, id, kind)
		return if ok and type(info) == "table" then info else nil
	end
	local function priceOf(id: number, kind: Enum.InfoType): number?
		local info = infoOf(id, kind)
		return if info and typeof(info.PriceInRobux) == "number" then info.PriceInRobux else nil
	end
	applyConfig = function()
		addPassCards()
		task.spawn(function()
			local packs = {}
			for _, key in CASH_PACKS do
				local product, card = PRODUCTS[key], cashCards and cashCards:FindFirstChild(key)
				if card and product.Id ~= 0 then
					local robux = priceOf(product.Id, Enum.InfoType.Product) or product.Robux
					product.Robux = robux
					card.Plate.Buy.Cap.Face.Row.Word.Text = Draw.commas(robux)
					if product.Amount then
						Draw.setText(card.Art.Amount, Draw.Currency .. Draw.commas(product.Amount))
						table.insert(packs, { Card = card, Rate = product.Amount / math.max(robux, 1) })
					end
				end
			end
			for i, pack in packs do
				local tag = pack.Card.Art:FindFirstChild("Tag")
				if tag then
					local bonus = math.floor((pack.Rate / packs[1].Rate - 1) * 100 + 0.5)
					tag.Visible = i > 1 and bonus >= 5
					Draw.setText(tag.Label, string.format("+%d%% VALUE", bonus))
				end
			end
			for _, entry in shownPasses do
				local pass = entry.Pass
				if pass.Id ~= 0 then
					task.spawn(function()
						local info = infoOf(pass.Id, Enum.InfoType.GamePass)
						local robux = if info and typeof(info.PriceInRobux) == "number" then info.PriceInRobux else nil
						local price = find(entry.Plate, "Buy", "Cap", "Face", "Row", "Word")
						if price and robux then
							price.Text = Draw.commas(robux)
						elseif price and entry.Built then
							-- (a built card has no price of the screen's to fall back on)
							price.Text = "BUY"
						end
						local ok, has = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, pass.Id)
						if ok and has then
							markOwned(entry)
						end
						local icon = info and tonumber(info.IconImageAssetId)
						local item = find(entry.Card, "Art", "Item")
						if entry.Built and not pass.Icon and icon and icon > 0 and item and item:IsA("ImageLabel") then
							item.Image = "rbxassetid://" .. icon
						end
					end)
				end
			end
			showOwned()
		end)
	end
	applyConfig()

	-------------------------------------------------------------------------------- Category rail

	-- Where a section starts in the scrolling canvas, in pixels (read from the laid-out screen, so it is right at
	-- any resolution).
	local function offsetOf(name: string): number
		local section = scroller[name] :: GuiObject
		return section.AbsolutePosition.Y - scroller.AbsolutePosition.Y + scroller.CanvasPosition.Y
	end

	local rail = store.Rail
	local current = nil
	local function highlight(name: string)
		if name == current then
			return
		end
		current = name
		for _, each in sections do
			local tab = rail:FindFirstChild(each .. "Tab")
			if tab then
				GameButton.setStyle(tab, if each == name then "Gold" else "Dark")
			end
		end
	end
	local function jump(name: string)
		highlight(name)
		TweenService:Create(scroller, SCROLL, { CanvasPosition = Vector2.new(0, offsetOf(name)) }):Play()
	end
	for _, name in sections do
		bind(rail:FindFirstChild(name .. "Tab"), function()
			jump(name)
		end)
	end

	scroller:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		local at = scroller.CanvasPosition.Y + scroller.AbsoluteSize.Y * 0.1
		local pick = sections[1]
		for _, name in sections do
			if offsetOf(name) <= at then
				pick = name
			end
		end
		highlight(pick)
	end)

	GameButton.bind(store.Close, function()
		manager:Close()
	end)

	gui:GetAttributeChangedSignal("Tab"):Connect(function()
		local tab = gui:GetAttribute("Tab")
		if table.find(sections, tab) then
			jump(tab)
		elseif sections[1] then
			jump(sections[1])
		end
	end)

	highlight(sections[1])
end

return Shop
