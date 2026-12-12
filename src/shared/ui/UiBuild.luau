--!nonstrict

--[=[
	Builds the lobby's screen parts in code, exactly as its static screens
	(Lobby branch, src/gui) are put together in Studio: the same art, the
	same names and the same layers, so UiButton, UiKit, UiDraw and
	UiPixelScale drive them the same way.

	Everything is laid out in design pixels, the lobby's 1600 x 900 layout,
	and turned into scale as it is built: a part's rect is
	{ x, y, w, h, ax?, ay? } in its parent's design pixels, ax/ay the anchor
	(0 left/top .. 1 right/bottom). A cluster is the root of a group: its
	design size goes on its DesignSize attribute, and UiPixelScale sizes the
	text, outlines and 9-slice borders inside it in proportion.

	  UiBuild.screen(name, order, ignoreInset)        a ScreenGui in PlayerGui
	  UiBuild.cluster(gui, name, design, anchor, at)  a scaled group, at a point on the screen
	  UiBuild.board(gui, name, design)                a scaled group filling a SurfaceGui (a board
	                                                  out in the world), laid out on its own design
	  UiBuild.box(parent, rect, name?)                an empty frame
	  UiBuild.slice(parent, rect, art, props?)        a 9-slice frame of the lobby's art
	  UiBuild.image(parent, rect, art, props?)        an image (Fit)
	  UiBuild.glyph(parent, rect, art, color)         a white glyph, tinted
	  UiBuild.text(parent, rect, props)               a label: Text over a soft Shadow
	  UiBuild.button(parent, rect, props)             a pressable 3D button (UiButton)
	  UiBuild.keycap(parent, rect, key)               a key to press, on a key cap
	  UiBuild.bar(parent, rect, props)                a rounded progress bar (UiKit.bindBar)
	  UiBuild.window(parent, rect, props)             the lobby's popup window: panel, header, title
	  UiBuild.designOf(instance)                      the design size of anything built here
]=]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local UiAssets = require(script.Parent.UiAssets)
local UiIcons = require(script.Parent.UiIcons)
local UiDraw = require(script.Parent.UiDraw)
local UiButton = require(script.Parent.UiButton)
local UiPixelScale = require(script.Parent.UiPixelScale)

-- An image by name: the lobby's art (UiAssets), or the gameplay's own icons
-- (UiIcons, the ic_ names)
local function artOf(art: string)
	return UiAssets[art] or UiIcons[art]
end

local UiBuild = {}

local C = UiDraw.Colors
local F = UiDraw.Fonts

-- The lobby's layout
UiBuild.CANVAS = Vector2.new(1600, 900)

-- On a small screen (a phone on its side) everything is drawn this much
-- bigger at most, so text stays readable: 1 at 720 pixels tall and up
local SMALL_SCREEN_HEIGHT = 720
local SMALL_SCREEN_BOOST = 1.4

local designs: { [Instance]: Vector2 } = setmetatable({}, { __mode = "k" }) :: any

function UiBuild.designOf(instance: Instance): Vector2
	return designs[instance] or Vector2.new(100, 100)
end

local function place(object: GuiObject, parent: Instance, rect)
	local design = UiBuild.designOf(parent)
	local ax, ay = rect.ax or 0, rect.ay or 0
	object.AnchorPoint = Vector2.new(ax, ay)
	object.Position = UDim2.fromScale(rect.x / design.X, rect.y / design.Y)
	object.Size = UDim2.fromScale(rect.w / design.X, rect.h / design.Y)
	designs[object] = Vector2.new(rect.w, rect.h)
	object.Parent = parent
	return object
end
UiBuild.place = place

local function set(object: Instance, props)
	if props then
		for key, value in props do
			(object :: any)[key] = value
		end
	end
end

-- The rect of the whole parent
function UiBuild.fill(parent: Instance)
	local design = UiBuild.designOf(parent)
	return { x = 0, y = 0, w = design.X, h = design.Y }
end

--------------------------------------------------------------------------------
-- Screens and clusters
--------------------------------------------------------------------------------

function UiBuild.screen(name: string, order: number, ignoreInset: boolean?): ScreenGui
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local old = playerGui:FindFirstChild(name)
	if old and old:GetAttribute("UiBuild") then
		old:Destroy()
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = order
	gui.IgnoreGuiInset = ignoreInset == true
	gui.ScreenInsets = if ignoreInset then Enum.ScreenInsets.DeviceSafeInsets else Enum.ScreenInsets.CoreUISafeInsets
	gui:SetAttribute("UiBuild", true)
	gui.Parent = playerGui
	UiPixelScale.watch(gui)
	return gui
