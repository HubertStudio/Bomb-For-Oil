--!nonstrict

--[=[
	The placed defences on the barracks' defence map (BarracksViewController).

	Each carries a chip with its level at its lower right on the screen, and a
	slim bar under it while it is damaged. The one under the mouse is outlined;
	the one picked is outlined in gold, its chip grown, and its reach drawn
	round it on the ground -- the reach the next level would give drawn over
	that while its Upgrade is hovered (preview).

	Chips are sized in studs, so they keep their size against the board
	whatever the camera's height; outlines are a share of the chip's size.

	  local markers = BarracksViewMarkers.new(folder, centre)
	  markers:enter()                   chips popping in from the middle out
	  markers:hover(part?)              the one under the mouse, nil for none
	  markers:select(part?)             the one picked
	  markers:preview(range?, dead?)    the picked one's reach at the next level
	  markers:leave()
	  markers:destroy()
]=]

local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local Observers = shared("Observers")
local PlacementGrid = shared("PlacementGrid")
local PlacedDefenceController = shared("PlacedDefenceController")

local BarracksViewMarkers = {}
BarracksViewMarkers.__index = BarracksViewMarkers

local PLACED_TAG = "PlacedDefence"
local CELL = PlacementGrid.CELL_SIZE

local MERRI = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Heavy)

-- The chip: across, in studs, and how far in from the footprint's corner
local CHIP = 2.1
local CHIP_INSET = 0.45
-- Grown to this hovered, and picked
local HOVER_SCALE = 1.14
local PICK_SCALE = 1.32

local CHIP_FILL = ColorSequence.new(Color3.fromRGB(74, 46, 24), Color3.fromRGB(30, 16, 8))
local CHIP_RIM = Color3.fromRGB(226, 168, 67)
local CHIP_RIM_LIT = Color3.fromRGB(255, 238, 178)
local CHIP_WORD = Color3.fromRGB(250, 222, 176)
local INK = Color3.fromRGB(14, 8, 4)

-- The bar while damaged: green to amber to red as it goes down
local HEALTH_GOOD = Color3.fromRGB(126, 226, 106)
local HEALTH_HURT = Color3.fromRGB(246, 190, 72)
local HEALTH_LOW = Color3.fromRGB(244, 84, 64)

-- The outlines on the models
local HOVER_OUTLINE = Color3.fromRGB(255, 244, 214)
local PICK_OUTLINE = Color3.fromRGB(255, 206, 84)
local PICK_FILL_TRANSPARENCY = 0.82

-- The reach: a faint fill and a pale line round it, on the ground; the next
-- level's in green over it
local RING_FILL = Color3.fromRGB(255, 226, 160)
local RING_FILL_TRANSPARENCY = 0.86
local RING_LINE = Color3.fromRGB(255, 244, 214)
local RING_LINE_TRANSPARENCY = 0.15
local NEXT_LINE = Color3.fromRGB(126, 226, 106)
local RING_LINE_STUDS = 0.3
-- Over what it stands on. Drawn over everything (AlwaysOnTop) rather than
-- depth-tested: from this high up there is no room to lay two rings between
-- the board and the lowest flat face of a model (a level 3 cannon's base,
-- 0.25 studs up) without them flickering. The next level's a little higher,
-- so it is drawn over the reach it grows from.
local RING_LIFT = 0.15
local NEXT_RING_LIFT = 0.3
local RING_PPS = 8
local RING_MAX_CANVAS = 1400

local POP = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local SHRINK = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local GROW = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local RIPPLE = 0.45 -- the furthest chip's delay, popping in

local function circle(name: string, parent: Instance): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromScale(0.5, 0.5)
	f.Size = UDim2.fromScale(1, 1)
	f.BorderSizePixel = 0
	f.BackgroundTransparency = 1
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.5, 0)
	c.Parent = f
	f.Parent = parent
	return f
end

local function scaledStroke(parent: Instance, color: Color3, share: number, border: boolean): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = share
	stroke.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	stroke.ApplyStrokeMode = if border then Enum.ApplyStrokeMode.Border else Enum.ApplyStrokeMode.Contextual
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Parent = parent
	return stroke
end

local function healthColor(share: number): Color3
	if share > 0.6 then
		return HEALTH_GOOD
	elseif share > 0.3 then
		return HEALTH_HURT
	end
	return HEALTH_LOW
end

-- ---------------------------------------------------------------------------- a reach on the ground

local Ring = {}
Ring.__index = Ring

