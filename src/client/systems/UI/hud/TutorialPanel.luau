--!nonstrict

--[=[
	The tutorial's panel, in the lobby's look: the guide -- an old prospector
	under a big hat -- leaning in over the left of a card, a TUTORIAL tag on
	its top edge, and on the card one goal, in gold: five words at most, the
	arrow to it the tutorial's own, in the world or over the button (the
	user, 12-10: "one goal on screen, five words at most, with an arrow" --
	players do not read panels). For a step that counts something, a chip
	hangs under the card with a bar: the bones collected against what Gun
	Tier 2 costs, a mission's count, or -- a money bag on it, the bar green --
	the dollars against what one more pipe costs, a count in dollars ($).

	A goal met is a small win (the user, 12-10: "a sound and a small tick or
	+$ -- one effect, kept calm"): a green tick pops in at the end of it --
	or, for money made, the dollars, "+$40" -- with one soft sound (GoalDone),
	till the next goal comes.

	Built with the HUD (GameHud, as its Tutorial), for the tutorial
	(TutorialController), and registered under the "Tutorial" tag it has
	always had. The tutorial finds, anywhere in it, TextLabels named Body and
	Progress. It writes the goal on Body, a letter at a time
	(MaxVisibleGraphemes), shows Progress only for a step that has one, shows
	and hides the panel (Visible), and sets the panel's Win attribute for a
	goal met -- "Tick", or the "+$40" to show -- clearing it for the next.
	Everything else here follows those by itself:

	  * each label's shadow keeps up with its words and how much of them shows
	  * the card fits the goal: one line, or two should one ever be long
	  * the chip shows with Progress, its bar read off Progress's "12 / 50"
	    (or "$12 / $50": the money bag, and the bar green)
	  * the panel pops in when shown, and nods with the guide on a new goal
	  * the tick or the dollars, and the sound, on Win

	On a screen of its own (DisplayOrder 1000, under the messages), so the
	tutorial's spotlight can lift it over its dark without lifting the HUD.

	  TutorialPanel.build() -> { Frame, Screen, Body, Progress }
]=]

local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")

local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local UiKit = shared("UiKit")
local UIController = shared("UIController")
local SoundController = shared("SoundController")

local C = UiDraw.Colors
local F = UiDraw.Fonts

local TutorialPanel = {}

-- The layout, in design pixels (the 1600 x 900 screen)
local DESIGN = Vector2.new(540, 228)
local PLATE_X, PLATE_Y, PLATE_W = 64, 24, 462
local TEXT_X, TEXT_W = 150, 362
-- The goal: from under the tag down to the card's foot, in the middle of that
local GOAL_TOP, GOAL_SIZE, GOAL_LINE_H = 42, 28, 34
local MAX_LINES = 2
local MIN_PLATE_H, PAD_BOTTOM = 92, 12
local GUIDE_X, GUIDE_SIZE, GLOW_SIZE = 74, 148, 200
local CHIP_W, CHIP_H = 300, 42
local PATTERN_TILE = 44
-- A goal met: the tick, or the dollars, this far after its last word, this big
local WIN_GAP, TICK_SIZE, CASH_W = 10, 34, 140

local BONES_BAR = { Color3.fromRGB(255, 244, 214), Color3.fromRGB(214, 180, 120) }
-- A count in dollars: the oil tank's green
local MONEY_BAR = { Color3.fromRGB(155, 232, 108), Color3.fromRGB(63, 168, 46) }