end

-- How much bigger than the design everything is drawn on this screen
local function boost(): number
	local camera = Workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else 900
	if height >= SMALL_SCREEN_HEIGHT or height <= 0 then
		return 1
	end
	local t = (SMALL_SCREEN_HEIGHT - height) / (SMALL_SCREEN_HEIGHT - 360)
	return 1 + math.clamp(t, 0, 1) * (SMALL_SCREEN_BOOST - 1)
end
UiBuild.boost = boost

local clusters: { [Frame]: Vector2 } = setmetatable({}, { __mode = "k" }) :: any

local function fitCluster(frame: Frame, design: Vector2)
	local k = boost() * (frame:GetAttribute("Scale") or 1)
	frame.Size = UDim2.fromScale(design.X / UiBuild.CANVAS.X * k, design.Y / UiBuild.CANVAS.Y * k)
end

local watchingViewport = false
local function watchViewport()
	if watchingViewport then
		return
	end
	watchingViewport = true
	local function refit()
		for frame, design in clusters do
			fitCluster(frame, design)
		end
	end
	local function hook()
		local camera = Workspace.CurrentCamera
		if camera then
			camera:GetPropertyChangedSignal("ViewportSize"):Connect(refit)
		end
		refit()
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(hook)
	hook()
end

--[=[
	A scaled group: `design` its size in the 1600 x 900 layout, `anchor` the
	point of it that sits at `at` (a UDim2 on the screen). Kept to its own
	shape on every screen (FitWithinMaxSize, as the lobby's are), a touch
	bigger on small ones.
]=]
function UiBuild.cluster(gui: Instance, name: string, design: Vector2, anchor: Vector2, at: UDim2): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundTransparency = 1
	frame.AnchorPoint = anchor
	frame.Position = at
	frame:SetAttribute("DesignSize", design)
	designs[frame] = design
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = design.X / design.Y
	aspect.AspectType = Enum.AspectType.FitWithinMaxSize
	aspect.DominantAxis = Enum.DominantAxis.Width
	aspect.Parent = frame
	clusters[frame] = design
	fitCluster(frame, design)
	watchViewport()
	frame.Parent = gui
	return frame
end

-- A cluster's own scale, on top of the screen's (1 as designed)
function UiBuild.setClusterScale(frame: Frame, scale: number)
	frame:SetAttribute("Scale", scale)
	local design = clusters[frame]
	if design then
		fitCluster(frame, design)
	end
end

--[=[
	A cluster given a new design size (a row fewer, say), kept to it on this
	screen and every one after. What is in it is laid out in shares of the
	old size, so whoever built it places it again (UiBuild.place).
]=]
function UiBuild.resizeCluster(frame: Frame, design: Vector2)
	frame:SetAttribute("DesignSize", design)
	designs[frame] = design
	clusters[frame] = design
	local aspect = frame:FindFirstChildOfClass("UIAspectRatioConstraint")
	if aspect then
		aspect.AspectRatio = design.X / design.Y
	end
	fitCluster(frame, design)
end

--[=[
	A scaled group for a board out in the world: it fills `gui` (a SurfaceGui,
	or any frame) keeping its own shape, centred, laid out on `design` -- the
	board's own design pixels, not the screen's. Call UiPixelScale.watch on the
	SurfaceGui so the text, outlines and 9-slice borders follow its canvas.
]=]
function UiBuild.board(gui: Instance, name: string, design: Vector2): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundTransparency = 1
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5)
	frame.Size = UDim2.fromScale(1, 1)
	frame:SetAttribute("DesignSize", design)
	designs[frame] = design
	local aspect = Instance.new("UIAspectRatioConstraint")
	aspect.AspectRatio = design.X / design.Y
	aspect.AspectType = Enum.AspectType.FitWithinMaxSize
	aspect.DominantAxis = Enum.DominantAxis.Width
	aspect.Parent = frame
	frame.Parent = gui
	return frame
end

--------------------------------------------------------------------------------
-- Plain parts
--------------------------------------------------------------------------------

function UiBuild.box(parent: Instance, rect, name: string?): Frame
	local frame = Instance.new("Frame")
	frame.Name = name or "Box"
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	return place(frame, parent, rect)
end

