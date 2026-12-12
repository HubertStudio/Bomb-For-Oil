--!nonstrict

--[=[
	A gesture shown beside the middle of the screen, where the aim is, for the
	player to copy: a mouse, its left button clicked over and over ("Click"),
	held down on a prompt ("Hold"), or pressed, dragged across and let go
	("Drag"), or its right button held down to aim down the sights
	("AimDown") -- with the word for it beside it. With no mouse (a touch
	screen), a fingertip doing the same -- tapping, for the aim, as the aim
	button is tapped (TouchInputController). It keeps real time, as the rest
	of the interface does, in slow motion too.

	One small tile in the HUD's look (ReplicatedStorage.Shared.ui), as the
	wallet's are: the dark riveted frame, the little mouse at its left --
	cream, outlined in ink, the button pressed lit gold as it goes down, a
	gold ring and trail -- and the word right of it in the HUD's cream capitals.
	Laid out in design pixels like the rest of the HUD, so it scales with the
	screen, and popping in and out as the HUD's pieces do (UiTheme). The
	tutorial's panel says what to do; this only shows the hand doing it.

	  tutorialGesture.show(kind)   "Click", "Hold", "Drag" or "AimDown" -- or
	                               "Aim" (moved about, nothing pressed: AIM
	                               HERE), "Release"
	                               (held, then let go: LET GO) or "Resume" (a
	                               drag again: KEEP GOING); again with
	                               another, it changes over with a bump
	  tutorialGesture.at(point, above)
	                               pinned with its top middle on `point`, a
	                               place in the camera's view's pixels
	                               (viewportOrigin) -- its bottom middle,
	                               `above` -- under
	                               or over what it is about (tutorialBuildSpot
	                               moves it every frame); nil puts it back
	                               beside the middle of the screen. Back there
	                               by itself once it has popped away.
	  tutorialGesture.hide()       pops it away
	  tutorialGesture.isUp()       whether it is being shown
	  tutorialGesture.screen()     its ScreenGui, made if it is not yet: for
	                               the spotlight to keep over its dark
	  tutorialGesture.SIZE         its size, in design pixels
]=]

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local UiTheme = shared("UiTheme")
local viewportOrigin = shared("viewportOrigin")

local C = UiDraw.Colors

