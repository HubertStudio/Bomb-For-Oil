--!nonstrict

--[=[
	The defence grid as a board on the barracks' defence map
	(BarracksViewController): one sand tile for each cell PlacementGrid places
	on -- so every defence stands on its tiles -- on a dark board with a gold
	rim, drawn rather than lit so it reads the same at any time of day; and
	the side the zombies come from marked at its +X edge.

	  local board = BarracksViewGrid.new(surface, folder)
	  board.centre               the middle of its top face
	  board.sizeX, board.sizeZ   its extent along the world's X and Z, rim
	                             included (what the camera frames)
	  board:enter(instant?, onReady?)   the board up, its tiles rippling in from
	                             the middle, a light sweeping across them once
	                             (instant: all there at once, for a grown grid)
	  board:leave()
	  board:destroy()

	nil from new when `surface` has no grid on it.
]=]

local TweenService = game:GetService("TweenService")

local PlacementGrid = shared("PlacementGrid")
local UiArt = shared("UiArt")
local UiDraw = shared("UiDraw")

local BarracksViewGrid = {}
BarracksViewGrid.__index = BarracksViewGrid

local C = UiDraw.Colors
local LABEL = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)

local CELL = PlacementGrid.CELL_SIZE

-- The board round the cells, and how far it sits over the pad: its own height
-- under every defence's foot, too little to see
local RIM = 1.75 -- studs of board round the outermost cells
local THICK = 0.05
local LIFT = 0.02

-- Its drawing's resolution: as fine as fits a canvas this wide, in pixels a stud
local CANVAS = 1700
local PPS_MIN, PPS_MAX = 10, 20

-- The look: sand tiles, a gap of dark board between them, a gold rim
local TILE_TOP = Color3.fromRGB(242, 190, 126)
local TILE_BOTTOM = Color3.fromRGB(219, 158, 94)
local TILE_GAP = 0.09 -- of a cell
local TILE_ROUND = 0.16
local BOARD = Color3.fromRGB(46, 28, 14)
local RIM_GOLD = Color3.fromRGB(226, 168, 67)

