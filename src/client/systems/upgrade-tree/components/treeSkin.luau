--!nonstrict

--[=[
	The upgrade tree (the PerkTree package in ReplicatedStorage) in the lobby's
	kit, like the HUD (GameHud): drawn with the same kit (Shared.ui -- UiArt,
	UiDraw, UiButton, UiPixelScale) and the same art.

	Each perk is a medallion: a ring in its family's colour (perkColors) round a
	dark wood face with the family's picture, its name on a ribbon above, its
	tier on a disc beside, and below it a chip with the price in bones -- a tick
	once bought, a padlock on a perk nothing sells. A pipe in the family's colour
	joins every perk to the one it grows from. Behind them, a darker backdrop
	with a warm middle; over them TreeChrome (the title plate with its close
	button, and the hint), a model kept beside this module.

	The package is not changed. It finds a perk's parts by name (TitleLabel,
	IconImage, CostFrame.AmountLabel, CostFrame.CurrencyImage,
	BackdropFrame.BackdropIcon, TagFrame, NotificationFrame), so those keep their
	names and classes, and everything else is laid round them. Every size is a
	share of the perk, outlines included (ScaledSize strokes), so a perk looks the
	same at any zoom -- all but its words, a fixed TextSize, which on a touch
	screen dressScreen sizes to the zoom.

	  treeSkin.dressTemplate(perkTree)  before PerkTreeService is first required:
	                                    every perk is cloned from the template as
	                                    the service loads
	  treeSkin.dressTree(service)       once it has loaded: names, pictures, prices,
	                                    pipes, and the bought and affordable looks
	  treeSkin.dressScreen(service)     the backdrop and TreeChrome
	  treeSkin.describe(perkId)         what a perk is and gives, for its info card
	                                    (perkInfoCard)
	  treeSkin.family(key)              a family as the tree shows it (treeStats)
	  treeSkin.screen()                 the tree's ScreenGui

	Each time the tree opens it is at the zoom it started at, in the middle of
	the screen (dressScreen).

	Prices are the family configs' -- what purchasePerk checks and the server
	charges -- not the placeholders in the package's PerkList. The package's own
	check before it opens the next perk reads the same price.
]=]

local ContextActionService = game:GetService("ContextActionService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UiArt = shared("UiArt")
local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local UiButton = shared("UiButton")
local UiPixelScale = shared("UiPixelScale")
local UiFadeUp = shared("UiFadeUp")
local perkColors = shared("perkColors")
local GunTierPassConfig = shared("GunTierPassConfig")

local LocalPlayer = Players.LocalPlayer
local C = UiDraw.Colors

local BOLD = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
local MERRI = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Heavy)

-- Where everything sits on a perk, as a share of the perk's own square (the
-- package lays perks out on a honeycomb one perk apart). The previews in
-- claudelucra/UIforBomb/v2/ui-tools (rbx/tree.py) use the same numbers.
local G = {
	ringCentre = Vector2.new(0.5, 0.46),
	ring = 0.64, -- the coloured ring
	ringLine = 0.024, -- its ink outline, a share of the ring
	shadowCentre = Vector2.new(0.5, 0.5),
	shadow = 0.66,
	face = 0.48, -- the wood face inside the ring
	faceLine = 0.016,
	icon = 0.3,
	halo = 1.1, -- the warm light behind a bought perk
	ribbonCentre = Vector2.new(0.5, 0.12),
	ribbon = Vector2.new(1, 0.2), -- the template's: each perk's is as wide as its name (fitName)
	ribbonPad = 0.06, -- the ribbon either side of its name's outline
	title = Vector2.new(0.86, 0.13), -- every family's name fits at this height
	pillLine = 0.05,
	textLine = 0.1, -- words' outline, a share of their height
	tierCentre = Vector2.new(0.79, 0.67),
	tier = 0.21,
	tierLine = 0.05,
	chipCentre = Vector2.new(0.5, 0.835),
	chip = Vector2.new(0.6, 0.19),
	pipe = 0.11, -- the pipe to a perk's children: its thickness
	pipeCore = 0.42, -- and its coloured middle, a share of that
}

-- What each family is called (as AlertsController says it), its picture
-- (UiAssets), how that is turned, and the config holding its prices and
-- amounts. For the info card (perkInfoCard): what a perk of it gives you, in a
-- line or two, and how its config's amounts read (VALUES). The words say what
-- the game really does with the amount -- every perk is the player's own.
local FAMILIES = {
	BarrelSize = {
		Name = "Barrel Size",
		Art = "ic_barrel",
		Config = "BarrelConfig",
		Text = "Each barrel you fill holds more oil.",
		Value = "oil",
	},
	BarrelReload = {
		Name = "Barrel Reload",
		Art = "g_hourglass",
		Config = "BarrelReloadConfig",
		Text = "You fill barrels faster at the tank.",
		Value = "seconds",
	},
	BombPower = {
		Name = "Bomb Tier",
		Art = "bomb_cluster",
		Config = "BombTierConfig",
		Text = "Your bombs break one more layer of the mine.",
		Value = "tier",
	},
	BombReload = {
		Name = "Bomb Reload",
		Art = "dynamite",
		Config = "BombReloadConfig",
		Text = "Your bombs reload faster.",
		Value = "less",
	},
	BulletPower = {
		Name = "Bullet Power",
		Art = "ammo_box",
		Config = "BulletPowerConfig",
		Text = "Your bullets deal more damage.",
		Value = "more",
	},
	GunTier = {
		Name = "Gun Tier",
		Art = "rifle",
		Config = "GunTierConfig",
		Text = "Upgrades your gun to the next tier.",
		Value = "tier",
	},
	Armour = {
		Name = "Armour",
		Art = "ic_shield",
		Config = "ArmourConfig",
		Text = "Takes hits before your health, and refills out of the fight.",
		Value = "number",
	},
	Speed = { Name = "Speed", Art = "g_play", Config = "SpeedConfig", Text = "You run faster.", Value = "number" },
	Jump = {
		Name = "Jump",
		Art = "g_chevron",
		Rotation = 180,
		Config = "JumpConfig",
		Text = "You jump higher.",
		Value = "number",
	},
	Health = {
		Name = "Health",
		Art = "ic_heart",
		Config = "HealthConfig",
		Text = "Raises your max health.",
		Value = "number",
	},
	-- These two are bought and published (ClassBoost, TothemBoost attributes),
	-- but nothing in the game reads them yet: the words are what they are for
	ClassBoost = {
		Name = "Class Boost",
		Art = "survivor_bag",
		Config = "ClassBoostConfig",
		Text = "Makes your class bonus stronger.",
		Value = "more",
	},
	TothemBoost = {
		Name = "Totem Boost",
		Art = "ic_totem",
		Config = "TothemBoostConfig",
		Text = "Makes your totems' boosts stronger.",
		Value = "more",
	},
}

