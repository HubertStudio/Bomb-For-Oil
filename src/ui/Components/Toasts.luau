-- The game's messages to the player, drawn as the gameplay place draws them (the Gameplay branch's GameHud
-- toasts, brought here; the user, 11-23): each a little wooden plate with a coloured accent, a mark and its words,
-- at the bottom centre, standing on what the HUD has there (the lobby's play bar), popping in and fading out once
-- it has been read. Up to four at a time; a fifth pushes the oldest out. They're drawn in a screen of their own
-- over every other one (DisplayOrder 1001), so a message is never hidden under the very window that caused it.
--
--   Toasts.push(kind, message, seconds?)    show one, for `seconds` (3), drawn as its kind:
--                                             error        red, a cross
--                                             alert        lamp yellow, a star
--                                             info         cream, a tick
--                                             achievement  gold on a gold-rimmed plate, a sparkle
--                                             boss         red on a gold-rimmed plate, a skull
--   Toasts.error(message)                   a screen refusing what the player asked (a buy without the tickets):
--                                           the game's own error handler shows it (Toasts.onError(fn): the
--                                           lobby's notifyError, with the gameplay place's error sound), else the
--                                           denied sound and an error toast
--   Toasts.cantAfford()                     that refusal for a price the player can't pay yet: "Not enough
--                                           tickets!"
--   Toasts.standOn(object)                  stand the messages on `object` (the HUD's play bar), on top of
--                                           whatever of it stands up out of it (its art); without one, just over
--                                           the bottom of the screen
--
-- A message carrying rich text tags (a colour) is drawn as rich text; any other is plain words, so nothing in it
-- is ever taken for a tag.

local Players = game:GetService("Players")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local UI = script.Parent.Parent
local Assets = require(UI.Assets)
local Draw = require(UI.Draw)
local PixelScale = require(UI.PixelScale)
local Sound = require(UI.Sound)

local Toasts = {}

local C = Draw.Colors
local rgb = Color3.fromRGB

-- Each kind: its plate, accent, glyph and the colour of its words
local KINDS = {
	error = { glyph = "g_close", accent = C.Red, plate = "plate", text = rgb(255, 196, 184) },
	alert = { glyph = "g_star", accent = C.Gold, plate = "plate", text = rgb(255, 232, 170) },
	info = { glyph = "g_check", accent = C.Green, plate = "plate", text = C.Body },
	achievement = { glyph = "g_sparkle", accent = C.Gold, plate = "plate_on", text = C.Gold },
	boss = { glyph = "g_skull", accent = C.Red, plate = "plate_on", text = rgb(255, 170, 150) },
}
Toasts.Kinds = KINDS

-- Laid out in design pixels, the screens' 1600 x 900: the stack is 660 wide and 176 tall, each message 40 tall
local CANVAS = Vector2.new(1600, 900)
local STACK = Vector2.new(660, 176)
local GAP = 6 -- between messages
local HEIGHT = 40
local TEXT_SIZE = 19
local MOST = 4
local IN = TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local OUT = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

-- The room left over what the messages stand on (Toasts.standOn), and over the bottom of the screen without
-- anything to stand on, in pixels
local GROUND_GAP = 8
local BOTTOM_GAP = 76

-- On a small screen (a phone on its side) drawn this much bigger at most, so the words stay readable: 1 at 720
-- pixels tall and up
local SMALL_SCREEN_HEIGHT = 720
local SMALL_SCREEN_BOOST = 1.4

local LABEL_FONT = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
-- The words as an Enum.Font to measure with: Builder Sans ExtraBold where this Roblox has it by that name
local MEASURE_FONT = (function()
	local ok, font = pcall(function()
		return (Enum.Font :: any).BuilderSansExtraBold
	end)
	return if ok and font then font else Enum.Font.GothamBold
end)()

-- Rich text's tags taken out
local function plain(text: string): string
	return (text:gsub("<[^>]+>", ""))
end

-- How wide `text` is drawn at `size`, in the same pixels as the size
local function measure(text: string, size: number): number
	local words = plain(text)
	local ok, bounds = pcall(TextService.GetTextSize, TextService, words, size, MEASURE_FONT, Vector2.new(4000, 200))
	return if ok then bounds.X else #words * size * 0.55
end

-- `object` laid out in its parent's design pixels (`design`): rect { x, y, w, h, ax?, ay? }
local function place(object: GuiObject, parent: Instance, design: Vector2, rect)
	object.AnchorPoint = Vector2.new(rect.ax or 0, rect.ay or 0)
	object.Position = UDim2.fromScale(rect.x / design.X, rect.y / design.Y)
	object.Size = UDim2.fromScale(rect.w / design.X, rect.h / design.Y)
	object.Parent = parent
	return object
end

local function stroke(parent: Instance, thickness: number, transparency: number): UIStroke
	local line = Instance.new("UIStroke")
	line.Color = C.Ink
	line.Transparency = transparency
	line.LineJoinMode = Enum.LineJoinMode.Round
	line:SetAttribute("PxThickness", thickness)
	line.Thickness = thickness
	line.Parent = parent
	return line
end

local function words(name: string, text: string, rich: boolean): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Size = UDim2.fromScale(1, 1)
	label.FontFace = LABEL_FONT
	label.Text = text
	label.RichText = rich
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label:SetAttribute("PxTextSize", TEXT_SIZE)
	label.TextSize = TEXT_SIZE
	return label
end

-- The stack, made the first time a message comes: a screen of its own, the stack sized to the screen (a touch
-- bigger on a small one) and standing on what it's given (Toasts.standOn)
local stack: Frame? = nil
local stackGui: ScreenGui? = nil
local ground: GuiObject? = nil
local groundWatch: { RBXScriptConnection } = {}

-- The stack's foot: GROUND_GAP over the top of what it stands on -- or of whatever of that stands up out of it,
-- higher -- else BOTTOM_GAP over the bottom of the screen. (AbsolutePosition is measured from under the top bar
-- on every screen, so it's taken from the stack's screen's own.)
local function standStack()
	local frame, gui = stack, stackGui
	if not (frame and gui) then
		return
	end
	local target = ground
	if target and target.Parent and target.AbsoluteSize.Y > 0 then
		local top = target.AbsolutePosition.Y
		for _, part in target:GetChildren() do
			if part:IsA("GuiObject") and part.Visible then
				top = math.min(top, part.AbsolutePosition.Y)
			end
		end
		frame.Position = UDim2.new(0.5, 0, 0, top - gui.AbsolutePosition.Y - GROUND_GAP)
	else
		frame.Position = UDim2.new(0.5, 0, 1, -BOTTOM_GAP)
	end
end

function Toasts.standOn(object: GuiObject)
	ground = object
	for _, connection in groundWatch do
		connection:Disconnect()
	end
	groundWatch = {
		object:GetPropertyChangedSignal("AbsolutePosition"):Connect(standStack),
		object:GetPropertyChangedSignal("AbsoluteSize"):Connect(standStack),
	}
	standStack()
end

local function getStack(): Frame
	if stack and stack.Parent then
		return stack
	end
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = Instance.new("ScreenGui")
	gui.Name = "Toasts"
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 1001
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets

	local frame = Instance.new("Frame")
	frame.Name = "Messages"
	frame.BackgroundTransparency = 1
	frame.AnchorPoint = Vector2.new(0.5, 1)
	frame.Position = UDim2.new(0.5, 0, 1, -BOTTOM_GAP)
	frame:SetAttribute("DesignSize", STACK)
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = STACK.X / STACK.Y
	aspect.AspectType = Enum.AspectType.FitWithinMaxSize
	aspect.DominantAxis = Enum.DominantAxis.Width
	aspect.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(GAP / STACK.Y, 0)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	layout.Parent = frame
	frame.Parent = gui

	-- Its size: the design's share of the screen, bigger on a small screen
	local function fit()
		local camera = Workspace.CurrentCamera
		local height = if camera then camera.ViewportSize.Y else 900
		local t = if height > 0 and height < SMALL_SCREEN_HEIGHT
			then (SMALL_SCREEN_HEIGHT - height) / (SMALL_SCREEN_HEIGHT - 360)
			else 0
		local k = 1 + math.clamp(t, 0, 1) * (SMALL_SCREEN_BOOST - 1)
		frame.Size = UDim2.fromScale(STACK.X / CANVAS.X * k, STACK.Y / CANVAS.Y * k)
	end
	local function watchCamera()
		local camera = Workspace.CurrentCamera
		if camera then
			camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
		end
		fit()
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(watchCamera)
	watchCamera()

	gui.Parent = playerGui
	-- (watched once the stack is in it: PixelScale finds the groups there as it starts watching)
	PixelScale.watch(gui)

	stack = frame
	stackGui = gui
	-- Standing on what it's given, wherever the screen puts that
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(standStack)
	standStack()
	return frame
end

local order = 0
local live: { GuiObject } = {}

-- Shrinks and fades away, then gone
local function fadeOut(toast: GuiObject)
	local index = table.find(live, toast)
	if index then
		table.remove(live, index)
	end
	local scale = toast:FindFirstChildOfClass("UIScale")
	if scale then
		TweenService:Create(scale, OUT, { Scale = 0.85 }):Play()
	end
	for _, d in toast:GetDescendants() do
		if d:IsA("TextLabel") then
			TweenService:Create(d, OUT, { TextTransparency = 1 }):Play()
		elseif d:IsA("ImageLabel") then
			TweenService:Create(d, OUT, { ImageTransparency = 1 }):Play()
		elseif d:IsA("UIStroke") then
			TweenService:Create(d, OUT, { Transparency = 1 }):Play()
		elseif d:IsA("Frame") and d.BackgroundTransparency < 1 then
			TweenService:Create(d, OUT, { BackgroundTransparency = 1 }):Play()
		end
	end
	if toast:IsA("ImageLabel") then
		TweenService:Create(toast, OUT, { ImageTransparency = 1 }):Play()
	end
	task.delay(OUT.Time, function()
		toast:Destroy()
	end)
end

function Toasts.push(kind: string, message: string, seconds: number?): GuiObject
	local style = KINDS[kind] or KINDS.info
	local container = getStack()
	local width = math.clamp(measure(message, TEXT_SIZE) + 74, 160, 640)
	local design = Vector2.new(width, HEIGHT)
	order += 1

	-- The plate
	local plate = Assets[style.plate]
	local toast = Instance.new("ImageLabel")
	toast.Name = "Toast"
	toast.BackgroundTransparency = 1
	toast.BorderSizePixel = 0
	toast.Image = plate.Id
	toast.ScaleType = Enum.ScaleType.Slice
	toast.SliceCenter = plate.Slice
	toast:SetAttribute("Art", style.plate)
	toast:SetAttribute("PxSliceScale", plate.SliceScale)
	toast.SliceScale = plate.SliceScale
	toast.ImageTransparency = 0.04
	toast.ZIndex = 2
	toast.LayoutOrder = order

	-- The accent down its left edge, and the mark
	local accent = Instance.new("Frame")
	accent.Name = "Accent"
	accent.BorderSizePixel = 0
	accent.BackgroundColor3 = style.accent
	accent.ZIndex = 3
	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(1, 0)
	round.Parent = accent
	place(accent, toast, design, { x = 7, y = 8, w = 5, h = HEIGHT - 16 })
	local glyph = Instance.new("ImageLabel")
	glyph.Name = style.glyph
	glyph.BackgroundTransparency = 1
	glyph.BorderSizePixel = 0
	glyph.Image = Assets[style.glyph].Id
	glyph.ScaleType = Enum.ScaleType.Fit
	glyph.ImageColor3 = style.accent
	glyph:SetAttribute("Art", style.glyph)
	glyph:SetAttribute("Glyph", true)
	glyph.ZIndex = 4
	place(glyph, toast, design, { x = 32, y = HEIGHT / 2, w = 22, h = 22, ax = 0.5, ay = 0.5 })

	-- The words over a soft shadow a little under them, both outlined in ink; the shadow stays ink, the same
	-- words without their colours
	local text = plain(message)
	local rich = text ~= message
	local rect = { x = 50, y = 1, w = width - 62, h = HEIGHT - 4 }
	local label = Instance.new("Frame")
	label.Name = "Message"
	label.BackgroundTransparency = 1
	label.ZIndex = 4
	place(label, toast, design, rect)
	local shadow = words("Shadow", text, false)
	shadow.TextColor3 = C.Ink
	shadow.TextTransparency = 0.45
	shadow.ZIndex = 4
	shadow.Position = UDim2.fromScale(0, math.max(1.5, TEXT_SIZE * 0.09) / rect.h)
	stroke(shadow, 1.5, 0.45)
	shadow.Parent = label
	local main = words("Text", if rich then message else text, rich)
	main.TextColor3 = style.text
	main.ZIndex = 5
	stroke(main, 1.5, 0)
	main.Parent = label

	-- Pops in
	local scale = Instance.new("UIScale")
	scale.Scale = 0.6
	scale.Parent = toast
	place(toast, container, STACK, { x = 0, y = 0, w = width, h = HEIGHT })
	TweenService:Create(scale, IN, { Scale = 1 }):Play()

	table.insert(live, toast)
	while #live > MOST do
		fadeOut(live[1])
	end
	task.delay(seconds or 3, function()
		if toast.Parent then
			fadeOut(toast)
		end
	end)
	return toast
end

-- The game's own way of showing the screens' refusals (Toasts.onError)
local errorHandler: ((message: string) -> ())? = nil

function Toasts.onError(fn: (message: string) -> ())
	errorHandler = fn
end

function Toasts.error(message: string)
	if errorHandler then
		task.spawn(errorHandler, message)
	else
		Sound.play("denied")
		Toasts.push("error", message)
	end
end

-- A price the player can't pay yet: just that, no more (the user, 11-23: "Not enough tickets was enough")
function Toasts.cantAfford()
	Toasts.error("Not enough tickets!")
end

return Toasts
