--!nonstrict

--[=[
	The tutorial's aim guide, drawn on the screen over the fences' blueprints
	on the grid -- tutorialBuildSpot draws it every frame it is up:

	  A RETICLE, four gold corners round the blueprint to build: breathing
	  while the aim is off it, and snapping in tight round it, gone green, the
	  moment the aim locks on -- red, should something stand in the way there.

	  DOTS flowing over to it from the aim, an arrowhead at their end, while
	  the aim is off it: in first person, which way to turn; in third, where
	  to take the mouse.

	  CHEVRONS flowing along the line a drag is to go, from where it is to
	  where it ends.

	  WORDS popping up from a square as a fence lands on it (pop) -- NICE!,
	  2/3, WALL BUILT! -- in the HUD's title gold.

	In the HUD's colours and ink outline (UiDraw), in pixels on the whole
	screen, as big as the HUD draws itself there (scale). Kept to real time,
	the world in slow motion or not. Every point it is given is in the
	camera's view's pixels (WorldToViewportPoint, the mouse), drawn where that
	is on its own screen (viewportOrigin) -- not the same, on a phone with a
	notch.

	  tutorialBuildAim.draw(min, max, locked, blocked, aim, from, to)
	      a frame of it: the reticle round the screen box min..max, locked on
	      or not (blocked: something in the way there); the dots from the aim
	      at `aim`, nil for none; the chevrons from `from` to `to`, nil for
	      none
	  tutorialBuildAim.hide()               all of it but words still popping
	  tutorialBuildAim.pop(text, at, big)   `text` popping up from `at`
	  tutorialBuildAim.scale()              screen pixels to one of the HUD's
	                                        design pixels
]=]

local TweenService = game:GetService("TweenService")

local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local viewportOrigin = shared("viewportOrigin")

local C = UiDraw.Colors
local F = UiDraw.Fonts