-- A number as the card shows it: 100, 0.5
local function plainNumber(n: number): string
	return string.format("%g", n)
end

-- How a family's config amounts read on the info card, by its Value
local VALUES: { [string]: (number) -> string } = {
	number = plainNumber,
	oil = function(n)
		return plainNumber(n) .. " oil"
	end,
	-- the wait, which falls to nothing
	seconds = function(n)
		return if n <= 0 then "Instant" else plainNumber(n) .. "s"
	end,
	tier = function(n)
		return "Tier " .. plainNumber(n)
	end,
	-- a share added on (damage), or taken off (a wait)
	more = function(n)
		return "+" .. plainNumber(n) .. "%"
	end,
	less = function(n)
		return if n <= 0 then "0%" else "-" .. plainNumber(n) .. "%"
	end,
}

local ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X" }

local WHITE = Color3.new(1, 1, 1)
local CENTRE = Vector2.new(0.5, 0.5)
local AFFORD = Color3.fromRGB(239, 227, 204) -- a price that can be paid: bone white
local SHORT = Color3.fromRGB(255, 128, 110) -- one that can't yet
local HALO = Color3.fromRGB(255, 196, 110)

-- A perk a pass locks (GunTierPassConfig), until the pass is owned (the user,
-- 11-21: "this should all be with a lock, and on the price show the price of
-- the gamepass, if the player has the gamepass then dont show anything, it
-- would be exactly like tier 4"): its picture darkened to this under a padlock
-- across the face, PASS_LOCK of the perk across, and the pass's price in Robux
-- on the chip where the bones go
local LOCKED_ICON = Color3.fromRGB(70, 62, 58)
local PASS_LOCK = 0.27

-- The middle of the tree, the way out, as a red button among the perks (the
-- user, 11-21: "create some contrast for close button", then "just make the
-- color more strident"): its face a hot, pure red, lit from above as the rings
-- are, under a bigger X, in a ring of the same red (perkColors root). Health
-- hangs straight under it in a rose red of its own, which the old, duller red
-- ring on a wood face read as one more of.
local CLOSE_FACE = ColorSequence.new(Color3.fromRGB(255, 52, 36), Color3.fromRGB(236, 4, 4))
local CLOSE_FACE_LINE = Color3.fromRGB(96, 0, 0)
local CLOSE_ICON = 0.36
local TIER_FILL = Color3.fromRGB(42, 24, 12)
local TIER_LINE = Color3.fromRGB(226, 168, 67)
local FACE_LINE = Color3.fromRGB(42, 22, 10)
local BACKDROP = Color3.fromRGB(20, 11, 6)
local WARM = Color3.fromRGB(255, 158, 80)

local WOOD = ColorSequence.new(Color3.fromRGB(74, 46, 24), Color3.fromRGB(28, 15, 7))
local FACE_WOOD = ColorSequence.new(Color3.fromRGB(90, 48, 24), Color3.fromRGB(30, 15, 6))
local BOUGHT = ColorSequence.new(Color3.fromRGB(142, 224, 112), Color3.fromRGB(47, 122, 34))
-- Over the ring's colour: lit from above
local RING_SHADE = ColorSequence.new({
	ColorSequenceKeypoint.new(0, WHITE),
	ColorSequenceKeypoint.new(0.5, Color3.new(0.82, 0.82, 0.82)),
	ColorSequenceKeypoint.new(1, Color3.new(0.55, 0.55, 0.55)),
})

-- The screen around the tree coming and going with it
local SHOW = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local HIDE = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local FADE = TweenInfo.new(0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
local VIGNETTE_SHOWN = 0.1
local GLOW_SHOWN = 0.86

-- A touch screen this many pixels tall or shorter gets the chrome and the perks
-- grown, as UiBuild grows the HUD's clusters
local TOUCH_HEIGHT = 560
local TOUCH_CHROME_MAX = 1.45
local TOUCH_TREE_MAX = 1.5

-- The package's mouse-wheel zoom (its listenForZoom): a notch moves it this
-- much, and it stays between these
local ZOOM_STEP, ZOOM_MIN, ZOOM_MAX = 1 / 5, 0.75, 3.5
-- On a touch screen two fingers pinch it, as far out as this: the whole tree
-- is three screens tall on a phone at the wheel's least
local TOUCH_ZOOM_MIN = 0.4
-- Kept each frame the tree is up, after the input that may have zoomed it
local ZOOM_BIND = "TreeZoom"
-- While the tree is up it keeps the wheel and the fingers from the
-- character's camera (dressScreen): this action takes them, just under the
-- move thumbstick's (High), which passes on every finger it doesn't walk with
local KEEP_INPUT = "TreeKeepInput"
local KEEP_INPUT_PRIORITY = Enum.ContextActionPriority.High.Value - 1

local HINT_MOUSE = "Drag to look around  \u{00B7}  Scroll to zoom"
-- (in the hint's 508 design pixels at its size: this is 485)
local HINT_TOUCH = "Drag to move  \u{00B7}  Pinch to zoom  \u{00B7}  Hold a perk to read it"

-- The bones the player has, in the bottom left (bonesTile): the HUD's own
-- tile for them (GameHud's wallet) -- the riveted frame, the bone (ic_bones),
-- the amount in cream -- in UiBuild's design pixels, its left edge under the
-- stats panel's (treeStats' LEFT), as low as the HUD's wallet stands
local BONES_W, BONES_H = 147, 54
local BONES_AMOUNT_X, BONES_AMOUNT_Y, BONES_AMOUNT_W, BONES_AMOUNT_H = 48, 12, 92, 30
local BONES_AMOUNT_SIZE = 22
local BONES_CREAM = Color3.fromRGB(252, 236, 200)
local BONES_AT = UDim2.fromScale(0.0125, 0.985)

local treeSkin = {}

-- An amount of bones as the tree shows it: commas up to ten million ("2,000",
-- "1,250.5" -- the grinder spends them to the cent), short past that ("12.5M")
local function count(n: number): string
	return if math.abs(n) >= 1e7 then UiDraw.short(n) else UiDraw.amount(n)
end

-- Bones as the HUD's wallet writes them (GameHud's bonesText): whole, with
-- commas under 100,000, short from there and rounded down ("123.4K") -- never
-- more than there are
local function bonesText(value: number): string
	if value < 1e5 then
		return UiDraw.commas(value)
	end
	for _, unit in { { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } } do
		if value >= unit[1] then
			local tenths = math.floor(value / unit[1] * 10) / 10
			return (string.format("%.1f", tenths):gsub("%.0$", "")) .. unit[2]
		end
	end
	return UiDraw.commas(value)
end

-- The tree's ScreenGui, held from before the service moves it into PlayerGui
local treeGui: ScreenGui? = nil

-- The colours the info card (perkInfoCard) shares with the perks
treeSkin.Look = {
	RingShade = RING_SHADE,
	FaceWood = FACE_WOOD,
	FaceLine = FACE_LINE,
	Afford = AFFORD,
	Short = SHORT,
}

-- ---------------------------------------------------------------------------- building blocks

local function new(className: string, props: { [string]: any }, parent: Instance?)
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

local function at(point: Vector2): UDim2
	return UDim2.fromScale(point.X, point.Y)
end

local function round(instance: Instance)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, instance)
end

local function shade(instance: Instance, colors: ColorSequence)
	return new("UIGradient", { Color = colors, Rotation = 90 }, instance)
end

-- An outline that keeps its share of the thing it goes round, at any zoom
local function line(instance: Instance, color: Color3, share: number, border: boolean): UIStroke
	local stroke = instance:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = share
	stroke.Transparency = 0
	stroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	stroke.ApplyStrokeMode = if border then Enum.ApplyStrokeMode.Border else Enum.ApplyStrokeMode.Contextual
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Parent = instance
	return stroke
end

local function circle(name: string, centre: Vector2, size: number, color: Color3, z: number, parent: Instance)
	local frame = new("Frame", {
		Name = name,
		AnchorPoint = CENTRE,
		Position = at(centre),
		Size = UDim2.fromScale(size, size),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = z,
	}, parent)
	round(frame)
	return frame
end

-- A dark wood pill: the ribbon a name sits on, the chip under a perk
local function pill(name: string, centre: Vector2, size: Vector2, z: number, parent: Instance)
	local frame = new("Frame", {
		Name = name,
		AnchorPoint = CENTRE,
		Position = at(centre),
		Size = UDim2.fromScale(size.X, size.Y),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
		ZIndex = z,
	}, parent)
	round(frame)
	shade(frame, WOOD)
	line(frame, C.Ink, G.pillLine, true)
	return frame
end

local function art(name: string, artName: string, props: { [string]: any }, parent: Instance)
	local image = new("ImageLabel", {
		Name = name,
		AnchorPoint = CENTRE,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScaleType = Enum.ScaleType.Fit,
	}, parent)
	UiArt.swap(image, artName)
	for key, value in props do
		(image :: any)[key] = value
	end
	return image
end

-- Words that fill their box on one line, in ink-outlined bold
local function words(label: TextLabel, color: Color3, font: Font?, outline: number?)
	label.FontFace = font or BOLD
	label.TextColor3 = color
	label.TextScaled = true
	label.TextWrapped = false
	label.RichText = false
	label.AutomaticSize = Enum.AutomaticSize.None
	label.BackgroundTransparency = 1
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	line(label, C.Ink, outline or G.textLine, false)
end

-- The names' font as an Enum.Font, to measure them with: Builder Sans
-- ExtraBold where this Roblox has it by that name (as GameHud measures)
local MEASURE_FONT = (function()
	local ok, font = pcall(function()
		return (Enum.Font :: any).BuilderSansExtraBold
	end)
	return if ok and font then font else Enum.Font.GothamBold
end)()

-- How wide `text` is drawn on one line, in heights of that line
local function aspect(text: string): number
	local ok, bounds = pcall(TextService.GetTextSize, TextService, text, 100, MEASURE_FONT, Vector2.new(1e5, 1e5))
	if ok and bounds.Y > 0 then
		return bounds.X / bounds.Y
	end
	return #text * 0.55
end

--[=[
	A perk's name, and the ribbon it sits on, as wide as the name is drawn (the
	user, 11-13: "make this frame size to match the textlabel" -- the ribbon ran
	the perk's width whatever the name). The words fill the title's height
	(TextScaled; every family's name fits at it), so they are as wide as they
	measure at that height. The title is that and the words' outline either
	side, which leaves them room to keep their height; the ribbon is that and
	ribbonPad either side. Never wider than the title's most (G.title): a
	longer name shrinks to fit, as before.
]=]
local function fitName(title: TextLabel, ribbon: GuiObject)
	local wide = math.min((aspect(title.Text) + 2 * G.textLine) * G.title.Y, G.title.X)
	title.Size = UDim2.fromScale(wide, G.title.Y)
	ribbon.Size = UDim2.fromScale(wide + 2 * G.ribbonPad, G.ribbon.Y)
end

-- ---------------------------------------------------------------------------- the template

--[=[
	Lays a perk out as a medallion. Runs on the package's PerkNodeTemplate before
	any perk is cloned from it, so the parts are made once.
]=]
local function dressNode(node: GuiButton)
	if node:GetAttribute("Skinned") then
		return
	end
	node:SetAttribute("Skinned", true)

	-- The ring and the face in it, a soft shadow under them, and the warm light
	-- a bought perk gets. The ring is the package's BackdropIcon: its colour is
	-- carried in ImageColor3, where applyPerkColors paints it, and shown as its
	-- background (dressTree keeps the two together).
	local backdrop = node:FindFirstChild("BackdropFrame")
	local ring = backdrop and backdrop:FindFirstChild("BackdropIcon")
	if backdrop and ring and ring:IsA("ImageLabel") then
		backdrop.ZIndex = 1
		art("OwnedGlow", "glow", {
			Position = at(G.ringCentre),
			Size = UDim2.fromScale(G.halo, G.halo),
			ScaleType = Enum.ScaleType.Stretch,
			ImageColor3 = HALO,
			ImageTransparency = 0.3,
			Visible = false,
			ZIndex = 0,
		}, backdrop)
		local shadow = circle("Shadow", G.shadowCentre, G.shadow, C.Ink, 1, backdrop)
		shadow.BackgroundTransparency = 0.5

		ring.AnchorPoint = CENTRE
		ring.Position = at(G.ringCentre)
		ring.Size = UDim2.fromScale(G.ring, G.ring)
		ring.BackgroundColor3 = ring.ImageColor3
		ring.BackgroundTransparency = 0
		ring.ImageTransparency = 1
		ring.ZIndex = 2
		round(ring)
		shade(ring, RING_SHADE)
		line(ring, C.Ink, G.ringLine, true)

		local face = circle("Face", G.ringCentre, G.face, WHITE, 3, backdrop)
		shade(face, FACE_WOOD)
		line(face, FACE_LINE, G.faceLine, true)
	end

	-- The family's picture, in the face
	local icon = node:FindFirstChild("IconImage")
	if icon and icon:IsA("ImageLabel") then
		icon.AnchorPoint = CENTRE
		icon.Position = at(G.ringCentre)
		icon.Size = UDim2.fromScale(G.icon, G.icon)
		icon.ScaleType = Enum.ScaleType.Fit
		icon.ZIndex = 2
	end

	-- The name, on a ribbon over the ring
	pill("Ribbon", G.ribbonCentre, G.ribbon, 4, node)
	local title = node:FindFirstChild("TitleLabel")
	if title and title:IsA("TextLabel") then
		title.AnchorPoint = CENTRE
		title.Position = at(G.ribbonCentre)
		title.Size = UDim2.fromScale(G.title.X, G.title.Y)
		title.ZIndex = 5
		words(title, C.Title)
	end

	-- The tier, on a disc at the ring's lower right
	local tier = circle("Tier", G.tierCentre, G.tier, TIER_FILL, 6, node)
	line(tier, TIER_LINE, G.tierLine, true)
	local numeral = new("TextLabel", {
		Name = "Numeral",
		AnchorPoint = CENTRE,
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.72, 0.6),
		Text = "I",
		ZIndex = 7,
	}, tier)
	words(numeral, C.Title, MERRI, 0.08)

	-- The chip under the ring: the price (CostFrame), else a tick or a padlock
	local chip = pill("CostChip", G.chipCentre, G.chip, 4, node)
	art("Tick", "g_check", {
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.5, 0.78),
		Visible = false,
		ZIndex = 2,
	}, chip)
	art("Lock", "g_lock", {
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.5, 0.7),
		ImageColor3 = C.Muted,
		Visible = false,
		ZIndex = 2,
	}, chip)

	local cost = node:FindFirstChild("CostFrame")
	if cost and cost:IsA("GuiObject") then
		cost.AnchorPoint = CENTRE
		cost.Position = at(G.chipCentre)
		cost.Size = UDim2.fromScale(G.chip.X * 0.9, G.chip.Y * 0.7)
		cost.ZIndex = 5
		-- Laid out by hand: a list would centre the bone and the number as one,
		-- but TextScaled words have no width of their own to centre by
		local layout = cost:FindFirstChildOfClass("UIListLayout")
		if layout then
			layout:Destroy()
		end
		local currency = cost:FindFirstChild("CurrencyImage")
		if currency and currency:IsA("ImageLabel") then
			currency.AnchorPoint = CENTRE
			currency.Position = UDim2.fromScale(0.13, 0.5)
			currency.Size = UDim2.fromScale(0.22, 1)
			currency.ScaleType = Enum.ScaleType.Fit
			currency.ZIndex = 6
			UiArt.swap(currency, "ic_bones")
			currency.ImageColor3 = Color3.new(1, 1, 1) -- the bone in its own colours
		end
		local amount = cost:FindFirstChild("AmountLabel")
		if amount and amount:IsA("TextLabel") then
			amount.AnchorPoint = CENTRE
			amount.Position = UDim2.fromScale(0.6, 0.5)
			amount.Size = UDim2.fromScale(0.72, 1)
			amount.ZIndex = 6
			words(amount, AFFORD)
		end
	end

	-- The package's own badges (a count, a "NEW!" tag), in the kit's red and
	-- moved off the ribbon. Neither is used by the game today.
	local alert = node:FindFirstChild("NotificationFrame")
	if alert and alert:IsA("GuiObject") then
		alert.Position = UDim2.fromScale(0.2, 0.3)
		alert.Size = UDim2.fromScale(0.22, 0.22)
		alert.ZIndex = 8
		local background = alert:FindFirstChild("NotificationBackground")
		if background and background:IsA("ImageLabel") then
			UiArt.swap(background, "badge")
			background.Size = UDim2.fromScale(1.3, 1.3)
		end
		local count = alert:FindFirstChild("NotificationLabel")
		if count and count:IsA("TextLabel") then
			words(count, C.White)
		end
	end
	local tag = node:FindFirstChild("TagFrame")
	if tag then
		local label = tag:FindFirstChild("TagLabel")
		if label and label:IsA("TextLabel") then
			words(label, C.White)
		end
	end
