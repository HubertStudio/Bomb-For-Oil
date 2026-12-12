--!nonstrict

--[=[
	The tesla tower's video, shown on its sign's card: a live picture of its
	stage filling the card's video box, as if a camera were filming it -- the
	lobby's Tesla video's feed, brought over (12-03).

	The video itself plays out on the stage in the world (TeslaTowerVideo), where
	the zombies' renderer and the arcs work as they do in a round. A viewport
	cannot show the world, so this keeps a copy of everything there in its own
	little scene and moves the copy to match, FRAME_RATE times a second:
	  the stage    copied once, as it stands
	  the take     every model the video has out -- each zombie -- copied as it
	               appears (again whenever a part is added to it), and every
	               part of the copy
	               put where the real one is, as see-through as it is (by its
	               Transparency: what the world hides just for this player,
	               LocalTransparencyModifier, shows here)
	  the arcs     every bolt part showing (LightningBolt.Active), matched by a
	               part of its own here

	Filmed from wherever the video says (TeslaTowerVideo:view).

	A viewport draws no Highlight and no BillboardGui, so two more layers over
	it stand in for them:
	  the glow     a second viewport, lit flat, with a plain copy of each model:
	               shown in its highlight's colour, as see-through as its fill,
	               while the real one has its highlight on (DamageHighlight: the
	               red of a hit, the blue strobe of a shock)
	  the numbers  a label for each damage number up in the world
	               (RenderDamage), put where its billboard is in the picture,
	               as big as it is there, rising and fading as it does

	Kept cheap: drawn at FRAME_RATE, not every frame; every copy moved by one
	BulkMoveTo a frame (the copies are in a WorldModel) rather than a CFrame
	each; a property only written when it has changed; and only the parts that
	show handled at all.

	While it shows, the zombies' renderer judges the video's zombies from its
	camera (viewCamera), so they are animated in full however far away the
	player stands from the stage.

	The round's arcs and damage numbers are in the world too: told where its
	take plays (a middle and the studs round it), a feed shows only those
	there.
]=]

local RunService = shared("RunService")
local Profiler = shared("Profiler")
local viewCamera = shared("viewCamera")
local LightningBolt = shared("LightningBolt")

-- Frames a second the picture is drawn at: a video's, and half the work of
-- drawing it every frame
local FRAME_RATE = 30

-- The scene's light, as the shops' item viewports have it (itemViewport)
local AMBIENT = Color3.fromRGB(170, 170, 170)
local LIGHT_COLOR = Color3.fromRGB(255, 255, 255)
local LIGHT_DIRECTION = Vector3.new(-1, -1, -0.5)

-- What DamageHighlight names a zombie's highlight
local HIGHLIGHT_NAME = "DamageHighlight"

-- What RenderDamage names a damage number's anchor (in the workspace)
local NUMBER_NAME = "DamageNumber"
-- A number's outline as thick, for every NUMBER_STROKE_PER pixels tall, as
-- the billboard's outline is in pixels
local NUMBER_STROKE_PER = 30

-- Set on a real part, and so on its copy, to match the two
local MIRROR_ID = "TeslaMirrorId"
local nextId = 0

-- What gives a part a look other than its own colour: taken off the glow's
-- copies, so all they show is the highlight's colour
local DRESSING = { "Decal", "SurfaceAppearance", "Clothing", "ShirtGraphic", "BodyColors", "Highlight" }

-- A copy of `source`, scripts out and everything held where it is put
local function copyOf(source: Instance): Instance?
	local archivable = source.Archivable
	source.Archivable = true
	local copy = source:Clone()
	source.Archivable = archivable
	if not copy then
		return nil
	end
	for _, descendant in copy:GetDescendants() do
		if descendant:IsA("BaseScript") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.LocalTransparencyModifier = 0
		elseif descendant:IsA("Decal") then
			descendant.LocalTransparencyModifier = 0
		end
	end
	if copy:IsA("BasePart") then
		copy.Anchored = true
	end
	return copy
end

