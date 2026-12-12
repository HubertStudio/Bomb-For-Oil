--!nonstrict

--[=[
	The barracks' defence map's screen (BarracksViewController), in the
	upgrade tree's look: its warm light and dark edges laid over the map, its
	title plate -- BARRACKS -- with the close button (the tree's own TreeChrome,
	retitled), its hint at the foot, and the money there is to spend in the
	bottom left, where the tree keeps its bones.

	On the right, the card. With nothing picked, every kind of defence -- how
	many stand on the grid, and the level unlocked for it -- each a button to
	its own card. A kind's card (the user, 11-20): its model, its level and
	stats now and at the next, its Upgrade -- the kind's next level, as its
	panel in the world sells it -- and what one put down costs: being on the
	card is placing it on the map (no Place button), turned with R.
	With a defence picked: its model turning in a well, its level and how far
	its kind is unlocked, its stats now and once upgraded, its Upgrade -- to
	the highest level unlocked for its kind -- and Remove, at the first press.
	(A defence is moved by dragging it on the map, and sold by dragging it off
	the grid.)
	Under the board, the barracks' own upgrade: their next level, more lines
	on the grid (the user, 11-20).

	  local screen = BarracksViewScreen.new(handlers)
	      handlers: onClose(), onBack(), onKind(key), onUpgrade(part, info),
	                onRemove(part, info), onUpgradeKind(key), onUpgradeBarracks(),
	                onPreview(info?) -- the Upgrade button hovered, nil let go
	  screen:placeBarracks(point, glide?)   the barracks' upgrade under the
	                           board's edge, at `point` in the view's pixels
	  BarracksViewScreen.cardLeft(viewport)   where the card's left edge
	                           shows on a screen that big, in pixels
	  BarracksViewScreen.boardFloor(viewport)   how low the board may come
	                           for the barracks' upgrade to clear the hint
	  screen:enter()           slid in
	  screen:show(part?)       the card for a defence, or the summary for nil
	  screen:showKind(key)     the card for a kind of defence
	  screen:setMode(mode?)    "place" or nil: the hint at the foot to match
	  screen:setHint(kind?)    "drag" while a defence is dragged, nil after
	  screen:refresh()         the card again (money, unlocks or health moved)
	  screen:busy(on)          its buttons held while a request is out
	  screen:covers(point)     whether a screen point is on the screen's panels
	  screen:leave(onDone?)
	  screen:destroy()

	Laid out on the design's 1600 x 900 like every screen in the kit (UiBuild);
	the camera leaves the card's side of the screen free (BarracksViewCamera).
]=]

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UiArt = shared("UiArt")
local UiBuild = shared("UiBuild")
local UiButton = shared("UiButton")
local UiDraw = shared("UiDraw")
local UiKit = shared("UiKit")
local UiPixelScale = shared("UiPixelScale")
local UiFadeUp = shared("UiFadeUp")
local BarrackConfig = shared("BarrackConfig")
local PlacedDefenceController = shared("PlacedDefenceController")
local UpgradeLock = shared("UpgradeLock")
local placedUpgrade = shared("placedUpgrade")
local totemBoost = shared("totemBoost")
local viewportOrigin = shared("viewportOrigin")

local BarracksViewScreen = {}
BarracksViewScreen.__index = BarracksViewScreen

local C = UiDraw.Colors
local F = UiDraw.Fonts

local SCREEN_NAME = "BarracksView"
-- Over the HUD (10), under the respawn screen (50) and the messages (1001)
local DISPLAY_ORDER = 40

local TITLE = "BARRACKS"
-- The hint at the foot: picking, placing and moving
local HINTS = {
	mouse = {
		pick = "Click to manage  \u{00B7}  drag to move  \u{00B7}  B to leave",
		place = "Click to place  \u{00B7}  drag for a row  \u{00B7}  R to turn",
		drag = "Drop it on a free spot  \u{00B7}  R to turn",
		sell = "Let go to sell it",
	},
	-- A touch screen's ways: picking, a drag on nothing moves the map; placing,
	-- a drag lays a row as the mouse's does (the user, 11-21) and two fingers
	-- move the map; two pinch it either way
	touch = {
		pick = "Tap to manage  \u{00B7}  drag to move  \u{00B7}  pinch to zoom",
		place = "Tap to place  \u{00B7}  drag for a row  \u{00B7}  pinch to zoom",
		drag = "Drop it on a free spot",
		sell = "Let go to sell it",
	},
}

-- The tree's light over everything (treeSkin): a warm middle, darker edges
local WARM = Color3.fromRGB(255, 158, 80)
local GLOW_SHOWN = 0.86
local VIGNETTE_SHOWN = 0.1

-- The money, where the tree keeps its bones (treeSkin's bones tile)
local MONEY_W, MONEY_H = 190, 54
local MONEY_AT = UDim2.fromScale(0.0125, 0.985)
local MONEY_CREAM = Color3.fromRGB(252, 236, 200)

-- The barracks' own upgrade, just under the board (the user, 11-20: "upgrade
-- barack button somewhere around the grid"): this big in the design, this far
-- under the board's edge, in through the camera's flight up so it lands with
-- the board; bought as their panel in the world sells it (TycoonController),
-- its price written as the panel writes it
local BARRACKS_PANEL = "UpgradeBarracks"
local BARRACKS_W, BARRACKS_H, BARRACKS_GAP = 352, 50, 10
local BARRACKS_IN = 0.9
-- The tree's hint at the foot, as TreeChrome lays it out (bottom 0.9844 of the
-- screen, 0.0444 of it tall, grown on a small touch screen: touchGrow), and
-- how far over it the barracks' upgrade stays at the least (boardFloor)
local HINT_BOTTOM, HINT_H = 886, 40
local FLOOR_GAP = 12
local GLIDE = TweenInfo.new(0.8, Enum.EasingStyle.Cubic, Enum.EasingDirection.InOut)