end

--[=[
	The package before it loads: the perk template, and the screen's backdrop.
	`perkTree` is ReplicatedStorage.PerkTree.
]=]
function treeSkin.dressTemplate(perkTree: Instance)
	local visuals = perkTree:FindFirstChild("Visuals")
	local template = visuals and visuals:FindFirstChild("PerkNodeTemplate")
	if template and template:IsA("GuiButton") then
		dressNode(template)
	else
		warn("[Tree] no PerkTree.Visuals.PerkNodeTemplate to dress -- the tree keeps the package's look")
	end

	-- Still in the package -- or in PlayerGui already, should something have
	-- required the service before this ran (TutorialController did, at its
	-- load, till it asked for the service only once needed): the service
	-- moves it there as it loads. Its perks, cloned from the template as it
	-- was then, are dressed one by one (dressTree).
	local gui = visuals and visuals:FindFirstChild("PerkTreeUI")
	if not gui then
		local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		gui = playerGui and playerGui:FindFirstChild("PerkTreeUI")
	end
	if not gui or not gui:IsA("ScreenGui") then
		return
	end
	treeGui = gui
	-- Shut until it is opened: the service builds every perk on load, and an
	-- enabled screen showed them for a moment before onInit hid it
	gui.Enabled = false

	local backdrop = gui:FindFirstChild("BackgroundFrame")
	if backdrop and backdrop:IsA("GuiObject") and not backdrop:GetAttribute("Skinned") then
		backdrop:SetAttribute("Skinned", true)
		-- Dark wood brown instead of black, warm in the middle, darker at the
		-- edges. The package fades the colour; these two fade with it (dressScreen).
		backdrop.BackgroundColor3 = BACKDROP
		art("Glow", "glow", {
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(0.9, 1.3),
			ScaleType = Enum.ScaleType.Stretch,
			ImageColor3 = WARM,
			ImageTransparency = 1,
		}, backdrop)
		art("Vignette", "vignette", {
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromScale(1, 1),
			ScaleType = Enum.ScaleType.Stretch,
			ImageTransparency = 1,
			ZIndex = 2,
		}, backdrop)
	end
