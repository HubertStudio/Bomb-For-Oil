--!nonstrict

--[=[
	Putting defences down on the barracks' defence map, and moving them, from
	above (BarracksViewController; the user, 11-20: "i also would like to be
	able to place defences from that ui grid and move the position from that").

	  local placer = BarracksViewPlacer.new(surface, folder, markers)
	  placer:place(key, level, price, range?, dead?)   a new one follows the pointer
	  placer:move(part)                                a placed one follows it
	  placer:stop()                                    neither
	  placer.mode                     "place", "move" or nil
	  placer:onGrid(screenPoint?)     whether the pointer is over the grid
	  placer:point(screenPoint?)      the pointer over the map -- nil off it, or
	                                  over the screen's panels
	  placer:press(screenPoint)       pressed on the map: where a row starts
	  placer:release(screenPoint?)    let go: what to ask the server for, or nil
	  placer:turn()                   a quarter turn more
	  placer:destroy()

	Placing: a see-through one of the kind stands on the cells under the
	pointer, its tiles green where it can go, red where it cannot, its reach
	round it (BarracksViewMarkers:ghostReach). Pressed and dragged: a row of
	them, a footprint apart, along whichever way the drag has gone further, up
	to ROW_MAX -- as a carried one is laid in the world (placementPreview).
	Amber past what there is money for. Let go, the ones that can go down are
	asked for: { kind = "place", key, cells = { { x, z } ... }, turns, size }.

	Moving: the placed one, see-through, follows the pointer; let go on free
	cells: { kind = "move", part, cellX, cellZ, turns }.

	A cell is free as the server sees it -- no placed defence booked on it,
	worked out from where each stands -- and, as in the world, with nothing
	else in the way there: placementPreview's own test, the same inset box,
	IgnoreBlocker and NoBounding, so what is refused there is refused here.
]=]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local PlacementGrid = shared("PlacementGrid")
local PlacedDefenceController = shared("PlacedDefenceController")
local modelYawCorrection = shared("modelYawCorrection")
local TotemConfig = shared("TotemConfig")

local BarracksViewPlacer = {}
BarracksViewPlacer.__index = BarracksViewPlacer

local CELL = PlacementGrid.CELL_SIZE
local PLACED_TAG = "PlacedDefence"

-- The most laid in one row, as in the world (placementPreview's LINE_MAX)
local ROW_MAX = 16

-- How far past its cells the board reaches: its rim (BarracksViewGrid's RIM),
-- still the grid for a dragged defence (onGrid)
local GRID_RIM = 1.75

-- What it looks like: the model this see-through, and the tiles under it
-- bright, in the board's greens and reds (BarracksViewMarkers' health colours)
local GHOST_TRANSPARENCY = 0.45
-- The ghost a touch bigger than the real thing (placementPreview's
-- PREVIEW_SCALE): over a placed one of its kind, to replace it, a same-size
-- ghost shares every face with it and the two flicker
local GHOST_SCALE = 1.02
local TILE_TRANSPARENCY = 0.3
local TILE_LIFT = 0.12 -- over the surface's top, just over the board (0.07)
local TILE_HEIGHT = 0.06
local TILE_MARGIN = 0.4 -- studs short of the footprint, so neighbours stay apart
local OK_COLOR = Color3.fromRGB(126, 226, 106)
local BLOCKED_COLOR = Color3.fromRGB(244, 84, 64)
local MONEY_COLOR = Color3.fromRGB(246, 190, 72)

-- placementPreview's blocked test: the box this far inside the volume on
-- every side, what the map marks as underneath rather than in the way, what
-- is measured by its real shape -- and a cell's answer kept this long
local OVERLAP_INSET = 0.15
local IGNORE_TAG = "IgnoreBlocker"
local NO_BOUNDING_TAG = "NoBounding"
local BLOCKED_RECHECK = 0.25
-- ...and, on the map, never what moves about on the grid or is drawn over it:
-- the placed defences (their bookings say where they are), what is carried,
-- thrown or aimed, and the zombies
local PASS_THROUGH = { "PlacedDefences", "CarriedDefences", "ThrownBombs", "BombPath", "Zombies" }

-- Whether `part` is measured by its real shape: a slope or a round part
-- (PlacementGrid.isShaped), tagged NoBounding, or inside something that is
-- (placementPreview's usesRealShape)
local function usesRealShape(part: Instance): boolean
	if PlacementGrid.isShaped(part) then
		return true
	end
	local node = part
	while node and node ~= workspace do
		if CollectionService:HasTag(node, NO_BOUNDING_TAG) then
			return true
		end
		node = node.Parent
	end
	return false
end

-- `template` as a see-through ghost: nothing in it that runs, sounds, shines
-- or answers a query, no tags (a clone keeps a pickup's), every part tinted
-- (paint) -- with what it takes to stand it where a placed one stands
-- (PlacedDefenceController's alignToPart)
local function ghostOf(template: Model, folder: Instance)
	local model = template:Clone()
	local parts = {}
	for _, item in model:GetDescendants() do
		if
			item:IsA("BaseScript")
			or item:IsA("Sound")
			or item:IsA("ParticleEmitter")
			or item:IsA("Beam")
			or item:IsA("Trail")
			or item:IsA("Light")
			or item:IsA("ProximityPrompt")
			or item:IsA("BillboardGui")
			or item:IsA("SurfaceGui")
			or item:IsA("Decal")
			or item:IsA("Texture")
			or item:IsA("SurfaceAppearance")
			or item:IsA("Highlight")
		then
			item:Destroy()
		end
	end
	for _, tag in CollectionService:GetTags(model) do
		CollectionService:RemoveTag(model, tag)
	end
	for _, item in model:GetDescendants() do
		for _, tag in CollectionService:GetTags(item) do
			CollectionService:RemoveTag(item, tag)
		end
		if item:IsA("BasePart") then
			item.Anchored = true
			item.CanCollide = false
			item.CanQuery = false
			item.CanTouch = false
			item.CastShadow = false
			if item.Transparency < 1 then
				item.Transparency = math.max(item.Transparency, GHOST_TRANSPARENCY)
				item.Material = Enum.Material.SmoothPlastic
				if item:IsA("MeshPart") then
					item.TextureID = ""
				end
				table.insert(parts, item)
			end
		end
	end
	local correction = modelYawCorrection(model)
	-- Measured after the scale, which is about the pivot
	model:ScaleTo(model:GetScale() * GHOST_SCALE)
	local relative = model:GetPivot():Inverse() * model:GetBoundingBox()

	local tile = Instance.new("Part")
	tile.Name = "Tile"
	tile.Anchored = true
	tile.CanCollide = false
	tile.CanQuery = false
	tile.CanTouch = false
	tile.CastShadow = false
	tile.Material = Enum.Material.Neon
	tile.Transparency = TILE_TRANSPARENCY

	return {
		model = model,
		parts = parts,
		tile = tile,
		correction = correction,
		relative = relative,
		color = nil,
		folder = folder,
	}
end

local function paint(ghost, color: Color3)
	if ghost.color == color then
		return
	end
	ghost.color = color
	for _, part in ghost.parts do
		part.Color = color
	end
	ghost.tile.Color = color
end

function BarracksViewPlacer.new(surface: Instance, folder: Instance, markers)
	local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(surface)
	if not surfaceCFrame then
		return nil
	end
	local self = setmetatable({
		mode = nil,
		_surface = surface,
		_surfaceCFrame = surfaceCFrame,
		_surfaceSize = surfaceSize,
		_folder = folder,
		_markers = markers,
		_connections = {},
		_ghosts = {}, -- pool, one a slot
		_slots = {}, -- shown now: { cellX, cellZ, cframe, state }
		_turns = 0,
		_anchor = nil, -- where a row was started: { cellX, cellZ }
		_pointer = nil,
		_occupied = nil, -- [cellKey] = part
		_blockedSeen = {}, -- ["x,z,turns"] = { blocked, at }
	}, BarracksViewPlacer)

	self._overlap = OverlapParams.new()
	self._overlap.FilterType = Enum.RaycastFilterType.Exclude
	self._shapeParams = OverlapParams.new()
	self._shapeParams.FilterType = Enum.RaycastFilterType.Include
	local probe = Instance.new("Part")
	probe.Name = "PlacerProbe"
	probe.Anchored = true
	probe.CanCollide = false
	probe.CanTouch = false
	probe.CanQuery = false
	probe.Transparency = 1
	probe.Parent = folder
	self._probe = probe

	-- What stands on the grid changing: the bookings worked out again
	local function changed()
		self._occupied = nil
		table.clear(self._blockedSeen)
		if self.mode and self._pointer then
			self:point(self._pointer)
		end
	end
	table.insert(self._connections, CollectionService:GetInstanceAddedSignal(PLACED_TAG):Connect(changed))
	table.insert(self._connections, CollectionService:GetInstanceRemovedSignal(PLACED_TAG):Connect(changed))
	table.insert(
		self._connections,
		workspace:GetAttributeChangedSignal("Dollars"):Connect(function()
			if self.mode == "place" and self._pointer then
				self:point(self._pointer)
			end
		end)
	)
	return self
end

-- ---------------------------------------------------------------------------- what follows the pointer

--[=[
	A new one of `key` at `level`, for `price` each, to put down; `range` and
	`dead` its reach, for the ring round it.
]=]
function BarracksViewPlacer:place(key: string, level: number, price: number, range: number?, dead: number?): boolean
	local template = PlacedDefenceController:GetTemplate(key, level)
	if not (template and template:IsA("Model")) then
		warn(("[Barracks] no model for %s at level %d to place from the map"):format(key, level))
		return false
	end
	self:stop()
	self.mode = "place"
	self._key, self._level, self._price = key, level, price
	self._range, self._dead = range, dead
	self:_takeTemplate(template, key)
	return true
end

-- A placed defence's part, to move
function BarracksViewPlacer:move(part: BasePart): boolean
	local key = part:GetAttribute("Defence")
	local level = part:GetAttribute("Level")
	local template = if type(key) == "string" and type(level) == "number"
		then PlacedDefenceController:GetTemplate(key, level)
		else nil
	if not (template and template:IsA("Model")) then
		return false
	end
	self:stop()
	self.mode = "move"
	self._part = part
	self._key, self._level, self._price = key, level, 0
	self._range, self._dead = part:GetAttribute("Range"), part:GetAttribute("DeadRange")
	-- Turned the way it stands, to start with
	local look = self._surfaceCFrame:VectorToObjectSpace(part.CFrame.LookVector)
	self._turns = math.round(math.atan2(-look.X, -look.Z) / (math.pi / 2)) % PlacementGrid.TURNS
	-- Its own volume: what the server stands the new part in
	self._template = template
	self._measured = part.Size
	self._size = part.Size
	self._occupied = nil
	-- Where it stands now, so letting go there is no move at all
	local footX, footZ = self:_foot()
	self._fromX, self._fromZ = PlacementGrid.toCell(self._surfaceCFrame, self._surfaceSize, part.Position, footX, footZ)
	self._fromTurns = self._turns
	return true
end

function BarracksViewPlacer:_takeTemplate(template: Model, key: string)
	self._template = template
	self._measured = template:GetExtentsSize()
	self._size = PlacementGrid.occupiedSize(key, self._measured.Y)
	self._occupied = nil
	table.clear(self._blockedSeen)
end

--[=[
	The grid grown under it (the barracks upgraded): its pad measured again,
	so the new lines can be put on. Its cells keep their numbers -- it grows
	off its fixed -X edge (growBarracksGround) -- so a defence being moved still
	knows where it came from.
]=]
function BarracksViewPlacer:refresh()
	local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(self._surface)
	if not surfaceCFrame then
		return
	end
	self._surfaceCFrame, self._surfaceSize = surfaceCFrame, surfaceSize
	self._occupied = nil
	table.clear(self._blockedSeen)
	if self.mode and self._pointer then
		self:point(self._pointer)
	end
end

-- A row being laid let go of without laying it (a second finger came down on
-- a touch screen): nothing shown, still placing, until the next press
function BarracksViewPlacer:cancel()
	self._anchor = nil
	self._pointer = nil
	self:_show({})
end

function BarracksViewPlacer:stop()
	self.mode = nil
	self._part = nil
	self._anchor = nil
	self._pointer = nil
	for _, ghost in self._ghosts do
		ghost.model:Destroy()
		ghost.tile:Destroy()
	end
	table.clear(self._ghosts)
	table.clear(self._slots)
	self._markers:ghostReach(nil)
end

function BarracksViewPlacer:turn()
	if not self.mode then
		return
	end
	self._turns = (self._turns + 1) % PlacementGrid.TURNS
	table.clear(self._blockedSeen)
	if self._pointer then
		self:point(self._pointer)
	end
end

-- ---------------------------------------------------------------------------- the grid under it

function BarracksViewPlacer:_foot(): (number, number)
	return PlacementGrid.footprintCells(self._size, self._turns)
end

-- Where the ray from the camera through a point on the screen (viewport
-- pixels) crosses the surface's top, or nil
function BarracksViewPlacer:_surfaceHit(point: Vector2): Vector3?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local ray = camera:ViewportPointToRay(point.X, point.Y)
	local normal = self._surfaceCFrame.UpVector
	local facing = ray.Direction:Dot(normal)
	if math.abs(facing) < 1e-4 then
		return nil
	end
	local top = self._surfaceCFrame * Vector3.new(0, self._surfaceSize.Y / 2, 0)
	local along = (top - ray.Origin):Dot(normal) / facing
	if along <= 0 then
		return nil
	end
	return ray.Origin + ray.Direction * along
end

--[=[
	The low-corner cell under a point on the screen, nil off the surface's plane.

	Over the board -- its cells, or the rim round them -- the footprint is kept
	on it, against the nearest edge. Centred under the pointer, a defence wider
	than a cell hung off the board over the outer half of an edge cell, and
	there no ghost showed and a click did nothing (the user, 12-08: clicking to
	place "not working anymore ... i had no ghost model").
]=]
function BarracksViewPlacer:_cellAt(point: Vector2): (number?, number?)
	local hit = self:_surfaceHit(point)
	if not hit then
		return nil, nil
	end
	local footX, footZ = self:_foot()
	local cellX, cellZ = PlacementGrid.toCell(self._surfaceCFrame, self._surfaceSize, hit, footX, footZ)
	if self:_overBoard(hit) then
		local countX, countZ = PlacementGrid.getBounds(self._surfaceSize)
		cellX = math.clamp(cellX, 0, math.max(countX - footX, 0))
		cellZ = math.clamp(cellZ, 0, math.max(countZ - footZ, 0))
	end
	return cellX, cellZ
end

-- Whether a point on the surface's plane is over the board: its cells, or the
-- rim round them (GRID_RIM)
function BarracksViewPlacer:_overBoard(hit: Vector3): boolean
	local relative = self._surfaceCFrame:PointToObjectSpace(hit)
	local countX, countZ, originX, originZ = PlacementGrid.getBounds(self._surfaceSize)
	return relative.X >= originX - GRID_RIM
		and relative.X <= originX + countX * CELL + GRID_RIM
		and relative.Z >= originZ - GRID_RIM
		and relative.Z <= originZ + countZ * CELL + GRID_RIM
end

--[=[
	Whether a point on the screen is over the grid -- its cells, or the
	board's rim round them (GRID_RIM) -- rather than off it, where a defence
	dragged there is sold (BarracksViewController). Nil: not over it.
]=]
function BarracksViewPlacer:onGrid(screenPoint: Vector2?): boolean
	local hit = screenPoint and self:_surfaceHit(screenPoint)
	if not hit then
		return false
	end
	return self:_overBoard(hit)
end

-- Every cell booked by a placed defence -- but the one being moved -- from
-- where each stands: the server books the same ones (BarracksService)
function BarracksViewPlacer:_bookings(): { [string]: BasePart }
	if self._occupied then
		return self._occupied
	end
	local cells = {}
	for _, part in CollectionService:GetTagged(PLACED_TAG) do
		if part:IsA("BasePart") and part ~= self._part and part.Parent then
			local foot = PlacementGrid.footprintFor(part:GetAttribute("Defence"))
			local cellX, cellZ = PlacementGrid.toCell(self._surfaceCFrame, self._surfaceSize, part.Position, foot, foot)
			for ix = cellX, cellX + foot - 1 do
				for iz = cellZ, cellZ + foot - 1 do
					cells[PlacementGrid.cellKey(ix, iz)] = part
				end
			end
		end
	end
	self._occupied = cells
	return cells
end

-- What is left out of the blocked test: the surface, the map's own drawing,
-- every player, what moves about on the grid, and what the map marks as
-- underneath (IgnoreBlocker)
function BarracksViewPlacer:_exclusions(): { Instance }
	local list = { self._surface, self._folder }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	for _, name in PASS_THROUGH do
		local found = workspace:FindFirstChild(name)
		if found then
			table.insert(list, found)
		end
	end
	for _, instance in CollectionService:GetTagged(IGNORE_TAG) do
		table.insert(list, instance)
	end
	return list
end

-- Whether anything is in the way of a volume of `size` at `cframe`, as
-- placementPreview's isBlocked has it
function BarracksViewPlacer:_blocked(cframe: CFrame, exclusions: { Instance }): boolean
	local size = self._size
	local box = Vector3.new(
		math.max(size.X - OVERLAP_INSET * 2, 0.1),
		math.max(size.Y - OVERLAP_INSET * 2, 0.1),
		math.max(size.Z - OVERLAP_INSET * 2, 0.1)
	)
	self._overlap.FilterDescendantsInstances = exclusions
	local realShape = {}
	for _, part in workspace:GetPartBoundsInBox(cframe, box, self._overlap) do
		if usesRealShape(part) then
			table.insert(realShape, part)
		else
			return true
		end
	end
	if #realShape > 0 then
		self._probe.Size = box
		self._probe.CFrame = cframe
		self._shapeParams.FilterDescendantsInstances = realShape
		return #workspace:GetPartsInPart(self._probe, self._shapeParams) > 0
	end
	return false
end

-- Whether `part`, placed, is replaced by a new one of this kind put down over
-- it -- sold for it, as placing over it in the world does (placementPreview's
-- isBlocked, BarracksService's _mapCells): the same kind, and one the server
-- sells -- never a totem, nor a Robux defence (no SellPrice)
function BarracksViewPlacer:_replaceable(part: BasePart): boolean
	return self.mode == "place"
		and part:GetAttribute("Defence") == self._key
		and part:GetAttribute("SellPrice") ~= nil
		and TotemConfig[self._key] == nil
end

-- The slot at a cell: where it stands, and "ok", "blocked" or "off". Over a
-- placed one of its own kind standing on exactly its cells, "ok": that one is
-- replaced (the user, 11-21: "if they are same defence type it should go over
-- another like on the 3d grid placement mesh")
function BarracksViewPlacer:_slot(cellX: number, cellZ: number, exclusions: { Instance }, now: number)
	local footX, footZ = self:_foot()
	local cframe = PlacementGrid.toWorld(self._surfaceCFrame, self._surfaceSize, cellX, cellZ, footX, footZ)
	if not cframe then
		return nil
	end
	local slot = { cellX = cellX, cellZ = cellZ, cframe = cframe, state = "ok" }
	local bookings = self:_bookings()
	local alike, held = nil, 0
	for ix = cellX, cellX + footX - 1 do
		for iz = cellZ, cellZ + footZ - 1 do
			local part = bookings[PlacementGrid.cellKey(ix, iz)]
			if part then
				if (alike ~= nil and alike ~= part) or not self:_replaceable(part) then
					slot.state = "blocked"
					return slot
				end
				alike = part
				held += 1
			end
		end
	end
	-- Only dead on: all of its cells, every one of them its
	if alike then
		local side = PlacementGrid.footprintFor(alike:GetAttribute("Defence"))
		if held ~= footX * footZ or side * side ~= footX * footZ then
			slot.state = "blocked"
			return slot
		end
	end
	local key = ("%d,%d,%d"):format(cellX, cellZ, self._turns)
	local seen = self._blockedSeen[key]
	if not seen or now - seen.at > BLOCKED_RECHECK then
		local volume = PlacementGrid.volumeCFrame(cframe, self._turns, self._size)
		seen = { blocked = self:_blocked(volume, exclusions), at = now }
		self._blockedSeen[key] = seen
	end
	if seen.blocked then
		slot.state = "blocked"
	end
	return slot
end

--[=[
	The slots for the pointer at `cellX`, `cellZ`: the one there -- or, a row
	being dragged, from where it started to there, along whichever way it has
	gone further, a footprint apart. Past what there is money for, "money".
]=]
function BarracksViewPlacer:_slotsTo(cellX: number, cellZ: number)
	local exclusions = self:_exclusions()
	local now = os.clock()
	local slots = {}
	local anchor = self._anchor
	if self.mode ~= "place" or not anchor then
		local slot = self:_slot(cellX, cellZ, exclusions, now)
		if slot then
			table.insert(slots, slot)
		end
	else
		local footX, footZ = self:_foot()
		local dx, dz = cellX - anchor.cellX, cellZ - anchor.cellZ
		local stepX, stepZ, steps = 0, 0, 0
		if math.abs(dx) >= math.abs(dz) then
			stepX = if dx < 0 then -footX else footX
			steps = math.round(math.abs(dx) / footX)
		else
			stepZ = if dz < 0 then -footZ else footZ
			steps = math.round(math.abs(dz) / footZ)
		end
		steps = math.min(steps, ROW_MAX - 1)
		for step = 0, steps do
			local slot = self:_slot(anchor.cellX + stepX * step, anchor.cellZ + stepZ * step, exclusions, now)
			if not slot then
				break
			end
			table.insert(slots, slot)
		end
	end
	if self.mode == "place" then
		local dollars = tonumber(workspace:GetAttribute("Dollars")) or 0
		local spent = 0
		for _, slot in slots do
			if slot.state == "ok" then
				if spent + self._price > dollars + 1e-6 then
					slot.state = "money"
				else
					spent += self._price
				end
			end
		end
	end
	return slots
end

-- `slots` shown: a ghost on each, tinted by what stops it, the reach round
-- the one under the pointer
function BarracksViewPlacer:_show(slots)
	self._slots = slots
	for index, slot in slots do
		local ghost = self._ghosts[index]
		if not ghost then
			ghost = ghostOf(self._template, self._folder)
			self._ghosts[index] = ghost
		end
		local volume = PlacementGrid.volumeCFrame(slot.cframe, self._turns, self._size)
		ghost.model:PivotTo(volume * ghost.correction * ghost.relative:Inverse())
		local footX, footZ = self:_foot()
		ghost.tile.Size = Vector3.new(footX * CELL - TILE_MARGIN, TILE_HEIGHT, footZ * CELL - TILE_MARGIN)
		ghost.tile.CFrame = slot.cframe * CFrame.new(0, TILE_LIFT, 0)
		paint(
			ghost,
			if slot.state == "ok" then OK_COLOR elseif slot.state == "money" then MONEY_COLOR else BLOCKED_COLOR
		)
		if ghost.model.Parent ~= self._folder then
			ghost.model.Parent = self._folder
			ghost.tile.Parent = self._folder
		end
	end
	for index = #slots + 1, #self._ghosts do
		local ghost = self._ghosts[index]
		if ghost.model.Parent then
			ghost.model.Parent = nil
			ghost.tile.Parent = nil
		end
	end
	local last = slots[#slots]
	if last then
		self._markers:ghostReach(last.cframe, self._range, self._dead)
	else
		self._markers:ghostReach(nil)
	end
end

-- ---------------------------------------------------------------------------- the pointer

function BarracksViewPlacer:point(screenPoint: Vector2?)
	if not self.mode then
		return
	end
	self._pointer = screenPoint
	local cellX, cellZ = nil, nil
	if screenPoint then
		cellX, cellZ = self:_cellAt(screenPoint)
	end
	if not cellX then
		-- Off the map, or over the panels: nothing shown, though a row being
		-- dragged keeps where it started
		self:_show({})
		return
	end
	self:_show(self:_slotsTo(cellX, cellZ))
end

function BarracksViewPlacer:press(screenPoint: Vector2)
	if self.mode ~= "place" then
		self:point(screenPoint)
		return
	end
	local cellX, cellZ = self:_cellAt(screenPoint)
	if cellX then
		self._anchor = { cellX = cellX, cellZ = cellZ }
	end
	self:point(screenPoint)
end

--[=[
	Let go: what to ask for, from what is shown -- the slots that can go down,
	in order, up to the first there is no money for; or the one cell a moved
	defence goes to. Nil for nothing to ask.
]=]
function BarracksViewPlacer:release(screenPoint: Vector2?)
	if not self.mode then
		return nil
	end
	if screenPoint then
		self:point(screenPoint)
	end
	local slots = self._slots
	self._anchor = nil
	-- Let go off the map, or over the panels: nothing asked, nothing said
	if #slots == 0 then
		return nil
	end
	if self.mode == "place" then
		local cells = {}
		for _, slot in slots do
			if slot.state == "money" then
				break
			end
			if slot.state == "ok" then
				table.insert(cells, { slot.cellX, slot.cellZ })
			end
		end
		-- Back to the one under the pointer, the row let go of
		if self._pointer then
			self:point(self._pointer)
		end
		if #cells == 0 then
			return { kind = "none", why = if slots[1] and slots[1].state == "money" then "money" else "blocked" }
		end
		return {
			kind = "place",
			key = self._key,
			cells = cells,
			turns = self._turns,
			size = self._measured,
		}
	end
	local slot = slots[1]
	if not slot then
		return nil
	end
	if slot.cellX == self._fromX and slot.cellZ == self._fromZ and self._turns == self._fromTurns then
		return { kind = "none", why = "same" }
	end
	if slot.state ~= "ok" then
		return { kind = "none", why = "blocked" }
	end
	return {
		kind = "move",
		part = self._part,
		cellX = slot.cellX,
		cellZ = slot.cellZ,
		turns = self._turns,
	}
end

function BarracksViewPlacer:destroy()
	self:stop()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self._probe:Destroy()
end

-- Its ghosts, as the tutorial's row guide draws them too (tutorialRowGuide):
-- the same see-through fences, green, on the same tiles
BarracksViewPlacer.ghostOf = ghostOf
BarracksViewPlacer.paint = paint
BarracksViewPlacer.GHOST = {
	okColor = OK_COLOR,
	tileLift = TILE_LIFT,
	tileHeight = TILE_HEIGHT,
	tileMargin = TILE_MARGIN,
}

return BarracksViewPlacer
