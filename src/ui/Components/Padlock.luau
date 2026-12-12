--[=[
	A padlock drawn from the UI's own shapes, nothing to upload: a steel shackle over a gold body, outlined in ink
	as the screens' art is, with a soft shadow, a gloss, four rivets and a keyhole. Every part is placed in
	hundredths of the padlock's side, and its outlines are made as thick as that side asks for whenever it changes
	size, so it reads the same as the big padlock over a locked tier's guns (GearPanel) as in a tier tab. Its rivets
	show only where it's big enough for them.

	  Padlock.draw(parent, z?) -> Frame   a square padlock filling `parent` (in its middle, as big as its shorter
	                                      side allows), its parts from ZIndex z (1 by default) up
]=]

local Padlock = {}

local INK = Color3.fromRGB(14, 8, 4)
local WHITE = Color3.new(1, 1, 1)
local KEYHOLE = Color3.fromRGB(58, 28, 8)
local RIVET = Color3.fromRGB(255, 233, 168)

-- The shackle's steel, across it: dark at its edges, bright in the middle
local STEEL = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(111, 119, 135)),
	ColorSequenceKeypoint.new(0.35, Color3.fromRGB(217, 222, 232)),
	ColorSequenceKeypoint.new(0.55, WHITE),
	ColorSequenceKeypoint.new(0.8, Color3.fromRGB(169, 176, 191)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(93, 100, 116)),
})
-- The body's gold, down it, and its face's, inside its rim
local BODY = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 226, 124)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(245, 165, 36)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(199, 106, 12)),
})
local FACE = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 212, 92)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(247, 169, 43)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(224, 133, 22)),
})

-- Rivets only on a padlock at least this many pixels across: smaller, they're specks
local RIVETS_FROM = 48

function Padlock.draw(parent: Instance, z: number?): Frame
	local base = z or 1
	local box = Instance.new("Frame")
	box.Name = "Padlock"
	box.BackgroundTransparency = 1
	box.AnchorPoint = Vector2.new(0.5, 0.5)
	box.Position = UDim2.fromScale(0.5, 0.5)
	box.Size = UDim2.fromScale(1, 1)
	box.ZIndex = base
	local square = Instance.new("UIAspectRatioConstraint")
	square.Parent = box

	local strokes = {} -- { stroke, its thickness in hundredths of the side }
	local rivets = {}

	-- A part at x, y (its top left, or its middle when `centered`), w by h, all in hundredths of the side; its
	-- corners rounded by `round` (a share of its shorter side), drawn `layer` above the padlock's first
	local function part(
		name: string,
		x: number,
		y: number,
		w: number,
		h: number,
		round: number?,
		layer: number,
		centered: boolean?
	): Frame
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.BorderSizePixel = 0
		frame.BackgroundColor3 = WHITE
		frame.AnchorPoint = if centered then Vector2.new(0.5, 0.5) else Vector2.zero
		frame.Position = UDim2.fromScale(x / 100, y / 100)
		frame.Size = UDim2.fromScale(w / 100, h / 100)
		frame.ZIndex = base + layer
		if round then
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(round, 0)
			corner.Parent = frame
		end
		frame.Parent = box
		return frame
	end
	-- An outline along `frame`'s edge, `width` hundredths of the side thick, centered on the edge
	local function outline(frame: Frame, color: Color3, width: number): UIStroke
		local stroke = Instance.new("UIStroke")
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.BorderStrokePosition = Enum.BorderStrokePosition.Center
		stroke.LineJoinMode = Enum.LineJoinMode.Round
		stroke.Color = color
		stroke.Parent = frame
		table.insert(strokes, { stroke, width })
		return stroke
	end
	local function gradient(holder: Instance, colors: ColorSequence, rotation: number): UIGradient
		local shade = Instance.new("UIGradient")
		shade.Color = colors
		shade.Rotation = rotation
		shade.Parent = holder
		return shade
	end

	-- The shackle: a U of steel, outlined in ink, its foot behind the body
	local shackleInk = part("ShackleInk", 27, 9, 46, 56, 0.5, 0)
	shackleInk.BackgroundTransparency = 1
	outline(shackleInk, INK, 16)
	local shackle = part("Shackle", 27, 9, 46, 56, 0.5, 1)
	shackle.BackgroundTransparency = 1
	gradient(outline(shackle, WHITE, 10), STEEL, 0)

	-- The body, over its shadow: gold, outlined, with a brighter face inside its rim and a gloss along its top
	local shadow = part("Shadow", 13, 47, 74, 50, 0.22, 2)
	shadow.BackgroundColor3 = INK
	shadow.BackgroundTransparency = 0.65
	local body = part("Body", 13, 42, 74, 50, 0.22, 3)
	gradient(body, BODY, 90)
	outline(body, INK, 3.2)
	local face = part("Face", 19, 47.5, 62, 39, 0.18, 4)
	gradient(face, FACE, 90)
	local gloss = part("Gloss", 19, 47.5, 62, 16, 0.44, 5)
	local fade = gradient(gloss, ColorSequence.new(WHITE), 90)
	fade.Transparency = NumberSequence.new(0.45, 1)

	-- Its rivets, one by each corner of the face
	for _, spot in { { 24.5, 53 }, { 75.5, 53 }, { 24.5, 81 }, { 75.5, 81 } } do
		local rivet = part("Rivet", spot[1], spot[2], 4.8, 4.8, 0.5, 6, true)
		rivet.BackgroundColor3 = RIVET
		outline(rivet, INK, 1)
		table.insert(rivets, rivet)
	end

	-- The keyhole: a round head and a slot under it
	local hole = part("Keyhole", 50, 61.5, 12.4, 12.4, 0.5, 6, true)
	hole.BackgroundColor3 = KEYHOLE
	local slot = part("KeySlot", 47.3, 61.5, 5.4, 15, 0.41, 6)
	slot.BackgroundColor3 = KEYHOLE

	-- Outlines as thick as the padlock's size asks, rivets where they'd show
	local function fit()
		local side = math.min(box.AbsoluteSize.X, box.AbsoluteSize.Y)
		for _, entry in strokes do
			entry[1].Thickness = entry[2] * side / 100
		end
		for _, rivet in rivets do
			rivet.Visible = side >= RIVETS_FROM
		end
	end
	box:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	box.Parent = parent
	fit()
	return box
end

return Padlock