end

-- ---------------------------------------------------------------------------- the built tree

-- The family and the tier of a perk id: "BulletPower3" -> "BulletPower", 3
local function parse(perkId: string): (string, number?)
	local family, tier = string.match(perkId, "^(%a+)(%d+)$")
	if family then
		return family, tonumber(tier)
	end
	return perkId, nil
end

-- What a perk costs in bones: its family config's price, as purchasePerk reads
-- it. Nil when no config sells it.
local function priceOf(perkId: string): number?
	local spec = FAMILIES[(parse(perkId))]
	if not spec then
		return nil
	end
	local ok, config = pcall(shared, spec.Config)
	if not ok or type(config) ~= "table" or not config.Dictionary or not config.Capacity then
		return nil
	end
	local level = config.Dictionary[perkId]
	local tier = level and config.Capacity[level]
	return if tier and type(tier.price) == "number" then tier.price else nil
end

--[=[
	The number a perk goes by -- on its disc, in its name: the one in its id
	(Speed3, Health5), but for a family of tiers (Gun Tier, Bomb Tier) the tier
	it gives, which is the next after the one a player starts at. So the first
	bomb upgrade is Bomb Tier II, as the first gun one is Gun Tier II, and Bomb
	Tier V breaks the mine's fifth layer (the user, 11-21: "there is one more
	bomb tier than the mine layers") -- the bomb perks' ids count the upgrades
	(BombPower1 gives tier 2).
]=]
local function numberOf(perkId: string): number?
	local family, number = parse(perkId)
	local spec = FAMILIES[family]
	if not spec or spec.Value ~= "tier" then
		return number
	end
	local ok, config = pcall(shared, spec.Config)
	local level = ok and type(config) == "table" and config.Dictionary and config.Dictionary[perkId]
	local gives = level and config.Capacity and config.Capacity[level]
	return if gives and type(gives.amount) == "number" then gives.amount else number
