--!nonstrict

--[=[
	The gameplay HUD, in the lobby's style: drawn in code with the lobby's
	kit (ReplicatedStorage.Shared.ui: UiBuild, UiButton, UiKit, the lobby's
	art in UiAssets), laid out on its 1600 x 900 design, so the game and the
	lobby read as one.

	Built once, the first time anything asks for it (GameHud.get()), and
	kept for the session (ResetOnSpawn off). Every controller that shows
	something gets its part from here and fills it in; none of them builds
	UI of its own any more.

	  top left        the barracks button under Roblox's button: opens the
	                  barracks' defence map, wherever you are
	                  (BarracksController)
	  top centre      world: day or night, the wave and what is left of it,
	                  a bar; before the game starts, the waiting banner in its
	                  place
	  top right       every button, in a column: Start Night (or Day), Skip
	                  Wave, the X key's actions (Drop, Sell, To Base), and last
	                  the AUTO-SKIP switch
	  between them    informator: what you are looking at, and its health --
	                  level with the world bar and as tall, dropping in from
	                  the top as it fades in
	  bottom left     the wallet (money and bones, side by side) standing on the
	                  oil tank card, as wide as it: the tank, the oil in the
	                  tank of what it holds, the tank's health under it, the
	                  drill's level, the pipes connected of those owned, and the
	                  bomb tier
	  bottom centre   over Satchel's hotbar, from the bottom up: the barrel
	                  filling, and the messages (toasts)
	  bottom right    the player card: the avatar's headshot, the name, health
	                  and armour -- in the corner, the gun's ammo box standing
	                  on it (top right on a touch screen, where the thumbs are
	                  at the bottom)

	That is the mouse and keyboard's. A touch screen -- a phone or a tablet --
	has its own (the user's mock, 11-14), its thumbs at the bottom corners and
	Roblox's own top bar at the top left:

	  top left        the wallet in words alone, a line each under the top
	                  bar's buttons: money, the oil in the tank, bones; the
	                  two little squares side by side under them
	  top centre      the day's button alone, level with the top bar's buttons,
	                  and every other button in a row under it, bigger than
	                  the day's (the user, 11-23), in the column's order
	  top right       the world in words alone: the title big, level with the
	                  top bar's buttons, what is left and the bar under it; the
	                  informator under that
	  bottom left     health, the heart on its bar, and armour's bar under it,
	                  on the bottom line -- clear of where Roblox's thumbstick
	                  rests, and drawn under it (a screen of its own) -- the
	                  gun's ammo box standing on them
	  bottom centre   as on a computer
	  bottom right    Roblox's jump button, in the HUD's wood (TouchJumpController)

	The oil tank card and the player card are a computer's. The layout follows
	the input (a tablet's keyboard put on or taken off), and a touch screen's
	top row follows the top bar (GuiService.TopbarInset).

	Old copies of the HUD (the StarterGui "ScreenGui" and "RespawnGui" of a
	place not yet updated) are taken out of PlayerGui as this one is built,
	so the two never show at once.

	Everything here registers with UIController under the tags it used to
	have (DayNight, Health, NotificationFrame, ...), so HideScreens -- the
	respawn screen, the upgrade tree -- hides this HUD the same way.
]=]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local TextService = game:GetService("TextService")

local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local UiKit = shared("UiKit")
local UiButton = shared("UiButton")
local UiPixelScale = shared("UiPixelScale")
local UiAssets = shared("UiAssets")
local UiSound = shared("UiSound")
local UiFadeUp = shared("UiFadeUp")
local UIController = shared("UIController")

local LocalPlayer = Players.LocalPlayer
local C = UiDraw.Colors
local F = UiDraw.Fonts

local GameHud = {}

local views = nil

-- Satchel's hotbar's height until it is up and measured: 60 pixel slots with
-- 5 pixel gaps, at the very bottom (scaleHotbar sizes it with the HUD once up)
local HOTBAR_FALLBACK = 70
-- Room left between the hotbar and the HUD over it, in pixels
local HOTBAR_GAP = 6

-- Bar colours, top to bottom
local BAR = {
	Gold = { Color3.fromRGB(255, 228, 120), Color3.fromRGB(240, 160, 40) },
	Day = { Color3.fromRGB(255, 232, 140), Color3.fromRGB(236, 150, 36) },
	Night = { Color3.fromRGB(255, 118, 92), Color3.fromRGB(176, 30, 44) },
	Wait = { Color3.fromRGB(176, 220, 255), Color3.fromRGB(78, 132, 210) },
	Dusk = { Color3.fromRGB(255, 170, 110), Color3.fromRGB(150, 70, 120) },
	Health = { Color3.fromRGB(255, 120, 100), Color3.fromRGB(196, 32, 48) },
	Armour = { Color3.fromRGB(196, 228, 250), Color3.fromRGB(82, 132, 186) },
	-- The oil tank's health: green, gold once worn, red once low
	Tank = { Color3.fromRGB(155, 232, 108), Color3.fromRGB(63, 168, 46) },
	Oil = { Color3.fromRGB(255, 214, 120), Color3.fromRGB(212, 140, 30) },
	Fill = { Color3.fromRGB(255, 228, 120), Color3.fromRGB(226, 136, 30) },
}
GameHud.BarColors = BAR

local POP = TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local BEAT = TweenInfo.new(0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)

-- A phone or a tablet: a touch screen, unless it has both a keyboard and a
-- mouse (a touch laptop: a computer). A tablet with a keyboard put on it is
-- still a tablet (the user, 11-14: "and tablets").
local function isTouchOnly(): boolean
	return UserInputService.TouchEnabled and not (UserInputService.KeyboardEnabled and UserInputService.MouseEnabled)
end

-- The layout the HUD is in: a touch screen's, or the mouse and keyboard's
-- (the header). Read as the HUD is built, and again as the input changes.
local touchLayout = false
local layoutWatchers: { () -> () } = {}

-- `callback` now, and again whenever the layout changes or the top bar moves
-- (a touch screen's top row stands on it)
local function onLayout(callback: () -> ())
	table.insert(layoutWatchers, callback)
	callback()
end

local function relayout()
	touchLayout = isTouchOnly()
	for _, callback in layoutWatchers do
		task.spawn(callback)
	end
end

-- On a touch screen, how far in from the sides the HUD stands: this share of
-- the screen's width, as the corner stacks do on a computer (the HUD's screen
-- already keeps clear of a notch)
local TOUCH_EDGE = 0.01

-- The top bar's row, in the HUD's pixels down from the top: its middle, where
-- Roblox's own buttons stand, and its foot (GuiService.TopbarInset: the room
-- the bar leaves free, as tall as it). Roblox's own height if it is hidden.
local TOP_BAR_H = 58
local function topBar(): (number, number)
	local inset = GuiService.TopbarInset
	local top, bottom = inset.Min.Y, inset.Max.Y
	if bottom - top < 1 then
		top, bottom = 0, TOP_BAR_H
	end
	return (top + bottom) / 2, bottom
end

-- A little pop on a label whose number just went up: it swells and settles
local function pulse(object: GuiObject)
	local scale = object:FindFirstChildOfClass("UIScale")
	if not scale then
		scale = Instance.new("UIScale")
		scale.Parent = object
	end
	scale.Scale = 1.14
	TweenService:Create(scale, POP, { Scale = 1 }):Play()
end
GameHud.pulse = pulse

-- A short shake, for something hit: tipped `degrees` one way and the other,
-- and level again
local function shake(object: GuiObject, degrees: number)
	local tip = TweenService:Create(
		object,
		TweenInfo.new(0.045, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 3, true),
		{ Rotation = degrees }
	)
	tip.Completed:Once(function()
		object.Rotation = 0
	end)
	tip:Play()
end

-- A jolt: shoved up to `peak` of its size and settling back, harder than a pulse
local function bump(object: GuiObject, peak: number)
	local scale = object:FindFirstChildOfClass("UIScale")
	if not scale then
		scale = Instance.new("UIScale")
		scale.Parent = object
	end
	scale.Scale = peak
	TweenService:Create(scale, POP, { Scale = 1 }):Play()
end

-- Rich text's tags taken out, for measuring
local function plain(text: string): string
	return (text:gsub("<[^>]+>", ""))
end

-- The HUD's words, as an Enum.Font to measure with: Builder Sans ExtraBold
-- where this Roblox has it by that name
local MEASURE_FONT = (function()
	local ok, font = pcall(function()
		return (Enum.Font :: any).BuilderSansExtraBold
	end)
	return if ok and font then font else Enum.Font.GothamBold
end)()

-- How wide `text` is drawn at `size`, in the same pixels as the size
local function measureText(text: string, size: number): number
	local ok, bounds = pcall(TextService.GetTextSize, TextService, plain(text), size, MEASURE_FONT, Vector2.new(4000, 200))
	if ok then
		return bounds.X
	end
	return #plain(text) * size * 0.55
end

-- The old HUD's screens in StarterGui, which this one replaces
local LEGACY_SCREENS = { ScreenGui = true, RespawnGui = true }

-- Takes the old StarterGui screens out of PlayerGui, if the place still has
-- them -- and tells UIController not to wait for them, or it waits forever
local function removeLegacy(playerGui: Instance)
	for name in LEGACY_SCREENS do
		UIController:RetireScreen(name)
	end
	local function check(child: Instance)
		if child:IsA("ScreenGui") and not child:GetAttribute("UiBuild") then
			if LEGACY_SCREENS[child.Name] then
				child:Destroy()
			end
		end
	end
	for _, child in playerGui:GetChildren() do
		check(child)
	end
	playerGui.ChildAdded:Connect(function(child)
		task.defer(check, child)
	end)
end

--------------------------------------------------------------------------------
-- World: day/night, the wave, the buttons under it
--------------------------------------------------------------------------------

-- Every button in the row under the bar the one size, START DAY's, in
-- design pixels: the day's buttons and the X key's actions alike. 200 across,
-- as the user asked them 20% narrower (11-11, from 250); their words 14, so
-- every label leaves room to spread out (from 19)
local BUTTON_W, BUTTON_H, BUTTON_TEXT = 200, 54, 14
-- Inside each, spread out (the user, 11-11: "more spacey"): the icon and the
-- key cap BUTTON_EDGE in from the ends (the button art's bevel is 5), the
-- words midway between, BUTTON_GAP from either at the least. The icon's slot
-- as a share of the face's height: for a picture (the sun is the widest) or
-- a glyph.
local BUTTON_EDGE, BUTTON_GAP = 10, 4.5
local BUTTON_ART_SLOT, BUTTON_GLYPH_SLOT = 0.9, 0.8
-- The least kept clear of the ends by a label too long even with the least
-- gaps: its words are drawn smaller then, on that button alone (none of the
-- game's labels are)
local BUTTON_EDGE_MIN = 6

--[=[
	A button of the row laid out for `value`, its words: the icon BUTTON_EDGE
	in from the left end, the key cap as far in from the right, the words
	midway between -- what room a label leaves goes to the gaps. With no key
	cap (no keyboard), the icon and the words stand together in the middle.

	The slots' widths are read off their sizes (shares of the face's width,
	BUTTON_W), not UiBuild.designOf: its table is weak-keyed, and Roblox lets
	an Instance's entry go once Lua holds it no more, so a later look found
	100 x 100 and squeezed the words to nothing.
]=]
local function layoutButton(button: GuiObject, value: string)
	local word = button:FindFirstChild("Word", true)
	local content = word and word.Parent
	local layout = content and content:FindFirstChildOfClass("UIListLayout")
	if not (word and word:IsA("TextLabel") and content and layout) then
		return
	end
	-- How wide it is drawn, and its words' size: the row's, or what a touch
	-- screen narrows it to (fitButton)
	local buttonW = button:GetAttribute("HudWidth") or BUTTON_W
	local slots, count = 0, 0
	for _, name in { "IconSlot", "KeySlot" } do
		local slot = content:FindFirstChild(name)
		-- (a key cap put away on a touch screen takes no room: fitNarrow)
		if slot and slot:IsA("GuiObject") and slot.Visible then
			slots += slot.Size.X.Scale * buttonW
			count += 1
		end
	end
	local size = button:GetAttribute("HudText") or BUTTON_TEXT
	local width = measureText(value, size)
	-- (and their outline, either side)
	local most = buttonW - 2 * BUTTON_EDGE_MIN - slots - count * BUTTON_GAP - 3
	if width > most then
		size = math.max(11, math.floor(size * most / width))
		width = measureText(value, size)
	end
	if word:GetAttribute("PxTextSize") ~= size then
		word:SetAttribute("PxTextSize", size)
		UiPixelScale.refresh(word)
	end
	local gap = if count == 2
		then math.max(BUTTON_GAP, (buttonW - 2 * BUTTON_EDGE - slots - width) / 2)
		else BUTTON_GAP * 2
	layout.Padding = UDim.new(gap / buttonW, 0)
end

-- On a touch screen the column is drawn this much smaller, as the mock has its
-- buttons (11-14: START NIGHT 176 design pixels across), the day's button's
-- words a size up so they read as big as a computer's; and the buttons in the
-- row under it -- SKIP WAVE, the X key's actions, BACK TO BASE -- bigger than
-- the day's, wider, taller and their words bigger (the user, 11-23: "back to
-- base button and all in the same row buttons on mobile should be bigger than
-- start night/day button"; till then two thirds of its width, as the mock
-- had them). AUTO-SKIP, on a line of its own under them, keeps its old width.
local TOUCH_COLUMN_SCALE = 0.88
local TOUCH_MAIN_TEXT = 16
local TOUCH_BUTTON_W, TOUCH_BUTTON_H, TOUCH_BUTTON_TEXT = 220, 62, 17
local TOUCH_SWITCH_W = 140

--[=[
	A button of the column drawn `width` design pixels across, its words at
	`size` (a touch screen's narrower ones, and back). The icon and the key cap
	keep their own size -- their slots' shares of the button made over for the
	new width -- and the words are spread out again (layoutButton).
]=]
local function fitButton(button: GuiObject, width: number, size: number)
	local was = button:GetAttribute("HudWidth") or BUTTON_W
	if was == width and (button:GetAttribute("HudText") or BUTTON_TEXT) == size then
		return
	end
	button:SetAttribute("HudWidth", width)
	button:SetAttribute("HudText", size)
	-- (a share of the column, BUTTON_W across)
	button.Size = UDim2.new(width / BUTTON_W, 0, button.Size.Y.Scale, 0)
	local word = button:FindFirstChild("Word", true)
	local content = word and word.Parent
	if content then
		for _, name in { "IconSlot", "KeySlot" } do
			local slot = content:FindFirstChild(name)
			if slot and slot:IsA("GuiObject") then
				slot.Size = UDim2.new(slot.Size.X.Scale * was / width, 0, slot.Size.Y.Scale, 0)
			end
		end
	end
	layoutButton(button, if word and word:IsA("TextLabel") then word.Text else "")
end

-- Where the world bar hangs: its cluster's top, as a share of the screen's
-- height, and its tile's top, width and height inside it (design pixels). The
-- informator's cards stand level with the tile, as tall as it.
local WORLD_TOP = 0.008
local WORLD_TILE_Y, WORLD_TILE_W, WORLD_TILE_H = 8, 460, 76

-- On a touch screen the world is words alone at the top right, right-aligned
-- (the user's mock, 11-14), in design pixels: the title (WAVE 1, in the
-- tile's Merriweather, bigger), its middle level with the top bar's buttons;
-- what is left under it; and a slim bar under that
local TOUCH_WORLD_W = 260
local TOUCH_TITLE_H, TOUCH_TITLE_SIZE = 40, 32
local TOUCH_STATUS_H, TOUCH_STATUS_SIZE = 20, 15
local TOUCH_WORLD_BAR_W, TOUCH_WORLD_BAR_H = 200, 12
local TOUCH_WORLD_BAR_Y = TOUCH_TITLE_H + TOUCH_STATUS_H + 4
local TOUCH_WORLD_H = TOUCH_WORLD_BAR_Y + TOUCH_WORLD_BAR_H

-- The buttons' column at the top right (the user's mock, 11-12): this many
-- pixels in from the right edge (as the player card is: AMMO_MARGIN), the
-- design pixels between two in it, room for this many of the X key's actions,
-- and the AUTO-SKIP switch's height -- last of all, always (the user, 11-12)
local COLUMN_MARGIN = 20
local COLUMN_GAP = 8
local COLUMN_ACTIONS = 3
local SWITCH_H = 30
-- The switch's key, on a cap of this size lined up under the buttons' own
-- (DayNightController binds it), and its state chip
local AUTO_SKIP_KEY = "L"
local SWITCH_KEY_SIZE = 22
local SWITCH_CHIP_W, SWITCH_CHIP_H = 46, 20
-- The switch's state chip: off, and on
local SWITCH_OFF = Color3.fromRGB(58, 44, 34)
local SWITCH_ON = Color3.fromRGB(63, 168, 46)
-- The countdown under the switch while it is on (setCountdown): its height,
-- the gap over it, and the size of its words
local COUNTDOWN_H, COUNTDOWN_GAP, COUNTDOWN_TEXT = 18, 3, 14

local function buildWorld(gui: ScreenGui)
	-- The tile alone: the title (WAVE 3), what is left (9 zombies left), the bar
	-- under them. No sun or moon on it, as the mock has it: the day's button
	-- carries them.
	local design = Vector2.new(WORLD_TILE_W, WORLD_TILE_Y + WORLD_TILE_H)
	local cluster = UiBuild.cluster(gui, "World", design, Vector2.new(0.5, 0), UDim2.fromScale(0.5, WORLD_TOP))
	cluster.Visible = false

	local tile = UiBuild.slice(cluster, { x = 0, y = WORLD_TILE_Y, w = WORLD_TILE_W, h = WORLD_TILE_H }, "frame_rivet")
	tile.Name = "Tile"
	tile.ZIndex = 2

	local title = UiBuild.text(tile, { x = 24, y = 8, w = 200, h = 34 }, {
		text = "DAY",
		size = 27,
		font = F.Title,
		color = C.Title,
		align = "left",
		name = "Title",
		z = 4,
	})
	local status = UiBuild.text(tile, { x = 210, y = 9, w = 226, h = 32 }, {
		text = "",
		size = 18,
		color = C.Body,
		align = "right",
		outline = 1.5,
		name = "Status",
		z = 4,
	})
	local bar = UiBuild.bar(tile, { x = 24, y = 44, w = 412, h = 20 }, { colors = BAR.Day, name = "Progress" })
	bar.ZIndex = 3
	local setBar = UiKit.bindBar(bar)

	-- On a touch screen the same in words alone, at the top right (placeTouch)
	local touchBlock = UiBuild.cluster(
		gui,
		"WorldTouch",
		Vector2.new(TOUCH_WORLD_W, TOUCH_WORLD_H),
		Vector2.new(1, 0),
		UDim2.fromScale(1 - TOUCH_EDGE, WORLD_TOP)
	)
	touchBlock.Visible = false
	local touchTitle = UiBuild.text(touchBlock, { x = 0, y = 0, w = TOUCH_WORLD_W, h = TOUCH_TITLE_H }, {
		text = "DAY",
		size = TOUCH_TITLE_SIZE,
		font = F.Title,
		color = C.Title,
		align = "right",
		outline = 2.5,
		name = "Title",
		z = 4,
	})
	local touchStatus = UiBuild.text(touchBlock, { x = 0, y = TOUCH_TITLE_H, w = TOUCH_WORLD_W, h = TOUCH_STATUS_H }, {
		text = "",
		size = TOUCH_STATUS_SIZE,
		color = C.Body,
		align = "right",
		outline = 1.5,
		name = "Status",
		z = 4,
	})
	local touchBar = UiBuild.bar(touchBlock, {
		x = TOUCH_WORLD_W - TOUCH_WORLD_BAR_W,
		y = TOUCH_WORLD_BAR_Y,
		w = TOUCH_WORLD_BAR_W,
		h = TOUCH_WORLD_BAR_H,
	}, { colors = BAR.Day, name = "Progress" })
	touchBar.ZIndex = 3
	local setTouchBar = UiKit.bindBar(touchBar)

	--[=[
		Every button, in a column at the top right, top to bottom: the day's
		(Start Night or Day, Skip Wave), the X key's actions (Drop, Sell, To
		Base: addAction), and the AUTO-SKIP switch, last whatever else shows.
		The first level with the tile's top; shown with the bar, once the game
		is under way.
	]=]
	local columnH = WORLD_TILE_Y
		+ (2 + COLUMN_ACTIONS) * BUTTON_H
		+ SWITCH_H
		+ (2 + COLUMN_ACTIONS) * COLUMN_GAP
	local column = UiBuild.cluster(
		gui,
		"Buttons",
		Vector2.new(BUTTON_W, columnH),
		Vector2.new(1, 0),
		UDim2.new(1, -COLUMN_MARGIN, WORLD_TOP, 0)
	)
	column.Visible = false
	local list = UiBuild.box(column, { x = 0, y = WORLD_TILE_Y, w = BUTTON_W, h = columnH - WORLD_TILE_Y }, "List")
	UiBuild.list(list, Enum.FillDirection.Vertical, COLUMN_GAP, { v = Enum.VerticalAlignment.Top })

	local function makeButton(name: string, order: number, width: number, style: string, text: string, key: string?, art: string?, glyph: string?)
		local button, press = UiBuild.button(list, { x = 0, y = 0, w = width, h = BUTTON_H }, {
			name = name,
			style = style,
			text = text,
			size = BUTTON_TEXT,
			gap = BUTTON_GAP,
			key = if UserInputService.KeyboardEnabled then key else nil,
			art = art,
			glyph = glyph,
			iconScale = if art then BUTTON_ART_SLOT else BUTTON_GLYPH_SLOT,
			-- The day's one big decision glints now and then, as the lobby's PLAY does
			shine = order == 1,
		})
		button.LayoutOrder = order
		button.Visible = false
		layoutButton(button, text)
		local handle = { Button = button, Press = press, _style = style, _width = width }
		function handle.setText(value: string)
			UiBuild.setButtonText(button, value)
			layoutButton(button, value)
		end
		function handle.setStyle(value: string)
			UiButton.setStyle(button, value)
		end
		function handle.setIcon(value: string)
			UiBuild.setButtonIcon(button, value)
		end
		function handle.setVisible(value: boolean)
			button.Visible = value
		end
		return handle
	end

	--[=[
		AUTO-SKIP, the column's last: a dark pill, its state on a chip -- OFF,
		or ON in green -- and its key (AUTO_SKIP_KEY) on a cap at the right end,
		under the buttons' caps. A click or the key says so (press, onToggle);
		what it shows is set by the controller that skips (DayNightController).
	]=]
	local switch = UiBuild.slice(list, { x = 0, y = 0, w = BUTTON_W, h = SWITCH_H }, "bar_track")
	switch.Name = "AutoSkip"
	switch.LayoutOrder = 100
	switch.ZIndex = 2
	-- Round at the ends over its whole height, as the bars are (UiBuild.bar)
	switch:SetAttribute("PxSliceScale", SWITCH_H / UiAssets.bar_track.Size.Y)
	local label = UiBuild.text(switch, { x = 14, y = 0, w = 130, h = SWITCH_H }, {
		text = "AUTO-SKIP",
		size = 13,
		color = C.Body,
		align = "left",
		outline = 1.2,
		name = "Label",
		z = 3,
	})
	-- The key's cap where the buttons have theirs (BUTTON_EDGE in from the end,
	-- their cap's middle), the chip just inside it; no keyboard, no cap
	local chipW, chipH = SWITCH_CHIP_W, SWITCH_CHIP_H
	local chipRight = BUTTON_W - 5
	local cap = nil
	if UserInputService.KeyboardEnabled then
		local buttonKey = BUTTON_H * 0.82 * 0.78 * 0.78
		local capX = BUTTON_W - BUTTON_EDGE - buttonKey / 2
		cap = UiBuild.keycap(switch, {
			x = capX,
			y = SWITCH_H / 2,
			w = SWITCH_KEY_SIZE,
			h = SWITCH_KEY_SIZE,
			ax = 0.5,
			ay = 0.5,
		}, AUTO_SKIP_KEY)
		cap.ZIndex = 4
		chipRight = capX - SWITCH_KEY_SIZE / 2 - 6
	end
	local chip = UiBuild.box(switch, { x = chipRight, y = SWITCH_H / 2, w = chipW, h = chipH, ax = 1, ay = 0.5 }, "State")
	chip.BackgroundTransparency = 0
	chip.BackgroundColor3 = SWITCH_OFF
	chip.ZIndex = 3
	UiBuild.corner(chip)
	local word = UiBuild.text(chip, { x = 0, y = 0, w = chipW, h = chipH }, {
		text = "OFF",
		size = 13,
		color = C.Muted,
		outline = 1.2,
		name = "Word",
		z = 4,
	})
	local hit = Instance.new("TextButton")
	hit.Name = "Hit"
	hit.Text = ""
	hit.AutoButtonColor = false
	hit.BackgroundTransparency = 1
	hit.Size = UDim2.fromScale(1, 1)
	hit.ZIndex = 6
	hit.Parent = switch

	-- Just under the switch, as wide as it is wherever it stands: while it is
	-- on, how long until the wave it will bring (the user, 11-16: "under
	-- autoskip button (if you have it on) i want some little label telling
	-- next wave in 5,4,3,2..."), in white (the user, 11-16)
	local countdown = UiBuild.text(switch, { x = 0, y = SWITCH_H + COUNTDOWN_GAP, w = BUTTON_W, h = COUNTDOWN_H }, {
		text = "",
		size = COUNTDOWN_TEXT,
		color = C.White,
		outline = 1.5,
		name = "Countdown",
		z = 3,
	})
	countdown.Visible = false

	-- The switch drawn `width` design pixels across (a touch screen's narrower
	-- column, and back): the label at the left end, the cap and the chip kept
	-- to the right end, each its own size
	local function layoutSwitch(width: number)
		switch.Size = UDim2.new(width / BUTTON_W, 0, switch.Size.Y.Scale, 0)
		local right = width - 5
		-- No key cap on a touch screen, as on the row's buttons (fitNarrow)
		if cap then
			cap.Visible = not touchLayout
		end
		if cap and not touchLayout then
			local buttonKey = BUTTON_H * 0.82 * 0.78 * 0.78
			local capX = width - BUTTON_EDGE - buttonKey / 2
			cap.Position = UDim2.fromScale(capX / width, 0.5)
			cap.Size = UDim2.fromScale(SWITCH_KEY_SIZE / width, SWITCH_KEY_SIZE / SWITCH_H)
			right = capX - SWITCH_KEY_SIZE / 2 - 6
		end
		chip.Position = UDim2.fromScale(right / width, 0.5)
		chip.Size = UDim2.fromScale(chipW / width, chipH / SWITCH_H)
		label.Position = UDim2.fromScale(14 / width, 0)
		label.Size = UDim2.fromScale(math.min(130, width - 16) / width, 1)
	end

	local toggled: (() -> ())? = nil
	local autoSkip = { Button = hit }
	function autoSkip.setOn(on: boolean)
		chip.BackgroundColor3 = if on then SWITCH_ON else SWITCH_OFF
		UiDraw.setText(word, if on then "ON" else "OFF")
		UiDraw.setColor(word, if on then C.White else C.Muted)
	end
	function autoSkip.onToggle(callback: () -> ())
		toggled = callback
	end
	-- The line under the switch: `value`, or nothing for nil
	function autoSkip.setCountdown(value: string?)
		countdown.Visible = value ~= nil
		if value then
			UiDraw.setText(countdown, value)
		end
	end
	-- Flipped, by a click or the key
	function autoSkip.press()
		UiSound.play("switch")
		if toggled then
			toggled()
		end
	end
	hit.Activated:Connect(autoSkip.press)

	local world = {
		Frame = cluster,
		Tile = tile,
		Column = column,
		ColumnList = list,
		Main = makeButton("DayNightButton", 1, BUTTON_W, "Red", "START NIGHT", "N", "moon"),
		Skip = makeButton("SkipWave", 2, BUTTON_W, "Teal", "SKIP WAVE", "K", nil, "g_play"),
		AutoSkip = autoSkip,
		-- A touch screen's words, in the tile's place
		TouchFrame = touchBlock,
	}

	-- Each goes to the tile and to the touch screen's words alike
	function world.setTitle(value: string)
		UiDraw.setText(title, value)
		UiDraw.setText(touchTitle, value)
	end
	function world.setStatus(value: string, color: Color3?)
		UiDraw.setText(status, value)
		UiDraw.setColor(status, color or C.Body)
		UiDraw.setText(touchStatus, value)
		UiDraw.setColor(touchStatus, color or C.Body)
	end
	function world.setProgress(ratio: number, instant: boolean?, seconds: number?)
		setBar(ratio, instant, seconds)
		setTouchBar(ratio, instant, seconds)
	end
	function world.setProgressColors(colors)
		UiBuild.setBarColors(bar, colors)
		UiBuild.setBarColors(touchBar, colors)
	end
	-- Shown once the game is under way: the tile, or a touch screen's words in
	-- its place; and the column, wherever it stands
	local shown = false
	local function showWorld()
		cluster.Visible = shown and not touchLayout
		touchBlock.Visible = shown and touchLayout
		column.Visible = shown
	end
	function world.show(value: boolean)
		shown = value
		showWorld()
	end

	-- Every button under the day's: narrower on a touch screen (fitButton)
	local narrow: { GuiObject } = { world.Skip.Button }
	-- On a touch screen AUTO-SKIP stands under the row these make, or in its
	-- place while none of them shows (placeSwitch, below)
	local placeSwitch = function() end
	world.Skip.Button:GetPropertyChangedSignal("Visible"):Connect(function()
		placeSwitch()
	end)
	local function fitNarrow(button: GuiObject)
		-- No key cap on a touch screen, even a tablet with a keyboard on it:
		-- the row's narrower buttons have no room for one beside the words
		-- (the key still works)
		local keySlot = button:FindFirstChild("KeySlot", true)
		if keySlot and keySlot:IsA("GuiObject") then
			keySlot.Visible = not touchLayout
		end
		if touchLayout then
			fitButton(button, TOUCH_BUTTON_W, TOUCH_BUTTON_TEXT)
		else
			fitButton(button, BUTTON_W, BUTTON_TEXT)
		end
		-- And taller on a touch screen (a share of the list, as its width is)
		local height = if touchLayout then TOUCH_BUTTON_H else BUTTON_H
		button.Size = UDim2.new(button.Size.X.Scale, 0, height / (columnH - WORLD_TILE_Y), 0)
	end

	--[=[
		An action button of the X key's (Drop, Sell, To Base), in the column
		under the switch, and their size (BUTTON_W x BUTTON_H, words at
		BUTTON_TEXT). Shown and hidden by its controller, and with the bar.
		props: as UiBuild.button (style, text, glyph, art, key, onClick), and
		order (among the actions, 1)
	]=]
	local actions = {}
	function world.addAction(name: string, props)
		local width = BUTTON_W
		props.name = name
		props.size = BUTTON_TEXT
		props.gap = BUTTON_GAP
		props.iconScale = props.iconScale or (if props.art then BUTTON_ART_SLOT else BUTTON_GLYPH_SLOT)
		if not UserInputService.KeyboardEnabled then
			props.key = nil
		end
		local button, press = UiBuild.button(list, { x = 0, y = 0, w = width, h = BUTTON_H }, props)
		button.Visible = false
		button.LayoutOrder = 10 + (props.order or 1)
		layoutButton(button, props.text or "")
		table.insert(narrow, button)
		fitNarrow(button)
		button:GetPropertyChangedSignal("Visible"):Connect(function()
			placeSwitch()
		end)
		local handle = { Button = button, Press = press }
		function handle.setVisible(value: boolean)
			button.Visible = value
		end
		function handle.setText(value: string)
			UiBuild.setButtonText(button, value)
			layoutButton(button, value)
		end
		function handle.setStyle(value: string)
			UiButton.setStyle(button, value)
		end
		actions[name] = handle
		return handle
	end
	function world.action(name: string)
		return actions[name]
	end

	--[=[
		Where the column stands: at the top right, level with the tile -- or on
		a touch screen in the middle of the top, its first button's middle level
		with the top bar's buttons (the user's mock, 11-14). And a touch
		screen's words, at its right edge, the title's middle on that line too.
	]=]
	local function placeColumn()
		if not touchLayout then
			column.AnchorPoint = Vector2.new(1, 0)
			column.Position = UDim2.new(1, -COLUMN_MARGIN, WORLD_TOP, 0)
			return
		end
		local unit = column.AbsoluteSize.X / BUTTON_W
		local middle = topBar()
		column.AnchorPoint = Vector2.new(0.5, 0)
		column.Position = UDim2.new(0.5, 0, 0, math.floor(middle - (WORLD_TILE_Y + BUTTON_H / 2) * unit + 0.5))
	end
	local function placeTouch()
		local unit = touchBlock.AbsoluteSize.X / TOUCH_WORLD_W
		local middle = topBar()
		touchBlock.Position = UDim2.new(1 - TOUCH_EDGE, 0, 0, math.floor(middle - TOUCH_TITLE_H / 2 * unit + 0.5))
	end
	--[=[
		How the column is laid out: on a computer one column, top to bottom; on
		a touch screen the day's button alone at the top -- START NIGHT, START
		DAY, CANCEL DAY -- and every other button in one row under it, in the
		same order (the user, 11-14: "start night and stop night should be
		there, all the other buttons should arrange in horizontal, not in
		vertical"), each in the middle of the row's height (the switch is
		lower than the buttons). The row's own frame is the column's list,
		moved down a button and turned on its side: its buttons keep their
		sizes, which are shares of it.
	]=]
	local listLayout = list:FindFirstChildOfClass("UIListLayout")
	local listH = columnH - WORLD_TILE_Y
	local function arrangeColumn()
		local main = world.Main.Button
		local lineAlignment
		if touchLayout then
			main.Parent = column
			main.AnchorPoint = Vector2.new(0.5, 0)
			main.Position = UDim2.fromScale(0.5, WORLD_TILE_Y / columnH)
			main.Size = UDim2.fromScale(1, BUTTON_H / columnH)
			-- AUTO-SKIP out of the row too, onto one of its own (placeSwitch)
			switch.Parent = column
			switch.AnchorPoint = Vector2.new(0.5, 0)
			switch.Size = UDim2.new(switch.Size.X.Scale, 0, SWITCH_H / columnH, 0)
			list.Position = UDim2.fromScale(0, (WORLD_TILE_Y + BUTTON_H + COLUMN_GAP) / columnH)
			if listLayout then
				listLayout.FillDirection = Enum.FillDirection.Horizontal
				listLayout.Padding = UDim.new(COLUMN_GAP / BUTTON_W, 0)
			end
			lineAlignment = Enum.ItemLineAlignment.Center
		else
			main.Parent = list
			main.AnchorPoint = Vector2.zero
			main.Size = UDim2.fromScale(1, BUTTON_H / listH)
			switch.Parent = list
			switch.AnchorPoint = Vector2.zero
			switch.Size = UDim2.new(switch.Size.X.Scale, 0, SWITCH_H / listH, 0)
			list.Position = UDim2.fromScale(0, WORLD_TILE_Y / columnH)
			if listLayout then
				listLayout.FillDirection = Enum.FillDirection.Vertical
				listLayout.Padding = UDim.new(COLUMN_GAP / listH, 0)
			end
			lineAlignment = Enum.ItemLineAlignment.Automatic
		end
		-- (a newer layout property: left as it is where Roblox lacks it)
		if listLayout then
			pcall(function()
				listLayout.ItemLineAlignment = lineAlignment
			end)
		end
		placeSwitch()
	end

	--[=[
		On a touch screen AUTO-SKIP stands on a line of its own, the third --
		under the day's button and the row of the rest -- or the second while
		none of the rest shows (the user, 11-14: "auto skip button should be
		the third layer (or second if no second layer button is present)"),
		in the middle.
	]=]
	placeSwitch = function()
		if not touchLayout then
			return
		end
		local any = false
		for _, button in narrow do
			if button.Visible then
				any = true
				break
			end
		end
		local second = WORLD_TILE_Y + BUTTON_H + COLUMN_GAP
		local top = if any then second + TOUCH_BUTTON_H + COLUMN_GAP else second
		switch.Position = UDim2.fromScale(0.5, top / columnH)
	end

	column:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeColumn)
	touchBlock:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeTouch)
	onLayout(function()
		local scale = if touchLayout then TOUCH_COLUMN_SCALE else 1
		if (column:GetAttribute("Scale") or 1) ~= scale then
			UiBuild.setClusterScale(column, scale)
		end
		arrangeColumn()
		showWorld()
		placeColumn()
		placeTouch()
		fitButton(world.Main.Button, BUTTON_W, if touchLayout then TOUCH_MAIN_TEXT else BUTTON_TEXT)
		for _, button in narrow do
			fitNarrow(button)
		end
		layoutSwitch(if touchLayout then TOUCH_SWITCH_W else BUTTON_W)
	end)

	UIController:Register("DayNight", cluster)
	return world
