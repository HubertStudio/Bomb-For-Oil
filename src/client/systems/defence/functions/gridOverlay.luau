--!nonstrict

--[=[
	A visible grid drawn on the Placeble surface being aimed at.

	The lines are built from PlacementGrid's own cell size and surface frame, so
	what is drawn is exactly what the server will accept -- if the grid looks
	crooked against the platform, the placement is crooked too, and the overlay
	is the thing that shows it rather than hiding it behind a preview model.
]=]

local PlacementGrid = shared("PlacementGrid")

-- Where the lines live, so they are not loose children of workspace
local FOLDER_NAME = "PlacementGridOverlay"

-- Line cross-section. Kept well under the cell size or a fine grid reads as a
-- solid slab rather than as lines.
local LINE_WIDTH = 0.05
local LINE_HEIGHT = 0.04

-- Lifted off the surface by this, or the lines z-fight with the deck they are
-- drawn on and flicker as the camera moves
local LIFT = 0.02

local LINE_COLOR = Color3.fromRGB(255, 255, 255)
local LINE_TRANSPARENCY = 0.35

-- How the grid fades out with distance from the cell being aimed at.
--
-- A line is one part running the width of the window, so it can only carry one
-- transparency -- the fade is therefore by how far that line is from the cursor
-- along its own axis, which reads as the grid softening outwards in every
-- direction once the two sets are drawn over each other.
--
-- It also hides the edge of the window: the outermost lines reach FADE_TO just
-- as they run out, so the grid ends by disappearing rather than by stopping.
local FADE_TO = 1

-- How far out the fade runs, in cells. Independent of the window: the lines past
-- this are already invisible, so the window only has to be a little wider than
-- the fade rather than as wide as the platform.
--
-- This is the dial for how tight the pool of grid around the cursor is. Smaller
-- concentrates it; larger spreads it back out toward a flat grid.
local FADE_RADIUS_CELLS = 14

-- Shape of the falloff across that radius. Near 1 it is a straight ramp; above
-- it the grid stays crisp around the cursor and drops off a cliff further out;
-- below it the drop starts immediately and levels off, which is what makes the
-- effect read as strong rather than gradual.
local FADE_CURVE = 0.9

-- The cell under the cursor, filled so the snap is readable at a glance
local HIGHLIGHT_COLOR = Color3.fromRGB(120, 220, 255)
-- ...and red when those cells cannot be built on, the same as the preview
local BLOCKED_COLOR = Color3.fromRGB(200, 70, 70)
local HIGHLIGHT_TRANSPARENCY = 0.6

-- How many cells either side of the aimed one get lines.
--
-- The grid used to be drawn across the whole platform, which does not survive a
-- one stud cell: a 400 stud deck is 800 lines, and at that density they sit one
-- stud apart across the entire surface and read as a grey slab rather than as a
-- grid. Drawing a window around the cursor is both far cheaper and clearer --
-- the lines are only useful where you are actually aiming.
--
-- The parts are made once and moved as the cursor travels, so the window costs
-- the same on a platform of any size.
--
-- Only a little wider than FADE_RADIUS_CELLS below, since everything past that
-- is drawn fully transparent -- there is nothing to gain from carrying lines
-- that cannot be seen.
local WINDOW_RADIUS_CELLS = 16

-- Backstop for a surface that is somehow still enormous after the window is
-- applied -- a cell size far below one, say. Reaching this is a misconfiguration
-- rather than a big platform, which the window handles on its own now.
local MAX_LINES = 800

-- What the surface itself fades to while its grid is up. Placeble platforms sit
-- invisible until then, so the deck appearing is what says "you can build here".
local SURFACE_VISIBLE_TRANSPARENCY = 0

--[=[
	The part that carries a surface's appearance.

	A Placeble is normally a Model, and it is the PrimaryPart that gets shown and
	hidden -- the rest of the model, whatever it is, is left alone.
]=]
local function getSurfacePart(surface: Instance): BasePart?
	if surface:IsA("BasePart") then
		return surface
	end

	if surface:IsA("Model") then
		return surface.PrimaryPart
	end

	return nil
end

local gridOverlay = {}
gridOverlay.__index = gridOverlay

local function getFolder(): Folder
	local folder = workspace:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = workspace
	end
	return folder
end