end

local function bones(): number
	return tonumber(LocalPlayer:GetAttribute("Bones")) or 0
end

-- A perk that wants a pass this player does not own yet (GunTierPassConfig):
-- Gun Tier V, without the Tier V Pass
local function passLocked(perkId: string?): boolean
	return perkId ~= nil
		and GunTierPassConfig.Perks[perkId] == true
		and LocalPlayer:GetAttribute(GunTierPassConfig.Attribute) ~= true
end

-- The pass's price in Robux, once Roblox has told it (fetchPassPrice): nil
-- until then, and for good if it cannot -- the chip shows a padlock instead.
-- What this player pays: GetProductInfoAsync's PriceInRobux has a Roblox Plus
-- subscriber's discount taken off (the deprecated GetProductInfo's not said to)
local passRobux: number? = nil
local passAsked = false

-- Asks Roblox the pass's price, once, and calls `onKnown` when it is known
local function fetchPassPrice(onKnown: () -> ())
	if passAsked then
		return
	end
	passAsked = true
	task.spawn(function()
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfoAsync(GunTierPassConfig.PassId, Enum.InfoType.GamePass)
		end)
		if ok and type(info) == "table" and type(info.PriceInRobux) == "number" then
			passRobux = info.PriceInRobux
			onKnown()
		elseif not ok then
			warn("[treeSkin] could not read the Tier V Pass's price:", info)
		end
	end)
end

-- A perk's name with its tier, as its card titles it: "Bomb Reload II"
local function titleOf(perkId: string): string?
	local spec = FAMILIES[(parse(perkId))]
	if not spec then
		return nil
	end
	local tier = numberOf(perkId)
	return if tier then ("%s %s"):format(spec.Name, ROMAN[tier] or tostring(tier)) else spec.Name
end

--[=[
	A family as the tree shows it (BarrelSize, BombPower, ...), for the stats
	down the tree's side (treeStats) and the perks' info cards: nil for one it
	does not know.

	  name, art, rotation, tint   its name and picture, as the perks draw them
	  color                       its ring's (perkColors)
	  text                        what a perk of it gives you
	  config                      its config (Init, Capacity, Dictionary,
	                              MaxLevel); nil if it will not load
	  value                       an amount of it in words: "Tier 2", "-25%"
]=]
function treeSkin.family(key: string)
	local spec = FAMILIES[key]
	if not spec then
		return nil
	end
	local ok, config = pcall(shared, spec.Config)
	return {
		name = spec.Name,
		art = spec.Art,
		rotation = spec.Rotation or 0,
		tint = if string.sub(spec.Art, 1, 2) == "g_" then C.Title else WHITE,
		color = perkColors.forCategory(key),
		text = spec.Text,
		config = if ok and type(config) == "table" then config else nil,
		value = VALUES[spec.Value] or plainNumber,
	}
end

-- The tree's ScreenGui (the package's PerkTreeUI), once dressTemplate has it
function treeSkin.screen(): ScreenGui?
	return treeGui
end

