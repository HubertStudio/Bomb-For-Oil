--!nonstrict

--[=[
	The name over a defence's stand (the user, 12-03: "on each defence on the
	stand put a billboard gui above telling its name"): a plain BillboardGui,
	built as the user's own map labels are ("Stack Barrels", "DEFENCES", "OIL
	MINE") -- sized in studs, so it keeps its size beside the stand however
	near or far the camera is; white Merriweather Bold, TextScaled, unlit
	(LightInfluence 0, Brightness 5), with their black outline (UIStroke),
	nothing behind the words. Set up once,
	nothing run after (the user, 12-03: "dont change the size each frame").

	Where it is found in the Explorer while playing: the point it hangs from
	in the stand, <stand>.<its main part>.DefenceNameAttachment, and the
	billboard itself out of the stand, in workspace.DefenceNameLabels, drawn
	at that point (Adornee). Out of the stand because a model's ScaleTo scales
	a BillboardGui inside it -- its studs size and offset -- and an upgrade
	grows its new stand in from 1% (playUpgradeSwap): put up while the stand
	was still 1% big (a tag's signal comes a moment after the stand is put
	in), the words were grown a hundredfold with it, huge and far off over the
	map (the user, 12-04 playtest: "the billboard was lost through the map,
	also with huge text"). The attachment is level with the stand's pivot,
	which the stand is scaled about, so it is at the same height whatever
	size the stand is. It is not Archivable, so the copy a pickup carries
	(DefenceController:CarryModel clones the stand) has none.

	Every name in one row at one height in the world, set by the tesla
	tower's (the user, 12-04: "put them all the same level"; ROW_HEIGHT); a
	stand taller than that has its name just over its own top instead. The
	attachment is under the middle of what of the stand is seen, measured
	when it is put up, in the stand's own upright frame, so a stand caught
	mid-spin measures as it stands; the billboard is lifted from it straight
	up. Only stands in the workspace get one: the templates in
	ReplicatedStorage are tagged too.

	Added with each stand (pickupStands.add) -- the barracks' and the
	tycoon's, and the tesla tower's -- and with each locked defence's ghost
	(UnlockGhostController; the user, 12-03: "locked defences should also have
	this billboard").

	Under a bought defence's name, smaller, its level (LEVELS; the user,
	12-07: "right under the name of the defense, write smaller the level of
	the unlocked defense (only for unlocked defenses)"): only on a stand put
	up with it (pickupStands.add), never on a locked one's ghost.
]=]

local standLabel = {}

-- What each stand is called, by its model's name: the names the barracks map
-- and the upgrade panels give them (placedUpgrade, upgradeBenefits)
local TITLES = {
	FenceModel = "FENCE",
	TrapModel = "TRAP",
	ArcherModel = "ARCHER TOWER",
	CanonModel = "CANNON",
	MortarModel = "MORTAR",
	MachineGunModel = "MACHINE GUN",
	TeslaTowerModel = "TESLA TOWER",
}

-- The same, by the upgrade that unlocks the stand: for a locked one's ghost,
-- which has no name of its own. Defences only -- not the grinder
local BUTTON_TITLES = {
	UpgradeFence = "FENCE",
	UpgradeTrap = "TRAP",
	UpgradeArcherTower = "ARCHER TOWER",
	UpgradeCanon = "CANNON",
	UpgradeMortar = "MORTAR",
	UpgradeMachineGun = "MACHINE GUN",
}

local ATTACHMENT_NAME = "DefenceNameAttachment"
local BILLBOARD_NAME = "DefenceNameBillboard"
-- The workspace folder the billboards are kept in, on this client
local FOLDER_NAME = "DefenceNameLabels"

--[=[
	How big the words are: a line LINE studs tall, half as big again as the
	1.12 approved on 12-03 (the user, 12-04: "make the defences billboard gui
	bigger"; asked how, they chose "much bigger, long names on 2 lines").

	A name of two words is on two lines, one word over the other -- ARCHER
	TOWER, MACHINE GUN, TESLA TOWER -- each line as big as a one-word name's,
	the lower line level with the one-word names (the name's foot is on the
	row, and it grows up). One line, they ran into each other: the stands are
	10 studs apart, and ARCHER TOWER and MACHINE GUN, side by side, had 1.7
	studs between them at the old size (12-04 screenshot).

	TEXT_WIDTH is what does it: wide enough for the widest word at LINE
	(MACHINE, 5.02 em of Merriweather; a one-word name's longest, MORTAR,
	4.50), not for the shortest two-word name (TESLA TOWER, 7.27 em), so
	TextScaled can only fit those as two lines at LINE. Taken as 6.2 em
	(Merriweather's line is 1.257 em), in the middle, the em widths being
	Regular's (Studio's font file) and Bold's not known: up to 12% wider
	still fits. Then the widest line, MACHINE, is about 7 studs, and next to
	ARCHER's 5.7 leaves about 3.5 between them.

	PAD is the room round the words inside the billboard, every side.
]=]
local LINE = 1.68
local TEXT_WIDTH = 6.2 * LINE / 1.257
local PAD = 0.21
-- Studs between the stand's top and the billboard's foot, for a stand too
-- tall for the row (ROW_HEIGHT)
local LABEL_GAP = 0.5
--[=[
	Every name in one row, at one height in the world (the user, 12-04: "put
	them all the same level (a bit lower than the tesla tower gui height
	position)"; then, the names still at different heights: "i dont see them
	at the same level"). The tesla tower's name -- LABEL_GAP over its own
	top -- sets it: the row's foot ROW_BELOW_REFERENCE under that one's (a
	label's height and a little more at the 12-03 size; about a line since
	the names grew, LINE). A stand whose top reaches past that lifts the
	whole row over it (rowFoot, updateRow); the tesla tower's own name stays
	over its top until the row is lifted past it.

	Until the tesla tower's name is up, a name's foot is ROW_HEIGHT over what
	its own stand stands on (the point its Attachment meets the marker's,
	alignModelToMarker); measured from the place (12-02 copy) that is the
	same row -- the tesla tower's top 11.1 studs up, its name's foot at 11.6
	-- but only while every stand spot is at one height, which is not so in
	play: they stand from -48.85 to -45.08 (readout, 12-04).
]=]
-- Set on a stand while it grows in for an upgrade: the scale it grows to
-- (playUpgradeSwap; measure)
local GROWING_TO_ATTRIBUTE = "GrowingTo"
local REFERENCE_MODEL = "TeslaTowerModel"
local ROW_BELOW_REFERENCE = 1.6
local ROW_HEIGHT = 10
-- Seen from twice as far as the user's "Stack Barrels" is (70; the user,
-- 12-03: "double the visible distance")
local MAX_DISTANCE = 140

--[=[
	A bought defence's level under its name: "Level 3", the user's own words
	for it ("Level x"), on a line LEVEL_LINE studs tall -- about half the
	name's -- LEVEL_GAP under the name's, in its font, colours and outline.
	Read where the server keeps it for every player, on the workspace, one
	attribute a kind (LEVELS, as each kind's controller reads it), and kept
	as it changes; shown from 1 up, a level of 0 being a locked one's.

	The line hangs under the row rather than lifting the name off it: the
	billboard's foot goes LEVEL_GAP + LEVEL_LINE under the row (`under`), so
	every name, with a level or without, is still on the row. A stand tall
	enough to lift the row has its level clear its top too.
]=]
local LEVEL_LINE = 0.9
local LEVEL_GAP = 0.05
local LEVEL_FORMAT = "Level %d"
local LEVELS = {
	FenceModel = "FenceLevel",
	TrapModel = "TrapLevel",
	ArcherModel = "ArcherTowerLevel",
	CanonModel = "CanonLevel",
	MortarModel = "MortarLevel",
	MachineGunModel = "MachineGunLevel",
}

local FONT = Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold)

-- The words' dark outline (the user, 12-04: "add some stroke"), the one
-- every one of the user's map labels has ("Stack Barrels", "OIL MINE",
-- "DEFENCES", "SELL OIL"): black, a tenth of the words' height thick
-- (ScaledSize, so it keeps its share near or far, nothing run each frame),
-- a quarter see-through, round at the corners
local STROKE_COLOR = Color3.new(0, 0, 0)
local STROKE_SHARE = 0.1
local STROKE_TRANSPARENCY = 0.25

--[=[
	A stand's name in colours of its own, by its model's name, down the words
	from their top to their foot. The tesla tower's, charged (the user, 12-03:
	"make this cooler for tesla tower, keep the same font, just maybe
	color"): white-hot at the top to electric blue at the foot, through the
	blue of its arcs (120, 200, 255; Projectile).

	Picked for Brightness 5: the tonemap takes a colour with much of every
	channel in it to white there, so its blues have little or no red, to
	stay blue; its top, with much of all three, is the white-hot.
]=]
local GRADIENTS = {
	TeslaTowerModel = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(210, 248, 255)),
		ColorSequenceKeypoint.new(0.45, Color3.fromRGB(50, 190, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(0, 90, 255)),
	}),
}