--[=[
	One overlay part, set up so it cannot interfere with anything.

	Every spatial query in the placement flow -- the aim ray, the blocked test --
	would otherwise hit these, and the grid would report itself as an obstacle.
]=]
local function makePart(name: string): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

function gridOverlay.new()
	local self = setmetatable({}, gridOverlay)

	self._folder = getFolder()
	self._surface = nil
	self._lines = {}

	-- The window's own state, so Highlight can slide the lines along without
	-- asking the surface for its frame again every time the cursor moves a cell
	self._linesX = {}
	self._linesZ = {}
	self._windowCellX = nil
	self._windowCellZ = nil
	self._focusX = nil
	self._focusZ = nil

	-- The revealed surface's part and the transparency it had before, so hiding
	-- puts back exactly what was there rather than a guess at it
	self._surfacePart = nil
	self._surfaceTransparency = nil

	-- Built once and moved, rather than created and destroyed per cell as the
	-- cursor travels
	self._highlight = makePart("Cell")
	self._highlight.Color = HIGHLIGHT_COLOR
	self._highlight.Transparency = HIGHLIGHT_TRANSPARENCY
	self._highlight.Size = Vector3.new(PlacementGrid.CELL_SIZE, LINE_HEIGHT, PlacementGrid.CELL_SIZE)

	return self
end

function gridOverlay:_clearLines()
	for _, line in self._lines do
		line:Destroy()
	end
	table.clear(self._lines)
	table.clear(self._linesX)
	table.clear(self._linesZ)

	self._windowCellX = nil
	self._windowCellZ = nil
	self._focusX = nil
	self._focusZ = nil

	-- Cleared too, or a Highlight arriving after a build that gave up would
	-- slide lines that no longer exist against the frame of the previous surface
	self._surfaceCFrame = nil
	self._surfaceSize = nil
end

--[=[
	Shows the surface the grid is being drawn on.

	The transparency it had is kept rather than assumed, so hiding restores the
	hidden state something else put it in -- the Placeble tag observer sets these
	invisible, and this has to hand them back that way.
]=]
function gridOverlay:_revealSurface(surface: Instance)
	local part = getSurfacePart(surface)
	-- Already showing after a rebuild for a resize (_refit): taking its
	-- transparency again would keep the shown one as what to hide it back to
	if not part or part == self._surfacePart then
		return
	end

	self._surfacePart = part
	self._surfaceTransparency = part.Transparency
	part.Transparency = SURFACE_VISIBLE_TRANSPARENCY
end

function gridOverlay:_hideSurface()
	local part = self._surfacePart
	if not part then
		return
	end

	-- Guards against the surface having been destroyed while it was revealed
	if part.Parent then
		part.Transparency = self._surfaceTransparency or 1
	end

	self._surfacePart = nil
	self._surfaceTransparency = nil
end

