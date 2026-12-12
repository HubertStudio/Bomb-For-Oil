-- What the screen scripts change at runtime on the static screens (src/gui): the colors text uses, the words in
-- a label, number formats, and hover/press feedback for plain buttons.
--
-- A text label in the screens is a Frame holding a TextLabel named "Text" and, behind it, a darker copy named
-- "Shadow" (a soft drop shadow). setText and setColor change both.
--
-- Type in the screens: Merriweather Black (a heavy serif) for titles and item names, Builder Sans for
-- everything else: ExtraBold for labels, buttons, prices and numbers, Medium for sentences.

local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)
local Palette = require(script.Parent.Palette)
local Sound = require(script.Parent.Sound)

local Draw = {}

local rgb = Color3.fromRGB

-- Text and accent colors; Title, Body, Muted and Shade come from the current palette (Palette.luau).
local theme = Palette.Themes[Palette.Current]
Draw.Colors = {
	Ink = rgb(14, 8, 4), -- outlines and shadows
	White = rgb(255, 250, 240), -- main text on dark
	Title = theme.Title, -- headings: warm cream
	Body = theme.Body, -- sentences on dark
	Muted = theme.Muted, -- small caps labels on dark
	Dark = rgb(52, 34, 18), -- text on cream and gold
	DarkMuted = rgb(140, 112, 78), -- small caps labels on cream
	Gold = rgb(246, 200, 100), -- highlights, gold amounts
	Green = rgb(126, 226, 106), -- cash amounts, claimed, on
	Red = rgb(244, 84, 64), -- danger, low health
	Blue = rgb(130, 196, 255), -- rare
	Shade = theme.Shade, -- dimming
}

-- What goes before an amount of the game's money ("$500"). A game whose currency isn't dollars sets it to ""
-- (or its own sign) before the screens show any prices.
Draw.Currency = ""

-- Is this a dark color (text on cream or gold)? Dark text gets no shadow.
local function isDark(color: Color3): boolean
	return 0.299 * color.R + 0.587 * color.G + 0.114 * color.B < 0.45
end

-- 1234567 -> "1,234,567"
function Draw.commas(n: number): string
	local digits = tostring(math.floor(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (digits:gsub("^(-?),", "%1"))
end

-- 3725 -> "1h 2m", 125 -> "2m 5s"
function Draw.duration(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local h, m, s = seconds // 3600, seconds % 3600 // 60, seconds % 60
	if h > 0 then
		return string.format("%dh %dm", h, m)
	end
	return string.format("%dm %ds", m, s)
end

-- Changes the words on a text label, shadow included.
function Draw.setText(label: Instance, value: string)
	if label:IsA("TextLabel") then
		label.Text = value
		return
	end
	for _, child in label:GetChildren() do
		if child:IsA("TextLabel") then
			child.Text = value
		end
	end
end

-- Recolors a text label; its shadow shows only behind light colors.
function Draw.setColor(label: Instance, color: Color3)
	if label:IsA("TextLabel") then
		label.TextColor3 = color
		return
	end
	local main = label:FindFirstChild("Text")
	if main and main:IsA("TextLabel") then
		main.TextColor3 = color
	end
	local shadow = label:FindFirstChild("Shadow")
	if shadow and shadow:IsA("TextLabel") then
		shadow.Visible = not isDark(color)
	end
end

-- Hover/press feedback for a plain button (one of the screens' TextButtons or ImageButtons with a UIScale):
-- grows a touch on hover, dips while pressed, with the UI sounds.
function Draw.hoverable(button: GuiButton, onClick: () -> ())
	local scale = button:FindFirstChildOfClass("UIScale")
	if not scale then
		scale = Instance.new("UIScale")
		scale.Parent = button
	end
	local function to(value: number)
		TweenService:Create(scale, Theme.Tween.Fast, { Scale = value }):Play()
	end

	-- Silent on hover (the user, 11-23); the press clicks
	button.MouseEnter:Connect(function()
		to(1.05)
	end)
	button.SelectionGained:Connect(function()
		to(1.05)
	end)
	button.MouseLeave:Connect(function()
		to(1)
	end)
	button.SelectionLost:Connect(function()
		to(1)
	end)
	button.MouseButton1Down:Connect(function()
		to(0.95)
		Sound.play("press")
	end)
	button.MouseButton1Up:Connect(function()
		to(1.05)
	end)
	button.Activated:Connect(onClick)
end

return Draw