end

--------------------------------------------------------------------------------
-- Waiting for players, in the world bar's place before the game starts
--------------------------------------------------------------------------------

local function buildWaiting(gui: ScreenGui)
	local design = Vector2.new(560, 96)
	local cluster = UiBuild.cluster(gui, "Waiting", design, Vector2.new(0.5, 0), UDim2.fromScale(0.5, 0.008))
	cluster.Visible = false

	local tile = UiBuild.slice(cluster, { x = 50, y = 8, w = 460, h = 76 }, "frame_rivet")
	tile.ZIndex = 2
	local hourglass = UiBuild.glyph(cluster, { x = 92, y = 46, w = 52, h = 52, ax = 0.5, ay = 0.5 }, "g_hourglass", C.Gold)
	hourglass.ZIndex = 5
	local title = UiBuild.text(tile, { x = 76, y = 8, w = 360, h = 34 }, {
		text = "WAITING FOR PLAYERS",
		size = 24,
		font = F.Title,
		color = C.Title,
		align = "left",
		name = "Title",
		z = 4,
	})
	local sub = UiBuild.text(tile, { x = 76, y = 40, w = 360, h = 26 }, {
		text = "",
		size = 18,
		color = C.Body,
		align = "left",
		outline = 1.5,
		name = "Sub",
		z = 4,
	})

	-- The hourglass turns over now and then while it waits
	local turning = false
	local function turn()
		if turning then
			return
		end
		turning = true
		task.spawn(function()
			while cluster.Parent and cluster.Visible do
				local spin = TweenService:Create(hourglass, TweenInfo.new(0.6, Enum.EasingStyle.Back, Enum.EasingDirection.InOut), {
					Rotation = hourglass.Rotation + 180,
				})
				spin:Play()
				task.wait(2.4)
			end
			turning = false
		end)
	end

	local waiting = { Frame = cluster }
	function waiting.show(value: boolean)
		cluster.Visible = value
		if value then
			turn()
		end
	end
	function waiting.setText(main: string, detail: string?)
		UiDraw.setText(title, main)
		UiDraw.setText(sub, detail or "")
	end
	UIController:Register("Hud", cluster)
	return waiting