function UiBuild.slice(parent: Instance, rect, art: string, props): ImageLabel
	local info = artOf(art)
	assert(info and info.Slice, "Not a 9-slice frame: " .. tostring(art))
	local image = Instance.new("ImageLabel")
	image.Name = art
	image.BackgroundTransparency = 1
	image.BorderSizePixel = 0
	image.Image = info.Id
	image.ScaleType = Enum.ScaleType.Slice
	image.SliceCenter = info.Slice
	image:SetAttribute("Art", art)
	image:SetAttribute("PxSliceScale", info.SliceScale)
	set(image, props)
	return place(image, parent, rect)
end

function UiBuild.image(parent: Instance, rect, art: string, props): ImageLabel
	local info = artOf(art)
	assert(info, "No UI image named " .. tostring(art))
	local image = Instance.new("ImageLabel")
	image.Name = art
	image.BackgroundTransparency = 1
	image.BorderSizePixel = 0
	image.Image = info.Id
	image.ScaleType = Enum.ScaleType.Fit
	image:SetAttribute("Art", art)
	set(image, props)
	return place(image, parent, rect)
end

-- A white glyph (the g_ icons), drawn in `color`
function UiBuild.glyph(parent: Instance, rect, art: string, color: Color3?): ImageLabel
	local image = UiBuild.image(parent, rect, art)
	image.ImageColor3 = color or C.Title
	image:SetAttribute("Glyph", true)
	return image
end

-- A tiled texture over a box (tex_studs, tex_plate, tex_pattern), `tile` its
-- size in design pixels
function UiBuild.texture(parent: Instance, rect, art: string, tile: Vector2, transparency: number, color: Color3?): ImageLabel
	local image = UiBuild.image(parent, rect, art)
	image.ScaleType = Enum.ScaleType.Tile
	image.TileSize = UDim2.fromScale(tile.X / rect.w, tile.Y / rect.h)
	image.ImageTransparency = transparency
	if color then
		image.ImageColor3 = color
	end
	return image
end

function UiBuild.corner(parent: Instance, radius: UDim?)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius or UDim.new(1, 0)
	corner.Parent = parent
	return corner
end

