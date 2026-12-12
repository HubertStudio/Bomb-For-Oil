--!nonstrict

--[=[
	A tycoon upgrade's details -- its name, the level it goes to, and a row a
	stat, now › after -- on a card that rises out of a building's own board
	(ModelUpgradePanel) and grows big while the character stands right at it
	(the user, 11-29: "if the character get really close to the upgradepanel
	like 5 studs, it should go the ui upwards, showing something like this,
	but pretty big so third person players can see it" -- "this" the signs'
	open look, UpgradePanel). The board on the building shows only the name
	and the price button; the card shows what the price buys, drawn the way
	the signs draw it. Out of a sign's folded price strip the same (the user:
	"use the same UpgradePanel Frame as you have done it for drills and
	hoses").

	It stands over the board's top, turned the way the board's face is and
	leaning back as the signs do, and goes up out of it -- over the
	character's head too (RISE_OVER_ROOT), which the third-person camera,
	looking at the character, would otherwise put in front of it -- drawn over
	anything in the way, the building round its board included.

	From the head (first person) it stands just over the board's top
	instead, turned to the eye, and as big as fits the screen from there
	(FIRST_PERSON_WIDTH) -- eased from one to the other as the view changes.

	Given a video (info.video: the tesla tower's sign's, TeslaTowerVideo; the
	user, 12-03: "on that info sign i should have the video on the left side
	of that panel"), it shows it on its left, in a well beside the rows: a
	function handed the box to fill, returning what stops it (Destroy) or
	nil. Started as the card comes up, from the top, and stopped once it is
	all the way away, so it costs nothing while nobody stands there.

	  local card = upgradeDetailCard.new(folder)
	  card:SetInfo(info)              upgradeBenefits.describe's; nil, or none
	                                  of rows, and it shows nothing
	  card:Show(part, normal, root, standingY)
	                                  wanted over `part`, facing `normal`;
	                                  `root` the character's middle, standing
	                                  at `standingY` (held through a jump)
	  card:ShowAt(top, normal, root, standingY)
	                                  wanted over `top`, the top of a face
	                                  turned `normal` (a sign's)
	  card:Hide()                     wanted gone
	  upgradeDetailCard.standing(character, root)
	                                  every frame: the height `root` stands
	                                  at, held while off the ground
	  card:Step(deltaTime)            every frame: eased up and out, or away
	  card:IsShown()
	  card:Destroy()
]=]

local Players = game:GetService("Players")

local isThirdPerson = shared("isThirdPerson")
local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local UiPixelScale = shared("UiPixelScale")
local totemBoost = shared("totemBoost")
local barracksBoost = shared("barracksBoost")

local C = UiDraw.Colors

-- ---------------------------------------------------------------------------- layout, in design pixels (the signs')

local W = 560
local HEADER, TITLE_SIZE = 58, 30
local PAD = 22
local CHIP_W, CHIP_H, CHIP_SIZE, CHIP_ARROW = 140, 32, 18, 14
local ROWS_TOP, ROW_H, ROW_GAP = HEADER + 10, 36, 4
local NAME_SIZE = 19
-- A defence's DAMAGE row: the placed totems' boost after its name, from here
-- (totemBoost.badge), as the signs had it on theirs
local TOTEM_BADGE_X = PAD + 96
local WELL_W, WELL_H, WELL_ARROW_GAP, WELL_ARROW = 112, 30, 28, 14
local BEFORE_SIZE, AFTER_SIZE = 20, 22
-- Under the last row, to the card's foot
local BOTTOM = 14
-- A defence's barracks boost in this round (info.boost): its strip under the
-- rows -- the booster's headshot and what it gives (barracksBoost.strip) --
-- this far below the last row
local BOOST_GAP = 8
-- A video (info.video): a well this big (16:9) on the card's left, from the
-- rows' top, the rows moved over to its right; its picture inset this far
-- inside the well's edge
local VIDEO_W, VIDEO_H, VIDEO_INSET = 288, 162, 4
-- Beside a video, rows of one value each (an unlock's) only as wide as
-- they need (the user, 12-03: "there is a lot of free space here, you can
-- compact the frame"): the name, room after it for the totems' badge (at
-- TOTEM_BADGE_X, about 73 wide at "+20%"), then the one well from here
local COMPACT_VALUE_X = TOTEM_BADGE_X + 82

-- Design pixels to a stud at its own size, and how much finer its canvas is
-- drawn than the design (the signs')
local PIXELS_PER_STUD = 112
local CANVAS_SCALE = 1.5

-- ---------------------------------------------------------------------------- where it stands

-- How big it is drawn up -- 2.2 times the signs' own size, 11 studs across
-- -- and how small it starts, coming up out of the board
local SCALE, FROM_SCALE = 2.2, 0.3
-- Studs over the board's top its foot stands, and at the least over the
-- character's middle (HumanoidRootPart): from 12.5 studs behind and 15
-- degrees down (the third-person camera), anything nearer the ground than
-- about the head was behind the character. The middle as it stands, not as
-- it jumps: held at its height on the ground while off it, eased to a new
-- one (EASE) -- a step up, a landing lower down.
local GAP, RISE_OVER_ROOT = 0.6, 1.5
-- Out in front of the board's face, so it is not drawn through it
local FORWARD = 0.4
-- Leaning back from upright, as the signs do
local LEAN = math.rad(20)
-- How fast it comes up and goes away: at 10 most of the way in a fifth of a
-- second
local EASE = 10
--[=[
	From the head (first person; the user, 11-29: "consider also for first
	person") nothing stands in front of it, and 12 studs across, five studs
	off, it was wider than the screen and up out of the view (60 degrees of
	field of view up there, CameraFovController). There its foot stays GAP
	over the board's top, it turns to the eye, and it is as big as takes
	FIRST_PERSON_WIDTH of the screen's width -- FIRST_PERSON_HEIGHT of its
	height at the most -- from where the eye is, however near the board the
	character stands: about the share an aim-opened sign takes from five
	studs (UpgradePanel SELECT_SCALE). Never bigger than from behind (SCALE).
]=]
local FIRST_PERSON_WIDTH, FIRST_PERSON_HEIGHT = 0.6, 0.45
--[=[
	From the head it stands no nearer the eye than this, along the way the
	board faces: FORWARD out from the face put it behind the eye once the
	eye was nearer the face than that, or a step inside the building past
	it (the user, 11-29: "if i enter the model a bit, so like being behind
	the upgradepanel, the info panel is like behind me" -- "the problem was
	only on first person"). Then it goes back into the building instead,
	drawn over it (AlwaysOnTop), as big on the screen as ever.
]=]
local FIRST_PERSON_NEAREST = 2.5

local THICKNESS = 0.05

local function rect(x: number, y: number, w: number, h: number, ax: number?, ay: number?)
	return { x = x, y = y, w = w, h = h, ax = ax, ay = ay }
end

-- Whether `info` (upgradeBenefits') has a DAMAGE row: a defence's, whose
-- damage the placed totems boost
local function hasDamageRow(info): boolean
	for _, row in (info and info.rows) or {} do
		if row.name == "DAMAGE" then
			return true
		end
	end
	return false
end

local function heightFor(rows: number): number
	return ROWS_TOP + rows * ROW_H + math.max(0, rows - 1) * ROW_GAP + BOTTOM
end

-- Whether every row of `info` has one value, an unlock's, and no before
local function allOneValue(info): boolean
	for _, row in info.rows do
		if row.before ~= nil then
			return false
		end
	end
	return true
end

-- How much taller its boost's strip makes it (info.boost), if it has one
local function boostHeight(info): number
	return if info.boost then BOOST_GAP + barracksBoost.STRIP_H else 0
end

-- For `info`: how wide the card is, where across its rows start, how tall
-- it is (its boost's strip too), and how wide its rows are -- wider by its
-- video and the pad before it, if it has one, its rows then compacted if
-- each has one value
local function layoutFor(info): (number, number, number, number)
	local rows = #info.rows
	local tall = heightFor(rows) + boostHeight(info)
	if not info.video then
		return W, 0, tall, W
	end
	local rowsW = if allOneValue(info) then COMPACT_VALUE_X + WELL_W + PAD else W
	return PAD + VIDEO_W + rowsW,
		PAD + VIDEO_W,
		math.max(tall, ROWS_TOP + VIDEO_H + BOTTOM),
		rowsW
end

local function halfHeightOf(part: BasePart): number
	local cframe, size = part.CFrame, part.Size
	return (
		math.abs(cframe.RightVector.Y) * size.X
		+ math.abs(cframe.UpVector.Y) * size.Y
		+ math.abs(cframe.LookVector.Y) * size.Z
	) / 2
end

-- How far the board's middle is from its face along `normal`: half its depth
-- that way
local function halfDepthAlong(part: BasePart, normal: Vector3): number
	local cframe, size = part.CFrame, part.Size
	return (
		math.abs(cframe.RightVector:Dot(normal)) * size.X
		+ math.abs(cframe.UpVector:Dot(normal)) * size.Y
		+ math.abs(cframe.LookVector:Dot(normal)) * size.Z
	) / 2
end

-- How big a card `width` by `height` studs at its own size is drawn to take
-- FIRST_PERSON_WIDTH of the screen across (FIRST_PERSON_HEIGHT up, at the
-- most) `distance` studs from the eye
local function fittedScale(camera: Camera, distance: number, width: number, height: number): number
	local viewport = camera.ViewportSize
	local tall = math.tan(math.rad(camera.FieldOfView) / 2)
	local wide = tall * viewport.X / math.max(viewport.Y, 1)
	local across = 2 * distance * wide * FIRST_PERSON_WIDTH / width
	local up = 2 * distance * tall * FIRST_PERSON_HEIGHT / height
	return math.min(across, up, SCALE)
end

local upgradeDetailCard = {}
upgradeDetailCard.__index = upgradeDetailCard

-- ---------------------------------------------------------------------------- where the character stands

-- The height the character's middle stands at, and whose: held while it is
-- off the ground, so a card over its head stays where it is through a jump
-- or a fall (the user, 11-29: "if i am in third person and i jump ... the
-- info frame jumped with me")
local heldY: number? = nil
local heldOf: Model? = nil

-- `root`, the character's middle, as it stands: its height on the ground,
-- kept while off it. Every frame, by whatever shows a card (Show's
-- standingY).
function upgradeDetailCard.standing(character: Model?, root: Vector3?): number?
	if not (character and root) then
		heldY, heldOf = nil, nil
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local grounded = not humanoid or humanoid.FloorMaterial ~= Enum.Material.Air
	if heldOf ~= character or heldY == nil or grounded then
		heldY, heldOf = root.Y, character
	end
	return heldY
end

-- ---------------------------------------------------------------------------- the card

function upgradeDetailCard.new(folder: Instance)
	local part = Instance.new("Part")
	part.Name = "UpgradeDetailCard"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(1, 1, THICKNESS)

	local gui = Instance.new("SurfaceGui")
	gui.Name = "Details"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.LightInfluence = 0
	gui.Brightness = 1
	-- Over everything in the way: the building round its board, the
	-- character standing at it
	gui.AlwaysOnTop = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Active = false
	-- Kept in the player's PlayerGui and drawn on the part (Adornee) rather
	-- than under it in the world: a SurfaceGui in the workspace draws no
	-- ViewportFrame -- a Roblox limit -- and the tesla tower's video is one
	-- (the user, 12-03: "i have a black screen"). Kept through respawns;
	-- shown only while the part is out in the world.
	gui.Adornee = part
	gui.ResetOnSpawn = false
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	UiPixelScale.watch(gui)

	local card = setmetatable({
		folder = folder,
		part = part,
		gui = gui,
		info = nil,
		width = W,
		height = heightFor(1),
		-- Its video (info.video): the box it plays in, what stops it while it
		-- plays, and whether it was started since the card last came up
		videoBox = nil,
		video = nil,
		videoStarted = false,
		-- Whether it is wanted up, over which part or the top of which face
		-- (kept to go away from), facing which way, and from the character's
		-- middle -- how high it is, how high it stands, and that eased
		-- (rootY); and how far it is up (0 away, 1 all the way)
		wanted = false,
		over = nil,
		top = nil,
		normal = Vector3.zAxis,
		liveY = 0,
		standY = 0,
		rootY = 0,
		open = 0,
		-- How far it stands as it does from the head (first person): 0 from
		-- behind, 1 from the head, eased between as the view changes
		firstPerson = 0,
		alive = true,
	}, upgradeDetailCard)
	-- A totem put down or picked up: a defence's DAMAGE row drawn again with
	-- the boost (totemBoost)
	card.totemWatch = totemBoost.watch(function()
		if card.alive and hasDamageRow(card.info) then
			card:_draw()
		end
	end)
	return card
end

function upgradeDetailCard:SetInfo(info)
	if not self.alive then
		return
	end
	self.info = info
	self:_draw()
end

function upgradeDetailCard:Show(part: BasePart, normal: Vector3, root: Vector3, standingY: number?)
	self.over = part
	self.top = nil
	self:_want(normal, root, standingY)
end

function upgradeDetailCard:ShowAt(top: Vector3, normal: Vector3, root: Vector3, standingY: number?)
	self.over = nil
	self.top = top
	self:_want(normal, root, standingY)
end

function upgradeDetailCard:_want(normal: Vector3, root: Vector3, standingY: number?)
	self.wanted = true
	self.normal = Vector3.new(normal.X, 0, normal.Z).Unit
	self.liveY = root.Y
	self.standY = standingY or root.Y
end

function upgradeDetailCard:Hide()
	self.wanted = false
end

-- Its video stopped, if it is playing; started again the next time the
-- card comes up
function upgradeDetailCard:_stopVideo()
	local video = self.video
	self.video = nil
	self.videoStarted = false
	if video then
		video:Destroy()
	end
end

-- Whether any of it is up
function upgradeDetailCard:IsShown(): boolean
	return self.open > 0
end

-- Whether there is anything to show: the details of a level still to buy
function upgradeDetailCard:_hasRows(): boolean
	local info = self.info
	return info ~= nil and info.rows ~= nil and #info.rows > 0
end

-- What it rises out of: the middle of the top of the face it stands over, a
-- board's (the part's, as it is now) or a sign's -- nil once that board is
-- gone
function upgradeDetailCard:_faceTop(): Vector3?
	local over = self.over
	if not over then
		return self.top
	end
	if not over:IsDescendantOf(workspace) then
		return nil
	end
	local normal = self.normal
	return over.Position + Vector3.new(0, halfHeightOf(over), 0) + normal * halfDepthAlong(over, normal)
end

function upgradeDetailCard:Step(deltaTime: number)
	if not self.alive then
		return
	end
	local camera = workspace.CurrentCamera
	local fromHead = if camera and not isThirdPerson() then 1 else 0
	local top = self:_faceTop()
	if not top then
		self.open = 0
		self.firstPerson = fromHead
		self.part.Parent = nil
		self:_stopVideo()
		return
	end
	local wanted = if self.wanted and self:_hasRows() then 1 else 0
	if self.open == wanted and wanted == 0 then
		self.firstPerson = fromHead
		return
	end
	local ease = 1 - math.exp(-EASE * deltaTime)
	-- Where the character stands, eased to a new height -- at once coming up
	self.rootY = if self.open == 0 then self.standY else self.rootY + (self.standY - self.rootY) * ease
	self.open += (wanted - self.open) * ease
	self.firstPerson += (fromHead - self.firstPerson) * ease
	if math.abs(fromHead - self.firstPerson) < 1e-3 then
		self.firstPerson = fromHead
	end
	if wanted == 0 and self.open < 0.01 then
		self.open = 0
		self.part.Parent = nil
		self:_stopVideo()
		return
	end
	if wanted == 1 and self.open > 0.999 then
		self.open = 1
	end

	local normal = self.normal
	local out = normal * FORWARD
	local ownWidth, ownHeight = self.width / PIXELS_PER_STUD, self.height / PIXELS_PER_STUD

	-- From behind: up out of the face's top as it grows, to over the
	-- character's head, facing `normal` (its front, -Z), the top leaning
	-- away from it
	local scale = FROM_SCALE + (SCALE - FROM_SCALE) * self.open
	local footY = math.max(top.Y + GAP, self.rootY + RISE_OVER_ROOT)
	local foot = top:Lerp(Vector3.new(top.X, footY, top.Z), self.open) + out
	local frame = CFrame.lookAt(foot, foot + normal) * CFrame.Angles(LEAN, 0, 0)

	-- From the head: just over the face's top, turned to the eye, as big
	-- as fits the screen from there (FIRST_PERSON_WIDTH)
	if camera and self.firstPerson > 0 then
		-- (the eye as it stands, too: not tilted and grown through a jump)
		local eye = camera.CFrame.Position - Vector3.new(0, self.liveY - self.rootY, 0)
		-- Out from the face, but never nearer the eye than FIRST_PERSON_NEAREST
		local ahead = normal:Dot(eye - top)
		local headOut = normal * math.min(FORWARD, ahead - FIRST_PERSON_NEAREST)
		local headFoot = top + Vector3.new(0, GAP * self.open, 0) + headOut
		local fitted = fittedScale(camera, (headFoot - eye).Magnitude, ownWidth, ownHeight)
		local from = math.min(FROM_SCALE, fitted)
		local headScale = from + (fitted - from) * self.open
		frame = frame:Lerp(CFrame.lookAt(headFoot, eye), self.firstPerson)
		scale += (headScale - scale) * self.firstPerson
	end

	local width, height = ownWidth * scale, ownHeight * scale
	self.part.Size = Vector3.new(width, height, THICKNESS)
	self.part.CFrame = frame * CFrame.new(0, height / 2, 0)
	if self.part.Parent ~= self.folder then
		self.part.Parent = self.folder
	end

	-- Coming up: its video started, from the top -- once, even if there was
	-- nothing to show it with
	if wanted == 1 and self.videoBox and not self.videoStarted then
		self.videoStarted = true
		self.video = self.info.video(self.videoBox)
	end
end

function upgradeDetailCard:Destroy()
	self.alive = false
	self:_stopVideo()
	self.totemWatch:Disconnect()
	self.part:Destroy()
	self.gui:Destroy()
end

-- ---------------------------------------------------------------------------- drawing

function upgradeDetailCard:_draw()
	local gui = self.gui
	-- Its video goes with the box it plays in; it starts again in the new one
	self:_stopVideo()
	self.videoBox = nil
	if self.root then
		self.root:Destroy()
		self.root = nil
	end
	if not self:_hasRows() then
		return
	end
	local info = self.info
	local rows = info.rows
	local cardW, rowsX, h, rowsW = layoutFor(info)
	self.width, self.height = cardW, h
	gui.CanvasSize = Vector2.new(cardW, h) * CANVAS_SCALE

	local root = Instance.new("Frame")
	root.Name = "Root"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = gui
	self.root = root

	local board = UiBuild.board(root, "Board", Vector2.new(cardW, h))

	-- The window: the lobby's panel, its header with the name, a lock on an
	-- unlock and an arrow up on an upgrade (as the signs have it)
	local glyph = if info.unlock then "g_lock" else "g_chevron"
	local window = UiBuild.window(board, rect(0, 0, cardW, h), {
		title = info.title,
		glyph = glyph,
		headerH = HEADER,
		titleSize = TITLE_SIZE,
		name = "Window",
	})
	local shadow = window:FindFirstChild("Shadow")
	if shadow then
		shadow.Visible = false
	end
	local header = window:FindFirstChild("Header")
	local icon = header and header:FindFirstChild(glyph)
	if icon and not info.unlock then
		-- The chevron's art points down
		icon.Rotation = 180
	end

	-- How far it goes, at the header's right end: NEW for an unlock, LV 2 › LV 3
	if header then
		local headerW = UiBuild.designOf(header).X
		local title = header:FindFirstChild("Title")
		if title and title:IsA("GuiObject") then
			local titleX = HEADER * 1.05
			title.Size = UDim2.fromScale((headerW - titleX - CHIP_W - 24) / headerW, title.Size.Y.Scale)
		end
		local chip = UiBuild.slice(header, rect(headerW - 12, HEADER * 0.48, CHIP_W, CHIP_H, 1, 0.5), "chip")
		chip.Name = "Level"
		chip.ZIndex = 6
		if info.unlock then
			UiBuild.text(chip, rect(0, 0, CHIP_W, CHIP_H), {
				text = "NEW",
				size = CHIP_SIZE,
				color = C.Gold,
				outline = 1.5,
				name = "New",
				z = 7,
			})
		else
			local half = CHIP_W / 2
			UiBuild.text(chip, rect(6, 0, half - 14, CHIP_H), {
				text = ("LV %d"):format(info.from),
				size = CHIP_SIZE,
				color = C.Muted,
				align = "right",
				outline = 1.5,
				name = "From",
				z = 7,
			})
			local arrow =
				UiBuild.glyph(chip, rect(half, CHIP_H / 2, CHIP_ARROW, CHIP_ARROW, 0.5, 0.5), "g_chevron", C.Gold)
			arrow.Rotation = -90
			arrow.ZIndex = 7
			UiBuild.text(chip, rect(half + 8, 0, half - 14, CHIP_H), {
				text = ("LV %d"):format(info.to),
				size = CHIP_SIZE,
				color = C.Title,
				align = "left",
				outline = 1.5,
				name = "To",
				z = 7,
			})
		end
	end

	-- Its video, on the left in a well of its own, filling it (started as the
	-- card comes up, Step)
	if info.video then
		local well = UiBuild.slice(board, rect(PAD, ROWS_TOP, VIDEO_W, VIDEO_H), "well")
		well.Name = "VideoWell"
		well.ZIndex = 7
		local box = UiBuild.box(
			board,
			rect(PAD + VIDEO_INSET, ROWS_TOP + VIDEO_INSET, VIDEO_W - VIDEO_INSET * 2, VIDEO_H - VIDEO_INSET * 2),
			"Video"
		)
		box.ClipsDescendants = true
		box.ZIndex = 8
		self.videoBox = box
	end

	-- A row a stat: its name, now in a well, an arrow, and after in a well --
	-- an unlock's, what it comes with, in one long well
	local afterX = rowsW - PAD - WELL_W
	-- (compacted: no before, and the one well just the size of an after)
	local beforeX = if rowsW < W then afterX else afterX - WELL_ARROW_GAP - WELL_W
	local y = ROWS_TOP
	local boost = totemBoost.defences()
	for index, row in rows do
		local holder = UiBuild.box(board, rect(rowsX, y, rowsW, ROW_H), "Row")
		holder.LayoutOrder = index
		holder.ZIndex = 6
		UiBuild.text(holder, rect(PAD, 0, beforeX - PAD - 8, ROW_H), {
			text = row.name,
			size = NAME_SIZE,
			color = C.Body,
			align = "left",
			outline = 1.5,
			truncate = true,
			name = "Name",
			z = 7,
		})
		-- Every defence's damage gets the placed totems' percent on top
		if row.name == "DAMAGE" and boost > 0 then
			totemBoost.badge(holder, TOTEM_BADGE_X, ROW_H / 2, boost, 7)
		end
		local wellY = (ROW_H - WELL_H) / 2
		if row.before == nil then
			local wide = afterX + WELL_W - beforeX
			UiBuild.slice(holder, rect(beforeX, wellY, wide, WELL_H), "well").ZIndex = 7
			UiBuild.text(holder, rect(beforeX, wellY, wide, WELL_H), {
				text = row.after,
				size = AFTER_SIZE,
				color = C.Title,
				outline = 1.5,
				name = "Value",
				z = 8,
			})
		else
			UiBuild.slice(holder, rect(beforeX, wellY, WELL_W, WELL_H), "well").ZIndex = 7
			UiBuild.text(holder, rect(beforeX, wellY, WELL_W, WELL_H), {
				text = row.before,
				size = BEFORE_SIZE,
				color = C.Muted,
				outline = 1.5,
				name = "Before",
				z = 8,
			})
			local arrow = UiBuild.glyph(
				holder,
				rect(beforeX + WELL_W + WELL_ARROW_GAP / 2, ROW_H / 2, WELL_ARROW, WELL_ARROW, 0.5, 0.5),
				"g_chevron",
				C.Gold
			)
			arrow.Rotation = -90
			arrow.ZIndex = 8
			UiBuild.slice(holder, rect(afterX, wellY, WELL_W, WELL_H), "well").ZIndex = 7
			-- A gain in green; a price going up as it is
			UiBuild.text(holder, rect(afterX, wellY, WELL_W, WELL_H), {
				text = row.after,
				size = AFTER_SIZE,
				color = if row.kind == "better" then C.Green else C.Title,
				outline = 1.5,
				name = "After",
				z = 8,
			})
		end
		y += ROW_H + ROW_GAP
	end

	-- Whose barracks boost the defence gets in this round, under the rows:
	-- their headshot, and what it gives (barracksBoost)
	if info.boost then
		local stripY = y - ROW_GAP + BOOST_GAP
		barracksBoost.strip(board, rect(rowsX + PAD, stripY, rowsW - PAD * 2, barracksBoost.STRIP_H), info.boost, 6)
	end
end

return upgradeDetailCard