function Ring.new(name: string, folder: Instance, line: Color3, filled: boolean, lift: number)
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(1, 0.05, 1)
	part.Parent = folder

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.LightInfluence = 0
	gui.AlwaysOnTop = true
	gui.Enabled = false
	gui.Parent = part
	local disc = circle("Disc", gui)
	disc.BackgroundColor3 = RING_FILL
	local edge = scaledStroke(disc, line, 0, true)
	edge.Transparency = RING_LINE_TRANSPARENCY
	local hole = circle("Dead", disc)
	local holeEdge = scaledStroke(hole, line, 0, true)
	holeEdge.Transparency = RING_LINE_TRANSPARENCY
	hole.Visible = false

	return setmetatable({
		part = part,
		gui = gui,
		disc = disc,
		edge = edge,
		hole = hole,
		holeEdge = holeEdge,
		filled = filled,
		lift = lift,
	}, Ring)
end

--[=[
	Drawn round `ground` (the middle of a footprint, on what it stands on) out
	to `range`, holed at `dead`; grown out from nothing when `grow`. Put away
	for a nil ground or no range.
]=]
function Ring:place(ground: CFrame?, range: number?, dead: number?, grow: boolean?)
	if not ground or type(range) ~= "number" or range <= 0 then
		self.gui.Enabled = false
		return
	end
	local diameter = range * 2
	local pps = math.min(RING_PPS, RING_MAX_CANVAS / diameter)
	self.part.Size = Vector3.new(diameter, 0.05, diameter)
	self.part.CFrame = ground * CFrame.new(0, self.lift, 0)
	self.gui.PixelsPerStud = pps
	-- The line a set width in studs whatever the reach: a share of the disc
	self.edge.Thickness = RING_LINE_STUDS / diameter
	self.disc.BackgroundTransparency = if self.filled then RING_FILL_TRANSPARENCY else 1
	if type(dead) == "number" and dead > 0 and dead < range then
		self.hole.Visible = true
		self.hole.Size = UDim2.fromScale(dead / range, dead / range)
		self.holeEdge.Thickness = RING_LINE_STUDS / (dead * 2)
	else
		self.hole.Visible = false
	end
	self.gui.Enabled = true
	if grow then
		self.disc.Size = UDim2.fromScale(0, 0)
		TweenService:Create(self.disc, GROW, { Size = UDim2.fromScale(1, 1) }):Play()
	else
		self.disc.Size = UDim2.fromScale(1, 1)
	end
end

function Ring:destroy()
	self.part:Destroy()
end

-- ---------------------------------------------------------------------------- the markers

function BarracksViewMarkers.new(folder: Instance, centre: Vector3)
	local self = setmetatable({
		_folder = folder,
		_centre = centre,
		_chips = {}, -- [part] = { gui, scale, rim, bar, fill }
		_stop = nil,
		_hovered = nil,
		_picked = nil,
		_popping = true,
	}, BarracksViewMarkers)

	self._hoverLight = Instance.new("Highlight")
	self._hoverLight.Name = "Hovered"
	self._hoverLight.FillTransparency = 1
	self._hoverLight.OutlineColor = HOVER_OUTLINE
	self._hoverLight.OutlineTransparency = 0.1
	self._hoverLight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	self._hoverLight.Enabled = false
	self._hoverLight.Parent = folder

	self._pickLight = Instance.new("Highlight")
	self._pickLight.Name = "Picked"
	self._pickLight.FillColor = PICK_OUTLINE
	self._pickLight.FillTransparency = PICK_FILL_TRANSPARENCY
	self._pickLight.OutlineColor = PICK_OUTLINE
	self._pickLight.OutlineTransparency = 0
	self._pickLight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	self._pickLight.Enabled = false
	self._pickLight.Parent = folder

	self._reach = Ring.new("PickedReach", folder, RING_LINE, true, RING_LIFT)
	self._nextReach = Ring.new("NextReach", folder, NEXT_LINE, false, NEXT_RING_LIFT)
	-- The reach of one about to be put down or moved (BarracksViewPlacer)
	self._ghostReach = Ring.new("GhostReach", folder, RING_LINE, true, RING_LIFT)
	return self
end

-- What its outline goes on: its model, or the part itself until there is one
local function lookOf(part: BasePart): Instance
	return PlacedDefenceController:GetModel(part) or part
end

-- How long an outline put on a part waits for its model: one just upgraded
-- is picked the moment its part arrives, before its model is built over it
local MODEL_WAIT = 2

--[=[
	`light` on `part`'s look, moved onto its model once that is built, while
	`still()` says the outline is still meant for it.
]=]
local function adorn(light: Highlight, part: BasePart, still: () -> boolean)
	light.Adornee = lookOf(part)
	if light.Adornee ~= part then
		return
	end
	task.spawn(function()
		local waited = 0
		while waited < MODEL_WAIT do
			waited += task.wait(0.05)
			if not still() then
				return
			end
			local model = PlacedDefenceController:GetModel(part)
			if model then
				light.Adornee = model
				return
			end
		end
	end)