function UiBuild.stroke(parent: Instance, thickness: number, color: Color3?, transparency: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color or C.Ink
	stroke.Transparency = transparency or 0
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke:SetAttribute("PxThickness", thickness)
	stroke.Thickness = thickness
	stroke.Parent = parent
	return stroke
end

function UiBuild.list(parent: Instance, direction: Enum.FillDirection, padding: number, align)
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = direction
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	local design = UiBuild.designOf(parent)
	local along = if direction == Enum.FillDirection.Horizontal then design.X else design.Y
	layout.Padding = UDim.new(padding / along, 0)
	layout.HorizontalAlignment = (align and align.h) or Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = (align and align.v) or Enum.VerticalAlignment.Center
	layout.Parent = parent
	return layout
end

--------------------------------------------------------------------------------
-- Text
--------------------------------------------------------------------------------

local ALIGN_X = {
	left = Enum.TextXAlignment.Left,
	center = Enum.TextXAlignment.Center,
	right = Enum.TextXAlignment.Right,
}

local function textLabel(name: string, props): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.BorderSizePixel = 0
	label.Size = UDim2.fromScale(1, 1)
	label.FontFace = props.font or F.Label
	label.Text = props.text or ""
	label.RichText = props.rich == true
	label.TextWrapped = props.wrap == true
	label.TextScaled = false
	label.TextXAlignment = ALIGN_X[props.align or "center"]
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextTruncate = if props.truncate then Enum.TextTruncate.AtEnd else Enum.TextTruncate.None
	label:SetAttribute("PxTextSize", props.size or 20)
	label.TextSize = props.size or 20
	return label
end

--[=[
	A label as the lobby draws them: a Frame holding the words ("Text") over a
	soft darker copy a touch below ("Shadow"), both outlined in ink. Dark
	words (on cream or gold) go without the shadow and outline.

	props: text, size (design text size), color, font (UiDraw.Fonts),
	align ("left" | "center" | "right"), outline (design thickness, 2), shadow
	(false for none), rich, wrap, truncate, name, z
]=]
function UiBuild.text(parent: Instance, rect, props): Frame
	props = props or {}
	local holder = Instance.new("Frame")
	holder.Name = props.name or "Label"
	holder.BackgroundTransparency = 1
	holder.ZIndex = props.z or 2
	place(holder, parent, rect)

	local color = props.color or C.White
	local dark = UiDraw.isDark(color)
	local outline = props.outline or 2
	local size = props.size or 20

	if props.shadow ~= false and not dark then
		local shadow = textLabel("Shadow", props)
		shadow.TextColor3 = C.Ink
		shadow.TextTransparency = 0.45
		shadow.ZIndex = holder.ZIndex
		-- A little under the words: about a tenth of their size
		shadow.Position = UDim2.fromScale(0, math.max(1.5, size * 0.09) / rect.h)
		UiBuild.stroke(shadow, outline, C.Ink, 0.45)
		shadow.Parent = holder
	end

	local main = textLabel("Text", props)
	main.TextColor3 = color
	main.ZIndex = holder.ZIndex + 1
	local stroke = UiBuild.stroke(main, outline, C.Ink, 0)
	stroke.Enabled = not dark and outline > 0
	main.Parent = holder
	return holder
end

--------------------------------------------------------------------------------
-- Buttons
--------------------------------------------------------------------------------

--[=[
	A 3D button, the lobby's: a Cap on a Base, a Face with an icon and words,
	a Hover glow, optionally a Shine glint, a stud Pattern and Rivets, and a
	key cap for the key that does the same. Returns the TextButton, already
	bound (UiButton.bind), and a function that plays a keyboard press on it.

	props: style ("Gold" | "Green" | "Red" | "Dark" | "Cream" | "Rust" | "Teal"),
	text, size (text design size), font, glyph (a g_ art, tinted like the
	words), art (a full-colour icon), key ("N"), shine, pattern, rivets,
	onClick, name, quiet (no hover or click sounds), source (another button
	whose clicks press this one: UiButton.bind)
]=]
function UiBuild.button(parent: Instance, rect, props)
	local style = UiButton.Styles[props.style or "Gold"]
	local h = rect.h
	local big = h >= 80
	local sliceScale = if big then 0.75 else 0.5

	local button = Instance.new("TextButton")
	button.Name = props.name or "Button"
	button.BackgroundTransparency = 1
	button.BorderSizePixel = 0
	button.Text = ""
	button.AutoButtonColor = false
	button.ZIndex = 2
	button:SetAttribute("DesignHeight", h)
	button:SetAttribute("Style", props.style or "Gold")
	place(button, parent, rect)
	local box = { x = 0, y = 0, w = rect.w, h = h }

	local base = UiBuild.slice(button, { x = 0, y = h, w = rect.w, h = h * 0.3, ay = 1 }, style.Image .. "_base")
	base.Name = "Base"
	base:SetAttribute("PxSliceScale", sliceScale)
	base.ZIndex = 2

	local capH = h * 0.82
	local cap = UiBuild.slice(button, { x = 0, y = 0, w = rect.w, h = capH }, style.Image)
	cap.Name = "Cap"
	cap:SetAttribute("PxSliceScale", sliceScale)
	cap.ZIndex = 3
	-- A style in a shade its art does not come in (Forest)
	UiButton.tint(cap, base, style)

	if props.shine then
		local shine = UiBuild.slice(cap, { x = 0, y = 0, w = rect.w, h = capH }, "btn_mask")
		shine.Name = "Shine"
		shine:SetAttribute("PxSliceScale", sliceScale)
		shine.ZIndex = 3
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = 20
		gradient.Offset = Vector2.new(1, 0)
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.42, 1),
			NumberSequenceKeypoint.new(0.5, 0.45),
			NumberSequenceKeypoint.new(0.58, 1),
			NumberSequenceKeypoint.new(1, 1),
		})
		gradient.Parent = shine
	end

	-- The flat face inside the bevel ring
	local faceTop, faceH = capH * 0.1, capH * 0.78
	if props.pattern then
		local pattern = UiBuild.texture(
			cap,
			{ x = rect.w / 2, y = capH * 0.48, w = rect.w * 0.95, h = capH * 0.84, ax = 0.5, ay = 0.5 },
			"tex_studs",
			Vector2.new(faceH * 0.6, faceH * 0.6),
			0.8
		)
		pattern.Name = "Pattern"
		pattern.ZIndex = 3
		UiBuild.corner(pattern, UDim.new(0.2, 0))
	end
	if props.rivets then
		local r = math.max(4, capH * 0.12)
		for _, spot in { { 0.06, 0.2 }, { 0.94, 0.2 }, { 0.06, 0.74 }, { 0.94, 0.74 } } do
			local rivet = UiBuild.box(cap, { x = rect.w * spot[1], y = capH * spot[2], w = r, h = r, ax = 0.5, ay = 0.5 }, "Rivet")
			rivet.BackgroundTransparency = 0
			rivet.BackgroundColor3 = if props.style == "Gold" or props.style == "Cream" then Color3.fromRGB(255, 240, 190) else Color3.fromRGB(255, 206, 84)
			rivet.ZIndex = 4
			UiBuild.corner(rivet)
			UiBuild.stroke(rivet, 1.4, Color3.fromRGB(40, 22, 10))
		end
	end

	local face = UiBuild.box(cap, { x = 0, y = faceTop, w = rect.w, h = faceH }, "Face")
	face.ZIndex = 4
	local content = UiBuild.box(face, { x = 0, y = 0, w = rect.w, h = faceH }, "Content")
	content.ZIndex = 4
	UiBuild.list(content, Enum.FillDirection.Horizontal, props.gap or faceH * 0.18)

	if props.glyph or props.art then
		local slotW = faceH * (props.iconScale or 0.95)
		local slot = UiBuild.box(content, { x = 0, y = 0, w = slotW, h = faceH }, "IconSlot")
		slot.LayoutOrder = 1
		local icon
		if props.glyph then
			icon = UiBuild.glyph(slot, { x = slotW / 2, y = faceH / 2, w = slotW, h = faceH * 0.72, ax = 0.5, ay = 0.5 }, props.glyph, style.Text)
		else
			icon = UiBuild.image(slot, { x = slotW / 2, y = faceH / 2, w = slotW, h = faceH * 0.9, ax = 0.5, ay = 0.5 }, props.art)
		end
		icon.Name = "Icon"
		icon.ZIndex = 5
	end

	if props.text then
		local word = textLabel("Word", { text = props.text, size = props.size or math.floor(h * 0.4), font = props.font or F.Label })
		word.Size = UDim2.fromScale(0, 1)
		word.AutomaticSize = Enum.AutomaticSize.X
		word.TextColor3 = style.Text
		word.LayoutOrder = 2
		word.ZIndex = 5
		local outline = UiBuild.stroke(word, math.max(style.Outline, 0.01), C.Ink, if style.Outline > 0 then 0 else 1)
		outline.Name = "UIStroke"
		word.Parent = content
	end

	if props.key then
		local keySize = faceH * 0.78
		local holder = UiBuild.box(content, { x = 0, y = 0, w = keySize, h = faceH }, "KeySlot")
		holder.LayoutOrder = 3
		UiBuild.keycap(holder, { x = keySize / 2, y = faceH / 2, w = keySize, h = keySize, ax = 0.5, ay = 0.5 }, props.key)
	end

	local hover = UiBuild.slice(cap, { x = 0, y = 0, w = rect.w, h = capH }, "btn_mask")
	hover.Name = "Hover"
	hover:SetAttribute("PxSliceScale", sliceScale)
	hover.ImageTransparency = 1
	hover.ZIndex = 6

	local scale = Instance.new("UIScale")
	scale.Parent = button
	designs[button] = Vector2.new(box.w, box.h)

	local press = UiButton.bind(button, props.onClick, props.quiet, props.source)
	return button, press