-- The card, against the right edge, in the middle
local CARD_W, CARD_H = 404, 700
local CARD_AT = UDim2.fromScale(1 - 24 / 1600, 0.5)
local HEADER = 62
local WELL = { x = 18, y = 76, w = CARD_W - 36, h = 206 }
local ROWS_TOP, ROW_H = 300, 42
-- The placed totems' boost on the DAMAGE row (totemBoost.badge): from here,
-- clear of the row's name
local TOTEM_BADGE_X = 150
local NOTE_Y = CARD_H - 178
local UPGRADE_Y, UPGRADE_H = CARD_H - 118, 68
local REMOVE_Y, REMOVE_H = CARD_H - 46, 56
local PIP_W, PIP_H, PIP_GAP = 30, 12, 8
-- The bottom row: Remove, Place, or -- placing -- Stop, across it (no Turn
-- button, the user, 11-20: R turns it)
local ROW_LEFT, ROW_RIGHT = 18, CARD_W - 18
-- The back button at the header's left -- the word, not an arrow (the user,
-- 11-20: "write BACK on the back button") -- and the title: where the window
-- puts it (UiBuild.window, left-aligned), and clear of the button while it
-- shows
local BACK_X, BACK_W, BACK_H = 14, 72, 40
local TITLE_X = HEADER * 0.3
-- The title's size: the window's, and on a card smaller -- the user's pick
-- (11-20), over moving the level chip off the header -- so the longest name,
-- ARCHER TOWER (181 at 21), fits between BACK and the chip (185)
local TITLE_SIZE, CARD_TITLE_SIZE = 30, 21
-- The level chip at the header's right end: its width, and its gap to the end
local CHIP_W, CHIP_INSET = 96, 16
-- With the back button showing, the title goes in the middle of the room
-- between it and the level chip (the user, 11-20), this far off either
local TITLE_GAP = 8
-- The summary's rows, a button each: lit this much under the mouse
local KIND_ROW_H = 72
local ROW_LIGHT = Color3.fromRGB(255, 226, 160)
local ROW_LIT = 0.86
-- Each row's picture of its kind (the user, 11-20: bigger, there is room):
-- this wide, seen from this far round (the card's own start), this much room
-- round the model, and this faded locked
local ICON_W = 150
local ICON_ANGLE = math.rad(35)
local ICON_ROOM = 0.85
local ICON_LOCKED = 0.55

-- A touch screen this short gets the panels grown, as the tree's are
local TOUCH_HEIGHT = 560
local TOUCH_MAX = 1.45

-- Its parts coming and going
local SHOW = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local HIDE = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local FADE = TweenInfo.new(0.3, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)

-- The model in the well: its camera's field of view, how far round it turns a
-- second, and how much room is left round it
local MODEL_FOV = 30
local MODEL_SPIN = 0.55
local MODEL_ROOM = 1.12

-- The kinds the summary lists, in the order the barracks unlock them
-- (BarrackConfig.Unlocks)
local KIND_ORDER = placedUpgrade.Order

local function rect(x: number, y: number, w: number, h: number, ax: number?, ay: number?)
	return { x = x, y = y, w = w, h = h, ax = ax, ay = ay }
end

local function money(n: number): string
	return UiDraw.Currency .. UiDraw.amount(math.floor(n * 100 + 0.5) / 100)
end

local function touchOnly(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

local function touchGrow(): number
	if not touchOnly() then
		return 1
	end
	local camera = workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else 720
	return math.clamp(TOUCH_HEIGHT / math.max(height, 1), 1, TOUCH_MAX)
end

-- The tree's title plate and hint, a model beside treeSkin
local function chromeTemplate(): Instance?
	local systems = script:FindFirstAncestor("systems")
	local tree = systems and systems:FindFirstChild("upgrade-tree")
	local components = tree and tree:FindFirstChild("components")
	return components and components:FindFirstChild("TreeChrome")
end

function BarracksViewScreen.new(handlers)
	local self = setmetatable({
		_handlers = handlers or {},
		_slides = {},
		_connections = {},
		_part = nil,
		-- The kind whose card is up, instead of a placed defence's
		_kind = nil,
		_info = nil,
		_busy = false,
		_spin = nil,
		_previewing = false,
		-- "place", or nil for picking; and what the hint at the foot says
		-- meanwhile ("drag", a defence being dragged)
		_mode = nil,
		_hintKind = nil,
		-- The summary rows' pictures: [key] = { level, frame } (_kindIcon)
		_icons = {},
	}, BarracksViewScreen)
	self:_build()
	-- A totem put down or picked up: the boost on the DAMAGE row with it
	table.insert(
		self._connections,
		totemBoost.watch(function()
			if self._info then
				self:_showRows(self._info)
			end
		end)
	)
	-- A kind's Upgrade shows "upgrading" while its panel's level-up plays,
	-- however it was bought (UpgradeLock)
	table.insert(
		self._connections,
		UpgradeLock.Changed:Connect(function()
			if self._kind then
				self:refresh()
			end
		end)
	)
	return self
end

local function handler(self, name: string, ...)
	local fn = self._handlers[name]
	if fn then
		fn(...)
	end
end

-- ---------------------------------------------------------------------------- building

function BarracksViewScreen:_build()
	local gui = UiBuild.screen(SCREEN_NAME, DISPLAY_ORDER, true)
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.Enabled = false
	self._gui = gui

	-- The tree's light
	local glow = Instance.new("ImageLabel")
	glow.Name = "Glow"
	glow.BackgroundTransparency = 1
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.5)
	glow.Size = UDim2.fromScale(0.9, 1.3)
	glow.ScaleType = Enum.ScaleType.Stretch
	glow.ImageColor3 = WARM
	glow.ImageTransparency = 1
	UiArt.swap(glow, "glow")
	glow.Parent = gui
	local vignette = Instance.new("ImageLabel")
	vignette.Name = "Vignette"
	vignette.BackgroundTransparency = 1
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.ScaleType = Enum.ScaleType.Stretch
	vignette.ImageTransparency = 1
	vignette.ZIndex = 2
	UiArt.swap(vignette, "vignette")
	vignette.Parent = gui
	self._glow, self._vignette = glow, vignette

	self:_buildChrome(gui)
	self:_buildMoney(gui)
	self:_buildBarracks(gui)
	self:_buildCard(gui)
	-- Its glints and the rays in the well, turning (UiKit)
	UiKit.animate(gui)

	-- Grown on a phone, as the tree's panels are (the kit's own clusters grow
	-- by themselves); the card no taller than the screen
	local function grow()
		local scale = touchGrow()
		for _, slide in self._slides do
			if slide.scale then
				slide.scale.Scale = scale
			end
		end
		local cardHeight = CARD_H / 900 * UiBuild.boost()
		UiBuild.setClusterScale(self._card, math.min(1, 0.96 / cardHeight))
	end
	grow()
	local camera = workspace.CurrentCamera
	if camera then
		table.insert(self._connections, camera:GetPropertyChangedSignal("ViewportSize"):Connect(grow))
	end
end

-- Remembers where a panel shows, and where it goes when the screen is not up.
-- `grows`: given a TouchScale to grow on a phone (the tree's chrome; the kit's
-- clusters grow on their own)
function BarracksViewScreen:_slide(group: GuiObject, hidden: UDim2, grows: boolean?)
	local scale = nil
	if grows then
		scale = group:FindFirstChild("TouchScale")
		if not scale then
			scale = Instance.new("UIScale")
			scale.Name = "TouchScale"
			scale.Parent = group
		end
	end
	local shown = group.Position
	group.Position = hidden
	table.insert(self._slides, { group = group, shown = shown, hidden = hidden, scale = scale })
end

