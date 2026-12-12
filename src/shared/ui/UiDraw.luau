--!nonstrict

--[=[
	What the screens change at runtime: the colours text uses, the words in a
	label, number formats, and hover/press feedback for plain buttons. The
	lobby's (src/ui/Draw.luau), with the game's sounds.

	A text label in the screens is a Frame holding a TextLabel named "Text"
	and, behind it, a darker copy named "Shadow" (a soft drop shadow).
	setText and setColor change both.

	Type, as in the lobby: Merriweather Black (a heavy serif) for titles and
	item names, Builder Sans for everything else: ExtraBold for labels,
	buttons, prices and numbers, Medium for sentences.
]=]

local TweenService = game:GetService("TweenService")

local UiTheme = require(script.Parent.UiTheme)
local UiPalette = require(script.Parent.UiPalette)
local UiSound = require(script.Parent.UiSound)

local UiDraw = {}

local rgb = Color3.fromRGB

-- Text and accent colours; Title, Body, Muted and Shade come from the palette
local theme = UiPalette.Themes[UiPalette.Current]
UiDraw.Colors = {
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
	-- The game's own: oil, armour, bones
	Oil = rgb(255, 196, 84),
	Steel = rgb(170, 204, 230),
	Bone = rgb(240, 228, 204),
	-- Dollars: the money bag's green (g_bag), as the lobby draws dollars (the user, 11-23)
	Dollars = rgb(120, 220, 110),
}

UiDraw.Fonts = {
	-- Merriweather at weight 900, as the lobby's titles are: Roblox calls 900 Heavy
	Title = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Heavy),
	Label = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold),
	Bold = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold),
	Body = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Medium),
}

-- What goes before an amount of the game's money
UiDraw.Currency = "$"

-- Is this a dark colour (text on cream or gold)? Dark text gets no shadow.
function UiDraw.isDark(color: Color3): boolean
	return 0.299 * color.R + 0.587 * color.G + 0.114 * color.B < 0.45
end

-- 1234567 -> "1,234,567"
function UiDraw.commas(n: number): string
	local negative = n < 0
	local digits = tostring(math.floor(math.abs(n))):reverse():gsub("(%d%d%d)", "%1,"):reverse()
	digits = digits:gsub("^,", "")
	return if negative then "-" .. digits else digits
end

-- 1234.5 -> "1,234.5", 12 -> "12": whole numbers bare, a fraction to two places at most
function UiDraw.amount(n: number): string
	if n % 1 == 0 then
		return UiDraw.commas(n)
	end
	local whole = math.floor(n)
	local fraction = string.format("%.2f", n - whole):sub(2):gsub("0+$", "")
	if fraction == "." then
		fraction = ""
	end
	return UiDraw.commas(whole) .. fraction
end

-- 1234567 -> "1.2M", 15300 -> "15.3K", 950 -> "950"
function UiDraw.short(n: number): string
	local abs = math.abs(n)
	if abs >= 1e9 then
		return (string.format("%.1fB", n / 1e9):gsub("%.0B", "B"))
	elseif abs >= 1e6 then
		return (string.format("%.1fM", n / 1e6):gsub("%.0M", "M"))
	elseif abs >= 1e4 then
		return (string.format("%.1fK", n / 1e3):gsub("%.0K", "K"))
	end
	return UiDraw.commas(n)
end

-- 3725 -> "1h 2m", 125 -> "2m 5s", 7 -> "7s"
function UiDraw.duration(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	local h, m, s = seconds // 3600, seconds % 3600 // 60, seconds % 60
	if h > 0 then
		return string.format("%dh %dm", h, m)
	elseif m > 0 then
		return string.format("%dm %ds", m, s)
	end
	return string.format("%ds", s)
end

-- Changes the words on a text label, shadow included
function UiDraw.setText(label: Instance, value: string)
	if label:IsA("TextLabel") or label:IsA("TextButton") then
		(label :: any).Text = value
		return
	end
	for _, child in label:GetChildren() do
		if child:IsA("TextLabel") then
			child.Text = value
		end
	end
end

-- The words on a text label
function UiDraw.getText(label: Instance): string
	if label:IsA("TextLabel") then
		return label.Text
	end
	local main = label:FindFirstChild("Text")
	return if main and main:IsA("TextLabel") then main.Text else ""
end

-- Recolours a text label; its shadow and outline show only behind light colours
function UiDraw.setColor(label: Instance, color: Color3)
	if label:IsA("TextLabel") then
		label.TextColor3 = color
		return
	end
	local main = label:FindFirstChild("Text")
	local dark = UiDraw.isDark(color)
	if main and main:IsA("TextLabel") then
		main.TextColor3 = color
		local outline = main:FindFirstChildOfClass("UIStroke")
		if outline then
			outline.Enabled = not dark
		end
	end
	local shadow = label:FindFirstChild("Shadow")
	if shadow and shadow:IsA("TextLabel") then
		shadow.Visible = not dark
	end
end

--[=[
	Hover/press feedback for a plain button (a TextButton or ImageButton with a
	UIScale): grows a touch on hover, dips while pressed, with the UI sounds.
]=]
function UiDraw.hoverable(button: GuiButton, onClick: (() -> ())?)
	local scale = button:FindFirstChildOfClass("UIScale")
	if not scale then
		scale = Instance.new("UIScale")
		scale.Parent = button
	end
	local function to(value: number)
		TweenService:Create(scale, UiTheme.Tween.Fast, { Scale = value }):Play()
	end

	button.MouseEnter:Connect(function()
		to(1.05)
		UiSound.play("tick")
	end)
	button.SelectionGained:Connect(function()
		to(1.05)
	end)
	button.MouseLeave:Connect(function()
		to(1)
		UiSound.play("leave", nil, button)
	end)
	button.SelectionLost:Connect(function()
		to(1)
	end)
	button.MouseButton1Down:Connect(function()
		to(0.95)
		UiSound.play("press")
	end)
	button.MouseButton1Up:Connect(function()
		to(1.05)
	end)
	if onClick then
		button.Activated:Connect(onClick)
	end
end

return UiDraw