-- `copy` stripped down to plain shapes for the glow: no textures, no
-- clothes, no material, and hidden until a highlight shows it
local function plain(copy: Instance)
	for _, descendant in copy:GetDescendants() do
		local dressing = false
		for _, class in DRESSING do
			if descendant:IsA(class) then
				dressing = true
				break
			end
		end
		if dressing then
			descendant:Destroy()
		elseif descendant:IsA("MeshPart") or descendant:IsA("SpecialMesh") then
			-- Guarded: a mesh that will not let go of its texture keeps it,
			-- rather than the whole copy failing
			pcall(function()
				if descendant:IsA("MeshPart") then
					descendant.TextureID = ""
				else
					descendant.TextureId = ""
				end
			end)
		end
	end
	for _, descendant in copy:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Material = Enum.Material.SmoothPlastic
			descendant.Transparency = 1
		end
	end
end

local function partsOf(root: Instance): { BasePart }
	local parts = {}
	if root:IsA("BasePart") then
		table.insert(parts, root)
	end
	for _, descendant in root:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
		end
	end
	return parts
end

-- Parts by their MIRROR_ID, in `root`
local function byMirrorId(root: Instance): { [number]: BasePart }
	local found = {}
	for _, part in partsOf(root) do
		local id = part:GetAttribute(MIRROR_ID)
		if id then
			found[id] = part
		end
	end
	return found
end

--[=[
	Where `point` in the world is in a picture `size` pixels big, seen through
	`camera` -- and how many pixels a stud is there. Nil behind the camera.
]=]
local function project(camera: Camera, size: Vector2, point: Vector3): (Vector2?, number)
	local relative = camera.CFrame:PointToObjectSpace(point)
	local depth = -relative.Z
	if depth < 0.1 or size.Y <= 0 then
		return nil, 0
	end
	local tanHalf = math.tan(math.rad(camera.FieldOfView) / 2)
	local x = relative.X / (depth * tanHalf * size.X / size.Y)
	local y = relative.Y / (depth * tanHalf)
	return Vector2.new((x + 1) / 2 * size.X, (1 - y) / 2 * size.Y), size.Y / (2 * depth * tanHalf)
end

-- A viewport filling its frame, with a WorldModel in it for the parts that
-- move (one BulkMoveTo moves them all) and a camera of its own
local function newViewport(name: string, zIndex: number): (ViewportFrame, WorldModel, Camera)
	local viewport = Instance.new("ViewportFrame")
	viewport.Name = name
	viewport.Size = UDim2.fromScale(1, 1)
	viewport.BackgroundTransparency = 1
	viewport.ZIndex = zIndex

	local world = Instance.new("WorldModel")
	world.Parent = viewport

	local camera = Instance.new("Camera")
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	return viewport, world, camera
end

-- What RenderDamage built on the number anchor `anchor`, or nil
local function numberParts(anchor: BasePart)
	local billboard = anchor:FindFirstChildOfClass("BillboardGui")
	local label = billboard and billboard:FindFirstChildOfClass("TextLabel")
	if not label then
		return nil
	end
	return { billboard = billboard, label = label, stroke = label:FindFirstChildOfClass("UIStroke") }
end

local TeslaVideoFeed = {}
TeslaVideoFeed.__index = TeslaVideoFeed

