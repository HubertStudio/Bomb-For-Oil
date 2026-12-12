-- GearPanel.bind(manager, screenGui, { Kind, Items, Tiers, Source }) gives the gear screens (Weapons, Bombs and
-- any made like them) their behavior and returns the panel. Each is a loadout window docked on the right of the
-- screen, so the player's character (holding what they equip) stays in view on the left: optional tier tabs
-- along the top, then a scrolling list with one row per item. The screen holds one hidden row named Template,
-- designed in Studio; this fills a copy of it for each item: the item in a lit art box, its tier, its name and
-- two stats, and one action:
--   not owned   a green button with the price, which buys it
--   owned       a gold EQUIP button
--   equipped    a green EQUIPPED badge (not a button), and the row is framed in gold
--
-- Items: { Id, Name, Art, Damage, Cooldown, FireRate?, Price, Tier, Label?, Color?, Rarity?, Robux?, Premium?,
-- Stats? }. Rarity
-- (one of RarityConfig's: Common ... Mythic) is the small label over the name, in its colour, in place of the tier or
-- kind (the user, 12-04); Label still wins over it (PREMIUM). Price nil means
-- not for sale. FireRate, in shots a second, shows in a third stat slot named FireRate, after Damage and Cooldown, on
-- a screen whose row template has one -- the guns' (the user, 12-08) -- put away for an item without one. Stats: up to
-- two { Label, Value, Icon?, Color? } (three on a row with a FireRate slot) shown in the row's stat slots in place
-- of Damage and Cooldown -- a totem's buffs, say -- a slot left without one put away. Label replaces the tier or
-- kind over the name, and Color the tier's colour on it and on the glow in the art
-- box (a premium bomb's gold); Robux items are bought with Robux (no money check; source.price gives what their
-- button says), on a gold button by the Robux icon -- the buttons' Gold is buying with Robux (GameButton). A Premium
-- item's row is dressed as one (premiumRow): honey gold in place of the wood, framed in gold with a light running
-- round it, and a glint passing over it now and then -- equipped or not. Tiers: { { Name, Color } }, or nil for no
-- tabs.
--
-- def.Content: the frame holding the List (and tabs) when it isn't the window's Content: a second page of the same
-- window, such as the Weapons screen's skins page. The window's Close is bound by the first panel only.
-- def.StyleTab(tab, selected)?: draws a tier tab picked or not, for a screen whose tabs aren't plain buttons (the
-- Weapons screen's hotbar slots); without it the picked tab is gold and the others dark.
-- def.LockMark: { AnchorPoint, Position, Size }?: where a locked tier's padlock sits on its tab, as shares of the tab
-- (the Weapons screen's: in the middle of the slot); without it, in the tab's top right corner.
--
-- Where ownership and money come from is the Source. Without one, Player attributes stand in, so the screens
-- work on their own:
--   Owns<Id> = true        the player owns item Id (items with Price 0 are always owned)
--   Equipped<Kind> = Id    the item equipped in this slot, e.g. EquippedWeapon = "G1T1"
--   Cash                   what the player can spend
-- Game code passes its own Source to panel:Load to use its data and server calls instead, and calls
-- panel:Refresh() when that data changes:
--   owns(item) -> bool, equipped(item) -> bool, money() -> number?
--   buy(item), equip(item)                  after a press (buy only when the player can afford it)
--   preview(row, item)?                     draws the item in its row instead of the item's Art image
--   inspect(item)?                          pressing the row (anywhere but its buttons; the user, 12-04: not only
--                                           its picture) shows the item off (on the character)
--   tier(index)?                            the player picked a tier tab
--   customize(item)?                        an owned item's row shows its Skins button (if the row has one),
--                                           which calls this
--   price(item)? -> string?                 the text on a Robux item's buy button (its price once known)
--   locked(tier)? -> { Call?, Robux?, Title? }?  a tier the player hasn't unlocked (a game pass's, say), nil while
--                                           it's open: its tab wears a padlock, and its items are all under a lock,
--                                           their buttons put away -- a dark veil over the list with Title ("Buy Tier
--                                           5") centred over a big padlock in the middle and, under it, Call (a
--                                           price, say) on a gold button, by the Robux icon when Robux is true
--   unlock(tier)?                           a press anywhere on that lock: offer what unlocks the tier
--
-- panel.Tier is the tier tab showing (or nil when the screen has none).

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local UI = script.Parent.Parent
local Draw = require(UI.Draw)
local Art = require(UI.Art)
local Sound = require(UI.Sound)
local GameButton = require(script.Parent.GameButton)
local Padlock = require(script.Parent.Padlock)
local Toasts = require(script.Parent.Toasts)
local RarityConfig = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("configs"):WaitForChild("RarityConfig"))

