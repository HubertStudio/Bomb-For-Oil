--!nonstrict

--[=[
	A tycoon upgrade's board, drawn as the user's picture (11-27) has it: the
	window's studded header with the name and how far it goes -- LV 1 > LV 2
	on a black pill as wide as its words, NEW for an unlock, MAX at the top --
	and under it one big green button with the money bag and the price, pressed to
	buy: green with the price while it can be bought, dark with the price in
	red while the money is short, dark with an hourglass while it levels up.

	Drawn in the HUD's kit (UiBuild) on a SurfaceGui, the same on a
	building's own board (ModelUpgradePanel) as on the signs standing at the
	upgrades' markers (UpgradePanel; the user, 11-29: "use the same
	UpgradePanel Frame as you have done it for drills and hoses"). The board
	takes the face's own shape: the header stays as it is and the button fills
	the rest.

	  local design = upgradeBoardFace.designFor(size)
	                     the design a face `size` studs across and up is
	                     drawn at, in pixels
	  local scale = upgradeBoardFace.canvasScaleFor(design)
	                     its canvas's pixels to the design's
	  upgradeBoardFace.draw(board, info, maxedTitle, proxy)
	                     board = { gui, design, scale } (the SurfaceGui's
	                     canvas design * scale) drawn on afresh: given root,
	                     button and buttonRect (the button's box, in design
	                     pixels, from its top-left), and what refresh needs.
	                     upgradeBenefits.describe's info, or a maxedTitle
	                     for MAX LEVEL; proxy: the screen button that presses
	                     it (UiButton's source), nil at MAX. A board that is
	                     no upgrade gives info { title, chip = false,
	                     glyph }: no level chip, that glyph in the header.
	                     One that is only its button -- the stacker's SELL
	                     (StackerController; the user, 12-03: "i want
	                     something simpler") -- gives { buttonOnly = true,
	                     word }: no header, no cash, the button the whole
	                     face with `word` before the price. One sold for
	                     Robux -- the tesla tower's (TeslaTowerController;
	                     the user, 12-03: "not green, but yellow (goldish) and
	                     with robux sign instead of dollar") -- gives
	                     robux = true: the button gold, the Robux sign where
	                     the cash is, the price in Robux. One not to be
	                     bought yet -- a defence before the one ahead of it
	                     is (LockedDefencePanelController; the user, 12-04:
	                     "a lock icon and telling the player to unlock the
	                     previous defence first") -- gives locked = true and
	                     message: the button dark, a lock where the cash is,
	                     the message where the price is, on two lines if
	                     that lets it be bigger; never refreshed
	  upgradeBoardFace.refresh(board, price, affordable, busy, maxed)
]=]

local UiBuild = shared("UiBuild")
local UiButton = shared("UiButton")
local UiDraw = shared("UiDraw")
local UiPixelScale = shared("UiPixelScale")

local C = UiDraw.Colors

-- ---------------------------------------------------------------------------- layout, in design pixels

-- Measured off the user's picture (11-27), which is 740 across and 297 down
local W = 740
-- The window's studded header: the name, big, thick-outlined, and at its
-- right end the level on a black pill as wide as its words
local HEADER, TITLE_SIZE, TITLE_OUTLINE = 64, 45, 3.5
-- Room the name leaves for the pill
local CHIP_ROOM = 250
local CHIP_H, CHIP_SIZE, CHIP_ARROW = 32, 36, 14
local CHIP_PAD, CHIP_GAP, CHIP_RIGHT = 10, 6, 20
-- The button: in from the sides, under the header and over the bottom edge
-- (only just: the user, 11-27, "make the button bigger"), and never shorter
-- than this however flat the face
local SIDE, UNDER_HEADER, FOOT = 12, 6, 10
local MIN_BUTTON = 120
-- How much it grows under the mouse, from its middle: less than the kit's
-- buttons do (UiButton), so its edges stay on the board in that thin margin
local HOVER_SCALE = 1.02
--[=[
	Its cap (UiBuild.button) taller over its base than the kit draws it --
	the base only a strip under it, as in the picture -- and the flat face
	inside the cap's bevel this share of the cap. The cash is this share of
	the cap tall and a touch wider; the price's size is this share of it,
	thick-outlined over a dropped shadow.
]=]
local CAP_SHARE, FACE_OF_CAP = 0.92, 0.78
local CASH_SHARE, CASH_ASPECT = 0.68, 1.2
local PRICE_SHARE, PRICE_OUTLINE, PRICE_DROP = 0.83, 5, 5
local CONTENT_GAP, CONTENT_PAD = 22, 30
-- About how wide a character of the price is, at size 1: a long price is
-- drawn smaller to fit
local EM_PER_CHAR = 0.56

local WORD_MAX = "MAX LEVEL"
-- An upgrade that costs nothing (TycoonController's free first pipe) -- never
-- a Robux board's, nor one with a word of its own (the stacker's SELL $0)
local WORD_FREE = "FREE"

-- The Robux sign, on a board sold for Robux (info.robux): this share of the
-- cash's height, square as the glyph is (the cash is wider than tall)
local ROBUX_SHARE = 0.85

--[=[
	A locked board (info.locked): its lock, this share of the cash's height
	as the Robux sign is, in the dark button's own colour (UiButton's Dark:
	cream); its message as big as fits in a box MESSAGE_SHARE of the face
	tall, outlined in ink MESSAGE_OUTLINE thick over a dropped shadow, as
	the price is.
]=]
local LOCK_SHARE = 0.85
local MESSAGE_SHARE, MESSAGE_OUTLINE = 0.9, 4

-- A board that is only its button (info.buttonOnly): how far in from the
-- face's edges it stands, all round
local EDGE = 8

--[=[
	Its canvas drawn up to this much finer than the design, so the words stay
	sharp walked right up to -- but Roblox draws no text bigger than
	TEXT_LIMIT of the canvas's pixels, so for a price that would be, the whole
	canvas is drawn coarser instead (it came out half as big as the picture's).
]=]
local CANVAS_SCALE = 1.25
local TEXT_LIMIT = 98

local function rect(x: number, y: number, w: number, h: number, ax: number?, ay: number?)
	return { x = x, y = y, w = w, h = h, ax = ax, ay = ay }
end

-- "$9000", "$12.5K": short on the big button, as the picture has it -- in
-- Robux, the number alone (the Robux sign is beside it)
local function formatPrice(price: number, robux: boolean?): string
	local amount = if price >= 10000
		then UiDraw.short(price)
		elseif price % 1 == 0 then tostring(math.floor(price))
		else UiDraw.amount(price)
	return if robux then amount else UiDraw.Currency .. amount
end

-- How tall the button's cap is on a face of `design`: under the header, or
-- the whole face on a board that is only its button
local function capHeightFor(design: Vector2, buttonOnly: boolean?): number
	if buttonOnly then
		return (design.Y - 2 * EDGE) * CAP_SHARE
	end
	return (design.Y - HEADER - UNDER_HEADER - FOOT) * CAP_SHARE
end

--[=[
	The price on the button: the words ("Text") over a darker copy dropped a
	little under them ("Shadow"), both thick-outlined in ink, as wide as they
	need -- the button's row centres them beside the cash.
]=]
local function priceLabel(parent: Instance, height: number): (Frame, TextLabel, TextLabel)
	local holder = Instance.new("Frame")
	holder.Name = "Price"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(0, 1)
	holder.AutomaticSize = Enum.AutomaticSize.X
	holder.LayoutOrder = 2
	holder.ZIndex = 5

	local function line(name: string, color: Color3, transparency: number, drop: number, z: number): TextLabel
		local label = Instance.new("TextLabel")
		label.Name = name
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.Size = UDim2.fromScale(0, 1)
		label.AutomaticSize = Enum.AutomaticSize.X
		label.Position = UDim2.fromScale(0, drop / height)
		label.FontFace = UiDraw.Fonts.Label
		label.Text = ""
		label.TextColor3 = color
		label.TextTransparency = transparency
		label.TextYAlignment = Enum.TextYAlignment.Center
		label.ZIndex = z
		label:SetAttribute("PxTextSize", 20)
		label.TextSize = 20
		UiBuild.stroke(label, PRICE_OUTLINE, C.Ink, transparency)
		label.Parent = holder
		return label
	end

	local shadow = line("Shadow", C.Ink, 0.45, PRICE_DROP, 5)
	local text = line("Text", C.White, 0, 0, 6)
	holder.Parent = parent
	return holder, text, shadow
end

--[=[
	A locked board's message, where the price would be: `share` of its row
	(its width) and of the face (its height, `height` design pixels), the
	words as big as fit in it -- wrapped onto two lines when that lets them
	be bigger -- in the dark button's cream over a darker copy dropped under
	them, thick-outlined in ink, as the price is drawn.
]=]
local function messageLabel(parent: Instance, share: Vector2, height: number, words: string)
	local holder = Instance.new("Frame")
	holder.Name = "Message"
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromScale(share.X, share.Y)
	holder.LayoutOrder = 2
	holder.ZIndex = 5

	local function line(name: string, color: Color3, transparency: number, drop: number, z: number)
		local label = Instance.new("TextLabel")
		label.Name = name
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.Size = UDim2.fromScale(1, 1)
		label.Position = UDim2.fromScale(0, drop / height)
		label.FontFace = UiDraw.Fonts.Label
		label.Text = words
		label.TextColor3 = color
		label.TextTransparency = transparency
		label.TextScaled = true
		label.TextWrapped = true
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextYAlignment = Enum.TextYAlignment.Center
		label.ZIndex = z
		UiBuild.stroke(label, MESSAGE_OUTLINE, C.Ink, transparency)
		label.Parent = holder
	end

	line("Shadow", C.Ink, 0.45, PRICE_DROP, 5)
	line("Text", C.Title, 0, 0, 6)
	holder.Parent = parent
end

--[=[
	The name, outlined thick, and how far it goes at the header's right end:
	LV 1 > LV 2 on a black pill as wide as its words (so LV 19 > LV 20 fits
	as well), NEW for an unlock, MAX at the top. `scale` is the canvas's
	pixels to the design's: the pill's padding is in pixels.
]=]
local function chip(header: Instance, info, maxed: boolean, scale: number)
	-- A board that is no upgrade (info.chip == false: the stacker's SELL)
	-- has none, and its name the header's whole width
	local plain = not maxed and info.chip == false
	local headerW = UiBuild.designOf(header).X
	local title = header:FindFirstChild("Title")
	if title and title:IsA("GuiObject") then
		local titleX = HEADER * 1.05
		local room = if plain then CHIP_RIGHT else CHIP_ROOM
		title.Size = UDim2.fromScale((headerW - titleX - room) / headerW, title.Size.Y.Scale)
		for _, label in title:GetChildren() do
			local stroke = label:FindFirstChildOfClass("UIStroke")
			if stroke then
				stroke:SetAttribute("PxThickness", TITLE_OUTLINE)
				UiPixelScale.refresh(stroke)
			end
		end
	end
	if plain then
		return
	end

	local pill = UiBuild.slice(header, rect(headerW - CHIP_RIGHT, HEADER * 0.48, CHIP_H, CHIP_H, 1, 0.5), "chip")
	pill.Name = "Level"
	pill.ZIndex = 6
	pill.Size = UDim2.fromScale(0, pill.Size.Y.Scale)
	pill.AutomaticSize = Enum.AutomaticSize.X
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, CHIP_PAD * scale)
	padding.PaddingRight = UDim.new(0, CHIP_PAD * scale)
	padding.Parent = pill
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.SortOrder = Enum.SortOrder.LayoutOrder
	row.HorizontalAlignment = Enum.HorizontalAlignment.Center
	row.VerticalAlignment = Enum.VerticalAlignment.Center
	row.Padding = UDim.new(0, CHIP_GAP * scale)
	row.Parent = pill

	local function word(name: string, text: string, color: Color3, order: number)
		local label = Instance.new("TextLabel")
		label.Name = name
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.Size = UDim2.fromScale(0, 1)
		label.AutomaticSize = Enum.AutomaticSize.X
		label.FontFace = UiDraw.Fonts.Label
		label.Text = text
		label.TextColor3 = color
		label:SetAttribute("PxTextSize", CHIP_SIZE)
		label.TextSize = CHIP_SIZE * scale
		label.LayoutOrder = order
		label.ZIndex = 7
		label.Parent = pill
	end

	if maxed or info.unlock then
		word("Word", if maxed then "MAX" else "NEW", C.Gold, 1)
		return
	end
	word("From", ("LV %d"):format(info.from), C.Muted, 1)
	local arrow = UiBuild.glyph(pill, rect(0, 0, 1, 1), "g_chevron", C.Gold)
	arrow.Size = UDim2.fromOffset(CHIP_ARROW * scale, CHIP_ARROW * scale)
	arrow.Rotation = -90
	arrow.LayoutOrder = 2
	arrow.ZIndex = 7
	word("To", ("LV %d"):format(info.to), C.Title, 3)
end

local upgradeBoardFace = {}

--[=[
	The design a face of `size` (studs) is drawn at: W across and as tall as
	the face's own shape makes it -- or, for a face flatter than the header
	and the smallest button take, that tall and as wide as its shape makes
	it. Either way the design is the face's shape, filling it.
]=]
function upgradeBoardFace.designFor(size: Vector2): Vector2
	local least = HEADER + UNDER_HEADER + MIN_BUTTON + FOOT
	if size.X <= 0 or size.Y <= 0 then
		return Vector2.new(W, 300)
	end
	local tall = W * size.Y / size.X
	if tall >= least then
		return Vector2.new(W, tall)
	end
	return Vector2.new(least * size.X / size.Y, least)
end

-- Canvas pixels to the design's on a face of `design`: CANVAS_SCALE, or less
-- for the price to come out no bigger than Roblox draws text
function upgradeBoardFace.canvasScaleFor(design: Vector2, buttonOnly: boolean?): number
	return math.min(CANVAS_SCALE, TEXT_LIMIT / (capHeightFor(design, buttonOnly) * PRICE_SHARE))
end

-- A face drawn again, whole: the header for the level it goes to, the button
-- under it -- or the button alone, the whole face, for a board that is only
-- its button (info.buttonOnly)
function upgradeBoardFace.draw(board, info, maxedTitle: string?, proxy: GuiButton?)
	if board.root then
		board.root:Destroy()
	end
	board.root, board.button, board.buttonRect, board.style = nil, nil, nil, nil
	board.locked = nil

	local maxed = maxedTitle ~= nil
	if not (info or maxed) then
		return
	end
	local buttonOnly = not maxed and info.buttonOnly == true
	-- Sold for Robux: the kit's Robux button, gold (UiButton's Styles)
	local robux = not maxed and info.robux == true
	-- Not to be bought yet: dark, a lock and what to do first (info.locked)
	local locked = not maxed and not buttonOnly and info.locked == true

	-- Its words bigger on a board that is only its button: its canvas made
	-- as fine as they allow, and put back once a header is drawn on it again.
	-- Only ever for one of those: the signs keep their own canvas.
	if board.gui and (buttonOnly or board.buttonCanvas) then
		local scale = upgradeBoardFace.canvasScaleFor(board.design, buttonOnly)
		board.buttonCanvas = if buttonOnly then true else nil
		if scale ~= board.scale then
			board.scale = scale
			board.gui.CanvasSize = board.design * scale
		end
	end

	local w, h = board.design.X, board.design.Y
	local root = UiBuild.board(board.gui, "Board", board.design)
	board.root = root

	-- The button's box, from its top-left corner (its proxy is laid over it):
	-- the whole face but EDGE all round, on a board that is only its button
	local buttonRect = rect(EDGE, EDGE, w - 2 * EDGE, h - 2 * EDGE)
	if not buttonOnly then
		upgradeBoardFace._window(board, root, info, maxedTitle)
		-- Under the header, filling the rest
		buttonRect = rect(SIDE, HEADER + UNDER_HEADER, w - 2 * SIDE, h - HEADER - UNDER_HEADER - FOOT)
	end

	-- Placed by its middle: a hover grows it and a press squashes it about
	-- its anchor (its UIScale), so from a corner it slid off to one side
	local button = UiBuild.button(
		root,
		rect(buttonRect.x + buttonRect.w / 2, buttonRect.y + buttonRect.h / 2, buttonRect.w, buttonRect.h, 0.5, 0.5),
		{
			style = if locked then "Dark" elseif maxed or robux then "Gold" else "Green",
			name = "Buy",
			gap = CONTENT_GAP,
			quiet = maxed or locked,
			source = proxy,
		}
	)
	button.ZIndex = 6
	button:SetAttribute("HoverScale", HOVER_SCALE)
	-- The cap down over its base to a strip of it (CAP_SHARE): what is in it
	-- is laid out in shares of it, so it all follows
	local cap = button:FindFirstChild("Cap")
	if cap and cap:IsA("GuiObject") then
		cap.Size = UDim2.fromScale(1, CAP_SHARE)
	end

	-- In its face: the cash (an hourglass while it levels up) and the price,
	-- side by side in the middle (its Content's row) -- on a board that is
	-- only its button, its word and the price, the hourglass only while it
	-- is busy. Sized in shares of the face, which is no longer the size the
	-- kit laid it out at.
	local content = button:FindFirstChild("Content", true)
	local capH = buttonRect.h * CAP_SHARE
	local faceH = capH * FACE_OF_CAP
	local cashH = capH * CASH_SHARE
	local cashW = cashH * CASH_ASPECT
	local slot = Instance.new("Frame")
	slot.Name = "CashSlot"
	slot.BackgroundTransparency = 1
	slot.Size = UDim2.fromScale(cashW / buttonRect.w, 1)
	slot.LayoutOrder = 1
	slot.ZIndex = 5
	slot.Visible = not maxed and not buttonOnly
	slot.Parent = content
	local function centred(image: ImageLabel, height: number)
		image.AnchorPoint = Vector2.new(0.5, 0.5)
		image.Position = UDim2.fromScale(0.5, 0.5)
		image.Size = UDim2.fromScale(1, height / faceH)
		image.ZIndex = 5
	end
	local cash = nil
	if locked then
		-- The lock, in the dark button's cream over a darker copy dropped
		-- under it, as the message beside it is drawn
		local lock = Instance.new("Frame")
		lock.Name = "Lock"
		lock.BackgroundTransparency = 1
		lock.Size = UDim2.fromScale(1, 1)
		lock.ZIndex = 5
		lock.Parent = slot
		local shadow = UiBuild.glyph(lock, rect(0, 0, 1, 1), "g_lock", C.Ink)
		centred(shadow, cashH * LOCK_SHARE)
		shadow.Position = UDim2.fromScale(0.5, 0.5 + PRICE_DROP / faceH)
		shadow.ImageTransparency = 0.45
		local sign = UiBuild.glyph(lock, rect(0, 0, 1, 1), "g_lock", C.Title)
		centred(sign, cashH * LOCK_SHARE)
		sign.ZIndex = 6
	elseif robux then
		-- The Robux sign, white over a darker copy dropped under it, as the
		-- price beside it is drawn
		cash = Instance.new("Frame")
		cash.Name = "Robux"
		cash.BackgroundTransparency = 1
		cash.Size = UDim2.fromScale(1, 1)
		cash.ZIndex = 5
		cash.Parent = slot
		local shadow = UiBuild.glyph(cash, rect(0, 0, 1, 1), "g_robux", C.Ink)
		centred(shadow, cashH * ROBUX_SHARE)
		shadow.Position = UDim2.fromScale(0.5, 0.5 + PRICE_DROP / faceH)
		shadow.ImageTransparency = 0.45
		local sign = UiBuild.glyph(cash, rect(0, 0, 1, 1), "g_robux", C.White)
		centred(sign, cashH * ROBUX_SHARE)
		sign.ZIndex = 6
	elseif not buttonOnly then
		-- The money bag, as the HUD's wallet draws it -- in the dollars' green
		-- (the user, 12-04: "use the other dollar icon for the tycoon
		-- button"; it was the kit's banknotes) -- over a darker copy dropped
		-- under it, as the Robux sign is. As tall as the banknotes' box: the
		-- bag fills less of its own square than they did of theirs
		cash = Instance.new("Frame")
		cash.Name = "Cash"
		cash.BackgroundTransparency = 1
		cash.Size = UDim2.fromScale(1, 1)
		cash.ZIndex = 5
		cash.Parent = slot
		local shadow = UiBuild.glyph(cash, rect(0, 0, 1, 1), "g_bag", C.Ink)
		centred(shadow, cashH)
		shadow.Position = UDim2.fromScale(0.5, 0.5 + PRICE_DROP / faceH)
		shadow.ImageTransparency = 0.45
		local bag = UiBuild.glyph(cash, rect(0, 0, 1, 1), "g_bag", C.Dollars)
		centred(bag, cashH)
		bag.ZIndex = 6
	end
	local hourglass = UiBuild.glyph(slot, rect(0, 0, 1, 1), "g_hourglass", C.Title)
	centred(hourglass, cashH * 0.8)
	hourglass.Visible = false

	board.button = button
	board.buttonRect = buttonRect
	-- Room for the price across the face, beside the cash
	board.priceRoom = buttonRect.w - 2 * CONTENT_PAD - (if maxed or buttonOnly then 0 else cashW + CONTENT_GAP)
	if locked then
		-- Its message where the price would be, in all the room the price has;
		-- nothing on it changes after (refresh)
		board.locked = true
		local words = if type(info.message) == "string" then info.message else ""
		messageLabel(content, Vector2.new(board.priceRoom / buttonRect.w, MESSAGE_SHARE), faceH * MESSAGE_SHARE, words)
		return
	end
	local _, text, textShadow = priceLabel(content, faceH)

	board.cash = cash
	board.hourglass = hourglass
	board.slot = slot
	board.slotRoom = cashW + CONTENT_GAP
	board.buttonOnly = buttonOnly
	board.robux = robux
	board.word = if buttonOnly and type(info.word) == "string" then info.word else nil
	board.text = text
	board.textShadow = textShadow
	board.priceMax = capH * PRICE_SHARE
	if buttonOnly then
		-- No bigger than Roblox draws text, whatever the canvas
		board.priceMax = math.min(board.priceMax, TEXT_LIMIT / board.scale)
	end
end

-- The window: the lobby's panel, its studded header with the name, an arrow
-- up on an upgrade (a lock on an unlock; or the glyph info names, on a board
-- that is no upgrade), and the level chip at its right end
function upgradeBoardFace._window(board, root: Instance, info, maxedTitle: string?)
	local maxed = maxedTitle ~= nil
	local w, h = board.design.X, board.design.Y

	-- The window: the lobby's panel, its studded header with the name, an
	-- arrow up on an upgrade (a lock on an unlock; or the glyph info names,
	-- on a board that is no upgrade)
	local unlock = not maxed and info.unlock == true
	local named = if not maxed and type(info.glyph) == "string" then info.glyph else nil
	local glyph = named or if unlock then "g_lock" else "g_chevron"
	local window = UiBuild.window(root, rect(0, 0, w, h), {
		title = if maxed then maxedTitle else info.title,
		glyph = glyph,
		headerH = HEADER,
		titleSize = TITLE_SIZE,
		name = "Window",
	})
	-- Its drop shadow is for a window over the game, not a board in it
	local shadow = window:FindFirstChild("Shadow")
	if shadow then
		shadow.Visible = false
	end
	local header = window:FindFirstChild("Header")
	local icon = header and header:FindFirstChild(glyph)
	if icon and not unlock and not named then
		-- The chevron's art points down
		icon.Rotation = 180
	end
	if header then
		chip(header, info, maxed, board.scale)
	end
end

-- The price and the button, as the money and the level-up stand: green with
-- the price while it can be bought, dark with it in red while the money is
-- short, dark with an hourglass while it levels up -- and FREE, green, alone
-- in the middle (no money bag beside it), for an upgrade that costs nothing
function upgradeBoardFace.refresh(board, price: number?, affordable: boolean, busy: boolean, maxed: boolean)
	local button = board.button
	-- A locked board stays as drawn: dark, its lock and its message
	if board.locked or not (button and button.Parent) then
		return
	end

	local free = not maxed and price == 0 and not board.robux and board.word == nil
	local words = if maxed then WORD_MAX elseif free then WORD_FREE elseif price then formatPrice(price, board.robux) else ""
	-- Its word before the price, on a board that is only its button
	if board.word then
		words = if words == "" then board.word else board.word .. "  " .. words
	end
	local color = if maxed or busy or affordable then C.White else C.Red
	-- As big as the face takes, or smaller for a long one to fit -- beside
	-- the hourglass, on a board that is only its button, while it shows
	local room = board.priceRoom - (if board.buttonOnly and busy then board.slotRoom else 0)
	local size = math.max(8, math.min(board.priceMax, room / (EM_PER_CHAR * math.max(#words, 1))))
	for _, label in { board.text, board.textShadow } do
		label.Text = words
		label:SetAttribute("PxTextSize", size)
		label.TextSize = size * board.scale
		UiPixelScale.refresh(label)
	end
	board.text.TextColor3 = color

	if maxed then
		return
	end
	local style = if busy or not affordable then "Dark" elseif board.robux then "Gold" else "Green"
	if board.style ~= style then
		board.style = style
		UiButton.setStyle(button, style)
	end
	if board.cash then
		board.cash.Visible = not busy
	end
	board.hourglass.Visible = busy
	-- The slot only for the hourglass on a board that is only its button, and
	-- beside FREE: the word alone in the middle
	if board.buttonOnly or free then
		board.slot.Visible = busy
	else
		board.slot.Visible = true
	end
end

return upgradeBoardFace
