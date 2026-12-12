--!nonstrict

--[=[
	The behaviour of the screens' buttons, the lobby's
	(src/ui/Components/GameButton.luau). A button is a TextButton (with a Style
	attribute) holding two images: a Cap (outline, bevel ring, flat face, with
	the Face frame carrying the words and icon, a Hover glow and sometimes a
	Shine glint) sitting on a Base (the thick dark lip). UiBuild.button makes
	them; the lobby's are drawn in Studio the same way.

	  UiButton.bind(button, onClick, quiet?, source?)
	                                          make a button pressable; quiet: no
	                                          hover or click sounds (the upgrade
	                                          tree's buttons are silent); source:
	                                          another button whose mouse and
	                                          touches press this one -- a board
	                                          out in the world, drawn there but
	                                          clicked through a screen button
	                                          laid over it (UpgradePanel)
	  UiButton.setStyle(button, style)        recolour it in place
	  UiButton.setHeld(button, on)            hold a bound button down, or let it
	                                          up, for a press made elsewhere

	Pressing pushes the cap down into the base on a stiff spring, so the lip
	almost disappears like a real key, and squashes the button a touch;
	letting go springs the cap back up past its rest and pops the button back
	to size, both bouncing before they settle. Hovering grows it a touch and
	lights the face. Each press clicks and each hover whooshes (UiSound).

	Styles: Gold (the main action, Robux), Green (spend in-game cash, claim,
	on), Red (close, danger), Dark (secondary, unselected tabs), Cream (quiet
	light button), Rust and Teal (the lobby's play bar), and the game's own
	Forest (the way back to base: the green art in a deep forest green).
]=]

local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UiTheme = require(script.Parent.UiTheme)
local UiDraw = require(script.Parent.UiDraw)
local UiArt = require(script.Parent.UiArt)
local UiSpring = require(script.Parent.UiSpring)
local UiSound = require(script.Parent.UiSound)
local UiPixelScale = require(script.Parent.UiPixelScale)

local UiButton = {}

local TRAVEL = 5 -- how far the cap goes down when pressed, in design pixels (out of the button's DesignHeight)

local C = UiDraw.Colors

-- Image is the cap's skin in UiAssets (the base is Image .. "_base"); Text
-- the colour of its words, Outline their outline thickness in design pixels;
-- Tint, when there is one, the colour the cap and base art is multiplied by
-- (ImageColor3), for a shade the art does not come in
UiButton.Styles = {
	Gold = { Image = "btn_gold", Text = C.Dark, Outline = 0 },
	Green = { Image = "btn_green", Text = C.White, Outline = 1.5 },
	Red = { Image = "btn_red", Text = C.White, Outline = 1.5 },
	Dark = { Image = "btn_dark", Text = C.Title, Outline = 1.5 },
	Cream = { Image = "btn_cream", Text = C.Dark, Outline = 0 },
	Rust = { Image = "btn_rust", Text = C.White, Outline = 1.5 },
	Teal = { Image = "btn_teal", Text = C.White, Outline = 1.5 },
	-- The lime green art taken down to a deep forest green, at home with the wood
	Forest = { Image = "btn_green", Text = C.White, Outline = 1.5, Tint = Color3.fromRGB(100, 150, 112) },
}

-- No tint: the art as it is
local UNTINTED = Color3.new(1, 1, 1)

-- [button] = holds it down or lets it up (UiButton.setHeld), for each bound one
local holders: { [GuiButton]: (boolean) -> () } = setmetatable({}, { __mode = "k" }) :: any

-- Press: fast and firm. Release: a softer spring that overshoots and bounces before it settles.
local PRESS_FREQUENCY, PRESS_DAMPING = 11, 0.9
local RELEASE_FREQUENCY, RELEASE_DAMPING = 5, 0.25
local HOVER_FREQUENCY, HOVER_DAMPING = 6, 0.55
local HOVERED, SQUASHED = 1.04, 0.95 -- button scale while hovered and while held down

-- How big a button is while hovered: HOVERED, or its own HoverScale attribute
-- (a board's button nearly as wide as the board grows less: ModelUpgradePanel)
local function hoveredScale(button: GuiObject): number
	local value = button:GetAttribute("HoverScale")
	return if type(value) == "number" then value else HOVERED
end

function UiButton.bind(button: GuiButton, onClick: (() -> ())?, quiet: boolean?, source: GuiButton?)
	-- What is hovered, pressed and clicked: the button itself, or the one
	-- standing in for it
	local input = source or button
	local function sound(name: string)
		if not quiet then
			UiSound.play(name, nil, button)
		end
	end

	local cap = button:FindFirstChild("Cap") :: ImageLabel
	local hover = cap:FindFirstChild("Hover") :: ImageLabel
	local scale = button:FindFirstChildOfClass("UIScale") :: UIScale
	local travelShare = TRAVEL / (button:GetAttribute("DesignHeight") or 60)
	local rest = cap.Position

	local travel = UiSpring.new(0, function(depth: number)
		cap.Position = rest + UDim2.fromScale(0, depth * travelShare)
	end)
	local size = UiSpring.new(1, function(value: number)
		scale.Scale = value
	end)
	local pressed, inside = false, false
	local function light(on: boolean)
		TweenService:Create(hover, UiTheme.Tween.Fast, { ImageTransparency = if on then 0.85 else 1 }):Play()
	end
	local function release()
		if pressed then
			pressed = false
			travel:To(0, RELEASE_FREQUENCY, RELEASE_DAMPING)
			size:To(if inside then hoveredScale(button) else 1, RELEASE_FREQUENCY, RELEASE_DAMPING)
		end
	end
	local function enter()
		-- A touch screen has no hover: a finger brings MouseEnter with it but
		-- often no MouseLeave, which left the button grown and lit after it,
		-- and ticked before every press
		if UserInputService.TouchEnabled and not UserInputService.MouseEnabled then
			return
		end
		inside = true
		light(true)
		sound("tick")
		if not pressed then
			size:To(hoveredScale(button), HOVER_FREQUENCY, HOVER_DAMPING)
		end
	end
	local function leave()
		-- (heard only off a hover: a touch screen's finger had none)
		local hovered = inside
		inside = false
		light(false)
		if hovered then
			sound("leave")
		end
		if pressed then
			release()
		else
			size:To(1, HOVER_FREQUENCY, HOVER_DAMPING)
		end
	end

	input.MouseEnter:Connect(enter)
	input.SelectionGained:Connect(enter)
	input.MouseLeave:Connect(leave)
	input.SelectionLost:Connect(leave)
	input.MouseButton1Down:Connect(function()
		pressed = true
		sound("press")
		travel:To(1, PRESS_FREQUENCY, PRESS_DAMPING)
		size:To(SQUASHED, PRESS_FREQUENCY, PRESS_DAMPING)
	end)
	input.MouseButton1Up:Connect(release)
	-- Touches and drags that end off the button still let it spring back
	input.InputEnded:Connect(function(inputObject: InputObject)
		if
			inputObject.UserInputType == Enum.UserInputType.MouseButton1
			or inputObject.UserInputType == Enum.UserInputType.Touch
		then
			release()
		end
	end)
	-- Hidden mid-press: nothing left half pushed in when it shows again --
	-- the button, or the one standing in for it (out of reach, say)
	local function settle()
		pressed, inside = false, false
		travel:Snap(0)
		size:Snap(1)
		hover.ImageTransparency = 1
	end
	button:GetPropertyChangedSignal("Visible"):Connect(function()
		if not button.Visible then
			settle()
		end
	end)
	if input ~= button then
		input:GetPropertyChangedSignal("Visible"):Connect(function()
			if not input.Visible then
				settle()
			end
		end)
	end
	if onClick then
		input.Activated:Connect(onClick)
	end

	-- Held down from outside, for as long as something else is held -- a
	-- board's button while its showcase is held on (UiButton.setHeld)
	holders[button] = function(on: boolean)
		if on then
			pressed = true
			travel:To(1, PRESS_FREQUENCY, PRESS_DAMPING)
			size:To(SQUASHED, PRESS_FREQUENCY, PRESS_DAMPING)
		else
			release()
		end
	end

	--[=[
		A press from the keyboard: the button goes down and comes back up as
		if clicked, so the key and the button feel like one control.
	]=]
	return function()
		travel:To(1, PRESS_FREQUENCY, PRESS_DAMPING)
		size:To(SQUASHED, PRESS_FREQUENCY, PRESS_DAMPING)
		task.delay(0.09, function()
			travel:To(0, RELEASE_FREQUENCY, RELEASE_DAMPING)
			size:To(if inside then hoveredScale(button) else 1, RELEASE_FREQUENCY, RELEASE_DAMPING)
		end)
	end
end

-- Holds a bound button down (on) or lets it spring back up (off), as if its
-- click were held: for a press that is made somewhere else
function UiButton.setHeld(button: GuiButton, on: boolean)
	local hold = holders[button]
	if hold then
		hold(on)
	end
end

-- A style's tint on a button's cap and base art: the art as it is for a
-- style with none
function UiButton.tint(cap: ImageLabel?, base: ImageLabel?, style)
	local color = style.Tint or UNTINTED
	if cap then
		cap.ImageColor3 = color
	end
	if base then
		base.ImageColor3 = color
	end
end

function UiButton.setStyle(button: GuiObject, styleName: string)
	local style = UiButton.Styles[styleName]
	assert(style, "No button style named " .. tostring(styleName))
	if button:GetAttribute("Style") == styleName then
		return
	end
	local cap = button:FindFirstChild("Cap") :: ImageLabel
	local base = button:FindFirstChild("Base") :: ImageLabel
	UiArt.swap(cap, style.Image)
	UiArt.swap(base, style.Image .. "_base")
	UiButton.tint(cap, base, style)
	button:SetAttribute("Style", styleName)
	local face = button:FindFirstChild("Face", true)
	if not face then
		return
	end
	for _, item in face:GetDescendants() do
		if item:IsA("TextLabel") and item.Name == "Word" then
			item.TextColor3 = style.Text
			local outline = item:FindFirstChildOfClass("UIStroke")
			if not outline and style.Outline > 0 then
				outline = Instance.new("UIStroke")
				outline.Color = C.Ink
				outline.LineJoinMode = Enum.LineJoinMode.Round
				outline.Parent = item
			end
			if outline then
				outline:SetAttribute("PxThickness", math.max(style.Outline, 0.01))
				outline.Transparency = if style.Outline > 0 then 0 else 1
				UiPixelScale.refresh(outline)
			end
		elseif item:IsA("ImageLabel") and item:GetAttribute("Glyph") then
			-- A glyph on the face takes the colour of the words
			item.ImageColor3 = style.Text
		end
	end
end

return UiButton