local POP_IN = TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local NOD = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local HOP = TweenInfo.new(0.7, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out)
-- The guide breathing while the panel is up, gently
local SWAY = TweenInfo.new(2.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
-- A goal coming this soon after the panel popped in is the same moment: no nod
local NOD_AFTER_POP = 0.4
-- The tick popping in: one small swell that settles, nothing more
local WIN_POP = TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
-- A goal met's sound (SoundCatalog), and how soon it may come again
local WIN_SOUND = "GoalDone"
local WIN_SOUND_GAP = 0.3

-- The goal measured as Merriweather, near enough to the Heavy it is drawn in
-- to count its lines: the Heavy runs about this much wider
local MEASURE_FONT = (function()
	local ok, font = pcall(function()
		return (Enum.Font :: any).Merriweather
	end)
	return if ok and font then font else Enum.Font.GothamBold
end)()
local HEAVY_WIDER = 1.12

local function measure(text: string, width: number): Vector2?
	local ok, bounds =
		pcall(TextService.GetTextSize, TextService, text, GOAL_SIZE, MEASURE_FONT, Vector2.new(width, 10000))
	return if ok then bounds else nil
end

-- How many lines `text` takes as the goal, at its design size and width
local function linesOf(text: string): number
	if text == "" then
		return 1
	end
	local all, one = measure(text, TEXT_W / HEAVY_WIDER), measure("Ag", TEXT_W)
	if not (all and one and one.Y > 0) then
		return math.clamp(math.ceil(#text / 22), 1, MAX_LINES)
	end
	return math.clamp(math.floor(all.Y / one.Y + 0.5), 1, MAX_LINES)
end

-- A label as UiBuild draws them, but with its words on a TextLabel called
-- `name` (the tutorial finds them by name), its shadow keeping up with them
local function label(parent: Instance, rect, name: string, props): (TextLabel, Frame)
	props.name = name .. "Label"
	local holder = UiBuild.text(parent, rect, props)
	local main = holder:FindFirstChild("Text") :: TextLabel
	main.Name = name
	local shadow = holder:FindFirstChild("Shadow") :: TextLabel?
	if shadow then
		for _, property in { "Text", "MaxVisibleGraphemes", "Visible" } do
			main:GetPropertyChangedSignal(property):Connect(function()
				(shadow :: any)[property] = (main :: any)[property]
			end)
		end
	end
	return main, holder
end

function TutorialPanel.build()
	local gui = UiBuild.screen("Tutorial", 1000, true)
	local cluster = UiBuild.cluster(gui, "Tutorial", DESIGN, Vector2.new(1, 0), UDim2.fromScale(0.985, 0.25))
	cluster.Visible = false

	-- Everything on one card, which pops from the guide
	local guideY = PLATE_Y + MIN_PLATE_H / 2 + 4
	local card = UiBuild.box(cluster, {
		x = GUIDE_X,
		y = guideY,
		w = DESIGN.X,
		h = DESIGN.Y,
		ax = GUIDE_X / DESIGN.X,
		ay = guideY / DESIGN.Y,
	}, "Card")
	local pop = Instance.new("UIScale")
	pop.Name = "Pop"
	pop.Parent = card

	local shadow = UiBuild.slice(card, { x = 0, y = 0, w = PLATE_W, h = MIN_PLATE_H }, "shadow")
	shadow.Name = "Shadow"
	shadow.ImageTransparency = 0.3
	shadow:SetAttribute("PxSliceScale", 1)
	shadow.ZIndex = 1
	local plate = UiBuild.slice(card, { x = PLATE_X, y = PLATE_Y, w = PLATE_W, h = MIN_PLATE_H }, "plate_on")
	plate.Name = "Plate"
	plate.ZIndex = 2
	local pattern = UiBuild.texture(
		plate,
		{ x = 6, y = 6, w = PLATE_W - 12, h = MIN_PLATE_H - 12 },
		"tex_pattern",
		Vector2.new(PATTERN_TILE, PATTERN_TILE),
		0.94,
		C.Title
	)
	pattern.Name = "Pattern"
	pattern.ZIndex = 3
	UiBuild.corner(pattern, UDim.new(0.08, 0))

	local glow =
		UiBuild.image(card, { x = GUIDE_X, y = guideY, w = GLOW_SIZE, h = GLOW_SIZE, ax = 0.5, ay = 0.5 }, "glow")
	glow.Name = "GuideGlow"
	glow.ImageColor3 = Color3.fromRGB(255, 196, 110)
	glow.ImageTransparency = 0.7
	glow.ZIndex = 4
	local guide =
		UiBuild.image(card, { x = GUIDE_X, y = guideY, w = GUIDE_SIZE, h = GUIDE_SIZE, ax = 0.5, ay = 0.5 }, "ic_guide")
	guide.Name = "Guide"
	guide.ZIndex = 6
	local sway = Instance.new("UIScale")
	sway.Name = "Sway"
	sway.Parent = guide

	local tag = UiBuild.slice(card, { x = TEXT_X, y = 10, w = 132, h = 30 }, "tag")
	tag.Name = "Tag"
	tag.ZIndex = 7
	UiBuild.text(tag, { x = 0, y = 0, w = 132, h = 28 }, {
		text = "TUTORIAL",
		size = 15,
		color = C.Dark,
		name = "TagText",
		z = 8,
	})

	-- The goal, in gold, written on by the tutorial a letter at a time
	local body, bodyHolder = label(card, { x = TEXT_X, y = GOAL_TOP, w = TEXT_W, h = GOAL_LINE_H * MAX_LINES }, "Body", {
		text = "",
		size = GOAL_SIZE,
		font = F.Title,
		color = C.Gold,
		align = "left",
		wrap = true,
		z = 7,
	})

	local chip = UiBuild.slice(card, { x = TEXT_X, y = PLATE_Y + MIN_PLATE_H - 10, w = CHIP_W, h = CHIP_H }, "chip")
	chip.Name = "ProgressChip"
	chip.ZIndex = 5
	chip.Visible = false
	local bonesIcon = UiBuild.image(chip, { x = 24, y = 21, w = 34, h = 34, ax = 0.5, ay = 0.5 }, "ic_bones")
	bonesIcon.ZIndex = 6
	-- In its place for a count in dollars: the wallet's money bag
	local cashIcon = UiBuild.glyph(chip, { x = 24, y = 21, w = 30, h = 30, ax = 0.5, ay = 0.5 }, "g_bag", C.Dollars)
	cashIcon.ZIndex = 6
	cashIcon.Visible = false
	-- And for a mission's count (the user, 12-10: Steps A, B and C): a barrel
	-- for the oil pockets, a skull for the waves, the grid's hammer for the
	-- fences -- picked by the count's first word (missionIconFor)
	local missionIcons = {
		Oil = UiBuild.image(chip, { x = 24, y = 21, w = 34, h = 34, ax = 0.5, ay = 0.5 }, "ic_barrel"),
		Wave = UiBuild.glyph(chip, { x = 24, y = 21, w = 30, h = 30, ax = 0.5, ay = 0.5 }, "g_skull", C.Red),
		Fences = UiBuild.image(chip, { x = 24, y = 21, w = 34, h = 34, ax = 0.5, ay = 0.5 }, "hammer_icon"),
	}
	missionIcons.Killed = missionIcons.Wave
	for _, icon in missionIcons do
		icon.ZIndex = 6
		icon.Visible = false
	end
	local bar = UiBuild.bar(chip, { x = 46, y = 13, w = 118, h = 16 }, { colors = BONES_BAR, name = "ProgressBar" })
	bar.ZIndex = 6
	local setBar = UiKit.bindBar(bar)
	local progress = label(chip, { x = 172, y = 2, w = 118, h = 38 }, "Progress", {
		text = "",
		size = 17,
		color = C.White,
		align = "right",
		outline = 1.5,
		z = 7,
	})
	progress.Visible = false

	-- A goal met: the green tick, or the dollars it made, after its last word
	local tick = UiBuild.glyph(
		card,
		{ x = TEXT_X, y = GOAL_TOP, w = TICK_SIZE, h = TICK_SIZE, ax = 0, ay = 0.5 },
		"g_check",
		C.Green
	)
	tick.Name = "WinTick"
	tick.ZIndex = 8
	tick.Visible = false
	local cash, cashHolder = label(card, { x = TEXT_X, y = GOAL_TOP, w = CASH_W, h = GOAL_LINE_H, ax = 0, ay = 0.5 }, "WinCash", {
		text = "",
		size = GOAL_SIZE,
		font = F.Title,
		color = C.Dollars,
		align = "left",
		z = 8,
	})
	cashHolder.Visible = false
	for _, mark in { tick, cashHolder } do
		local scale = Instance.new("UIScale")
		scale.Name = "WinPop"
		scale.Parent = mark
	end

	-- Where the goal's box is, as last laid out: its top and its height
	local goalTop, goalH = GOAL_TOP, GOAL_LINE_H * MAX_LINES

	-- The card fitted to the goal: taller for a second line, the goal in the
	-- middle of what is under the tag, the guide kept on the card's middle,
	-- the chip under its bottom edge
	local function layout()
		local lines = linesOf(body.Text)
		local plateH = math.max(MIN_PLATE_H, (GOAL_TOP - PLATE_Y) + lines * GOAL_LINE_H + PAD_BOTTOM)
		local middle = PLATE_Y + plateH / 2 + 4
		goalTop, goalH = GOAL_TOP, PLATE_Y + plateH - PAD_BOTTOM - GOAL_TOP
		UiBuild.place(bodyHolder, card, { x = TEXT_X, y = goalTop, w = TEXT_W, h = goalH })
		UiBuild.place(plate, card, { x = PLATE_X, y = PLATE_Y, w = PLATE_W, h = plateH })
		UiBuild.place(shadow, card, {
			x = PLATE_X - PLATE_W * 0.04,
			y = PLATE_Y - plateH * 0.036,
			w = PLATE_W * 1.08,
			h = plateH * 1.11,
		})
		UiBuild.place(pattern, plate, { x = 6, y = 6, w = PLATE_W - 12, h = plateH - 12 })
		pattern.TileSize = UDim2.fromScale(PATTERN_TILE / (PLATE_W - 12), PATTERN_TILE / (plateH - 12))
		UiBuild.place(guide, card, { x = GUIDE_X, y = middle, w = GUIDE_SIZE, h = GUIDE_SIZE, ax = 0.5, ay = 0.5 })
		UiBuild.place(glow, card, { x = GUIDE_X, y = middle, w = GLOW_SIZE, h = GLOW_SIZE, ax = 0.5, ay = 0.5 })
		UiBuild.place(chip, card, { x = TEXT_X, y = PLATE_Y + plateH - 10, w = CHIP_W, h = CHIP_H })
	end
	body:GetPropertyChangedSignal("Text"):Connect(layout)
	layout()

	-- The chip with the Progress label, its bar filled to the "12 / 50" on it
	local barShown = false
	local barMoney = false
	local function readProgress()
		local shown = progress.Visible and progress.Text ~= ""
		chip.Visible = shown
		if not shown then
			barShown = false
			return
		end
		-- In dollars ("$12 / $50"): the money bag, and the bar green
		local money = string.sub(progress.Text, 1, 1) == "$"
		local mission = missionIcons[string.match(progress.Text, "^%a+") or ""]
		for _, icon in missionIcons do
			icon.Visible = false
		end
		if mission then
			mission.Visible = true
		end
		bonesIcon.Visible = not money and not mission
		cashIcon.Visible = money
		if money ~= barMoney then
			barMoney = money
			UiBuild.setBarColors(bar, if money then MONEY_BAR else BONES_BAR)
		end
		local have, goal = string.match(progress.Text, "(%d+)%s*/%s*%$?(%d+)")
		local a, b = tonumber(have), tonumber(goal)
		if a and b and b > 0 then
			setBar(math.clamp(a / b, 0, 1), not barShown)
			barShown = true
		end
	end
	progress:GetPropertyChangedSignal("Visible"):Connect(readProgress)
	progress:GetPropertyChangedSignal("Text"):Connect(readProgress)

	-- Where the goal ends, in the card's design pixels: just after its last
	-- word, in the middle of its last line (the lines sit in the middle of
	-- the goal's box)
	local function goalEnd(): (number, number)
		local size = bodyHolder.AbsoluteSize
		local k = if size.X > 0 then TEXT_W / size.X else 1
		local bounds = body.TextBounds
		local x = TEXT_X + math.min(bounds.X * k, TEXT_W)
		local y = goalTop + goalH / 2
		if bounds.Y * k > GOAL_LINE_H * 1.5 then
			y += GOAL_LINE_H / 2
		end
		return x, y
	end

	-- A goal met (the panel's Win): the tick -- or, for "+$40", the dollars --
	-- popped in at its end, and the sound with it; put away as Win is cleared
	local function showWin()
		local win = cluster:GetAttribute("Win")
		tick.Visible = false
		cashHolder.Visible = false
		if type(win) ~= "string" or win == "" then
			return
		end
		local x, y = goalEnd()
		local mark: GuiObject = tick
		if string.sub(win, 1, 1) == "+" then
			cash.Text = win
			mark = cashHolder
			UiBuild.place(cashHolder, card, { x = x + WIN_GAP, y = y, w = CASH_W, h = GOAL_LINE_H, ax = 0, ay = 0.5 })
		else
			UiBuild.place(tick, card, { x = x + WIN_GAP, y = y, w = TICK_SIZE, h = TICK_SIZE, ax = 0, ay = 0.5 })
		end
		local scale = mark:FindFirstChild("WinPop") :: UIScale
		scale.Scale = 0.4
		mark.Visible = true
		TweenService:Create(scale, WIN_POP, { Scale = 1 }):Play()
		-- Heard even with the panel out of sight under the barracks map
		pcall(function()
			SoundController:Play(WIN_SOUND, nil, { gap = WIN_SOUND_GAP })
		end)
	end
	cluster:GetAttributeChangedSignal("Win"):Connect(showWin)

	-- In with a pop from the guide's corner; the guide breathes while it is up
	local poppedAt = -math.huge
	local breathing: Tween? = nil
	local function popIn()
		poppedAt = os.clock()
		pop.Scale = 0.7
		TweenService:Create(pop, POP_IN, { Scale = 1 }):Play()
		guide.Rotation = -12
		TweenService:Create(guide, HOP, { Rotation = 0 }):Play()
		if not breathing then
			sway.Scale = 1
			local tween = TweenService:Create(sway, SWAY, { Scale = 1.035 })
			tween:Play()
			breathing = tween
		end
	end
	local function putAway()
		if breathing then
			breathing:Cancel()
			breathing = nil
		end
		sway.Scale = 1
	end
	cluster:GetPropertyChangedSignal("Visible"):Connect(function()
		if cluster.Visible then
			popIn()
		else
			putAway()
		end
	end)

	-- A new goal: the card nods, and the guide with it
	local lastGoal = body.Text
	body:GetPropertyChangedSignal("Text"):Connect(function()
		if body.Text == lastGoal then
			return
		end
		lastGoal = body.Text
		if cluster.Visible and os.clock() - poppedAt > NOD_AFTER_POP then
			pop.Scale = 0.94
			TweenService:Create(pop, NOD, { Scale = 1 }):Play()
			guide.Rotation = 10
			TweenService:Create(guide, HOP, { Rotation = 0 }):Play()
		end
	end)

	UIController:Register("Tutorial", cluster)
	return {
		Frame = cluster,
		Screen = gui,
		Body = body,
		Progress = progress,
	}
end

return TutorialPanel