end

-- The words on a button built here (its Word), changed
function UiBuild.setButtonText(button: Instance, text: string)
	local word = button:FindFirstChild("Word", true)
	if word and word:IsA("TextLabel") then
		word.Text = text
	end
end

-- The icon on a button built here, swapped for another of the same kind
function UiBuild.setButtonIcon(button: Instance, art: string)
	local icon = button:FindFirstChild("Icon", true)
	if icon and icon:IsA("ImageLabel") then
		icon.Image = artOf(art).Id
		icon:SetAttribute("Art", art)
	end
end

--[=[
	A key to press: its letter on a dark key cap (the lobby's "key" art).
	Hidden on a device with no keyboard.
]=]
function UiBuild.keycap(parent: Instance, rect, key: string): ImageLabel
	local cap = UiBuild.slice(parent, rect, "key")
	cap.Name = "Key"
	cap.ZIndex = 5
	UiBuild.text(cap, { x = 0, y = -rect.h * 0.06, w = rect.w, h = rect.h }, {
		text = key,
		size = rect.h * 0.62,
		color = C.Title,
		outline = 1,
		shadow = false,
		z = 6,
		name = "Letter",
	})
	return cap
end

--------------------------------------------------------------------------------
-- Bars
--------------------------------------------------------------------------------

-- The fill's shine: a band of white across it, from this far down its height
-- to this far, this opaque over the gradient
local SHINE_TOP, SHINE_BOTTOM, SHINE_ALPHA = 0.12, 0.4, 0.38
-- (the band's edges: hard)
local SHINE_EDGE = 0.001

--[=[
	A fill's gradient, top to bottom, with its shine in it: the band is a
	stretch of the gradient itself, so the fill's own UICorner rounds it with
	the rest. A Frame of its own over the fill, it ran past the fill's round
	ends -- a UICorner does not clip what is inside its frame.
]=]
local function fillSequence(colors): ColorSequence
	local top, bottom = colors[1], colors[2]
	local white = Color3.new(1, 1, 1)
	local function shone(t: number): Color3
		return top:Lerp(bottom, t):Lerp(white, SHINE_ALPHA)
	end
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, top),
		ColorSequenceKeypoint.new(SHINE_TOP, top:Lerp(bottom, SHINE_TOP)),
		ColorSequenceKeypoint.new(SHINE_TOP + SHINE_EDGE, shone(SHINE_TOP + SHINE_EDGE)),
		ColorSequenceKeypoint.new(SHINE_BOTTOM - SHINE_EDGE, shone(SHINE_BOTTOM - SHINE_EDGE)),
		ColorSequenceKeypoint.new(SHINE_BOTTOM, top:Lerp(bottom, SHINE_BOTTOM)),
		ColorSequenceKeypoint.new(1, bottom),
	})