function BarracksViewScreen:_buildChrome(gui: ScreenGui)
	local template = chromeTemplate()
	if not template then
		warn("[Barracks] no TreeChrome beside treeSkin -- the barracks' map opens without its title")
		return
	end
	local chrome = template:Clone()
	chrome.Name = "Chrome"
	chrome.Parent = gui
	self._chrome = chrome

	local header = chrome:FindFirstChild("Header")
	local title = header and header:FindFirstChild("Title")
	if title then
		UiDraw.setText(title, TITLE)
	end
	local close = chrome:FindFirstChild("Close", true)
	if close and close:IsA("GuiButton") then
		UiButton.bind(close, function()
			if self._handlers.onClose then
				self._handlers.onClose()
			end
		end, true)
	end
	local hint = chrome:FindFirstChild("Hint")
	local hintText = hint and hint:FindFirstChild("Text")
	self._hintText = hintText
	self:_showHint()

	for _, group in chrome:GetChildren() do
		if group:IsA("GuiObject") then
			local shown = group.Position
			-- Off the top for the header, off the bottom for the hint
			local hidden = if group.AnchorPoint.Y < 0.5
				then UDim2.new(shown.X.Scale, shown.X.Offset, -0.25, 0)
				else UDim2.new(shown.X.Scale, shown.X.Offset, 1.25, 0)
			self:_slide(group, hidden, true)
		end
	end
end

function BarracksViewScreen:_buildMoney(gui: ScreenGui)
	local cluster = UiBuild.cluster(gui, "Money", Vector2.new(MONEY_W, MONEY_H), Vector2.new(0, 1), MONEY_AT)
	local tile = UiBuild.slice(cluster, rect(0, 0, MONEY_W, MONEY_H), "frame_rivet")
	tile.ZIndex = 2
	-- (the lobby's green money bag, the user's, 11-23)
	local icon = UiBuild.glyph(tile, rect(30, 27, 30, 30, 0.5, 0.5), "g_bag", C.Dollars)
	icon.ZIndex = 4
	local amount = UiBuild.text(tile, rect(56, 12, MONEY_W - 66, 30), {
		text = "",
		size = 22,
		color = MONEY_CREAM,
		align = "left",
		name = "Amount",
		z = 4,
	})
	-- What came in or went out said over it, green or red (UiFadeUp): the HUD's
	-- own is put away while the map is up, and this is where money is spent
	local last = nil
	local function show()
		local dollars = tonumber(workspace:GetAttribute("Dollars")) or 0
		UiDraw.setText(amount, money(dollars))
		if last ~= nil and dollars ~= last then
			UiFadeUp.show(amount, dollars - last, "cash")
		end
		last = dollars
	end
	show()
	table.insert(self._connections, workspace:GetAttributeChangedSignal("Dollars"):Connect(show))
	self:_slide(cluster, UDim2.new(-0.2, 0, MONEY_AT.Y.Scale, 0))
end

--[=[
	The barracks' upgrade under the board: their next level -- more lines on
	the grid -- for its price, bought through their panel in the world as if
	pressed there. Where the board shows depends on how big it is, so the map
	says where its edge is (placeBarracks); gone at the last level.
]=]
function BarracksViewScreen:_buildBarracks(gui: ScreenGui)
	local cluster = UiBuild.cluster(
		gui,
		"Barracks",
		Vector2.new(BARRACKS_W, BARRACKS_GAP + BARRACKS_H),
		Vector2.new(0.5, 0),
		UDim2.fromScale(0.5, 1.2)
	)
	self._barracks = cluster
	self._barracksButton =
		UiBuild.button(cluster, rect(BARRACKS_W / 2, BARRACKS_GAP + BARRACKS_H / 2, BARRACKS_W, BARRACKS_H, 0.5, 0.5), {
			style = "Green",
			text = "UPGRADE BARRACKS",
			size = 18,
			glyph = "g_chevron",
			name = "UpgradeBarracks",
			onClick = function()
				handler(self, "onUpgradeBarracks")
			end,
		})
	local function refresh()
		self:_showBarracks()
	end
	table.insert(self._connections, workspace:GetAttributeChangedSignal("BarrackLevel"):Connect(refresh))
	-- The screen moved against the view -- laid out at last, or the device
	-- turned: the upgrade put back on the board's edge (placeBarracks)
	table.insert(
		self._connections,
		gui:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
			if self._barracksPoint then
				self:placeBarracks(self._barracksPoint)
			end
		end)
	)
	table.insert(self._connections, workspace:GetAttributeChangedSignal("Dollars"):Connect(refresh))
	table.insert(self._connections, UpgradeLock.Changed:Connect(refresh))
	self:_showBarracks()
end

