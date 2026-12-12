--!nonstrict

--[=[
	What the drill pumps, drawn on its model: on every part named
	ProductionInfo in it (the user, 11-27: "i want the exact same one on the
	drill model in the parts called ProductInfo, write there the config info
	of that level (the production)" -- then "ProductionInfo is how the part is
	called"). PRODUCTION over the amount a second -- "20 /sec" -- on a
	near-black board in a gold rim, drawn in the HUD's kit (UiBuild).

	On the face its Face attribute names, else on both of its broad upright
	faces (surfaceFaces). The board fills the face, whatever its shape; the
	words keep the picture's size, in its middle. Drawn once on a model: a
	level-up builds a new model (DrillController), drawn on in its turn.

	  ProductionInfoBoard.drawOn(model, perSecond)
]=]

local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local UiPixelScale = shared("UiPixelScale")
local surfaceFaces = shared("surfaceFaces")

local C, F = UiDraw.Colors, UiDraw.Fonts

local PART_NAME = "ProductionInfo"
local GUI_NAME = "ProductionInfoGui"
local TITLE = "PRODUCTION"
local UNIT = "/sec"

-- ---------------------------------------------------------------------------- layout, in design pixels

-- Measured off the user's picture (11-27), which is 267 across and 128 down
local REF_W, REF_H = 267, 128
-- The frame: an ink outline, the gold rim inside it, and its corners
local OUTLINE, RIM, RADIUS = 1.5, 3, 19
-- The rim lit from above, pale gold to orange; the body a deep oxblood that
-- darkens to black at the bottom
local RIM_COLORS = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 210, 134)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(228, 154, 70)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(206, 108, 24)),
})
local BODY_COLORS = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(34, 2, 0)),
	ColorSequenceKeypoint.new(0.4, Color3.fromRGB(31, 1, 0)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(5, 0, 0)),
})
-- The name: its middle this far from the top, its size and outline
local TITLE_Y, TITLE_SIZE, TITLE_OUTLINE = 21, 21, 2
-- The amount and its unit after it, on the one baseline: their middle this
-- far from the top, their sizes, the outline round both
local AMOUNT_Y, AMOUNT_SIZE, UNIT_SIZE, AMOUNT_OUTLINE = 73, 97, 50, 3
-- Kept this far in from the rim
local PAD = 12
-- About how wide a digit is at size 1, and the unit with the space before
-- it: a long amount is drawn smaller to fit across
local DIGIT_EM, UNIT_EM = 0.49, 1.82

-- Roblox draws no text bigger than TEXT_LIMIT of a canvas's pixels: the
-- canvas is drawn as fine as the amount at its biggest allows
local TEXT_LIMIT = 98
local SCALE = TEXT_LIMIT / AMOUNT_SIZE
-- Not drawn further off than this
local DRAW_DISTANCE = 120

local function rect(x: number, y: number, w: number, h: number, ax: number?, ay: number?)
	return { x = x, y = y, w = w, h = h, ax = ax, ay = ay }
end

--[=[
	The design a face of `size` (studs) is drawn at: the picture's height and
	as wide as the face's shape makes it -- or, for a face narrower than the
	picture, its width and as tall as the shape makes it. Either way the
	board fills the face and the words stay the picture's size.
]=]
local function designFor(size: Vector2): Vector2
	if size.X <= 0 or size.Y <= 0 then
		return Vector2.new(REF_W, REF_H)
	end
	local aspect = size.X / size.Y
	if aspect >= REF_W / REF_H then
		return Vector2.new(REF_H * aspect, REF_H)
	end
	return Vector2.new(REF_W, REF_W / aspect)
end

-- "20", "2.5", "12,500", "1.2M"
local function amountText(n: number): string
	if math.abs(n) >= 100000 then
		return UiDraw.short(n)
	end
	return UiDraw.amount(math.floor(n * 100 + 0.5) / 100)
end

-- ---------------------------------------------------------------------------- drawing