--[=[
	Draws the cell boundaries of `surface`.

	Lines run the full extent of the surface at every multiple of the cell size,
	measured in the surface's own space -- so a rotated platform gets a grid
	that turns with it rather than one aligned to the world axes.
]=]
function gridOverlay:_build(surface: Instance)
	local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(surface)
	if not surfaceCFrame then
		return
	end

	local cell = PlacementGrid.CELL_SIZE
	local countX, countZ, originX, originZ = PlacementGrid.getBounds(surfaceSize)

	if countX < 1 or countZ < 1 then
		warn(
			("gridOverlay: %s is %.1f x %.1f, too small to hold a %d stud cell")
				:format(surface.Name, surfaceSize.X, surfaceSize.Z, cell)
		)
		return
	end

	-- How much of the grid is drawn at once. A platform smaller than the window
	-- is drawn whole, exactly as before -- the window only bites on the big ones.
	local windowX = math.min(countX, WINDOW_RADIUS_CELLS * 2)
	local windowZ = math.min(countZ, WINDOW_RADIUS_CELLS * 2)

	-- One more boundary than there are cells, counting both outer edges
	local count = (windowX + 1) + (windowZ + 1)
	if count > MAX_LINES then
		warn(
			("gridOverlay: %s needs %d lines at a cell size of %d -- too many to draw")
				:format(surface.Name, count, cell)
		)
		return
	end

	-- Everything _slide needs, kept rather than re-derived per cursor move
	self._cell = cell
	self._countX, self._countZ = countX, countZ
	self._windowX, self._windowZ = windowX, windowZ
	self._originX, self._originZ = originX, originZ
	self._surfaceCFrame = surfaceCFrame
	self._surfaceSize = surfaceSize
	self._lineY = surfaceSize.Y / 2 + LIFT + LINE_HEIGHT / 2

	-- Running along Z, spaced out along X
	for _ = 0, windowX do
		local line = makePart("GridX")
		line.Color = LINE_COLOR
		-- Starts invisible; _slide fades it in to wherever it lands
		line.Transparency = FADE_TO
		line.Size = Vector3.new(LINE_WIDTH, LINE_HEIGHT, windowZ * cell)
		line.Parent = self._folder
		table.insert(self._lines, line)
		table.insert(self._linesX, line)
	end

	-- Running along X, spaced out along Z
	for _ = 0, windowZ do
		local line = makePart("GridZ")
		line.Color = LINE_COLOR
		line.Transparency = FADE_TO
		line.Size = Vector3.new(windowX * cell, LINE_HEIGHT, LINE_WIDTH)
		line.Parent = self._folder
		table.insert(self._lines, line)
		table.insert(self._linesZ, line)
	end

	-- Somewhere to start before the first Highlight lands
	self:_slide(math.floor(countX / 2), math.floor(countZ / 2))

	-- Last, so the deck only appears when there is a grid on it to see. Every
	-- path that gives up above leaves it hidden.
	self:_revealSurface(surface)
end

--[=[
	Moves the window so it is centred on the cell being aimed at.

	The lines are never rebuilt, only repositioned -- the cursor crosses hundreds
	of cells on one platform and creating parts for each would be far worse than
	the whole-surface grid this replaced.

	Clamped to the grid, so the window sits flush against an edge rather than
	hanging off it and drawing lines where there are no cells.
]=]
function gridOverlay:_slide(centreX: number, centreZ: number)
	if not self._surfaceCFrame then
		return
	end

	-- Keyed on the aimed cell rather than on the window. The window only shifts
	-- every so often, but the fade has to follow the cursor the whole time --
	-- and this still skips the work on the many frames the cursor spends inside
	-- one cell.
	if centreX == self._focusX and centreZ == self._focusZ then
		return
	end

	self._focusX, self._focusZ = centreX, centreZ

	local windowX, windowZ = self._windowX, self._windowZ

	local startX = math.clamp(centreX - math.floor(windowX / 2), 0, self._countX - windowX)
	local startZ = math.clamp(centreZ - math.floor(windowZ / 2), 0, self._countZ - windowZ)

	-- Repositioning is the expensive half and only needed when the window has
	-- actually moved to a different block of cells; the fade below runs either way
	local moved = startX ~= self._windowCellX or startZ ~= self._windowCellZ
	self._windowCellX, self._windowCellZ = startX, startZ

	local cell = self._cell
	local y = self._lineY

	-- The window's middle on the other axis, since each line spans only the
	-- window rather than the whole platform now
	local midZ = self._originZ + (startZ + windowZ / 2) * cell
	local midX = self._originX + (startX + windowX / 2) * cell

	local reach = math.max(FADE_RADIUS_CELLS, 1)

	for k, line in self._linesX do
		local index = startX + k - 1

		if moved then
			line.CFrame = self._surfaceCFrame * CFrame.new(self._originX + index * cell, y, midZ)
		end

		local fade = math.clamp(math.abs(index - centreX) / reach, 0, 1)
		line.Transparency = LINE_TRANSPARENCY + (FADE_TO - LINE_TRANSPARENCY) * fade ^ FADE_CURVE
	end

	for k, line in self._linesZ do
		local index = startZ + k - 1

		if moved then
			line.CFrame = self._surfaceCFrame * CFrame.new(midX, y, self._originZ + index * cell)
		end

		local fade = math.clamp(math.abs(index - centreZ) / reach, 0, 1)
		line.Transparency = LINE_TRANSPARENCY + (FADE_TO - LINE_TRANSPARENCY) * fade ^ FADE_CURVE
	end
end