--[=[
	What a perk is and gives, for its info card (perkInfoCard): nil for the
	root, Close, and anything no family claims.

	  title                   "Bomb Reload II"
	  art, rotation, tint     its picture, as the tree draws it
	  color                   its ring's (perkColors)
	  text                    what it gives you
	  before, after           its family's amount without it and with it, as
	                          words ("-10%", "-25%"); nil when no config has
	                          its tier
	  price                   in bones; nil when nothing sells it
	  previous, previousTitle the tier before it, which must be bought first
	                          (the server sells a family's tiers in order)
	  pass, passAttribute     the pass it wants (GunTierPassConfig), by name,
	                          and the Player attribute that says it is owned;
	                          nil for every perk but Gun Tier V
]=]
function treeSkin.describe(perkId: string)
	local family = treeSkin.family((parse(perkId)))
	if not family then
		return nil
	end
	local info = {
		title = titleOf(perkId),
		art = family.art,
		rotation = family.rotation,
		tint = family.tint,
		color = family.color,
		text = family.text,
	}

	local config = family.config
	if not config or not config.Dictionary or not config.Capacity then
		return info
	end
	local level = config.Dictionary[perkId]
	local tier = level and config.Capacity[level]
	if not tier then
		return info
	end

	local value = family.value
	local below = config.Capacity[level - 1]
	local before = if below then below.amount else config.Init
	if type(before) == "number" and type(tier.amount) == "number" then
		info.before, info.after = value(before), value(tier.amount)
	end
	info.price = if type(tier.price) == "number" then tier.price else nil
	if GunTierPassConfig.Perks[perkId] then
		info.pass = GunTierPassConfig.Name
		info.passAttribute = GunTierPassConfig.Attribute
	end

	for id, other in config.Dictionary do
		if other == level - 1 then
			info.previous = id
			info.previousTitle = titleOf(id)
			break
		end
	end
	return info
end

local function show(parent: Instance?, name: string, shown: boolean)
	local child = parent and parent:FindFirstChild(name)
	if child and child:IsA("GuiObject") then
		child.Visible = shown
	end
end

--[=[
	The pipe from a perk to one of its children. It belongs to the parent, under
	its ring, and runs centre to centre: the child, drawn after its parent, covers
	the far end. It is there while the child is.
]=]
local function addPipe(parent: GuiObject, child: GuiObject, direction: Vector2, color: Color3)
	-- PerkNode puts a child half a perk times (sqrt 3, 1) times its direction away
	local offset = Vector2.new(0.5 * math.sqrt(3) * direction.X, 0.5 * direction.Y)
	if offset.Magnitude < 1e-3 then
		return
	end
	local pipe = new("Frame", {
		Name = "Pipe",
		AnchorPoint = CENTRE,
		Position = at(G.ringCentre + offset / 2),
		Size = UDim2.fromScale(offset.Magnitude, G.pipe),
		Rotation = math.deg(math.atan2(offset.Y, offset.X)),
		BackgroundColor3 = C.Ink,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, parent)
	round(pipe)
	local core = new("Frame", {
		Name = "Core",
		AnchorPoint = CENTRE,
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, G.pipeCore),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = 1,
	}, pipe)
	round(core)

	-- Shown once the child starts to grow in, gone once it has shrunk away
	local function sync()
		pipe.Visible = child.Visible and child.Size.X.Scale > 0.01
	end
	child:GetPropertyChangedSignal("Visible"):Connect(sync)
	child:GetPropertyChangedSignal("Size"):Connect(sync)
	sync()
end

--[=[
	Dresses every perk the package has built, joins them with pipes, and keeps
	their bought and affordable looks up to date.
]=]
function treeSkin.dressTree(service)
	local perks = service.getPerks()
	local nodes: { [string]: GuiButton } = {}
	for perkId in perks do
		local element = service.returnElement(perkId)
		local node = element and element._instance
		if node then
			nodes[perkId] = node
		end
	end

	local priced: { [GuiButton]: number } = {}
	-- Each perk's picture tint, for a pass's lock to darken and hand back
	local iconTint: { [GuiButton]: Color3 } = {}

	for perkId, node in nodes do
		local info = perks[perkId]
		dressNode(node) -- a no-op for clones of the dressed template
		node:SetAttribute("PerkId", perkId)

		local family = parse(perkId)
		local tier = numberOf(perkId)
		local spec = FAMILIES[family]
		local title = node:FindFirstChild("TitleLabel")
		local icon = node:FindFirstChild("IconImage")
		local chip = node:FindFirstChild("CostChip")
		local cost = node:FindFirstChild("CostFrame")
		local disc = node:FindFirstChild("Tier")

		-- The ring: ImageColor3 holds the colour (applyPerkColors repaints it on
		-- every open), the background shows it
		local backdrop = node:FindFirstChild("BackdropFrame")
		local ring = backdrop and backdrop:FindFirstChild("BackdropIcon")
		if ring and ring:IsA("ImageLabel") then
			ring.ImageColor3 = perkColors.forPerk(perkId)
			ring.BackgroundColor3 = ring.ImageColor3
			ring.ImageTransparency = 1 -- Close's own backgroundIcon included
			ring:GetPropertyChangedSignal("ImageColor3"):Connect(function()
				ring.BackgroundColor3 = ring.ImageColor3
			end)
		end

		local name, artName, rotation, tint
		if perkId == "root" then
			-- The middle of the tree: the way out (the user, 11-18 -- the bones
			-- it showed were no use there; they are in the bottom left now,
			-- bonesTile, and the Close perk that hung under it is gone:
			-- UpgradeTreeController). Pressed, it closes the tree.
			name, artName, tint = "Close", "g_close", C.White
			-- A hot red face under a bigger X (CLOSE_FACE)
			local face = backdrop and backdrop:FindFirstChild("Face")
			local faceShade = face and face:FindFirstChildOfClass("UIGradient")
			local faceLine = face and face:FindFirstChildOfClass("UIStroke")
			if faceShade then
				faceShade.Color = CLOSE_FACE
			end
			if faceLine then
				faceLine.Color = CLOSE_FACE_LINE
			end
			if icon and icon:IsA("ImageLabel") then
				icon.Size = UDim2.fromScale(CLOSE_ICON, CLOSE_ICON)
			end
		elseif spec then
			name, artName, rotation = spec.Name, spec.Art, spec.Rotation
			tint = if string.sub(spec.Art, 1, 2) == "g_" then C.Title else WHITE
		end
		if title and title:IsA("TextLabel") and name then
			title.Text = name
		end
		-- Its ribbon as wide as the name, now and whenever the name changes
		local ribbon = node:FindFirstChild("Ribbon")
		if title and title:IsA("TextLabel") and ribbon and ribbon:IsA("GuiObject") then
			fitName(title, ribbon)
			title:GetPropertyChangedSignal("Text"):Connect(function()
				fitName(title, ribbon)
			end)
		end
		if icon and icon:IsA("ImageLabel") and artName then
			UiArt.swap(icon, artName)
			icon.Rotation = rotation or 0
			icon.ImageColor3 = tint
			iconTint[node] = tint
		end

		-- The package blanked it as it built the perk (PerkList has no currency
		-- icons). Set outright: the clone still carries the template's Art
		-- attribute, which would make UiArt.swap think the bone is there.
		local currency = cost and cost:FindFirstChild("CurrencyImage")
		if currency and currency:IsA("ImageLabel") then
			currency.Image = UiArt.id("ic_bones")
			currency.ImageColor3 = Color3.new(1, 1, 1)
		end

		local numeral = disc and disc:FindFirstChild("Numeral")
		if numeral and numeral:IsA("TextLabel") and tier then
			numeral.Text = ROMAN[tier] or tostring(tier)
		end
		show(node, "Tier", spec ~= nil and tier ~= nil)

		if perkId == "root" then
			show(node, "CostChip", false)
			show(node, "CostFrame", false)
		else
			local price = priceOf(perkId)
			if price then
				priced[node] = price
				-- The package checks this before it opens the perks after this one
				info.cost = {
					amount = price,
					currencyIcon = if info.cost then info.cost.currencyIcon else "",
				}
				local amount = cost and cost:FindFirstChild("AmountLabel")
				if amount and amount:IsA("TextLabel") then
					amount.Text = count(price)
				end
				-- One a pass unlocks: a padlock across its face, shown while the
				-- pass is not owned (refresh), and the chip's own padlock gold
				-- for when the pass's price cannot be had
				if GunTierPassConfig.Perks[perkId] then
					art("PassLock", "g_lock", {
						Position = at(G.ringCentre),
						Size = UDim2.fromScale(PASS_LOCK, PASS_LOCK),
						ImageColor3 = C.Gold,
						Visible = false,
						ZIndex = 3,
					}, node)
					local lock = chip and chip:FindFirstChild("Lock")
					if lock and lock:IsA("ImageLabel") then
						lock.ImageColor3 = C.Gold
					end
				end
			else
				-- In the tree, but no config sells it (none today: the place's
				-- BombPower5 is struck out, UpgradeTreeController)
				show(chip, "Lock", true)
				show(node, "CostFrame", false)
			end
		end

		-- A pipe from the perk it grows from
		local parentNode = info.parentPerkId and nodes[info.parentPerkId]
		if parentNode and info.direction then
			addPipe(parentNode, node, info.direction, perkColors.forPerk(perkId))
		end
	end

	-- Bought: the tick on a green chip and the warm light, no price. Not bought:
	-- the price, red while there aren't the bones for it -- or, wanting a pass
	-- not owned yet, the padlock across its darkened face and the pass's price
	-- in Robux (a padlock on the chip while that is not known). The pass owned,
	-- nothing of it is left: a tier like any other.
	local function refresh(node: GuiButton)
		local price = priced[node]
		if not price then
			return
		end
		local owned = node:GetAttribute("Owned") == true
		local locked = not owned and passLocked(node:GetAttribute("PerkId"))
		local robux = if locked then passRobux else nil
		local chip = node:FindFirstChild("CostChip")
		local gradient = chip and chip:FindFirstChildOfClass("UIGradient")
		if gradient then
			gradient.Color = if owned then BOUGHT else WOOD
		end
		show(chip, "Tick", owned)
		show(chip, "Lock", locked and robux == nil)
		show(node, "CostFrame", not owned and (not locked or robux ~= nil))
		show(node:FindFirstChild("BackdropFrame"), "OwnedGlow", owned)
		show(node, "PassLock", locked)
		local icon = node:FindFirstChild("IconImage")
		if icon and icon:IsA("ImageLabel") and iconTint[node] then
			icon.ImageColor3 = if locked then LOCKED_ICON else iconTint[node]
		end
		local cost = node:FindFirstChild("CostFrame")
		local currency = cost and cost:FindFirstChild("CurrencyImage")
		if currency and currency:IsA("ImageLabel") then
			currency.Image = UiArt.id(if robux then "g_robux" else "ic_bones")
			-- The Robux mark in bone white, the bone in its own colours
			currency.ImageColor3 = if robux then AFFORD else Color3.new(1, 1, 1)
		end
		local amount = cost and cost:FindFirstChild("AmountLabel")
		if amount and amount:IsA("TextLabel") then
			amount.Text = count(robux or price)
			amount.TextColor3 = if robux or bones() >= price then AFFORD else SHORT
		end
	end

	for node in priced do
		refresh(node)
		node:GetAttributeChangedSignal("Owned"):Connect(function()
			refresh(node)
		end)
	end

	local function onBones()
		for node in priced do
			refresh(node)
		end
	end
	onBones()
	LocalPlayer:GetAttributeChangedSignal("Bones"):Connect(onBones)
	-- The pass bought: the lock gives way to the tier's own price in bones
	LocalPlayer:GetAttributeChangedSignal(GunTierPassConfig.Attribute):Connect(onBones)
	-- And the pass's price, once Roblox has told it, onto its chip
	for perkId in GunTierPassConfig.Perks do
		if nodes[perkId] then
			fetchPassPrice(onBones)
			break
		end
	end
end

-- ---------------------------------------------------------------------------- the screen

-- A phone or a tablet: a touch screen, unless it has both a keyboard and a
-- mouse (a touch laptop: a computer), as the HUD tells them (GameHud)
local function touchOnly(): boolean
	return UserInputService.TouchEnabled and not (UserInputService.KeyboardEnabled and UserInputService.MouseEnabled)
end

-- How much to grow things on a short touch screen
local function touchGrow(max: number): number
	if not touchOnly() then
		return 1
	end
	local camera = workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else 720
	return math.clamp(TOUCH_HEIGHT / math.max(height, 1), 1, max)
end

--[=[
	The bones the player has, in the bottom left of the tree's screen (BONES_*):
	the HUD's tile for them, as the HUD is hidden while the tree is up. Put in
	`chrome`, so it slides in and out with the hint (dressScreen); kept up to
	date as they are earned and spent.
]=]
local function bonesTile(chrome: Instance)
	local cluster = UiBuild.cluster(chrome, "Bones", Vector2.new(BONES_W, BONES_H), Vector2.new(0, 1), BONES_AT)
	local frame = UiBuild.slice(cluster, { x = 0, y = 0, w = BONES_W, h = BONES_H }, "frame_rivet")
	frame.ZIndex = 2
	local icon = UiBuild.image(frame, { x = 27, y = 27, w = 36, h = 32, ax = 0.5, ay = 0.5 }, "ic_bones")
	icon.Name = "Icon"
	icon.ZIndex = 4
	local amount = UiBuild.text(
		frame,
		{ x = BONES_AMOUNT_X, y = BONES_AMOUNT_Y, w = BONES_AMOUNT_W, h = BONES_AMOUNT_H },
		{
			text = bonesText(bones()),
			size = BONES_AMOUNT_SIZE,
			color = BONES_CREAM,
			align = "left",
			name = "Amount",
			z = 4,
		}
	)
	-- What came in or went out said over it, green or red (UiFadeUp): the HUD's
	-- own is put away while the tree is up, and this is where bones are spent
	local last = bones()
	LocalPlayer:GetAttributeChangedSignal("Bones"):Connect(function()
		local now = bones()
		UiDraw.setText(amount, bonesText(now))
		if now ~= last then
			UiFadeUp.show(amount, now - last, "bones")
		end
		last = now
	end)
end

--[=[
	The screen round the perks: TreeChrome (the title plate with its close
	button, the hint) from the model beside this module, grown on a phone with
	the perks themselves, sliding in and out with the tree as the backdrop's
	light fades; and the bones there are, in the bottom left (bonesTile).
]=]
function treeSkin.dressScreen(service)
	local gui = treeGui
	if not gui or gui:FindFirstChild("TreeChrome") then
		return
	end

	local scales: { [UIScale]: number } = {} -- [scale] = the most it may grow
	local slides = {} -- { group, shown, hidden }

	local folder = script.Parent
	local template = folder and folder:FindFirstChild("TreeChrome")
	if template then
		local chrome = template:Clone()
		chrome.Parent = gui
		UiPixelScale.watch(gui)

		local close = chrome:FindFirstChild("Close", true)
		if close and close:IsA("GuiButton") then
			-- Quiet, like every other button in the tree
			UiButton.bind(close, function()
				service.setTreeVisible(false)
			end, true)
		end

		local hint = chrome:FindFirstChild("Hint")
		local hintText = hint and hint:FindFirstChild("Text")
		if hintText then
			UiDraw.setText(hintText, if touchOnly() then HINT_TOUCH else HINT_MOUSE)
		end

		-- Before the groups are gathered below, so it slides with them
		bonesTile(chrome)

		for _, group in chrome:GetChildren() do
			if group:IsA("GuiObject") then
				local scale = group:FindFirstChild("TouchScale")
				if scale and scale:IsA("UIScale") then
					scales[scale] = TOUCH_CHROME_MAX
				end
				local shown = group.Position
				-- Off the top for the header, off the bottom for the hint
				local hidden = if group.AnchorPoint.Y < 0.5
					then UDim2.new(shown.X.Scale, shown.X.Offset, -0.25, 0)
					else UDim2.new(shown.X.Scale, shown.X.Offset, 1.25, 0)
				group.Position = hidden
				table.insert(slides, { group = group, shown = shown, hidden = hidden })
			end
		end
	else
		warn("[Tree] no TreeChrome beside treeSkin -- the tree opens without its header")
	end

	-- The perks grow with the chrome on a phone (the package zooms with the
	-- mouse wheel only)
	local canvas = gui:FindFirstChild("MainFrame")
	if canvas and canvas:IsA("GuiObject") then
		local scale = canvas:FindFirstChild("TouchScale") or Instance.new("UIScale")
		scale.Name = "TouchScale"
		scale.Parent = canvas
		scales[scale] = TOUCH_TREE_MAX
	end
	local function grow()
		for scale, max in scales do
			scale.Scale = touchGrow(max)
		end
	end
	grow()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(grow)
	end

	-- The same view each time the tree opens (the user, 11-11: "always have
	-- the same distance scroll when i open the upgrade tree"): the zoom the
	-- package starts at, the tree back in the middle. The package keeps its
	-- wheel zoom to itself and never resets it, so the zoom is kept here
	-- instead, by its rule (ZOOM_*), and put on the canvas every frame the
	-- tree is up, after the input -- over the package's own, which goes unused.
	if canvas and canvas:IsA("GuiObject") then
		local home = canvas.Position
		local start = canvas.Size.X.Scale
		local zoom = start
		local bound = false

		-- The perks' words zoom with them on a touch screen (the user, 12-07:
		-- "now on mobile, for the upgrade tree, the text label of each upgrade
		-- is scaled based on scroll and it shouldnt, it should always be the
		-- same size" -- the same size beside its perk at any zoom, as on a
		-- computer). Their words are a fixed TextSize, not TextScaled: words()
		-- turns TextWrapped off after TextScaled on, and Roblox turns TextScaled
		-- off with it. On a computer that hardly shows, but pinched out on a
		-- phone the names and prices stayed big over their shrunken ribbons
		-- and chips. So there each label in the tree is drawn at the size it
		-- opens at times zoom / start, to the nearest whole size (TextSize keeps
		-- to whole numbers). Any touch screen, touchOnly() or not: Studio's
		-- phone emulator says in some runs that it has a keyboard and a mouse
		-- too.
		local wordSizes: { [TextLabel]: number } = {}
		local wordShare = 1
		local function sizeWords(label: TextLabel)
			label.TextSize = math.max(1, math.round(wordSizes[label] * wordShare))
		end
		local function trackWords(instance: Instance)
			if instance:IsA("TextLabel") and not wordSizes[instance] then
				wordSizes[instance] = instance.TextSize
				sizeWords(instance)
			end
		end
		for _, instance in canvas:GetDescendants() do
			trackWords(instance)
		end
		canvas.DescendantAdded:Connect(trackWords)
		canvas.DescendantRemoving:Connect(function(instance)
			wordSizes[instance :: any] = nil
		end)

		local function apply()
			local size = UDim2.fromScale(zoom, zoom)
			if canvas.Size ~= size then
				canvas.Size = size
			end
			local share = if UserInputService.TouchEnabled and zoom > 0 then zoom / start else 1
			if share ~= wordShare then
				wordShare = share
				for label in wordSizes do
					sizeWords(label)
				end
			end
		end
		UserInputService.InputChanged:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseWheel and service.isTreeVisible() then
				zoom = math.clamp(zoom + input.Position.Z * ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
			end
		end)

		-- A touch screen has no wheel: two fingers pinch it in and out, from
		-- the zoom they started at
		local pinchFrom = zoom
		UserInputService.TouchPinch:Connect(function(_, pinch: number, _, state: Enum.UserInputState)
			if not service.isTreeVisible() then
				return
			end
			if state == Enum.UserInputState.Begin then
				pinchFrom = zoom
			elseif state == Enum.UserInputState.Change then
				zoom = math.clamp(pinchFrom * pinch, TOUCH_ZOOM_MIN, ZOOM_MAX)
			end
		end)

		-- And one finger drags it round wherever it comes down -- on a perk too,
		-- which takes the touch from the package's own drag (that only starts
		-- on the bare backdrop, and is put out on a touch screen so the two do
		-- not both move it). Not a pinch's two fingers.
		local panFrom: UDim2? = nil
		UserInputService.TouchPan:Connect(function(touches, moved: Vector2, _, state: Enum.UserInputState)
			if not (service.isTreeVisible() and touchOnly()) then
				panFrom = nil
				return
			end
			if state == Enum.UserInputState.Begin or not panFrom then
				panFrom = canvas.Position
			end
			if #touches > 1 then
				return
			end
			canvas.Position = (panFrom :: UDim2) + UDim2.fromOffset(moved.X, moved.Y)
			if state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
				panFrom = nil
			end
		end)

		-- The wheel and the fingers are the tree's alone while it is up (the
		-- user, 12-07: "once you scroll in the UI of the upgrade tree it should
		-- only scroll that, not also the camera of the player"). The character's
		-- camera reads the wheel (PointerAction) and the fingers (InputBegan,
		-- InputChanged) unless something took them first, so KEEP_INPUT takes
		-- them, as the barracks map takes the wheel. The tree's own zoom, pinch
		-- and drag above listen to UserInputService, which still hears them.
		local function keepInput()
			return Enum.ContextActionResult.Sink
		end

		service.visibilityChanged:Connect(function(visible: boolean)
			if visible then
				zoom = start
				canvas.Position = home
				apply()
				-- The package's backdrop drag, out on a touch screen (above)
				if touchOnly() then
					for _, detector in gui:GetDescendants() do
						if detector:IsA("UIDragDetector") then
							detector.Enabled = false
						end
					end
				end
				if not bound then
					bound = true
					RunService:BindToRenderStep(ZOOM_BIND, Enum.RenderPriority.Input.Value + 1, apply)
					ContextActionService:BindActionAtPriority(
						KEEP_INPUT,
						keepInput,
						false,
						KEEP_INPUT_PRIORITY,
						Enum.UserInputType.MouseWheel,
						Enum.UserInputType.Touch
					)
				end
			elseif bound then
				bound = false
				RunService:UnbindFromRenderStep(ZOOM_BIND)
				ContextActionService:UnbindAction(KEEP_INPUT)
			end
		end)
	end

	local backdrop = gui:FindFirstChild("BackgroundFrame")
	local vignette = backdrop and backdrop:FindFirstChild("Vignette")
	local glow = backdrop and backdrop:FindFirstChild("Glow")
	local function onVisible(visible: boolean)
		if vignette then
			TweenService:Create(vignette, FADE, { ImageTransparency = if visible then VIGNETTE_SHOWN else 1 }):Play()
		end
		if glow then
			TweenService:Create(glow, FADE, { ImageTransparency = if visible then GLOW_SHOWN else 1 }):Play()
		end
		for _, slide in slides do
			TweenService:Create(slide.group, if visible then SHOW else HIDE, {
				Position = if visible then slide.shown else slide.hidden,
			}):Play()
		end
	end
	service.visibilityChanged:Connect(onVisible)
end

return treeSkin
