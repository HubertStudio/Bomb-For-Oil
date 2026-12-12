-- The behavior of the screens' buttons. A button in src/gui is a TextButton (with a Style attribute: Gold, Green,
-- Red, Dark or Cream) holding two images: a Cap (outline, bevel ring, flat face, with the Face frame carrying
-- the words and icon, a Hover glow and sometimes a Shine glint) sitting on a Base (the thick dark lip).
--
--   GameButton.bind(button, onClick)     make a static button pressable
--   GameButton.setStyle(button, style)   recolor it in place (tabs and choices use it)
--
-- Pressing pushes the cap down into the base on a stiff spring, so the lip almost disappears like a real key,
-- and squashes the button a touch; letting go springs the cap back up past its rest and pops the button back to
-- size, both bouncing before they settle. Hovering grows it a touch and lights the face, silently. Each press
-- clicks the moment it goes down, the gameplay place's click (Sound.luau's GAME), and that is its one sound.
--
-- Styles: Gold (buy with Robux, the main action), Green (spend in-game cash, claim, on), Red (close, danger),
--         Dark (secondary, unselected tabs), Cream (quiet light button), Rust and Teal (the lobby play bar),
--         Gray (a price there isn't enough to pay yet: the cream button tinted down to a grey).

local TweenService = game:GetService("TweenService")

local UI = script.Parent.Parent
local Theme = require(UI.Theme)
local Draw = require(UI.Draw)
local Art = require(UI.Art)
local Spring = require(UI.Spring)
local Sound = require(UI.Sound)
local PixelScale = require(UI.PixelScale)

local GameButton = {}

local TRAVEL = 5 -- how far the cap goes down when pressed, in design pixels (out of the button's DesignHeight)

local C = Draw.Colors

-- Image is the cap's skin in Assets.luau (the base is Image .. "_base"); Text is the color of its words,
-- Outline their outline thickness in design pixels.
GameButton.Styles = {
	Gold = { Image = "btn_gold", Text = C.Dark, Outline = 0 },
	Green = { Image = "btn_green", Text = C.White, Outline = 1.5 },
	Red = { Image = "btn_red", Text = C.White, Outline = 1.5 },
	Dark = { Image = "btn_dark", Text = C.Title, Outline = 1.5 },
	Cream = { Image = "btn_cream", Text = C.Dark, Outline = 0 },
	-- the lobby play bar's side buttons (tools/add-play-bar.luau)
	Rust = { Image = "btn_rust", Text = C.White, Outline = 1.5 },
	Teal = { Image = "btn_teal", Text = C.White, Outline = 1.5 },
	-- a price there isn't enough to pay yet (the user, 11-22: "if i have not enough tickets, the buttons should be
	-- gray"): the cream skin, tinted (Tint: the cap's and base's ImageColor3; white for every other style)
	Gray = { Image = "btn_cream", Text = C.White, Outline = 1.5, Tint = Color3.fromRGB(176, 176, 176) },
}

-- Press: fast and firm. Release: a softer spring that overshoots and bounces before it settles.
local PRESS_FREQUENCY, PRESS_DAMPING = 11, 0.9
local RELEASE_FREQUENCY, RELEASE_DAMPING = 5, 0.25
local HOVER_FREQUENCY, HOVER_DAMPING = 6, 0.55
local HOVERED, SQUASHED = 1.04, 0.95 -- button scale while hovered and while held down

function GameButton.bind(button: GuiButton, onClick: (() -> ())?)
	local cap = button:FindFirstChild("Cap") :: ImageLabel
	local hover = cap:FindFirstChild("Hover") :: ImageLabel
	local scale = button:FindFirstChildOfClass("UIScale") :: UIScale
	local travelShare = TRAVEL / (button:GetAttribute("DesignHeight") or 60)

	local travel = Spring.new(0, function(depth: number)
		cap.Position = UDim2.fromScale(0, depth * travelShare)
	end)
	local size = Spring.new(1, function(value: number)
		scale.Scale = value
	end)
	local pressed, inside = false, false
	local function light(on: boolean)
		TweenService:Create(hover, Theme.Tween.Fast, { ImageTransparency = if on then 0.85 else 1 }):Play()
	end
	local function release()
		if pressed then
			pressed = false
			travel:To(0, RELEASE_FREQUENCY, RELEASE_DAMPING)
			size:To(if inside then HOVERED else 1, RELEASE_FREQUENCY, RELEASE_DAMPING)
		end
	end
	local function enter()
		inside = true
		light(true)
		if not pressed then
			size:To(HOVERED, HOVER_FREQUENCY, HOVER_DAMPING)
		end
	end
	local function leave()
		inside = false
		light(false)
		if pressed then
			release()
		else
			size:To(1, HOVER_FREQUENCY, HOVER_DAMPING)
		end
	end

	button.MouseEnter:Connect(enter)
	button.SelectionGained:Connect(enter)
	button.MouseLeave:Connect(leave)
	button.SelectionLost:Connect(leave)
	button.MouseButton1Down:Connect(function()
		pressed = true
		Sound.play("press")
		travel:To(1, PRESS_FREQUENCY, PRESS_DAMPING)
		size:To(SQUASHED, PRESS_FREQUENCY, PRESS_DAMPING)
	end)
	button.MouseButton1Up:Connect(release)
	-- Touches and drags that end off the button still let it spring back.
	button.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			release()
		end
	end)
	if onClick then
		button.Activated:Connect(onClick)
	end
end

function GameButton.setStyle(button: GuiObject, styleName: string)
	local style = GameButton.Styles[styleName]
	local cap = button:FindFirstChild("Cap") :: ImageLabel
	local base = button:FindFirstChild("Base") :: ImageLabel
	Art.swap(cap, style.Image)
	Art.swap(base, style.Image .. "_base")
	-- Tinted for a style that asks (Gray), its own colours for every other
	local tint = style.Tint or Color3.new(1, 1, 1)
	cap.ImageColor3 = tint
	base.ImageColor3 = tint
	button:SetAttribute("Style", styleName)
	for _, item in (button:FindFirstChild("Face", true) :: Instance):GetDescendants() do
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
				PixelScale.refresh(outline)
			end
		end
	end
end

return GameButton
