--!nonstrict

--[=[
	A tycoon upgrade's panel drawn on the building itself rather than on a
	sign standing beside it: on every part named UpgradePanel in its model
	(the user, 11-27: "i want to change the model of the Drills, and now i
	have a part (or more) inside this called UpgradePanel and there you
	should put a Surface gui that looks exactly like this") -- the drill's,
	the hoses' ("do the same thing for upgrade panels for hoses") and the
	oil tank's.

	The window's studded header with the name and the level it goes to
	(LV 1 > LV 2), and under it one big green button with the cash and the
	price, pressed to buy. Drawn in the HUD's kit (UiBuild), as the signs are
	(UpgradePanel), on a SurfaceGui on the part: on the face its Face
	attribute names ("Front", "Back", "Left" or "Right"), else on both of
	its broad upright faces -- so a sign board reads from either side. The
	board takes the face's own shape: the header stays as it is and the
	button fills the rest.

	A building can ask for its front only (outwardOnly: the hoses', the
	tank's -- the user, 12-04: "put the button only at the front side, not
	also the backside of the upgrade panel"; the drill's too, till 12-07):
	then each part is drawn on the one of the two faces turned out of its
	model, where it is read from, and not on the one turned in -- seen
	through the tank's glass, or the hose machine's frame.

	The parts are looked for in the building's marker in the workspace -- by
	its name, or by a tag ({ tag = "Hoses" }) -- whose model is built inside
	it on this client: the drill's, DrillModel1 (DrillController), the hose
	machine's, tagged Hoses (MiningController), the tank's, tagged
	PetrolTankModel (PetrolController). The marker stays while its model is
	swapped, so a level-up's new model gets its board as it arrives, and the
	old one's goes with it, both shrinking and growing with their model.
	(Each frame it makes sure too: a destroyed model's events can be dropped
	with it.) A marker with no UpgradePanel part is said, once.

	Its button is pressed as the signs' is: an invisible screen button (the
	proxy) laid over where it shows, every frame, while it is in reach, seen
	from the front and not behind anything solid -- clicked with the mouse,
	with the dot in first person, or tapped. The SurfaceGui itself takes no
	input, so from out of reach a click on it is the bomb's or the gun's.

	While the money is there for it, the signs' gold arrow bobs over it
	(markerArrow). At the last level it says MAX and sells nothing. Walked
	right up to (NEAR), what it sells rises up out of it on a big card, a row
	a stat (upgradeDetailCard).

	  local panel = ModelUpgradePanel.new(host, onPress, onParts?)
	                                    host: "DrillModel1", or { tag = "Hoses" }
	  panel:SetInfo(info)               upgradeBenefits.describe's
	  panel:SetPrice(price)
	  panel:SetState(affordable, busy)  busy: mid level-up (UpgradeLock)
	  panel:SetMaxed(title)             at the last level
	  panel:HasParts()                  whether it is drawn anywhere
	  panel:Destroy()

	onParts(has) is called once the first board is up, and once the last has
	been gone a moment (a level-up takes the old model away just before the
	new one comes).

	options, for a board that is no upgrade (the stacker's SELL,
	StackerController):
	  partName  what its parts are called, for UpgradePanel
	  arrow     false: no gold arrow over it
	  card      false: nothing rises out of it walked up to
	and for one that is:
	  outwardOnly  true: each part drawn on its outer face only (above)
]=]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local UiPixelScale = shared("UiPixelScale")
local PromptConfig = shared("PromptConfig")
local markerArrow = shared("markerArrow")
local viewportOrigin = shared("viewportOrigin")
local surfaceFaces = shared("surfaceFaces")
local upgradeDetailCard = shared("upgradeDetailCard")
local upgradeBoardFace = shared("upgradeBoardFace")

local LocalPlayer = Players.LocalPlayer

-- ---------------------------------------------------------------------------- what it is drawn on

local PART_NAME = "UpgradePanel"
-- How long after its last board went it is said to have none: a level-up
-- takes the old model away just before it builds the new one
local GONE_GRACE = 2
-- How long a marker may stand with no UpgradePanel part in it before that is
-- said: its model may still be on its way
local MISSING_AFTER = 10
-- [a marker's name or tag] = true once said that it has no UpgradePanel part
local warnedMissing: { [string]: boolean } = {}
-- How squarely a part has to stand off its model's middle, along the ground,
-- for one of its faces to be taken for the outer one (outwardOnly): the dot
-- of the face's way with the way out to the part
local OUTWARD_MIN = 0.25

-- ---------------------------------------------------------------------------- how it is drawn

-- What is on it, and how it is laid out, is upgradeBoardFace's: the signs
-- are drawn the same (UpgradePanel)
-- Not drawn further off than this
local DRAW_DISTANCE = 120

-- ---------------------------------------------------------------------------- pressing it

-- Pressed from no further than any prompt is used, from the character
local REACH = PromptConfig.MaxDistance
-- A second press this soon after one is the same click
local PRESS_GAP = 0.35
-- On a touch screen the button takes a finger at no smaller than this across
local TOUCH_TARGET = 48

-- The signs' arrow over it while it can be bought (UpgradePanel): studs long,
-- wide and thin, how far over the part's top its tip is, how far and how
-- often it bobs
local MARKER_LENGTH, MARKER_WIDTH, MARKER_THICKNESS = 2.4, 3, 0.16
local MARKER_GAP = 0.8
local MARKER_BOB, MARKER_BOB_SPEED = 0.6, 1.2

--[=[
	Walked right up to -- NEAR studs from a board, along the ground, in front
	of it -- the details of what it sells rise up out of it, big, on a card
	(upgradeDetailCard; the user, 11-29: "if the character get really close to
	the upgradepanel like 5 studs, it should go the ui upwards, showing
	something like this, but pretty big so third person players can see it").
	The nearest board of all only, let go NEAR_LEAVE further on.
]=]
local NEAR, NEAR_LEAVE = 5, 1

-- ---------------------------------------------------------------------------- shared by every panel

local panels: { [any]: boolean } = {}
local bound = false
local inputGui: ScreenGui? = nil
local arrowFolder: Folder? = nil

-- What stands between the camera and a button: anything solid but the
-- character and the building it is drawn on
local occlusion = RaycastParams.new()
occlusion.FilterType = Enum.RaycastFilterType.Exclude
occlusion.RespectCanCollide = true
-- An invisible part in the way hides nothing, so it is looked through (a
-- building's collision box, the marker its model stands in) -- past at most
-- this many of them
local SEE_THROUGH, MAX_SEE_THROUGH = 0.99, 4

-- Whether something that can be seen stands on the line from `from` along
-- `along`
local function blocked(from: Vector3, along: Vector3): boolean
	for _ = 1, MAX_SEE_THROUGH do
		local hit = workspace:Raycast(from, along, occlusion)
		if not hit then
			return false
		end
		local part = hit.Instance
		if not (part:IsA("BasePart") and part.Transparency >= SEE_THROUGH) then
			return true
		end
		-- (Only for this frame: each panel's step sets the filter afresh)
		occlusion:AddToFilter(part)
	end
	return true
end

-- The screen the proxies live on: the whole viewport, under every other
-- screen, so a HUD button over a panel's is the HUD's
local function screen(): ScreenGui
	if inputGui and inputGui.Parent then
		return inputGui
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "ModelUpgradePanelInput"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.DisplayOrder = -10
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	inputGui = gui
	return gui
end

-- Where the arrows hang: this client's own, out of every ray's way
local function arrows(): Folder
	if arrowFolder and arrowFolder.Parent then
		return arrowFolder
	end
	local folder = Instance.new("Folder")
	folder.Name = "ModelUpgradePanels"
	folder.Parent = workspace
	arrowFolder = folder
	return folder
end

--[=[
	The point `u` across and `v` down (0 to 1) of what is drawn on `face` of
	`part`, out in the world. Seen from in front of the face, its left is
	the viewer's left: on Front, the part's +X (as UpgradePanel has it).
]=]
local function facePoint(part: BasePart, face: Enum.NormalId, u: number, v: number): Vector3
	local s = part.Size
	local y = s.Y / 2 - v * s.Y
	local at
	if face == Enum.NormalId.Front then
		at = Vector3.new(s.X / 2 - u * s.X, y, -s.Z / 2)
	elseif face == Enum.NormalId.Back then
		at = Vector3.new(-s.X / 2 + u * s.X, y, s.Z / 2)
	elseif face == Enum.NormalId.Right then
		at = Vector3.new(s.X / 2, y, s.Z / 2 - u * s.Z)
	else
		at = Vector3.new(-s.X / 2, y, -s.Z / 2 + u * s.Z)
	end
	return part.CFrame * at
end

local function faceNormal(part: BasePart, face: Enum.NormalId): Vector3
	return part.CFrame:VectorToWorldSpace(Vector3.FromNormalId(face))
end

--[=[
	Of `faces` (surfaceFaces.of's), the one turned out of the model `part` is
	in -- the model built in `host`, the marker -- away from its middle,
	along the ground. All of them when there is no telling: one face only
	(its Face attribute names it), or the part standing about the middle.
]=]
local function outwardFaces(part: BasePart, faces: { Enum.NormalId }, host: Instance?): { Enum.NormalId }
	if #faces < 2 then
		return faces
	end
	-- The model built in the marker that the part is in, else the nearest one
	local model: Instance? = nil
	local node: Instance? = part
	while node and node.Parent and node.Parent ~= host do
		node = node.Parent
	end
	if node and node.Parent == host and node:IsA("Model") then
		model = node
	else
		model = part:FindFirstAncestorWhichIsA("Model")
	end
	if not (model and model:IsA("Model")) then
		return faces
	end
	local middle = model:GetBoundingBox().Position
	local away = part.Position - middle
	away = Vector3.new(away.X, 0, away.Z)
	if away.Magnitude < 1e-3 then
		return faces
	end
	away = away.Unit
	local best, bestDot = nil, -math.huge
	for _, face in faces do
		local dot = faceNormal(part, face):Dot(away)
		if dot > bestDot then
			best, bestDot = face, dot
		end
	end
	if not best or bestDot < OUTWARD_MIN then
		return faces
	end
	return { best }
end

-- The middle of a part's top, whichever way it is turned
local function halfHeightOf(part: BasePart): number
	local cframe, size = part.CFrame, part.Size
	return (
		math.abs(cframe.RightVector.Y) * size.X
		+ math.abs(cframe.UpVector.Y) * size.Y
		+ math.abs(cframe.LookVector.Y) * size.Z
	) / 2
end

-- ---------------------------------------------------------------------------- every frame

local function step(deltaTime: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local rootAt = if root and root:IsA("BasePart") then root.Position else nil
	-- (as it stands, held through a jump: the card over its head stays put)
	local standingY = upgradeDetailCard.standing(character, rootAt)
	local origin = viewportOrigin(screen())
	local now = os.clock()
	-- The board walked right up to (NEAR): the nearest of every panel's, its
	-- card shown there and every other one put away
	local nearest, nearestPart, nearestNormal, nearestAt = nil, nil, nil, math.huge
	if rootAt then
		for panel in panels do
			local part, normal, away = panel:_nearestBoard(rootAt)
			local limit = if part and part == panel._cardPart then NEAR + NEAR_LEAVE else NEAR
			if part and away <= limit and away < nearestAt then
				nearest, nearestPart, nearestNormal, nearestAt = panel, part, normal, away
			end
		end
	end
	for panel in panels do
		if panel == nearest and rootAt then
			panel._cardPart = nearestPart
			panel._card:Show(nearestPart, nearestNormal, rootAt, standingY)
		else
			panel._cardPart = nil
			panel._card:Hide()
		end
		panel._card:Step(deltaTime)
		panel:_step(camera, rootAt, origin, now)
	end
end

local function track(panel, on: boolean)
	panels[panel] = if on then true else nil
	if on and not bound then
		bound = true
		-- Just after the camera has moved for the frame, so the proxies sit
		-- where the boards are drawn
		RunService:BindToRenderStep("ModelUpgradePanels", Enum.RenderPriority.Camera.Value + 1, step)
	elseif not on and bound and next(panels) == nil then
		bound = false
		RunService:UnbindFromRenderStep("ModelUpgradePanels")
	end
end

-- ---------------------------------------------------------------------------- a panel

local ModelUpgradePanel = {}
ModelUpgradePanel.__index = ModelUpgradePanel

function ModelUpgradePanel.new(
	host: string | { tag: string },
	onPress: () -> (),
	onParts: ((boolean) -> ())?,
	options: { partName: string?, arrow: boolean?, card: boolean?, outwardOnly: boolean? }?
)
	local tag = if type(host) == "table" then host.tag else nil
	options = options or {}
	local self = setmetatable({
		-- Its building's marker: the one tagged `_hostTag`, else the first
		-- named `_hostName`; `_label` either, for the proxy and what is said
		_hostName = if tag then nil else host,
		_hostTag = tag,
		_label = tag or host,
		-- What its parts are called, and whether it has the gold arrow over it
		-- and the details rising out of it walked up to
		_partName = options.partName or PART_NAME,
		_hasArrow = options.arrow ~= false,
		_hasCard = options.card ~= false,
		-- Each part drawn on its outer face only (outwardFaces)
		_outwardOnly = options.outwardOnly == true,
		_onPress = onPress,
		_onParts = onParts,
		_info = nil,
		_maxedTitle = nil,
		_price = nil,
		_affordable = false,
		_busy = false,
		-- [part] = { faces = { a face's board }, arrow = markerArrow }
		_boards = {},
		_count = 0,
		-- What onParts was last told
		_told = false,
		_host = nil,
		_hostConnections = nil,
		_waiting = nil,
		_pressedAt = 0,
		-- The details risen over a board walked right up to (NEAR), and over
		-- which part they stand
		_card = upgradeDetailCard.new(arrows()),
		_cardPart = nil,
		_alive = true,
	}, ModelUpgradePanel)
	track(self, true)
	self:_watch()
	return self
end

function ModelUpgradePanel:SetInfo(info)
	if not self._alive then
		return
	end
	self._info = info
	self._card:SetInfo(if self._maxedTitle then nil else info)
	self:_drawAll()
end

function ModelUpgradePanel:SetPrice(price: number?)
	if self._price == price then
		return
	end
	self._price = price
	self:_refreshAll()
end

function ModelUpgradePanel:SetState(affordable: boolean, busy: boolean)
	if self._affordable == affordable and self._busy == busy then
		return
	end
	self._affordable = affordable
	self._busy = busy
	self:_refreshAll()
end

-- At the last level: the name, MAX, and a gold plate with nothing to buy
function ModelUpgradePanel:SetMaxed(title: string)
	if not self._alive or self._maxedTitle == title then
		return
	end
	self._maxedTitle = title
	-- Nothing left to buy, nothing to detail
	self._card:SetInfo(nil)
	self:_drawAll()
end

function ModelUpgradePanel:HasParts(): boolean
	return self._count > 0
end

function ModelUpgradePanel:Destroy()
	if not self._alive then
		return
	end
	self._alive = false
	track(self, false)
	self._card:Destroy()
	self:_detach()
	if self._waiting then
		self._waiting:Disconnect()
		self._waiting = nil
	end
end

-- ---------------------------------------------------------------------------- finding its parts

-- Its building's marker in the world now, if it is: the one with its tag, or
-- the first with its name
function ModelUpgradePanel:_findHost(): Instance?
	if self._hostTag then
		for _, tagged in CollectionService:GetTagged(self._hostTag) do
			if tagged:IsDescendantOf(workspace) then
				return tagged
			end
		end
		return nil
	end
	return workspace:FindFirstChild(self._hostName, true)
end

-- Its building's marker, now or once it is in the world, and again after it
-- leaves (streamed out and back, or rebuilt)
function ModelUpgradePanel:_watch()
	if not self._alive or self._waiting then
		return
	end
	local host = self:_findHost()
	if host then
		self:_attach(host)
		return
	end
	local function arrived(instance: Instance)
		if not (self._waiting and instance:IsDescendantOf(workspace)) then
			return
		end
		self._waiting:Disconnect()
		self._waiting = nil
		self:_attach(instance)
	end
	if self._hostTag then
		self._waiting = CollectionService:GetInstanceAddedSignal(self._hostTag):Connect(arrived)
	else
		self._waiting = workspace.DescendantAdded:Connect(function(descendant)
			if descendant.Name == self._hostName then
				arrived(descendant)
			end
		end)
	end
end

function ModelUpgradePanel:_attach(host: Instance)
	self._host = host
	-- Said, once, if it is still bare a while on: a model without the part
	task.delay(MISSING_AFTER, function()
		if self._alive and self._host == host and self._count == 0 then
			self:_warnMissing(host)
		end
	end)
	self._hostConnections = {
		host.DescendantAdded:Connect(function(descendant)
			self:_consider(descendant)
		end),
		host.DescendantRemoving:Connect(function(descendant)
			if self._boards[descendant] then
				self:_removePart(descendant)
			end
		end),
		host.AncestryChanged:Connect(function()
			if host:IsDescendantOf(workspace) then
				return
			end
			self:_detach()
			self:_watch()
		end),
	}
	for _, descendant in host:GetDescendants() do
		self:_consider(descendant)
	end
end

-- Off its building: every board taken down
function ModelUpgradePanel:_detach()
	if self._hostConnections then
		for _, connection in self._hostConnections do
			connection:Disconnect()
		end
		self._hostConnections = nil
	end
	self._host = nil
	for part in self._boards do
		self:_removePart(part)
	end
end

function ModelUpgradePanel:_consider(descendant: Instance)
	if descendant.Name == self._partName and descendant:IsA("BasePart") and not self._boards[descendant] then
		self:_addPart(descendant)
	end
end

function ModelUpgradePanel:_addPart(part: BasePart)
	local faces = {}
	local drawnOn = surfaceFaces.of(part)
	if self._outwardOnly then
		drawnOn = outwardFaces(part, drawnOn, self._host)
	end
	for _, face in drawnOn do
		local board = self:_newFace(part, face)
		table.insert(faces, board)
		self:_draw(board)
	end
	self._boards[part] = {
		faces = faces,
		arrow = markerArrow.new(arrows(), MARKER_LENGTH, MARKER_WIDTH, MARKER_THICKNESS),
	}
	self._count += 1
	self:_tell()
end

function ModelUpgradePanel:_removePart(part: BasePart)
	local entry = self._boards[part]
	if not entry then
		return
	end
	self._boards[part] = nil
	for _, board in entry.faces do
		if board.proxy then
			board.proxy:Destroy()
		end
		board.gui:Destroy()
	end
	entry.arrow:destroy()
	self._count -= 1
	self:_tell()
end

-- onParts told of the first board up at once, and of the last gone only once
-- it has stayed gone a moment (GONE_GRACE)
function ModelUpgradePanel:_tell()
	local has = self._count > 0
	if has == self._told then
		return
	end
	if has then
		self._told = true
		if self._onParts then
			self._onParts(true)
		end
		return
	end
	task.delay(GONE_GRACE, function()
		if self._alive and self._told and self._count == 0 then
			self._told = false
			if self._onParts then
				self._onParts(false)
			end
			if self._host then
				self:_warnMissing(self._host)
			end
		end
	end)
end

-- Said once: `host` has nothing to draw on, naming the models in it -- so a
-- level's model left without the part is plain to see
function ModelUpgradePanel:_warnMissing(host: Instance)
	if warnedMissing[self._label] then
		return
	end
	warnedMissing[self._label] = true
	local models = {}
	for _, child in host:GetChildren() do
		if child:IsA("Model") then
			table.insert(models, child.Name)
		end
	end
	warn(
		("ModelUpgradePanel: no part named %s in %s%s -- nothing to draw the upgrade on there, so its sign stands in"):format(
			self._partName,
			host:GetFullName(),
			if #models > 0 then " (" .. table.concat(models, ", ") .. ")" else ""
		)
	)
end

-- ---------------------------------------------------------------------------- drawing

-- A face's SurfaceGui, the shape of the face, drawn on by _draw
function ModelUpgradePanel:_newFace(part: BasePart, face: Enum.NormalId)
	local design = upgradeBoardFace.designFor(surfaceFaces.size(part, face))
	local scale = upgradeBoardFace.canvasScaleFor(design)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "UpgradePanelGui"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = design * scale
	-- Unlit, as the HUD is and the signs are; hidden behind walls like the
	-- world it is in
	gui.LightInfluence = 0
	gui.Brightness = 1
	gui.AlwaysOnTop = false
	gui.MaxDistance = DRAW_DISTANCE
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	-- Pressed through its proxy alone
	gui.Active = false
	gui.Parent = part
	UiPixelScale.watch(gui)
	return {
		part = part,
		face = face,
		design = design,
		-- Canvas pixels to the design's
		scale = scale,
		gui = gui,
	}
end

function ModelUpgradePanel:_drawAll()
	for _, entry in self._boards do
		for _, board in entry.faces do
			self:_draw(board)
		end
	end
end

function ModelUpgradePanel:_refreshAll()
	for _, entry in self._boards do
		for _, board in entry.faces do
			self:_refresh(board)
		end
	end
end

-- A face drawn again, whole (upgradeBoardFace): the header for the level it
-- goes to, the button under it, and a new proxy (the old one's presses drove
-- the old button)
function ModelUpgradePanel:_draw(board)
	if board.proxy then
		board.proxy:Destroy()
		board.proxy = nil
	end

	local info, maxed = self._info, self._maxedTitle ~= nil
	local proxy = nil
	if info and not maxed then
		proxy = Instance.new("TextButton")
		proxy.Name = self._label .. "UpgradePanel"
		proxy.Text = ""
		proxy.BackgroundTransparency = 1
		proxy.AutoButtonColor = false
		proxy.Selectable = false
		proxy.Active = true
		proxy.Visible = false
		proxy.Activated:Connect(function()
			self:_press()
		end)
		proxy.Parent = screen()
	end
	board.proxy = proxy
	upgradeBoardFace.draw(board, info, self._maxedTitle, proxy)
	self:_refresh(board)
end

-- The price and the button, as the money and the level-up stand
function ModelUpgradePanel:_refresh(board)
	upgradeBoardFace.refresh(board, self._price, self._affordable, self._busy, self._maxedTitle ~= nil)
end

-- ---------------------------------------------------------------------------- pressing it

function ModelUpgradePanel:_press()
	local now = os.clock()
	if now - self._pressedAt < PRESS_GAP then
		return
	end
	self._pressedAt = now
	task.spawn(self._onPress)
end

-- A frame: every face's proxy over its button where it shows, and the arrow
-- over each part while it can be bought
function ModelUpgradePanel:_step(camera: Camera, root: Vector3?, origin: Vector2, now: number)
	if not self._alive then
		return
	end
	-- Its marker, or a part with a board, gone without a word -- a destroyed
	-- instance's events can be dropped with it (deferred signals) -- let go
	-- of here as well, rather than held on to with no board to show
	local host = self._host
	if host then
		if not host:IsDescendantOf(workspace) then
			self:_detach()
			self:_watch()
			return
		end
		for part in self._boards do
			if not part:IsDescendantOf(host) then
				self:_removePart(part)
			end
		end
	end
	if self._count == 0 then
		return
	end
	local eye = camera.CFrame.Position
	local exclude = {}
	if self._host then
		table.insert(exclude, self._host)
	end
	if LocalPlayer.Character then
		table.insert(exclude, LocalPlayer.Character)
	end
	occlusion.FilterDescendantsInstances = exclude

	local buyable = self._hasArrow
		and self._info ~= nil
		and self._maxedTitle == nil
		and self._affordable
		and not self._busy
		-- Not through the tutorial's steps: its own arrow is the one to follow
		and LocalPlayer:GetAttribute("TutorialStep") == nil
	for part, entry in self._boards do
		for _, board in entry.faces do
			self:_placeProxy(board, camera, root, eye, origin)
		end
		local near = root ~= nil and (root - part.Position).Magnitude <= DRAW_DISTANCE
		if buyable and near and part:IsDescendantOf(workspace) and not self._card:IsShown() then
			local bob = MARKER_BOB * math.sin(now * MARKER_BOB_SPEED * math.pi * 2)
			local lift = halfHeightOf(part) + MARKER_GAP + MARKER_LENGTH / 2 + bob
			entry.arrow:place(part.Position + Vector3.new(0, lift, 0), eye)
		else
			entry.arrow:hide()
		end
	end
end

--[=[
	The board of this panel's nearest `root` along the ground -- which of its
	parts, the way the face drawn on it that `root` stands in front of looks,
	and how far -- while it has details to show: a level still to buy. Nil
	with none.
]=]
function ModelUpgradePanel:_nearestBoard(root: Vector3): (BasePart?, Vector3?, number)
	if not (self._alive and self._hasCard and self._info and self._maxedTitle == nil) then
		return nil, nil, math.huge
	end
	local best, bestNormal, bestAway = nil, nil, math.huge
	for part, entry in self._boards do
		if not part:IsDescendantOf(workspace) then
			continue
		end
		-- Along the ground, from the nearest point of its box
		local half = part.Size / 2
		local at = part.CFrame:PointToObjectSpace(root)
		local clamped = Vector3.new(
			math.clamp(at.X, -half.X, half.X),
			math.clamp(at.Y, -half.Y, half.Y),
			math.clamp(at.Z, -half.Z, half.Z)
		)
		local nearest = part.CFrame:PointToWorldSpace(clamped)
		local offset = root - nearest
		local away = Vector3.new(offset.X, 0, offset.Z).Magnitude
		-- The drawn face it stands most in front of
		local toRoot = root - part.Position
		local normal, facing = nil, -math.huge
		for _, board in entry.faces do
			local n = faceNormal(part, board.face)
			-- (an upright face: the card stands facing its way)
			local flat = Vector3.new(n.X, 0, n.Z)
			local dot = n:Dot(toRoot)
			if flat.Magnitude > 0.5 and dot > facing then
				normal, facing = n, dot
			end
		end
		if normal and facing > 0 and away < bestAway then
			best, bestNormal, bestAway = part, normal, away
		end
	end
	return best, bestNormal, bestAway
end

-- The proxy over the button where it shows on the screen, while it can be
-- pressed: in reach, seen from the front, in front of the camera, with
-- nothing solid in the way
function ModelUpgradePanel:_placeProxy(board, camera: Camera, root: Vector3?, eye: Vector3, origin: Vector2)
	local proxy, box = board.proxy, board.buttonRect
	if not (proxy and box) then
		return
	end
	local function hide()
		if proxy.Visible then
			proxy.Visible = false
		end
	end
	local part, face, design = board.part, board.face, board.design
	if not part:IsDescendantOf(workspace) then
		hide()
		return
	end
	local function at(x: number, y: number): Vector3
		return facePoint(part, face, x / design.X, y / design.Y)
	end

	local middle = at(box.x + box.w / 2, box.y + box.h / 2)
	if not root or (root - middle).Magnitude > REACH then
		hide()
		return
	end
	-- From behind its face there is nothing drawn to press
	if (eye - middle):Dot(faceNormal(part, face)) <= 0 then
		hide()
		return
	end

	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	for _, corner in
		{ { box.x, box.y }, { box.x + box.w, box.y }, { box.x, box.y + box.h }, { box.x + box.w, box.y + box.h } }
	do
		-- (Only behind the camera counts: a corner just off the edge leaves
		-- the rest of the button there to press)
		local point = camera:WorldToViewportPoint(at(corner[1], corner[2]))
		if point.Z <= 0 then
			hide()
			return
		end
		minX, minY = math.min(minX, point.X), math.min(minY, point.Y)
		maxX, maxY = math.max(maxX, point.X), math.max(maxY, point.Y)
	end
	local viewport = camera.ViewportSize
	if maxX < 0 or maxY < 0 or minX > viewport.X or minY > viewport.Y or maxX - minX < 2 or maxY - minY < 2 then
		hide()
		return
	end

	-- Behind a wall it is not there to press, as it is not there to see
	local toButton = middle - eye
	if toButton.Magnitude > 0.5 then
		if blocked(eye, toButton.Unit * (toButton.Magnitude - 0.3)) then
			hide()
			return
		end
	end

	-- On a touch screen, a finger's worth across at the least
	if UserInputService.TouchEnabled then
		local growX = math.max(TOUCH_TARGET - (maxX - minX), 0) / 2
		local growY = math.max(TOUCH_TARGET - (maxY - minY), 0) / 2
		minX, maxX = minX - growX, maxX + growX
		minY, maxY = minY - growY, maxY + growY
	end

	proxy.Position = UDim2.fromOffset(minX - origin.X, minY - origin.Y)
	proxy.Size = UDim2.fromOffset(maxX - minX, maxY - minY)
	-- The nearest one's on top where two overlap
	proxy.ZIndex = math.clamp(1000 - math.floor(toButton.Magnitude * 4), 1, 1000)
	if not proxy.Visible then
		proxy.Visible = true
	end
end

return ModelUpgradePanel
