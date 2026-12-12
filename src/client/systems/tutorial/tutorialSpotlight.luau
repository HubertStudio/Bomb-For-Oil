--!nonstrict

--[=[
	A spotlight on one thing on screen: the rest of the screen dimmed, a hole
	cut where the thing is, breathing, with rings rippling out of it and an
	arrow bobbing over it saying what to press. The tutorial's bomb slot
	(TutorialController), but anything on screen will do -- the aim dot too,
	in a round hole of its own.

	The dark is one frame the size of the hole with a stroke so wide it covers
	the whole screen round it, so the hole is the frame itself, rounded by its
	corner. None of it takes a click -- what is under the hole can still be
	pressed. It sits over the screen the thing is on -- at least over Satchel's
	hotbar (DisplayOrder 120) -- so the rest of that screen is dimmed with
	everything else, and keeps other screens of its own over itself: the
	tutorial's panel, so the words on it stay readable.

	  tutorialSpotlight.show(find, hint, options)
	      find() -> the GuiObject to light up, or nil while there is none;
	      looked for every frame
	      hint(thing) -> the words over it
	      options.above -> the ScreenGuis kept over the dark while it is up
	      options.round -> for a round hole at least this many pixels across,
	      round the thing's middle, rather than a box round the thing
	      options.dim() -> whether the rest of the screen is dimmed now: when
	      not, the dark fades away and the rest -- the hole's rim, the rings,
	      the arrow and the words -- is left; always, without it
	      options.below -> the arrow under the thing pointing up at it, and
	      the words under the arrow: for a thing at the top of the screen
	  tutorialSpotlight.hide()   fades it all away
	  tutorialSpotlight.isLit() -> whether it is up on something now
	  tutorialSpotlight.onScreen(object) -> whether `object` can be seen
]=]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local LocalPlayer = Players.LocalPlayer

-- Over Satchel's hotbar (120), so the rest of it is dimmed too
local DISPLAY_ORDER = 125
-- Drawn every frame once all it may follow has moved: the camera, and the aim
-- dot after it (DotController, 1002)
local BIND = "TutorialSpotlight"
local BIND_PRIORITY = Enum.RenderPriority.Last.Value
-- How see-through the dark is: 1 would be not there at all
local DIM = 0.35
-- How fast it all fades in and out: the share of the way covered a second
local FADE_SPEED = 7
-- The hole: this many pixels of room round the thing, breathing this many
-- wider and back this many times a second, with corners this round
local PAD = 8
local BREATHE = 5
local BREATHE_SPEED = 1.2
local CORNER = 14
-- Its rim, glowing gold, brighter and dimmer with the breath
local RIM_COLOR = Color3.fromRGB(255, 214, 102)
local RIM_THICKNESS = 3
-- A ring rippling out of the hole every RING_EVERY seconds, growing this many
-- pixels out each way as it fades; this many out at once
local RING_EVERY = 1.2
local RING_GROW = 34
local RINGS = 2
-- The arrow over it, this far above the hole, bobbing this far this often,
-- and the words over the arrow
local ARROW_GAP = 10
local BOB = 8
local BOB_SPEED = 2.4
local ARROW_SIZE = 34
local HINT_SIZE = 28
-- The words kept this many pixels in from the screen's sides, for a thing
-- against one
local HINT_EDGE = 12

local tutorialSpotlight = {
	DISPLAY_ORDER = DISPLAY_ORDER,
}

local gui: ScreenGui? = nil
local hole: Frame
local dark: UIStroke
local rim: UIStroke
local rings: { { frame: Frame, stroke: UIStroke } } = {}
local arrow: TextLabel
local hint: TextLabel
-- The hole's, its rim's and the rings' corners: a box's, or round
local corners: { UICorner } = {}

local find: (() -> GuiObject?)? = nil
local hintText: ((GuiObject) -> string?)? = nil
local target: GuiObject? = nil
-- How wide a round hole is at least, or nil for a box round the thing
local round: number? = nil
-- Whether the arrow is under the thing, pointing up, rather than over it --
-- asked for (below), or turned under for want of room over it (flipped)
local below = false
local flipped = false
-- The words last fitted to the screen's width, and that width
local fittedText: string? = nil
local fittedWidth = 0
-- The smallest the words shrink to, to fit
local HINT_MIN = 14
-- Whether the rest of the screen is to be dimmed, asked every frame (always,
-- when nil), and how far the dark is in, 0 to 1
local dim: (() -> boolean)? = nil
local darkness = 1
-- The screens kept over the dark, and the DisplayOrder each had before
local above: { LayerCollector } = {}
local aboveOrders: { [LayerCollector]: number } = {}
-- How far faded in, 0 to 1, and how far it is going
local shown = 0
local goal = 0
local bound = false
-- Whether what it is on was on screen to light, last frame
local litNow = false