--[=[
	The stage `stage` shown in `container`, filmed from wherever `view` says
	(a CFrame in the world and a field of view), with the models the video
	puts in `take` -- its folder; nil while there is no video playing on it,
	which shows the stage alone. Given `middle` and `radius`, where its take
	plays: no arc or damage number further off than that is shown.
]=]
function TeslaVideoFeed.new(
	stage: Instance,
	take: Instance?,
	view: () -> (CFrame, number),
	container: GuiObject,
	middle: Vector3?,
	radius: number?
)
	local base = container.ZIndex

	-- The picture
	local viewport, world, camera = newViewport("TeslaVideoFeed", base + 1)
	viewport.Ambient = AMBIENT
	viewport.LightColor = LIGHT_COLOR
	viewport.LightDirection = LIGHT_DIRECTION

	-- The highlights over it: lit flat, so a copy shows its colour and nothing
	-- else
	local glow, glowWorld, glowCamera = newViewport("TeslaVideoGlow", base + 2)
	glow.Ambient = Color3.new(1, 1, 1)
	glow.LightColor = Color3.new(0, 0, 0)

	-- The damage numbers over that, kept inside the picture
	local numbers = Instance.new("Frame")
	numbers.Name = "TeslaVideoNumbers"
	numbers.Size = UDim2.fromScale(1, 1)
	numbers.BackgroundTransparency = 1
	numbers.ClipsDescendants = true
	numbers.ZIndex = base + 3

	-- The stage as it stands: its floor and the tower
	local scenery = copyOf(stage)
	if scenery then
		scenery.Parent = viewport
	end

	local self = setmetatable({
		viewport = viewport,
		world = world,
		camera = camera,
		glow = glow,
		glowWorld = glowWorld,
		glowCamera = glowCamera,
		numbers = numbers,
		view = view,
		take = take,
		middle = middle,
		radius = radius,
		-- Seconds since the picture was last drawn (FRAME_RATE)
		since = math.huge,
		-- [real model] = { copy, flat = its plain copy in the glow, entries =
		-- { real part, copy, flat, the copy's transparency, the flat's, the
		-- flat's colour } as last written, lit, highlight }
		mirrors = {},
		-- Real models to copy again before the next picture
		stale = {},
		-- The bolts' stand-ins, as many as have been needed, and what each was
		-- last given: { part, size, transparency, color }
		bolts = {},
		boltsShown = 0,
		-- RenderDamage's number anchors and what is on each (numberParts), and
		-- the label standing for each: { label, stroke }
		anchors = {},
		labels = {},
		-- Reused every picture for the BulkMoveTo, in the picture and the glow
		moves = { parts = {}, cframes = {}, count = 0 },
		glowMoves = { parts = {}, cframes = {}, count = 0 },
		connections = {},
	}, TeslaVideoFeed)

	if take then
		for _, child in take:GetChildren() do
			self.stale[child] = true
		end
		table.insert(self.connections, take.ChildAdded:Connect(function(child)
			self.stale[child] = true
		end))
		-- A part added to one after it went out means copying it again
		table.insert(self.connections, take.DescendantAdded:Connect(function(descendant)
			if not descendant:IsA("BasePart") then
				return
			end
			local model = descendant
			while model.Parent and model.Parent ~= take do
				model = model.Parent
			end
			if model.Parent == take then
				self.stale[model] = true
			end
		end))
	end

	-- The damage numbers' anchors: kept in the workspace by RenderDamage, and
	-- reused rather than made again, so found once and then as they come
	local function addAnchor(child: Instance)
		if child.Name == NUMBER_NAME and child:IsA("BasePart") then
			self.anchors[child] = numberParts(child) or false
		end
	end
	for _, child in workspace:GetChildren() do
		addAnchor(child)
	end
	table.insert(self.connections, workspace.ChildAdded:Connect(addAnchor))

	table.insert(self.connections, RunService.RenderStepped:Connect(Profiler.wrap("TeslaVideo.Feed", function(dt)
		self:_step(dt)
	end)))

	self:_draw()
	viewport.Parent = container
	glow.Parent = container
	numbers.Parent = container
	viewCamera.add(camera)
	return self
end

-- Whether `point` is where this feed's take plays (middle, radius), or it
-- was not told where that is
function TeslaVideoFeed:_inArea(point: Vector3?): boolean
	local middle = self.middle
	if not (middle and self.radius) then
		return true
	end
	return point ~= nil and (point - middle).Magnitude <= self.radius
end

-- `part` to be put at `cframe` in this picture's BulkMoveTo
local function move(moves, part: BasePart, cframe: CFrame)
	local count = moves.count + 1
	moves.count = count
	moves.parts[count] = part
	moves.cframes[count] = cframe
end

-- Everything gathered for `world` moved at once, and the lists made ready
-- for the next picture
local function flush(moves, world: WorldModel)
	local count = moves.count
	local parts, cframes = moves.parts, moves.cframes
	for index = count + 1, #parts do
		parts[index] = nil
		cframes[index] = nil
	end
	if count > 0 then
		world:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
	moves.count = 0
end

-- Both cameras put where the video is filmed from now
function TeslaVideoFeed:_film()
	local cframe, fieldOfView = self.view()
	for _, camera in { self.camera, self.glowCamera } do
		camera.CFrame = cframe
		camera.FieldOfView = fieldOfView
	end
end

-- `source`'s copies made again, their parts matched to the real ones
function TeslaVideoFeed:_mirror(source: Instance)
	local old = self.mirrors[source]
	if old then
		old.copy:Destroy()
		old.flat:Destroy()
		self.mirrors[source] = nil
	end
	if not source.Parent then
		return
	end

	local real = partsOf(source)
	for _, part in real do
		if not part:GetAttribute(MIRROR_ID) then
			nextId += 1
			part:SetAttribute(MIRROR_ID, nextId)
		end
	end

	local copy = copyOf(source)
	if not copy then
		return
	end
	local flat = copy:Clone()
	plain(flat)

	local copies, flats = byMirrorId(copy), byMirrorId(flat)
	local entries = {}
	for _, part in real do
		local id = part:GetAttribute(MIRROR_ID)
		local twin, plainTwin = copies[id], flats[id]
		if twin and plainTwin then
			-- The copy as cloned; the flat hidden, of no colour yet
			table.insert(entries, { part, twin, plainTwin, twin.Transparency, 1, nil })
		end
	end

	copy.Parent = self.world
	flat.Parent = self.glowWorld
	self.mirrors[source] = { copy = copy, flat = flat, entries = entries, lit = false, highlight = nil }
end

-- The models: every copy that shows where its real one is; its plain copy in
-- the glow where the real one's highlight is on, in its colour, as
-- see-through as it
function TeslaVideoFeed:_drawModels()
	for source in self.stale do
		self:_mirror(source)
	end
	table.clear(self.stale)

	local moves, glowMoves = self.moves, self.glowMoves
	for source, mirror in self.mirrors do
		if not source.Parent then
			mirror.copy:Destroy()
			mirror.flat:Destroy()
			self.mirrors[source] = nil
			continue
		end

		-- DamageHighlight makes one the first time it is hit, and keeps it
		local highlight = mirror.highlight
		if not highlight then
			local found = source:FindFirstChild(HIGHLIGHT_NAME)
			if found and found:IsA("Highlight") then
				highlight = found
				mirror.highlight = found
			end
		end
		local fill = if highlight and highlight.Parent and highlight.Enabled then 1 - highlight.FillTransparency else 0
		local lit = fill > 0.01
		local color = if lit then highlight.FillColor else nil

		for _, entry in mirror.entries do
			local real, twin, flat = entry[1], entry[2], entry[3]
			local seen = if real.Parent then real.Transparency else 1
			if seen ~= entry[4] then
				twin.Transparency = seen
				entry[4] = seen
			end
			local cframe = if seen < 1 then real.CFrame else nil
			if cframe then
				move(moves, twin, cframe)
			end

			local glowSeen = if lit and cframe then 1 - fill * (1 - seen) else 1
			if glowSeen ~= entry[5] then
				flat.Transparency = glowSeen
				entry[5] = glowSeen
			end
			if glowSeen < 1 then
				if color ~= entry[6] then
					flat.Color = color
					entry[6] = color
				end
				move(glowMoves, flat, cframe)
			end
		end
		mirror.lit = lit
	end
end

-- The arcs: every bolt part showing, by a stand-in of its own; the stand-ins
-- left over hidden
function TeslaVideoFeed:_drawBolts()
	local moves = self.moves
	local shown = 0
	for bolt in LightningBolt.Active do
		if not bolt.Enabled then
			continue
		end
		-- Only those where its own take plays, by where the bolt starts
		local from = bolt.Attachment0
		if not self:_inArea(from and from.WorldPosition) then
			continue
		end
		for _, part in bolt.Parts do
			local seen = part.Transparency
			if seen >= 1 then
				continue
			end
			shown += 1
			local slot = self.bolts[shown]
			if not slot then
				local twin = part:Clone()
				twin.Anchored = true
				twin.Parent = self.world
				slot = { twin, nil, nil, nil }
				self.bolts[shown] = slot
			end
			local twin = slot[1]
			local size, color = part.Size, part.Color
			if size ~= slot[2] then
				twin.Size = size
				slot[2] = size
			end
			if seen ~= slot[3] then
				twin.Transparency = seen
				slot[3] = seen
			end
			if color ~= slot[4] then
				twin.Color = color
				slot[4] = color
			end
			move(moves, twin, part.CFrame)
		end
	end

	-- Those showing last time and not now: hidden
	for index = shown + 1, self.boltsShown do
		local slot = self.bolts[index]
		slot[1].Transparency = 1
		slot[3] = 1
	end
	self.boltsShown = shown
end

-- The damage numbers: each one up in the world, by its label, where its
-- billboard is in the picture and as big as it is there
function TeslaVideoFeed:_drawNumbers()
	local size = self.numbers.AbsoluteSize
	for anchor, built in self.anchors do
		if not anchor.Parent then
			self.anchors[anchor] = nil
			local gone = self.labels[anchor]
			if gone then
				gone.label:Destroy()
				self.labels[anchor] = nil
			end
			continue
		end

		local stand = self.labels[anchor]
		local at, perStud = nil, 0
		if built and built.billboard.Enabled and self:_inArea(anchor.Position) then
			at, perStud = project(self.camera, size, anchor.Position + built.billboard.StudsOffsetWorldSpace)
		end
		if not at then
			if stand and stand.label.Visible then
				stand.label.Visible = false
			end
			continue
		end

		if not stand then
			local label = Instance.new("TextLabel")
			label.Name = "DamageNumber"
			label.AnchorPoint = Vector2.new(0.5, 0.5)
			label.BackgroundTransparency = 1
			label.TextScaled = true
			label.FontFace = built.label.FontFace
			label.ZIndex = self.numbers.ZIndex
			local stroke = Instance.new("UIStroke")
			stroke.Parent = label
			label.Parent = self.numbers
			stand = { label = label, stroke = stroke }
			self.labels[anchor] = stand
		end

		local billboard, source, sourceStroke = built.billboard, built.label, built.stroke
		local label = stand.label
		local height = billboard.Size.Y.Scale * perStud + billboard.Size.Y.Offset
		label.Position = UDim2.fromOffset(at.X, at.Y)
		label.Size = UDim2.fromOffset(billboard.Size.X.Scale * perStud + billboard.Size.X.Offset, height)
		label.Text = source.Text
		label.TextColor3 = source.TextColor3
		label.TextTransparency = source.TextTransparency
		label.Visible = true
		if sourceStroke then
			stand.stroke.Color = sourceStroke.Color
			stand.stroke.Transparency = sourceStroke.Transparency
			stand.stroke.Thickness = math.max(1, sourceStroke.Thickness * height / NUMBER_STROKE_PER)
		end
	end
end

-- One picture, as everything is in the world now
function TeslaVideoFeed:_draw()
	self:_film()
	self:_drawModels()
	self:_drawBolts()
	flush(self.moves, self.world)
	flush(self.glowMoves, self.glowWorld)
	self:_drawNumbers()
end

-- Every frame: a new picture once FRAME_RATE says it is time
function TeslaVideoFeed:_step(dt: number)
	local frame = 1 / FRAME_RATE
	self.since += dt
	if self.since < frame then
		return
	end
	-- Kept in step with the clock, but never owing more than one picture
	self.since = math.min(self.since - frame, frame)
	self:_draw()
end

function TeslaVideoFeed:Destroy()
	for _, connection in self.connections do
		connection:Disconnect()
	end
	table.clear(self.connections)
	viewCamera.remove(self.camera)
	self.viewport:Destroy()
	self.glow:Destroy()
	self.numbers:Destroy()
end

return TeslaVideoFeed
