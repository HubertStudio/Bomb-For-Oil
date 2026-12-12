--!nonstrict

--[=[
	The next gun, offered by the wallet (the user, 12-07: "when i get enough
	bones for upgrading the gun, i should get a new frame under the grid,
	showing the next gun, and a button telling UNLOCK and with the price";
	then, of the wallet's money and bones tiles: "i mean better you put it on
	top of this", "so it has space").

	While the player has the bones for the gun tier after theirs, a riveted
	card as wide as the wallet stands on it, as the wallet stands on the oil
	tank card: at the left the gun that tier gives -- the one they have
	equipped for that tier in the lobby's gun shop, in its skin
	(itemViewport) -- beside it NEXT GUN over the tier ("TIER III"), and at
	the right a green button, UNLOCK over the price in bones. It goes again
	once the bones drop under the price, and while there is no tier to buy:
	all bought, or Tier V without the Tier V Pass (GunTierPassConfig), which
	the column over the hotbar leaves out as well (GunTierPickerController).

	UNLOCK buys it as pressing its perk in the upgrade tree does: through
	GunTierIncrease, with the tree's own element for it, so the bones are
	checked and charged by the server alike (increasePerk) and the perk is
	marked bought in the tree, with its sound and its message (purchasePerk).
	The tree's package also keeps which perks are bought, which is what shows
	the perk after one (PerkTreeService): a press in the tree tells it, so for
	a tier bought from this card it is told here. Bought, the gun in hand
	changes (GunsService), and the card moves on to the tier after, if that
	one is in reach too.

	A touch screen has no wallet in the bottom left -- the thumbstick has that
	corner, and the wallet is lines at the top left (GameHud's header). There
	a card of its own (TOUCH) stands on the gun's ammo box, over the health
	and armour bars and under the Grid button, as wide as the box (the user,
	12-07: "place it there for phones, be sure it works for all phones, you
	can decrease the height of the ammo frame"; "also make the same width as
	the ammo frame for mobile"), which is as wide as the health bar ("make
	the same width as hp bar"): where the box is and how big, as GameHud and
	the gun's GuiController say them. On it only the gun and the button
	("you can remove "Tier 2" text on mobile, just keep the viewport of the
	next gun and the button"). Lower than the computer's, to fit between the
	two on the shortest phones; on a screen shorter still it keeps a little
	clear of both, smaller. Built here rather than in GameHud, so all of it
	is in one place; it follows what it stands on wherever that goes.
]=]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local GameHud = shared("GameHud")
local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local UiPixelScale = shared("UiPixelScale")
local itemViewport = shared("itemViewport")
local GunTierIncrease = shared("GunTierIncrease")
local GunTierConfig = shared("GunTierConfig")
local GunTierPassConfig = shared("GunTierPassConfig")

local LocalPlayer = Players.LocalPlayer
local C = UiDraw.Colors
local F = UiDraw.Fonts

-- The tier a player has reached, as the upgrade tree publishes it, and the
-- bones they have to spend in it
local TIER_ATTRIBUTE = "GunTier"
local BONES_ATTRIBUTE = "Bones"
local TIER_COUNT = 5
local ROMAN = { "I", "II", "III", "IV", "V" }

-- The tree's perk for a tier: GunTier2 .. GunTier5 (perklist, GunTierConfig)
local PERK_PREFIX = "GunTier"

-- Where it stands, GameHud's gap in design pixels: STACK_GAP over the
-- wallet's tiles on a computer, as they stand on the oil tank card, and over
-- the gun's ammo box on a touch screen
local STACK_GAP = 6
-- A touch screen too short for that between the Grid button and the box: the
-- least gap kept over and under the card, in pixels, and the least share of
-- its size it shrinks to then
local MIN_GAP_PX = 2
local MIN_FIT = 0.7

-- The gun's ammo box on a touch screen, rim and all, in screen pixels: its
-- bottom left corner, where GameHud stands it on the health and armour bars,
-- and its size, as the gun's GuiController shapes it there -- till a gun has
-- said it, what that comes to in the HUD's design pixels: as wide as the
-- health bar (GameHud's 23 + 196), and as tall as the box's 240 by 56 (the
-- template's pixels, rim and all) at that width
local BOX_CORNER = "AmmoBoxCornerTouch"
local BOX_SIZE = "AmmoBoxSizeTouch"
local BOX_SIZE_FALLBACK = Vector2.new(219, 219 * 56 / 240)

--[=[
	The card's two shapes, in design pixels.

	PC, on a computer: as wide as the wallet (GameHud's WALLET_W), about as
	tall as the shop's button (73.5), what is on it as clear of the frame's
	rim as the wallet's is. At the left the gun; beside it NEXT GUN over the
	tier; at the right the button, UNLOCK over the price, each a row of its
	face. (Measured in Studio's fonts: TIER III is 67 across at 20, of the 76
	it has, and NEXT GUN 51 at 12; UNLOCK 55 at 16, and a bone with 1,800 52,
	of the button's 106.)

	`gun` is the gun's room: the card's left, from inside its rim to the words
	(what turns it, the mouse over it). `view` is the view it is drawn in,
	square, on the middle of its room and past its top and bottom.
	itemViewport frames a gun to the view's height, room for the whole of it
	as it turns: in the room alone (60) a gun would come out half the room's
	width, and it did smaller still (the user, 12-07: "the preview of the
	weapon is too small" -- G1T3 was 22 by 5 pixels on a phone). At 112 it is
	about 85 long at rest and 94, the room's width, side on as it turns; the
	view past the card is clear, the gun inside it.

	TOUCH, on a touch screen: drawn as wide as the gun's ammo box, which is as
	wide as the HUD's health bar, 219 of its design pixels -- so at the HUD's
	own scale, as its bars are: 115 pixels across and 32 tall on the shortest
	phones (338 pixels tall: the Galaxy A06, A16, S22 and S25 Ultra), where
	it fits between the Grid button and the box. Its rivets smaller (`slice`,
	the frame's own 0.5 elsewhere). Only the gun and the button on it (the
	user, 12-07: "you can remove "Tier 2" text on mobile, just keep the
	viewport of the next gun and the button"): no NEXT GUN, no tier; the gun's
	room what the button leaves, its view 124 (the gun about 94 long at rest,
	104 side on), and the button's words as the computer's (UNLOCK 55 across
	at 16, a bone with 1,800 52, of its 96).
]=]
local PC = {
	name = "GunUnlock",
	size = Vector2.new(300, 72),
	gun = { x = 8, y = 6, w = 94, h = 60 },
	view = 112,
	caption = { x = 140, y = 25, w = 76, h = 14, size = 12 },
	title = { x = 140, y = 45, w = 76, h = 24, size = 20 },
	button = { x = 182, y = 11, w = 106, h = 50 },
	word = 16,
	price = 15,
	bone = 16,
}
local TOUCH = {
	name = "GunUnlockTouch",
	size = Vector2.new(219, 60),
	slice = 0.375,
	gun = { x = 6, y = 5, w = 106, h = 50 },
	view = 124,
	button = { x = 117, y = 5, w = 96, h = 50 },
	word = 16,
	price = 15,
	bone = 16,
}

-- After a press, no other for this long, unless the tier comes first: the
-- server's answer (a second UNLOCK of the same tier would be refused, as
-- bought out of order)
local PRESS_WAIT = 1.5

-- Shown, it grows into place from this much of its size; offering the next
-- tier while up, from this
local POP_FROM, BUMP_FROM = 0.6, 0.85
local POP = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local GunUnlockController = {
	-- Its two cards (PC and TOUCH, each made by _card), and the one for the
	-- HUD's layout now
	_views = nil :: { any }?,
	_view = nil :: any,
	-- The tier it offers now and its price, or nil while it is hidden
	_shown = nil :: number?,
	_price = nil :: number?,
	-- No press taken till then (os.clock)
	_busyUntil = 0,
	-- The tier last seen reached: one bought, or the round starting over
	_lastTier = nil :: number?,
}

-- The tier the player has reached: the highest bought (GunsService)
local function reached(): number
	local tier = LocalPlayer:GetAttribute(TIER_ATTRIBUTE)
	if type(tier) ~= "number" then
		tier = GunTierConfig.Init
	end
	return math.clamp(math.floor(tier), 1, TIER_COUNT)
end

-- The tier to buy next, its price in bones and its perk in the tree; nothing
-- while there is none to buy: all bought, or Tier V without its pass
local function nextOffer(): (number?, number?, string?)
	local tier = reached() + 1
	local perkId = PERK_PREFIX .. tier
	local level = GunTierConfig.Dictionary[perkId]
	local step = level and GunTierConfig.Capacity[level]
	if not step then
		return nil, nil, nil
	end
	if GunTierPassConfig.Perks[perkId] and LocalPlayer:GetAttribute(GunTierPassConfig.Attribute) ~= true then
		return nil, nil, nil
	end
	return tier, step.price, perkId
end

-- The upgrade tree's package (UpgradeTreeController builds the tree with it),
-- or nil should it not load
local function perkTree()
	local folder = ReplicatedStorage:FindFirstChild("PerkTree")
	local module = folder and folder:FindFirstChild("PerkTreeService")
	if not module then
		return nil
	end
	local ok, service = pcall(require, module)
	return if ok then service else nil
end

--[=[
	A card shaped `layout` (PC or TOUCH), in a cluster of its own on `gui` (the
	HUD's screen), hidden. Gives its parts: { cluster, card, title, gun,
	amount, pop }, the title nil on a card without one (TOUCH).
]=]
function GunUnlockController:_card(gui: ScreenGui, layout)
	local w, h = layout.size.X, layout.size.Y
	local cluster = UiBuild.cluster(gui, layout.name, layout.size, Vector2.new(0, 1), UDim2.fromScale(0, 1))
	cluster.Visible = false

	-- Grown from the middle of its foot as it shows (POP): up off what it
	-- stands on
	local card = UiBuild.box(cluster, { x = w / 2, y = h, w = w, h = h, ax = 0.5, ay = 1 }, "Card")
	card.Visible = false
	local pop = Instance.new("UIScale")
	pop.Parent = card

	-- The wallet's riveted frame, drawn as its tiles' are
	local frame = UiBuild.slice(card, { x = 0, y = 0, w = w, h = h }, "frame_rivet")
	frame.Name = "Frame"
	frame.ZIndex = 1
	if layout.slice then
		frame:SetAttribute("PxSliceScale", layout.slice)
		UiPixelScale.refresh(frame)
	end

	-- The gun at the left, drawn in by itemViewport (into its Icon, the view)
	local room = layout.gun
	local gun = UiBuild.box(card, { x = room.x, y = room.y, w = room.w, h = room.h }, "Gun")
	gun.ZIndex = 2
	local icon = Instance.new("ImageLabel")
	icon.Name = "Icon"
	icon.BackgroundTransparency = 1
	icon.Image = ""
	icon.ZIndex = 2
	UiBuild.place(icon, gun, { x = room.w / 2, y = room.h / 2, w = layout.view, h = layout.view, ax = 0.5, ay = 0.5 })

	-- Beside it what it is: NEXT GUN, captioned as the oil tank card's chips
	-- are, over the tier
	local caption = layout.caption
	if caption then
		UiBuild.text(card, { x = caption.x, y = caption.y, w = caption.w, h = caption.h, ax = 0.5, ay = 0.5 }, {
			text = "NEXT GUN",
			size = caption.size,
			color = C.Muted,
			outline = 1,
			name = "Caption",
			z = 3,
		})
	end
	local line = layout.title
	local title = nil
	if line then
		title = UiBuild.text(card, { x = line.x, y = line.y, w = line.w, h = line.h, ax = 0.5, ay = 0.5 }, {
			text = "",
			size = line.size,
			color = C.Gold,
			font = F.Title,
			outline = 1.5,
			name = "Title",
			z = 3,
		})
	end

	-- At the right the button, its words laid on its face here: UNLOCK, and
	-- under it the price, the bone and the amount (named apart from the
	-- button's own Word, which UiButton recolours)
	local spot = layout.button
	local button = UiBuild.button(card, { x = spot.x, y = spot.y, w = spot.w, h = spot.h }, {
		style = "Green",
		name = "Unlock",
		onClick = function()
			self:_unlock()
		end,
	})
	button.ZIndex = 3
	local face = button:FindFirstChild("Face", true)
	local faceSize = UiBuild.designOf(face)
	UiBuild.text(face, { x = faceSize.X / 2, y = faceSize.Y * 0.27, w = faceSize.X, h = faceSize.Y * 0.5, ax = 0.5, ay = 0.5 }, {
		text = "UNLOCK",
		size = layout.word,
		color = C.White,
		font = F.Label,
		outline = 1.5,
		name = "Label",
		z = 5,
	})
	local price = UiBuild.box(face, { x = 0, y = faceSize.Y * 0.5, w = faceSize.X, h = faceSize.Y * 0.5 }, "Price")
	price.ZIndex = 5
	UiBuild.list(price, Enum.FillDirection.Horizontal, 2)
	local bone = UiBuild.image(price, { x = 0, y = 0, w = layout.bone, h = layout.bone }, "ic_bones")
	bone.Name = "Bone"
	bone.LayoutOrder = 1
	bone.ZIndex = 5
	-- As UiBuild.button draws its words: as wide as they are, in a row
	local amount = Instance.new("TextLabel")
	amount.Name = "Amount"
	amount.BackgroundTransparency = 1
	amount.BorderSizePixel = 0
	amount.Text = ""
	amount.FontFace = F.Label
	amount.TextColor3 = C.White
	amount:SetAttribute("PxTextSize", layout.price)
	amount.TextSize = layout.price
	amount.Size = UDim2.fromScale(0, 1)
	amount.AutomaticSize = Enum.AutomaticSize.X
	amount.LayoutOrder = 2
	amount.ZIndex = 5
	UiBuild.stroke(amount, 1.5, C.Ink)
	amount.Parent = price

	return { cluster = cluster, card = card, title = title, gun = gun, amount = amount, pop = pop }
end

--[=[
	The cards, by the wallet of `hud` (GameHud.get()), hidden. False if the
	HUD has no wallet or Grid button to stand by.
]=]
function GunUnlockController:_build(hud): boolean
	local walletView = hud and hud.Wallet
	local wallet: Frame? = walletView and walletView.Frame
	local lines: Frame? = walletView and walletView.TouchFrame
	-- The last button of the top-left column: the shop's, now the Grid button
	-- stands by the hotbar (GameHud.buildGridSlot, 12-09)
	local gridView = hud and hud.ShopButton
	local grid: Frame? = gridView and gridView.Frame
	local gui = hud and hud.Gui
	if not (wallet and lines and grid and gui) then
		warn("[GunUnlock] no wallet or Shop button in the HUD to stand by: no next-gun card")
		return false
	end
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")

	local pc = self:_card(gui, PC)
	local touch = self:_card(gui, TOUCH)
	self._views = { pc, touch }

	-- On a computer, on the wallet's tiles from their left edge (they show
	-- only there)
	local function placePc()
		local cluster = pc.cluster
		local unit = cluster.AbsoluteSize.X / PC.size.X
		local at = wallet.Position
		local left = at.X.Offset - wallet.AnchorPoint.X * wallet.AbsoluteSize.X
		local top = at.Y.Offset - wallet.AnchorPoint.Y * wallet.AbsoluteSize.Y
		cluster.Position = UDim2.new(at.X.Scale, math.floor(left + 0.5), at.Y.Scale, math.floor(top - STACK_GAP * unit + 0.5))
	end

	-- On a touch screen, on the gun's ammo box from its left edge and as wide
	-- as it is, in screen pixels (the box's spot is said in screen space: the
	-- HUD's screen's own corner taken off); the room between the Grid button
	-- and the box too little, taken from the gaps first, then from the card.
	-- No spot said yet, under the Grid button.
	local function placeTouch()
		local cluster = touch.cluster
		local screen = gui.AbsoluteSize
		if screen.X <= 0 or screen.Y <= 0 then
			return
		end
		-- A design pixel of the HUD's on this screen, as UiBuild.cluster sizes them
		local unit = UiBuild.boost() * math.min(screen.X / UiBuild.CANVAS.X, screen.Y / UiBuild.CANVAS.Y)
		local origin = gui.AbsolutePosition
		local box = playerGui:GetAttribute(BOX_SIZE)
		if typeof(box) ~= "Vector2" then
			box = BOX_SIZE_FALLBACK * unit
		end
		local corner = playerGui:GetAttribute(BOX_CORNER)
		local gridBottom = grid.AbsolutePosition.Y + grid.AbsoluteSize.Y
		local gap = STACK_GAP * unit
		local width = box.X
		local height = width * TOUCH.size.Y / TOUCH.size.X
		local left, bottom
		if typeof(corner) == "Vector2" then
			local top = corner.Y - box.Y
			local room = top - gridBottom
			if height + 2 * gap > room then
				gap = math.max(MIN_GAP_PX, (room - height) / 2)
				if height + 2 * gap > room then
					local fit = math.max(MIN_FIT, (room - 2 * gap) / height)
					width, height = width * fit, height * fit
				end
			end
			left, bottom = corner.X, top - gap
		else
			left, bottom = grid.AbsolutePosition.X, gridBottom + gap + height
		end
		local scale = width / (TOUCH.size.X * unit)
		if math.abs((cluster:GetAttribute("Scale") or 1) - scale) > 1e-4 then
			UiBuild.setClusterScale(cluster, scale)
		end
		cluster.Position = UDim2.fromOffset(math.floor(left - origin.X + 0.5), math.floor(bottom - origin.Y + 0.5))
	end

	-- The card for the HUD's layout now: on the wallet's tiles on a computer,
	-- on the ammo box where the wallet is lines; with neither, none
	local function place()
		local view = if wallet.Visible then pc elseif lines.Visible then touch else nil
		pc.cluster.Visible = view == pc
		touch.cluster.Visible = view == touch
		if view == pc then
			placePc()
		elseif view == touch then
			placeTouch()
		end
		self:_switch(view)
	end
	for _, watched in { pc.cluster, gui, wallet, grid } do
		watched:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	end
	for _, watched in { gui, grid } do
		watched:GetPropertyChangedSignal("AbsolutePosition"):Connect(place)
	end
	wallet:GetPropertyChangedSignal("Position"):Connect(place)
	wallet:GetPropertyChangedSignal("Visible"):Connect(place)
	lines:GetPropertyChangedSignal("Visible"):Connect(place)
	for _, attribute in { BOX_CORNER, BOX_SIZE } do
		playerGui:GetAttributeChangedSignal(attribute):Connect(place)
	end
	place()
	return true
end

-- `view` showing the tier offered: grown into place, or bumped (`bump`) while
-- up already for the tier before
function GunUnlockController:_paint(view, bump: boolean)
	local tier = self._shown
	if view.title then
		UiDraw.setText(view.title, "TIER " .. (ROMAN[tier] or tostring(tier)))
	end
	view.amount.Text = UiDraw.commas(self._price)
	itemViewport.equipped(view.gun, "Gun", tier)
	view.card.Visible = true
	view.pop.Scale = if bump then BUMP_FROM else POP_FROM
	TweenService:Create(view.pop, POP, { Scale = 1 }):Play()
end

-- The card for the HUD's layout now (place): whatever is offered moves onto it
function GunUnlockController:_switch(view)
	local old = self._view
	if old == view then
		return
	end
	self._view = view
	if old then
		old.card.Visible = false
		itemViewport.clear(old.gun)
	end
	if view and self._shown then
		self:_paint(view, false)
	end
end

-- The card offering `tier` for `price` bones
function GunUnlockController:_show(tier: number, price: number)
	local was = self._shown
	self._shown, self._price = tier, price
	if self._view then
		self:_paint(self._view, was ~= nil)
	end
end

function GunUnlockController:_hide()
	self._shown, self._price = nil, nil
	for _, view in self._views or {} do
		view.card.Visible = false
		itemViewport.clear(view.gun)
	end
end

-- Shown while the next tier is to be had and the bones are there for it
function GunUnlockController:_refresh()
	if not self._views then
		return
	end
	local tier, price = nextOffer()
	local bones = tonumber(LocalPlayer:GetAttribute(BONES_ATTRIBUTE)) or 0
	if tier and price and bones >= price then
		if self._shown ~= tier then
			self:_show(tier, price)
		end
	elseif self._shown then
		self:_hide()
	end
end

-- UNLOCK: the tier bought as its perk in the tree is (GunTierIncrease)
function GunUnlockController:_unlock()
	local tier, _, perkId = nextOffer()
	if not tier or tier ~= self._shown or os.clock() < self._busyUntil then
		return
	end
	self._busyUntil = os.clock() + PRESS_WAIT
	local tree = perkTree()
	local element = tree and tree.returnElement(perkId)
	GunTierIncrease(perkId, element)
end

--[=[
	A tier reached: bought from this card or in the tree, or the round
	starting over at the first. One bought here is told to the tree's
	package too, as a press in the tree tells it, so the tree shows the perk
	after it; one bought in the tree it knows of already. Only a step of one,
	as a purchase is.
]=]
function GunUnlockController:_tierChanged()
	local tier = reached()
	local before = self._lastTier
	self._lastTier = tier
	self._busyUntil = 0
	if before and tier == before + 1 then
		local tree = perkTree()
		local perkId = PERK_PREFIX .. tier
		if tree and tree.returnElement(perkId) and not tree.isPerkOwned(perkId) then
			tree.setPerkOwned(perkId, true)
		end
	end
	self:_refresh()
end

function GunUnlockController:onInit() end

function GunUnlockController:onStart()
	-- The HUD may be in the middle of being built by another controller:
	-- GameHud.get() waits for it
	task.spawn(function()
		if not self:_build(GameHud.get()) then
			return
		end
		self._lastTier = reached()

		local function refresh()
			self:_refresh()
		end
		LocalPlayer:GetAttributeChangedSignal(BONES_ATTRIBUTE):Connect(refresh)
		LocalPlayer:GetAttributeChangedSignal(GunTierPassConfig.Attribute):Connect(refresh)
		LocalPlayer:GetAttributeChangedSignal(TIER_ATTRIBUTE):Connect(function()
			self:_tierChanged()
		end)
		refresh()
	end)
end

return GunUnlockController