local function corner(parent: Instance, radius: number)
	local uiCorner = Instance.new("UICorner")
	uiCorner.CornerRadius = UDim.new(0, radius)
	uiCorner.Parent = parent
	table.insert(corners, uiCorner)
end

local function blankFrame(name: string): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Active = false
	return frame
end

local function label(name: string, size: number): TextLabel
	local text = Instance.new("TextLabel")
	text.Name = name
	text.AnchorPoint = Vector2.new(0.5, 1)
	text.Size = UDim2.fromOffset(400, size + 8)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.GothamBlack
	text.TextSize = size
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextStrokeColor3 = Color3.new(0, 0, 0)
	text.Active = false
	text.ZIndex = 3
	return text
end

-- Made the first time it is shown
local function build()
	local screen = Instance.new("ScreenGui")
	screen.Name = "TutorialSpotlight"
	screen.DisplayOrder = DISPLAY_ORDER
	screen.IgnoreGuiInset = true
	screen.ResetOnSpawn = false
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.Enabled = false

	-- The hole, and the dark all round it: its stroke, as wide as the screen
	hole = blankFrame("Hole")
	corner(hole, CORNER)
	dark = Instance.new("UIStroke")
	dark.Color = Color3.new(0, 0, 0)
	dark.LineJoinMode = Enum.LineJoinMode.Round
	dark.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	dark.Parent = hole
	hole.Parent = screen

	-- Its gold rim, just inside the dark
	local rimFrame = blankFrame("Rim")
	rimFrame.Size = UDim2.fromScale(1, 1)
	rimFrame.Position = UDim2.fromScale(0.5, 0.5)
	corner(rimFrame, CORNER)
	rim = Instance.new("UIStroke")
	rim.Color = RIM_COLOR
	rim.Thickness = RIM_THICKNESS
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Parent = rimFrame
	rimFrame.Parent = hole

	-- Over the dark, as are the arrow and the words
	for index = 1, RINGS do
		local frame = blankFrame("Ring" .. index)
		frame.ZIndex = 2
		corner(frame, CORNER)
		local stroke = Instance.new("UIStroke")
		stroke.Color = RIM_COLOR
		stroke.Thickness = RIM_THICKNESS
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = frame
		frame.Parent = screen
		rings[index] = { frame = frame, stroke = stroke }
	end

	arrow = label("Arrow", ARROW_SIZE)
	arrow.Text = "▼"
	arrow.TextColor3 = RIM_COLOR
	arrow.Parent = screen

	hint = label("Hint", HINT_SIZE)
	hint.Parent = screen

	screen.Parent = LocalPlayer:WaitForChild("PlayerGui")
	gui = screen
end

-- Whether `object` can be seen: it and everything it is in showing
local function onScreen(object: GuiObject): boolean
	if object.AbsoluteSize.X <= 0 or object.AbsoluteSize.Y <= 0 then
		return false
	end
	local at: Instance? = object
	while at and not at:IsA("LayerCollector") do
		if at:IsA("GuiObject") and not at.Visible then
			return false
		end
		at = at.Parent
	end
	return at ~= nil and at:IsA("LayerCollector") and at.Enabled and at:IsDescendantOf(LocalPlayer)
end
tutorialSpotlight.onScreen = onScreen

