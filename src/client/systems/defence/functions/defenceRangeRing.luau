--!nonstrict

--[=[
	A defence's reach, drawn on what it stands on: a pale green disc with a
	white contour, as far out as it can shoot -- or, for one that cannot shoot
	anything nearer than its dead range (a mortar), a ring from there out. Red
	while the defence being placed cannot go where it is aimed.

	  local ring = defenceRangeRing.new(name)
	  ring:place(cframe, range, deadRange)  -- nil cframe, or no range: put away
	  ring:setBlocked(blocked)
	  ring:Destroy()

	`cframe` is the footprint's centre on the top face of what it stands on.
	Drawn under the preview while placing (placementPreview), and round a placed
	defence while it is looked at (PlacedRangeController), so the two are the
	one look.
]=]

-- The disc: its colour, how see-through, its thickness, and how far it floats
-- above the surface so it does not z-fight with it
local RANGE_RING_COLOR = Color3.fromRGB(150, 235, 150)
local RANGE_RING_TRANSPARENCY = 0.55
local RANGE_RING_THICKNESS = 0.05
local RANGE_RING_LIFT = 0.1

-- The contour round the disc's edge: an outline only, like a Highlight with no
-- fill. Width in studs, so it reads the same on a small range as on a big one.
local RANGE_OUTLINE_COLOR = Color3.fromRGB(255, 255, 255)
-- The disc and its outline where the defence cannot be placed: red, like the
-- preview and the cell under it
local RANGE_BLOCKED_COLOR = Color3.fromRGB(200, 70, 70)
local RANGE_BLOCKED_OUTLINE_COLOR = Color3.fromRGB(255, 120, 120)
local RANGE_OUTLINE_TRANSPARENCY = 0
local RANGE_OUTLINE_WIDTH = 0.25

-- The disc is drawn as a GUI on a flat part rather than as a cylinder part: a
-- cylinder is rendered with a fixed number of sides, which at a defence's range
-- shows as a polygon. A rounded frame is a true circle at any size. Resolution
-- of that GUI, capped so a very long range does not ask for a huge canvas.
local RANGE_PIXELS_PER_STUD = 16
local RANGE_MAX_CANVAS = 2048

local defenceRangeRing = {}
defenceRangeRing.__index = defenceRangeRing

-- An empty circle in the middle of `disc`, drawn only by a stroke round its
-- edge -- a stroke goes outward from the edge it is on
local function strokedCircle(disc: Frame, color: Color3, transparency: number, zIndex: number): (Frame, UIStroke)
	local circle = Instance.new("Frame")
	circle.AnchorPoint = Vector2.new(0.5, 0.5)
	circle.Position = UDim2.fromScale(0.5, 0.5)
	circle.BackgroundTransparency = 1
	circle.ZIndex = zIndex
	circle.Visible = false
	circle.Parent = disc

	local round = Instance.new("UICorner")
	round.CornerRadius = UDim.new(0.5, 0)
	round.Parent = circle

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = color
	stroke.Transparency = transparency
	stroke.Parent = circle
	return circle, stroke
end

function defenceRangeRing.new(name: string?)
	-- The part only carries the GUI that draws the disc; it is never seen itself
	local part = Instance.new("Part")
	part.Name = name or "DefenceRange"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.LightInfluence = 0
	gui.Parent = part

	local disc = Instance.new("Frame")
	disc.Size = UDim2.fromScale(1, 1)
	disc.BackgroundColor3 = RANGE_RING_COLOR
	disc.BackgroundTransparency = RANGE_RING_TRANSPARENCY
	disc.BorderSizePixel = 0
	disc.Parent = gui

	-- Half the frame's size as the corner radius makes the square a circle
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = disc

	-- The contour. Border mode draws it along the rounded edge of the frame.
	local outline = Instance.new("UIStroke")
	outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	outline.Color = RANGE_OUTLINE_COLOR
	outline.Transparency = RANGE_OUTLINE_TRANSPARENCY
	outline.Parent = disc

	-- With a dead range -- a mortar, which cannot shoot anything nearer -- the
	-- disc is a ring: its fill left off, and the band drawn instead as one wide
	-- stroke round the hole (a frame cannot have a hole cut in it, but a wide
	-- stroke round an empty circle is a ring), with a contour of its own along
	-- the hole's edge
	local band, bandStroke = strokedCircle(disc, RANGE_RING_COLOR, RANGE_RING_TRANSPARENCY, 1)
	local holeEdge, holeOutline = strokedCircle(disc, RANGE_OUTLINE_COLOR, RANGE_OUTLINE_TRANSPARENCY, 2)

	return setmetatable({
		_part = part,
		_gui = gui,
		_disc = disc,
		_outline = outline,
		_band = band,
		_bandStroke = bandStroke,
		_holeEdge = holeEdge,
		_holeOutline = holeOutline,
	}, defenceRangeRing)
end

-- Sits the disc on the surface at `cframe` (the footprint's centre on the
-- surface's top face), `range` studs out, or puts it away when there is
-- nothing to show
function defenceRangeRing:place(cframe: CFrame?, range: number?, deadRange: number?)
	local part = self._part
	if not cframe or type(range) ~= "number" or range <= 0 then
		part.Parent = nil
		return
	end

	local diameter = range * 2
	local pixelsPerStud = math.min(RANGE_PIXELS_PER_STUD, RANGE_MAX_CANVAS / diameter)
	self._gui.PixelsPerStud = pixelsPerStud
	self._outline.Thickness = RANGE_OUTLINE_WIDTH * pixelsPerStud

	-- Nearer than this it cannot shoot, so nothing is drawn there: the disc
	-- becomes a ring from here out to its range
	local dead = if type(deadRange) == "number" and deadRange > 0 then math.min(deadRange, range) else 0
	self._disc.BackgroundTransparency = if dead > 0 then 1 else RANGE_RING_TRANSPARENCY
	self._band.Visible = dead > 0
	self._holeEdge.Visible = dead > 0
	if dead > 0 then
		-- Sizes as shares of the disc, which is the range across
		self._band.Size = UDim2.fromScale(dead / range, dead / range)
		self._bandStroke.Thickness = (range - dead) * pixelsPerStud
		-- Its contour just inside the hole, as the outer one is just outside
		-- the disc
		local edge = math.max(dead - RANGE_OUTLINE_WIDTH, 0) / range
		self._holeEdge.Size = UDim2.fromScale(edge, edge)
		self._holeOutline.Thickness = RANGE_OUTLINE_WIDTH * pixelsPerStud
	end

	part.Size = Vector3.new(diameter, RANGE_RING_THICKNESS, diameter)
	part.CFrame = cframe * CFrame.new(0, RANGE_RING_LIFT + RANGE_RING_THICKNESS / 2, 0)
	part.Parent = workspace
end

-- Red for a spot the defence cannot go, green otherwise
function defenceRangeRing:setBlocked(blocked: boolean)
	self._disc.BackgroundColor3 = if blocked then RANGE_BLOCKED_COLOR else RANGE_RING_COLOR
	self._outline.Color = if blocked then RANGE_BLOCKED_OUTLINE_COLOR else RANGE_OUTLINE_COLOR
	self._bandStroke.Color = self._disc.BackgroundColor3
	self._holeOutline.Color = self._outline.Color
end

function defenceRangeRing:Destroy()
	self._part:Destroy()
end

return defenceRangeRing