-- Over the HUD (GameHud's screen is 10), under the gesture by it
-- (tutorialGesture: 20) and the tutorial's panel (1000)
local DISPLAY_ORDER = 19

local GOLD = C.Gold
local LOCKED = C.Green
local BLOCKED = C.Red
-- The dots: the wallet's amounts' cream
local DOT_COLOR = Color3.fromRGB(252, 236, 200)

-- Every size below is in the HUD's design pixels (scale).
--
-- The reticle: PAD out from the blueprint's box, never less than MIN_HALF
-- from its middle; its corners' arms ARM_SHARE of its shorter side, kept
-- between ARM_MIN and ARM_MAX, ARM_THICK thick and outlined OUTLINE in ink.
-- Breathing out by BREATHE_BY every BREATHE seconds while the aim is off it;
-- snapping in from LOCK_FROM times its size over LOCK_TIME as it locks on.
local PAD = 8
local MIN_HALF = 22
local ARM_SHARE = 0.3
local ARM_MIN, ARM_MAX = 10, 30
local ARM_THICK = 5
local OUTLINE = 2
local BREATHE_BY = 6
local BREATHE = 0.9
local LOCK_FROM = 1.7
local LOCK_TIME = 0.3

-- The dots: DOTS of them, from DOTS_FROM off the aim to DOTS_SHORT short of
-- the reticle, growing from the first of DOT_SIZES to the second along the
-- way (and in from nothing over DOTS_GROW of it), outlined DOT_OUTLINE, bowed
-- out by DOTS_BOW of their length, flowing DOTS_FLOW of the way a second; not
-- drawn shorter than DOTS_MIN. Their arrowhead is a chevron.
local DOTS = 8
local DOTS_FROM = 26
local DOTS_SHORT = 6
local DOT_SIZES = { 6, 11 }
local DOTS_GROW = 0.12
local DOT_OUTLINE = 1.5
local DOTS_BOW = 0.16
local DOTS_FLOW = 0.9
local DOTS_MIN = 60

-- The chevrons: arms CHEVRON_ARM long and CHEVRON_THICK thick, CHEVRON_SPREAD
-- degrees off straight back, CHEVRON_GAP apart, flowing on CHEVRON_SPEED a
-- second and growing in and out over CHEVRON_FADE at the line's two ends; at
-- most CHEVRONS of them
local CHEVRON_ARM = 13
local CHEVRON_THICK = 5
local CHEVRON_SPREAD = 42
local CHEVRON_GAP = 30
local CHEVRON_SPEED = 70
local CHEVRON_FADE = 24
local CHEVRONS = 24

-- The words: in a box this big at this size -- the bigger ones for `big` --
-- popping in, rising POP_RISE over POP_TIME and fading over its last POP_FADE
local POP_DESIGN = Vector2.new(300, 64)
local POP_BIG_DESIGN = Vector2.new(480, 88)
local POP_SIZE = 36
local POP_BIG_SIZE = 52
local POP_OUTLINE = 3
local POP_RISE = 70
local POP_TIME = 1.3
local POP_FADE = 0.45
local POP_IN = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local POP_UP = TweenInfo.new(POP_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local POP_OUT = TweenInfo.new(POP_FADE, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

local tutorialBuildAim = {}

local gui: ScreenGui? = nil
-- The reticle's four corners, each an L turned to its corner ({ holder, bars }),
-- their gold, and the arm and scale they were laid out for
local corners = {}
local cornerFills = {}
local cornerArm, cornerScale = 0, 0
-- The dots ({ frame, stroke }) and their arrowhead; the chevrons made so far
-- and how many are out
local dots = {}
local head = nil
local chevrons = {}
local chevronsOut = 0
-- Whether it is locked on, and since when; the reticle's colour; how far the
-- dots and the chevrons have flowed; when it was last drawn; what is out
local locked = false
local lockedAt = -math.huge
local tint = GOLD
local dotsFlow = 0
local chevronFlow = 0
local drawnAt = os.clock()
local drawn = false
local dotsOut = false

function tutorialBuildAim.scale(): number
	local camera = workspace.CurrentCamera
	local size = if camera then camera.ViewportSize else UiBuild.CANVAS
	return math.min(size.X / UiBuild.CANVAS.X, size.Y / UiBuild.CANVAS.Y) * UiBuild.boost()
end

-- ── the pieces ───────────────────────────────────────────────────────

-- Somewhere for pieces to be laid out from: a point, nothing itself, whose
-- children turn with it (Rotation) and grow with it (its UIScale)
local function newHolder(name: string): (Frame, UIScale)
	local holder = Instance.new("Frame")
	holder.Name = name
	holder.BackgroundTransparency = 1
	holder.BorderSizePixel = 0
	holder.Size = UDim2.fromOffset(0, 0)
	holder.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = holder
	holder.Parent = gui
	return holder, scale
end

-- A bar with rounded ends, in `color`, outlined in ink by a bigger one behind
-- it -- behind every fill in its holder, so where two bars meet no outline
-- crosses either
local function newBar(parent: Instance, color: Color3)
	local ink = Instance.new("Frame")
	ink.Name = "Ink"
	ink.AnchorPoint = Vector2.new(0.5, 0.5)
	ink.BackgroundColor3 = C.Ink
	ink.BorderSizePixel = 0
	ink.ZIndex = 1
	UiBuild.corner(ink)
	local fill = ink:Clone()
	fill.Name = "Fill"
	fill.BackgroundColor3 = color
	fill.ZIndex = 2
	ink.Parent = parent
	fill.Parent = parent
	return { ink = ink, fill = fill }
end

-- `bar` from `a` to `b`, in pixels from its holder, `thick` across and
-- outlined `outline` round
local function layBar(bar, a: Vector2, b: Vector2, thick: number, outline: number)
	local span = b - a
	local middle = (a + b) / 2
	local angle = math.deg(math.atan2(span.Y, span.X))
	local length = span.Magnitude + thick
	bar.fill.Position = UDim2.fromOffset(middle.X, middle.Y)
	bar.fill.Size = UDim2.fromOffset(length, thick)
	bar.fill.Rotation = angle
	bar.ink.Position = bar.fill.Position
	bar.ink.Size = UDim2.fromOffset(length + outline * 2, thick + outline * 2)
	bar.ink.Rotation = angle
end

-- A chevron, >, its tip on its holder, in `color`
local function newChevron(color: Color3)
	local holder, scale = newHolder("Chevron")
	return { holder = holder, scale = scale, bars = { newBar(holder, color), newBar(holder, color) }, laidFor = 0 }
end

-- A chevron at `at`, pointing `angle` degrees round from right, grown to
-- `size` of itself; laid out again only for a new scale `k`
local function placeChevron(chevron, at: Vector2, angle: number, size: number, k: number)
	if chevron.laidFor ~= k then
		chevron.laidFor = k
		local spread = math.rad(CHEVRON_SPREAD)
		local back = Vector2.new(-math.cos(spread), math.sin(spread)) * (CHEVRON_ARM * k)
		layBar(chevron.bars[1], Vector2.zero, back, CHEVRON_THICK * k, OUTLINE * k)
		layBar(chevron.bars[2], Vector2.zero, Vector2.new(back.X, -back.Y), CHEVRON_THICK * k, OUTLINE * k)
	end
	chevron.holder.Position = UDim2.fromOffset(at.X, at.Y)
	chevron.holder.Rotation = angle
	chevron.scale.Scale = size
	chevron.holder.Visible = true
end

local function build()
	local screen = UiBuild.screen("TutorialBuildAim", DISPLAY_ORDER, true)
	-- The whole screen, so a pixel here is the screen's own (the camera's
	-- viewport, the mouse)
	screen.ScreenInsets = Enum.ScreenInsets.None
	gui = screen

	-- The corners: an L along right and down from the top left one, turned a
	-- quarter more for each one round
	for index, turn in { 0, 90, 180, 270 } do
		local holder = newHolder("Corner")
		holder.Rotation = turn
		local across, down = newBar(holder, GOLD), newBar(holder, GOLD)
		corners[index] = { holder = holder, bars = { across, down } }
		table.insert(cornerFills, across.fill)
		table.insert(cornerFills, down.fill)
	end

	for index = 1, DOTS do
		local dot = Instance.new("Frame")
		dot.Name = "Dot"
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.BackgroundColor3 = DOT_COLOR
		dot.BorderSizePixel = 0
		dot.Visible = false
		UiBuild.corner(dot)
		local stroke = Instance.new("UIStroke")
		stroke.Color = C.Ink
		stroke.Parent = dot
		dot.Parent = screen
		dots[index] = { frame = dot, stroke = stroke }
	end
	head = newChevron(DOT_COLOR)
end

-- ── the reticle ──────────────────────────────────────────────────────

-- The corners' arms `arm` long, for the scale `k`
local function layCorners(arm: number, k: number)
	if math.abs(arm - cornerArm) < 0.5 and k == cornerScale then
		return
	end
	cornerArm, cornerScale = arm, k
	local thick, outline = ARM_THICK * k, OUTLINE * k
	for _, corner in corners do
		layBar(corner.bars[1], Vector2.zero, Vector2.new(arm, 0), thick, outline)
		layBar(corner.bars[2], Vector2.zero, Vector2.new(0, arm), thick, outline)
	end
end

local function placeCorner(index: number, x: number, y: number)
	local holder = corners[index].holder
	holder.Position = UDim2.fromOffset(x, y)
	holder.Visible = true
end

-- ── the dots ─────────────────────────────────────────────────────────

local function hideDots()
	if not dotsOut then
		return
	end
	dotsOut = false
	for _, dot in dots do
		dot.frame.Visible = false
	end
	head.holder.Visible = false
end

local function bezier(a: Vector2, control: Vector2, b: Vector2, t: number): Vector2
	local u = 1 - t
	return a * (u * u) + control * (2 * u * t) + b * (t * t)
end

-- From the aim at `aim` over to the reticle round `centre`, `half` its size
local function drawDots(aim: Vector2, centre: Vector2, half: Vector2, k: number, dt: number)
	local span = centre - aim
	local distance = span.Magnitude
	if distance < 1 then
		hideDots()
		return
	end
	local way = span / distance
	-- How far back from the middle the reticle's box meets the line in
	local toEdge = math.min(
		if math.abs(way.X) > 1e-4 then half.X / math.abs(way.X) else math.huge,
		if math.abs(way.Y) > 1e-4 then half.Y / math.abs(way.Y) else math.huge
	)
	local startAt = aim + way * (DOTS_FROM * k)
	local endAt = centre - way * (toEdge + DOTS_SHORT * k)
	local length = (endAt - startAt):Dot(way)
	if length < DOTS_MIN * k then
		hideDots()
		return
	end

	-- Bowed up the screen, so it reads as a throw over rather than a line
	local normal = Vector2.new(-way.Y, way.X)
	if normal.Y > 0 then
		normal = -normal
	end
	local control = (startAt + endAt) / 2 + normal * (length * DOTS_BOW)

	dotsFlow = (dotsFlow + dt * DOTS_FLOW) % 1
	local outline = math.max(1, DOT_OUTLINE * k)
	for index, dot in dots do
		local t = ((index - 1) + dotsFlow) / DOTS
		local at = bezier(startAt, control, endAt, t)
		local size = (DOT_SIZES[1] + (DOT_SIZES[2] - DOT_SIZES[1]) * t) * k * math.min(1, t / DOTS_GROW)
		dot.frame.Position = UDim2.fromOffset(at.X, at.Y)
		dot.frame.Size = UDim2.fromOffset(size, size)
		dot.stroke.Thickness = outline
		dot.frame.Visible = true
	end
	local tangent = endAt - control
	placeChevron(head, endAt, math.deg(math.atan2(tangent.Y, tangent.X)), 1, k)
	dotsOut = true
end

-- ── the chevrons ─────────────────────────────────────────────────────

-- Every chevron from the `from`th on out of sight
local function hideChevrons(from: number)
	for index = from, chevronsOut do
		chevrons[index].holder.Visible = false
	end
	chevronsOut = math.min(chevronsOut, from - 1)
end

local function drawChevrons(from: Vector2, to: Vector2, k: number, dt: number)
	local span = to - from
	local length = span.Magnitude
	local gap = CHEVRON_GAP * k
	if length < gap then
		hideChevrons(1)
		return
	end
	local way = span / length
	local angle = math.deg(math.atan2(way.Y, way.X))
	local fade = CHEVRON_FADE * k
	chevronFlow = (chevronFlow + dt * CHEVRON_SPEED * k) % gap

	local count = 0
	local along = chevronFlow
	while along <= length and count < CHEVRONS do
		count += 1
		local chevron = chevrons[count]
		if not chevron then
			chevron = newChevron(GOLD)
			chevrons[count] = chevron
		end
		local size = math.clamp(math.min(along, length - along) / fade, 0, 1)
		placeChevron(chevron, from + way * along, angle, size, k)
		along += gap
	end
	hideChevrons(count + 1)
	chevronsOut = count
end

-- ── the rest ─────────────────────────────────────────────────────────

function tutorialBuildAim.draw(
	min: Vector2,
	max: Vector2,
	isLocked: boolean,
	blocked: boolean,
	aim: Vector2?,
	from: Vector2?,
	to: Vector2?
)
	if not gui then
		build()
	end
	local now = os.clock()
	local dt = math.clamp(now - drawnAt, 0, 0.1)
	drawnAt = now
	drawn = true
	local k = tutorialBuildAim.scale()

	-- From the view's pixels to this screen's
	local origin = viewportOrigin(gui :: ScreenGui)
	min, max = min - origin, max - origin
	aim = if aim then aim - origin else nil
	from = if from then from - origin else nil
	to = if to then to - origin else nil

	if isLocked ~= locked then
		locked = isLocked
		if locked then
			lockedAt = now
		end
	end
	local color = if not locked then GOLD elseif blocked then BLOCKED else LOCKED
	if color ~= tint then
		tint = color
		for _, fill in cornerFills do
			fill.BackgroundColor3 = color
		end
	end

	-- Round the blueprint: breathing while the aim is off it, snapping in
	-- from bigger as it locks on
	local centre = (min + max) / 2
	local half = (max - min) / 2
	local pad = PAD * k
	if locked then
		local t = math.clamp((now - lockedAt) / LOCK_TIME, 0, 1)
		half *= 1 + (LOCK_FROM - 1) * (1 - t) ^ 3
	else
		pad += BREATHE_BY * k * (0.5 + 0.5 * math.sin(now * math.pi * 2 / BREATHE))
	end
	half = Vector2.new(math.max(half.X + pad, MIN_HALF * k), math.max(half.Y + pad, MIN_HALF * k))
	layCorners(math.clamp(math.min(half.X, half.Y) * 2 * ARM_SHARE, ARM_MIN * k, ARM_MAX * k), k)
	placeCorner(1, centre.X - half.X, centre.Y - half.Y)
	placeCorner(2, centre.X + half.X, centre.Y - half.Y)
	placeCorner(3, centre.X + half.X, centre.Y + half.Y)
	placeCorner(4, centre.X - half.X, centre.Y + half.Y)

	if aim then
		drawDots(aim, centre, half, k, dt)
	else
		hideDots()
	end
	if from and to then
		drawChevrons(from, to, k, dt)
	else
		hideChevrons(1)
	end
end

function tutorialBuildAim.hide()
	if not drawn then
		return
	end
	drawn = false
	locked = false
	for _, corner in corners do
		corner.holder.Visible = false
	end
	hideDots()
	hideChevrons(1)
end

function tutorialBuildAim.pop(text: string, at: Vector2, big: boolean?)
	if not gui then
		build()
	end
	local design = if big then POP_BIG_DESIGN else POP_DESIGN
	local k = tutorialBuildAim.scale()
	at -= viewportOrigin(gui :: ScreenGui)
	local cluster = UiBuild.cluster(gui, "Pop", design, Vector2.new(0.5, 1), UDim2.fromOffset(at.X, at.Y))
	-- Grown from small, in a frame of its own: the cluster itself stays its
	-- size, which its text is scaled by (UiPixelScale)
	local holder = UiBuild.box(cluster, UiBuild.fill(cluster), "Words")
	local grow = Instance.new("UIScale")
	grow.Scale = 0.2
	grow.Parent = holder
	local label = UiBuild.text(holder, UiBuild.fill(holder), {
		text = text,
		size = if big then POP_BIG_SIZE else POP_SIZE,
		color = GOLD,
		font = F.Title,
		outline = POP_OUTLINE,
		name = "Text",
		z = 5,
	})

	TweenService:Create(grow, POP_IN, { Scale = 1 }):Play()
	TweenService:Create(cluster, POP_UP, { Position = UDim2.fromOffset(at.X, at.Y - POP_RISE * k) }):Play()
	task.delay(POP_TIME - POP_FADE, function()
		if not cluster.Parent then
			return
		end
		for _, descendant in label:GetDescendants() do
			if descendant:IsA("TextLabel") then
				TweenService:Create(descendant, POP_OUT, { TextTransparency = 1 }):Play()
			elseif descendant:IsA("UIStroke") then
				TweenService:Create(descendant, POP_OUT, { Transparency = 1 }):Play()
			end
		end
	end)
	task.delay(POP_TIME, function()
		cluster:Destroy()
	end)
end

return tutorialBuildAim