local GearPanel = {}

local C = Draw.Colors

-- How much of a locked tier's items shows through the dark veil over them
local VEIL = 0.42
-- The lock's padlock and price button together, in design pixels (PixelScale), and the padlock's share of their
-- height (the button's is the bottom LOCK_PRICE of it)
local LOCK_W, LOCK_H = 240, 210
local LOCK_PADLOCK, LOCK_PRICE = 0.6, 0.3
-- The lock's Title over the padlock: its height and its width as shares of the lock's, its words' size (design
-- pixels, as the row's name)
local LOCK_TITLE_H, LOCK_TITLE_W, LOCK_TITLE_TEXT = 0.22, 1.6, 30
-- A row pressed anywhere (inspect): its art box grows a touch on hover and dips while pressed, as Draw.hoverable's
-- buttons do
local ROW_HOVER, ROW_PRESS = 1.05, 0.95
local ROW_TWEEN = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- A premium item's row (premiumRow; the user, 11-22: "something more premium, so players get the feeling of
-- premium items" -- in gold, not purple). The wood only darkens under a tint, so its plate and art box are the
-- cream plate tinted: honey gold, the art box a deep bronze. At rest the glint over the plate holds it at
-- PREMIUM_REST of its colour, and lets it all through as it passes -- a lighter band crossing it like light on
-- polished gold, GLINT_TIME long, every GLINT_EVERY seconds -- so PREMIUM_PLATE is the gold wanted over
-- PREMIUM_REST. A shade deeper than the gold buttons (EQUIP, a Robux price), so they still stand out on it.
local PREMIUM_PLATE = Color3.fromRGB(200, 136, 38) -- rests at about (159, 102, 25) on the cream
local PREMIUM_ART = Color3.fromRGB(100, 62, 16) -- about (94, 55, 12)
local PREMIUM_REST = 0.85
local GLINT_TIME, GLINT_EVERY = 1.1, 3.2
-- A thin dark edge round it (PREMIUM_EDGE design pixels), then its frame of bright gold just inside (PREMIUM_RIM),
-- rounded as the plate is (a share of the row's height), with a light going round it once every RIM_TURN seconds
local PREMIUM_EDGE, PREMIUM_RIM, PREMIUM_ROUND, RIM_TURN = 1.5, 3, 0.075, 4
local RIM_DEEP, RIM_MID = Color3.fromRGB(226, 158, 52), Color3.fromRGB(255, 226, 140)
local RIM_LIGHT = Color3.fromRGB(255, 252, 232)
-- Its words over the gold: PREMIUM over the name near white, the small caps labels cream (the screens' gold and
-- muted labels would be lost on it)
local PREMIUM_KIND, PREMIUM_LABEL = Color3.fromRGB(255, 250, 236), Color3.fromRGB(255, 238, 200)

-- Stacks `frames` from the top of a scrolling `list` whose RowHeight, RowGap and DesignHeight attributes give its
-- rows in design pixels, as shares of its canvas. (Roblox measures CanvasSize scale against the list's parent, not
-- the list: width 0 makes the canvas as wide as the list's window, and the height is the list's own height times
-- total / DesignHeight.)
function GearPanel.stack(list: ScrollingFrame, frames: { GuiObject })
	local rowH = list:GetAttribute("RowHeight") :: number
	local gap = list:GetAttribute("RowGap") :: number
	local listH = list:GetAttribute("DesignHeight") :: number
	local total = math.max(#frames * (rowH + gap) - gap, listH)
	list.CanvasSize = UDim2.fromScale(0, total / listH * list.Size.Y.Scale)
	for i, frame in frames do
		frame.Position = UDim2.fromScale(0, (i - 1) * (rowH + gap) / total)
	end
	list.CanvasPosition = Vector2.new(0, 0)
end

-- A fire rate in shots a second as a row's FIRE RATE shows it: one decimal at most, then /s (10/s, 12.5/s, 1.3/s)
local function perSecond(rate: number): string
	return (string.gsub(string.format("%.1f", rate), "%.0$", "")) .. "/s"
end

-- The buy button's style for a tickets price on a row copied from a Robux template (the skins page's: its Buy is
-- gold with the Robux icon, made so in Studio), as the guns' tickets prices are
local TICKETS_STYLE = "Green"

--[=[
	`button` (a copy of a Robux template's Buy, the skins page's) made a tickets price: the template's Robux icon
	swapped for the shop's money art ("cash", drawn as tickets by TicketsController) and green, as on the guns' rows.
	Returns whether it changed anything (a button already showing tickets is left as it is).
]=]
local function ticketsButton(button: GuiObject): boolean
	local slot = button:FindFirstChild("IconSlot", true)
	if not (slot and (slot:FindFirstChild("g_robux") or slot:FindFirstChild("Robux"))) then
		return false
	end
	slot:ClearAllChildren()
	local cash = Instance.new("ImageLabel")
	cash.Name = "cash"
	cash.BackgroundTransparency = 1
	cash.AnchorPoint = Vector2.new(0.5, 0.5)
	cash.Position = UDim2.fromScale(0.5, 0.5)
	cash.Size = UDim2.fromScale(1, 1)
	cash.ScaleType = Enum.ScaleType.Fit
	cash.Parent = slot
	pcall(Art.swap, cash, "cash")
	GameButton.setStyle(button, TICKETS_STYLE)
	return true
end

--[=[
	`button` (a copy of a row's Buy) made a Robux price: gold, the Robux icon (g_robux, dark on the gold) in place
	of the shop's tickets. A button already showing it -- the skins page's, made so in Studio -- is left as it is.
]=]
local function robuxButton(button: GuiObject)
	local slot = button:FindFirstChild("IconSlot", true)
	if slot and (slot:FindFirstChild("g_robux") or slot:FindFirstChild("Robux")) then
		return
	end
	GameButton.setStyle(button, "Gold")
	if slot then
		slot:ClearAllChildren()
		local robux = Instance.new("ImageLabel")
		robux.Name = "Robux"
		robux.BackgroundTransparency = 1
		robux.AnchorPoint = Vector2.new(0.5, 0.5)
		robux.Position = UDim2.fromScale(0.5, 0.5)
		robux.Size = UDim2.fromScale(1, 0.62)
		robux.ScaleType = Enum.ScaleType.Fit
		pcall(Art.swap, robux, "g_robux")
		robux.ImageColor3 = C.Dark
		robux.Parent = slot
	end
end

--[=[
	`frame` (a row) dressed as a premium item's: its plate and art box the cream plate tinted gold and bronze, a
	glint (a UIGradient on the plate, which only it shows) crossing it now and then, a dark edge and a bright gold
	frame round it with a light going round, and its words in near white and cream. The plate stays this way
	equipped or not (panel:Refresh): the EQUIPPED badge says which. The glint and the light run until the row is
	gone.
]=]
local function premiumRow(frame: ImageLabel)
	Art.swap(frame, "plate_cream")
	frame.ImageColor3 = PREMIUM_PLATE
	local art = frame:FindFirstChild("Art")
	if art and art:IsA("ImageLabel") then
		Art.swap(art, "plate_cream")
		art.ImageColor3 = PREMIUM_ART
	end
	local kind = frame:FindFirstChild("Kind")
	if kind then
		Draw.setColor(kind, PREMIUM_KIND)
	end
	local stats = frame:FindFirstChild("Stats")
	for _, stat in if stats then stats:GetChildren() else {} do
		local label = stat:FindFirstChild("Label")
		if label then
			Draw.setColor(label, PREMIUM_LABEL)
		end
	end

	-- The glint: off to the left at rest, the whole plate at PREMIUM_REST; a lighter band sweeps across to the
	-- right, then waits
	local rest = Color3.new(PREMIUM_REST, PREMIUM_REST, PREMIUM_REST)
	local glint = Instance.new("UIGradient")
	glint.Name = "PremiumGlint"
	glint.Rotation = 20
	glint.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, rest),
		ColorSequenceKeypoint.new(0.4, rest),
		ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.6, rest),
		ColorSequenceKeypoint.new(1, rest),
	})
	glint.Offset = Vector2.new(-1, 0)
	glint.Parent = frame
	local sweep = TweenService:Create(
		glint,
		TweenInfo.new(GLINT_TIME, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
		{ Offset = Vector2.new(1, 0) }
	)
	task.spawn(function()
		while frame.Parent do
			glint.Offset = Vector2.new(-1, 0)
			sweep:Play()
			task.wait(GLINT_TIME + GLINT_EVERY)
		end
	end)

	-- Inside the row's edge, both (the list clips whatever is drawn past its edges): the dark edge at it, and the
	-- gold frame just inside that, PREMIUM_EDGE in -- as shares of the row, whose shape is fixed (its
	-- UIAspectRatioConstraint), and whose height is RowHeight design pixels
	local aspect = frame:FindFirstChildOfClass("UIAspectRatioConstraint")
	local wide = if aspect then aspect.AspectRatio else 4.76
	local rowH = (frame.Parent and frame.Parent:GetAttribute("RowHeight")) or 116
	local function ring(name: string, inset: number, thickness: number): UIStroke
		local holder = Instance.new("Frame")
		holder.Name = name
		holder.BackgroundTransparency = 1
		holder.AnchorPoint = Vector2.new(0.5, 0.5)
		holder.Position = UDim2.fromScale(0.5, 0.5)
		holder.Size = UDim2.fromScale(1 - 2 * inset / rowH / wide, 1 - 2 * inset / rowH)
		holder.ZIndex = frame.ZIndex + 1
		local round = Instance.new("UICorner")
		round.CornerRadius = UDim.new(PREMIUM_ROUND, 0)
		round.Parent = holder
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner
		stroke.Thickness = thickness
		stroke:SetAttribute("PxThickness", thickness)
		stroke.Parent = holder
		holder.Parent = frame
		return stroke
	end
	local edge = ring("PremiumEdge", 0, PREMIUM_EDGE)
	edge.Color = C.Ink
	edge.Transparency = 0.15
	-- The gold frame's light going round: a gold gradient on its stroke, turning
	local stroke = ring("PremiumRim", PREMIUM_EDGE, PREMIUM_RIM)
	stroke.Color = Color3.new(1, 1, 1)
	local light = Instance.new("UIGradient")
	light.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, RIM_DEEP),
		ColorSequenceKeypoint.new(0.38, RIM_MID),
		ColorSequenceKeypoint.new(0.5, RIM_LIGHT),
		ColorSequenceKeypoint.new(0.62, RIM_MID),
		ColorSequenceKeypoint.new(1, RIM_DEEP),
	})
	light.Parent = stroke
	TweenService:Create(light, TweenInfo.new(RIM_TURN, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), {
		Rotation = 360,
	}):Play()
