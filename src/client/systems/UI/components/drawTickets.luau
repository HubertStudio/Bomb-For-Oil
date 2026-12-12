--!nonstrict

--[=[
	Tickets drawn from the UI's own shapes, the game's money, in place of the
	banknotes the screens show for it (their "cash" art: the user, 11-22,
	"everywhere i have this money dollars icon, i want it replaced with
	tickets"). Fanned across a square in an image's middle, gold, orange and
	red, each a rounded card with an ink outline, a gloss, a star (the screens'
	g_star), a perforated line and a stub. Nothing to upload: the screens' own
	shapes and images.

	  drawTickets(image, count?, outline?)  over `image`, its own picture
	                                        hidden: 1, 2, 3 or 5 tickets
	                                        (MONEY's count for its art by
	                                        default), outlined `outline`
	                                        design pixels thick (PixelScale)
	  drawTickets.clear(image)              the image as it was again
	  drawTickets.isMoney(artName)          whether an image's Art is one of
	                                        the banknotes
	  drawTickets.countFor(artName)         how many tickets stand in for it
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local drawTickets = {}

-- The banknotes the screens draw money with (their Art names), and how many tickets stand in for each
local MONEY = {
	cash = 1,
	cash_small = 3,
	cash_large = 5,
}
-- An outline's thickness, in design pixels, where the caller gives none
local OUTLINE = 1.5

-- A ticket's colours: its face, top and bottom; its star; its perforation
local COLORS = {
	gold = { Color3.fromRGB(255, 238, 150), Color3.fromRGB(240, 160, 24), Color3.fromRGB(239, 74, 42), Color3.fromRGB(168, 100, 10) },
	orange = { Color3.fromRGB(255, 196, 140), Color3.fromRGB(222, 80, 30), Color3.fromRGB(255, 246, 220), Color3.fromRGB(154, 52, 16) },
	red = { Color3.fromRGB(255, 160, 172), Color3.fromRGB(184, 36, 66), Color3.fromRGB(255, 224, 102), Color3.fromRGB(122, 16, 40) },
}
-- How many tickets, fanned: each one's colours, middle (shares of a square), turn (degrees) and width (a share of
-- the square; its height is 0.55 of that), back to front
local LAYOUTS = {
	[1] = { { "gold", 0.5, 0.5, -14, 0.96 } },
	[2] = { { "orange", 0.44, 0.42, -18, 0.8 }, { "gold", 0.55, 0.58, -4, 0.82 } },
	[3] = { { "red", 0.38, 0.36, -26, 0.74 }, { "orange", 0.48, 0.49, -12, 0.76 }, { "gold", 0.58, 0.62, 2, 0.78 } },
	[5] = {
		{ "red", 0.32, 0.3, -34, 0.66 },
		{ "orange", 0.4, 0.39, -22, 0.68 },
		{ "red", 0.48, 0.48, -10, 0.7 },
		{ "orange", 0.56, 0.57, 2, 0.72 },
		{ "gold", 0.63, 0.66, 12, 0.74 },
	},
}
local CREAM = Color3.fromRGB(255, 246, 220)
local INK = Color3.fromRGB(14, 8, 4)
local WHITE = Color3.new(1, 1, 1)

local Art = nil -- the screens' images (ReplicatedStorage.UI.Art), for the star

local function rounded(object: GuiObject, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(radius, 0)
	corner.Parent = object
end

local function outlined(object: GuiObject, thickness: number)
	local rim = Instance.new("UIStroke")
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Color = INK
	rim.Thickness = thickness
	rim:SetAttribute("PxThickness", thickness)
	rim.Parent = object
end

-- A plain frame of a ticket, at x, y by w, h (shares of its parent), anchored at its middle
local function shape(name: string, color: Color3, x: number, y: number, w: number, h: number, z: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BorderSizePixel = 0
	frame.BackgroundColor3 = color
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(x, y)
	frame.Size = UDim2.fromScale(w, h)
	frame.ZIndex = z
	return frame
end

local function ticket(spec, outline: number, z: number): Frame
	local colors = COLORS[spec[1]]
	local card = shape("Ticket", WHITE, spec[2], spec[3], spec[5], spec[5] * 0.55, z)
	card.Rotation = spec[4]
	rounded(card, 0.18)
	local face = Instance.new("UIGradient")
	face.Rotation = 90
	face.Color = ColorSequence.new(colors[1], colors[2])
	face.Parent = card
	outlined(card, outline)

	local gloss = shape("Gloss", WHITE, 0.5, 0.25, 0.92, 0.38, z + 1)
	rounded(gloss, 0.3)
	local fade = Instance.new("UIGradient")
	fade.Rotation = 90
	fade.Transparency = NumberSequence.new(0.55, 1)
	fade.Parent = gloss
	gloss.Parent = card

	for i = 0, 3 do
		local dash = shape("Perforation", colors[4], 0.7, 0.18 + i * 0.2, 0.03, 0.12, z + 1)
		rounded(dash, 0.5)
		dash.Parent = card
	end
	for _, y in { 0.38, 0.6 } do
		local bar = shape("Stub", CREAM, 0.85, y, 0.14, 0.1, z + 1)
		rounded(bar, 0.5)
		outlined(bar, outline * 0.6)
		bar.Parent = card
	end

	local star = Instance.new("ImageLabel")
	star.Name = "Star"
	star.BackgroundTransparency = 1
	star.AnchorPoint = Vector2.new(0.5, 0.5)
	star.Position = UDim2.fromScale(0.35, 0.5)
	star.Size = UDim2.fromScale(0.34, 0.62)
	star.ScaleType = Enum.ScaleType.Fit
	star.ImageColor3 = colors[3]
	star.ZIndex = z + 2
	if not Art then
		local UI = ReplicatedStorage:FindFirstChild("UI")
		local module = UI and UI:FindFirstChild("Art")
		Art = module and require(module)
	end
	if Art then
		pcall(Art.swap, star, "g_star")
	end
	star.Parent = card
	return card
end

function drawTickets.isMoney(artName: any): boolean
	return type(artName) == "string" and MONEY[artName] ~= nil
end

function drawTickets.countFor(artName: any): number
	return (type(artName) == "string" and MONEY[artName]) or 1
end

-- `image` showing its own picture again, its tickets gone
function drawTickets.clear(image: Instance)
	local drawn = image:FindFirstChild("Tickets")
	if drawn then
		drawn:Destroy()
		if image:IsA("ImageLabel") or image:IsA("ImageButton") then
			image.ImageTransparency = 0
		end
	end
end

setmetatable(drawTickets, {
	__call = function(_, image: GuiObject, count: number?, outline: number?)
		if image:FindFirstChild("Tickets") then
			return
		end
		count = count or drawTickets.countFor(image:GetAttribute("Art"))
		if image:IsA("ImageLabel") or image:IsA("ImageButton") then
			image.ImageTransparency = 1
		end
		local square = Instance.new("Frame")
		square.Name = "Tickets"
		square.BackgroundTransparency = 1
		square.AnchorPoint = Vector2.new(0.5, 0.5)
		square.Position = UDim2.fromScale(0.5, 0.5)
		square.Size = UDim2.fromScale(1, 1)
		square.ZIndex = image.ZIndex + 1
		local fit = Instance.new("UIAspectRatioConstraint")
		fit.Parent = square
		for _, spec in LAYOUTS[count] or LAYOUTS[1] do
			ticket(spec, outline or OUTLINE, square.ZIndex + 1).Parent = square
		end
		square.Parent = image
	end,
})

return drawTickets