-- The tiles coming in: each this long, the furthest from the middle that much later
local TILE_IN = TweenInfo.new(0.32, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local RIPPLE = 0.5
local BOARD_IN = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local OUT = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
-- The light across the tiles, once, as they arrive
local SWEEP = TweenInfo.new(1.1, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
local SWEEP_DELAY = 0.35
-- A board drawn at once (enter's `instant`) says it is ready by then at the latest
local READY_LATEST = 0.5

-- The zombies' side: a chip just past the board's +X edge
local ZOMBIE_WORDS = "ZOMBIE SIDE"
local ZOMBIE_COLOR = Color3.fromRGB(255, 136, 112)
-- The chip, in the 900 pixel tall design: its skull and words side by side in
-- its middle, and it only as wide as they are and its padding (the user,
-- 11-20: it "looks bad and its not centered" -- the words sat to the left of
-- a chip with 48 pixels empty past them); and the room the billboard leaves it
local CHIP_H, CHIP_PAD, CHIP_GAP, CHIP_ROOM = 38, 14, 8, 196
local SKULL_SIZE, WORDS_SIZE = 20, 17

-- Red over the whole board, its rim with it, while a defence dragged off it
-- would be sold if let go (the user, 11-20: "make something visually to
-- represent that, like the grid red")
local SELL_COLOR = Color3.fromRGB(226, 64, 52)
local SELL_SHOWN = 0.55
local SELL_FADE = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function frame(name: string, color: Color3, parent: Instance): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.BorderSizePixel = 0
	f.BackgroundColor3 = color
	f.Parent = parent
	return f
end

local function corner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

function BarracksViewGrid.new(surface: Instance, folder: Instance)
	local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(surface)
	if not surfaceCFrame then
		return nil
	end
	local countX, countZ = PlacementGrid.getBounds(surfaceSize)
	if countX < 1 or countZ < 1 then
		return nil
	end

	local self = setmetatable({
		_folder = folder,
		_countX = countX,
		_countZ = countZ,
		_tiles = {},
		_parts = {},
	}, BarracksViewGrid)

	-- On the pad's top face, centred where its cells are centred
	local width, depth = countX * CELL + RIM * 2, countZ * CELL + RIM * 2
	local cframe = surfaceCFrame * CFrame.new(0, surfaceSize.Y / 2 + LIFT + THICK / 2, 0)
	self._cframe = cframe
	self._width, self._depth = width, depth

	-- Its extent along the world's own X and Z, for the camera
	local half = Vector3.new(width / 2, 0, depth / 2)
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local point = cframe * Vector3.new(half.X * sx, THICK / 2, half.Z * sz)
			minX, maxX = math.min(minX, point.X), math.max(maxX, point.X)
			minZ, maxZ = math.min(minZ, point.Z), math.max(maxZ, point.Z)
		end
	end
	self.centre = (cframe * CFrame.new(0, THICK / 2, 0)).Position
	self.sizeX, self.sizeZ = maxX - minX, maxZ - minZ
	self._edgeX = maxX
	return self
end

-- The board's part and its drawing
function BarracksViewGrid:_build()
	local part = Instance.new("Part")
	part.Name = "BarracksViewBoard"
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(self._width, THICK, self._depth)
	part.CFrame = self._cframe
	part.Parent = self._folder
	table.insert(self._parts, part)

	local pps = math.clamp(CANVAS / math.max(self._width, self._depth), PPS_MIN, PPS_MAX)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Board"
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pps
	gui.LightInfluence = 0.15
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.ClipsDescendants = true
	gui.Parent = part
	self._gui = gui

	-- The dark board, its gold rim just inside its edge
	local base = frame("Base", BOARD, gui)
	base.Size = UDim2.fromScale(1, 1)
	base.BackgroundTransparency = 1
	corner(base, UDim.new(0, RIM * pps))
	self._base = base
	local rim = frame("Rim", BOARD, base)
	rim.BackgroundTransparency = 1
	local inset = RIM * 0.32 * pps
	rim.Position = UDim2.fromOffset(inset, inset)
	rim.Size = UDim2.new(1, -inset * 2, 1, -inset * 2)
	corner(rim, UDim.new(0, RIM * 0.7 * pps))
	local stroke = Instance.new("UIStroke")
	stroke.Color = RIM_GOLD
	stroke.Thickness = math.max(2, 0.28 * pps)
	stroke.Transparency = 1
	stroke.Parent = rim
	self._rimStroke = stroke

	-- The cells: one tile each, laid out by what the face turned out to be
	-- across and down (the face's axes are the part's, whichever way round)
	local cells = frame("Cells", BOARD, gui)
	cells.BackgroundTransparency = 1
	cells.Position = UDim2.fromOffset(RIM * pps, RIM * pps)
	cells.Size = UDim2.new(1, -RIM * pps * 2, 1, -RIM * pps * 2)
	cells.ZIndex = 2
	self._cells = cells

	-- A band of light, across the tiles once as they come in
	local sweep = frame("Sweep", Color3.new(1, 1, 1), gui)
	sweep.Size = UDim2.fromScale(1, 1)
	sweep.ZIndex = 3
	sweep.BackgroundTransparency = 0
	local band = Instance.new("UIGradient")
	band.Rotation = 25
	band.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.42, 1),
		NumberSequenceKeypoint.new(0.5, 0.55),
		NumberSequenceKeypoint.new(0.58, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	band.Offset = Vector2.new(-1.2, 0)
	band.Parent = sweep
	self._sweep = band

	-- Red over it all while a defence dragged off it would be sold (redden)
	local red = frame("Selling", SELL_COLOR, gui)
	red.Size = UDim2.fromScale(1, 1)
	red.BackgroundTransparency = 1
	red.ZIndex = 4
	corner(red, UDim.new(0, RIM * pps))
	self._red = red

	local cellPx = CELL * pps
	local gap = cellPx * TILE_GAP
	local function layOut()
		local size = cells.AbsoluteSize
		if size.X <= 0 or size.Y <= 0 or #self._tiles > 0 then
			return
		end
		local across = math.max(1, math.round(size.X / cellPx))
		local down = math.max(1, math.round(size.Y / cellPx))
		local grid = Instance.new("UIGridLayout")
		grid.CellSize = UDim2.fromOffset(cellPx - gap, cellPx - gap)
		grid.CellPadding = UDim2.fromOffset(gap, gap)
		grid.FillDirection = Enum.FillDirection.Horizontal
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = cells
		local padding = Instance.new("UIPadding")
		padding.PaddingLeft = UDim.new(0, gap / 2)
		padding.PaddingTop = UDim.new(0, gap / 2)
		padding.Parent = cells
		local midX, midY = (across - 1) / 2, (down - 1) / 2
		local far = math.sqrt(midX * midX + midY * midY)
		for row = 0, down - 1 do
			for column = 0, across - 1 do
				local tile = frame("Tile", Color3.new(1, 1, 1), cells)
				tile.LayoutOrder = row * across + column
				tile.BackgroundTransparency = 1
				tile.ZIndex = 2
				corner(tile, UDim.new(TILE_ROUND, 0))
				local shade = Instance.new("UIGradient")
				shade.Rotation = 90
				shade.Color = ColorSequence.new(TILE_TOP, TILE_BOTTOM)
				shade.Parent = tile
				local dx, dy = column - midX, row - midY
				local share = if far > 0 then math.sqrt(dx * dx + dy * dy) / far else 0
				table.insert(self._tiles, { tile = tile, delay = share * RIPPLE })
			end
		end
		if self._entered then
			self:_tilesIn()
		end
	end
	cells:GetPropertyChangedSignal("AbsoluteSize"):Connect(layOut)
	task.defer(layOut)

	self:_zombieSide()
end

-- The side the zombies come from: a chip just past the board's +X edge
function BarracksViewGrid:_zombieSide()
	local anchor = Instance.new("Part")
	anchor.Name = "ZombieSide"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Position = Vector3.new(self._edgeX + RIM * 1.1, self.centre.Y, self.centre.Z)
	anchor.Parent = self._folder
	table.insert(self._parts, anchor)

	-- Sized for the 900 pixel tall design, scaled to the screen like the panels
	local camera = workspace.CurrentCamera
	local scale = math.clamp((if camera then camera.ViewportSize.Y else 900) / 900, 0.7, 1.6)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "ZombieSide"
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.Size = UDim2.fromOffset(CHIP_ROOM * scale, CHIP_H * scale)
	billboard.Adornee = anchor
	billboard.Parent = anchor
	-- In the billboard's middle, as wide as what it holds
	local chip = Instance.new("ImageLabel")
	chip.Name = "Chip"
	chip.BackgroundTransparency = 1
	chip.AnchorPoint = Vector2.new(0.5, 0.5)
	chip.Position = UDim2.fromScale(0.5, 0.5)
	chip.Size = UDim2.fromOffset(0, CHIP_H)
	chip.AutomaticSize = Enum.AutomaticSize.X
	local chipScale = Instance.new("UIScale")
	chipScale.Scale = scale
	chipScale.Parent = chip
	chip.ScaleType = Enum.ScaleType.Slice
	chip.ImageTransparency = 1
	UiArt.swap(chip, "chip")
	chip.SliceScale = 0.5
	chip.Parent = billboard
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, CHIP_PAD)
	padding.PaddingRight = UDim.new(0, CHIP_PAD)
	padding.Parent = chip
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, CHIP_GAP)
	layout.Parent = chip
	local skull = Instance.new("ImageLabel")
	skull.Name = "Skull"
	skull.BackgroundTransparency = 1
	skull.LayoutOrder = 1
	skull.Size = UDim2.fromOffset(SKULL_SIZE, SKULL_SIZE)
	skull.ScaleType = Enum.ScaleType.Fit
	skull.ImageColor3 = ZOMBIE_COLOR
	skull.ImageTransparency = 1
	UiArt.swap(skull, "g_skull")
	skull.Parent = chip
	local words = Instance.new("TextLabel")
	words.Name = "Words"
	words.BackgroundTransparency = 1
	words.LayoutOrder = 2
	words.Size = UDim2.fromOffset(0, CHIP_H)
	words.AutomaticSize = Enum.AutomaticSize.X
	words.FontFace = LABEL
	words.Text = ZOMBIE_WORDS
	words.TextSize = WORDS_SIZE
	words.TextColor3 = ZOMBIE_COLOR
	words.TextTransparency = 1
	words.TextXAlignment = Enum.TextXAlignment.Center
	local outline = Instance.new("UIStroke")
	outline.Color = C.Ink
	outline.Thickness = 1.5
	outline.Transparency = 1
	outline.Parent = words
	words.Parent = chip
	self._zombie = { chip = chip, skull = skull, words = words, outline = outline }
end

function BarracksViewGrid:_tilesIn()
	for _, entry in self._tiles do
		if self._instant then
			entry.tile.BackgroundTransparency = 0
		else
			local info =
				TweenInfo.new(TILE_IN.Time, TILE_IN.EasingStyle, TILE_IN.EasingDirection, 0, false, entry.delay)
			TweenService:Create(entry.tile, info, { BackgroundTransparency = 0 }):Play()
		end
	end
	if self._sweep then
		local info = TweenInfo.new(
			SWEEP.Time,
			SWEEP.EasingStyle,
			SWEEP.EasingDirection,
			0,
			false,
			if self._instant then 0 else SWEEP_DELAY
		)
		self._sweep.Offset = Vector2.new(-1.2, 0)
		TweenService:Create(self._sweep, info, { Offset = Vector2.new(1.2, 0) }):Play()
	end
	self:_ready()
end

-- Its tiles down: whoever waits on that told, once
function BarracksViewGrid:_ready()
	local onReady = self._onReady
	self._onReady = nil
	if onReady then
		onReady()
	end
end

--[=[
	The board up: its tiles rippling in from the middle, and a light sweeping
	across them once. `instant` -- the board grown while the map is up -- has
	all of it there at once but the light, and `onReady` is called once its
	tiles are down (they are laid a frame on, as its face is measured), so the
	board it replaces can go then and not a frame before.
]=]
function BarracksViewGrid:enter(instant: boolean?, onReady: (() -> ())?)
	self._entered = true
	self._instant = instant == true
	self._onReady = onReady
	self:_build()
	local zombie = self._zombie
	if self._instant then
		self._base.BackgroundTransparency = 0
		self._rimStroke.Transparency = 0
		zombie.chip.ImageTransparency = 0.05
		zombie.skull.ImageTransparency = 0
		zombie.words.TextTransparency = 0
		zombie.outline.Transparency = 0
	else
		TweenService:Create(self._base, BOARD_IN, { BackgroundTransparency = 0 }):Play()
		TweenService:Create(self._rimStroke, BOARD_IN, { Transparency = 0 }):Play()
		TweenService:Create(zombie.chip, BOARD_IN, { ImageTransparency = 0.05 }):Play()
		TweenService:Create(zombie.skull, BOARD_IN, { ImageTransparency = 0 }):Play()
		TweenService:Create(zombie.words, BOARD_IN, { TextTransparency = 0 }):Play()
		TweenService:Create(zombie.outline, BOARD_IN, { Transparency = 0 }):Play()
	end
	if #self._tiles > 0 then
		self:_tilesIn()
	end
	-- Told in the end even if its tiles never come (a face never measured)
	if onReady then
		task.delay(READY_LATEST, function()
			self:_ready()
		end)
	end
end

--[=[
	The board red over its tiles, its rim red with it -- or back as it was:
	while a defence dragged off it would be sold where it is let go
	(BarracksViewController).
]=]
function BarracksViewGrid:redden(on: boolean)
	if not self._red or self._reddened == on then
		return
	end
	self._reddened = on
	TweenService:Create(self._red, SELL_FADE, { BackgroundTransparency = if on then SELL_SHOWN else 1 }):Play()
	if self._rimStroke then
		self._rimStroke.Color = if on then SELL_COLOR else RIM_GOLD
	end
end

function BarracksViewGrid:leave()
	self:redden(false)
	if self._base then
		TweenService:Create(self._base, OUT, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(self._rimStroke, OUT, { Transparency = 1 }):Play()
	end
	for _, entry in self._tiles do
		TweenService:Create(entry.tile, OUT, { BackgroundTransparency = 1 }):Play()
	end
	local zombie = self._zombie
	if zombie then
		TweenService:Create(zombie.chip, OUT, { ImageTransparency = 1 }):Play()
		TweenService:Create(zombie.skull, OUT, { ImageTransparency = 1 }):Play()
		TweenService:Create(zombie.words, OUT, { TextTransparency = 1 }):Play()
		TweenService:Create(zombie.outline, OUT, { Transparency = 1 }):Play()
	end
end

function BarracksViewGrid:destroy()
	for _, part in self._parts do
		part:Destroy()
	end
	table.clear(self._parts)
	table.clear(self._tiles)
end

return BarracksViewGrid