end

-- Where a footprint's middle meets what it stands on
local function groundOf(part: BasePart): CFrame
	return part.CFrame * CFrame.new(0, -part.Size.Y / 2, 0)
end

function BarracksViewMarkers:_chip(part: BasePart, delay: number?)
	if self._chips[part] or not part:IsA("BasePart") then
		return
	end
	local level = part:GetAttribute("Level")
	if type(level) ~= "number" then
		return
	end
	local footprint = PlacementGrid.footprintFor(part:GetAttribute("Defence"))
	local corner = footprint * CELL / 2 - CHIP_INSET

	local gui = Instance.new("BillboardGui")
	gui.Name = "Marker"
	gui.Adornee = part
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.ClipsDescendants = false
	gui.Size = UDim2.fromScale(CHIP, CHIP)
	-- Its corner on the screen: camera space, right and down
	gui.StudsOffset = Vector3.new(corner, -corner, 0)
	gui.Parent = self._folder

	local holder = Instance.new("Frame")
	holder.Name = "Holder"
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.Size = UDim2.fromScale(1, 1)
	holder.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Scale = 0
	scale.Parent = holder

	local disc = circle("Disc", holder)
	disc.BackgroundTransparency = 0
	disc.BackgroundColor3 = Color3.new(1, 1, 1)
	local fill = Instance.new("UIGradient")
	fill.Rotation = 90
	fill.Color = CHIP_FILL
	fill.Parent = disc
	local rim = scaledStroke(disc, CHIP_RIM, 0.09, true)

	local words = Instance.new("TextLabel")
	words.Name = "Level"
	words.BackgroundTransparency = 1
	words.AnchorPoint = Vector2.new(0.5, 0.5)
	words.Position = UDim2.fromScale(0.5, 0.53)
	words.Size = UDim2.fromScale(0.62, 0.62)
	words.FontFace = MERRI
	words.TextScaled = true
	words.Text = tostring(level)
	words.TextColor3 = CHIP_WORD
	words.Parent = disc
	scaledStroke(words, INK, 0.1, false)

	-- The health it has left, under the chip, only while damaged
	local bar = Instance.new("Frame")
	bar.Name = "Health"
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.Position = UDim2.fromScale(0.5, 1.1)
	bar.Size = UDim2.fromScale(1.25, 0.2)
	bar.BorderSizePixel = 0
	bar.BackgroundColor3 = Color3.fromRGB(30, 18, 10)
	bar.Visible = false
	bar.Parent = holder
	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0.5, 0)
	barCorner.Parent = bar
	scaledStroke(bar, INK, 0.12, true)
	local health = Instance.new("Frame")
	health.Name = "Fill"
	health.BorderSizePixel = 0
	health.Size = UDim2.fromScale(1, 1)
	health.Parent = bar
	local healthCorner = Instance.new("UICorner")
	healthCorner.CornerRadius = UDim.new(0.5, 0)
	healthCorner.Parent = health

	local entry = { gui = gui, scale = scale, rim = rim, bar = bar, health = health }
	self._chips[part] = entry

	local function showHealth()
		local maximum = tonumber(part:GetAttribute("MaxHitpoints")) or 0
		local now = tonumber(part:GetAttribute("Hitpoints")) or 0
		local share = if maximum > 0 then math.clamp(now / maximum, 0, 1) else 1
		bar.Visible = maximum > 0 and share < 0.999
		health.Size = UDim2.fromScale(share, 1)
		health.BackgroundColor3 = healthColor(share)
	end
	showHealth()
	entry.watch = part:GetAttributeChangedSignal("Hitpoints"):Connect(showHealth)

	-- In from nothing, from the middle of the board outward on opening
	local info = if delay and delay > 0
		then TweenInfo.new(POP.Time, POP.EasingStyle, POP.EasingDirection, 0, false, delay)
		else POP
	TweenService:Create(scale, info, { Scale = self:_scaleFor(part) }):Play()
end

function BarracksViewMarkers:_scaleFor(part: BasePart): number
	if part == self._picked then
		return PICK_SCALE
	elseif part == self._hovered then
		return HOVER_SCALE
	end
	return 1
end