--[=[
	Lays the lines again for a surface that has changed size or moved since
	they were laid -- the barracks growing the grid while a defence is carried
	over it -- so the new lines show without looking away first.
]=]
function gridOverlay:_refit(surfaceCFrame: CFrame, surfaceSize: Vector3)
	local laidCFrame, laidSize = self._surfaceCFrame, self._surfaceSize
	if not (laidCFrame and laidSize and self._surface) then
		return
	end
	if laidSize:FuzzyEq(surfaceSize, 1e-3) and laidCFrame.Position:FuzzyEq(surfaceCFrame.Position, 1e-3) then
		return
	end

	self:_clearLines()
	self:_build(self._surface)
end

--[=[
	Shows the grid for `surface`, or hides it when there is none.

	Rebuilding is keyed on the surface changing: the cursor crosses hundreds of
	cells on one platform, and none of those need the lines made again.
]=]
function gridOverlay:Update(surface: Instance?)
	if surface == self._surface then
		return
	end

	-- The one being left goes back to hidden before the new one is revealed, or
	-- crossing between two platforms would leave the first one showing
	self:_hideSurface()

	self._surface = surface
	self:_clearLines()

	if surface then
		self:_build(surface)
	else
		self._highlight.Parent = nil
	end
end

--[=[
	Fills the cells the defence would cover.

	Sized and positioned by the same footprint the placement uses, so this is
	the actual area being claimed rather than whichever single cell the cursor
	happens to be over -- at a one stud grid those are rarely the same thing.
]=]
function gridOverlay:Highlight(cellX: number, cellZ: number, footprintX: number?, footprintZ: number?)
	local surface = self._surface
	if not surface then
		self._highlight.Parent = nil
		return
	end

	local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(surface)
	if not surfaceCFrame then
		self._highlight.Parent = nil
		return
	end

	local footX = footprintX or 1
	local footZ = footprintZ or 1

	self:_refit(surfaceCFrame, surfaceSize)

	-- Follow the cursor. Cheap and idempotent: it returns immediately unless the
	-- window has actually moved to a different block of cells.
	self:_slide(cellX, cellZ)

	local cframe = PlacementGrid.toWorld(surfaceCFrame, surfaceSize, cellX, cellZ, footX, footZ)
	if not cframe then
		-- Hanging off the edge, so there is nothing to fill
		self._highlight.Parent = nil
		return
	end

	local cell = PlacementGrid.CELL_SIZE
	self._highlight.Size = Vector3.new(footX * cell, LINE_HEIGHT, footZ * cell)
	self._highlight.CFrame = cframe * CFrame.new(0, LIFT + LINE_HEIGHT / 2, 0)
	self._highlight.Parent = self._folder
end

--[=[
	Follows the cursor to `cellX`, `cellZ` with the lines, filling nothing: for
	when whoever is placing draws the cells being claimed itself -- a line of
	them, each under its own ghost. One fill stretched under a whole line is a
	long see-through slab, and drawn over the bottoms of the ghosts standing on
	it.
]=]
function gridOverlay:Focus(cellX: number, cellZ: number)
	self._highlight.Parent = nil
	local surface = self._surface
	if surface then
		local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(surface)
		if surfaceCFrame then
			self:_refit(surfaceCFrame, surfaceSize)
		end
	end
	self:_slide(cellX, cellZ)
end

-- The fill's look, for whoever draws cells of its own (Focus): its colours
-- and see-through, how thick it is, and how far off the surface
gridOverlay.HIGHLIGHT_COLOR = HIGHLIGHT_COLOR
gridOverlay.BLOCKED_COLOR = BLOCKED_COLOR
gridOverlay.HIGHLIGHT_TRANSPARENCY = HIGHLIGHT_TRANSPARENCY
gridOverlay.HIGHLIGHT_HEIGHT = LINE_HEIGHT
gridOverlay.LIFT = LIFT

-- Fills the highlighted cells red when they cannot be built on, back to the
-- usual colour when they can -- so the cell says what the preview says
function gridOverlay:SetBlocked(blocked: boolean)
	self._highlight.Color = if blocked then BLOCKED_COLOR else HIGHLIGHT_COLOR
end

function gridOverlay:Destroy()
	-- The carry can end while a surface is revealed -- dropped, placed, died
	-- holding one -- and the deck must not be left showing
	self:_hideSurface()

	self:_clearLines()
	self._highlight:Destroy()
	self._surface = nil
end

return gridOverlay
