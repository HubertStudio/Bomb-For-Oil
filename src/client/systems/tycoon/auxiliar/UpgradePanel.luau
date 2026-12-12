--!nonstrict

--[=[
	A tycoon upgrade's panel: a board out in the world, standing where the
	upgrade's button used to be -- the thing's name, the level it goes to, and
	one big button with the price, that buys it (the user, 11-16: "a gui panel
	that writes all the benefits for upgrading or unlocking that element ... a
	button on the gui that can be pressed ... oblique towards the player, keep
	the ui style of the game"). Drawn as a building's own board is
	(upgradeBoardFace; the user, 11-29: "use the same UpgradePanel Frame as
	you have done it for drills and hoses"); what buying gives -- a row a
	stat, now › after, or for an unlock what it comes with -- rises on a card
	over it, walked right up to (NEAR).

	Drawn in the HUD's kit (UiBuild: the lobby's window, chip and 3D button)
	on a SurfaceGui, on a part standing on the floor at the upgrade's
	marker. It stands still and upright (LEAN), facing the way the marker is
	turned. Seen from behind there is nothing: the board is drawn on its
	front only.

	Its button is pressed as any screen button is: clicked with the mouse, with
	the dot in first person, or tapped. Roblox's own input on a world GUI needs
	its part in the way of every ray (CanQuery) and is reported to miss clicks
	in first person, the game's own view -- so the board takes none. An
	invisible screen button (the proxy) is laid over where the panel's button
	shows on the screen, every frame, for as long as the panel is in reach,
	seen from the front, and nothing solid stands in front of it. A click on it
	is a UI click like any
	other: the bomb, the gun, defence placement and the look-and-hold all leave
	it alone (they skip processed input, and PromptHighlightController's
	pressOnButton finds the proxy under the press). The panel's own part is in
	no ray's way at all (CanQuery off).

	  local panel = UpgradePanel.new(marker, onPress)
	  panel:SetInfo(info)                 upgradeBenefits.describe's
	  panel:SetPrice(price)
	  panel:SetState(affordable, busy)    busy: mid level-up (UpgradeLock)
	  panel:SetShown(shown)               out of sight (the hoses arriving)
	  panel:SetHeld(held)                 its button shown held down
	  panel:Destroy()

	It stays the size it is, aimed at or not (the user, 11-29: "remove the
	thing of increasing the size of the panel if i hold the mouse over it like
	1 s"; it grew 1.3 times on a spring from 11-16). Nothing stands over or
	behind it (the user, 11-29: "now remove the showcase model").

	While the money is there for what it sells, a big gold arrowhead bobs
	over it, pointing down at it -- the tutorial's marker (markerArrow,
	_stepArrow). Not over one sold for Robux (info.robux: the tesla tower's,
	TeslaTowerController), which no money of the game's buys, nor over a
	locked one (info.locked: LockedDefencePanelController), which nothing
	buys yet.

	Walked right up to -- NEAR studs, in front of it -- its details rise out
	of its top on a big card, over the character's head: the card a
	building's own board raises (upgradeDetailCard). The sign is not selected
	meanwhile.
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local notifyError = shared("notifyError")
local isOnThumbstick = shared("isOnThumbstick")
local UiAssets = shared("UiAssets")
local UiButton = shared("UiButton")
local UiPixelScale = shared("UiPixelScale")
local PromptConfig = shared("PromptConfig")
local markerArrow = shared("markerArrow")
local upgradeDetailCard = shared("upgradeDetailCard")
local upgradeBoardFace = shared("upgradeBoardFace")

local LocalPlayer = Players.LocalPlayer

-- ---------------------------------------------------------------------------- out in the world

--[=[
	The board: a building's own (upgradeBoardFace), the shape of the user's
	picture of one (740 by 297), SIGN_SIZE studs -- 5 across, as the signs
	have been since 11-16, and 2 up.
]=]
local SIGN_SIZE = Vector2.new(5, 2)
-- In design pixels, and its canvas's pixels to those (upgradeBoardFace)
local DESIGN = upgradeBoardFace.designFor(SIGN_SIZE)
local CANVAS_SCALE = upgradeBoardFace.canvasScaleFor(DESIGN)
-- Design pixels to the stud
local PIXELS_PER_STUD = DESIGN.X / SIGN_SIZE.X
-- Signs drawn bigger than SIGN_SIZE, the same board scaled up whole, by their
-- marker's name (the user, 12-03: "for UpgradeTrain Panel make it bigger",
-- 1.5, then "even bigger", 2.2, then "go for 1.9"; "upgrade barracks should
-- be 1.5x bigger" -- both of its markers' signs)
local SIGN_SCALES = {
	UpgradeTrain = 1.9,
	UpgradeBarracks = 1.5,
}
-- Signs wider than SIGN_SIZE, as tall, by their marker's name: the header
-- and the button stretched across, the words their own size (the user,
-- 12-03, of the tesla tower's: "double the width of the panel")
local SIGN_WIDTHS = {
	UpgradeTeslaTower = 2,
}
--[=[
	One plane, as a building's own board is (the user, 11-29: "they should be
	one plane", the oil tank's board the reference; it was a wooden A-frame,
	11-16): a single board BOARD_THICKNESS deep, its lower edge on the floor,
	standing upright (LEAN). Its front is the board drawn edge to edge
	(upgradeBoardFace); its back the window's own wooden panel, on a GUI of
	its own (BACK_LIGHT) that grows with the board as the front does (the
	user, 11-16: "the back of the panel should be still wood").
]=]
-- Thin ("the wood panel is too thick": it was 0.2)
local BOARD_THICKNESS = 0.08
-- Only its thin edges show, front and back drawn over: the tank's own board's
-- colour (the user's models, 11-27), a plain one -- a material's texture is
-- laid in world studs and stays put as the sign grows round it
local BOARD_COLOR = Color3.fromRGB(64, 58, 81)
local BOARD_MATERIAL = Enum.Material.SmoothPlastic
-- The back's wood lit by the world more than the front's GUI is: it is the
-- sign's back, not something to read
local BACK_LIGHT, BACK_BRIGHTNESS = 0.5, 1.2
-- Its lower edge stands on the floor under its marker (the user, 11-16: "the
-- base of the panel is not on the floor"): the floor found straight down from
-- the marker (floorUnder), else the marker pad's own bottom -- the pads lie on
-- the floor. Raised by this much over it.
local LIFT = 0
-- How far it leans back from upright, about its lower edge: not at all --
-- vertical (the user, 11-29: "make the vertical, not oblique"; it leaned
-- 20 degrees, tilted up to the eye, from 11-16)
local LEAN = 0
--[=[
	Which way it faces, standing still (the user, 11-16: "static, not rotating
	towards the player"): the way its marker -- the old tycoon button's spot in
	workspace.Buttons -- is turned ("take in consideration the rotation of the
	tycoon button for the panel facing"). Its front is the marker's front
	(its pivot's LookVector), laid flat; turn the marker in Studio to turn the
	panel. A marker whose pivot looks straight up or down goes by its part's
	front instead.
]=]
-- Not drawn further off than this
local DRAW_DISTANCE = 120

--[=[
	While the money is there for it, a gold arrowhead hangs over the sign,
	pointing down at it and bobbing -- the tutorial's marker over a point of
	interest, bigger (the user, 11-23: "bring the arrow above a point of
	interest and use it for when i have enough money to buy an upgrade ... put
	it above the upgrade Panel, but make the arrow bigger"; the tutorial's is
	1.4 long, 1.8 across, 0.1 thin). Studs: how long, how wide and how thin
	(markerArrow), how far over the top of the sign its tip is, and how far
	and how often it bobs. Not while its details card is up, nor mid
	level-up, nor past DRAW_DISTANCE.
]=]
local MARKER_LENGTH, MARKER_WIDTH, MARKER_THICKNESS = 2.4, 3, 0.16
local MARKER_GAP = 0.8
local MARKER_BOB, MARKER_BOB_SPEED = 0.6, 1.2
-- Pressed from no further than any prompt is used
-- (PromptConfig.MaxDistance, PromptSetup.lookReach's range), from the character
local REACH = PromptConfig.MaxDistance
-- A second press this soon after one is the same click (a double click)
local PRESS_GAP = 0.35
--[=[
	On a touch screen (the user, 11-17: on a phone the panels were "not
	interactable", a tester "couldn't go further") a tap anywhere on a sign
	presses its button, as the button itself does: a finger let go within
	TAP_SLOP pixels of where it came down, inside TAP_TIME seconds. Only once
	it is let go, and nothing taken from the camera for it, so a drag that
	starts on a sign still turns the view. A tap that cannot press it says
	why rather than nothing: too far, or the sign seen from behind. The button
	itself takes a finger at no smaller than TOUCH_TARGET pixels across.
]=]
local TAP_SLOP, TAP_TIME = 10, 0.35
local TOUCH_TARGET = 48
-- How long the button is seen down for a tap on its sign, seconds
local TAP_PRESS_SHOW = 0.12

-- Coming into the world, and changing level: a small pop
local POP = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local POP_FROM = 0.9

--[=[
	Walked right up to -- NEAR studs from its foot, in front of it -- what
	buying gives rises out of its top on a card, over the character's head
	for a third-person camera to read, or fitted to the screen from the head:
	the same card a building's own board raises (upgradeDetailCard,
	ModelUpgradePanel; the user, 11-29: "if the character get really close to
	the upgradepanel like 5 studs, it should go the ui upwards ... pretty big
	so third person players can see it", then for these signs "use the same
	UpgradePanel Frame as you have done it for drills and hoses"). The
	nearest such sign only, let go NEAR_LEAVE further on.
]=]
local NEAR = 5
local NEAR_LEAVE = 1
-- How far along the aim's ray a panel is looked for at all; the reach above
-- is what decides
local RAY_LENGTH = 200
-- The floor under a marker is looked for this far down from just over the
-- pad; one not streamed in yet is looked for again every FLOOR_RETRY seconds
local FLOOR_DEPTH = 4
local FLOOR_RETRY = 1

-- ---------------------------------------------------------------------------- shared by every panel

local panels: { [any]: boolean } = {}
local bound = false
local inputGui: ScreenGui? = nil
local folder: Folder? = nil

-- What stands between the camera and a panel's button: anything solid
local occlusion = RaycastParams.new()
occlusion.FilterType = Enum.RaycastFilterType.Exclude
occlusion.RespectCanCollide = true

-- What a panel stands on: anything solid, but a character or the marker
local floorParams = RaycastParams.new()
floorParams.FilterType = Enum.RaycastFilterType.Exclude
floorParams.RespectCanCollide = true

--[=[
	The screen the proxies live on: the whole viewport, top bar and notches
	included, so a point WorldToViewportPoint gives is a point on it. Under
	every other screen, so a HUD button over a panel's is the HUD's.
]=]
local function screen(): ScreenGui
	if inputGui and inputGui.Parent then
		return inputGui
	end
	local gui = Instance.new("ScreenGui")
	gui.Name = "UpgradePanelInput"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.DisplayOrder = -10
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	inputGui = gui
	return gui
end

-- Where the panels stand: this client's own, out of every ray's way
local function world(): Folder
	if folder and folder.Parent then
		return folder
	end
	local f = Instance.new("Folder")
	f.Name = "UpgradePanels"
	f.Parent = workspace
	folder = f
	return f
end

local function rootPosition(): Vector3?
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root.Position else nil
end

-- The part a marker is measured by: its PrimaryPart, else its first part
local function markerPartOf(marker: Model): BasePart?
	return marker.PrimaryPart or marker:FindFirstChildWhichIsA("BasePart", true)
end

-- The yaw a panel over `marker` faces: the marker's front, laid flat
local function facingYaw(marker: Model): number
	local look = marker:GetPivot().LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-3 then
		local part = markerPartOf(marker)
		local partLook = if part then part.CFrame.LookVector else Vector3.zero
		flat = Vector3.new(partLook.X, 0, partLook.Z)
	end
	if flat.Magnitude < 1e-3 then
		flat = -Vector3.zAxis
	end
	-- (CFrame.Angles(0, yaw, 0) looks along (-sin yaw, 0, -cos yaw))
	return math.atan2(-flat.X, -flat.Z)
end

-- The middle of a marker part's top, whichever way it is turned
local function halfHeightOf(part: BasePart): number
	local cframe, size = part.CFrame, part.Size
	return (
		math.abs(cframe.RightVector.Y) * size.X
		+ math.abs(cframe.UpVector.Y) * size.Y
		+ math.abs(cframe.LookVector.Y) * size.Z
	) / 2
end

local function topOf(part: BasePart): Vector3
	return part.Position + Vector3.new(0, halfHeightOf(part), 0)
end

--[=[
	How far along a ray from `origin` (going `direction`, a unit vector) it
	goes into the box `cframe`/`size` -- 0 from inside it -- or nil if it
	misses it.
]=]
local function rayIntoBox(origin: Vector3, direction: Vector3, cframe: CFrame, size: Vector3): number?
	local from = cframe:PointToObjectSpace(origin)
	local along = cframe:VectorToObjectSpace(direction)
	local half = size / 2
	local enter, leave = -math.huge, math.huge
	for _, axis in { "X", "Y", "Z" } do
		local o, d, h = (from :: any)[axis], (along :: any)[axis], (half :: any)[axis]
		if math.abs(d) < 1e-9 then
			if math.abs(o) > h then
				return nil
			end
		else
			local t1, t2 = (-h - o) / d, (h - o) / d
			if t1 > t2 then
				t1, t2 = t2, t1
			end
			enter, leave = math.max(enter, t1), math.min(leave, t2)
			if enter > leave then
				return nil
			end
		end
	end
	if leave < 0 then
		return nil
	end
	return math.max(enter, 0)
end

--[=[
	The window's wooden panel, rim and all, filling `gui` whatever its shape:
	the whole of the board's back. Drawn at the canvas's own scale
	(CANVAS_SCALE), as the window's own panel on the front is.
]=]
local function rim(gui: Instance, name: string): ImageLabel
	local art = UiAssets.panel
	local image = Instance.new("ImageLabel")
	image.Name = name
	image.BackgroundTransparency = 1
	image.BorderSizePixel = 0
	image.Size = UDim2.fromScale(1, 1)
	image.Image = art.Id
	image.ScaleType = Enum.ScaleType.Slice
	image.SliceCenter = art.Slice
	image.SliceScale = art.SliceScale * CANVAS_SCALE
	image.Parent = gui
	return image
end

--[=[
	The height of the floor under a marker's pad: what a ray straight down from
	just over the pad lands on -- anything solid, but players and the marker
	itself. Nil while there is nothing there to land on: the
	floor not streamed in yet.
]=]
local function floorUnder(marker: Model, pad: BasePart): number?
	local exclude: { Instance } = { marker, world() }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(exclude, player.Character)
		end
	end
	floorParams.FilterDescendantsInstances = exclude
	local hit = workspace:Raycast(topOf(pad) + Vector3.new(0, 0.5, 0), Vector3.new(0, -FLOOR_DEPTH, 0), floorParams)
	return if hit then hit.Position.Y else nil
end

local function step(deltaTime: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local root = rootPosition()
	local character = LocalPlayer.Character
	occlusion.FilterDescendantsInstances = if character then { character } else {}

	-- Every proxy over its button where it shows
	for panel in panels do
		panel:_step(camera, root)
	end
	-- The one walked right up to (NEAR): the nearest sign within it, in front
	-- of it -- one already walked up to let go only NEAR_LEAVE further on
	local near, nearAt = nil, math.huge
	if root then
		for panel in panels do
			if panel._shown and panel._alive and panel._info then
				local away, inFront = panel:_footDistance(root)
				local limit = if panel._near then NEAR + NEAR_LEAVE else NEAR
				if inFront and away <= limit and away < nearAt then
					near, nearAt = panel, away
				end
			end
		end
	end
	-- (as it stands, held through a jump: the card over its head stays put)
	local standingY = upgradeDetailCard.standing(character, root)

	local now = os.clock()
	for panel in panels do
		-- Walked right up to: its details up on the card, out of its top
		local isNear = panel == near
		panel._near = isNear
		if isNear and root then
			panel._card:ShowAt(panel:_cardTop(), panel:_front(), root, standingY)
		else
			panel._card:Hide()
		end
		panel._card:Step(deltaTime)
		panel:_stepArrow(now, camera.CFrame.Position, root)
	end
end

local function track(panel, on: boolean)
	if on then
		panels[panel] = true
	else
		panels[panel] = nil
	end
	if on and not bound then
		bound = true
		-- Just after the camera has moved for the frame, so the proxies sit
		-- where the panels are drawn
		RunService:BindToRenderStep("UpgradePanels", Enum.RenderPriority.Camera.Value + 1, step)
	elseif not on and bound and next(panels) == nil then
		bound = false
		RunService:UnbindFromRenderStep("UpgradePanels")
	end
end

--[=[
	The panel a tap at `position` (an InputObject's) lands on: the nearest
	sign along the tap's ray, shown, with nothing solid between it and the
	camera -- something in front of it is what was tapped. Nil for none.
]=]
local function panelUnderTap(position: Vector3)
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	-- An InputObject's position leaves out the strip Roblox's bar takes
	-- across the top; the ray takes the viewport's
	local point = Vector2.new(position.X, position.Y) + GuiService:GetGuiInset()
	local ray = camera:ViewportPointToRay(point.X, point.Y)
	local best, bestAt = nil, math.huge
	for panel in panels do
		if panel._shown and panel._alive and panel._info and panel._part then
			local cframe, size = panel:_volume()
			local at = rayIntoBox(ray.Origin, ray.Direction, cframe, size)
			if at and at <= RAY_LENGTH and at < bestAt then
				best, bestAt = panel, at
			end
		end
	end
	if not best then
		return nil
	end
	local character = LocalPlayer.Character
	occlusion.FilterDescendantsInstances = if character then { character } else {}
	if bestAt > 0.5 and workspace:Raycast(ray.Origin, ray.Direction.Unit * (bestAt - 0.3), occlusion) then
		return nil
	end
	return best
end

-- Fingers down on the world rather than on a button, by where and when each
-- came down: let go as a tap on a sign, it is pressed (TAP_SLOP)
local taps = {}
UserInputService.InputBegan:Connect(function(input, processed)
	if input.UserInputType ~= Enum.UserInputType.Touch then
		return
	end
	-- (any that never came to an end -- the menu opened over them -- let go)
	local now = os.clock()
	for finger, tap in taps do
		if now - tap.at > 10 then
			taps[finger] = nil
		end
	end
	-- Not one on a button, nor on the thumbstick's ground: a quick nudge of
	-- the walk is no tap on whatever sign stands behind it
	taps[input] = if processed or isOnThumbstick(input.Position) then nil else { from = input.Position, at = now }
end)
UserInputService.InputEnded:Connect(function(input)
	local tap = taps[input]
	if not tap then
		return
	end
	taps[input] = nil
	if os.clock() - tap.at > TAP_TIME or (input.Position - tap.from).Magnitude > TAP_SLOP then
		return
	end
	local panel = panelUnderTap(input.Position)
	if panel then
		panel:_tapped()
	end
end)

-- ---------------------------------------------------------------------------- a panel

local UpgradePanel = {}
UpgradePanel.__index = UpgradePanel

-- Whether a tap at `position` (an InputObject's) lands on a sign, so presses
-- it: for whatever else hears the tap to leave it be (placementPreview)
function UpgradePanel.isTapOnSign(position: Vector3): boolean
	return panelUnderTap(position) ~= nil
end

function UpgradePanel.new(marker: Model, onPress: () -> ())
	local self = setmetatable({
		marker = marker,
		_onPress = onPress,
		-- The middle of its lower edge, before it leans, and which way it
		-- faces: both off its marker (_stand)
		_base = Vector3.zero,
		_yaw = 0,
		-- How tall its board is, in design pixels
		_height = DESIGN.Y,
		-- How wide, in design pixels
		_width = DESIGN.X * (SIGN_WIDTHS[marker.Name] or 1),
		-- Its design pixels to the stud: fewer on a sign drawn bigger
		_perStud = PIXELS_PER_STUD / (SIGN_SCALES[marker.Name] or 1),
		_info = nil,
		_price = nil,
		_affordable = false,
		_busy = false,
		_shown = true,
		-- Walked right up to (NEAR), its details up on the card (_card)
		_near = false,
		_pressedAt = 0,
		_alive = true,
	}, UpgradePanel)

	-- The sign: its one board. Not the marker's own name: anything looking a
	-- marker up by name keeps finding the marker.
	local sign = Instance.new("Model")
	sign.Name = marker.Name .. "Panel"
	self._sign = sign
	-- Seen, but in nobody's way: walked through, and no ray stops on it
	local function piece(name: string, color: Color3, material: Enum.Material): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = true
		p.Color = color
		p.Material = material
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = sign
		return p
	end
	-- One board: the panel drawn on its front, the wood on its back (the user,
	-- 11-29: "they should be one plane")
	local part = piece("Board", BOARD_COLOR, BOARD_MATERIAL)
	self._part = part

	local gui = Instance.new("SurfaceGui")
	gui.Name = "Panel"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(self._width, self._height) * CANVAS_SCALE
	-- Drawn as the HUD is, unlit, so it reads the same by night; hidden behind
	-- walls like the world it stands in (as the old signs were, 11-11)
	gui.LightInfluence = 0
	gui.Brightness = 1
	gui.AlwaysOnTop = false
	gui.MaxDistance = DRAW_DISTANCE
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = part
	UiPixelScale.watch(gui)
	self._gui = gui
	-- What is drawn on it (upgradeBoardFace.draw)
	self._face = { gui = gui, design = Vector2.new(self._width, self._height), scale = CANVAS_SCALE }

	-- Its back: wood, the front window's own wooden panel, drawn on the
	-- board's Back face so it grows with it (the user, 11-16: "the back of
	-- the panel should be still wood")
	local back = Instance.new("SurfaceGui")
	back.Name = "Back"
	back.Face = Enum.NormalId.Back
	back.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	back.CanvasSize = gui.CanvasSize
	back.LightInfluence = BACK_LIGHT
	back.Brightness = BACK_BRIGHTNESS
	back.AlwaysOnTop = false
	back.MaxDistance = DRAW_DISTANCE
	back.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	back.Parent = part
	rim(back, "Wood")
	self._backGui = back

	-- Moved with its marker: turned or shifted in Studio mid-test, the panel
	-- follows
	local markerPart = markerPartOf(marker)
	self._markerMoved = if markerPart
		then markerPart:GetPropertyChangedSignal("CFrame"):Connect(function()
			self:_restand()
		end)
		else nil

	-- The arrow over the sign while the money is there for it (_stepArrow)
	self._arrow = markerArrow.new(world(), MARKER_LENGTH, MARKER_WIDTH, MARKER_THICKNESS)
	-- What buying gives, up on a card while walked right up to (step)
	self._card = upgradeDetailCard.new(world())

	self:_stand()
	self:_place()
	sign.Parent = world()
	track(self, true)
	return self
end

-- ---------------------------------------------------------------------------- what it says

function UpgradePanel:SetInfo(info)
	if not self._alive then
		return
	end
	self._info = info
	self._card:SetInfo(info)
	self:_build()
	-- Popping in: arriving (the next defence, after an unlock), or on to
	-- the next level
	self:_pop()
end

function UpgradePanel:SetPrice(price: number?)
	if self._price == price then
		return
	end
	self._price = price
	self:_refresh()
end

function UpgradePanel:SetState(affordable: boolean, busy: boolean)
	if self._affordable == affordable and self._busy == busy then
		return
	end
	self._affordable = affordable
	self._busy = busy
	self:_refresh()
end

function UpgradePanel:SetShown(shown: boolean)
	if self._shown == shown or not self._alive then
		return
	end
	self._shown = shown
	self._gui.Enabled = shown
	-- The wooden sign with it: out of the world while put away
	self._sign.Parent = if shown then world() else nil
	if shown then
		self:_pop()
	else
		self:_hideProxy()
	end
end

-- Its button shown held down, or let back up: a press made somewhere else --
-- a tap on the sign (_tapped)
function UpgradePanel:SetHeld(held: boolean)
	if self._button and self._button.Parent then
		UiButton.setHeld(self._button, held)
	end
end

-- The way its front faces, flat
function UpgradePanel:_front(): Vector3
	return Vector3.new(-math.sin(self._yaw), 0, -math.cos(self._yaw))
end

-- The box the sign takes up right now: what a tap lands on (panelUnderTap)
function UpgradePanel:_volume(): (CFrame, Vector3)
	local h = self:_visibleHeight() / self._perStud
	local width = self._width / self._perStud
	-- Up to its top, from a little in front of its foot to a little behind
	-- its top edge
	local height = h * math.cos(LEAN)
	local front = BOARD_THICKNESS / 2 + 0.1
	local back = h * math.sin(LEAN) + front
	local flat = CFrame.new(self._base) * CFrame.Angles(0, self._yaw, 0)
	-- (local -Z is its front, +Z behind it)
	return flat * CFrame.new(0, height / 2, (back - front) / 2), Vector3.new(width, height, front + back)
end

-- The middle of the top of its front board as it stands now, at the board's
-- face: what its details card rises out of (step)
function UpgradePanel:_cardTop(): Vector3
	local tall = self:_visibleHeight() / self._perStud
	local back = tall * math.sin(LEAN) - BOARD_THICKNESS / 2
	return self._base + Vector3.new(0, tall * math.cos(LEAN), 0) - self:_front() * back
end

--[=[
	How far `point` is from its foot along the ground -- the board's width at
	its own size -- and whether it is in front of it, or about at it: what
	says it is walked right up to (NEAR).
]=]
function UpgradePanel:_footDistance(point: Vector3): (number, boolean)
	local front = self:_front()
	local right = Vector3.new(-front.Z, 0, front.X)
	local offset = point - self._base
	offset = Vector3.new(offset.X, 0, offset.Z)
	local half = self._width / self._perStud / 2
	local along = math.clamp(offset:Dot(right), -half, half)
	return (offset - right * along).Magnitude, offset:Dot(front) >= -0.5
end

-- How much of the board shows, in design pixels: all of it, opened or not --
-- nothing is folded away (what buying gives is on the card)
function UpgradePanel:_visibleHeight(): number
	return self._height
end

function UpgradePanel:Destroy()
	if not self._alive then
		return
	end
	self._alive = false
	track(self, false)
	if self._markerMoved then
		self._markerMoved:Disconnect()
	end
	self._arrow:destroy()
	self._card:Destroy()
	if self._proxy then
		self._proxy:Destroy()
		self._proxy = nil
	end
	self._sign:Destroy()
end

-- ---------------------------------------------------------------------------- drawing

function UpgradePanel:_build()
	local info = self._info
	-- A new board, a new proxy: the old one's presses drove the old button
	if self._proxy then
		self._proxy:Destroy()
		self._proxy = nil
	end
	self._board, self._button, self._buttonRect = nil, nil, nil
	local proxy = nil
	if info then
		proxy = Instance.new("TextButton")
		proxy.Name = self.marker.Name .. "Panel"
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
	self._proxy = proxy

	-- The board, drawn as a building's own is (upgradeBoardFace)
	local face = self._face
	upgradeBoardFace.draw(face, info, nil, proxy)
	local root = face.root
	if not root then
		return
	end
	-- On its foot: the level-up pop (_pop) grows it from there
	root.AnchorPoint = Vector2.new(0.5, 1)
	root.Position = UDim2.fromScale(0.5, 1)
	self._board = root
	self._button = face.button
	self._buttonRect = face.buttonRect
	self:_refresh()
end

-- The price and the button, as the money and the level-up stand
function UpgradePanel:_refresh()
	if self._info then
		upgradeBoardFace.refresh(self._face, self._price, self._affordable, self._busy, false)
	end
end

function UpgradePanel:_pop()
	local board = self._board
	if not board then
		return
	end
	local scale = board:FindFirstChildOfClass("UIScale")
	if not scale then
		scale = Instance.new("UIScale")
		scale.Parent = board
	end
	scale.Scale = POP_FROM
	TweenService:Create(scale, POP, { Scale = 1 }):Play()
end

-- ---------------------------------------------------------------------------- in the world

--[=[
	The sign where it stands: its board turned to `self._yaw`, up off the
	middle of its lower edge, on the floor, leaning back LEAN about that edge,
	and as tall as the board shows (_visibleHeight).
]=]
function UpgradePanel:_place()
	local shown = self:_visibleHeight()
	-- The canvas as tall as what shows: the window's rim round it, the layout
	-- inside standing on its foot (_build)
	local canvas = Vector2.new(self._width, shown) * CANVAS_SCALE
	if self._gui.CanvasSize ~= canvas then
		self._gui.CanvasSize = canvas
		self._backGui.CanvasSize = canvas
	end

	local boardW, boardH = self._width / self._perStud, shown / self._perStud
	local flat = CFrame.new(self._base) * CFrame.Angles(0, self._yaw, 0)
	-- Its lower edge, leaning back about it (local -Z is the front, +Z behind)
	local foot = flat * CFrame.Angles(LEAN, 0, 0)
	self._part.Size = Vector3.new(boardW, boardH, BOARD_THICKNESS)
	self._part.CFrame = foot * CFrame.new(0, boardH / 2, 0)
end

-- The middle of the top of its board as it stands now (_place)
function UpgradePanel:_apex(): Vector3
	local tall = self:_visibleHeight() / self._perStud
	local flat = CFrame.new(self._base) * CFrame.Angles(0, self._yaw, 0)
	return (flat * CFrame.new(0, tall * math.cos(LEAN), tall * math.sin(LEAN))).Position
end

--[=[
	The arrow over the sign (MARKER_LENGTH): there while the money is there for
	what it sells and it is not mid level-up, the sign out and not
	selected, and the player within DRAW_DISTANCE of it; bobbing over the
	top of its board, turned to `eye`. Every frame (step).
]=]
function UpgradePanel:_stepArrow(now: number, eye: Vector3, root: Vector3?)
	local wanted = self._alive
		and self._shown
		and self._info ~= nil
		and not self._info.robux
		and not self._info.locked
		and self._affordable
		and not self._busy
		and not self._card:IsShown()
		-- Not through the tutorial's steps (TutorialStep, TutorialService): its
		-- own arrow is the one to follow then, and over the fence's sign the two
		-- would hang one on the other
		and LocalPlayer:GetAttribute("TutorialStep") == nil
		and root ~= nil
		and (root - self._base).Magnitude <= DRAW_DISTANCE
	if not wanted then
		self._arrow:hide()
		return
	end
	local bob = MARKER_BOB * math.sin(now * MARKER_BOB_SPEED * math.pi * 2)
	local at = self:_apex() + Vector3.new(0, MARKER_GAP + MARKER_LENGTH / 2 + bob, 0)
	self._arrow:place(at, eye)
end

-- Where its marker says it stands, and which way it faces (facingYaw)
function UpgradePanel:_stand()
	local pad = markerPartOf(self.marker)
	if pad then
		-- On the floor under the pad, or on the pad's own bottom -- where the
		-- floor is -- until the floor has streamed in to be found
		local floor = floorUnder(self.marker, pad)
		self._floorFound = floor ~= nil
		local y = floor or (pad.Position.Y - halfHeightOf(pad))
		self._base = Vector3.new(pad.Position.X, y + LIFT, pad.Position.Z)
	else
		self._floorFound = true
		self._base = self.marker:GetPivot().Position + Vector3.new(0, LIFT, 0)
	end
	self._yaw = facingYaw(self.marker)
end

-- Its marker moved or turned: stood again where it says, and turned with it
-- (not _face: that is its board's face, upgradeBoardFace's)
function UpgradePanel:_restand()
	if not self._alive then
		return
	end
	local base, yaw = self._base, self._yaw
	self:_stand()
	if (self._base - base).Magnitude < 1e-3 and math.abs(self._yaw - yaw) < 1e-4 then
		return
	end
	self:_place()
end

-- A point of the window's layout, in its design pixels, out in the world. The
-- layout stands on the board's foot, however much of it shows, so it is
-- measured up from there.
function UpgradePanel:_worldPoint(x: number, y: number): Vector3
	local size = self._part.Size
	-- Seen from the front, the board's left is the part's +X (it faces -Z)
	local localX = size.X / 2 - x / self._width * size.X
	local localY = -size.Y / 2 + (self._height - y) / self:_visibleHeight() * size.Y
	return self._part.CFrame * Vector3.new(localX, localY, -size.Z / 2)
end

function UpgradePanel:_hideProxy()
	if self._proxy and self._proxy.Visible then
		self._proxy.Visible = false
	end
end

function UpgradePanel:_press()
	local now = os.clock()
	if now - self._pressedAt < PRESS_GAP then
		return
	end
	self._pressedAt = now
	task.spawn(self._onPress)
end

--[=[
	Tapped on its sign, on a touch screen (TAP_SLOP): pressed as its button is,
	the button seen going down with it -- from where the button could be
	pressed. Too far off, or seen from behind, it says so instead.
]=]
function UpgradePanel:_tapped()
	local camera = workspace.CurrentCamera
	local box = self._buttonRect
	if not (camera and box and self._part) then
		return
	end
	local middle = self:_worldPoint(box.x + box.w / 2, box.y + box.h / 2)
	if (camera.CFrame.Position - middle):Dot(self._part.CFrame.LookVector) <= 0 then
		notifyError("Go round to the front of the sign!")
		return
	end
	local root = rootPosition()
	if not root or (root - middle).Magnitude > REACH then
		notifyError("Too far away! Walk closer to the sign.")
		return
	end
	self:SetHeld(true)
	task.delay(TAP_PRESS_SHOW, function()
		self:SetHeld(false)
	end)
	self:_press()
end

--[=[
	A frame: the proxy laid over the button where it shows -- or put away.
]=]
function UpgradePanel:_step(camera: Camera, root: Vector3?)
	if not (self._shown and self._alive and self._info) then
		self:_hideProxy()
		return
	end
	local eye = camera.CFrame.Position
	if (eye - self._base).Magnitude > DRAW_DISTANCE then
		self:_hideProxy()
		return
	end

	-- Its floor not streamed in yet when it was stood up: looked for again now
	-- and then, while it is near enough to be drawn
	if not self._floorFound then
		local now = os.clock()
		if now >= (self._floorRetryAt or 0) then
			self._floorRetryAt = now + FLOOR_RETRY
			self:_restand()
		end
	end

	self:_placeProxy(camera, root)
end

-- The proxy over the button where it shows on the screen, while it can be
-- pressed: in reach, seen from the front, in front of the camera, with
-- nothing solid in the way
function UpgradePanel:_placeProxy(camera: Camera, root: Vector3?)
	local proxy = self._proxy
	local box = self._buttonRect
	if not (proxy and box) then
		return
	end

	local middle = self:_worldPoint(box.x + box.w / 2, box.y + box.h / 2)
	if not root or (root - middle).Magnitude > REACH then
		self:_hideProxy()
		return
	end
	-- From behind there is no board to press: it is drawn on its front only
	local eye = camera.CFrame.Position
	if (eye - middle):Dot(self._part.CFrame.LookVector) <= 0 then
		self:_hideProxy()
		return
	end

	local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
	for _, corner in
		{ { box.x, box.y }, { box.x + box.w, box.y }, { box.x, box.y + box.h }, { box.x + box.w, box.y + box.h } }
	do
		-- (Its own "on screen" flag is false for a corner just off the edge,
		-- with the rest of the button still there to press: only behind the
		-- camera counts)
		local point = camera:WorldToViewportPoint(self:_worldPoint(corner[1], corner[2]))
		if point.Z <= 0 then
			self:_hideProxy()
			return
		end
		minX, minY = math.min(minX, point.X), math.min(minY, point.Y)
		maxX, maxY = math.max(maxX, point.X), math.max(maxY, point.Y)
	end
	local viewport = camera.ViewportSize
	if maxX < 0 or maxY < 0 or minX > viewport.X or minY > viewport.Y or maxX - minX < 2 or maxY - minY < 2 then
		self:_hideProxy()
		return
	end

	-- Behind a wall, it is not there to press, as it is not there to see
	local toButton = middle - eye
	if toButton.Magnitude > 0.5 then
		local blocked = workspace:Raycast(eye, toButton.Unit * (toButton.Magnitude - 0.3), occlusion)
		if blocked then
			self:_hideProxy()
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

	proxy.Position = UDim2.fromOffset(minX, minY)
	proxy.Size = UDim2.fromOffset(maxX - minX, maxY - minY)
	-- The nearest panel's on top where two overlap
	proxy.ZIndex = math.clamp(1000 - math.floor(toButton.Magnitude * 4), 1, 1000)
	if not proxy.Visible then
		proxy.Visible = true
	end
end

return UpgradePanel