-- A chip shown as it should be: its size and its rim lit for hovered or picked
function BarracksViewMarkers:_restyle(part: BasePart?)
	local entry = part and self._chips[part]
	if not entry then
		return
	end
	TweenService:Create(entry.scale, POP, { Scale = self:_scaleFor(part) }):Play()
	entry.rim.Color = if part == self._picked or part == self._hovered then CHIP_RIM_LIT else CHIP_RIM
end

function BarracksViewMarkers:_unchip(part: BasePart)
	local entry = self._chips[part]
	if not entry then
		return
	end
	self._chips[part] = nil
	if entry.watch then
		entry.watch:Disconnect()
	end
	entry.gui:Destroy()
end

function BarracksViewMarkers:enter()
	local centre = self._centre
	local far = 1
	for _, part in CollectionService:GetTagged(PLACED_TAG) do
		if part:IsA("BasePart") then
			local offset = part.Position - centre
			far = math.max(far, Vector3.new(offset.X, 0, offset.Z).Magnitude)
		end
	end
	self._stop = Observers.observeTag(PLACED_TAG, function(part)
		if not part:IsA("BasePart") then
			return function() end
		end
		local delay = nil
		if self._popping then
			local offset = part.Position - centre
			delay = Vector3.new(offset.X, 0, offset.Z).Magnitude / far * RIPPLE
		end
		self:_chip(part, delay)
		return function()
			if self._hovered == part then
				self:hover(nil)
			end
			self:_unchip(part)
			-- Sold, broken or swapped for its next level: whoever picked it is told
			if self._picked == part and self.onGone then
				self.onGone(part)
			end
		end
	end, { workspace })
	-- Those standing as it opened came in from the middle; any after, at once
	task.delay(0.1, function()
		self._popping = false
	end)
end

function BarracksViewMarkers:hover(part: BasePart?)
	if part == self._hovered then
		return
	end
	local was = self._hovered
	self._hovered = part
	self:_restyle(was)
	self:_restyle(part)
	local light = self._hoverLight
	if part and part ~= self._picked then
		adorn(light, part, function()
			return self._hovered == part
		end)
		light.Enabled = true
	else
		light.Enabled = false
		light.Adornee = nil
	end
end

function BarracksViewMarkers:select(part: BasePart?)
	if part == self._picked then
		return
	end
	local was = self._picked
	self._picked = part
	self:_restyle(was)
	self:_restyle(part)
	self:preview(nil)
	if part then
		adorn(self._pickLight, part, function()
			return self._picked == part
		end)
		self._pickLight.Enabled = true
		if self._hovered == part then
			self._hoverLight.Enabled = false
		end
		self._reach:place(groundOf(part), part:GetAttribute("Range"), part:GetAttribute("DeadRange"), true)
	else
		self._pickLight.Enabled = false
		self._pickLight.Adornee = nil
		self._reach:place(nil)
	end
end

--[=[
	The picked one's reach as the next level would have it, over its own --
	or put away for nil (the Upgrade button let go of).
]=]
function BarracksViewMarkers:preview(range: number?, dead: number?)
	local part = self._picked
	if not part or not range then
		self._nextReach:place(nil)
		return
	end
	self._nextReach:place(groundOf(part), range, dead, false)
end

--[=[
	The reach of a defence about to be put down, or moved, from the map
	(BarracksViewPlacer): round `ground` -- the middle of its footprint, on the
	board -- out to `range`, holed at `dead`. Put away for nil.
]=]
function BarracksViewMarkers:ghostReach(ground: CFrame?, range: number?, dead: number?)
	self._ghostReach:place(ground, range, dead, false)
end

function BarracksViewMarkers:leave()
	-- The chips shrink away rather than blink out: let go of here first, so
	-- the tag's cleanups below find none of them to take down at once
	local chips = self._chips
	self._chips = {}
	for _, entry in chips do
		if entry.watch then
			entry.watch:Disconnect()
		end
		TweenService:Create(entry.scale, SHRINK, { Scale = 0 }):Play()
		task.delay(SHRINK.Time, function()
			entry.gui:Destroy()
		end)
	end
	if self._stop then
		self._stop()
		self._stop = nil
	end
	self._hoverLight.Enabled = false
	self._pickLight.Enabled = false
	self._reach:place(nil)
	self._nextReach:place(nil)
	self._ghostReach:place(nil)
end

function BarracksViewMarkers:destroy()
	self:leave()
	for part in self._chips do
		self:_unchip(part)
	end
	self._reach:destroy()
	self._nextReach:destroy()
	self._ghostReach:destroy()
	self._hoverLight:Destroy()
	self._pickLight:Destroy()
end

-- The chips' parts, for whatever has to find one
function BarracksViewMarkers:picked(): BasePart?
	return self._picked
end

return BarracksViewMarkers