local folder: Folder? = nil

-- The world height of the row's foot the tesla tower's name sets, once it is up
local referenceRow: number? = nil
--[=[
	The row's foot as it is: referenceRow, or higher, LABEL_GAP over the
	tallest stand's top should one reach past it -- the whole row lifted over
	it, every name on it, the tesla tower's too if it is left under (the
	user, 12-04, the bought stands 1.5 times as big and 3 up, the mortar as
	tall as the tesla tower: "Lift whole row"). Nil until referenceRow is.
]=]
local rowFoot: number? = nil

--[=[
	Every name up, by its billboard, for lifting it onto the row when the
	row is set: the point it hangs from, and in world heights the foot it
	takes with no row yet (ROW_HEIGHT over its stand's floor) and the one
	over its own top. Taken out as the billboard goes.
]=]
type Entry = {
	gui: BillboardGui,
	anchor: Attachment,
	-- The billboard's height in studs: one line or two, and its level's
	height: number,
	-- How far its foot hangs under the row: its level's line, else nothing
	under: number,
	floorFoot: number,
	ownFoot: number,
	-- The tesla tower's: sets referenceRow, and does not lift the row
	reference: boolean?,
}
local live: { [BillboardGui]: Entry } = {}

-- Where `entry`'s foot goes now: on the row, or over its own top if that
-- reaches past it
local function footOf(entry: Entry): number
	return math.max(rowFoot or entry.floorFoot, entry.ownFoot)
end

-- `entry`'s billboard lifted from where it hangs to footOf, its level's line
-- (if it has one) hanging under that
local function lift(entry: Entry)
	local up = footOf(entry) - entry.under + entry.height * 0.5 - entry.anchor.WorldPosition.Y
	entry.gui.StudsOffsetWorldSpace = Vector3.new(0, up, 0)
end

-- rowFoot worked out again from every name up, and every one lifted onto it
-- if it moved: run as a name goes up or comes down
local function updateRow()
	local row = referenceRow
	if row then
		for _, entry in live do
			if not entry.reference then
				row = math.max(row, entry.ownFoot)
			end
		end
	end
	if row == rowFoot then
		return
	end
	rowFoot = row
	for _, entry in live do
		lift(entry)
	end
end

-- Where the billboards are kept: out of every stand, so nothing done to a
-- stand's model can scale them
local function labels(): Folder
	if folder and folder.Parent then
		return folder
	end
	local made = Instance.new("Folder")
	made.Name = FOLDER_NAME
	made.Archivable = false
	made.Parent = workspace
	folder = made
	return made
end

--[=[
	`pivot` with only its turn about the up axis left: the stand's own frame,
	stood upright. A spin (playUpgradeSwap's) turns it with the stand.
]=]
local function upright(pivot: CFrame): CFrame
	local flat = Vector3.new(1, 0, 1)
	local look = pivot.LookVector * flat
	if look.Magnitude < 1e-3 then
		-- Facing straight up or down: its up says which way it is turned
		look = pivot.UpVector * flat
	end
	if look.Magnitude < 1e-3 then
		return CFrame.new(pivot.Position)
	end
	return CFrame.lookAt(pivot.Position, pivot.Position + look.Unit)
end

-- A stand's name: TITLES', or its model's, "SomeThingModel" as "SOME THING"
local function titleOf(name: string): string
	local title = TITLES[name]
	if title then
		return title
	end
	local bare = name:gsub("Model$", "")
	return (bare:gsub("(%l)(%u)", "%1 %2")):upper()
end

--[=[
	What of `model` is seen -- all of it, when none is -- measured: the part
	to hang the label on (its PrimaryPart if that is seen); the point to hang
	it from, the middle of their box -- the box squared to the stand's
	upright frame -- at the height of the stand's pivot, in the world; and,
	as world heights, what the stand stands on -- where its Attachment meets
	the marker's, else the box's foot -- and the box's top. Nothing while it
	has no parts.

	At the pivot's height because a model's ScaleTo scales it about its
	pivot: a stand grown in from 1% for an upgrade (playUpgradeSwap) moves
	every point of it but those level with the pivot up or down, and the
	billboard is lifted from this point to a height in the world.
]=]
local function measure(model: Model): (BasePart?, Vector3?, number?, number?)
	local seen, all = {}, {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(all, descendant)
			if descendant.Transparency < 1 then
				table.insert(seen, descendant)
			end
		end
	end
	local parts = if #seen > 0 then seen else all
	if #parts == 0 then
		return nil, nil
	end

	local stand = upright(model:GetPivot())
	local low = Vector3.one * math.huge
	local high = -Vector3.one * math.huge
	for _, part in parts do
		local frame, half = stand:ToObjectSpace(part.CFrame), part.Size * 0.5
		local right, up, back = frame.XVector, frame.YVector, frame.ZVector
		-- Its box's reach along the stand's axes, however it is turned
		local reach = Vector3.new(
			math.abs(right.X) * half.X + math.abs(up.X) * half.Y + math.abs(back.X) * half.Z,
			math.abs(right.Y) * half.X + math.abs(up.Y) * half.Y + math.abs(back.Y) * half.Z,
			math.abs(right.Z) * half.X + math.abs(up.Z) * half.Y + math.abs(back.Z) * half.Z
		)
		low = low:Min(frame.Position - reach)
		high = high:Max(frame.Position + reach)
	end

	-- What it stands on: the Attachment alignModelToMarker stood on the
	-- marker's (found the same way), else the foot of what is seen
	local floor = low.Y
	local own = model:FindFirstChild("Attachment", true)
	if own and own:IsA("Attachment") then
		floor = stand:PointToObjectSpace(own.WorldPosition).Y
	end

	-- A stand still growing in for an upgrade (playUpgradeSwap marks the
	-- scale it grows to): its heights as they will be once grown. ScaleTo
	-- grows it about its pivot, the upright frame's middle, so a height off
	-- that grows by the same share. Measured at the speck, a stand taller
	-- than the row had its name put on the row, inside it once grown.
	local top = high.Y
	local growingTo = model:GetAttribute(GROWING_TO_ATTRIBUTE)
	local scale = model:GetScale()
	if type(growingTo) == "number" and growingTo > 0 and scale > 0 then
		floor *= growingTo / scale
		top *= growingTo / scale
	end

	local primary = model.PrimaryPart
	local host = if primary and table.find(parts, primary) then primary else parts[1]
	-- The upright frame is only turned about the up axis: its heights are
	-- the world's, less its own
	local hangFrom = stand:PointToWorldSpace(Vector3.new((low.X + high.X) * 0.5, 0, (low.Z + high.Z) * 0.5))
	return host, hangFrom, stand.Position.Y + floor, stand.Position.Y + top
end

--[=[
	The attachment on `host` at `hangFrom`, and the billboard drawn over it
	saying `title`, in `gradient`'s colours if given (GRADIENTS), kept in
	labels() and in `live`, lifted (lift): its foot on the row, or LABEL_GAP
	over the stand's top `top` should that reach past it. `floor` is the
	world height the stand stands on, for the row while there is none yet.
	`level`, the workspace attribute its level is kept in, puts that under
	the name (LEVELS).
]=]
local function build(
	host: BasePart,
	hangFrom: Vector3,
	floor: number,
	top: number,
	title: string,
	gradient: ColorSequence?,
	level: string?
): (Attachment, BillboardGui, Entry)
	local anchor = Instance.new("Attachment")
	anchor.Name = ATTACHMENT_NAME
	-- Left out of every copy of the stand: the one a pickup carries
	anchor.Archivable = false
	-- Square to the world, so the billboard's lift is straight up
	anchor.CFrame = host.CFrame:ToObjectSpace(CFrame.new(hangFrom))
	anchor.Parent = host

	local gui = Instance.new("BillboardGui")
	gui.Name = BILLBOARD_NAME
	gui.Archivable = false
	-- Drawn at the attachment, from out of the stand (see the top)
	gui.Adornee = anchor
	-- A line a word, two at most (LINE, TEXT_WIDTH), and under them its
	-- level's, if it has one (LEVEL_LINE), hung under the row (lift)
	local lines = if title:find(" ") then 2 else 1
	local under = if level then LEVEL_GAP + LEVEL_LINE else 0
	local width, height = TEXT_WIDTH + PAD * 2, LINE * lines + under + PAD * 2
	gui.Size = UDim2.fromScale(width, height)
	-- Lifted by an offset of the billboard's own (lift), not by the
	-- attachment: a stand put up at 1% for an upgrade grows the attachment
	-- with it, and would grow the lift a hundredfold. Measured then, it is
	-- measured at the size it grows to (measure). Straight up in
	-- the world, not up the screen, so it stays over the stand looked down on.
	local entry: Entry = {
		gui = gui,
		anchor = anchor,
		height = height,
		under = under,
		floorFoot = floor + ROW_HEIGHT,
		-- Its level's line clear of the stand's top too
		ownFoot = top + LABEL_GAP + under,
	}
	lift(entry)
	live[gui] = entry
	gui.Destroying:Connect(function()
		if live[gui] == entry then
			live[gui] = nil
			updateRow()
		end
	end)
	gui.LightInfluence = 0
	gui.Brightness = 5
	gui.AlwaysOnTop = false
	gui.MaxDistance = MAX_DISTANCE
	gui.ClipsDescendants = true

	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.AnchorPoint = Vector2.new(0.5, 0.5)
	text.Position = UDim2.fromScale(0.5, (PAD + LINE * lines * 0.5) / height)
	text.Size = UDim2.fromScale(TEXT_WIDTH / width, LINE * lines / height)
	text.BackgroundTransparency = 1
	text.FontFace = FONT
	text.Text = title
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextScaled = true
	text.TextWrapped = true
	-- A hair off level, as the user's labels are
	text.Rotation = 0.01
	local outline = Instance.new("UIStroke")
	outline.Color = STROKE_COLOR
	-- A share of the words' box's short side, its height: two lines' is twice
	-- one's, so halved, for the same outline on every line
	outline.Thickness = STROKE_SHARE / lines
	outline.Transparency = STROKE_TRANSPARENCY
	outline.StrokeSizingMode = Enum.StrokeSizingMode.ScaledSize
	outline.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	outline.LineJoinMode = Enum.LineJoinMode.Round
	outline.Parent = text
	if gradient then
		local colours = Instance.new("UIGradient")
		colours.Color = gradient
		-- Top to foot
		colours.Rotation = 90
		colours.Parent = text
	end
	text.Parent = gui

	-- Its level under it (LEVELS): drawn as the name is, smaller, and kept
	-- as it changes, shown from 1 up
	if level then
		local levelText = text:Clone()
		levelText.Name = "Level"
		levelText.Text = ""
		levelText.Position = UDim2.fromScale(0.5, (PAD + LINE * lines + LEVEL_GAP + LEVEL_LINE * 0.5) / height)
		levelText.Size = UDim2.fromScale(TEXT_WIDTH / width, LEVEL_LINE / height)
		-- One line's outline: its share of this line's height
		local levelOutline = levelText:FindFirstChildOfClass("UIStroke")
		if levelOutline then
			levelOutline.Thickness = STROKE_SHARE
		end
		levelText.Parent = gui
		local function showLevel()
			local value = tonumber(workspace:GetAttribute(level))
			levelText.Text = if value and value >= 1 then LEVEL_FORMAT:format(math.floor(value)) else ""
		end
		showLevel()
		local changed = workspace:GetAttributeChangedSignal(level):Connect(showLevel)
		gui.Destroying:Connect(function()
			changed:Disconnect()
		end)
	end

	gui.Parent = labels()
	return anchor, gui, entry
end

-- The name over the stand `buttonName` unlocks, nil for one that is not a
-- defence's
function standLabel.forButton(buttonName: string): string?
	return BUTTON_TITLES[buttonName]
end

--[=[
	`model`'s name over it, on this client: `title`, or the one its model's
	name gives it. Put up at once if it stands in the workspace with parts,
	or else once it does -- a model streamed in before its parts, once its
	first part is in. The billboard goes with its attachment: with the model,
	or with what this hands back. Should the part it hangs on go while the
	stand stays, it is put up again on what is left. `withLevel` (a bought
	defence's stand: pickupStands.add) puts its level under its name, if
	its kind has one (LEVELS).
]=]
function standLabel.attach(model: Model, title: string?, withLevel: boolean?): () -> ()
	local words = title or titleOf(model.Name)
	local gradient = GRADIENTS[model.Name]
	local level = if withLevel then LEVELS[model.Name] else nil
	local anchor: Attachment? = nil
	local gui: BillboardGui? = nil
	local waiting: { RBXScriptConnection } = {}
	local removed = false

	local function stopWaiting()
		for _, connection in waiting do
			connection:Disconnect()
		end
		table.clear(waiting)
	end

	local listen: () -> ()

	local function putUp()
		if removed or anchor or not model:IsDescendantOf(workspace) then
			return
		end
		local host, hangFrom, floor, top = measure(model)
		if not (host and hangFrom and floor and top) then
			return
		end
		stopWaiting()

		local madeAnchor, madeGui, entry = build(host, hangFrom, floor, top, words, gradient, level)
		anchor, gui = madeAnchor, madeGui
		-- The tesla tower's name sets the row; a stand taller than it lifts it
		-- (updateRow); every name up goes onto it
		if model.Name == REFERENCE_MODEL then
			entry.reference = true
			referenceRow = math.max(entry.floorFoot, entry.ownFoot) - ROW_BELOW_REFERENCE
		end
		updateRow()
		madeAnchor.Destroying:Connect(function()
			madeGui:Destroy()
			if anchor ~= madeAnchor then
				return
			end
			anchor, gui = nil, nil
			-- The stand gone, nothing more; only its part, on what is left
			task.defer(function()
				if not removed and model.Parent then
					listen()
					putUp()
				end
			end)
		end)
	end

	function listen()
		if #waiting > 0 then
			return
		end
		table.insert(
			waiting,
			model.DescendantAdded:Connect(function(descendant)
				if descendant:IsA("BasePart") then
					putUp()
				end
			end)
		)
		table.insert(waiting, model.AncestryChanged:Connect(putUp))
	end

	putUp()
	if not anchor then
		listen()
	end

	return function()
		removed = true
		stopWaiting()
		if gui then
			gui:Destroy()
			gui = nil
		end
		if anchor then
			anchor:Destroy()
			anchor = nil
		end
	end
end

return standLabel