end

-- Player attributes, for when no game data is hooked up.
local function attributeSource(kind: string)
	local player = Players.LocalPlayer
	local slot = "Equipped" .. kind
	local source = {}
	function source.owns(item)
		return item.Price == 0 or player:GetAttribute("Owns" .. item.Id) == true
	end
	function source.equipped(item)
		return player:GetAttribute(slot) == item.Id
	end
	function source.money()
		local cash = player:GetAttribute("Cash")
		return if typeof(cash) == "number" then cash else nil
	end
	function source.buy(item)
		print(string.format("Buy %s for $%s: needs server code", item.Name, Draw.commas(item.Price)))
		local cash = source.money()
		if cash then
			player:SetAttribute("Cash", cash - item.Price)
		end
		player:SetAttribute("Owns" .. item.Id, true)
	end
	function source.equip(item)
		print(string.format("Equip %s", item.Name))
		player:SetAttribute(slot, item.Id)
	end
	return source
end

function GearPanel.bind(manager, gui: ScreenGui, def)
	local player = Players.LocalPlayer
	local window = gui.Fade.Root.Holder.Window
	local content = def.Content or window.Content
	local list = content.List :: ScrollingFrame
	local template = list.Template


	local panel = { Tier = nil }
	local rows = {}
	local current = def
	local source = def.Source

	-- What locks `tier` (source.locked: { Call? }), or nil while it's open, or on a screen without tiers
	local function tierLock(tier: number?)
		if tier and current.Tiers and source.locked then
			return source.locked(tier)
		end
		return nil
	end

	-- Offers what unlocks `tier` (source.unlock): a press on its lock
	local function unlock(tier: number?)
		if tier and source.unlock and tierLock(tier) then
			source.unlock(tier)
		end
	end

	-- The lock over a locked tier's items: a dark veil with a gold rim over the whole list, one button all over (a
	-- press anywhere on it offers what unlocks the tier), with a big padlock (Padlock) in the middle and under it a
	-- gold button with the price (source.locked's Call, by the Robux icon). Made the first time a locked tier
	-- shows, in the list with the rows; placeLock lays it over them.
	local lock = nil
	local function lockOver(): GuiObject
		if lock then
			return lock
		end
		local veil = Instance.new("TextButton")
		veil.Name = "TierLock"
		veil.Text = ""
		veil.AutoButtonColor = false
		veil.BorderSizePixel = 0
		veil.BackgroundColor3 = C.Ink
		veil.BackgroundTransparency = VEIL
		veil.ZIndex = 10
		veil.Visible = false
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.03, 0)
		corner.Parent = veil
		-- (its rim inside it: the list clips whatever is drawn past its edges)
		local rim = Instance.new("UIStroke")
		rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		rim.BorderStrokePosition = Enum.BorderStrokePosition.Inner
		rim.Color = C.Gold
		rim.Transparency = 0.35
		rim.Thickness = 2.5
		rim:SetAttribute("PxThickness", 2.5)
		rim.Parent = veil

		-- The padlock and the price together, kept in proportion wherever placeLock puts them
		local group = Instance.new("Frame")
		group.Name = "Lock"
		group.BackgroundTransparency = 1
		group.AnchorPoint = Vector2.new(0.5, 0.5)
		group.ZIndex = 11
		local shape = Instance.new("UIAspectRatioConstraint")
		shape.AspectRatio = LOCK_W / LOCK_H
		shape.Parent = group

		-- A warm glow behind the padlock
		local halo = Instance.new("ImageLabel")
		halo.Name = "Halo"
		halo.BackgroundTransparency = 1
		halo.AnchorPoint = Vector2.new(0.5, 0.5)
		halo.Position = UDim2.fromScale(0.5, LOCK_PADLOCK / 2)
		halo.Size = UDim2.fromScale(1, LOCK_PADLOCK * 1.5)
		halo.ImageColor3 = C.Gold
		halo.ImageTransparency = 0.45
		halo.ZIndex = 11
		pcall(Art.swap, halo, "glow")
		local round = Instance.new("UIAspectRatioConstraint")
		round.Parent = halo
		halo.Parent = group

		local padlock = Instance.new("Frame")
		padlock.Name = "Padlock"
		padlock.BackgroundTransparency = 1
		padlock.AnchorPoint = Vector2.new(0.5, 0)
		padlock.Position = UDim2.fromScale(0.5, 0)
		padlock.Size = UDim2.fromScale(1, LOCK_PADLOCK)
		padlock.ZIndex = 12
		Padlock.draw(padlock, 1)
		padlock.Parent = group

		-- The price, on the screen's own buy button made gold, by the Robux icon in place of the shop's tickets --
		-- as a skin's Robux price is (the skins page's g_robux, dark on the gold)
		local price = template.Buy:Clone()
		price.Name = "Price"
		price.Visible = true
		price.AnchorPoint = Vector2.new(0.5, 1)
		price.Position = UDim2.fromScale(0.5, 1)
		price.Size = UDim2.fromScale(0.66, LOCK_PRICE)
		price.ZIndex = 12
		robuxButton(price)
		GameButton.bind(price, function()
			unlock(panel.Tier)
		end)
		price.Parent = group

		group.Parent = veil

		-- Its Title (source.locked's), centred over the padlock, in the rows' own name lettering (the template's
		-- Title), centred
		local title = template.Title:Clone()
		title.Name = "LockTitle"
		title.AnchorPoint = Vector2.new(0.5, 1)
		title.Position = UDim2.fromScale(0.5, -0.02)
		title.Size = UDim2.fromScale(LOCK_TITLE_W, LOCK_TITLE_H)
		title.ZIndex = 12
		title.Visible = false
		for _, label in title:GetChildren() do
			if label:IsA("TextLabel") then
				label.TextXAlignment = Enum.TextXAlignment.Center
				label.TextSize = LOCK_TITLE_TEXT
				label:SetAttribute("PxTextSize", LOCK_TITLE_TEXT)
				label.ZIndex = 12
			end
		end
		title.Parent = group

		veil.Activated:Connect(function()
			Sound.play("press")
			unlock(panel.Tier)
		end)
		veil.Parent = list
		lock = veil
		return veil
	end

	-- The lock's price as `info` (source.locked's) gives it now: its Call, by the Robux icon when it's Robux
	local function showPrice(info)
		local price = lock.Lock.Price
		price.Cap.Face.Row.Word.Text = info.Call or "UNLOCK"
		local title = lock.Lock:FindFirstChild("LockTitle")
		if title then
			title.Visible = info.Title ~= nil
			if info.Title then
				Draw.setText(title, string.upper(info.Title))
			end
		end
		local slot = price:FindFirstChild("IconSlot", true)
		if slot and slot:IsA("GuiObject") then
			slot.Visible = info.Robux == true
		end
	end

	-- The lock laid over the `count` rows showing of a locked tier (`info`: what source.locked says of it), or put
	-- away for an open one: over the whole list, its rows and down to its bottom -- measured as GearPanel.stack
	-- places the rows, in design pixels as shares of the list's canvas -- with its padlock and price in the middle
	-- of the part of it in view while the list is scrolled to the top.
	local locking = false -- whether the rows showing are a locked tier's, under the lock
	local function placeLock(info, count: number)
		locking = info ~= nil
		if not info then
			if lock then
				lock.Visible = false
			end
			return
		end
		local veil = lockOver()
		local rowH = list:GetAttribute("RowHeight") :: number
		local gap = list:GetAttribute("RowGap") :: number
		local listH = list:GetAttribute("DesignHeight") :: number
		local total = math.max(count * (rowH + gap) - gap, listH)
		veil.Position = UDim2.fromScale(0, 0)
		veil.Size = UDim2.fromScale(template.Size.X.Scale, 1)
		local group = veil.Lock
		group.Position = UDim2.fromScale(0.5, math.min(total, listH) / 2 / total)
		group.Size = UDim2.fromScale(1, math.min(LOCK_H / total, 0.9))
		showPrice(info)
		veil.Visible = true
	end

	-- Shows the rows of one tier (or all of them), stacked from the top: a locked tier's under its lock.
	local function show(tier: number?)
		local shown = {}
		for _, entry in rows do
			local visible = tier == nil or entry.Item.Tier == tier
			entry.Frame.Visible = visible
			if visible then
				table.insert(shown, entry.Frame)
			end
		end
		GearPanel.stack(list, shown)
		placeLock(tierLock(tier), #shown)
	end

	-- A padlock on each locked tier's tab (def.LockMark places it), as the tiers stand now
	local function markTabs()
		local spot = def.LockMark or {}
		for i = 1, 9 do
			local tab = content:FindFirstChild("Tier" .. i .. "Tab")
			if tab then
				local isLocked = current.Tiers ~= nil and current.Tiers[i] ~= nil and tierLock(i) ~= nil
				local mark = tab:FindFirstChild("TabLock")
				if isLocked and not mark then
					mark = Instance.new("Frame")
					mark.Name = "TabLock"
					mark.BackgroundTransparency = 1
					mark.AnchorPoint = spot.AnchorPoint or Vector2.new(1, 0)
					mark.Position = spot.Position or UDim2.fromScale(1.02, -0.08)
					mark.Size = spot.Size or UDim2.fromScale(0.42, 0.42)
					mark.ZIndex = tab.ZIndex + 5
					local square = Instance.new("UIAspectRatioConstraint")
					square.Parent = mark
					Padlock.draw(mark, 1)
					mark.Parent = tab
				end
				if mark then
					mark.Visible = isLocked
				end
			end
		end
	end

	function panel:Refresh()
		-- What there is to spend, for the prices: one too high for it is grey (GameButton's Gray), and back in the
		-- template's own style once it can be paid (the user, 11-22: "if i have not enough tickets, the buttons
		-- should be gray"). nil -- no money to count, a Robux shop -- leaves every price as it is.
		local money = source.money()
		local payable = template.Buy:GetAttribute("Style") or "Green"
		for _, entry in rows do
			local price = entry.Item.Price
			if not entry.Item.Robux and type(price) == "number" then
				local style = if type(money) == "number" and money < price then "Gray"
					elseif entry.ticketsStyle then entry.ticketsStyle
					else payable
				if entry.buyStyle ~= style then
					entry.buyStyle = style
					GameButton.setStyle(entry.Frame.Buy, style)
				end
			end
			-- A locked tier's items, all under its lock, show none of their buttons
			local locked = tierLock(entry.Item.Tier) ~= nil
			local isOwned, isEquipped = source.owns(entry.Item), source.equipped(entry.Item)
			-- (a premium row keeps its gold plate, tinted, equipped or not: premiumRow)
			Art.swap(entry.Frame, if entry.Item.Premium then "plate_cream"
				elseif isEquipped and not locked then "plate_on"
				else "plate")
			entry.Frame.Buy.Visible = not isOwned and not locked
			entry.Frame.Equip.Visible = isOwned and not isEquipped and not locked
			entry.Frame.Equipped.Visible = isEquipped and not locked
			local skins = entry.Frame:FindFirstChild("Skins")
			if skins then
				skins.Visible = source.customize ~= nil and isOwned and not locked
			end
			if entry.Item.Robux and source.price then
				entry.Frame.Buy.Cap.Face.Row.Word.Text = source.price(entry.Item) or "..."
			end
		end
		-- The tier showing locked or unlocked since (its pass just bought, say): its rows stacked again, under the
		-- lock or free of it; still locked, the lock's price as it is now (read since)
		local info = tierLock(panel.Tier)
		if (info ~= nil) ~= locking then
			show(panel.Tier)
		elseif info and lock then
			showPrice(info)
		end
		markTabs()
	end

	local function select(index: number)
		panel.Tier = index
		for i in current.Tiers do
			local tab = content["Tier" .. i .. "Tab"]
			if def.StyleTab then
				def.StyleTab(tab, i == index)
			else
				GameButton.setStyle(tab, if i == index then "Gold" else "Dark")
			end
		end
		show(index)
		markTabs()
	end

	local function makeRow(item, order: number)
		local tier = current.Tiers and current.Tiers[item.Tier]
		local frame = template:Clone()
		frame.Name = item.Id
		frame.LayoutOrder = order
		frame.Art.Inside.glow.ImageColor3 = item.Color or (if tier then tier.Color else Color3.fromRGB(255, 196, 110))
		-- The small label over the name: its Label (PREMIUM), else its rarity in its colour, else its tier or kind
		local rarityColor = RarityConfig.color(item.Rarity)
		local kindText = item.Label or (if rarityColor then item.Rarity elseif tier then tier.Name else current.Kind)
		Draw.setText(frame.Kind, string.upper(kindText))
		Draw.setColor(frame.Kind, item.Color or rarityColor or (if tier then tier.Color else C.Muted))
		Draw.setText(frame.Title, item.Name)
		if item.Stats then
			-- Its own stats in the slots, in place of damage and cooldown (and fire rate): each one's label, icon
			-- (tinted) and value; a slot with none put away
			for i, slotName in { "Damage", "Cooldown", "FireRate" } do
				local slot = frame.Stats:FindFirstChild(slotName)
				local stat = item.Stats[i]
				if slot then
					slot.Visible = stat ~= nil
					if stat then
						Draw.setText(slot.Label, string.upper(stat.Label))
						slot.Row.Word.Text = stat.Value
						local icon = slot.Row.IconSlot:FindFirstChildWhichIsA("ImageLabel")
						if icon and stat.Icon then
							pcall(Art.swap, icon, stat.Icon)
							icon.ImageColor3 = stat.Color or Color3.new(1, 1, 1)
						end
					end
				end
			end
		else
			frame.Stats.Damage.Row.Word.Text = if item.Damage then tostring(item.Damage) else "-"
			frame.Stats.Cooldown.Row.Word.Text = if item.Cooldown then string.format("%.1fs", item.Cooldown) else "-"
			-- FIRE RATE, on a row that has a slot for it (the guns'): shots a second; put away for an item without one
			local rate = frame.Stats:FindFirstChild("FireRate")
			if rate then
				rate.Visible = item.FireRate ~= nil
				if item.FireRate then
					rate.Row.Word.Text = perSecond(item.FireRate)
				end
			end
		end
		frame.Buy.Cap.Face.Row.Word.Text = if item.Robux then "..."
			elseif item.Price then Draw.Currency .. Draw.commas(item.Price)
			else "-"
		local ticketsStyle = nil -- (the green of a tickets price on a Robux template's row: ticketsButton)
		if item.Robux then
			robuxButton(frame.Buy)
		elseif item.Price and item.Price > 0 and ticketsButton(frame.Buy) then
			ticketsStyle = TICKETS_STYLE
		end

		GameButton.bind(frame.Buy, function()
			local money = source.money()
			-- (the button's own click is the press's one sound, the user, 11-23: "only 1 type of sound for each
			-- action")
			if item.Robux then
				source.buy(item)
				return
			end
			-- Not enough tickets: said on screen, with the error sound (the user, 11-23: the gameplay place's error
			-- notification, Toasts)
			if item.Price and money and money < item.Price then
				Toasts.cantAfford()
				return
			end
			if item.Price == nil then
				Sound.play("denied")
				print(string.format("Can't buy %s: not for sale", item.Name))
				return
			end
			source.buy(item)
		end)
		GameButton.bind(frame.Equip, function()
			source.equip(item)
		end)
		local skins = frame:FindFirstChild("Skins")
		if skins then
			GameButton.bind(skins, function()
				if source.customize then
					source.customize(item)
				end
			end)
		end
		if source.inspect then
			-- The whole row is one button: a see-through Hit under everything in it (the art box and words aren't
			-- buttons, so a press goes through them to it), while its Buy / EQUIP / SKINS buttons, drawn over it, keep
			-- their own presses. The art box grows on hover and dips while pressed.
			local hit = Instance.new("TextButton")
			hit.Name = "Hit"
			hit.Text = ""
			hit.AutoButtonColor = false
			hit.BackgroundTransparency = 1
			hit.Size = UDim2.fromScale(1, 1)
			hit.ZIndex = 0
			hit.Parent = frame
			local grow = frame.Art:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
			grow.Parent = frame.Art
			local function to(value: number)
				TweenService:Create(grow, ROW_TWEEN, { Scale = value }):Play()
			end
			hit.MouseEnter:Connect(function()
				to(ROW_HOVER)
			end)
			hit.MouseLeave:Connect(function()
				to(1)
			end)
			hit.MouseButton1Down:Connect(function()
				to(ROW_PRESS)
			end)
			hit.MouseButton1Up:Connect(function()
				to(ROW_HOVER)
			end)
			hit.Activated:Connect(function()
				Sound.play("press")
				source.inspect(item)
			end)
		end
		frame.Parent = list
		-- (once in the list: its glint runs while the row is there)
		if item.Premium then
			premiumRow(frame)
		end
		if source.preview then
			source.preview(frame, item)
		else
			Art.swap(frame.Art.Item, item.Art)
		end
		table.insert(rows, { Frame = frame, Item = item, ticketsStyle = ticketsStyle })
	end

	-- (Re)builds the rows: from the screen's own items at first, from the game's once it calls Load.
	function panel:Load(newDef)
		current = newDef
		current.Kind = current.Kind or def.Kind
		source = current.Source or attributeSource(current.Kind)
		for _, entry in rows do
			entry.Frame:Destroy()
		end
		table.clear(rows)
		for i, item in current.Items do
			makeRow(item, i)
		end
		if current.Tiers then
			-- Open on the tier of whatever is equipped.
			local start = 1
			for _, item in current.Items do
				if source.equipped(item) then
					start = item.Tier or start
					break
				end
			end
			select(start)
		else
			panel.Tier = nil
			show(nil)
		end
		panel:Refresh()
	end

	-- Tier tabs (Tier1Tab, Tier2Tab, ... in the screen): each shows only its tier's rows.
	for i = 1, 9 do
		local tab = content:FindFirstChild("Tier" .. i .. "Tab")
		if tab then
			GameButton.bind(tab, function()
				if current.Tiers and current.Tiers[i] then
					select(i)
					if source.tier then
						source.tier(i)
					end
				end
			end)
		end
	end

	if not def.Content then
		GameButton.bind(window.Close, function()
			manager:Close()
		end)
	end

	panel:Load(def)
	-- The stand-in data changes through Player attributes.
	player.AttributeChanged:Connect(function(name: string)
		if current.Source == nil and (name == "Equipped" .. current.Kind or string.sub(name, 1, 4) == "Owns") then
			panel:Refresh()
		end
	end)
	return panel
end

return GearPanel