end

--[=[
	A rounded progress bar, the lobby's: a dark track, the fill clipped
	inside it (a gradient, with a shine along its top), and optionally a
	pale Trail behind the fill that follows a drop a moment later -- round
	at the ends, as the fill is. Bind it with UiKit.bindBar. The words over
	it (props.text) are its "Value".

	props: colors ({ top, bottom }), trail (Color3), text, textSize, name
]=]
function UiBuild.bar(parent: Instance, rect, props)
	props = props or {}
	local holder = UiBuild.box(parent, rect, props.name or "Bar")
	local w, h = rect.w, rect.h
	local track = UiBuild.slice(holder, { x = 0, y = 0, w = w, h = h }, "bar_track")
	track.Name = "Bar"
	track.ZIndex = 2
	-- The track's art is a pill, its ends round over its whole height: drawn
	-- at the bar's own height, so a tall bar keeps round ends round -- at the
	-- art's own scale they came out a rounded box round the round fill
	track:SetAttribute("PxSliceScale", h / UiAssets.bar_track.Size.Y)

	local inside = Instance.new("CanvasGroup")
	inside.Name = "Inside"
	inside.BackgroundTransparency = 1
	inside.ZIndex = 3
	local padX, padY = math.max(2, h * 0.17), h * 0.15
	place(inside, track, { x = padX, y = padY, w = w - padX * 2, h = h - padY * 2 })
	UiBuild.corner(inside)

	if props.trail then
		local trail = Instance.new("Frame")
		trail.Name = "Trail"
		trail.BorderSizePixel = 0
		trail.BackgroundColor3 = props.trail
		trail.BackgroundTransparency = 0.25
		trail.Size = UDim2.fromScale(0, 1)
		trail.ZIndex = 3
		trail.Parent = inside
		-- Round at the ends as the fill is: square, its end showed past the
		-- fill's after a hit, and its corners round the fill's once caught up
		UiBuild.corner(trail)
	end

	local colors = props.colors or { Color3.fromRGB(255, 228, 120), Color3.fromRGB(240, 160, 40) }
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BorderSizePixel = 0
	fill.BackgroundColor3 = Color3.new(1, 1, 1)
	fill.Size = UDim2.fromScale(0, 1)
	fill.ZIndex = 4
	fill.Parent = inside
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = fillSequence(colors)
	gradient.Parent = fill
	UiBuild.corner(fill)

	if props.text ~= nil then
		local value = UiBuild.text(holder, { x = 0, y = -h * 0.02, w = w, h = h }, {
			text = props.text,
			size = props.textSize or h * 0.62,
			color = C.White,
			outline = 1.5,
			name = "Value",
			z = 7,
		})
		value.ZIndex = 7
	end
	return holder