function BarracksViewScreen:_buildCard(gui: ScreenGui)
	local cluster = UiBuild.cluster(gui, "Card", Vector2.new(CARD_W, CARD_H), Vector2.new(1, 0.5), CARD_AT)
	self._card = cluster
	local window = UiBuild.window(cluster, rect(0, 0, CARD_W, CARD_H), {
		title = "DEFENCES",
		headerH = HEADER,
		titleSize = TITLE_SIZE,
		name = "Window",
	})
	self._window = window
	local header = window:FindFirstChild("Header")
	self._title = header and header:FindFirstChild("Title")
	local headerW = CARD_W * 0.988

	-- Back to every kind, at the header's left end, from a card
	local back = UiBuild.button(header, rect(BACK_X, HEADER * 0.48, BACK_W, BACK_H, 0, 0.5), {
		style = "Dark",
		text = "BACK",
		name = "Back",
		onClick = function()
			handler(self, "onBack")
		end,
	})
	self._back = back

	-- The level, in a chip at the header's right end
	local chip = UiBuild.slice(header, rect(headerW - CHIP_INSET, HEADER * 0.48, CHIP_W, 40, 1, 0.5), "chip")
	chip.Name = "Level"
	chip.ZIndex = 5
	self._levelChip = chip
	self._levelWord = UiBuild.text(chip, rect(48, 20, 90, 34, 0.5, 0.5), {
		text = "",
		size = 20,
		color = C.Gold,
		name = "Word",
		z = 6,
	})

	-- ---- a defence picked
	local defence = UiBuild.box(window, rect(0, 0, CARD_W, CARD_H), "Defence")
	defence.ZIndex = 5
	self._defence = defence

	local well = UiBuild.slice(defence, rect(WELL.x, WELL.y, WELL.w, WELL.h), "well")
	well.ZIndex = 5
	-- The rays turn inside it, not over the card
	well.ClipsDescendants = true
	local rays = UiBuild.image(well, rect(WELL.w / 2, WELL.h / 2, WELL.h * 1.5, WELL.h * 1.5, 0.5, 0.5), "rays")
	rays.Name = "Rays"
	rays.ImageColor3 = Color3.fromRGB(255, 200, 120)
	rays.ImageTransparency = 0.84
	rays.ZIndex = 6
	self._rays = rays
	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "Model"
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.fromRGB(150, 122, 100)
	viewport.LightColor = Color3.fromRGB(255, 236, 204)
	viewport.LightDirection = Vector3.new(-0.6, -1, -0.4)
	viewport.ZIndex = 7
	UiBuild.place(viewport, well, rect(8, 6, WELL.w - 16, WELL.h - 12))
	local camera = Instance.new("Camera")
	camera.FieldOfView = MODEL_FOV
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	self._viewport, self._viewCamera = viewport, camera

	self._pips = UiBuild.box(defence, rect(CARD_W / 2, WELL.y + WELL.h - 16, 200, PIP_H, 0.5, 0.5), "Pips")
	self._pips.ZIndex = 8
	self._rows = UiBuild.box(defence, rect(0, ROWS_TOP, CARD_W, ROW_H * 5), "Rows")
	self._rows.ZIndex = 6

	self._note = UiBuild.text(defence, rect(CARD_W / 2, NOTE_Y, CARD_W - 40, 26, 0.5, 0), {
		text = "",
		size = 16,
		font = F.Body,
		color = C.Body,
		outline = 1.2,
		name = "Note",
		z = 6,
	})

	local upgrade = UiBuild.button(defence, rect(CARD_W / 2, UPGRADE_Y, CARD_W - 36, UPGRADE_H, 0.5, 0.5), {
		style = "Green",
		text = "UPGRADE",
		size = 22,
		glyph = "g_chevron",
		shine = true,
		name = "Upgrade",
		onClick = function()
			self:_upgradePressed()
		end,
	})
	self._upgrade = upgrade
	upgrade.MouseEnter:Connect(function()
		self:_preview(true)
	end)
	upgrade.MouseLeave:Connect(function()
		self:_preview(false)
	end)

	-- The bottom row: Remove for a defence, Place for a kind -- placing, Stop
	local function rowButton(x: number, w: number, props)
		return UiBuild.button(defence, rect(x + w / 2, REMOVE_Y, w, REMOVE_H, 0.5, 0.5), props)
	end
	self._remove = rowButton(ROW_LEFT, ROW_RIGHT - ROW_LEFT, {
		style = "Red",
		text = "REMOVE",
		size = 21,
		glyph = "g_bag",
		name = "Remove",
		onClick = function()
			self:_removePressed()
		end,
	})

	-- ---- nothing picked: what stands on the grid
	local summary = UiBuild.box(window, rect(0, 0, CARD_W, CARD_H), "Summary")
	summary.ZIndex = 5
	self._summary = summary
	UiBuild.text(summary, rect(CARD_W / 2, HEADER + 18, CARD_W - 44, 52, 0.5, 0), {
		text = if touchOnly()
			then "Tap a kind to place or upgrade it, or a defence on the map to manage it."
			else "Click a kind to place or upgrade it, or a defence on the map to manage it.",
		size = 18,
		font = F.Body,
		color = C.Body,
		wrap = true,
		outline = 1.2,
		name = "Intro",
		z = 6,
	})
	self._kinds = UiBuild.box(summary, rect(0, HEADER + 84, CARD_W, KIND_ROW_H * #KIND_ORDER), "Kinds")
	self._kinds.ZIndex = 6
	self._total = UiBuild.text(summary, rect(CARD_W / 2, CARD_H - 40, CARD_W - 40, 30, 0.5, 0.5), {
		text = "",
		size = 19,
		color = C.Title,
		name = "Total",
		z = 6,
	})

	self:_slide(cluster, UDim2.new(1.4, 0, CARD_AT.Y.Scale, 0))
end

-- ---------------------------------------------------------------------------- the card

--[=[
	The back button shown or not, and the window's title with it: in the
	middle of the room between the back button and the level chip while it
	shows, and smaller (CARD_TITLE_SIZE) so the longest name fits that room;
	where the window put it otherwise (left, from TITLE_X, at TITLE_SIZE).

	Set straight on the title's scale, against the header's own design width:
	the kit's record of a frame's design size (UiBuild.designOf) is weakly held
	and can be gone by now -- re-placed through it, the title landed under the
	level chip.
]=]
function BarracksViewScreen:_setBack(on: boolean)
	self._back.Visible = on
	local title = self._title
	if not title then
		return
	end
	local headerW = CARD_W * 0.988
	local x, w, align, size
	if on then
		x = BACK_X + BACK_W + TITLE_GAP
		w = headerW - CHIP_INSET - CHIP_W - TITLE_GAP - x
		align = Enum.TextXAlignment.Center
		size = CARD_TITLE_SIZE
	else
		x = TITLE_X
		w = headerW - TITLE_X - HEADER * 1.2
		align = Enum.TextXAlignment.Left
		size = TITLE_SIZE
	end
	title.Position = UDim2.new(x / headerW, 0, title.Position.Y.Scale, title.Position.Y.Offset)
	title.Size = UDim2.new(w / headerW, 0, title.Size.Y.Scale, title.Size.Y.Offset)
	for _, label in title:GetDescendants() do
		if label:IsA("TextLabel") then
			label.TextXAlignment = align
			-- At its size as the kit keeps sizes (UiPixelScale), the shadow as
			-- far under the words as the kit puts it for that size (UiBuild.text)
			label:SetAttribute("PxTextSize", size)
			label.TextSize = size
			UiPixelScale.refresh(label)
			if label.Name == "Shadow" then
				label.Position = UDim2.fromScale(0, math.max(1.5, size * 0.09) / (HEADER * 0.95))
			end
		end
	end
end

-- The model of `info`'s defence at its level, turning in the well
function BarracksViewScreen:_showModel(info)
	for _, child in self._viewport:GetChildren() do
		if not child:IsA("Camera") then
			child:Destroy()
		end
	end
	if self._spin then
		self._spin:Disconnect()
		self._spin = nil
	end
	-- A kind not unlocked yet shows its first level: what unlocking it gives
	self._modelLevel = info and info.level
	local template = info and PlacedDefenceController:GetTemplate(info.key, math.max(info.level, 1))
	if not template then
		return
	end
	local model = template:Clone()
	for _, item in model:GetDescendants() do
		if item:IsA("BaseScript") or item:IsA("Sound") or item:IsA("ParticleEmitter") then
			item:Destroy()
		end
	end
	if model:IsA("Model") then
		model:PivotTo(CFrame.new())
	end
	model.Parent = self._viewport

	local ok, boxCFrame, boxSize = pcall(function()
		return (model :: Model):GetBoundingBox()
	end)
	if not ok then
		return
	end
	local centre = boxCFrame.Position
	local radius = boxSize.Magnitude / 2
	local distance = radius / math.sin(math.rad(MODEL_FOV) / 2) * MODEL_ROOM
	local camera = self._viewCamera
	local start = os.clock()
	local function place()
		local angle = (os.clock() - start) * MODEL_SPIN + math.rad(35)
		local eye = centre + Vector3.new(math.cos(angle), 0.62, math.sin(angle)).Unit * distance
		camera.CFrame = CFrame.lookAt(eye, centre)
	end
	place()
	self._spin = RunService.RenderStepped:Connect(place)
end

-- The pips under the well: a pip a level, filled up to its own, ringed in
-- gold up to what is unlocked for its kind, dim past that
function BarracksViewScreen:_showPips(info)
	for _, child in self._pips:GetChildren() do
		child:Destroy()
	end
	local count = if info and info.config then info.maxLevel else 0
	if count <= 1 then
		return
	end
	local width = count * PIP_W + (count - 1) * PIP_GAP
	local start = (200 - width) / 2
	for level = 1, count do
		local pip = Instance.new("Frame")
		pip.Name = "Pip" .. level
		pip.BorderSizePixel = 0
		pip.ZIndex = 8
		local owned = level <= info.level
		local open = level <= info.unlocked
		pip.BackgroundColor3 = if owned then C.Gold else Color3.fromRGB(42, 24, 12)
		UiBuild.place(pip, self._pips, rect(start + (level - 1) * (PIP_W + PIP_GAP), 0, PIP_W, PIP_H))
		UiBuild.corner(pip)
		UiBuild.stroke(pip, 2, if open then C.Gold else Color3.fromRGB(96, 70, 50))
	end
end

-- The stats: its art, its name, now, and the next level's in green -- and on
-- DAMAGE, the placed totems' boost (totemBoost). A totem's own card lists
-- what it gives.
function BarracksViewScreen:_showRows(info)
	for _, child in self._rows:GetChildren() do
		child:Destroy()
	end
	if not info or not info.stats and not info.totem and info.maxHitpoints <= 0 then
		return
	end
	local list = placedUpgrade.rows(info)
	local showNext = info.upgrade == "ok" or info.upgrade == "money" or info.upgrade == "locked"
	local boost = if info.totem then 0 else totemBoost.defences()
	for i, row in list do
		if i > 5 then
			break
		end
		local y = (i - 1) * ROW_H
		local icon = if string.sub(row.art, 1, 2) == "g_"
			then UiBuild.glyph(self._rows, rect(38, y + ROW_H / 2, 24, 24, 0.5, 0.5), row.art, C.Muted)
			else UiBuild.image(self._rows, rect(38, y + ROW_H / 2, 28, 26, 0.5, 0.5), row.art)
		icon.ZIndex = 7
		UiBuild.text(self._rows, rect(60, y + 5, 150, 32), {
			text = row.name,
			size = 18,
			color = C.Muted,
			align = "left",
			outline = 1.5,
			name = "Name",
			z = 7,
		})
		-- Every defence's damage gets the placed totems' percent on top
		if row.name == "DAMAGE" and boost > 0 then
			totemBoost.badge(self._rows, TOTEM_BADGE_X, y + ROW_H / 2, boost, 7)
		end
		local after = showNext and row.after or nil
		UiBuild.text(self._rows, rect(CARD_W - 22 - (if after then 74 else 0), y + 5, 170, 32, 1, 0), {
			text = row.now,
			size = 21,
			-- A totem's boosts in the green the DAMAGE rows give them
			color = if info.totem then C.Green else C.White,
			align = "right",
			name = "Now",
			z = 7,
		})
		if after then
			UiBuild.text(self._rows, rect(CARD_W - 22, y + 5, 74, 32, 1, 0), {
				text = "\u{203A} " .. after,
				size = 21,
				-- What the next level gives: green once it can be had
				color = if info.upgrade == "locked" then C.Muted else C.Green,
				align = "right",
				name = "Next",
				z = 7,
			})
		end
	end
end

local NOTES = {
	ok = "",
	money = "Not enough money yet",
	max = "As strong as it gets",
}

-- A button in `style`, its glyph tinted the way its words are
local function restyle(button: GuiObject, style: string)
	UiButton.setStyle(button, style)
	local icon = button:FindFirstChild("Icon", true)
	local look = UiButton.Styles[style]
	if icon and icon:IsA("ImageLabel") and icon:GetAttribute("Glyph") and look then
		icon.ImageColor3 = look.Text
	end
end

function BarracksViewScreen:_showButtons(info)
	if info.kindCard then
		self:_showKindButtons(info)
	else
		self:_showDefenceButtons(info)
	end
	self:_showRow()
end

-- The bottom row: a defence's Remove. A kind's card has none -- being on it
-- is placing it (the user, 11-20: "dont make the place button")
function BarracksViewScreen:_showRow()
	local info = self._info
	self._remove.Visible = info ~= nil and not info.kindCard and info.removable
end

-- A kind's Upgrade -- its next level, as its panel sells it -- and, over it,
-- what one put down costs
function BarracksViewScreen:_showKindButtons(info)
	local upgrade = self._upgrade
	local icon = upgrade:FindFirstChild("Icon", true)
	local state = info.upgrade
	local buying = UpgradeLock.isLocked("Upgrade" .. info.key)
	if buying then
		restyle(upgrade, "Dark")
		UiBuild.setButtonIcon(upgrade, "g_hourglass")
		if icon then
			icon.Rotation = 0
		end
		UiBuild.setButtonText(upgrade, "UPGRADING...")
	elseif state == "ok" or state == "money" then
		-- Still for sale while placing: what goes down next is the new level
		restyle(upgrade, if state == "ok" and not self._busy then "Green" else "Dark")
		UiBuild.setButtonIcon(upgrade, "g_chevron")
		if icon then
			icon.Rotation = 180
		end
		UiBuild.setButtonText(
			upgrade,
			if info.level < 1
				then ("UNLOCK  \u{00B7}  %s"):format(money(info.levelPrice))
				else ("UPGRADE TO LV %d  \u{00B7}  %s"):format(info.level + 1, money(info.levelPrice))
		)
	elseif state == "order" then
		restyle(upgrade, "Dark")
		UiBuild.setButtonIcon(upgrade, "g_lock")
		if icon then
			icon.Rotation = 0
		end
		UiBuild.setButtonText(upgrade, "LOCKED")
	else
		restyle(upgrade, "Dark")
		UiBuild.setButtonIcon(upgrade, "g_star")
		if icon then
			icon.Rotation = 0
		end
		UiBuild.setButtonText(upgrade, "MAX LEVEL")
	end

	-- The line over it: unlocked, what each one put down costs and how; not
	-- yet, what stands in the way
	local note, short = "", false
	if info.place == "locked" then
		if state == "order" then
			note = ("Unlock the %s first"):format(string.lower(info.before or "one before it"))
		elseif state == "money" and not buying then
			note, short = "Not enough money to unlock it yet", true
		else
			note = "Unlock it to put it on the grid"
		end
	else
		local each = money(info.placePrice)
		if info.place == "money" then
			note, short = ("%s each  \u{00B7}  not enough money"):format(each), true
		else
			note = if touchOnly()
				then ("%s each  \u{00B7}  tap the map to place"):format(each)
				else ("%s each  \u{00B7}  click the map to place"):format(each)
		end
	end
	UiDraw.setText(self._note, note)
	UiDraw.setColor(self._note, if short then C.Red else C.Body)
end

-- A placed defence's Upgrade -- to what is unlocked for its kind -- and its
-- Remove
function BarracksViewScreen:_showDefenceButtons(info)
	local upgrade, remove = self._upgrade, self._remove
	local state = info.upgrade
	local icon = upgrade:FindFirstChild("Icon", true)
	if state == "ok" or state == "money" then
		restyle(upgrade, if state == "ok" and not self._busy and not self._mode then "Green" else "Dark")
		UiBuild.setButtonIcon(upgrade, "g_chevron")
		if icon then
			icon.Rotation = 180
		end
		UiBuild.setButtonText(upgrade, ("UPGRADE TO LV %d  \u{00B7}  %s"):format(info.target, money(info.cost)))
	elseif state == "locked" then
		restyle(upgrade, "Dark")
		UiBuild.setButtonIcon(upgrade, "g_lock")
		if icon then
			icon.Rotation = 0
		end
		UiBuild.setButtonText(upgrade, ("LEVEL %d LOCKED"):format(info.level + 1))
	elseif state == "max" then
		restyle(upgrade, "Dark")
		UiBuild.setButtonIcon(upgrade, "g_star")
		if icon then
			icon.Rotation = 0
		end
		UiBuild.setButtonText(upgrade, "MAX LEVEL")
	else
		restyle(upgrade, "Dark")
		UiBuild.setButtonIcon(upgrade, "g_lock")
		if icon then
			icon.Rotation = 0
		end
		UiBuild.setButtonText(upgrade, "STAYS AS IT IS")
	end

	-- What the line over the buttons says -- with nothing else to say, how
	-- it is moved
	local note = NOTES[state]
	if state == "ok" and info.healthShare < 0.999 and info.maxHitpoints > 0 then
		note = "Upgrading repairs it too"
	elseif state == "locked" then
		-- Where its kind's levels are unlocked: its own card in the list here,
		-- as on its panel in the world
		note = ("Upgrade the %s to level %d in the list first"):format(string.lower(info.title), info.level + 1)
	elseif state == "fixed" then
		note = if info.key == "TeslaTower"
			then "Bought with Robux: moved, never upgraded"
			else "A totem can be moved, not upgraded"
	end
	if not note or note == "" then
		note = "Drag it on the map to move it"
	end
	UiDraw.setText(self._note, note)
	UiDraw.setColor(self._note, if state == "money" then C.Red else C.Body)

	UiBuild.setButtonText(
		remove,
		if info.refund > 0 then ("REMOVE  \u{00B7}  +%s"):format(money(info.refund)) else "REMOVE"
	)
	restyle(remove, if self._busy then "Dark" else "Red")
end

-- The barracks' upgrade as it stands: their next level's price -- green with
-- the money for it -- upgrading while their level-up plays, gone at the top
function BarracksViewScreen:_showBarracks()
	local cluster, button = self._barracks, self._barracksButton
	if not (cluster and button) then
		return
	end
	local level = tonumber(workspace:GetAttribute("BarrackLevel")) or 0
	local tier = BarrackConfig.Capacity[level + 1]
	local price = tier and tonumber(tier.price)
	if level >= BarrackConfig.MaxLevel or not price then
		cluster.Visible = false
		return
	end
	cluster.Visible = true
	local icon = button:FindFirstChild("Icon", true)
	if UpgradeLock.isLocked(BARRACKS_PANEL) then
		restyle(button, "Dark")
		UiBuild.setButtonIcon(button, "g_hourglass")
		if icon then
			icon.Rotation = 0
		end
		UiBuild.setButtonText(button, "UPGRADING...")
		return
	end
	local dollars = tonumber(workspace:GetAttribute("Dollars")) or 0
	restyle(button, if dollars >= price then "Green" else "Dark")
	UiBuild.setButtonIcon(button, "g_chevron")
	if icon then
		-- The chevron points down as drawn: up, for more
		icon.Rotation = 180
	end
	local written = UiDraw.Currency .. (if price >= 10000 then UiDraw.short(price) else UiDraw.amount(price))
	UiBuild.setButtonText(button, ("UPGRADE BARRACKS  \u{00B7}  %s"):format(written))
end

--[=[
	Where the barracks' upgrade goes: its top edge's middle on `point`, in the
	camera's view pixels -- the middle of the board's near edge, once the
	camera is where it is going (BarracksViewController). `glide` eases it
	there, as the camera eases to frame a grown board.

	The view's pixels are not this screen's everywhere: on a phone with a
	notch the two need not start in the same place, and drawn at the view's
	the upgrade sat off the board, far to its left (the user, 12-02: "on
	mobile ... the button for upgrade was veryu much on the left and
	overlapping a bit the grid"). So it is put on this screen first
	(viewportOrigin), as the tutorial's marks round the world are.
]=]
function BarracksViewScreen:placeBarracks(point: Vector2, glide: boolean?)
	self._barracksPoint = point
	local cluster = self._barracks
	if not cluster or not self._entered or self._barracksRising then
		-- Put there as it comes up (enter)
		return
	end
	local shown = self:_barracksSpot()
	if glide then
		TweenService:Create(cluster, GLIDE, { Position = shown }):Play()
	else
		cluster.Position = shown
	end
end

-- The barracks' upgrade's spot on this screen, and the one under the screen's
-- foot it comes up from and goes back down to
function BarracksViewScreen:_barracksSpot(): (UDim2, UDim2)
	local at = self._barracksPoint - viewportOrigin(self._gui)
	return UDim2.fromOffset(at.X, at.Y), UDim2.new(0, at.X, 1, 24)
end

-- What stands on the grid, kind by kind, for the card with nothing picked
--[=[
	A kind's picture for its row in the summary (the user, 11-20: "an icon of
	the defence instead of the text of what it is"): its own model at `level`,
	still, in a little well of its own, from the angle the card's turns past.
	Kept between refreshes -- the summary is drawn again whenever the money
	moves -- and made again only for a new level.
]=]
function BarracksViewScreen:_kindIcon(key: string, level: number): ViewportFrame
	local cached = self._icons[key]
	if cached and cached.level == level then
		return cached.frame
	end
	if cached then
		cached.frame:Destroy()
	end
	local frame = Instance.new("ViewportFrame")
	frame.Name = "Icon"
	frame.BackgroundTransparency = 1
	frame.Ambient = Color3.fromRGB(150, 122, 100)
	frame.LightColor = Color3.fromRGB(255, 236, 204)
	frame.LightDirection = Vector3.new(-0.6, -1, -0.4)
	frame.ZIndex = 7
	local camera = Instance.new("Camera")
	camera.FieldOfView = MODEL_FOV
	camera.Parent = frame
	frame.CurrentCamera = camera
	local template = PlacedDefenceController:GetTemplate(key, level)
	if template then
		local model = template:Clone()
		for _, item in model:GetDescendants() do
			if item:IsA("BaseScript") or item:IsA("Sound") or item:IsA("ParticleEmitter") then
				item:Destroy()
			end
		end
		if model:IsA("Model") then
			model:PivotTo(CFrame.new())
			local ok, boxCFrame, boxSize = pcall(function()
				return model:GetBoundingBox()
			end)
			if ok then
				local centre = boxCFrame.Position
				local distance = boxSize.Magnitude / 2 / math.sin(math.rad(MODEL_FOV) / 2) * ICON_ROOM
				local eye = centre + Vector3.new(math.cos(ICON_ANGLE), 0.62, math.sin(ICON_ANGLE)).Unit * distance
				camera.CFrame = CFrame.lookAt(eye, centre)
			end
		end
		model.Parent = frame
	end
	self._icons[key] = { level = level, frame = frame }
	return frame
end

function BarracksViewScreen:_showSummary()
	-- The kinds' pictures kept for the rows drawn again here
	for _, entry in self._icons do
		entry.frame.Parent = nil
	end
	for _, child in self._kinds:GetChildren() do
		child:Destroy()
	end
	local counts, total = {}, 0
	for _, part in CollectionService:GetTagged("PlacedDefence") do
		local key = part:GetAttribute("Defence")
		if type(key) == "string" then
			counts[key] = (counts[key] or 0) + 1
			total += 1
		end
	end
	-- Each kind a row, and each row a button to its own card: lit under the
	-- mouse, with a chevron to say it goes somewhere
	local UiSound = shared("UiSound")
	local rowW = CARD_W - 24
	local y = 0
	for _, key in KIND_ORDER do
		local kind = placedUpgrade.Kinds[key]
		if not kind then
			continue
		end
		local unlocked = tonumber(workspace:GetAttribute(kind.unlocked)) or 0
		local count = counts[key] or 0
		local dim = unlocked < 1

		local row = Instance.new("TextButton")
		row.Name = key
		row.Text = ""
		row.AutoButtonColor = false
		row.BorderSizePixel = 0
		row.BackgroundColor3 = ROW_LIGHT
		row.BackgroundTransparency = 1
		row.ZIndex = 6
		UiBuild.place(row, self._kinds, rect(12, y + 2, rowW, KIND_ROW_H - 4))
		UiBuild.corner(row, UDim.new(0.2, 0))
		row.MouseEnter:Connect(function()
			row.BackgroundTransparency = ROW_LIT
			UiSound.play("tick", nil, row)
		end)
		row.MouseLeave:Connect(function()
			row.BackgroundTransparency = 1
		end)
		row.Activated:Connect(function()
			UiSound.play("press", nil, row)
			handler(self, "onKind", key)
		end)

		-- Its picture, not its name: its model at the level unlocked (its first
		-- while locked, faded) -- and the rest down the row's middle
		local middle = (KIND_ROW_H - 4) / 2
		local icon = self:_kindIcon(key, math.max(unlocked, 1))
		icon.ImageTransparency = if dim then ICON_LOCKED else 0
		UiBuild.place(icon, row, rect(8, 2, ICON_W, KIND_ROW_H - 8))
		UiBuild.text(row, rect(250, middle, 60, 32, 1, 0.5), {
			text = if count > 0 then ("\u{00D7}%d"):format(count) else "-",
			size = 20,
			color = if count > 0 then C.White else C.Muted,
			align = "right",
			name = "Count",
			z = 7,
		})
		local chip = UiBuild.slice(row, rect(rowW - 36, middle, 92, 32, 1, 0.5), "chip")
		chip.ZIndex = 7
		UiBuild.text(chip, rect(46, 16, 84, 28, 0.5, 0.5), {
			text = if dim then "LOCKED" else ("LV %d"):format(unlocked),
			size = 16,
			color = if dim then C.Muted else C.Gold,
			z = 8,
		})
		local chevron = UiBuild.glyph(row, rect(rowW - 18, middle, 18, 18, 0.5, 0.5), "g_chevron", C.Muted)
		-- Drawn pointing down: a quarter turn back points it on
		chevron.Rotation = -90
		chevron.ZIndex = 7
		y += KIND_ROW_H
	end
	UiDraw.setText(
		self._total,
		if total == 1 then "1 DEFENCE ON THE GRID" else ("%d DEFENCES ON THE GRID"):format(total)
	)
end

--[=[
	The card for `part`, a placed defence's part, or the summary for nil. The
	same part again just refreshes it.
]=]
function BarracksViewScreen:show(part: BasePart?)
	local changed = part ~= self._part or self._kind ~= nil
	self._part = part
	self._kind = nil
	if changed then
		self:_preview(false)
	end
	local info = placedUpgrade.read(part)
	self._info = info
	if not info then
		self._part = nil
		self._defence.Visible = false
		self._summary.Visible = true
		self._levelChip.Visible = false
		self:_setBack(false)
		if self._title then
			UiDraw.setText(self._title, "DEFENCES")
		end
		self:_showModel(nil)
		self:_showSummary()
		self:_showRow()
		return
	end
	self._defence.Visible = true
	self._summary.Visible = false
	self:_setBack(true)
	self._levelChip.Visible = info.maxLevel > 1 or info.level > 1
	UiDraw.setText(self._levelWord, ("LV %d"):format(info.level))
	if self._title then
		UiDraw.setText(self._title, info.title)
	end
	if changed then
		self:_showModel(info)
		-- A little pop on the card as a new defence comes into it
		local scale = self._window:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
		scale.Parent = self._window
		scale.Scale = 0.97
		TweenService:Create(scale, SHOW, { Scale = 1 }):Play()
	end
	self:_showPips(info)
	self:_showRows(info)
	self:_showButtons(info)
end

--[=[
	The card for a kind of defence (placedUpgrade.readKind): its model at the
	level unlocked for it, that level and its stats with the next level's, its
	Upgrade and its Place. The same kind again just refreshes it.
]=]
function BarracksViewScreen:showKind(key: string)
	local info = placedUpgrade.readKind(key)
	if not info then
		self:show(nil)
		return
	end
	local changed = key ~= self._kind
	if changed then
		self:_preview(false)
	end
	self._kind = key
	self._part = nil
	self._info = info
	self._defence.Visible = true
	self._summary.Visible = false
	self:_setBack(true)
	self._levelChip.Visible = true
	UiDraw.setText(self._levelWord, if info.level < 1 then "LOCKED" else ("LV %d"):format(info.level))
	if self._title then
		UiDraw.setText(self._title, info.title)
	end
	-- Its model again once its level moves on: an upgrade shows what it bought
	if changed or self._modelLevel ~= info.level then
		self:_showModel(info)
	end
	if changed then
		local scale = self._window:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
		scale.Parent = self._window
		scale.Scale = 0.97
		TweenService:Create(scale, SHOW, { Scale = 1 }):Play()
	end
	self:_showPips(info)
	self:_showRows(info)
	self:_showButtons(info)
end

--[=[
	"place" or nil: the card's buttons -- Stop while placing -- and the hint
	at the foot to match.
]=]
function BarracksViewScreen:setMode(mode: string?)
	self._mode = mode
	if mode then
		self:_preview(false)
	end
	self:_showHint()
	if self._info then
		self:_showButtons(self._info)
	else
		self:_showRow()
	end
end

-- The hint at the foot for `kind` -- "drag" while a defence is being dragged,
-- "sell" while it is off the grid (with `value`, what selling it pays) -- or,
-- for nil, the mode's again
function BarracksViewScreen:setHint(kind: string?, value: number?)
	self._hintKind = kind
	self._hintValue = value
	self:_showHint()
end

function BarracksViewScreen:_showHint()
	local label = self._hintText
	if not label then
		return
	end
	local hints = if touchOnly() then HINTS.touch else HINTS.mouse
	local kind = self._hintKind or self._mode or "pick"
	local text = hints[kind]
	if kind == "sell" and self._hintValue and self._hintValue > 0 then
		text = ("%s  \u{00B7}  +%s"):format(text, money(self._hintValue))
	end
	UiDraw.setText(label, text)
end

function BarracksViewScreen:refresh()
	if self._kind then
		self:showKind(self._kind)
	else
		self:show(self._part)
	end
end

function BarracksViewScreen:busy(on: boolean)
	self._busy = on
	if self._info then
		self:_showButtons(self._info)
	end
end

-- The Upgrade button hovered: the next level's reach shown on the map
function BarracksViewScreen:_preview(on: boolean)
	local info = self._info
	-- Only for a defence on the map: a kind's card has nothing picked there
	local wanted = on
		and info ~= nil
		and not info.kindCard
		and not self._mode
		and info.nextStats ~= nil
		and info.upgrade ~= "max"
	if wanted == self._previewing then
		return
	end
	self._previewing = wanted
	if self._handlers.onPreview then
		self._handlers.onPreview(if wanted then info else nil)
	end
end

function BarracksViewScreen:_upgradePressed()
	local info = self._info
	if self._busy or not info then
		return
	end
	if info.kindCard then
		-- Without the money, still asked: its panel's own refusal says what it
		-- costs (TycoonController)
		if (info.upgrade == "ok" or info.upgrade == "money") and not UpgradeLock.isLocked("Upgrade" .. info.key) then
			handler(self, "onUpgradeKind", info.key)
		end
		return
	end
	if info.upgrade ~= "ok" then
		return
	end
	handler(self, "onUpgrade", self._part, info)
end

function BarracksViewScreen:_removePressed()
	local info = self._info
	if self._busy or self._mode or not info or info.kindCard or not info.removable then
		return
	end
	-- Straight away: no second press to make sure (the user, 11-20: "once
	-- ive pressed delete, it just deletes")
	if self._handlers.onRemove then
		self._handlers.onRemove(self._part, info)
	end
end

-- ---------------------------------------------------------------------------- up and away

function BarracksViewScreen:enter()
	self._gui.Enabled = true
	self._entered = true
	self:show(nil)
	TweenService:Create(self._glow, FADE, { ImageTransparency = GLOW_SHOWN }):Play()
	TweenService:Create(self._vignette, FADE, { ImageTransparency = VIGNETTE_SHOWN }):Play()
	for i, slide in self._slides do
		local info = TweenInfo.new(SHOW.Time, SHOW.EasingStyle, SHOW.EasingDirection, 0, false, 0.25 + i * 0.05)
		TweenService:Create(slide.group, info, { Position = slide.shown }):Play()
	end
	-- Up from under the screen to the board's edge, landing as the board does:
	-- its spot on this screen worked out as it sets off, the screen laid out
	-- by then (one just made may not have placed itself yet: viewportOrigin)
	local cluster = self._barracks
	if cluster and self._barracksPoint then
		local _, hidden = self:_barracksSpot()
		cluster.Position = hidden
		self._barracksRising = true
		task.delay(BARRACKS_IN, function()
			self._barracksRising = false
			if not self._entered or not self._gui then
				return
			end
			local shown, under = self:_barracksSpot()
			cluster.Position = under
			TweenService:Create(cluster, SHOW, { Position = shown }):Play()
		end)
	end
end

--[=[
	Where the card's left edge shows on a `viewport` that big, in pixels, once
	slid in: worked out as the kit sizes it (a cluster fitted to the screen,
	grown on a small one, and the card no taller than the screen: _build), so
	it is known before the card has been laid out, or the screen made.
]=]
function BarracksViewScreen.cardLeft(viewport: Vector2): number
	local grown = UiBuild.boost()
	local fit = math.min(1, 0.96 / (CARD_H / 900 * grown))
	local perDesign = math.min(viewport.X / UiBuild.CANVAS.X, viewport.Y / UiBuild.CANVAS.Y) * grown * fit
	return viewport.X * CARD_AT.X.Scale - CARD_W * perDesign
end

--[=[
	How low the board's edge may come on a `viewport` that big, in the camera's
	design pixels (900 the screen's height, as BarracksViewCamera lays it out),
	for the barracks' upgrade under it to clear the hint at the foot -- both of
	them grown on a small touch screen (the mobile integration, 11-20).
]=]
function BarracksViewScreen.boardFloor(viewport: Vector2): number
	local hintTop = HINT_BOTTOM - HINT_H * touchGrow()
	local toScreen = viewport.Y / UiBuild.CANVAS.Y
	if toScreen <= 0 then
		return hintTop - (BARRACKS_GAP + BARRACKS_H) - FLOOR_GAP
	end
	local perDesign = math.min(viewport.X / UiBuild.CANVAS.X, toScreen) * UiBuild.boost()
	return hintTop - (BARRACKS_GAP + BARRACKS_H) * perDesign / toScreen - FLOOR_GAP
end

--[=[
	Whether a point on the screen -- viewport pixels, as the mouse and the
	camera measure it (the map's pointOf) -- is on one of the panels, not the
	map. A panel's AbsolutePosition is measured from under the top bar (the
	GUI inset), even on this screen that ignores it, so the point is taken
	there first. Compared as it came, every panel's reach stood a top bar's
	height above the panel: the barracks' upgrade's lay over the board's bottom
	row, taking the pointer off the map there (the user, 11-21: "its like
	signal is losing for the bottom row").
]=]
function BarracksViewScreen:covers(point: Vector2): boolean
	local guiPoint = point - GuiService:GetGuiInset()
	local function on(group: GuiObject): boolean
		local at, size = group.AbsolutePosition, group.AbsoluteSize
		return guiPoint.X >= at.X and guiPoint.X <= at.X + size.X and guiPoint.Y >= at.Y and guiPoint.Y <= at.Y + size.Y
	end
	for _, slide in self._slides do
		if slide.group.Visible and on(slide.group) then
			return true
		end
	end
	return self._barracks ~= nil and self._barracks.Visible and on(self._barracks)
end

function BarracksViewScreen:leave(onDone: (() -> ())?)
	self:_preview(false)
	self._entered = false
	TweenService:Create(self._glow, HIDE, { ImageTransparency = 1 }):Play()
	TweenService:Create(self._vignette, HIDE, { ImageTransparency = 1 }):Play()
	for _, slide in self._slides do
		TweenService:Create(slide.group, HIDE, { Position = slide.hidden }):Play()
	end
	if self._barracks and self._barracksPoint and self._gui then
		local _, hidden = self:_barracksSpot()
		TweenService:Create(self._barracks, HIDE, { Position = hidden }):Play()
	end
	task.delay(HIDE.Time + 0.05, function()
		if onDone then
			onDone()
		end
	end)
end

function BarracksViewScreen:destroy()
	if self._spin then
		self._spin:Disconnect()
		self._spin = nil
	end
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	for _, entry in self._icons do
		entry.frame:Destroy()
	end
	table.clear(self._icons)
	if self._gui then
		self._gui:Destroy()
		self._gui = nil
	end
end

-- The ScreenGui's name, for whatever has to know the map is up
BarracksViewScreen.Name = SCREEN_NAME

return BarracksViewScreen
