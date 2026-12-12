--!nonstrict

--[=[
	The upgrade tree's info card: put the mouse on a perk and a card stands
	beside it (the user, 11-11: "an info frame for when i hover the mouse over
	a perk in the upgrade tree ... with a small description on what that perk
	gives you"):

	  a small medallion in the family's colour, and the perk's name and tier
	  what it gives you, in a line or two (treeSkin's FAMILIES, Text)
	  the family's amount without it and with it, in two wells
	  its price in bones -- red while there aren't enough -- or OWNED, or what
	  stands in the way: a pass it wants (Gun Tier V's Tier V Pass), the tier
	  before it not bought yet, or nothing selling it yet

	Drawn in the HUD's kit (UiBuild), on a screen of its own over the tree's,
	at the HUD's scale rather than the tree's zoom. Beside the perk's right
	edge -- its left, near the screen's right -- level with its ring, kept on
	the screen; it follows the perk as the tree is dragged and zoomed, and as
	the package grows it under the mouse. It pops out of the perk's side.

	The perk under the mouse is found each frame from where the perks are drawn
	(their squares, the nearest ring where two overlap), not from their
	InputBegan / InputEnded: those miss a perk that moves or shrinks away under
	a still mouse, and the card would stay up. None while the mouse is on
	something over the perks (`blockers`: the stats panel, the screen's header
	and hint). Mouse only: a touch screen has no hover.

	  perkInfoCard.attach(service, blockers?)   once the tree is dressed
	                                            (UpgradeTreeController)
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Profiler = shared("Profiler")
local UiArt = shared("UiArt")
local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local treeSkin = shared("treeSkin")

local LocalPlayer = Players.LocalPlayer
local C = UiDraw.Colors
local F = UiDraw.Fonts

-- Its screen: over the tree (the package's PerkTreeUI is at 0), under the
-- messages (Notifications, 1001)
local DISPLAY_ORDER = 20

-- The card, in design pixels (UiBuild's 1600 x 900): its width, and the
-- padding inside its rim
local W, PAD = 300, 22
-- The medallion's centre, its ring, wood face and picture
local MEDALLION = Vector2.new(34, 32)
local RING, FACE, ICON = 40, 30, 22
-- The title beside the medallion
local TITLE_X, TITLE_Y, TITLE_H, TITLE_SIZE = 64, 18, 28, 21
-- What it gives, from here down, as many lines as it takes
local TEXT_Y, TEXT_SIZE = 58, 15
-- The amounts before and after, the arrow between them
local WELL_W, WELL_H, WELL_GAP, VALUE_SIZE, ARROW = 112, 30, 32, 16, 18
-- The price, or what stands in the way
local STATUS_H, STATUS_SIZE, STATUS_ICON = 26, 17, 22
-- Between the rows, and under the last
local GAP, BOTTOM = 10, 16
-- From the perk's edge, and kept off the screen's
local AWAY, MARGIN = 10, 12

-- A perk's ring, down its square (treeSkin's G.ringCentre)
local RING_Y = 0.46
-- A perk smaller than this share of its canvas is growing in or shrinking
-- away (treeSkin's pipes go by the same)
local SHOWN_SCALE = 0.01

-- On a touch screen: the card this much bigger (its words were 9 points on a
-- phone), and how far, in pixels, a held finger may wander and still be
-- reading the perk under it rather than looking round the tree
local TOUCH_CARD_SCALE = 1.3
local TOUCH_SLOP = 12

-- Out of the perk's side
local POP = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local POP_FROM = 0.9

-- The words' font as an Enum.Font, to measure their lines with
local BODY_FONT = (function()
	local ok, font = pcall(function()
		return (Enum.Font :: any).BuilderSansBold
	end)
	return if ok and font then font else Enum.Font.GothamBold
end)()

-- How tall `text` runs at `size` in a box `width` wide, in the same pixels
local function textHeight(text: string, size: number, width: number): number
	local ok, bounds = pcall(TextService.GetTextSize, TextService, text, size, BODY_FONT, Vector2.new(width, 1000))
	if ok then
		return bounds.Y
	end
	return size * 1.3 * math.max(1, math.ceil(#text * size * 0.5 / width))
end

local function bones(): number
	return tonumber(LocalPlayer:GetAttribute("Bones")) or 0
end

local function gradient(frame: GuiObject, colors: ColorSequence)
	local shade = Instance.new("UIGradient")
	shade.Color = colors
	shade.Rotation = 90
	shade.Parent = frame
end

local function disc(parent: Instance, name: string, size: number, color: Color3, z: number): Frame
	local frame = UiBuild.box(parent, { x = MEDALLION.X, y = MEDALLION.Y, w = size, h = size, ax = 0.5, ay = 0.5 }, name)
	frame.BackgroundTransparency = 0
	frame.BackgroundColor3 = color
	frame.ZIndex = z
	UiBuild.corner(frame)
	return frame
end

--[=[
	A card for one perk on `gui`. Returns the card (a UiBuild cluster, anchored
	at its middle left or right by place), its body (popped), its height in
	design pixels, and refresh(): its last row again, from what is owned and
	the bones there are.
]=]
local function build(gui: ScreenGui, info, isOwned: (string) -> boolean, perkId: string)
	local look = treeSkin.Look
	local textW = W - PAD * 2
	local textH = math.ceil(textHeight(info.text or "", TEXT_SIZE, textW)) + 2
	local y = TEXT_Y + textH
	local wellY = nil
	if info.before and info.after then
		wellY = y + GAP
		y = wellY + WELL_H
	end
	local statusY = y + GAP
	local h = statusY + STATUS_H + BOTTOM

	local card = UiBuild.cluster(gui, "PerkInfo", Vector2.new(W, h), Vector2.new(0, 0.5), UDim2.fromScale(0, 0))
	local body = UiBuild.box(card, { x = 0, y = 0, w = W, h = h }, "Body")
	local pop = Instance.new("UIScale")
	pop.Scale = POP_FROM
	pop.Parent = body

	local plate = UiBuild.slice(body, { x = 0, y = 0, w = W, h = h }, "frame_rivet")
	plate.ZIndex = 1

	-- The perk in small: its family's ring round a wood face, and its picture
	local ring = disc(body, "Ring", RING, info.color, 2)
	gradient(ring, look.RingShade)
	UiBuild.stroke(ring, 2, C.Ink)
	local face = disc(body, "Face", FACE, Color3.new(1, 1, 1), 3)
	gradient(face, look.FaceWood)
	UiBuild.stroke(face, 1, look.FaceLine)
	local icon = UiBuild.image(body, { x = MEDALLION.X, y = MEDALLION.Y, w = ICON, h = ICON, ax = 0.5, ay = 0.5 }, info.art)
	icon.ImageColor3 = info.tint
	icon.Rotation = info.rotation
	icon.ZIndex = 4

	UiBuild.text(body, { x = TITLE_X, y = TITLE_Y, w = W - TITLE_X - PAD + 8, h = TITLE_H }, {
		text = info.title or "",
		size = TITLE_SIZE,
		font = F.Title,
		color = C.Title,
		align = "left",
		truncate = true,
		name = "Title",
		z = 4,
	})
	UiBuild.text(body, { x = PAD, y = TEXT_Y, w = textW, h = textH }, {
		text = info.text or "",
		size = TEXT_SIZE,
		font = F.Bold,
		color = C.Body,
		align = "left",
		wrap = true,
		outline = 1.5,
		name = "Gives",
		z = 4,
	})

	-- Before and after, each in a well, an arrow between
	if wellY then
		local afterX = PAD + WELL_W + WELL_GAP
		for _, well in { { x = PAD, value = info.before, color = C.Muted, name = "Before" }, { x = afterX, value = info.after, color = C.Title, name = "After" } } do
			local slot = UiBuild.slice(body, { x = well.x, y = wellY, w = WELL_W, h = WELL_H }, "well")
			slot.ZIndex = 2
			UiBuild.text(body, { x = well.x, y = wellY, w = WELL_W, h = WELL_H }, {
				text = well.value,
				size = VALUE_SIZE,
				color = well.color,
				outline = 1.5,
				name = well.name,
				z = 4,
			})
		end
		-- The chevron's art points down: turned to point at the after
		local arrow = UiBuild.glyph(body, {
			x = PAD + WELL_W + WELL_GAP / 2,
			y = wellY + WELL_H / 2,
			w = ARROW,
			h = ARROW,
			ax = 0.5,
			ay = 0.5,
		}, "g_chevron", C.Gold)
		arrow.Rotation = -90
		arrow.ZIndex = 4
	end

	-- The last row: a picture and words, swapped by refresh
	local statusIcon = UiBuild.glyph(body, {
		x = PAD + STATUS_ICON / 2,
		y = statusY + STATUS_H / 2,
		w = STATUS_ICON,
		h = STATUS_ICON,
		ax = 0.5,
		ay = 0.5,
	}, "ic_bones", Color3.new(1, 1, 1))
	statusIcon.ZIndex = 4
	local statusText = UiBuild.text(body, { x = PAD + STATUS_ICON + 8, y = statusY, w = W - PAD * 2 - STATUS_ICON - 8, h = STATUS_H }, {
		text = "",
		size = STATUS_SIZE,
		color = look.Afford,
		align = "left",
		outline = 1.5,
		name = "Status",
		z = 4,
	})

	local function refresh()
		local art, color, words
		if isOwned(perkId) then
			art, color, words = "g_check", C.Green, "OWNED"
		elseif info.pass and LocalPlayer:GetAttribute(info.passAttribute) ~= true then
			-- Wanting a pass not owned yet (Gun Tier V): pressed, the pass is
			-- offered (GunTierIncrease)
			art, color, words = "g_lock", C.Gold, ("Needs the %s"):format(info.pass)
		elseif not info.price then
			art, color, words = "g_lock", C.Muted, "Not for sale yet"
		elseif info.previous and not isOwned(info.previous) then
			art, color, words = "g_lock", C.Muted, ("Buy %s first"):format(info.previousTitle or "the tier before")
		else
			color = if bones() >= info.price then look.Afford else look.Short
			art, words = "ic_bones", UiDraw.commas(info.price)
		end
		UiArt.swap(statusIcon, art)
		-- The marks in the row's colour; a price's bone in its own, its words saying whether it can be paid
		statusIcon.ImageColor3 = if art == "ic_bones" then Color3.new(1, 1, 1) else color
		UiDraw.setText(statusText, words)
		UiDraw.setColor(statusText, color)
	end
	refresh()

	TweenService:Create(pop, POP, { Scale = 1 }):Play()
	return card, body, h, refresh
end

local perkInfoCard = {}

function perkInfoCard.attach(service, blockers: { GuiObject }?)
	-- Every perk with something to say, and the button the package drew it as
	local perks = {}
	local nodes: { [string]: GuiObject } = {}
	for perkId in service.getPerks() do
		local element = service.returnElement(perkId)
		local node = element and element._instance
		if node then
			nodes[perkId] = node
			local info = treeSkin.describe(perkId)
			if info then
				table.insert(perks, { perkId = perkId, node = node, info = info })
			end
		end
	end
	if #perks == 0 then
		warn("[Tree] no perks to show info cards for")
		return
	end

	-- Bought: the purchase marks the button (markPerkOwned)
	local function isOwned(perkId: string): boolean
		local node = nodes[perkId]
		return node ~= nil and node:GetAttribute("Owned") == true
	end

	local gui: ScreenGui? = nil
	-- { perk, card, body, height, connections }
	local shown = nil

	local function hide()
		if not shown then
			return
		end
		for _, connection in shown.connections do
			connection:Disconnect()
		end
		shown.card:Destroy()
		shown = nil
	end

	-- On something drawn over the perks
	local function blocked(mouse: Vector2): boolean
		for _, blocker in blockers or {} do
			if blocker.Parent and blocker.Visible then
				local at, size = blocker.AbsolutePosition, blocker.AbsoluteSize
				if mouse.X >= at.X and mouse.X <= at.X + size.X and mouse.Y >= at.Y and mouse.Y <= at.Y + size.Y then
					return true
				end
			end
		end
		return false
	end

	-- The perk whose square the mouse is in -- the nearest ring, where two
	-- squares overlap -- of those drawn whole
	local function under(mouse: Vector2)
		local best, nearest = nil, math.huge
		for _, perk in perks do
			local node = perk.node
			if not node.Visible or node.Size.X.Scale < SHOWN_SCALE then
				continue
			end
			local at, size = node.AbsolutePosition, node.AbsoluteSize
			if mouse.X < at.X or mouse.X > at.X + size.X or mouse.Y < at.Y or mouse.Y > at.Y + size.Y then
				continue
			end
			local distance = (mouse - (at + size * Vector2.new(0.5, RING_Y))).Magnitude
			if distance < nearest then
				best, nearest = perk, distance
			end
		end
		return best
	end

	local function show(perk)
		local card, body, height, refresh = build(gui :: ScreenGui, perk.info, isOwned, perk.perkId)
		-- Bigger on a touch screen, read at arm's length on a phone (place
		-- sizes it by the same)
		if not UserInputService.MouseEnabled then
			UiBuild.setClusterScale(card, TOUCH_CARD_SCALE)
		end
		local connections = {
			LocalPlayer:GetAttributeChangedSignal("Bones"):Connect(refresh),
			perk.node:GetAttributeChangedSignal("Owned"):Connect(refresh),
		}
		local before = perk.info.previous and nodes[perk.info.previous]
		if before then
			table.insert(connections, before:GetAttributeChangedSignal("Owned"):Connect(refresh))
		end
		-- The pass it wants bought while the card is up
		if perk.info.passAttribute then
			table.insert(connections, LocalPlayer:GetAttributeChangedSignal(perk.info.passAttribute):Connect(refresh))
		end
		shown = { perk = perk, card = card, body = body, height = height, connections = connections }
	end

	-- Beside the perk, level with its ring, on the screen. Worked out in
	-- design pixels times the HUD's scale (UiBuild.cluster's), not read off
	-- the card: a card made this frame has no size yet.
	local function place()
		local screen = gui :: ScreenGui
		local node = shown.perk.node
		local at, size = node.AbsolutePosition, node.AbsoluteSize
		local origin, extent = screen.AbsolutePosition, screen.AbsoluteSize
		local scale = UiBuild.boost() * math.min(extent.X / UiBuild.CANVAS.X, extent.Y / UiBuild.CANVAS.Y)
		if not UserInputService.MouseEnabled then
			scale *= TOUCH_CARD_SCALE
		end
		local card = Vector2.new(W, shown.height) * scale
		local away, margin = AWAY * scale, MARGIN * scale

		local x, side = at.X + size.X + away, 0
		if x + card.X > origin.X + extent.X - margin then
			x, side = at.X - away, 1
		end
		local low, high = origin.Y + margin + card.Y / 2, origin.Y + extent.Y - margin - card.Y / 2
		local y = if low <= high then math.clamp(at.Y + size.Y * RING_Y, low, high) else origin.Y + extent.Y / 2

		shown.card.AnchorPoint = Vector2.new(side, 0.5)
		shown.card.Position = UDim2.fromOffset(math.round(x - origin.X), math.round(y - origin.Y))
		-- Popping out of the side next to the perk
		shown.body.AnchorPoint = Vector2.new(side, 0.5)
		shown.body.Position = UDim2.fromScale(side, 0.5)
	end

	-- On a touch screen, which cannot hover: the finger held on a perk is the
	-- mouse, its card up while it stays there -- let go on the perk buys it, as
	-- a click does; slid off it first, nothing is bought. A finger dragged
	-- further than TOUCH_SLOP is looking round the tree (treeSkin), no card.
	local finger: InputObject? = nil
	local fingerFrom: Vector3? = nil
	UserInputService.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch and not finger then
			finger = input
			fingerFrom = input.Position
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input == finger then
			finger = nil
			fingerFrom = nil
		end
	end)

	local function step()
		local screen = gui
		if not screen then
			hide()
			return
		end
		local mouse
		if UserInputService.MouseEnabled then
			-- The mouse is measured from the window's corner; this screen ignores
			-- the top bar and every inset, so its corner is the window's, in the
			-- space the perks' AbsolutePosition is in
			mouse = screen.AbsolutePosition + UserInputService:GetMouseLocation()
		elseif finger and fingerFrom and (finger.Position - fingerFrom).Magnitude <= TOUCH_SLOP then
			-- A touch is already in that space
			mouse = Vector2.new(finger.Position.X, finger.Position.Y)
		else
			hide()
			return
		end
		local perk = if blocked(mouse) then nil else under(mouse)
		if not perk then
			hide()
			return
		end
		if not shown or shown.perk ~= perk then
			hide()
			show(perk)
		end
		place()
	end

	local stepping: RBXScriptConnection? = nil
	local function onVisible(visible: boolean)
		if visible then
			if not gui then
				gui = UiBuild.screen("PerkInfo", DISPLAY_ORDER, true)
				gui.ScreenInsets = Enum.ScreenInsets.None
			end
			if not stepping then
				stepping = RunService.RenderStepped:Connect(Profiler.wrap("UI.PerkInfo", step))
			end
		else
			if stepping then
				stepping:Disconnect()
				stepping = nil
			end
			hide()
		end
	end
	-- The tree starts shut (UpgradeTreeController) and opens from its prompt:
	-- the screen is made the first time it does
	service.visibilityChanged:Connect(onVisible)
end

return perkInfoCard