--[=[
	Where `object`'s middle and size are, in this screen's own offsets.
	AbsolutePosition is measured from under the top bar on every screen, even
	one that ignores the inset (as this one and Satchel's both do), so it is
	taken from this screen's own AbsolutePosition rather than worked out from
	the inset -- which also holds for a notch, or any other safe area.
]=]
local function screenBox(object: GuiObject): (Vector2, Vector2)
	local position = object.AbsolutePosition - (gui :: ScreenGui).AbsolutePosition
	return position + object.AbsoluteSize / 2, object.AbsoluteSize
end

-- The screens kept over the dark put back where they were
local function lower()
	for screen, order in aboveOrders do
		if screen:IsA("ScreenGui") then
			screen.DisplayOrder = order
		end
	end
	table.clear(aboveOrders)
end

--[=[
	Over the screen `object` is on, so the rest of that screen is dimmed and
	the rings and the arrow are not drawn under it -- never under Satchel's
	hotbar, though -- and the screens kept over the dark over this one. That
	screen counted at its own order, should it be one kept over the dark
	itself, not climbing over the order it was raised to here every frame.
]=]
local function layerOver(object: GuiObject)
	local screen = object:FindFirstAncestorWhichIsA("ScreenGui")
	local under = if screen then aboveOrders[screen] or screen.DisplayOrder else nil
	local order = math.max(DISPLAY_ORDER, if under then under + 1 else 0)
	local own = gui :: ScreenGui
	if own.DisplayOrder ~= order then
		own.DisplayOrder = order
	end
	for _, kept in above do
		if kept:IsA("ScreenGui") and kept.Parent then
			if aboveOrders[kept] == nil then
				aboveOrders[kept] = kept.DisplayOrder
			end
			local raised = math.max(aboveOrders[kept], order + 1)
			if kept.DisplayOrder ~= raised then
				kept.DisplayOrder = raised
			end
		end
	end
end

local function step(dt: number)
	local now = os.clock()
	-- Looked for every frame; once hidden, the last one is kept while it fades
	if find then
		target = find()
	end
	local lit = target ~= nil and target.Parent ~= nil and onScreen(target)
	litNow = lit
	local screen = gui :: ScreenGui

	-- Fades in on something to light, out with nothing (or once hidden)
	local wanted = if lit then goal else 0
	shown += (wanted - shown) * math.min(dt * FADE_SPEED, 1)
	if wanted == 0 and shown < 0.01 then
		-- Faded away: put by till there is something to light again, or for
		-- good once hidden
		shown = 0
		screen.Enabled = false
		lower()
		if goal == 0 then
			above = {}
			litNow = false
			RunService:UnbindFromRenderStep(BIND)
			bound = false
		end
		return
	end
	if not screen.Enabled then
		screen.Enabled = true
	end

	-- The dark in or out, faded rather than switched
	local dimmed = if dim then dim() else true
	darkness += ((if dimmed then 1 else 0) - darkness) * math.min(dt * FADE_SPEED, 1)

	if not lit then
		-- Kept where it last was while it fades
		dark.Transparency = 1 - (1 - DIM) * shown * darkness
		rim.Transparency = 1 - shown
		for _, ring in rings do
			ring.stroke.Transparency = 1
		end
		arrow.TextTransparency = 1 - shown
		hint.TextTransparency = 1 - shown
		hint.TextStrokeTransparency = 1 - shown * 0.6
		return
	end

	local lighting = target :: GuiObject
	layerOver(lighting)
	local centre, size = screenBox(lighting)
	local viewport = (workspace.CurrentCamera :: Camera).ViewportSize

	-- The hole, breathing: round the thing, or a circle round its middle
	local breath = (math.sin(now * BREATHE_SPEED * math.pi * 2) + 1) / 2
	local padding = PAD + BREATHE * breath
	local holeSize = size + Vector2.new(padding, padding) * 2
	if round then
		local across = math.max(round, size.X, size.Y) + padding * 2
		holeSize = Vector2.new(across, across)
	end
	hole.Position = UDim2.fromOffset(centre.X, centre.Y)
	hole.Size = UDim2.fromOffset(holeSize.X, holeSize.Y)
	-- Wide enough to reach every corner of the screen from anywhere on it
	local reach = math.max(viewport.X, viewport.Y) * 2
	if dark.Thickness ~= reach then
		dark.Thickness = reach
	end
	dark.Transparency = 1 - (1 - DIM) * shown * darkness
	rim.Transparency = 1 - shown * (0.55 + 0.45 * breath)

	-- Rings rippling out of it, fading as they go
	for index, ring in rings do
		local phase = (now / RING_EVERY + (index - 1) / RINGS) % 1
		local grow = RING_GROW * phase
		ring.frame.Position = hole.Position
		ring.frame.Size = UDim2.fromOffset(holeSize.X + grow * 2, holeSize.Y + grow * 2)
		ring.stroke.Transparency = 1 - shown * (1 - phase) * 0.9
	end

	-- The arrow over it, bobbing, and the words over the arrow -- or both under
	-- it, the arrow pointing up (below). The words kept on the screen, for a
	-- thing against its side.
	local bob = BOB * (math.sin(now * BOB_SPEED * math.pi * 2) + 1) / 2
	local words = hintText and hintText(lighting) or ""
	-- The words shrunk to fit a narrow screen -- a phone's -- rather than
	-- running off it (the user, 12-10, on a phone: "the text is also covered")
	if words ~= fittedText or viewport.X ~= fittedWidth then
		fittedText, fittedWidth = words, viewport.X
		hint.Text = words
		hint.TextSize = HINT_SIZE
		while hint.TextBounds.X > viewport.X - HINT_EDGE * 2 and hint.TextSize > HINT_MIN do
			hint.TextSize -= 2
		end
	end
	local halfWords = hint.TextBounds.X / 2
	local wordsX =
		math.clamp(centre.X, halfWords + HINT_EDGE, math.max(viewport.X - halfWords - HINT_EDGE, halfWords + HINT_EDGE))
	-- Over it, unless the words would go up under the top bar's band (the
	-- map's title, Roblox's buttons): then under it, for this frame
	local under = below
	if not under then
		local wordsTop = centre.Y - holeSize.Y / 2 - ARROW_GAP - ARROW_SIZE - hint.AbsoluteSize.Y
		under = wordsTop < GuiService:GetGuiInset().Y
	end
	if under ~= flipped then
		flipped = under
		local anchor = if under then Vector2.new(0.5, 0) else Vector2.new(0.5, 1)
		arrow.AnchorPoint, hint.AnchorPoint = anchor, anchor
		arrow.Text = if under then "▲" else "▼"
	end
	if under then
		local top = centre.Y + holeSize.Y / 2 + ARROW_GAP + bob
		arrow.Position = UDim2.fromOffset(centre.X, top)
		hint.Position = UDim2.fromOffset(wordsX, top + ARROW_SIZE)
	else
		local top = centre.Y - holeSize.Y / 2 - ARROW_GAP - bob
		arrow.Position = UDim2.fromOffset(centre.X, top)
		hint.Position = UDim2.fromOffset(wordsX, top - ARROW_SIZE)
	end
	arrow.TextTransparency = 1 - shown
	hint.TextTransparency = 1 - shown
	hint.TextStrokeTransparency = 1 - shown * 0.6
