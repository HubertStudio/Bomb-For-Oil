--!nonstrict

--[=[
	A touch screen's round buttons, in the HUD's wood (the user's phone mock,
	11-14: its jump button): a dark wooden disc with the floor a little through
	it, a pale ring just inside its edge, and what the button does on top, in
	the same pale wood -- a word, a glyph, or a picture. Pressed by a touch, it
	sinks a little and springs back.

	The buttons for what a phone has no key or click for stand where the
	blaster's own touch buttons do (Assets.Blaster.Ui.BlasterTouchGui): the
	big one where its Shoot button is, the small one where its Reload is, over
	the jump button -- the thumb's corner. A gun's are its own; these are for
	what else is in the hands (a bomb's THROW), never both at once. (A defence
	carried is placed by a tap on the screen, as by the click:
	placementPreview.)

	  UiTouchButton.wanted()            a touch screen with no mouse: the only
	                                    one that needs these
	  UiTouchButton.box()               the shared screen's corner box, made if
	                                    it is not yet (to register the screen
	                                    with the HUD's, so it hides with it)
	  UiTouchButton.add(props)          a button on the shared screen, hidden:
	                                    props.spot "main" | "side", and one of
	                                    props.text, props.glyph (a g_ art) or
	                                    props.art (a picture), with
	                                    props.onPress(input) and
	                                    props.onRelease() -- released wherever
	                                    the finger is let go. Returns a handle:
	                                    setVisible(on) (shown only where
	                                    wanted), setDimmed(on) (a press would
	                                    do nothing now), Button, destroy()
	  UiTouchButton.skin(button)        the disc and ring drawn on any button
	                                    (Roblox's jump button), filling it;
	                                    returns the holder to put its icon in
	                                    and the holder's UIScale
	  UiTouchButton.pressable(button, scale, onPress?, onRelease?)
	                                    the sink, and the press and release
	                                    told, for a touch that starts on it
]=]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UiAssets = require(script.Parent.UiAssets)
local UiDraw = require(script.Parent.UiDraw)

local UiTouchButton = {}

-- The colours, from the mock: the disc's dark wood, the floor a little
-- through it, and the pale wood of the ring and of what is on it
local DISC = Color3.fromRGB(78, 44, 26)
local DISC_TRANSPARENCY = 0.2
local PALE = Color3.fromRGB(222, 148, 108)
UiTouchButton.PALE = PALE

-- The ring, as shares of the disc's width: its inside edge, and how thick it
-- is out from there (its outside a little in from the disc's edge)
local RING_INSIDE, RING_THICKNESS = 0.875, 0.039

-- Pressed: drawn this much of its size, quickly; let go, back with a bounce
local PRESSED = 0.9
local PRESS = TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local RELEASE = TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

-- The shared screen's corner, laid out as the blaster's touch buttons are, in
-- its pixels: the corner box, and each spot's middle (shares of the box) and
-- width. Drawn at SMALL_SCALE on a small screen (under SMALL_SCREEN tall or
-- wide), as the blaster's are (Constants.UI_SMALL_SCREEN_*).
local CORNER_W, CORNER_H = 280, 290
local SPOTS = {
	main = { x = 0, y = 0.4, size = 160 },
	side = { x = 0.6, y = 0, size = 100 },
}
local SMALL_SCREEN, SMALL_SCALE = 500, 0.6
-- Over the HUD (10) and the blaster's own touch buttons (10), under Satchel's
-- hotbar (120)
local DISPLAY_ORDER = 11

-- What goes on a button, as shares of its width: a word's box, a glyph's and a
-- picture's
local WORD_W, WORD_H = 0.74, 0.26
local GLYPH_SIZE = 0.46
local ART_SIZE = 0.6
-- Dimmed (setDimmed): how far what is on it fades, and its ring
local DIMMED, DIMMED_RING = 0.6, 0.55

-- A touch screen with no mouse: the one these are for
function UiTouchButton.wanted(): boolean
	return UserInputService.TouchEnabled and not UserInputService.MouseEnabled
end

local function round(frame: GuiObject)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = frame
end

function UiTouchButton.skin(button: GuiObject): (Frame, UIScale)
	-- (each part over the one before, whichever way its screen stacks them)
	local z = button.ZIndex
	local holder = Instance.new("Frame")
	holder.Name = "HudSkin"
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.Size = UDim2.fromScale(1, 1)
	holder.BackgroundTransparency = 1
	holder.ZIndex = z + 1
	holder.Parent = button
	local scale = Instance.new("UIScale")
	scale.Parent = holder

	local disc = Instance.new("Frame")
	disc.Name = "Disc"
	disc.Size = UDim2.fromScale(1, 1)
	disc.BackgroundColor3 = DISC
	disc.BackgroundTransparency = DISC_TRANSPARENCY
	disc.BorderSizePixel = 0
	disc.ZIndex = z + 1
	disc.Parent = holder
	round(disc)

	-- The ring: a stroke round a circle as wide as its inside, as thick as its
	-- share of the disc in pixels
	local ring = Instance.new("Frame")
	ring.Name = "Ring"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(RING_INSIDE, RING_INSIDE)
	ring.BackgroundTransparency = 1
	ring.ZIndex = z + 2
	ring.Parent = holder
	round(ring)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = PALE
	stroke.Parent = ring
	local function thicken()
		stroke.Thickness = RING_THICKNESS * holder.AbsoluteSize.X
	end
	holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(thicken)
	thicken()

	return holder, scale
end

function UiTouchButton.pressable(
	button: GuiObject,
	scale: UIScale,
	onPress: ((InputObject) -> ())?,
	onRelease: (() -> ())?
)
	local held: InputObject? = nil
	local function sink(down: boolean)
		TweenService:Create(scale, if down then PRESS else RELEASE, { Scale = if down then PRESSED else 1 }):Play()
	end
	button.InputBegan:Connect(function(input: InputObject)
		if held then
			return
		end
		local kind = input.UserInputType
		if kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1 then
			return
		end
		if input.UserInputState ~= Enum.UserInputState.Begin then
			return
		end
		held = input
		sink(true)
		if onPress then
			onPress(input)
		end
	end)
	local function release(input: InputObject)
		if input ~= held then
			return
		end
		held = nil
		sink(false)
		if onRelease then
			onRelease()
		end
	end
	button.InputEnded:Connect(release)
	local ended = UserInputService.InputEnded:Connect(release)
	button.Destroying:Connect(function()
		ended:Disconnect()
	end)
	-- Hidden while held: let go, so nothing stays pressed (a carry put down
	-- with PLACE still under the thumb)
	button:GetPropertyChangedSignal("Visible"):Connect(function()
		if not button.Visible and held then
			release(held)
		end
	end)
end

-- The shared screen and its corner box, made the first time a button wants one
local corner: Frame? = nil
local function cornerBox(): Frame
	if corner and corner.Parent then
		return corner
	end
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = playerGui:FindFirstChild("TouchActions")
	if not gui then
		gui = Instance.new("ScreenGui")
		gui.Name = "TouchActions"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = DISPLAY_ORDER
		gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		gui.IgnoreGuiInset = true
		gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
		gui.Parent = playerGui
	end
	local box = Instance.new("Frame")
	box.Name = "Buttons"
	box.AnchorPoint = Vector2.new(1, 1)
	box.Position = UDim2.fromScale(1, 1)
	box.Size = UDim2.fromOffset(CORNER_W, CORNER_H)
	box.BackgroundTransparency = 1
	box.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = box
	local function fit()
		local size = gui.AbsoluteSize
		scale.Scale = if math.min(size.X, size.Y) < SMALL_SCREEN then SMALL_SCALE else 1
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	corner = box
	return box
end
UiTouchButton.box = cornerBox

function UiTouchButton.add(props)
	local spot = SPOTS[props.spot or "main"] or SPOTS.main
	local button = Instance.new("ImageButton")
	button.Name = props.name or "TouchAction"
	button.AnchorPoint = Vector2.new(0.5, 0.5)
	button.Position = UDim2.fromScale(spot.x, spot.y)
	button.Size = UDim2.fromOffset(spot.size, spot.size)
	button.BackgroundTransparency = 1
	button.ImageTransparency = 1
	button.AutoButtonColor = false
	button.Visible = false
	button.ZIndex = 2
	button.Parent = cornerBox()

	local holder, scale = UiTouchButton.skin(button)
	local z = holder.ZIndex + 2
	-- What is on it, to dim (setDimmed)
	local icon: ImageLabel? = nil
	if props.art and UiAssets[props.art] then
		local picture = Instance.new("ImageLabel")
		picture.Name = "Icon"
		picture.AnchorPoint = Vector2.new(0.5, 0.5)
		picture.Position = UDim2.fromScale(0.5, 0.5)
		picture.Size = UDim2.fromScale(ART_SIZE, ART_SIZE)
		picture.BackgroundTransparency = 1
		picture.Image = UiAssets[props.art].Id
		picture.ScaleType = Enum.ScaleType.Fit
		picture.ZIndex = z
		picture.Parent = holder
		icon = picture
	elseif props.glyph and UiAssets[props.glyph] then
		local glyph = Instance.new("ImageLabel")
		glyph.Name = "Icon"
		glyph.AnchorPoint = Vector2.new(0.5, 0.5)
		glyph.Position = UDim2.fromScale(0.5, 0.5)
		glyph.Size = UDim2.fromScale(GLYPH_SIZE, GLYPH_SIZE)
		glyph.BackgroundTransparency = 1
		glyph.Image = UiAssets[props.glyph].Id
		glyph.ImageColor3 = PALE
		glyph.ScaleType = Enum.ScaleType.Fit
		glyph.ZIndex = z
		glyph.Parent = holder
		icon = glyph
	end
	local word = nil
	if props.text then
		word = Instance.new("TextLabel")
		word.Name = "Word"
		word.AnchorPoint = Vector2.new(0.5, 0.5)
		word.Position = UDim2.fromScale(0.5, 0.5)
		word.Size = UDim2.fromScale(WORD_W, WORD_H)
		word.BackgroundTransparency = 1
		word.FontFace = UiDraw.Fonts.Label
		word.Text = props.text
		word.TextColor3 = PALE
		word.TextScaled = true
		word.ZIndex = z
		word.Parent = holder
	end

	UiTouchButton.pressable(button, scale, props.onPress, props.onRelease)

	local wantedShown = false
	local function apply()
		button.Visible = wantedShown and UiTouchButton.wanted()
	end
	local changed = UserInputService.LastInputTypeChanged:Connect(apply)

	local handle = { Button = button }
	function handle.setVisible(on: boolean)
		wantedShown = on
		apply()
	end
	function handle.setText(value: string)
		if word then
			word.Text = value
		end
	end
	-- Dimmed while a press would do nothing (a bomb reloading): what is on it
	-- and its ring faded back, the disc left as it is
	local ring = holder:FindFirstChild("Ring")
	local stroke = ring and ring:FindFirstChildOfClass("UIStroke")
	function handle.setDimmed(on: boolean)
		local fade = if on then DIMMED else 0
		if icon then
			icon.ImageTransparency = fade
		end
		if word then
			word.TextTransparency = fade
		end
		if stroke then
			stroke.Transparency = if on then DIMMED_RING else 0
		end
	end
	function handle.destroy()
		changed:Disconnect()
		button:Destroy()
	end
	return handle
end

return UiTouchButton