end

--------------------------------------------------------------------------------
-- The bottom line: the corner cards and the hotbar side by side
--------------------------------------------------------------------------------

-- The line the bottom of the screen's three things stand on -- the oil tank
-- card (left), Satchel's hotbar (middle), the player card (right): the bottom
-- edge of the hotbar's slots, in pixels over the screen's bottom edge. Satchel
-- stands its hotbar on the edge, the slots BASELINE_FALLBACK pixels in from it;
-- measured where they really are once the hotbar is up (watchBaseline), so the
-- cards keep to it whatever Satchel does.
local BASELINE_FALLBACK = 5
local baseline = BASELINE_FALLBACK
local baselineWatchers: { () -> () } = {}

-- `callback` again whenever the bottom line moves
local function onBaseline(callback: () -> ())
	table.insert(baselineWatchers, callback)
end

-- The player card's design size (buildPlayer)
local PLAYER_W, PLAYER_H = 320, 112

-- How tall a hotbar tile stands, rim and all, in design pixels: midway
-- between Satchel's own 64 pixels (the same on every screen, so small on a
-- big one) and the player card's height -- as tall as the card was too big
-- (the user, 11-11: "somewhere in the middle of what it was and what it is
-- now"). About 100 pixels at 1080p.
local HOTBAR_TILE = 84

-- Satchel's hotbar, in its own pixels: a slot, and the padding round it (its
-- ICON_SIZE_PIXELS, ICON_BUFFER_PIXELS); and the dark rim round each tile,
-- outside it (HotbarSkinController's RIM_THICKNESS)
local SATCHEL_SLOT, SATCHEL_PAD, SLOT_RIM = 60, 5, 2
-- The UIScale that sizes it, on Satchel's screen-filling frame
local HOTBAR_SCALE = "HudScale"

--[=[
	Satchel's hotbar at the HUD's scale (the user, 11-11: "fixed size, like the
	rest of the ui"), every tile, rim and all, HOTBAR_TILE tall: the same share
	of every screen, as the cards are.

	Satchel draws in pixels and is not ours to change, so its screen-filling
	frame -- "Backpack": the bar, the inventory, the gamepad hints -- gets a
	UIScale, and is made that much smaller, to fill the screen once scaled.
	Not the screen's own UIScale: the spawn shot turns that down to hide the
	screen, and puts back what it found (SpawnIntroController).
]=]
local function scaleHotbar(gui: ScreenGui, frame: GuiObject): UIScale
	local scale = frame:FindFirstChild(HOTBAR_SCALE)
	if not (scale and scale:IsA("UIScale")) then
		scale = Instance.new("UIScale")
		scale.Name = HOTBAR_SCALE
		scale.Parent = frame
	end
	local function fit()
		local extent = gui.AbsoluteSize
		if extent.X <= 0 or extent.Y <= 0 then
			return
		end
		-- A design pixel on this screen, as UiBuild.cluster sizes the cards
		local hud = UiBuild.boost() * math.min(extent.X / UiBuild.CANVAS.X, extent.Y / UiBuild.CANVAS.Y)
		local value = HOTBAR_TILE * hud / (SATCHEL_SLOT + 2 * SLOT_RIM)
		if math.abs(scale.Scale - value) > 1e-4 then
			scale.Scale = value
			frame.Size = UDim2.fromScale(1 / value, 1 / value)
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	return scale
end

local function watchBaseline(gui: ScreenGui)
	task.spawn(function()
		local playerGui = LocalPlayer:WaitForChild("PlayerGui")
		local backpack = playerGui:WaitForChild("BackpackGui", 30)
		local frame = backpack and backpack:WaitForChild("Backpack", 10)
		if not (frame and frame:IsA("GuiObject")) then
			return
		end
		local scale = scaleHotbar(gui, frame)
		local hotbar = frame:WaitForChild("Hotbar", 10)
		if not hotbar then
			return
		end
		local function measure()
			-- The lowest slot showing, to the foot of its rim; none, where one
			-- would stand: the frame's own foot, less its padding
			local rim = SLOT_RIM * scale.Scale
			local lowest = nil
			for _, slot in hotbar:GetChildren() do
				if slot:IsA("GuiObject") and slot.Visible and slot.AbsoluteSize.Y > 0 then
					local bottom = slot.AbsolutePosition.Y + slot.AbsoluteSize.Y + rim
					if not lowest or bottom > lowest then
						lowest = bottom
					end
				end
			end
			if not lowest then
				if hotbar.AbsoluteSize.Y <= 0 then
					return
				end
				lowest = hotbar.AbsolutePosition.Y + hotbar.AbsoluteSize.Y - SATCHEL_PAD * scale.Scale + rim
			end
			-- (both screens ignore the top bar's inset: one space)
			local screenBottom = gui.AbsolutePosition.Y + gui.AbsoluteSize.Y
			local value = math.max(0, math.floor(screenBottom - lowest + 0.5))
			if value ~= baseline then
				baseline = value
				for _, callback in baselineWatchers do
					task.spawn(callback)
				end
			end
		end
		hotbar:GetPropertyChangedSignal("AbsolutePosition"):Connect(measure)
		hotbar:GetPropertyChangedSignal("AbsoluteSize"):Connect(measure)
		hotbar.ChildAdded:Connect(function()
			task.defer(measure)
		end)
		gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(measure)
		measure()
	end)
end

--------------------------------------------------------------------------------
-- Wallet: money and bones, side by side (the oil is the oil tank card's)
--------------------------------------------------------------------------------

-- Design pixels between two things stacked in a bottom corner: the wallet's
-- two tiles, the wallet and the oil tank card under it, the gun's ammo box
-- and the player card under it -- one gap, so both corners read alike
local STACK_GAP = 6
-- The wallet: two tiles side by side, together as wide as the oil tank card
-- they stand on (TANK_W), so their outer edges run on down the card's
local WALLET_W, WALLET_H = 300, 54
local TILE_W = (WALLET_W - STACK_GAP) / 2
-- Each tile's amount, right of its icon: its size, and the room it has
local AMOUNT_SIZE, AMOUNT_X, AMOUNT_W, AMOUNT_H = 22, 48, 92, 30
-- Its top: centred in the tile alone, raised when the totem bonus takes the
-- line under it
local AMOUNT_Y, AMOUNT_Y_RAISED = 12, 6
local BONUS_Y, BONUS_H, BONUS_SIZE = 32, 14, 12

-- On a touch screen the wallet is words alone (the user's mock, 11-14): a
-- line each -- money, the oil in the tank, bones -- its icon, then the amount
-- (and a totem's bonus after it), down the left under the top bar's buttons.
-- Design pixels: a line's height, the icons' middle, where the amount starts
-- and its size, the bonus's, and the gap under the top bar.
local TOUCH_ROW_H = 44
local TOUCH_ICON_X = 22
local TOUCH_AMOUNT_X, TOUCH_AMOUNT_W, TOUCH_AMOUNT_SIZE = 50, 170, 24
local TOUCH_BONUS_W, TOUCH_BONUS_SIZE = 70, 14
local TOUCH_WALLET_W = TOUCH_AMOUNT_X + TOUCH_AMOUNT_W
local TOUCH_WALLET_GAP = 8
-- The amounts' cream, the tiles' own
local AMOUNT_COLOR = Color3.fromRGB(252, 236, 200)
-- What came in or went out, rising off the number (UiFadeUp): its words a
-- touch smaller than the number's, on a tile and on a touch screen's line
local FADE_SIZE, TOUCH_FADE_SIZE = 20, 22
-- The oil's drop (oilDrop): its round foot's radius and its pale edge, design
-- pixels, and its black
local DROP_R, DROP_EDGE = 10.5, 1.5
local DROP_COLOR = Color3.fromRGB(16, 12, 10)
local DROP_EDGE_TRANSPARENCY = 0.45

--[=[
	The oil's icon on a touch screen: a drop of it, black, as the mock has it.
	A round foot and a point -- a circle, and a square turned onto its corner
	whose sides run off the circle's (so the point is a right angle) -- with a
	glint low on the left, and a pale edge round the whole (a copy of it a
	touch bigger behind, drawn as one) so it shows on a night sky as well.
	Centred on `x, y`, `parent`'s design pixels.
]=]
local function oilDrop(parent: GuiObject, x: number, y: number): Frame
	local r, edge = DROP_R, DROP_EDGE
	local root2 = math.sqrt(2)
	local w, h = 2 * (r + edge), r * (1 + root2) + edge * (1 + root2)
	local holder = UiBuild.box(parent, { x = x, y = y, w = w, h = h, ax = 0.5, ay = 0.5 }, "Icon")
	holder.ZIndex = 4
	-- The circle's middle, and the square's (its bottom corner on the circle's
	-- middle, its top one the point)
	local footX, footY = w / 2, h - edge - r
	local pointY = footY - r / root2

	-- (over what holds it: the drop over its edge)
	local function piece(into: GuiObject, name: string, cy: number, size: number, color: Color3, turned: boolean)
		local part = UiBuild.box(into, { x = footX, y = cy, w = size, h = size, ax = 0.5, ay = 0.5 }, name)
		part.BackgroundTransparency = 0
		part.BackgroundColor3 = color
		part.ZIndex = into.ZIndex + 1
		if turned then
			part.Rotation = 45
		else
			UiBuild.corner(part)
		end
		return part
	end

	local rim = Instance.new("CanvasGroup")
	rim.Name = "Edge"
	rim.BackgroundTransparency = 1
	rim.GroupTransparency = DROP_EDGE_TRANSPARENCY
	rim.ZIndex = holder.ZIndex
	UiBuild.place(rim, holder, { x = 0, y = 0, w = w, h = h })
	piece(rim, "Foot", footY, 2 * (r + edge), C.Title, false)
	piece(rim, "Point", pointY, r + 2 * edge, C.Title, true)

	piece(holder, "Foot", footY, 2 * r, DROP_COLOR, false)
	piece(holder, "Point", pointY, r, DROP_COLOR, true)
	local glintSize = r * 0.34
	local glint = UiBuild.box(holder, {
		x = footX - r * 0.42,
		y = footY + r * 0.22,
		w = glintSize,
		h = glintSize,
		ax = 0.5,
		ay = 0.5,
	}, "Glint")
	glint.BackgroundTransparency = 0.2
	glint.BackgroundColor3 = C.White
	glint.ZIndex = 6
	UiBuild.corner(glint)
	return holder
end

-- 123456 -> "123.4K", 1234567 -> "1.2M": a tenth at most, rounded down, so
-- the wallet never shows more than there is
local function short(value: number): string
	for _, unit in { { 1e9, "B" }, { 1e6, "M" }, { 1e3, "K" } } do
		if value >= unit[1] then
			local tenths = math.floor(value / unit[1] * 10) / 10
			return (string.format("%.1f", tenths):gsub("%.0$", "")) .. unit[2]
		end
	end
	return UiDraw.commas(value)
end

-- Money as a tile has room for it: to the cent under $1,000, whole dollars
-- under $100,000, then short ($123.4K) -- at most "$999.9K", 89 design
-- pixels across at AMOUNT_SIZE
local function moneyText(value: number): string
	local text = if value < 1e3 then UiDraw.amount(value) elseif value < 1e5 then UiDraw.commas(value) else short(value)
	return UiDraw.Currency .. text
end

-- Bones, whole: short from 100,000
local function bonesText(value: number): string
	return if value < 1e5 then UiDraw.commas(value) else short(value)
end

-- An amount's words, drawn smaller than AMOUNT_SIZE only should they run past
-- the tile's edge (a fortune: $123.4M)
local function fitAmount(label: Frame, text: string)
	UiDraw.setText(label, text)
	local size = AMOUNT_SIZE
	local width = measureText(text, size)
	if width > AMOUNT_W then
		size = math.max(14, math.floor(size * AMOUNT_W / width))
	end
	for _, child in label:GetChildren() do
		if child:IsA("TextLabel") and child:GetAttribute("PxTextSize") ~= size then
			child:SetAttribute("PxTextSize", size)
			UiPixelScale.refresh(child)
		end
	end
end

local function buildWallet(gui: ScreenGui)
	local design = Vector2.new(WALLET_W, WALLET_H)
	-- (where it stands is the oil tank card's to say: on the card, in the
	-- bottom left corner -- buildBase)
	local cluster = UiBuild.cluster(gui, "Wallet", design, Vector2.new(0, 1), UDim2.fromScale(0.01, 0.985))

	-- A tile: its icon at the left, the amount right of it, and under the
	-- amount the totem bonus while one is given
	-- A glyph (art a g_ one) is drawn in `tint`; without one, the art in its own colours
	local function tile(name: string, x: number, art: string, tint: Color3?)
		local frame = UiBuild.slice(cluster, { x = x, y = 0, w = TILE_W, h = WALLET_H }, "frame_rivet")
		frame.Name = name
		frame.ZIndex = 2
		local icon
		if tint then
			icon = UiBuild.glyph(frame, { x = 27, y = 27, w = 28, h = 28, ax = 0.5, ay = 0.5 }, art, tint)
		else
			icon = UiBuild.image(frame, { x = 27, y = 27, w = 36, h = 32, ax = 0.5, ay = 0.5 }, art)
		end
		icon.Name = "Icon"
		icon.ZIndex = 4
		local amount = UiBuild.text(frame, { x = AMOUNT_X, y = AMOUNT_Y, w = AMOUNT_W, h = AMOUNT_H }, {
			text = "0",
			size = AMOUNT_SIZE,
			color = Color3.fromRGB(252, 236, 200),
			align = "left",
			name = "Amount",
			z = 4,
		})
		local bonus = UiBuild.text(frame, { x = AMOUNT_X, y = BONUS_Y, w = AMOUNT_W, h = BONUS_H }, {
			text = "",
			size = BONUS_SIZE,
			color = C.Green,
			align = "left",
			outline = 1.2,
			name = "Bonus",
			z = 4,
		})
		bonus.Visible = false
		return { frame = frame, amount = amount, bonus = bonus }
	end

	-- Money on the left, bones on the right
	local tiles = {
		-- (the lobby's green money bag, and the bone in its own colours: the user's, 11-23)
		Cash = tile("Cash", 0, "g_bag", C.Dollars),
		Bones = tile("Bones", TILE_W + STACK_GAP, "ic_bones"),
	}

	-- On a touch screen, the lines instead, at the top left (placeTouch)
	local touch = UiBuild.cluster(
		gui,
		"WalletTouch",
		Vector2.new(TOUCH_WALLET_W, 3 * TOUCH_ROW_H),
		Vector2.new(0, 0),
		UDim2.fromScale(TOUCH_EDGE, 0)
	)
	touch.Visible = false
	local function line(name: string, index: number)
		local frame = UiBuild.box(touch, { x = 0, y = index * TOUCH_ROW_H, w = TOUCH_WALLET_W, h = TOUCH_ROW_H }, name)
		local amount = UiBuild.text(frame, { x = TOUCH_AMOUNT_X, y = 0, w = TOUCH_AMOUNT_W, h = TOUCH_ROW_H }, {
			text = "0",
			size = TOUCH_AMOUNT_SIZE,
			color = AMOUNT_COLOR,
			align = "left",
			name = "Amount",
			z = 4,
		})
		local bonus = UiBuild.text(frame, { x = TOUCH_AMOUNT_X, y = 0, w = TOUCH_BONUS_W, h = TOUCH_ROW_H }, {
			text = "",
			size = TOUCH_BONUS_SIZE,
			color = C.Green,
			align = "left",
			outline = 1.2,
			name = "Bonus",
			z = 4,
		})
		bonus.Visible = false
		return { frame = frame, amount = amount, bonus = bonus }
	end
	-- Money, the oil in the tank (Base.setOil sends it here), bones
	local lines = {
		Cash = line("Cash", 0),
		Oil = line("Oil", 1),
		Bones = line("Bones", 2),
	}
	-- Each icon in the middle of its line, left of its amount
	local function iconAt(w: number, h: number)
		return { x = TOUCH_ICON_X, y = TOUCH_ROW_H / 2, w = w, h = h, ax = 0.5, ay = 0.5 }
	end
	local cashIcon = UiBuild.glyph(lines.Cash.frame, iconAt(34, 34), "g_bag", C.Dollars)
	cashIcon.Name = "Icon"
	cashIcon.ZIndex = 4
	oilDrop(lines.Oil.frame, TOUCH_ICON_X, TOUCH_ROW_H / 2)
	local bonesIcon = UiBuild.image(lines.Bones.frame, iconAt(36, 36), "ic_bones")
	bonesIcon.Name = "Icon"
	bonesIcon.ZIndex = 4

	local wallet = { Frame = cluster, TouchFrame = touch }
	local last = { Cash = nil, Bones = nil }

	local function set(key: string, value: number, text: string, bonus: number?)
		local t = tiles[key]
		local before = last[key]
		last[key] = value
		fitAmount(t.amount, text)
		local given = type(bonus) == "number" and bonus > 0
		local words = if given then ("+%s%%"):format(tostring(bonus)) else ""
		UiDraw.setText(t.bonus, words)
		t.bonus.Visible = given
		t.amount.Position = UDim2.fromScale(AMOUNT_X / TILE_W, (if given then AMOUNT_Y_RAISED else AMOUNT_Y) / WALLET_H)
		-- A touch screen's line: the bonus right after the amount
		local l = lines[key]
		UiDraw.setText(l.amount, text)
		UiDraw.setText(l.bonus, words)
		l.bonus.Visible = given
		if given then
			local after = TOUCH_AMOUNT_X + measureText(text, TOUCH_AMOUNT_SIZE) + 8
			l.bonus.Position = UDim2.fromScale(after / TOUCH_WALLET_W, 0)
		end
		if before ~= nil and value > before then
			pulse(t.amount)
			pulse(l.amount)
		end
		-- What came in or went out, said over the number: green in, red out
		-- (the user, 11-20). On a touch screen's line, right of its words --
		-- and of the bonus after them -- as the lines stack under the top bar
		if before ~= nil and value ~= before then
			local kind = if key == "Cash" then "cash" else "bones"
			if touchLayout then
				UiFadeUp.show(l.amount, value - before, kind, {
					size = TOUCH_FADE_SIZE,
					beside = { l.amount, l.bonus },
				})
			else
				UiFadeUp.show(t.amount, value - before, kind, { size = FADE_SIZE })
			end
		end
	end

	-- Money, with the totem bonus under it while placed totems give one
	function wallet.setCash(value: number, bonus: number?)
		set("Cash", value, moneyText(value), bonus)
	end
	function wallet.setBones(value: number, bonus: number?)
		set("Bones", value, bonesText(value), bonus)
	end
	-- The oil in the tank, on a touch screen's line (a computer's is the oil
	-- tank card's own), as the card shows it
	local lastOil = nil
	function wallet.setOil(value: number)
		local before = lastOil
		lastOil = value
		UiDraw.setText(lines.Oil.amount, UiDraw.amount(value))
		if before ~= nil and value > before + 0.5 then
			pulse(lines.Oil.amount)
		end
	end
	-- Where a reward flies to: the tile's icon, or the line's
	function wallet.iconOf(key: string): GuiObject?
		local t = if touchLayout then lines[key] else tiles[key]
		return t and t.frame:FindFirstChild("Icon")
	end

	-- The tiles on a computer (the oil tank card stands them up: buildBase);
	-- on a touch screen the lines, TOUCH_WALLET_GAP under the top bar
	local function placeTouch()
		cluster.Visible = not touchLayout
		touch.Visible = touchLayout
		local unit = touch.AbsoluteSize.X / TOUCH_WALLET_W
		local _, foot = topBar()
		touch.Position = UDim2.new(TOUCH_EDGE, 0, 0, math.floor(foot + TOUCH_WALLET_GAP * unit + 0.5))
	end
	touch:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeTouch)
	onLayout(placeTouch)

	UIController:Register("PetrolDollars", cluster)
	return wallet
end

--------------------------------------------------------------------------------
-- The buttons at the top left: the shop's, and the barracks' under it
--------------------------------------------------------------------------------

-- Two buttons in a column at the left, the first under the top bar on a
-- computer -- level with Roblox's button's left, as the corners' stacks stand
-- in from the side -- and under the wallet's lines on a touch screen, the
-- second under it, each MENU_TILE_GAP under what is over it:
--   Shop   the game-pass shop (PassShopController): the lobby's shop and its
--          button, brought over (the user, 12-03: "bring here in the
--          gameplay branch the shop button and shop frame so you can buy
--          gamepasses here")
--   Grid   the barracks' defence map, wherever you are (BarracksController).
--          It was two smaller squares that took you to the barracks and to
--          the calculator (11-21); the user, 12-02: "lets just have 1 button
--          instead of 2 (for upgrade tree and barracks ui) ... only 1, big
--          enough that doesnt teleport, it just opens the UI barrack"
-- The shop's on top (the user, 12-03: "swap order of the hud buttons, the
-- shop one should be above the grid"). Both drawn as the lobby HUD's menu
-- buttons are -- its SHOP the first of them, Lobby branch src/gui/HUD.rbxm;
-- the barracks' was a Dark square (the user, 12-03: "also use the same style
-- frame button for grid"): a riveted tile, a picture on it and its name under
-- that, at MENU_TILE_SCALE of the lobby's size, as wide as that square was.
-- In the lobby's design pixels: the button 96 by 98; its picture's middle
-- 0.42 down it, 0.56 by 0.46 of it; its name 0.74 by 0.2 of it, standing on
-- 0.9 down, at 23 with a 2 outline; its tile's border at 0.5.
local MENU_TILE_W = 72
local MENU_TILE_SCALE = MENU_TILE_W / 96
local MENU_TILE_H = 98 * MENU_TILE_SCALE
local MENU_TILE_GAP = 6
-- Their pictures (UiAssets) and names. The shop's, the lobby's gold bars; the
-- barracks', the barracks map's grid itself (the user, 12-03: "i just want
-- teh grid in the icon, something that resembles the grid, not defences
-- anymore" -- it was a cannon on the map's board): 4 by 4 of its sand tiles on
-- its dark board in a gold rim, in the map's colours (BarracksViewGrid) --
-- named as the user names it: BARRACKS (the map's title) is 75 design pixels
-- across at the names' size, wider than the tile, where GRID is 36 and SHOP
-- 42 of the 53 they have
local SHOP_BUTTON_PICTURE = "gold_bars"
local SHOP_BUTTON_NAME = "Shop"
local BARRACKS_BUTTON_PICTURE = "grid_icon"
local BARRACKS_BUTTON_NAME = "Grid"

--[=[
	One of the column's buttons: a TextButton `name` in a cluster `name ..
	"Button"`, showing `picture` over `label`, MENU_TILE_GAP under `top()` -- the
	HUD's pixels down from the top, worked out again as anything in `watched`
	moves or resizes and as the layout changes. Gives { Frame, Button,
	onPress(callback) }, the cluster registered with UIController by its name.
]=]
local function buildTileButton(gui: ScreenGui, name: string, picture: string, label: string, top: () -> number, watched: { GuiObject })
	local s = MENU_TILE_SCALE
	local w, h = MENU_TILE_W, MENU_TILE_H
	local design = Vector2.new(w, h)
	local clusterName = name .. "Button"
	local cluster = UiBuild.cluster(gui, clusterName, design, Vector2.new(0, 0), UDim2.fromScale(TOUCH_EDGE, 0))

	-- What pressing it does, as its controller says (onPress)
	local handler: (() -> ())? = nil
	-- Anchored in its middle, so it grows and shrinks about it as it is
	-- hovered and pressed (UiDraw.hoverable), as the lobby's do
	local button = Instance.new("TextButton")
	button.Name = name
	button.Text = ""
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	button.BorderSizePixel = 0
	UiBuild.place(button, cluster, { x = w / 2, y = h / 2, w = w, h = h, ax = 0.5, ay = 0.5 })

	local tile = UiBuild.slice(button, { x = 0, y = 0, w = w, h = h }, "frame_rivet")
	tile.Name = "Tile"
	tile.ZIndex = 1
	tile:SetAttribute("PxSliceScale", 0.5 * s)
	UiPixelScale.refresh(tile)
	local icon = UiBuild.image(button, { x = w / 2, y = h * 0.42, w = w * 0.56, h = h * 0.46, ax = 0.5, ay = 0.5 }, picture)
	icon.Name = "Icon"
	icon.ZIndex = 2
	UiBuild.text(button, { x = w / 2, y = h * 0.9, w = w * 0.74, h = h * 0.2, ax = 0.5, ay = 1 }, {
		text = label,
		size = 23 * s,
		outline = 2 * s,
		name = "Label",
		z = 3,
	})
	UiDraw.hoverable(button, function()
		if handler then
			handler()
		end
	end)

	local function place()
		local unit = cluster.AbsoluteSize.X / design.X
		cluster.Position = UDim2.new(TOUCH_EDGE, 0, 0, math.floor(top() + MENU_TILE_GAP * unit + 0.5))
	end
	cluster:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	for _, above in watched do
		above:GetPropertyChangedSignal("Position"):Connect(place)
		above:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	end
	onLayout(place)

	local view = { Frame = cluster, Button = button }
	-- What pressing it does
	function view.onPress(callback: () -> ())
		handler = callback
	end
	UIController:Register(clusterName, cluster)
	return view
end

-- The shop's, first: under the top bar on a computer, under the wallet's
-- lines on a touch screen (a tablet's keyboard put on or taken off moves it
-- between the two)
local function buildShopButton(gui: ScreenGui, walletView)
	local lines: GuiObject = walletView.TouchFrame
	return buildTileButton(gui, "Shop", SHOP_BUTTON_PICTURE, SHOP_BUTTON_NAME, function()
		local _, foot = topBar()
		return if touchLayout then lines.Position.Y.Offset + lines.AbsoluteSize.Y else foot
	end, { lines })
end

-- The barracks', under the shop's
local function buildBarracksButton(gui: ScreenGui, shopView)
	local shop: Frame = shopView.Frame
	return buildTileButton(gui, "Barracks", BARRACKS_BUTTON_PICTURE, BARRACKS_BUTTON_NAME, function()
		return shop.Position.Y.Offset + shop.AbsoluteSize.Y
	end, { shop })
end

--------------------------------------------------------------------------------
-- The oil tank card: the tank, the oil in it and the tank's health,
-- and the drill, the pipes and the bomb tier
--------------------------------------------------------------------------------

-- Its layout, in design pixels from the top: the oil in the tank of what it
-- holds (its words' box at OIL_Y, 40 tall) over a gauge; the tank's health
-- bar right under the gauge, STACK_GAP below it; the chips, a caption over a
-- well each; and under the wells a margin like the one over the oil
local OIL_Y = 8
local GAUGE_Y, GAUGE_H = OIL_Y + 41, 8
local BAR_Y, BAR_H = GAUGE_Y + GAUGE_H + STACK_GAP, 22
local CAPTION_Y, CAPTION_H = BAR_Y + BAR_H + 9, 18
local WELL_Y, WELL_H = CAPTION_Y + CAPTION_H, 30
-- Its design size: as wide as the wallet standing on it, as tall as it needs
local TANK_W, TANK_H = 300, WELL_Y + WELL_H + 12
-- How much of its hitpoints the tank has left when its bar turns gold, then red
local TANK_WORN, TANK_LOW = 0.6, 0.3
-- Where the stack of it and the wallet stands: its left edge, a share of the
-- screen's width; at the bottom it stands on the bottom line (baseline), with
-- the hotbar and the player card. A computer's alone: a touch screen has the
-- wallet's lines at the top left instead, the oil on one of them.
local STACK_X = 0.01

-- The chips along the bottom of the card, in design pixels: { name, caption,
-- x, w }, each a little wider than its caption (measured in Builder Sans
-- ExtraBold at 12: CONNECTED PIPES is 109 across, BOMB TIER 64, DRILL TIER
-- 62), the two tiers alike either side of the pipes. The caption stands over
-- a dark well holding the number alone.
local CHIPS = {
	{ "Drill", "DRILL TIER", 13, 70 },
	{ "Pipes", "CONNECTED PIPES", 91, 118 },
	{ "BombTier", "BOMB TIER", 217, 70 },
}

local function buildBase(gui: ScreenGui, walletView)
	local wallet: Frame = walletView.Frame
	local design = Vector2.new(TANK_W, TANK_H)
	local cluster = UiBuild.cluster(gui, "Base", design, Vector2.new(0, 1), UDim2.new(STACK_X, 0, 1, -baseline))
	cluster.Visible = false

	local card = UiBuild.slice(cluster, { x = 0, y = 0, w = TANK_W, h = TANK_H }, "frame_rivet")
	card.Name = "Card"
	card.ZIndex = 2

	-- The petrol tank at the left (12-03, was the derrick), its slot as tall
	-- as the oil and the health bar beside it (from the top of the amount's
	-- words to the bar's foot) and as wide as there is room for between the
	-- card's edge and the amount: its art (424 x 492) fits it 54 x 63
	local icon = UiBuild.image(card, { x = 41, y = OIL_Y + 43, w = 54, h = 68, ax = 0.5, ay = 0.5 }, "petrol_tank")
	icon.Name = "Icon"
	icon.ZIndex = 4

	-- The oil in the tank, of what it holds: the amount, its most at the
	-- right, and a gauge filling as the tank does
	local oilAmount = UiBuild.text(card, { x = 71, y = OIL_Y, w = 150, h = 40 }, {
		text = "0",
		size = 30,
		color = Color3.fromRGB(252, 236, 200),
		align = "left",
		name = "Oil",
		z = 4,
	})
	local oilCapacity = UiBuild.text(card, { x = 196, y = OIL_Y + 4, w = 91, h = 34 }, {
		text = "",
		size = 17,
		color = C.Muted,
		align = "right",
		outline = 1.5,
		name = "OilCapacity",
		z = 4,
	})
	local gauge = UiBuild.box(card, { x = 73, y = GAUGE_Y, w = 214, h = GAUGE_H }, "OilGauge")
	gauge.BackgroundTransparency = 0.25
	gauge.BackgroundColor3 = Color3.fromRGB(26, 14, 8)
	gauge.ZIndex = 4
	UiBuild.corner(gauge)
	local gaugeFill = UiBuild.box(gauge, { x = 0, y = 0, w = 0, h = GAUGE_H }, "Fill")
	gaugeFill.BackgroundTransparency = 0
	gaugeFill.BackgroundColor3 = Color3.new(1, 1, 1)
	gaugeFill.ZIndex = 5
	UiBuild.corner(gaugeFill)
	local gaugeGradient = Instance.new("UIGradient")
	gaugeGradient.Rotation = 90
	gaugeGradient.Color = ColorSequence.new(BAR.Oil[1], BAR.Oil[2])
	gaugeGradient.Parent = gaugeFill

	-- The tank's health, a slim bar right under the oil's gauge: read at a
	-- glance, not studied
	local tankBar = UiBuild.bar(card, { x = 69, y = BAR_Y, w = 218, h = BAR_H }, {
		colors = BAR.Tank,
		trail = Color3.fromRGB(255, 226, 190),
		text = "",
		textSize = 15,
		name = "TankBar",
	})
	tankBar.ZIndex = 3
	local setTank = UiKit.bindBar(tankBar)

	-- Each chip: its caption, over a dark well holding only its number
	local values = {}
	for _, spec in CHIPS do
		local name, caption, x, w = spec[1], spec[2], spec[3], spec[4]
		UiBuild.text(card, { x = x, y = CAPTION_Y, w = w, h = CAPTION_H }, {
			text = caption,
			size = 12,
			color = C.Muted,
			outline = 1,
			name = name .. "Caption",
			z = 4,
		})
		local well = UiBuild.slice(card, { x = x, y = WELL_Y, w = w, h = WELL_H }, "well")
		well.Name = name .. "Chip"
		well.ZIndex = 3
		values[name] = UiBuild.text(well, { x = 0, y = 0, w = w, h = WELL_H }, {
			text = "-",
			size = 19,
			color = C.White,
			outline = 1.5,
			name = name,
			z = 4,
		})
	end

	-- The bottom left corner, from the bottom line up (baseline: level with
	-- the hotbar and the player card): this card, and the wallet standing on
	-- it -- the wallet alone on the line while the card is hidden (before the
	-- game starts). Neither on a touch screen, whose thumbstick has that
	-- corner: its wallet is the lines at the top left.
	local function stack()
		if touchLayout then
			return
		end
		local gap = math.floor(STACK_GAP * cluster.AbsoluteSize.X / TANK_W + 0.5)
		cluster.AnchorPoint = Vector2.new(0, 1)
		cluster.Position = UDim2.new(STACK_X, 0, 1, -baseline)
		wallet.AnchorPoint = Vector2.new(0, 1)
		wallet.Position = if cluster.Visible
			then UDim2.new(STACK_X, 0, 1, -(baseline + cluster.AbsoluteSize.Y + gap))
			else UDim2.new(STACK_X, 0, 1, -baseline)
	end
	cluster:GetPropertyChangedSignal("AbsoluteSize"):Connect(stack)
	cluster:GetPropertyChangedSignal("Visible"):Connect(stack)
	wallet:GetPropertyChangedSignal("AbsoluteSize"):Connect(stack)
	onBaseline(stack)
	onLayout(stack)

	local base = { Frame = cluster }
	local tankShown = nil
	local lastHp = nil
	-- The tank's hitpoints, of its most
	function base.setTank(hp: number, maximum: number?)
		local ceiling = if type(maximum) == "number" and maximum > 0 then maximum else nil
		UiDraw.setText(tankBar:FindFirstChild("Value"), if ceiling
			then ("%s / %s"):format(UiDraw.commas(math.max(hp, 0)), UiDraw.commas(ceiling))
			else UiDraw.commas(math.max(hp, 0)))
		local ratio = if ceiling then math.clamp(hp / ceiling, 0, 1) else 1
		setTank(ratio, tankShown == nil)
		tankShown = ratio
		-- Green, gold once worn, red once low
		UiBuild.setBarColors(tankBar, if ratio < TANK_LOW then BAR.Health elseif ratio < TANK_WORN then BAR.Gold else BAR.Tank)
		-- Hit: the card rocks and the tank jolts
		if lastHp and hp < lastHp and cluster.Visible then
			shake(cluster, 1.6)
			bump(icon, 1.2)
		end
		lastHp = hp
	end
	-- The oil in the tank, of what it holds -- to the hundredth, as the server
	-- keeps it. Full, the gauge glows red-gold: time to sell.
	local lastOil = nil
	function base.setOil(value: number, capacity: number?)
		local shown = math.floor(value * 100 + 0.5) / 100
		local before = lastOil
		lastOil = shown
		UiDraw.setText(oilAmount, UiDraw.amount(shown))
		if type(capacity) == "number" and capacity > 0 then
			UiDraw.setText(oilCapacity, "/ " .. UiDraw.short(capacity))
			local ratio = math.clamp(value / capacity, 0, 1)
			gaugeFill.Size = UDim2.fromScale(ratio, 1)
			gaugeGradient.Color = if ratio >= 0.999
				then ColorSequence.new(Color3.fromRGB(255, 140, 90), Color3.fromRGB(214, 50, 40))
				else ColorSequence.new(BAR.Oil[1], BAR.Oil[2])
		else
			UiDraw.setText(oilCapacity, "")
		end
		if before ~= nil and shown > before + 0.5 then
			pulse(oilAmount)
		end
		-- (and a touch screen's wallet line)
		walletView.setOil(shown)
	end
	-- The drill's level (1 at the start), like the bomb's tier beside it --
	-- not what it pumps, which is that level's amount plus one
	function base.setDrillLevel(value)
		UiDraw.setText(values.Drill, tostring(value))
	end
	-- The pipes on a pocket, of all those owned: "1/5"
	function base.setPipes(connected: number, owned: number?)
		UiDraw.setText(values.Pipes, if owned
			then ("%s/%s"):format(tostring(connected), tostring(owned))
			else tostring(connected))
	end
	function base.setBombTier(value)
		UiDraw.setText(values.BombTier, tostring(value))
	end

	-- Shown once the game is under way -- on a computer: a touch screen has the
	-- oil on its wallet's line (the user's mock, 11-14), and the tank's own bar
	-- and the alerts say the rest
	local wanted = false
	local function apply()
		cluster.Visible = wanted and not touchLayout
	end
	function base.show(value: boolean)
		wanted = value
		apply()
	end
	onLayout(apply)

	UIController:Register("Stats", cluster)
	return base
end

--------------------------------------------------------------------------------
-- The player card: the avatar, the name, health and armour
--------------------------------------------------------------------------------

-- Its design size is PLAYER_W x PLAYER_H, up by the bottom line.
-- The bottom right corner is the card's: AMMO_MARGIN in from the right edge,
-- standing on the bottom line (baseline) with the hotbar and the oil tank
-- card. The gun's ammo box (Assets.Blaster.Ui.BlasterGui) stands on the card,
-- STACK_GAP over it (as the wallet stands on the oil tank card), its right
-- edge on the card's: the card puts that spot -- the box's bottom right
-- corner -- on PlayerGui as AMMO_CORNER, in screen space (AbsolutePosition's),
-- and the gun's GuiController puts the box there. Screen space, as the box's
-- screen is not this one: its insets can stop short of the window's edges.
local AMMO_MARGIN = 20
local AMMO_CORNER = "AmmoBoxCorner"
-- On a touch screen the box stands on the health and armour bars at the
-- bottom left instead (the user, 11-23: "put this ui on mobile in the left on
-- hp and armour ui"), its left edge on theirs, STACK_GAP over them: its bottom
-- left corner, on PlayerGui as AMMO_CORNER_TOUCH, in the same screen space
local AMMO_CORNER_TOUCH = "AmmoBoxCornerTouch"
-- The ring round the headshot: the HUD's medallion gold on dark wood
local RING = Color3.fromRGB(214, 154, 58)
local RING_FILL = Color3.fromRGB(44, 26, 15)

-- On a touch screen the player card is health and armour alone (the user's
-- mock, 11-14): the heart on the health bar's left end, and under it armour's
-- bar, as wide, the shield on its end ("add an armour bar under hp bar"), at the
-- bottom left standing on the bottom line with the hotbar. Design pixels: the
-- badges' middle in from the left, the bars' sizes and words, and the rows'
-- middles.
local TOUCH_HEALTH_W, TOUCH_HEALTH_H = 222, 72
local TOUCH_BADGE_X = 23
local TOUCH_HEART_W, TOUCH_HEART_H = 46, 40
local TOUCH_HEALTH_BAR_W, TOUCH_HEALTH_BAR_H, TOUCH_HEALTH_TEXT = 196, 27, 18
local TOUCH_HEALTH_Y = TOUCH_HEART_H / 2
local TOUCH_STAR = 30
local TOUCH_ARMOUR_BAR_W, TOUCH_ARMOUR_BAR_H, TOUCH_ARMOUR_TEXT = 196, 20, 13
local TOUCH_ARMOUR_Y = TOUCH_HEALTH_H - TOUCH_STAR / 2 - 1
-- It stands on the left margin, as the wallet's lines over it do (the user,
-- 11-23: "bring them both to left margin, the same x starting position as the
-- ui above") -- where Roblox's thumbstick may come down too, so it never meets
-- it ("make sure it never interacts with the joystick"): on a screen of its
-- own under the touch controls' (VITALS_ORDER, theirs is 0), a stick come down
-- on it is drawn over it, not hidden, and a touch on it goes through to the
-- stick: nothing on it takes one. (Till 11-23 it stood clear of where the
-- stick rests, a little way in from the edge.)
local VITALS_ORDER = -1

local function buildPlayer(gui: ScreenGui)
	local design = Vector2.new(PLAYER_W, PLAYER_H)
	local cluster = UiBuild.cluster(gui, "Player", design, Vector2.new(1, 1), UDim2.new(1, -AMMO_MARGIN, 1, -baseline))
	cluster.Visible = false

	-- In the bottom right corner, the gun's ammo box standing on it. Not on a
	-- touch screen, whose bottom corners are the thumbstick's and the jump and
	-- fire buttons': health alone at the bottom left there (the touch card
	-- below), and the box standing on that instead (dockTouch).
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	local function dock()
		-- The box's corner on the card's top right corner, STACK_GAP over it
		-- (design pixels, scaled as the card is); nothing said on a touch screen
		local size = cluster.AbsoluteSize
		local corner = nil
		if not touchLayout then
			cluster.AnchorPoint = Vector2.new(1, 1)
			cluster.Position = UDim2.new(1, -AMMO_MARGIN, 1, -baseline)
			if size.Y > 0 then
				local screen = gui.AbsolutePosition + gui.AbsoluteSize
				local gap = STACK_GAP * size.Y / PLAYER_H
				corner = Vector2.new(screen.X - AMMO_MARGIN, screen.Y - baseline - size.Y - gap)
			end
		end
		if playerGui:GetAttribute(AMMO_CORNER) ~= corner then
			playerGui:SetAttribute(AMMO_CORNER, corner)
		end
	end
	cluster:GetPropertyChangedSignal("AbsoluteSize"):Connect(dock)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(dock)
	gui:GetPropertyChangedSignal("AbsolutePosition"):Connect(dock)
	onBaseline(dock)

	local card = UiBuild.slice(cluster, { x = 0, y = 0, w = PLAYER_W, h = PLAYER_H }, "frame_rivet")
	card.Name = "Card"
	card.ZIndex = 2

	-- The avatar's headshot, round, in a gold ring; a plain figure until it loads
	local ring = UiBuild.box(card, { x = 62, y = 56, w = 92, h = 92, ax = 0.5, ay = 0.5 }, "Ring")
	ring.BackgroundTransparency = 0
	ring.BackgroundColor3 = RING_FILL
	ring.ZIndex = 3
	UiBuild.corner(ring)
	UiBuild.stroke(ring, 3.5, RING)
	local placeholder = UiBuild.glyph(ring, { x = 46, y = 46, w = 52, h = 52, ax = 0.5, ay = 0.5 }, "g_user", C.Muted)
	placeholder.ZIndex = 4
	local portrait = Instance.new("ImageLabel")
	portrait.Name = "Portrait"
	portrait.BackgroundTransparency = 1
	portrait.BorderSizePixel = 0
	portrait.ScaleType = Enum.ScaleType.Crop
	portrait.ZIndex = 5
	UiBuild.place(portrait, ring, { x = 46, y = 46, w = 80, h = 80, ax = 0.5, ay = 0.5 })
	UiBuild.corner(portrait)
	task.spawn(function()
		local ok, content = pcall(
			Players.GetUserThumbnailAsync,
			Players,
			LocalPlayer.UserId,
			Enum.ThumbnailType.HeadShot,
			Enum.ThumbnailSize.Size420x420
		)
		if ok and content then
			portrait.Image = content
			placeholder.Visible = false
		end
	end)

	UiBuild.text(card, { x = 116, y = 9, w = 190, h = 26 }, {
		text = LocalPlayer.DisplayName,
		size = 20,
		font = F.Title,
		color = C.Title,
		align = "left",
		truncate = true,
		name = "Name",
		z = 4,
	})
	-- A class's bonus to health, at the end of the name's line
	local bonus = UiBuild.text(card, { x = 226, y = 11, w = 82, h = 22 }, {
		text = "",
		size = 14,
		color = C.Green,
		align = "right",
		outline = 1.2,
		name = "Bonus",
		z = 4,
	})

	-- The heart and the shield sit on the left ends of their bars, like badges
	local health = UiBuild.bar(card, { x = 128, y = 39, w = 180, h = 28 }, {
		colors = BAR.Health,
		trail = Color3.fromRGB(255, 226, 200),
		text = "100 / 100",
		textSize = 16,
		name = "Health",
	})
	health.ZIndex = 3
	local setHealth = UiKit.bindBar(health)
	local heart = UiBuild.image(card, { x = 128, y = 53, w = 36, h = 32, ax = 0.5, ay = 0.5 }, "ic_heart")
	heart.Name = "Heart"
	heart.ZIndex = 8
	local heartScale = Instance.new("UIScale")
	heartScale.Parent = heart

	local armour = UiBuild.bar(card, { x = 128, y = 74, w = 180, h = 24 }, {
		colors = BAR.Armour,
		trail = Color3.fromRGB(220, 236, 250),
		text = "0 / 0",
		textSize = 14,
		name = "Armour",
	})
	armour.ZIndex = 3
	local setArmour = UiKit.bindBar(armour)
	local star = UiBuild.image(card, { x = 128, y = 86, w = 30, h = 30, ax = 0.5, ay = 0.5 }, "ic_shield")
	star.Name = "Star"
	star.ZIndex = 8

	-- On a touch screen, health and armour alone at the bottom left instead
	-- (placeTouch), on a screen of their own under Roblox's touch controls
	-- (VITALS_ORDER)
	local vitals = UiBuild.screen("VitalsTouch", VITALS_ORDER, true)
	local touch = UiBuild.cluster(
		vitals,
		"PlayerTouch",
		Vector2.new(TOUCH_HEALTH_W, TOUCH_HEALTH_H),
		Vector2.new(0, 1),
		UDim2.new(TOUCH_EDGE, 0, 1, -baseline)
	)
	touch.Visible = false
	-- A bar starting under its badge, its words in the middle of what the
	-- badge leaves showing
	local function touchBar(y: number, w: number, h: number, props, badge: number)
		local holder = UiBuild.bar(touch, { x = TOUCH_BADGE_X, y = y - h / 2, w = w, h = h }, props)
		holder.ZIndex = 3
		local value = holder:FindFirstChild("Value")
		if value and value:IsA("GuiObject") then
			value.Position = UDim2.new(badge / 2 / w, 0, value.Position.Y.Scale, 0)
			value.Size = UDim2.new(1 - badge / 2 / w, 0, value.Size.Y.Scale, 0)
		end
		return holder
	end
	local touchHealth = touchBar(TOUCH_HEALTH_Y, TOUCH_HEALTH_BAR_W, TOUCH_HEALTH_BAR_H, {
		colors = BAR.Health,
		trail = Color3.fromRGB(255, 226, 200),
		text = "100 / 100",
		textSize = TOUCH_HEALTH_TEXT,
		name = "Health",
	}, TOUCH_HEART_W)
	local setTouchHealth = UiKit.bindBar(touchHealth)
	local touchHeart = UiBuild.image(touch, {
		x = TOUCH_BADGE_X,
		y = TOUCH_HEALTH_Y,
		w = TOUCH_HEART_W,
		h = TOUCH_HEART_H,
		ax = 0.5,
		ay = 0.5,
	}, "ic_heart")
	touchHeart.Name = "Heart"
	touchHeart.ZIndex = 8
	local touchHeartScale = Instance.new("UIScale")
	touchHeartScale.Parent = touchHeart
	local touchArmour = touchBar(TOUCH_ARMOUR_Y, TOUCH_ARMOUR_BAR_W, TOUCH_ARMOUR_BAR_H, {
		colors = BAR.Armour,
		trail = Color3.fromRGB(220, 236, 250),
		text = "0 / 0",
		textSize = TOUCH_ARMOUR_TEXT,
		name = "Armour",
	}, TOUCH_STAR)
	local setTouchArmour = UiKit.bindBar(touchArmour)
	local touchStar = UiBuild.image(touch, {
		x = TOUCH_BADGE_X,
		y = TOUCH_ARMOUR_Y,
		w = TOUCH_STAR,
		h = TOUCH_STAR,
		ax = 0.5,
		ay = 0.5,
	}, "ic_shield")
	touchStar.Name = "Star"
	touchStar.ZIndex = 8

	local player = { Frame = cluster, TouchFrame = touch }

	-- Each goes to the card and to the touch screen's bars alike
	local beats: { Tween }? = nil
	local healthShown = nil
	function player.setHealth(hp: number, maximum: number, extra: string?)
		local ratio = if maximum > 0 then math.clamp(hp / maximum, 0, 1) else 0
		setHealth(ratio, healthShown == nil)
		setTouchHealth(ratio, healthShown == nil)
		healthShown = ratio
		local words = ("%d / %d"):format(math.floor(hp + 0.5), math.floor(maximum + 0.5))
		UiDraw.setText(health:FindFirstChild("Value"), words)
		UiDraw.setText(touchHealth:FindFirstChild("Value"), words)
		UiDraw.setText(bonus, extra or "")
		-- (one heart at every health, the user's HP icon, 11-23: the beat says when it is low)
		-- The heart beats while health is low
		local low = ratio > 0 and ratio <= 0.33
		if low and not beats then
			beats = {
				TweenService:Create(heartScale, BEAT, { Scale = 1.15 }),
				TweenService:Create(touchHeartScale, BEAT, { Scale = 1.15 }),
			}
			for _, beat in beats do
				beat:Play()
			end
		elseif not low and beats then
			for _, beat in beats do
				beat:Cancel()
			end
			beats = nil
			heartScale.Scale = 1
			touchHeartScale.Scale = 1
		end
	end
	-- A fresh character starts at full: no drain played from the last one's
	function player.resetHealth()
		healthShown = nil
	end
	local armourShown = nil
	function player.setArmour(current: number, maximum: number)
		local ratio = if maximum > 0 then math.clamp(current / maximum, 0, 1) else 0
		setArmour(ratio, armourShown == nil)
		setTouchArmour(ratio, armourShown == nil)
		armourShown = ratio
		local words = ("%d / %d"):format(math.floor(current + 0.5), math.floor(maximum + 0.5))
		UiDraw.setText(armour:FindFirstChild("Value"), words)
		UiDraw.setText(touchArmour:FindFirstChild("Value"), words)
	end

	-- Shown once there is a character: the card, or on a touch screen health
	-- alone, standing on the bottom line
	local shown = false
	local function showCard()
		cluster.Visible = shown and not touchLayout
		touch.Visible = shown and touchLayout
	end
	function player.show(value: boolean)
		shown = value
		showCard()
	end
	-- On the bottom line, on the left margin the wallet's lines start from
	local function placeTouch()
		local size = vitals.AbsoluteSize
		local left = TOUCH_EDGE * size.X
		touch.Position = UDim2.new(0, math.floor(left + 0.5), 1, -baseline)
	end
	vitals:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeTouch)
	onBaseline(placeTouch)
	-- The gun's ammo box standing on the bars, on a touch screen: their top left
	-- corner, STACK_GAP over it (design pixels, scaled as the bars are), said on
	-- PlayerGui for the gun's GuiController; nothing said on a computer
	local function dockTouch()
		local size = touch.AbsoluteSize
		local corner = nil
		if touchLayout and size.Y > 0 then
			local gap = STACK_GAP * size.Y / TOUCH_HEALTH_H
			corner = Vector2.new(touch.AbsolutePosition.X, touch.AbsolutePosition.Y - gap)
		end
		if playerGui:GetAttribute(AMMO_CORNER_TOUCH) ~= corner then
			playerGui:SetAttribute(AMMO_CORNER_TOUCH, corner)
		end
	end
	touch:GetPropertyChangedSignal("AbsolutePosition"):Connect(dockTouch)
	touch:GetPropertyChangedSignal("AbsoluteSize"):Connect(dockTouch)
	-- Hidden with the HUD (the respawn screen, the upgrade tree), though on a
	-- screen of its own
	UIController:Register("HealthTouch", touch)
	onLayout(function()
		showCard()
		placeTouch()
		dock()
		dockTouch()
	end)

	UIController:Register("Health", cluster)
	return player
end

--------------------------------------------------------------------------------
-- The bottom stack: messages and the barrel filling
--------------------------------------------------------------------------------

local function buildBottom(gui: ScreenGui)
	local design = Vector2.new(660, 380)
	local cluster = UiBuild.cluster(gui, "Bottom", design, Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, -HOTBAR_FALLBACK - HOTBAR_GAP))
	UiBuild.list(cluster, Enum.FillDirection.Vertical, 8, { v = Enum.VerticalAlignment.Bottom })
	cluster:FindFirstChildOfClass("UIListLayout").HorizontalAlignment = Enum.HorizontalAlignment.Center

	-- Sits on Satchel's hotbar, wherever that is drawn this frame
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	task.spawn(function()
		local backpack = playerGui:WaitForChild("BackpackGui", 30)
		local hotbar = backpack and backpack:WaitForChild("Backpack", 10)
		hotbar = hotbar and hotbar:WaitForChild("Hotbar", 10)
		if not hotbar then
			return
		end
		local function follow()
			local top = hotbar.AbsoluteSize.Y
			if top <= 0 then
				top = HOTBAR_FALLBACK
			end
			cluster.Position = UDim2.new(0.5, 0, 1, -top - HOTBAR_GAP)
		end
		hotbar:GetPropertyChangedSignal("AbsoluteSize"):Connect(follow)
		follow()
	end)

	------------------------------------------------------------------ toasts

	local toasts = UiBuild.box(cluster, { x = 0, y = 0, w = 660, h = 176 }, "Toasts")
	toasts.LayoutOrder = 1
	toasts.ClipsDescendants = false
	UiBuild.list(toasts, Enum.FillDirection.Vertical, 6, { v = Enum.VerticalAlignment.Bottom })

	------------------------------------------------------------------ barrel fill

	-- (the row the X key's actions used to share: they are up under the world
	-- bar now, with every other button -- World.addAction)
	local actions = UiBuild.box(cluster, { x = 0, y = 0, w = 660, h = 58 }, "Actions")
	actions.LayoutOrder = 2
	actions.Visible = false
	UiBuild.list(actions, Enum.FillDirection.Horizontal, 14)

	local function refreshActions()
		local any = false
		for _, child in actions:GetChildren() do
			if child:IsA("GuiObject") and child.Visible then
				any = true
				break
			end
		end
		actions.Visible = any
	end

	-- The barrel filling: a bar with what it is doing, over the health
	local reload = UiBuild.slice(actions, { x = 0, y = 0, w = 300, h = 56 }, "frame_rivet")
	reload.Name = "Reload"
	reload.Visible = false
	reload.LayoutOrder = 0
	reload.ZIndex = 2
	local reloadTitle = UiBuild.text(reload, { x = 18, y = 4, w = 264, h = 26 }, {
		text = "FILLING BARREL",
		size = 16,
		color = C.Title,
		align = "center",
		outline = 1.5,
		name = "Title",
		z = 4,
	})
	local reloadBar = UiBuild.bar(reload, { x = 18, y = 30, w = 264, h = 18 }, { colors = BAR.Fill, name = "Progress" })
	reloadBar.ZIndex = 3
	local setReload = UiKit.bindBar(reloadBar)
	reload:GetPropertyChangedSignal("Visible"):Connect(refreshActions)

	local bottom = { Frame = cluster, Toasts = toasts, Actions = actions }

	-- The barrel fill: up and filling over `seconds`, or down
	function bottom.showReload(seconds: number?, text: string?)
		if not seconds then
			reload.Visible = false
			setReload(0, true)
			return
		end
		UiDraw.setText(reloadTitle, text or "FILLING BARREL")
		setReload(0, true)
		reload.Visible = true
		setReload(1, false, seconds)
	end

	UIController:Register("BarrelReload", reload)
	return bottom
end

--------------------------------------------------------------------------------
-- Messages
--------------------------------------------------------------------------------

-- Each kind: its plate, accent, glyph and the colour of its words
local TOAST_KINDS = {
	error = { glyph = "g_close", accent = C.Red, plate = "plate", text = Color3.fromRGB(255, 196, 184) },
	alert = { glyph = "g_star", accent = C.Gold, plate = "plate", text = Color3.fromRGB(255, 232, 170) },
	info = { glyph = "g_check", accent = C.Green, plate = "plate", text = C.Body },
	achievement = { glyph = "g_sparkle", accent = C.Gold, plate = "plate_on", text = C.Gold },
	boss = { glyph = "g_skull", accent = C.Red, plate = "plate_on", text = Color3.fromRGB(255, 170, 150) },
}
GameHud.ToastKinds = TOAST_KINDS

local TOAST_H = 40
local TOAST_TEXT = 19
local TOAST_MAX = 4
local TOAST_IN = TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local TOAST_OUT = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

local function buildToasts(bottom)
	local container = bottom.Toasts
	local order = 0
	local live = {}

	local function fadeOut(toast: GuiObject)
		local index = table.find(live, toast)
		if index then
			table.remove(live, index)
		end
		local scale = toast:FindFirstChildOfClass("UIScale")
		if scale then
			TweenService:Create(scale, TOAST_OUT, { Scale = 0.85 }):Play()
		end
		for _, d in toast:GetDescendants() do
			if d:IsA("TextLabel") then
				TweenService:Create(d, TOAST_OUT, { TextTransparency = 1 }):Play()
			elseif d:IsA("ImageLabel") then
				TweenService:Create(d, TOAST_OUT, { ImageTransparency = 1 }):Play()
			elseif d:IsA("UIStroke") then
				TweenService:Create(d, TOAST_OUT, { Transparency = 1 }):Play()
			elseif d:IsA("Frame") and d.BackgroundTransparency < 1 then
				TweenService:Create(d, TOAST_OUT, { BackgroundTransparency = 1 }):Play()
			end
		end
		if toast:IsA("ImageLabel") then
			TweenService:Create(toast, TOAST_OUT, { ImageTransparency = 1 }):Play()
		end
		task.delay(TOAST_OUT.Time, function()
			toast:Destroy()
		end)
	end

	local toastsView = { Frame = container }
	function toastsView.push(kind: string, message: string, seconds: number?)
		local style = TOAST_KINDS[kind] or TOAST_KINDS.info
		local textWidth = measureText(message, TOAST_TEXT)
		local width = math.clamp(textWidth + 74, 160, 640)
		order += 1

		local toast = UiBuild.slice(container, { x = 0, y = 0, w = width, h = TOAST_H }, style.plate)
		toast.Name = "Toast"
		toast.LayoutOrder = order
		toast.ImageTransparency = 0.04
		toast.ZIndex = 2
		local accent = UiBuild.box(toast, { x = 7, y = 8, w = 5, h = TOAST_H - 16 }, "Accent")
		accent.BackgroundTransparency = 0
		accent.BackgroundColor3 = style.accent
		accent.ZIndex = 3
		UiBuild.corner(accent)
		local glyph = UiBuild.glyph(toast, { x = 32, y = TOAST_H / 2, w = 22, h = 22, ax = 0.5, ay = 0.5 }, style.glyph, style.accent)
		glyph.ZIndex = 4
		-- Rich text only for a message carrying tags -- a colour in it: the oil
		-- price going up or down (AlertsController). Any other is plain words,
		-- so nothing in one is ever taken for a tag.
		local words = plain(message)
		local rich = words ~= message
		local label = UiBuild.text(toast, { x = 50, y = 1, w = width - 62, h = TOAST_H - 4 }, {
			text = if rich then message else words,
			rich = rich,
			size = TOAST_TEXT,
			color = style.text,
			align = "left",
			outline = 1.5,
			name = "Message",
			z = 4,
		})
		-- Its shadow stays ink: the same words without their colours
		local shadow = if rich then label:FindFirstChild("Shadow") else nil
		if shadow and shadow:IsA("TextLabel") then
			shadow.RichText = false
			shadow.Text = words
		end

		local scale = Instance.new("UIScale")
		scale.Scale = 0.6
		scale.Parent = toast
		TweenService:Create(scale, TOAST_IN, { Scale = 1 }):Play()

		table.insert(live, toast)
		while #live > TOAST_MAX do
			fadeOut(live[1])
		end
		task.delay(seconds or 3, function()
			if toast.Parent then
				fadeOut(toast)
			end
		end)
		return toast
	end

	UIController:Register("NotificationFrame", container)
	return toastsView
end

--------------------------------------------------------------------------------
-- Informator: what you are looking at
--------------------------------------------------------------------------------

-- Its cards, in design pixels: their tops level with the world bar's tile,
-- between the tile and the buttons' column (the user's mock, 11-12) -- and
-- smaller should there be less room between them than this (a phone). A bit
-- taller than the tile (the user, 11-12: "increase the height for npc frame a
-- bit"). A card drops in from the top, fading in, as it opens, and goes back
-- up fading out as it closes ("should fade from the top instead of the right").
local INFORMATOR_W, INFORMATOR_H = 300, 88
-- Kept clear of the tile and the column either side, design pixels
local INFORMATOR_CLEAR = 16
-- The least it is drawn at, to fit
local INFORMATOR_MIN_SCALE = 0.5
local INFORMATOR_IN = TweenInfo.new(0.3, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local INFORMATOR_FADE_IN = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local INFORMATOR_OUT = TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
-- On a touch screen the cards stand under the world's words at the top right,
-- right-aligned with them, this much smaller; TOUCH_INFORMATOR_GAP under them,
-- dropping in from TOUCH_INFORMATOR_DROP above (design pixels: the words', and
-- the card's), not from past the screen's top over the words
local TOUCH_INFORMATOR_SCALE = 0.75
local TOUCH_INFORMATOR_GAP = 6
local TOUCH_INFORMATOR_DROP = 24

local function buildInformator(gui: ScreenGui, world)
	-- The cards stand WORLD_TILE_Y down the cluster, as the tile does down the
	-- world's: the two clusters are scaled alike (the one design canvas) and
	-- hang from the same line (WORLD_TOP), so a card's top and bottom are the
	-- tile's
	local design = Vector2.new(INFORMATOR_W, WORLD_TILE_Y + INFORMATOR_H)
	local cluster = UiBuild.cluster(gui, "Informator", design, Vector2.new(0.5, 0), UDim2.fromScale(0.75, WORLD_TOP))

	-- Midway between the tile's right end and the column's left, smaller should
	-- the room between be too little. On a touch screen under the world's
	-- words at the top right.
	local tile, column, words = world.Tile, world.Column, world.TouchFrame
	local function follow()
		if touchLayout then
			if math.abs((cluster:GetAttribute("Scale") or 1) - TOUCH_INFORMATOR_SCALE) > 1e-3 then
				UiBuild.setClusterScale(cluster, TOUCH_INFORMATOR_SCALE)
			end
			local unit = words.AbsoluteSize.X / TOUCH_WORLD_W
			local under = words.AbsolutePosition.Y + words.AbsoluteSize.Y - gui.AbsolutePosition.Y
			cluster.AnchorPoint = Vector2.new(1, 0)
			cluster.Position = UDim2.new(1 - TOUCH_EDGE, 0, 0, math.floor(under + TOUCH_INFORMATOR_GAP * unit + 0.5))
			return
		end
		cluster.AnchorPoint = Vector2.new(0.5, 0)
		local tileSize = tile.AbsoluteSize
		if tileSize.X <= 0 then
			return
		end
		-- Screen pixels to a design pixel, as the clusters are drawn
		local unit = tileSize.X / WORLD_TILE_W
		local left = tile.AbsolutePosition.X + tileSize.X
		local right = column.AbsolutePosition.X
		local room = (right - left) / unit - 2 * INFORMATOR_CLEAR
		local scale = math.clamp(room / INFORMATOR_W, INFORMATOR_MIN_SCALE, 1)
		if math.abs((cluster:GetAttribute("Scale") or 1) - scale) > 1e-3 then
			UiBuild.setClusterScale(cluster, scale)
		end
		cluster.Position = UDim2.new(0, math.round((left + right) / 2 - gui.AbsolutePosition.X), WORLD_TOP, 0)
	end
	for _, watched in { tile, column, words } do
		watched:GetPropertyChangedSignal("AbsolutePosition"):Connect(follow)
		watched:GetPropertyChangedSignal("AbsoluteSize"):Connect(follow)
	end
	onLayout(follow)

	-- How far up a card goes to be out of sight: from where it stands to past
	-- the screen's top -- on a touch screen, a short drop instead
	local function outOfSight(): number
		if touchLayout then
			return math.ceil(TOUCH_INFORMATOR_DROP * cluster.AbsoluteSize.X / INFORMATOR_W)
		end
		return math.ceil(cluster.AbsolutePosition.Y + cluster.AbsoluteSize.Y - gui.AbsolutePosition.Y) + 4
	end

	--[=[
		A card: the portrait (a zombie's skull, a player's headshot), the name
		on the world bar's title line and the health bar ending where the
		world's does -- or, with armour (a teammate), the name, health and
		armour each a little slimmer, to keep to the same height. A group, so
		the whole of it fades as one.

		open(instant?) shows it, dropping in from the top as it fades in;
		`instant` puts it in place at once, for a card taking over from the
		other while that one is out. close(instant?) sends it back up as it
		fades out, and hides it, or hides it at once. Opened again on its way
		out, it comes straight back.
	]=]
	local function card(name: string, withArmour: boolean)
		local h = INFORMATOR_H
		local frame = Instance.new("CanvasGroup")
		frame.Name = name
		frame.BackgroundTransparency = 1
		frame.BorderSizePixel = 0
		frame.Visible = false
		frame.ZIndex = 2
		frame.GroupTransparency = 1
		UiBuild.place(frame, cluster, { x = 0, y = WORLD_TILE_Y, w = INFORMATOR_W, h = h })
		local rest = frame.Position

		local plate = UiBuild.slice(frame, { x = 0, y = 0, w = INFORMATOR_W, h = h }, "plate")
		plate.Name = "Plate"
		plate.ZIndex = 1
		plate.ImageTransparency = 0.06

		local portrait = UiBuild.slice(frame, { x = 10, y = 10, w = h - 20, h = h - 20 }, "well")
		portrait.Name = "Portrait"
		portrait.ZIndex = 3
		local icon = UiBuild.image(portrait, { x = (h - 20) / 2, y = (h - 20) / 2, w = h - 34, h = h - 34, ax = 0.5, ay = 0.5 }, "g_skull")
		icon.Name = "Icon"
		icon.ZIndex = 4
		icon.ImageColor3 = C.Bone

		-- Each row's top, height and text size
		local rows = if withArmour
			then {
				name = { y = 6, h = 26, size = 20 },
				health = { y = 34, h = 22, size = 15 },
				armour = { y = 60, h = 19, size = 13 },
			}
			else {
				name = { y = 12, h = 32, size = 22 },
				health = { y = 48, h = 26, size = 16 },
			}
		local left = h
		local width = INFORMATOR_W - left - 14
		local nameLabel = UiBuild.text(frame, { x = left, y = rows.name.y, w = width, h = rows.name.h }, {
			text = "",
			size = rows.name.size,
			font = F.Title,
			color = C.Title,
			align = "left",
			truncate = true,
			name = "Name",
			z = 4,
		})
		local healthBar = UiBuild.bar(frame, { x = left, y = rows.health.y, w = width, h = rows.health.h }, {
			colors = BAR.Health,
			trail = Color3.fromRGB(255, 226, 200),
			text = "",
			textSize = rows.health.size,
			name = "HealthBar",
		})
		local armourBar = nil
		if rows.armour then
			armourBar = UiBuild.bar(frame, { x = left, y = rows.armour.y, w = width, h = rows.armour.h }, {
				colors = BAR.Armour,
				text = "",
				textSize = rows.armour.size,
				name = "ArmourBar",
			})
		end

		local playing: { Tween } = {}
		local closing = false
		local function stop()
			for _, tween in playing do
				tween:Cancel()
			end
			table.clear(playing)
		end
		local function play(info: TweenInfo, goal): Tween
			local tween = TweenService:Create(frame, info, goal)
			table.insert(playing, tween)
			tween:Play()
			return tween
		end

		local view = {
			frame = frame,
			name = nameLabel,
			icon = icon,
			healthBar = healthBar,
			setHealth = UiKit.bindBar(healthBar),
			armourBar = armourBar,
			setArmour = armourBar and UiKit.bindBar(armourBar),
		}
		function view.isOpen(): boolean
			return frame.Visible and not closing
		end
		function view.open(instant: boolean?)
			if view.isOpen() then
				return
			end
			stop()
			closing = false
			if instant then
				frame.Position = rest
				frame.GroupTransparency = 0
			elseif not frame.Visible then
				frame.Position = rest - UDim2.fromOffset(0, outOfSight())
				frame.GroupTransparency = 1
			end
			frame.Visible = true
			if frame.Position ~= rest then
				play(INFORMATOR_IN, { Position = rest })
			end
			if frame.GroupTransparency > 0 then
				play(INFORMATOR_FADE_IN, { GroupTransparency = 0 })
			end
		end
		function view.close(instant: boolean?)
			if not frame.Visible or (closing and not instant) then
				return
			end
			stop()
			local function hide()
				closing = false
				frame.Visible = false
				frame.Position = rest
				frame.GroupTransparency = 1
			end
			if instant then
				hide()
				return
			end
			closing = true
			local tween = play(INFORMATOR_OUT, {
				Position = rest - UDim2.fromOffset(0, outOfSight()),
				GroupTransparency = 1,
			})
			tween.Completed:Once(function(state)
				if closing and state == Enum.PlaybackState.Completed then
					table.clear(playing)
					hide()
				end
			end)
		end
		return view
	end

	local informator = {
		Frame = cluster,
		Zombie = card("ForZombie", false),
		Player = card("ForPlayer", true),
	}
	UIController:Register("Informator", cluster)
	return informator
end

--------------------------------------------------------------------------------
-- The aiming dot
--------------------------------------------------------------------------------

-- The aim dot's screen: over every other of the game's -- the HUD, Satchel's
-- (120), the messages (1001) -- as in third person it is the mouse's pointer,
-- and went under the buttons it was on (the user, 11-12); under only the spawn
-- intro's black (10000), which puts it away anyway
local DOT_ORDER = 2000

local function buildDot()
	local gui = UiBuild.screen("AimDot", DOT_ORDER, true)
	gui.ScreenInsets = Enum.ScreenInsets.None
	local dot = Instance.new("Frame")
	dot.Name = "Dot"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromOffset(8, 8)
	dot.BackgroundColor3 = Color3.fromRGB(255, 246, 228)
	dot.BorderSizePixel = 0
	dot.Parent = gui
	UiBuild.corner(dot)
	local outline = Instance.new("UIStroke")
	outline.Color = C.Ink
	outline.Thickness = 1
	outline.Transparency = 0.35
	outline.Parent = dot
	UIController:Register("Dot", dot)
	return dot
end

--------------------------------------------------------------------------------

local building = false
local waiting: { thread } = {}

local function build()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	removeLegacy(playerGui)

	-- Built in the layout the input has now (the header): a touch screen's, or
	-- a computer's
	touchLayout = isTouchOnly()

	local gui = UiBuild.screen("GameHud", 10, true)
	-- The bottom line the corner cards stand on, level with the hotbar
	watchBaseline(gui)
	local bottom = buildBottom(gui)
	local world = buildWorld(gui)
	local informator = buildInformator(gui, world)
	local wallet = buildWallet(gui)
	local player = buildPlayer(gui)
	-- Health and armour are the player card's now; the controllers that fill
	-- them (HealthController, ArmourController) still call them on Bottom
	bottom.setHealth = player.setHealth
	bottom.resetHealth = player.resetHealth
	bottom.setArmour = player.setArmour
	bottom.showVitals = player.show
	local shopButton = buildShopButton(gui, wallet)
	local built = {
		Gui = gui,
		World = world,
		Waiting = buildWaiting(gui),
		Wallet = wallet,
		ShopButton = shopButton,
		BarracksButton = buildBarracksButton(gui, shopButton),
		Base = buildBase(gui, wallet),
		Bottom = bottom,
		Player = player,
		Informator = informator,
		Dot = buildDot(),
	}

	-- The messages, over everything else (the upgrade tree included): the
	-- toasts move into a screen of their own, laid out as this one is
	local messages = UiBuild.screen("Notifications", 1001, true)
	local holder = UiBuild.cluster(messages, "Messages", Vector2.new(660, 380), Vector2.new(0.5, 1), bottom.Frame.Position)
	local function follow()
		holder.Position = bottom.Frame.Position
	end
	bottom.Frame:GetPropertyChangedSignal("Position"):Connect(follow)
	follow()
	UiBuild.list(holder, Enum.FillDirection.Vertical, 8, { v = Enum.VerticalAlignment.Bottom })
	-- Keeps the messages where they were: above the barrel filling, while it
	-- shows (health and armour are the player card's, in the corner)
	local actionsSpacer = UiBuild.box(holder, { x = 0, y = 0, w = 660, h = 58 }, "ActionsSpacer")
	actionsSpacer.LayoutOrder = 2
	local function mirror()
		actionsSpacer.Visible = bottom.Actions.Visible
	end
	bottom.Actions:GetPropertyChangedSignal("Visible"):Connect(mirror)
	mirror()
	bottom.Toasts.Parent = holder
	bottom.Toasts.LayoutOrder = 1
	built.Toasts = buildToasts(bottom)

	-- Laid out again as the input changes (a tablet's keyboard put on or taken
	-- off), and a touch screen's top row again as the top bar moves
	UserInputService.LastInputTypeChanged:Connect(function()
		if isTouchOnly() ~= touchLayout then
			relayout()
		end
	end)
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(relayout)

	UiKit.animate(gui)
	return built
end

--[=[
	The HUD, built the first time it is asked for. Every controller asks in
	its onStart, and those run side by side: one builds it, the rest wait for
	that one rather than building a second.
]=]
function GameHud.get()
	if views then
		return views
	end
	if building then
		table.insert(waiting, coroutine.running())
		return coroutine.yield()
	end
	building = true
	local ok, result = pcall(build)
	building = false
	if ok then
		views = result
	else
		warn("[GameHud] could not build the HUD: " .. tostring(result))
	end
	local threads = waiting
	waiting = {}
	for _, thread in threads do
		task.spawn(thread, views)
	end
	return views
end

-- The HUD if it has been built, without building it
function GameHud.peek()
	return views
end

return GameHud