-- One of the frame's layers, `inset` in from the board's edge, its colour
-- from top to bottom
local function layer(root: Frame, design: Vector2, name: string, inset: number, z: number, colors: ColorSequence?)
	local frame = UiBuild.box(root, rect(inset, inset, design.X - 2 * inset, design.Y - 2 * inset), name)
	frame.BackgroundTransparency = 0
	frame.BackgroundColor3 = if colors then Color3.new(1, 1, 1) else C.Ink
	frame.ZIndex = z
	UiBuild.corner(frame, UDim.new(0, math.max(RADIUS - inset, 0) * SCALE))
	if colors then
		local gradient = Instance.new("UIGradient")
		gradient.Color = colors
		gradient.Rotation = 90
		gradient.Parent = frame
	end
	return frame
end

local function drawFace(part: BasePart, face: Enum.NormalId, perSecond: number)
	local design = designFor(surfaceFaces.size(part, face))
	local gui = Instance.new("SurfaceGui")
	gui.Name = GUI_NAME
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = design * SCALE
	-- Unlit, as the HUD is and the drill's upgrade board is
	gui.LightInfluence = 0
	gui.Brightness = 1
	gui.AlwaysOnTop = false
	gui.MaxDistance = DRAW_DISTANCE
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	-- Nothing on it to press: clicks go through to the game
	gui.Active = false
	gui.Parent = part
	UiPixelScale.watch(gui)

	local w, h = design.X, design.Y
	local root = UiBuild.board(gui, "Board", design)

	layer(root, design, "Outline", 0, 1)
	layer(root, design, "Rim", OUTLINE, 2, RIM_COLORS)
	local body = layer(root, design, "Body", OUTLINE + RIM, 3, BODY_COLORS)
	-- The dark seam where the body meets the rim
	UiBuild.stroke(body, 1, C.Ink, 0.3)

	-- The words, the picture's size, in the middle of a face taller than it
	local top = (h - REF_H) / 2
	local room = w - 2 * (OUTLINE + RIM + PAD)

	UiBuild.text(root, rect(w / 2, top + TITLE_Y, room, TITLE_SIZE * 1.4, 0.5, 0.5), {
		text = TITLE,
		size = TITLE_SIZE,
		font = F.Title,
		color = C.Title,
		outline = TITLE_OUTLINE,
		name = "Title",
		z = 5,
	})

	-- The unit smaller after the amount, on its baseline: one line of rich
	-- text, its unit's size in the canvas's pixels (it is not scaled with the
	-- label's TextSize)
	local words = amountText(perSecond)
	local fit = math.min(1, room / (#words * DIGIT_EM * AMOUNT_SIZE + UNIT_EM * UNIT_SIZE))
	local amountSize, unitSize = AMOUNT_SIZE * fit, UNIT_SIZE * fit
	UiBuild.text(root, rect(w / 2, top + AMOUNT_Y, room, AMOUNT_SIZE * 1.2, 0.5, 0.5), {
		text = ('%s<font size="%d"> %s</font>'):format(words, math.round(unitSize * SCALE), UNIT),
		rich = true,
		size = amountSize,
		font = F.Label,
		color = C.White,
		outline = AMOUNT_OUTLINE,
		name = "Amount",
		z = 5,
	})
end

-- ---------------------------------------------------------------------------- the module

--[=[
	The part a board goes on for what is named ProductionInfo: itself when it is
	a part, else -- a model or a folder of that name -- the part in it with
	the broadest upright face.
]=]
local function boardPart(named: Instance): BasePart?
	if named:IsA("BasePart") then
		return named
	end
	local best, bestArea = nil, 0
	for _, part in named:GetDescendants() do
		if part:IsA("BasePart") then
			local size = part.Size
			local area = math.max(size.X, size.Z) * size.Y
			if area > bestArea then
				best, bestArea = part, area
			end
		end
	end
	return best
end

local ProductionInfoBoard = {}

-- Every ProductionInfo in `container` drawn on, afresh: PRODUCTION, `perSecond`
-- /sec. How many it was drawn on: none when it has no ProductionInfo at all.
function ProductionInfoBoard.drawOn(container: Instance, perSecond: number): number
	local drawn = 0
	for _, named in container:GetDescendants() do
		local part = if named.Name == PART_NAME then boardPart(named) else nil
		if part then
			for _, old in part:GetChildren() do
				if old.Name == GUI_NAME and old:IsA("SurfaceGui") then
					old:Destroy()
				end
			end
			for _, face in surfaceFaces.of(part) do
				drawFace(part, face, perSecond)
			end
			drawn += 1
		end
	end
	return drawn
end

return ProductionInfoBoard