end

-- Recolours a bar's fill: { top, bottom }, its shine kept
function UiBuild.setBarColors(bar: Instance, colors)
	local fill = bar:FindFirstChild("Fill", true)
	local gradient = fill and fill:FindFirstChildOfClass("UIGradient")
	if gradient then
		gradient.Color = fillSequence(colors)
	end
end

--------------------------------------------------------------------------------
-- Windows
--------------------------------------------------------------------------------

--[=[
	The lobby's popup window: a soft shadow, the wooden panel body with its
	surface (a faint pattern, a warm glow, a vignette), the studded header
	with a glyph and the title. Returns the window and its content box (the
	body below the header, in the window's design pixels).

	props: title, glyph, headerH (design pixels, 66 by default)
]=]
function UiBuild.window(parent: Instance, rect, props)
	local w, h = rect.w, rect.h
	local window = UiBuild.box(parent, rect, props.name or "Window")
	local headerH = props.headerH or 66

	local shadow = UiBuild.slice(window, { x = -w * 0.04, y = -h * 0.036, w = w * 1.08, h = h * 1.11 }, "shadow")
	shadow.Name = "Shadow"
	shadow.ImageTransparency = 0.2
	shadow:SetAttribute("PxSliceScale", 1)

	local body = UiBuild.slice(window, { x = 0, y = 0, w = w, h = h }, "panel")
	body.Name = "Body"
	body.ZIndex = 2

	local surface = Instance.new("CanvasGroup")
	surface.Name = "Surface"
	surface.BackgroundTransparency = 1
	surface.ZIndex = 2
	place(surface, body, { x = w * 0.006, y = headerH, w = w * 0.988, h = h - headerH - h * 0.008 })
	UiBuild.corner(surface, UDim.new(0, 12))
	local sw, sh = w * 0.988, h - headerH - h * 0.008
	UiBuild.texture(surface, { x = 0, y = 0, w = sw, h = sh }, "tex_pattern", Vector2.new(44, 44), 0.93, Color3.fromRGB(250, 222, 176))
	local glow = UiBuild.image(surface, { x = sw / 2, y = 0, w = sw * 1.1, h = sh * 0.76, ax = 0.5, ay = 0.5 }, "glow")
	glow.ScaleType = Enum.ScaleType.Stretch
	glow.ImageColor3 = Color3.fromRGB(255, 170, 110)
	glow.ImageTransparency = 0.82
	glow.ZIndex = 2
	local vignette = UiBuild.image(surface, { x = 0, y = 0, w = sw, h = sh }, "vignette")
	vignette.ScaleType = Enum.ScaleType.Stretch
	vignette.ZIndex = 3

	local header = UiBuild.slice(window, { x = w * 0.006, y = h * 0.008, w = w * 0.988, h = headerH }, "panel_head")
	header.Name = "Header"
	header.ZIndex = 3
	local hw = w * 0.988
	local studs = Instance.new("CanvasGroup")
	studs.Name = "Studs"
	studs.BackgroundTransparency = 1
	studs.ZIndex = 3
	place(studs, header, { x = 0, y = 0, w = hw, h = headerH * 0.95 })
	UiBuild.corner(studs, UDim.new(0, 12))
	UiBuild.texture(studs, { x = 0, y = 0, w = hw, h = headerH * 0.95 }, "tex_studs", Vector2.new(24, 24), 0.2)

	local titleX = headerH * 0.3
	if props.glyph then
		local icon = UiBuild.glyph(header, { x = headerH * 0.62, y = headerH * 0.48, w = headerH * 0.52, h = headerH * 0.52, ax = 0.5, ay = 0.5 }, props.glyph, C.Title)
		icon.ZIndex = 4
		titleX = headerH * 1.05
	end
	local title = UiBuild.text(header, { x = titleX, y = 0, w = hw - titleX - headerH * 1.2, h = headerH * 0.95 }, {
		text = props.title or "",
		size = props.titleSize or headerH * 0.53,
		font = F.Title,
		color = C.Title,
		align = "left",
		name = "Title",
		z = 5,
	})
	title.ZIndex = 5

	local content = UiBuild.box(window, { x = 0, y = headerH, w = w, h = h - headerH }, "Content")
	content.ZIndex = 4
	return window, content
end

return UiBuild