end

-- Lights up what `findTarget` finds, with `getHint`'s words over it -- and,
-- by `options`, the screens kept over the dark, a round hole, and when the
-- rest of the screen is dimmed (see the top)
function tutorialSpotlight.show(
	findTarget: () -> GuiObject?,
	getHint: ((GuiObject) -> string?)?,
	options: {
		above: { LayerCollector }?,
		round: number?,
		dim: (() -> boolean)?,
		below: boolean?,
	}?
)
	if not gui then
		build()
	end
	local given = options or {}
	find, hintText = findTarget, getHint
	-- Something new to light: not left on the last one
	target = nil
	lower()
	above = given.above or {}
	round = given.round
	dim = given.dim
	-- The arrow and the words over the thing, hanging from their feet, or
	-- under it, from their tops, the arrow turned up
	below = given.below == true
	flipped = below
	local anchor = if below then Vector2.new(0.5, 0) else Vector2.new(0.5, 1)
	arrow.AnchorPoint, hint.AnchorPoint = anchor, anchor
	arrow.Text = if below then "▲" else "▼"
	-- Up from nothing: the dark starts where it is to be, rather than fading
	if shown < 0.01 then
		darkness = if dim and not dim() then 0 else 1
	end
	local radius = if round then UDim.new(0.5, 0) else UDim.new(0, CORNER)
	for _, uiCorner in corners do
		uiCorner.CornerRadius = radius
	end
	goal = 1
	if not bound then
		bound = true
		RunService:BindToRenderStep(BIND, BIND_PRIORITY, step)
	end
end

-- Fades it all away
function tutorialSpotlight.hide()
	goal = 0
	find = nil
end

-- Whether it is up on something right now: shown, not going, and what it is
-- on there on screen to light
function tutorialSpotlight.isLit(): boolean
	return goal == 1 and litNow
end

return tutorialSpotlight