-- Over the HUD (GameHud's screen is 10), under the tutorial's panel (1000)
-- and the spotlight's dark (tutorialSpotlight)
local DISPLAY_ORDER = 20
-- The tile, in design pixels (the 1600 x 900 screen), as tall as the
-- wallet's, and where its middle sits: left of and below the middle of the
-- screen. Not to its right: the tutorial's panel stands there
-- (TutorialPanel, under the buttons' column), and the two met.
local DESIGN = Vector2.new(220, 54)
local OFFSET = Vector2.new(-170, 40)
-- The stage the mouse moves on, at the tile's left, and the word right of it,
-- in the middle of what is left (short or long, it sits even)
local STAGE = Vector2.new(80, 54)
local WORD_X, WORD_RIGHT, WORD_SIZE = 80, 14, 18
-- The mouse; how far down its buttons come; where it rests; the ink round it
-- and between its buttons; a fingertip with no mouse
local MOUSE_SIZE = Vector2.new(22, 32)
local BUTTONS_DOWN = 0.42
local REST = Vector2.new(42, 27)
local LINE = 2
local INNER_LINE = 1.5
local FINGER_SIZE = 20
-- How far a press pushes it down
local PRESS_DIP = 1.5
-- A click: one every CLICK_EVERY seconds, held down CLICK_DOWN of it
local CLICK_EVERY = 1.3
local CLICK_DOWN = 0.18
-- The ring a press sends out: growing RING_GROW as it fades, over RING_TIME
local RING_START = 8
local RING_GROW = 18
local RING_TIME = 0.6
-- A drag: pressed for DRAG_PRESS, across DRAG_DISTANCE over DRAG_MOVE, let go
-- for DRAG_RELEASE, and back to the start over DRAG_RETURN
local DRAG_PRESS = 0.3
local DRAG_MOVE = 1.3
local DRAG_RELEASE = 0.35
local DRAG_RETURN = 0.7
local DRAG_DISTANCE = 40
local TRAIL_H = 3
-- Aiming: swaying this far either way, there and back every AIM_SWAY_TIME
local AIM_SWAY = 12
local AIM_SWAY_TIME = 1.4
-- Letting go: held RELEASE_HOLD of every RELEASE_EVERY seconds, then up
local RELEASE_EVERY = 1.3
local RELEASE_HOLD = 0.75
-- A hold -- the left button on a prompt, the right to aim down the sights:
-- held HOLD_DOWN of every HOLD_EVERY seconds -- long, so it reads as a hold
-- and not a click -- a halo round it
-- meanwhile, grown HOLD_RING over HOLD_RING_IN as it goes down -- out past
-- the mouse's top right, the rest of it under the mouse -- and breathing from
-- full to HOLD_GLOW see-through every HOLD_BREATHE while it is held
local HOLD_EVERY = 2
local HOLD_DOWN = 1.5
local HOLD_RING = 16
local HOLD_RING_IN = 0.2
local HOLD_GLOW = 0.55
local HOLD_BREATHE = 0.5
-- Changing over while up: bumped out to this, and back
local BUMP = 1.12

-- The mouse cream, a little lighter at the top, as the HUD's cream is; gold
-- the same way, for what is pressed
local CREAM = ColorSequence.new(C.White, C.Title)
local LIT = ColorSequence.new(Color3.fromRGB(255, 226, 140), C.Gold)
-- The word: the wallet's amounts' cream
local WORD_COLOR = Color3.fromRGB(252, 236, 200)

local WORDS = {
	Click = { mouse = "CLICK", touch = "TAP" },
	Drag = { mouse = "HOLD & DRAG", touch = "HOLD & DRAG" },
	Aim = { mouse = "AIM HERE", touch = "AIM HERE" },
	Release = { mouse = "LET GO", touch = "LET GO" },
	-- A drag to take up again from where it was left off: shown as a drag
	Resume = { mouse = "KEEP GOING", touch = "KEEP GOING" },
	-- The right button held; on a touch screen, the aim button tapped
	AimDown = { mouse = "HOLD TO AIM", touch = "TAP AIM" },
	-- The left button held on a prompt; on a touch screen, a finger
	Hold = { mouse = "HOLD CLICK", touch = "HOLD" },
	-- Clicks, as Click, for the gun in the cutscene's fight (CutsceneClient) and the bomb's
	-- first throw (TutorialConfig's ThrowBomb) -- the user, 12-10
	Shoot = { mouse = "SHOOT", touch = "SHOOT" },
	Throw = { mouse = "THROW", touch = "THROW" },
}

-- Where it stands by itself: beside the middle of the screen
local HOME = UDim2.fromScale(0.5 + OFFSET.X / UiBuild.CANVAS.X, 0.5 + OFFSET.Y / UiBuild.CANVAS.Y)

local tutorialGesture = {}
tutorialGesture.SIZE = DESIGN

local gui: ScreenGui? = nil
local cluster: Frame
local card: ImageLabel
local pop: UIScale
local mouse: Frame
local leftShade: UIGradient
local rightShade: UIGradient
local finger: Frame
local fingerShade: UIGradient
local ring: Frame
local ringStroke: UIStroke
local trail: Frame
local word: Frame

-- What it is showing, how long since it started, whether it is up, and what
-- is drawn lit and said, as last set
local kind: string? = nil
local playing = 0
local up = false
local leftLit, rightLit, fingerLit = false, false, false
local said = ""
local connection: RBXScriptConnection? = nil
local popping: Tween? = nil

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- A point on the stage, in its design pixels, as a position on it
local function onStage(point: Vector2): UDim2
	return UDim2.fromScale(point.X / STAGE.X, point.Y / STAGE.Y)
end

-- A filled box, its colour shaded top to bottom by `shading`
local function solid(parent: Instance, name: string, rect, shading: ColorSequence): (Frame, UIGradient)
	local frame = UiBuild.box(parent, rect, name)
	frame.BackgroundColor3 = Color3.new(1, 1, 1)
	frame.BackgroundTransparency = 0
	local gradient = Instance.new("UIGradient")
	gradient.Color = shading
	gradient.Rotation = 90
	gradient.Parent = frame
	return frame, gradient
end

-- A plain filled box in ink
local function inked(parent: Instance, name: string, rect): Frame
	local frame = UiBuild.box(parent, rect, name)
	frame.BackgroundColor3 = C.Ink
	frame.BackgroundTransparency = 0
	return frame
end

-- Made the first time it is shown
local function build()
	local screen = UiBuild.screen("TutorialGesture", DISPLAY_ORDER, true)
	-- The whole screen, so a place pinned to (at) is the screen's own pixel
	screen.ScreenInsets = Enum.ScreenInsets.None
	cluster = UiBuild.cluster(screen, "Gesture", DESIGN, Vector2.new(0.5, 0.5), HOME)

	-- The tile, as the wallet's: popping in and out from its middle
	card = UiBuild.slice(
		cluster,
		{ x = DESIGN.X / 2, y = DESIGN.Y / 2, w = DESIGN.X, h = DESIGN.Y, ax = 0.5, ay = 0.5 },
		"frame_rivet"
	)
	card.Name = "Tile"
	card.ZIndex = 2
	card.Visible = false
	pop = Instance.new("UIScale")
	pop.Name = "Pop"
	pop.Scale = 0
	pop.Parent = card

	local stage = UiBuild.box(card, { x = 0, y = 0, w = STAGE.X, h = STAGE.Y }, "Stage")
	stage.ZIndex = 3

	-- The trail a drag leaves, and the ring a press sends out: under the mouse
	trail = solid(stage, "Trail", { x = 0, y = 0, w = 1, h = TRAIL_H, ay = 0.5 }, LIT)
	trail.ZIndex = 1
	UiBuild.corner(trail)

	ring = UiBuild.box(stage, { x = REST.X, y = REST.Y, w = RING_START, h = RING_START, ax = 0.5, ay = 0.5 }, "Ring")
	ring.ZIndex = 2
	UiBuild.corner(ring)
	ringStroke = UiBuild.stroke(ring, 2, C.Gold)

	-- The mouse: its body, rounded at both ends, each button lit through a
	-- clip of its top quarter on that side -- the same rounded shape under
	-- it, so the lit corner follows the body's -- the ink between the buttons
	-- and under them, and its wheel
	local rest = { x = REST.X, y = REST.Y, w = MOUSE_SIZE.X, h = MOUSE_SIZE.Y, ax = 0.5, ay = 0.5 }
	mouse = solid(stage, "Mouse", rest, CREAM)
	mouse.ZIndex = 3
	UiBuild.corner(mouse, UDim.new(0.5, 0))
	UiBuild.stroke(mouse, LINE, C.Ink)

	local buttonsH = MOUSE_SIZE.Y * BUTTONS_DOWN
	local function button(name: string, x: number): UIGradient
		local clip = UiBuild.box(mouse, { x = x, y = 0, w = MOUSE_SIZE.X / 2, h = buttonsH }, name)
		clip.ClipsDescendants = true
		clip.ZIndex = 1
		local fill, shade = solid(clip, "Fill", { x = -x, y = 0, w = MOUSE_SIZE.X, h = MOUSE_SIZE.Y }, CREAM)
		UiBuild.corner(fill, UDim.new(0.5, 0))
		return shade
	end
	leftShade = button("LeftButton", 0)
	rightShade = button("RightButton", MOUSE_SIZE.X / 2)

	local between = inked(mouse, "Between", { x = MOUSE_SIZE.X / 2, y = 0, w = INNER_LINE, h = buttonsH, ax = 0.5 })
	between.ZIndex = 2
	local under = inked(mouse, "Under", { x = 0, y = buttonsH - INNER_LINE / 2, w = MOUSE_SIZE.X, h = INNER_LINE })
	under.ZIndex = 2
	local wheel = inked(mouse, "Wheel", { x = MOUSE_SIZE.X / 2, y = MOUSE_SIZE.Y * 0.1, w = 3.5, h = 7, ax = 0.5 })
	wheel.ZIndex = 3
	UiBuild.corner(wheel, UDim.new(0.5, 0))

	-- With no mouse: a fingertip
	finger, fingerShade =
		solid(stage, "Finger", { x = REST.X, y = REST.Y, w = FINGER_SIZE, h = FINGER_SIZE, ax = 0.5, ay = 0.5 }, CREAM)
	finger.ZIndex = 3
	UiBuild.corner(finger)
	UiBuild.stroke(finger, LINE, C.Ink)

	-- The word, in the wallet's amounts' cream capitals
	word = UiBuild.text(card, { x = WORD_X, y = 12, w = DESIGN.X - WORD_X - WORD_RIGHT, h = 30 }, {
		text = "",
		size = WORD_SIZE,
		color = WORD_COLOR,
		align = "center",
		name = "Word",
		z = 4,
	})

	gui = screen
end

-- Where a press lands on the mouse -- its left button, or its right with
-- `right` -- or the fingertip -- its middle -- from the middle of it, pressed
-- down
local function pressPoint(touch: boolean, at: Vector2, right: boolean?): Vector2
	local dipped = at + Vector2.new(0, PRESS_DIP)
	if touch then
		return dipped
	end
	local side = if right then 1 else -1
	return dipped + Vector2.new(side * MOUSE_SIZE.X / 4, -MOUSE_SIZE.Y * (0.5 - BUTTONS_DOWN / 2))
end

-- The mouse or the fingertip at `at`, `down` or not: dipped and lit when it is
-- -- the mouse's left button, or its right with `right`
local function placeAt(touch: boolean, at: Vector2, down: boolean, right: boolean?)
	local thing = if touch then finger else mouse
	thing.Position = onStage(at + Vector2.new(0, if down then PRESS_DIP else 0))
	if touch then
		if down ~= fingerLit then
			fingerLit = down
			fingerShade.Color = if down then LIT else CREAM
		end
		return
	end
	local leftDown, rightDown = down and not right, down and right == true
	if leftDown ~= leftLit then
		leftLit = leftDown
		leftShade.Color = if leftDown then LIT else CREAM
	end
	if rightDown ~= rightLit then
		rightLit = rightDown
		rightShade.Color = if rightDown then LIT else CREAM
	end
end

-- The ring a press sent out `age` seconds ago, from `from`; gone once it has
-- faded
local function placeRing(from: Vector2, age: number)
	if age < 0 or age >= RING_TIME then
		ring.Visible = false
		return
	end
	local t = age / RING_TIME
	local size = RING_START + RING_GROW * t
	ring.Visible = true
	ring.Position = onStage(from)
	ring.Size = UDim2.fromScale(size / STAGE.X, size / STAGE.Y)
	ringStroke.Transparency = t
end

local function step(dt: number)
	playing += dt

	local touch = not UserInputService.MouseEnabled
	mouse.Visible = not touch
	finger.Visible = touch
	local words = WORDS[kind or "Click"]
	local say = if touch then words.touch else words.mouse
	if say ~= said then
		said = say
		UiDraw.setText(word, say)
	end

	if kind == "Aim" then
		-- Moved about, nothing pressed
		local sway = math.sin(playing * math.pi * 2 / AIM_SWAY_TIME)
		placeAt(touch, REST + Vector2.new(AIM_SWAY * sway, 0), false)
		ring.Visible = false
		trail.Visible = false
		return
	end

	if kind == "AimDown" or kind == "Hold" then
		if kind == "AimDown" and touch then
			-- A tap, as the aim button takes one
			local t = playing % CLICK_EVERY
			placeAt(true, REST, t < CLICK_DOWN)
			placeRing(pressPoint(true, REST), t)
		else
			-- Down and held -- the right button to aim, else the left, or the
			-- fingertip -- a halo breathing round it, then up
			local right = kind == "AimDown"
			local t = playing % HOLD_EVERY
			local down = t < HOLD_DOWN
			placeAt(touch, REST, down, right)
			ring.Visible = down
			if down then
				local size = RING_START + HOLD_RING * smoothstep(t / HOLD_RING_IN)
				ring.Position = onStage(pressPoint(touch, REST, right))
				ring.Size = UDim2.fromScale(size / STAGE.X, size / STAGE.Y)
				ringStroke.Transparency = HOLD_GLOW * (0.5 - 0.5 * math.cos(t * math.pi * 2 / HOLD_BREATHE))
			end
		end
		trail.Visible = false
		return
	end

	if kind == "Release" then
		-- Held down, then up -- a ring as it comes up
		local t = playing % RELEASE_EVERY
		placeAt(touch, REST, t < RELEASE_HOLD)
		placeRing(pressPoint(touch, REST), t - RELEASE_HOLD)
		trail.Visible = false
		return
	end

	if kind ~= "Drag" and kind ~= "Resume" then
		local t = playing % CLICK_EVERY
		placeAt(touch, REST, t < CLICK_DOWN)
		placeRing(pressPoint(touch, REST), t)
		trail.Visible = false
		return
	end

	-- Pressed where it starts, across, let go, and back -- the trail drawn
	-- from where it was pressed to where it has got, and fading once let go
	local cycle = DRAG_PRESS + DRAG_MOVE + DRAG_RELEASE + DRAG_RETURN
	local t = playing % cycle
	local start = Vector2.new(REST.X - DRAG_DISTANCE / 2, REST.Y)
	local x, down, trailFade = start.X, true, 0.25
	if t >= DRAG_PRESS + DRAG_MOVE + DRAG_RELEASE then
		local u = (t - DRAG_PRESS - DRAG_MOVE - DRAG_RELEASE) / DRAG_RETURN
		x, down, trailFade = start.X + DRAG_DISTANCE * (1 - smoothstep(u)), false, 1
	elseif t >= DRAG_PRESS + DRAG_MOVE then
		x, down = start.X + DRAG_DISTANCE, false
		trailFade = 0.25 + 0.75 * (t - DRAG_PRESS - DRAG_MOVE) / DRAG_RELEASE
	elseif t >= DRAG_PRESS then
		x = start.X + DRAG_DISTANCE * smoothstep((t - DRAG_PRESS) / DRAG_MOVE)
	end

	placeAt(touch, Vector2.new(x, REST.Y), down)
	local from = pressPoint(touch, start)
	placeRing(from, t)
	trail.Visible = trailFade < 1
	trail.Position = onStage(from)
	trail.Size = UDim2.fromScale((x - start.X) / STAGE.X, TRAIL_H / STAGE.Y)
	trail.BackgroundTransparency = trailFade
end

local function stop()
	if connection then
		connection:Disconnect()
		connection = nil
	end
end

function tutorialGesture.show(newKind: string)
	if not gui then
		build()
	end
	if newKind ~= kind then
		kind = newKind
		playing = 0
		-- Changed over while up: a bump, so the new one is noticed
		if up then
			if popping then
				popping:Cancel()
			end
			pop.Scale = BUMP
			popping = TweenService:Create(pop, UiTheme.Tween.Show, { Scale = 1 })
			popping:Play()
		end
	end
	if up then
		return
	end
	up = true
	card.Visible = true
	if not connection then
		connection = RunService.RenderStepped:Connect(step)
	end
	-- In with a pop, as the HUD's pieces come in
	if popping then
		popping:Cancel()
	end
	pop.Scale = math.max(pop.Scale, 0.6)
	popping = TweenService:Create(pop, UiTheme.Tween.Show, { Scale = 1 })
	popping:Play()
end

function tutorialGesture.hide()
	if not up then
		return
	end
	up = false
	if popping then
		popping:Cancel()
	end
	local tween = TweenService:Create(pop, UiTheme.Tween.Hide, { Scale = 0 })
	popping = tween
	tween.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed and not up then
			card.Visible = false
			stop()
			tutorialGesture.at(nil)
		end
	end)
	tween:Play()
end

function tutorialGesture.at(point: Vector2?, above: boolean?)
	if not gui then
		build()
	end
	if point then
		-- From the view's pixels to this screen's: not the same, on a phone
		-- with a notch
		local at = point - viewportOrigin(gui :: ScreenGui)
		cluster.AnchorPoint = Vector2.new(0.5, if above then 1 else 0)
		cluster.Position = UDim2.fromOffset(at.X, at.Y)
	else
		cluster.AnchorPoint = Vector2.new(0.5, 0.5)
		cluster.Position = HOME
	end
end

function tutorialGesture.isUp(): boolean
	return up and kind ~= nil
end

function tutorialGesture.screen(): ScreenGui
	if not gui then
		build()
	end
	return gui :: ScreenGui
end

return tutorialGesture
