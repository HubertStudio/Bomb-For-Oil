--!nonstrict

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local isLocalPlayerDead = shared("isLocalPlayerDead")
local notifyAlert = shared("notifyAlert")
local notifyError = shared("notifyError")
local isTankFull = shared("isTankFull")
local GameHud = shared("GameHud")
local Observers = shared("Observers")
local PromptSetup = shared("PromptSetup")
local Trove = shared("Trove")
local Signal = shared("Signal")
local Net = shared("Net")
local LocalPlayer = Players.LocalPlayer

local ns = Net.Client("Petrol")
local connectPipe = ns:Rpc("ConnectPipe")
local disconnectPipe = ns:Rpc("DisconnectPipe")
local depleted = ns:Rpc("Depleted")
local replicatedConnectPipe = ns:Event("ReplicatedConnectPipe")
local replicatedDisconnectPipe = ns:Event("ReplicatedDisconnectPipe")

local nsHoses = Net.Client("PipesIncrease")
local increasePipeLevel = nsHoses:Event("IncreasePipeLevel")

local PipesConfig = shared("PipesConfig")
local UpgradeLock = shared("UpgradeLock")
local playHoseUnlock = shared("playHoseUnlock")
local pipeAnimation = shared("pipeAnimation")
local upgradeEffects = shared("upgradeEffects")

local playUpgradeSwap = shared("playUpgradeSwap")

local Pipe = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Petrol"):WaitForChild("Pipe")
--[=[
	One set of hoses, holding hoses named 1, 2, 3... up to 16, that every
	drill drills through. A hose is known everywhere by "set:hose" -- "1:3" is
	the third hose -- which is what the server hands back on a connect and
	writes on a pocket's Hose attribute.

	The set is the hose machine, built here on every client on the marker
	tagged Hoses (workspace.Base.Hoses): one model for every four hoses out --
	Assets.Hoses.1.HosesModel for hoses 1-4, .2 for 5-8, .3 for 9-12, .4 for
	13-16 -- swapped for the next with the tycoon's level-up as a pipes upgrade
	passes into its four. Their hoses are laid out alike, hose 3 on the same
	spot in every one of them, so each is lined up by its hose 1 and a pipe
	laid to a hose holds through a swap.
]=]
local HOSE_SETS = 1

local HOSES_TAG = "Hoses"
local HOSES_FOLDER = "Hoses"
local HOSES_MODEL = "HosesModel"
local HOSES_PER_MODEL = 4
-- The hose every model is lined up by: on the same spot in all of them
local HOSES_ANCHOR = "1"
-- Longest to wait for the marker's part and its Attachment to stream in
local HOSES_MARKER_WAIT = 10
-- How far the machine is turned on its marker, about the vertical through
-- the marker's Attachment, past the way the marker's part faces
local HOSES_TURN = math.rad(-90)

-- [set] = the hose machine standing for it on this client, the marker it
-- stands on, and the model number it was built for
local builtSets: { [number]: Model } = {}
local hoseMarkers: { [number]: Instance } = {}
local builtTiers: { [number]: number } = {}
-- [model number] = true once said that it has no model of its own
local warnedHoseModel = {}

-- Hose set `drill`, if it is standing yet
local function hoseSet(drill: number): Model?
	local set = builtSets[drill]
	return if set and set.Parent then set else nil
end

-- The hose machine's model number for `amount` hoses out: 1 for 1-4, 2 for 5-8...
local function hoseTier(amount: number): number
	return math.max(1, math.ceil((tonumber(amount) or 0) / HOSES_PER_MODEL))
end

--[=[
	Assets.Hoses.<tier>.HosesModel and the tier it is, else the nearest below
	that has one -- said once -- so a machine whose model is not made yet still
	stands. Nil when there is none at all.
]=]
local function hosesTemplate(tier: number): (Model?, number)
	local assets = ReplicatedStorage:WaitForChild("Assets")
	local folder = assets:WaitForChild(HOSES_FOLDER, 10)
	if not folder then
		return nil, 0
	end

	local function find(at: number): Model?
		local holder = folder:FindFirstChild(tostring(at))
		local model = holder and holder:FindFirstChild(HOSES_MODEL)
		return if model and model:IsA("Model") then model else nil
	end

	if not find(tier) and not game:IsLoaded() then
		game.Loaded:Wait()
	end
	for at = tier, 1, -1 do
		local model = find(at)
		if model then
			if at ~= tier and not warnedHoseModel[tier] then
				warnedHoseModel[tier] = true
				warn(("MiningController: no Assets.%s.%d.%s -- %d's hoses stand on model %d")
					:format(HOSES_FOLDER, tier, HOSES_MODEL, tier, at))
			end
			return model, at
		end
	end
	return nil, 0
end

-- Where a hose machine's hose 1 stands, or nil when it has none
local function anchorOf(model: Model): Vector3?
	local anchor = model:FindFirstChild(HOSES_ANCHOR)
	return if anchor and anchor:IsA("PVInstance") then anchor:GetPivot().Position else nil
end

-- The middle of the bottom of `model`'s box, facing the way its pivot does
local function footOf(model: Model): CFrame
	local box, size = model:GetBoundingBox()
	return CFrame.new(box.Position - box.UpVector * (size.Y / 2)) * model:GetPivot().Rotation
end

--[=[
	Where the hose machine stands: the Attachment in the marker's PrimaryPart,
	facing the way that part does -- or the bottom of the part when it has no
	Attachment. Waited for, briefly, while it streams in. Nil when it never
	comes.
]=]
local function markerFrame(marker: Instance): CFrame?
	local deadline = os.clock() + HOSES_MARKER_WAIT
	repeat
		local part = if marker:IsA("BasePart") then marker else (marker :: any).PrimaryPart
		local attachment = part and part:FindFirstChildWhichIsA("Attachment")
		if attachment then
			return CFrame.new(attachment.WorldPosition) * part.CFrame.Rotation
		end
		if part and os.clock() >= deadline then
			return part.CFrame * CFrame.new(0, -part.Size.Y / 2, 0)
		end
		task.wait()
	until os.clock() >= deadline + 1 or not marker.Parent
	warn(("MiningController: the %s marker %s has no PrimaryPart -- the hoses have nowhere to stand")
		:format(HOSES_TAG, marker:GetFullName()))
	return nil
end

--[=[
	Where `template` goes to stand on the marker at `target`. Model 1 (or the
	lowest there is) stands with the bottom middle of its box on it; every other
	is moved first to put its hose 1 where model 1's is, as they were built.
]=]
local function placeOnMarker(template: Model, target: CFrame): CFrame
	local reference = hosesTemplate(1) or template
	local shift = Vector3.zero
	local ownAnchor, referenceAnchor = anchorOf(template), anchorOf(reference)
	if ownAnchor and referenceAnchor then
		shift = referenceAnchor - ownAnchor
	else
		shift = footOf(reference).Position - footOf(template).Position
	end
	return target * CFrame.Angles(0, HOSES_TURN, 0) * footOf(reference):Inverse() * (template:GetPivot() + shift)
end

-- Shows the first `amount` numbered hoses of `set` and hides the rest.
--
-- A hose is a model of several meshes rather than the single part it once was,
-- so the hiding goes on every part inside it. A plain part is still handled.
local function showHoses(set: Instance, amount: number)
	for _, hose in set:GetChildren() do
		local index = tonumber(hose.Name)

		if index then
			local transparency = if index <= amount then 0 else 1

			if hose:IsA("BasePart") then
				hose.Transparency = transparency
			else
				for _, piece in hose:GetDescendants() do
					if piece:IsA("BasePart") then
						piece.Transparency = transparency
					end
				end
			end
		end
	end
end

-- "2:3" -> 2, 3
local function splitHose(key): (number?, number?)
	local drill, hose = string.match(tostring(key), "^(%d+):(%d+)$")
	return tonumber(drill), tonumber(hose)
end

-- The hose itself, from its key
local function hoseInstance(key): Instance?
	local drill, hose = splitHose(key)
	local set = drill and hoseSet(drill)
	return set and set:FindFirstChild(tostring(hose))
end
local PipeTemplate2  = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Petrol"):WaitForChild("PipeTemplate2")
local PipeTemplate3  = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Petrol"):WaitForChild("PipeTemplate3")
-- The drop for a pocket straight out in front of its hose: the same as
-- PipeTemplate3, only dressed for that run
local PipeTemplate4  = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Petrol"):WaitForChild("PipeTemplate4")
-- Where the 90 degree bends joining one run to the next are found:
-- ConnectorLeft and ConnectorRight for the turn along the ground, and the
-- matching Down pair where the run turns to drop into the pocket.
--
-- Looked up when a corner is actually being built rather than waited on here, so
-- a place missing one still draws its pipes instead of hanging on load. Warned
-- about per name, since a place may have some of the four and not others.
local PetrolAssets = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Petrol")
local warnedConnector = {}

local UserInputService = game:GetService("UserInputService")
--[=[
	Where Go To Base lands: the part named SpawnLocation, or failing that any
	SpawnLocation, anywhere in the workspace. Looked up when it is needed rather
	than once at load, so it can arrive late or sit inside a folder.
]=]
local function findSpawn(): BasePart?
	local named = workspace:FindFirstChild("SpawnLocation", true)
	if named and named:IsA("BasePart") then
		return named
	end
	return workspace:FindFirstChildWhichIsA("SpawnLocation", true)
end

-- Go To Base -- shown on screen, and done with the X key -- only works in
-- the mine: a QuickZone over the whole pit, from its floor up to this many
-- studs over the top of its first layer (_watchMineZone)
local QuickZone = shared("QuickZone")
local MINE_HEADROOM = 10
-- What the Go To Base button says (the X key is shown on it beside the words)
local BASE_BUTTON_TEXT = "BACK TO BASE"
-- Its wiggle (_watchBaseWiggle, nudge): NUDGE_FIRST seconds after it comes
-- up, then every BASE_NUDGE_EVERY seconds it stays -- tipped NUDGE_DEGREES
-- one way and the other for NUDGE_LENGTH seconds, NUDGE_SWING seconds a
-- swing, the last few dying away
local NUDGE_FIRST = 3
local BASE_NUDGE_EVERY = 15
local NUDGE_LENGTH = 2
local NUDGE_DEGREES = 12
local NUDGE_SWING = 0.12
local RNG = Random.new()

local MiningController = {
	_character = nil,
	_trover = {},
	_pipes = {},
	-- [hose] = its pipe's pieces in the order the pipe runs, to take it down by
	-- (pipeAnimation)
	_pipeSteps = {},
	_hoseByPocket = {},
	_pocketModels = {},
	-- { [pocket id]: true } pockets this player has a hose on
	_connected = {},
	-- { [pocket id]: () -> () } rewrites a pocket's prompt after a change
	_pocketPromptRefresh = {},
	-- [drill] = how many of its hoses are showing
	_hoseAmount = {},
	-- Whether this player has gone home with Go To Base this match: its
	-- button's wiggles stop for good (_watchBaseWiggle)
	_wentHome = false,
}

-- Fires (hose: number, pipeClone: Model?) whenever a hose's pipe is added
-- (pipeClone) or removed (nil)
MiningController.onPipesChanged = Signal.new()

-- Fires (drill: number, playing: boolean) as a pipes upgrade's hoses start
-- arriving (true) and once the last of them has settled (false) -- what the
-- drill's Pipes button keeps out of sight for (TycoonController)
MiningController.onPipesUpgrading = Signal.new()

-- Fires (drill: number, set: Model) whenever a hose machine is built: the
-- marker streaming in, or a pipes upgrade swapping it for the next
MiningController.onHoseSetBuilt = Signal.new()

-- Hose set `drill`'s machine standing on this client, if there is one
--[=[
	The pieces of hose `hose`'s pipe, in the order it runs from the hose
	machine out to its pocket -- { run, from, to } for a length, { joint,
	along } for a bend -- or nil while it has none (PocketGulpController)
]=]
function MiningController:PipeSteps(hose)
	return self._pipeSteps[hose]
end

function MiningController:GetHoseSet(drill: number): Model?
	return hoseSet(drill)
end

-- Calls `callback(pipes)` immediately with the current _pipes table, then
-- again after every future change. Returns a disconnect function.
function MiningController:Observe(callback: (hose: number, pipeClone: Model?) -> ())
	for hose, pipeClone in self._pipes do
		callback(hose, pipeClone)
	end
	local connection = self.onPipesChanged:Connect(callback)
	return function()
		connection:Disconnect()
	end
end

-- Clones `template` (a Part with Start/Stop attachments), puts its Start attachment
-- at `startPos`, and stretches it in a straight line until its Stop attachment sits
-- at `endPos`. Only positions are used — attachment orientations are ignored, so the
-- template's rotation in Studio doesn't matter.
--[=[
	Stretches an existing part so it spans `startPos` to `endPos`.

	The part is scaled along whichever of its own axes its Start->Stop attachments
	follow, turned so that axis lies along the run, and centred on the midpoint --
	so the end that was at `startPos` stays exactly where it was and the part
	grows out to meet `endPos`.

	Returns false and leaves the part alone if it cannot be measured, so a caller
	stretching something it did not create is not left holding a broken part.
]=]
local function StretchSegment(segment: BasePart, startPos: Vector3, endPos: Vector3): boolean
	local startAttachment = segment:FindFirstChild("Start")
	local stopAttachment = segment:FindFirstChild("Stop")

	local newLength = (endPos - startPos).Magnitude
	if newLength < 1e-3 then
		-- Zero-length leg: start and end coincide, so there is nothing to span
		return false
	end
	local worldDir = (endPos - startPos).Unit

	-- Which way the part runs, in its own space.
	--
	-- Start and Stop say so exactly when a template carries them. A plain part --
	-- the pipe's own trunk, say -- does not, and does not need to: a length of
	-- pipe is longer than it is wide, so its longest side is its run.
	local axisLocal

	if startAttachment and stopAttachment then
		axisLocal = stopAttachment.Position - startAttachment.Position
	else
		local size = segment.Size

		if size.X >= size.Y and size.X >= size.Z then
			axisLocal = Vector3.new(size.X, 0, 0)
		elseif size.Y >= size.Z then
			axisLocal = Vector3.new(0, size.Y, 0)
		else
			axisLocal = Vector3.new(0, 0, size.Z)
		end
	end
	local axisUnit = axisLocal.Unit
	local newHalf = newLength / 2
	local scale = newLength / axisLocal.Magnitude

	-- Stretch the part along whichever local size axis the Start->Stop line follows
	local axisAbs = Vector3.new(math.abs(axisUnit.X), math.abs(axisUnit.Y), math.abs(axisUnit.Z))
	if axisAbs.X >= axisAbs.Y and axisAbs.X >= axisAbs.Z then
		segment.Size = Vector3.new(segment.Size.X * scale, segment.Size.Y, segment.Size.Z)
	elseif axisAbs.Y >= axisAbs.X and axisAbs.Y >= axisAbs.Z then
		segment.Size = Vector3.new(segment.Size.X, segment.Size.Y * scale, segment.Size.Z)
	else
		segment.Size = Vector3.new(segment.Size.X, segment.Size.Y, segment.Size.Z * scale)
	end

	-- Recenter attachments symmetrically around the part's center, when it has
	-- them to recentre
	if startAttachment and stopAttachment then
		startAttachment.Position = -axisUnit * newHalf
		stopAttachment.Position = axisUnit * newHalf
	end

	-- The pipe's own end markers ride on the part, but resizing a part does not
	-- move what is attached to it: an attachment keeps the offset it was built at,
	-- so on a long run it would end up somewhere out in the middle of the pipe --
	-- and the bend set down on it with it.
	--
	-- Pinned to the ends the part has now: Initial on the near one, where the run
	-- starts, and Hose on the far one it grew out to. Whatever they sit off the
	-- axis is kept, and so is their facing, which is what turns the bend.
	local ENDS = { Initial = -newHalf, Hose = newHalf }

	for name, along in ENDS do
		local marker = segment:FindFirstChild(name)

		if marker and marker:IsA("Attachment") then
			local offset = marker.Position

			marker.Position = (offset - axisUnit * offset:Dot(axisUnit)) + axisUnit * along
		end
	end

	-- Build a rotation that maps the local Start->Stop axis onto worldDir:
	-- A maps -Z to axisUnit, B maps -Z to worldDir, so B * A:Inverse() maps axisUnit to worldDir
	local upA = if math.abs(axisUnit.Y) > 0.99 then Vector3.zAxis else Vector3.yAxis
	local upB = if math.abs(worldDir.Y) > 0.99 then Vector3.zAxis else Vector3.yAxis
	local A = CFrame.lookAt(Vector3.zero, axisUnit, upA)
	local B = CFrame.lookAt(Vector3.zero, worldDir, upB)
	local rotation = B * A:Inverse()

	local midPos = (startPos + endPos) / 2
	segment.CFrame = rotation + midPos

	return true
end

--[=[
	Stands the bend called `name` with its Start opening exactly on `reference` --
	same place, same facing.

	For a run whose pipe says where its bend goes: the pipe carries an attachment
	at the end it grew to, and the bend is set down on it rather than worked out
	from the corner.

	Returns where the run leaving it begins -- the point its Stop opening sits at,
	so the next pipe starts there. The point only: the pipe's own facing comes from
	the run it makes, not from the attachment, or it leaves the bend at whatever
	angle that attachment happens to be turned to.

	The bend itself comes back alongside it, so a caller that has to lay a run
	twice -- once to see where the bend lands, once to correct for it -- can take
	the first attempt away again.

	Nil when there is no model to stand, or no openings on it.
]=]
local function placeConnectorAt(
	parent: Instance?,
	name: string,
	reference: CFrame,
	positionOnly: boolean?
): (Vector3?, Model?)
	local template = PetrolAssets:FindFirstChild(name)

	if not template then
		-- Once per name, not per pipe: every hose connected would otherwise say
		-- the same thing
		if not warnedConnector[name] then
			warnedConnector[name] = true
			warn(("MiningController: no Assets.Petrol.%s -- those corners will be left open"):format(name))
		end

		return nil
	end

	local model = template:Clone()
	local startAttachment = model:FindFirstChild("Start", true)
	local stopAttachment = model:FindFirstChild("Stop", true)

	if not (startAttachment and stopAttachment) then
		warn(("MiningController: %s has no Start/Stop attachments -- leaving the corner open"):format(name))
		model:Destroy()
		return nil
	end

	-- Moved as one piece, by where its Start sits inside it: the pivot goes
	-- wherever it must for that opening to land on the reference, rotation and all
	if positionOnly then
		-- Slid, never turned: the bend keeps the facing it was built with and only
		-- moves until its Start sits on the point. For a bend whose own model
		-- already faces the right way, taking the reference's rotation as well
		-- would tip it to whatever that attachment happens to be turned to.
		model:PivotTo(model:GetPivot() + (reference.Position - startAttachment.WorldPosition))
	else
		-- Moved as one piece, by where its Start sits inside it: the pivot goes
		-- wherever it must for that opening to land on the reference, rotation and
		-- all
		model:PivotTo(reference * model:GetPivot():ToObjectSpace(startAttachment.WorldCFrame):Inverse())
	end

	model.Parent = parent

	return stopAttachment.WorldPosition, model
end

--[=[
	Stands the bend called `name` on the corner where a run arriving along `dirIn`
	turns into one leaving along `dirOut`.

	Placed at the size it was built: the models are sized by hand to the pipe.

	Returns the two points the pipes either side of it have to meet: where the
	arriving run stops, and where the leaving one starts. Both are the bend's own
	openings, so each pipe ends flush on a face of it and the three pieces read as
	one length rather than as parts left near each other.

	Turned only in quarter turns about the vertical, and only when it has to be.
	Two models cannot cover four headings -- the same turn made heading the other
	way is the same bend swung round -- so the turn that points its arms down the
	two runs is the one used, which for a model already built facing them is none
	at all.

	Nil means no bend is standing there -- no asset, or no attachments on it --
	and the caller runs its pipes into the bare corner instead.
]=]
local function placeConnector(
	parent: Instance,
	name: string,
	corner: Vector3,
	dirIn: Vector3,
	dirOut: Vector3
): (Vector3?, Vector3?, Model?)
	local template = PetrolAssets:FindFirstChild(name)

	if not template then
		-- Once per name, not per pipe: every hose connected would otherwise say
		-- the same thing
		if not warnedConnector[name] then
			warnedConnector[name] = true
			warn(("MiningController: no Assets.Petrol.%s -- those corners will be left open"):format(name))
		end

		return nil, nil
	end

	local model = template:Clone()

	local startAttachment = model:FindFirstChild("Start", true)
	local stopAttachment = model:FindFirstChild("Stop", true)

	if not (startAttachment and stopAttachment) then
		warn(("MiningController: %s has no Start/Stop attachments -- leaving the corner open"):format(name))
		model:Destroy()
		return nil, nil
	end

	-- The line between its two openings: on an elbow that is one arm back up the
	-- run arriving and one arm on down the run leaving.
	local span = stopAttachment.WorldPosition - startAttachment.WorldPosition

	-- Both arms have to point the right way once turned -- the inlet back up the
	-- arriving run, the outlet on down the leaving one -- and the worse of the
	-- two is what a turn is worth. A bend built facing these runs already scores
	-- best at no turn at all.
	local bestTurn, bestScore = CFrame.identity, -math.huge

	for quarter = 0, 3 do
		local turn = CFrame.Angles(0, quarter * math.pi / 2, 0)
		local turned = turn * span
		local score = math.min(turned:Dot(dirIn), turned:Dot(dirOut))

		if score > bestScore then
			bestTurn, bestScore = turn, score
		end
	end

	local pivot = model:GetPivot()
	model:PivotTo(CFrame.new(pivot.Position) * bestTurn * pivot.Rotation)

	-- How far each opening sits from the bend itself, measured off the model
	-- rather than assumed: the pipes are cut to these, so the faces meet exactly
	-- whatever size the bend was built at.
	span = stopAttachment.WorldPosition - startAttachment.WorldPosition

	local armIn = span:Dot(dirIn)
	local armOut = span:Dot(dirOut)

	-- Where the pipes either side of it have to end, both on the run's own line
	-- so neither of them comes in at a slant
	local inPoint = corner - dirIn * armIn
	local outPoint = corner + dirOut * armOut

	-- Slid onto the corner, its inlet its own arm's length back up the arriving
	-- run, which leaves the bend itself sitting in the turn
	model:PivotTo(model:GetPivot() + (inPoint - startAttachment.WorldPosition))

	-- Then centred across the turn. An attachment sitting a little off the middle
	-- of its face would otherwise carry the whole bend off to one side of the
	-- pipe, which is exactly what stops the two reading as one piece.
	local normal = dirIn:Cross(dirOut)

	if normal.Magnitude > 1e-3 then
		normal = normal.Unit

		local bounds = model:GetBoundingBox()
		local drift = (bounds.Position - corner):Dot(normal)

		if math.abs(drift) > 1e-4 then
			model:PivotTo(model:GetPivot() - normal * drift)
		end
	end

	model.Parent = parent

	return inPoint, outPoint, model
end

--[=[
	A fresh segment spanning `startPos` to `endPos`, or nil if it cannot be made.
]=]
local function AlignAndStretch(template: BasePart, startPos: Vector3, endPos: Vector3): BasePart?
	local segment = template:Clone()
	segment.Anchored = true
	segment.CanCollide = false
	segment.CanQuery = false
	segment.CanTouch = false

	if not StretchSegment(segment, startPos, endPos) then
		segment:Destroy()
		return nil
	end

	return segment
end

--[=[
	Where a hose meets its pipe.

	A hose used to be one part and is now a model of several, so the pipe leaves
	from that model's PrimaryPart -- the one piece of it the map has named as the
	hose proper. A plain part still answers for itself.

	A model with no PrimaryPart set falls back to its pivot, which is where it was
	built and near enough to be worth drawing rather than nothing at all.
]=]
local function hoseOrigin(hose: Instance): Vector3?
	if hose:IsA("BasePart") then
		return hose.Position
	end

	if hose:IsA("Model") then
		return if hose.PrimaryPart then hose.PrimaryPart.Position else hose:GetPivot().Position
	end

	return nil
end

--[=[
	The shortest sideways run that still has room for both its bends.

	The cross run -- along Z, between the trunk's bend and the drop's -- carries
	an arm of each bend at its two ends. Shorter than those two arms together and
	the bends sit on top of each other, which reads as a kink rather than a turn.

	Measured off the models rather than assumed, and the larger of the two hands,
	so it holds whichever pair a pipe ends up using. Worked out once.
]=]
local minCrossRun: number? = nil

local function crossRunNeeded(): number
	if minCrossRun then
		return minCrossRun
	end

	local function span(name: string): Vector3?
		local template = PetrolAssets:FindFirstChild(name)
		local start = template and template:FindFirstChild("Start", true)
		local stop = template and template:FindFirstChild("Stop", true)

		if not (start and stop and start:IsA("Attachment") and stop:IsA("Attachment")) then
			return nil
		end

		return stop.WorldPosition - start.WorldPosition
	end

	local needed = 0

	for _, side in { "Left", "Right" } do
		local flat = span("Connector" .. side)
		local down = span("Connector" .. side .. "Down")

		-- The flat bend's arm out along the cross run, and all of the drop bend's
		-- reach across before it turns down
		local flatArm = if flat then math.max(math.abs(flat.X), math.abs(flat.Z)) else 0
		local downArm = if down then Vector3.new(down.X, 0, down.Z).Magnitude else 0

		needed = math.max(needed, flatArm + downArm)
	end

	minCrossRun = needed
	return needed
end

--[=[
	Lays a pipe that has no room to cross over: one run out from the hose, one
	bend, straight down. Returns false, laying nothing, when the pocket is far
	enough off to either side for the usual run, cross, drop. What it lays goes
	on the end of `steps`, in the order the pipe runs (pipeAnimation).

	The run stays dead straight on the hose's own line, square with the hose and
	every other pipe. The little the pocket sits off that line is taken up by the
	drop instead: the bend is rolled about the run's own axis until its outlet
	points at the pocket. A pipe is round about its axis, so the roll leaves the
	joint with the run exactly as it was, and the drop -- the longest leg, and
	the one that ends down in the hole -- carries the lean.
]=]
local function layStraightRun(
	pipeClone: Model,
	trunk: BasePart,
	hosePos: Vector3,
	pocketPos: Vector3,
	steps: { any }
): boolean
	local needed = crossRunNeeded()
	local offX = pocketPos.X - hosePos.X
	local offZ = pocketPos.Z - hosePos.Z
	local nearX = math.abs(offX) < needed
	local nearZ = math.abs(offZ) < needed

	if not (nearX or nearZ) then
		return false
	end

	-- Right under the hose, near enough: one plain drop, from the hose into the
	-- pocket itself
	if nearX and nearZ then
		if StretchSegment(trunk, hosePos, pocketPos) then
			table.insert(steps, { run = trunk, from = hosePos, to = pocketPos })
		end
		return true
	end

	-- Out along whichever axis the pocket is actually off on, as far as the
	-- pocket is along it: the bend turns down on the hose's line, level with the
	-- pocket's centre
	local axis = if nearZ then Vector3.new(math.sign(offX), 0, 0) else Vector3.new(0, 0, math.sign(offZ))
	local column = hosePos + axis * (pocketPos - hosePos):Dot(axis)

	-- A pipe that never turns sideways takes the left-hand bend, as below
	local inPoint, outPoint, bend =
		placeConnector(pipeClone, "ConnectorLeftDown", column, axis, -Vector3.yAxis)

	-- Rolled about the run's axis, through the corner, from straight down to
	-- straight at the pocket. The pocket sits level with the corner along the
	-- axis, so the roll alone is enough to aim it.
	local toPocket = pocketPos - column

	if bend and inPoint and outPoint and toPocket.Magnitude > 1e-3 then
		local down = -Vector3.yAxis
		local aim = toPocket.Unit
		local angle = math.atan2(down:Cross(aim):Dot(axis), down:Dot(aim))
		local roll = CFrame.new(column) * CFrame.fromAxisAngle(axis, angle) * CFrame.new(-column)

		bend:PivotTo(roll * bend:GetPivot())
		inPoint = roll * inPoint
		outPoint = roll * outPoint
	end

	local trunkEnd = inPoint or column
	if StretchSegment(trunk, hosePos, trunkEnd) then
		table.insert(steps, { run = trunk, from = hosePos, to = trunkEnd })
	end
	if bend then
		table.insert(steps, { joint = bend, along = axis })
	end

	local dropStart = outPoint or column
	local drop = AlignAndStretch(PipeTemplate4, dropStart, pocketPos)
	if drop then
		-- A quarter turn about its own run -- the vertical, give or take the lean
		-- -- for how it is dressed. Turned about the line it runs along, so both
		-- ends stay exactly where they were.
		local runDir = (pocketPos - dropStart).Unit
		local centre = drop.Position
		drop.CFrame = CFrame.fromAxisAngle(runDir, math.rad(90)) * (drop.CFrame - centre) + centre

		drop.Parent = pipeClone
		table.insert(steps, { run = drop, from = dropStart, to = pocketPos })
	end

	return true
end

-- The drill's rate label ticking over: once every RATE_TICK seconds it swells
-- to RATE_POP_SCALE and settles back over RATE_POP_TIME, while a copy of it
-- rises RATE_FLOAT_RISE pixels and fades out over RATE_FLOAT_TIME
local RATE_TICK = 1
local RATE_POP_SCALE = 1.3
local RATE_POP_TIME = 0.3
local RATE_FLOAT_RISE = 40
local RATE_FLOAT_TIME = 0.8

--[=[
	Writes how much petrol is coming in, a second, on `billboard`'s label
	(Frame.TextLabel) -- `getRate()` -- and ticks it over once a second. Shown
	only while something is coming in: nothing drilling, or the tank full, and
	the billboard is off.

	Returns the function to call whenever the rate may have changed.
]=]
local function showDrillRate(billboard: BillboardGui, getRate: () -> number): () -> ()
	local frame = billboard:FindFirstChild("Frame")
	local label = frame and frame:FindFirstChild("TextLabel")

	if not label then
		warn("MiningController: the rate billboard has no Frame.TextLabel")
		return function() end
	end

	local function update()
		local rate = getRate()
		-- Whole numbers as they are, anything else to one decimal
		local shown = if rate == math.floor(rate) then tostring(rate) else ("%.1f"):format(rate)
		label.Text = "+" .. shown
		billboard.Enabled = rate > 0 and not isTankFull()
	end

	update()

	-- Once a second, as the petrol comes in: the label lifts off and floats up,
	-- fading as it goes, and only once it is gone does the next one pop back in
	-- where it started -- the way a gain is shown landing. Only while the drill
	-- actually gives something -- a rate of nothing has nothing to show.
	local scale = label:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	scale.Parent = label

	-- How the label is seen when it is showing, to bring it back to -- its
	-- UIStrokes as well, which keep a transparency of their own and do not
	-- follow the text's
	local textTransparency = label.TextTransparency
	local strokeTransparency = label.TextStrokeTransparency
	local uiStrokes = {}
	for _, child in label:GetChildren() do
		if child:IsA("UIStroke") then
			uiStrokes[child.Name] = child.Transparency
		end
	end

	-- Sets the UIStrokes in `target` (the label, or the copy of it) to `hidden`
	-- or back to how they were made
	local function setStrokes(target: Instance, hidden: boolean)
		for _, child in target:GetChildren() do
			if child:IsA("UIStroke") then
				child.Transparency = if hidden then 1 else (uiStrokes[child.Name] or 0)
			end
		end
	end

	-- The copy floats free only where nothing lays the label out: under a
	-- layout it would be slotted in beside the label instead of rising off it
	local parent = label.Parent
	local laidOut = parent and parent:FindFirstChildWhichIsA("UIGridStyleLayout") ~= nil

	local popInfo = TweenInfo.new(RATE_POP_TIME, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	local floatInfo = TweenInfo.new(RATE_FLOAT_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	-- Gone the moment the tank fills or the last pipe comes off, rather than
	-- at the next tick
	local connections = {
		workspace:GetAttributeChangedSignal("TankPetrol"):Connect(update),
		workspace:GetAttributeChangedSignal("TankCapacity"):Connect(update),
	}

	local running = true
	task.spawn(function()
		while running do
			task.wait(RATE_TICK)
			if not (running and label.Parent) then
				break
			end
			-- Nothing coming in, nothing to show
			if not billboard.Enabled then
				continue
			end

			local function popIn()
				scale.Scale = RATE_POP_SCALE
				TweenService:Create(scale, popInfo, { Scale = 1 }):Play()
			end

			if laidOut then
				-- Nothing can rise free under a layout: just the pop
				popIn()
				continue
			end

			local ghost = label:Clone()
			ghost.Name = "RateGain"
			local ghostScale = ghost:FindFirstChildOfClass("UIScale")
			if ghostScale then
				ghostScale.Scale = 1
			end
			ghost.TextTransparency = textTransparency
			ghost.TextStrokeTransparency = strokeTransparency
			setStrokes(ghost, false)
			ghost.ZIndex = label.ZIndex + 1
			ghost.Parent = parent

			-- The one left behind is out of sight while the rising one is seen
			label.TextTransparency = 1
			label.TextStrokeTransparency = 1
			setStrokes(label, true)

			TweenService:Create(ghost, floatInfo, {
				Position = label.Position + UDim2.fromOffset(0, -RATE_FLOAT_RISE),
				TextTransparency = 1,
				TextStrokeTransparency = 1,
			}):Play()
			-- Its outline fades with it
			for _, child in ghost:GetChildren() do
				if child:IsA("UIStroke") then
					TweenService:Create(child, floatInfo, { Transparency = 1 }):Play()
				end
			end
			task.delay(RATE_FLOAT_TIME, function()
				ghost:Destroy()
				-- Faded out: the next one pops in where it started
				if label.Parent then
					label.TextTransparency = textTransparency
					label.TextStrokeTransparency = strokeTransparency
					setStrokes(label, false)
					popIn()
				end
			end)
		end
	end)

	billboard.Destroying:Connect(function()
		running = false
		for _, connection in connections do
			connection:Disconnect()
		end
	end)

	return update
end

--[=[
	Where the pipes go: workspace.Misc.ThePipes, made if Misc has none yet.
	Straight into workspace, as they always were, when there is no Misc to put
	it in -- a map without one still draws its pipes.
]=]
local function pipesParent(): Instance
	local misc = workspace:FindFirstChild("Misc")
	if not misc then
		return workspace
	end

	local folder = misc:FindFirstChild("ThePipes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "ThePipes"
		folder.Parent = misc
	end

	return folder
end

--[=[
	Lays the pipe from hose `hose` to pocket `id`. `animate` builds it before
	the eyes (pipeAnimation) -- a hose being connected right now; one that was
	already connected, found on joining or as the pocket streams in, is simply
	there.
]=]
function MiningController:ConnectHose(hose, id, animate: boolean?)
	-- Already drawn: the reply, the event and the pocket's Hose attribute all
	-- say so, and only the first of them builds the pipe
	if self._hoseByPocket[id] ~= nil then
		return
	end

	-- What is laid, in the order the pipe runs from the hose, for the build
	local steps = {}

	local hosePart = hoseInstance(hose)
	local hosePos = hosePart and hoseOrigin(hosePart)

	if not hosePos then
		warn("MiningController: no hose found for", hose)
		return
	end

	-- The pipe meets the hose directly and runs straight out of it: no piece
	-- between the two (the PrincipalConnector and its ConnectorDown it once
	-- went up and over the hose machine by)
	local pipeStart = hosePos

	local pipeClone = Pipe:Clone()

	-- Seated by its Initial attachment: that is the end that meets the hose and
	-- the end the pipe is anchored by. The Hose attachment marks the other end --
	-- the one that travels out to the corner as the pipe is stretched -- and is
	-- where this run's bend goes.
	local initialMarker = pipeClone:FindFirstChild("Initial", true)
	local hoseMarker = pipeClone:FindFirstChild("Hose", true)

	if initialMarker then
		local delta = pipeStart - initialMarker.WorldPosition
		pipeClone:PivotTo(pipeClone:GetPivot() + delta)
	else
		pipeClone:PivotTo(CFrame.new(pipeStart))
	end
	local pipesFolder = pipesParent()
	pipeClone.Parent = pipesFolder

	local pocketModel = self._pocketModels[id]
	local trunk = pipeClone.PrimaryPart

	-- Too nearly in line to cross over: one run, one bend, one drop, laid in
	-- place of the three-leg run below
	if
		pocketModel
		and trunk
		and not layStraightRun(pipeClone, trunk, pipeStart, pocketModel:GetPivot().Position, steps)
	then
		local pocketPos = pocketModel:GetPivot().Position

		-- The run always begins at the hose itself, never at anything inside the
		-- pipe model. StretchSegment centres a part between the two ends it is
		-- given, so starting here pins the trunk's near end there and grows it
		-- out of the far side.
		local startPos = pipeStart

		-- Three straight legs, in this order: the trunk out along X to the
		-- pocket's column, a piece across on Z to sit directly over it, then one
		-- straight down to meet it.
		--
		-- The drop is last on purpose. The run stays at the hose's own height for
		-- as long as it takes to get above the pocket, and only then descends --
		-- so the vertical leg is always inside the hole it is serving rather than
		-- cutting down through whatever is between.
		--
		-- A nil segment just means that leg has zero length -- already aligned on
		-- that axis -- and the next leg continues from the same corner. A pocket
		-- directly below the hose is therefore one plain drop.
		local corner1 = Vector3.new(pocketPos.X, startPos.Y, startPos.Z)
		local corner2 = Vector3.new(corner1.X, corner1.Y, pocketPos.Z)

		-- Which way each run travels. A zero-length one means the pipe is already
		-- lined up on that axis, so there is no corner there to bend around.
		local dir1 = corner1 - startPos
		local dir2 = corner2 - corner1
		local dir3 = pocketPos - corner2

		-- Which hand the run turns at the first corner, and so which pair of bends
		-- this pipe uses: the drop takes the same side as the turn above it.
		--
		-- Read from the turn itself. A run heading one way and leaving another
		-- turns one of the two ways, and the sign of the cross product about the
		-- vertical says which. A pipe that never turns takes the left-hand pair.
		local side = "Left"
		if dir1.Magnitude > 1e-3 and dir2.Magnitude > 1e-3 then
			side = if dir1.Unit:Cross(dir2.Unit).Y < 0 then "Right" else "Left"
		end

		-- The first leg is the model's own trunk rather than a fresh part. Its
		-- Initial end is already sitting on the hose and stays there; the pipe
		-- grows from it out along X, so only the Hose end travels.
		--
		-- Both markers live on the part, so the stretch carries them to its two
		-- ends -- Initial back at the hose, Hose out at the far one -- facing the
		-- way they were built. The bend then goes on that Hose end, the point only,
		-- so it keeps the facing it was built with.
		-- Where the trunk was last laid to, for the build -- nil when it could not be
		local trunkTo: Vector3? = nil

		local function layTrunk(endPoint: Vector3)
			trunkTo = if StretchSegment(trunk, startPos, endPoint) then endPoint else nil

			if not (hoseMarker and dir1.Magnitude > 1e-3 and dir2.Magnitude > 1e-3) then
				return nil, nil
			end

			return placeConnectorAt(pipeClone, "Connector" .. side, hoseMarker.WorldCFrame, true)
		end

		local corner1Out, bend1 = layTrunk(corner1)

		-- That bend's Stop has to sit on the pocket's own column, since leg two
		-- runs from it straight at the pocket -- but the bend carries its Stop an
		-- arm's length past wherever the trunk ends, so stopping the trunk on the
		-- column overshoots it.
		--
		-- Measured along the trunk's own run and laid again with it pulled back by
		-- that much, the same way the drop's bend is squared up over the pocket
		-- below. One throwaway pass, and right whatever that bend's arms measure.
		if corner1Out then
			local along = dir1.Unit
			local drift = (corner1Out - corner1):Dot(along)

			if math.abs(drift) > 1e-3 then
				if bend1 then
					bend1:Destroy()
				end

				corner1Out, bend1 = layTrunk(corner1 - along * drift)
			end
		end

		-- Leg two starts where the bend's Stop sits and runs to the next corner.
		-- The point only: its facing is the run's own, since StretchSegment pins a
		-- part's Start to the near end of the span it is given, so the two meet
		-- there anyway without the pipe inheriting how that attachment is turned.
		-- Leg two, with the drop's bend standing on the end of it: the bend's Start
		-- goes on the pipe's own Stop, which the stretch has already pinned to the
		-- end of the run, so it sits there facing the way the pipe faces.
		-- Where leg two was last laid to, for the build
		local segment2To = corner2

		local function layToCorner(endPoint: Vector3)
			local segment = AlignAndStretch(PipeTemplate2, corner1Out or corner1, endPoint)

			if not segment then
				return nil, nil, nil
			end

			segment.Parent = pipeClone
			segment2To = endPoint

			local stop = segment:FindFirstChild("Stop")
			local turning = dir2.Magnitude > 1e-3 and dir3.Magnitude > 1e-3

			if not (turning and stop and stop:IsA("Attachment")) then
				return segment, nil, nil
			end

			-- The point only: this bend keeps its own facing rather than taking the
			-- pipe attachment's
			local bendStop, bend =
				placeConnectorAt(pipeClone, "Connector" .. side .. "Down", stop.WorldCFrame, true)

			return segment, bendStop, bend
		end

		-- corner2 is the column directly above the pocket, and the drop has to
		-- start there -- but the bend carries its own Stop an arm's length past
		-- wherever the pipe ends, so laying the pipe to the column overshoots it.
		--
		-- Laid once to see how far off it lands, then laid again with the pipe
		-- pulled back by that much. Measuring beats working it out from the model:
		-- it costs one throwaway pass per hose and it is right whatever the arms of
		-- that bend happen to be.
		local segment2, corner2Out, bend2 = layToCorner(corner2)

		if segment2 and corner2Out then
			-- Flat: only how far off the column it is matters, not how far it drops
			local drift = Vector3.new(corner2Out.X - corner2.X, 0, corner2Out.Z - corner2.Z)

			if drift.Magnitude > 1e-3 then
				segment2:Destroy()

				if bend2 then
					bend2:Destroy()
				end

				segment2, corner2Out, bend2 = layToCorner(corner2 - drift)
			end
		end

		-- The drop falls from the bend's own Stop, which the pass above has left
		-- hanging over the pocket, straight down into it. The point only: it takes
		-- its facing from the fall itself.
		--
		-- Its far end is not a corner -- there is no bend down there to meet -- so
		-- it runs the whole way into the pocket.
		local segment3 = AlignAndStretch(PipeTemplate3, corner2Out or corner2, pocketPos)

		if segment3 then
			-- Its Start opening put on the bend's Stop, the point only: the drop
			-- keeps the facing its own fall gives it rather than the attachment's.
			--
			-- The stretch already lands it there when the template's openings sit
			-- evenly on the part; this is what makes it so when they do not.
			local start3 = segment3:FindFirstChild("Start")

			if corner2Out and start3 and start3:IsA("Attachment") then
				segment3.CFrame = segment3.CFrame + (corner2Out - start3.WorldPosition)
			end

			segment3.Parent = pipeClone
		end

		-- The pieces as they finally stand, in the order the pipe runs: trunk,
		-- bend, across, bend, drop
		if trunkTo then
			table.insert(steps, { run = trunk, from = startPos, to = trunkTo })
		end
		if bend1 then
			table.insert(steps, { joint = bend1, along = dir1 })
		end
		if segment2 then
			table.insert(steps, { run = segment2, from = corner1Out or corner1, to = segment2To })
		end
		if bend2 then
			table.insert(steps, { joint = bend2, along = dir2 })
		end
		if segment3 then
			table.insert(steps, { run = segment3, from = corner2Out or corner2, to = pocketPos })
		end
	end

	-- Hooked up just now: built before the eyes
	if animate then
		pipeAnimation.build(steps, pipeClone)
	end

	self._pipes[hose] = pipeClone
	self._pipeSteps[hose] = steps
	self._hoseByPocket[id] = hose
	self._trover[id]:Add(pipeClone)
	self._connected[id] = true
	self:_refreshPocketPrompt(id)
	self.onPipesChanged:Fire(hose, pipeClone)
end

-- Shows the first `amount` numbered hoses of set `drill` and hides the rest,
-- on the hose machine for that many -- built again at once, without the
-- level-up, when it is another one's (the first count, or one going down)
function MiningController:_updateHoseVisibility(drill: number, amount: number)
	-- How many are showing, so an upgrade can tell which hoses it just unlocked
	self._hoseAmount[drill] = amount

	local set = hoseSet(drill)
	if set and builtTiers[drill] ~= hoseTier(amount) then
		task.spawn(self._buildHoseSet, self, drill, hoseTier(amount), amount)
		return
	end
	if set then
		showHoses(set, amount)
	end
end

--[=[
	Builds hose set `drill`'s machine for model `tier` on its marker, showing
	its first `shown` hoses, in place of the one standing there -- and returns
	it, or nil when there is no marker or model to build it from. Everything
	in it is anchored: it is placed by hand, and the hoses are moved as they
	arrive (playHoseUnlock).
]=]
function MiningController:_buildHoseSet(drill: number, tier: number, shown: number): Model?
	local marker = hoseMarkers[drill]
	local template = hosesTemplate(tier)
	if not (marker and template) then
		if not template then
			warn(("MiningController: no Model at ReplicatedStorage.Assets.%s.<n>.%s -- no hoses to stand")
				:format(HOSES_FOLDER, HOSES_MODEL))
		end
		return nil
	end

	local target = markerFrame(marker)
	-- The marker gone or replaced while that was waited on
	if not target or hoseMarkers[drill] ~= marker then
		return nil
	end

	local model = template:Clone()
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
		end
	end
	model:PivotTo(placeOnMarker(template, target))
	showHoses(model, shown)

	local previous = builtSets[drill]
	if previous and previous ~= model then
		previous:Destroy()
	end
	model.Parent = marker
	builtSets[drill] = model
	builtTiers[drill] = tier

	self.onHoseSetBuilt:Fire(drill, model)
	return model
end

-- The hoses of set `drill` past the first `before`, up to `amount`: the ones a
-- pipes upgrade has just put out
function MiningController:_newHoses(drill: number, before: number, amount: number): { PVInstance }
	local set = hoseSet(drill)
	local unlocked = {}
	for index = before + 1, amount do
		local hose = set and set:FindFirstChild(tostring(index))
		if hose and hose:IsA("PVInstance") then
			table.insert(unlocked, hose)
		end
	end
	return unlocked
end

--[=[
	Each of `unlocked` arrives with its animation (playHoseUnlock), the whole
	machine lit up while they do, so the upgrade reads as the set growing, and
	fading with it. Through walls: the hoses can be out of sight of the button.
	`onDone` once the last of them has settled.
]=]
function MiningController:_hosesArrive(drill: number, unlocked: { PVInstance }, onDone: () -> ())
	local set = hoseSet(drill)
	if #unlocked == 0 or not set then
		onDone()
		return
	end

	local unglow = upgradeEffects.glow(set, true)
	local remaining = #unlocked
	for _, hose in unlocked do
		playHoseUnlock(hose, function()
			remaining -= 1
			if remaining == 0 then
				unglow()
				onDone()
			end
		end)
	end
end

--[=[
	Takes the pipe off pocket `id`. `animate` takes it down before the eyes
	(pipeAnimation) -- on a copy, so the pipe itself still goes this instant
	and the hose is free at once; without it, it simply goes.
]=]
function MiningController:DisconnectHose(id, animate: boolean?)
	local hose = self._hoseByPocket[id]
	if not hose then
		return
	end
	self._hoseByPocket[id] = nil
	self._connected[id] = nil
	self:_refreshPocketPrompt(id)

	local steps = self._pipeSteps[hose]
	self._pipeSteps[hose] = nil
	if animate and steps and self._pipes[hose] then
		pipeAnimation.unbuild(steps, self._pipes[hose])
	end

	if self._pipes[hose] then
		self._pipes[hose]:Destroy()
		self._pipes[hose] = nil
		self.onPipesChanged:Fire(hose, nil)
	end
end

--[=[
	Takes the hose off pocket `id`: asks the server, and on a yes takes the
	pipe down and switches the pocket's Connect prompt back on. The hose's
	Disconnect prompt's: the pocket's own prompt only ever connects.
]=]
function MiningController:_refreshPocketPrompt(id)
	local refresh = self._pocketPromptRefresh[id]
	if refresh then
		refresh()
	end
end

function MiningController:RequestDisconnect(id)
	-- Its sound on the press rather than on the server's answer, a round trip
	-- on: the prompt only offers this with a hose on the pocket
	shared("SoundController"):Play("PipeDisconnect", nil, { gap = 0.3 })
	disconnectPipe
		:Request(id)
		:andThen(function(success)
			if success then
				notifyAlert("Pipe disconnected!", false)
				self:DisconnectHose(id, true)
			else
				notifyError("There is no hose on this pocket to take off!")
			end
		end)
		:catch(function(err)
			warn("Request failed:", err)
		end)
end

-- The pocket hose number `hose` is connected to, if any
function MiningController:_pocketOnHose(hose): string?
	for id, connectedHose in self._hoseByPocket do
		if tostring(connectedHose) == tostring(hose) then
			return id
		end
	end
	return nil
end

--[=[
	A Disconnect prompt on each numbered hose of every drill's set, there only
	while that hose runs to a pocket: the one way a hose is taken off, from its
	own end -- the pocket's prompt only connects. Each hose is its own target
	for the look highlight, rather than the whole set.
]=]
function MiningController:_watchHoses()
	-- [hose key] = its prompt
	local prompts = {}

	local function refresh()
		for key, prompt in prompts do
			local connected = self:_pocketOnHose(key) ~= nil
			if prompt.Enabled ~= connected then
				prompt.Enabled = connected
			end
		end
	end

	local function addPrompt(drill: number, hose: Instance)
		local index = tonumber(hose.Name)
		local key = index and (drill .. ":" .. index)
		if not key or prompts[key] then
			return
		end

		local part = if hose:IsA("BasePart")
			then hose
			else (hose :: any).PrimaryPart or hose:FindFirstChildWhichIsA("BasePart", true)
		if not part then
			-- Its parts have not reached this client yet (streamed in later):
			-- try again the moment the first one does
			local waiting
			waiting = hose.DescendantAdded:Connect(function(descendant)
				if descendant:IsA("BasePart") then
					waiting:Disconnect()
					addPrompt(drill, hose)
				end
			end)
			return
		end

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "DisconnectPrompt"
		prompt.ActionText = "Disconnect"
		prompt.ObjectText = ("Hose %d"):format(index)
		prompt.RequiresLineOfSight = false
		prompt.Enabled = false
		-- Usable with a bomb in hand, the way a pocket's prompt is
		prompt:SetAttribute("UsableWithBomb", true)
		PromptSetup.apply(prompt)

		-- The ray has to land on this hose, and this hose is what is outlined
		local hitTarget = Instance.new("ObjectValue")
		hitTarget.Name = "HitTarget"
		hitTarget.Value = hose
		hitTarget.Parent = prompt

		prompt.Triggered:Connect(function()
			local id = self:_pocketOnHose(key)
			if id then
				self:RequestDisconnect(id)
			end
		end)

		prompt.Parent = part
		prompts[key] = prompt
		refresh()
	end

	for drill = 1, HOSE_SETS do
		self:_onHoseSet(drill, function(set)
			-- The last machine's prompts went with it
			local prefix = drill .. ":"
			for key, prompt in prompts do
				if key:sub(1, #prefix) == prefix and not prompt:IsDescendantOf(set) then
					prompt:Destroy()
					prompts[key] = nil
				end
			end
			for _, hose in set:GetChildren() do
				addPrompt(drill, hose)
			end
			set.ChildAdded:Connect(function(hose)
				addPrompt(drill, hose)
			end)
		end)
	end

	-- A hose connected or taken off, from either end
	self.onPipesChanged:Connect(refresh)
end

--[=[
	Calls `callback(set)` with drill `drill`'s set of hoses now if it is
	standing, and again with every machine built for it after -- the marker
	streaming in, or an upgrade swapping it for the next
]=]
function MiningController:_onHoseSet(drill: number, callback: (Instance) -> ())
	local set = hoseSet(drill)
	if set then
		task.spawn(callback, set)
	end

	self.onHoseSetBuilt:Connect(function(builtDrill, built)
		if builtDrill == drill then
			callback(built)
		end
	end)
end

--[=[
	The hose machine on its marker (tagged Hoses), for as long as the marker is
	in the world: built for the hoses out as it arrives, and gone with it.
]=]
function MiningController:_observeHoseMarker()
	local drill = 1
	Observers.observeTag(HOSES_TAG, function(marker)
		hoseMarkers[drill] = marker
		local amount = self._hoseAmount[drill] or tonumber(workspace:GetAttribute("NumberOfPipes" .. drill)) or 0
		task.spawn(self._buildHoseSet, self, drill, hoseTier(amount), amount)

		return function()
			if hoseMarkers[drill] ~= marker then
				return
			end
			hoseMarkers[drill] = nil
			builtTiers[drill] = nil
			if builtSets[drill] then
				builtSets[drill]:Destroy()
				builtSets[drill] = nil
			end
		end
	end, { workspace })
end

function MiningController:onInit()
	Observers.observeCharacter(function(player, character)
		if player == LocalPlayer then
			--player.CameraMaxZoomDistance = 0.5
			self._character = character
		end
	end)

	Observers.observeTag("PetrolPocket", function(model)
		local id = model.Name
		self._trover[id] = Trove.new()
		self._pocketModels[id] = model

		local ProximityPrompt = Instance.new("ProximityPrompt",model.PrimaryPart)
		-- Looked at and away from with a whoosh (PromptHighlightController)
		ProximityPrompt:SetAttribute("ProximitySounds", true)
		-- No line of sight asked of Roblox: it runs to the pocket's middle,
		-- buried behind rock from most places even where its face is bared.
		-- The rock in front of it is looked for along the dot instead
		-- (PromptHighlightController's pocketInView).
		ProximityPrompt.RequiresLineOfSight = false
		-- And shown from as far off its middle as its corners stand, so it is
		-- there wherever the look reaches its face from -- a big pocket's middle
		-- is far behind it (PromptSetup's ProximityAdder, on the prompt)
		ProximityPrompt:SetAttribute("ProximityAdder", model:GetExtentsSize().Magnitude / 2)
		-- Connected by the click itself, no hold -- a finger's by a tap -- with
		-- the hands empty too, not only with the bomb in them (the user, 12-10:
		-- "petrol pockets should be one tap to connect even if you have nothing
		-- equipped"; PromptHighlightController's PressOnClick)
		ProximityPrompt:SetAttribute("PressOnClick", true)
		PromptSetup.apply(ProximityPrompt)

		-- What pressing it does: hook a hose up -- and that only. Taking one off
		-- is the hose's own Disconnect (the user, 11-21: "disconnect petrol
		-- pocket should be done only from the hose, not from the petrol
		-- pocket"), so a pocket with a hose on is switched off: nothing there
		-- to look at, hold or outline, and a bomb thrown past it flies on.
		-- Kept where the hose's Disconnect can reach it.
		local function refreshPrompt()
			ProximityPrompt.ActionText = "Connect"
			ProximityPrompt.Enabled = not self._connected[id]
		end
		self._pocketPromptRefresh[id] = refreshPrompt
		refreshPrompt()

		-- Which hose is on it, as the server has it: the same for every
		-- player, and already there for one who joins after it was connected.
		-- Built before the eyes only when it changes (`live`): one already on
		-- the pocket as it is first seen is simply there.
		local function syncHose(live: boolean)
			local hose = model:GetAttribute("Hose")
			if hose ~= nil then
				self:ConnectHose(hose, id, live)
			else
				self:DisconnectHose(id, live)
			end
		end
		self._trover[id]:Connect(model:GetAttributeChangedSignal("Hose"), function()
			syncHose(true)
		end)
		task.defer(syncHose, false)

		self._trover[id]:Add(model)

		self._trover[id]:Connect(ProximityPrompt.Triggered, function()
			-- Already on a hose: off at the hose, never here (refreshPrompt)
			if self._connected[id] then
				return
			end
			connectPipe
				:Request(id)
				:andThen(function(hose)
					if hose then
						-- Silent: the pipe sounds itself as it builds and slams
						-- home (pipeAnimation)
						notifyAlert("Pipe connected!", false)
						self:ConnectHose(hose, id, true)
					else
						notifyError("No free hose left! Buy more pipes or disconnect one.")
					end
				end)
				:catch(function(err)
					warn("Request failed:", err)
				end)
		end)

		return function()
			-- Gone (drained dry): its hose is free again, and says so
			if self._hoseByPocket[id] ~= nil then
				notifyAlert("An oil pocket ran dry! Its hose is free again.", "UIWarning")
			end
			-- Its pipe reeled back in out of the hole it leaves
			self:DisconnectHose(id, true)
			if self._trover[id] then
				self._trover[id]:Destroy()
			end
			self._connected[id] = nil
			self._pocketPromptRefresh[id] = nil
			self._pocketModels[id] = nil
		end
	end)
end

--[=[
	One billboard for all the hoses, on the part named Teava inside the hose
	set: +x, x being what every working pipe brings in a second together -- the
	drill power (DrillPower) for each connected pipe, with the placed totems'
	Petrol percent on top, as the server adds it. Shown only while drilling.

	Teava's own BillboardGui if it has one, else a copy of the one on
	Assets.Petrol.PrincipalConnector. Shown at the Attachment inside Teava, or
	at Teava itself when it has none.
]=]
function MiningController:_showHosesRate()
	local function getRate(): number
		local pipes = 0
		for _ in self._pipes do
			pipes += 1
		end
		local power = tonumber(workspace:GetAttribute("DrillPower")) or 0
		local bonus = tonumber(workspace:GetAttribute("TotemPetrol")) or 0
		return pipes * power * (1 + bonus / 100)
	end

	local function attach(teava: Instance)
		local billboard = teava:FindFirstChildOfClass("BillboardGui")
		if not billboard then
			local template = PetrolAssets:FindFirstChild("PrincipalConnector")
			local primary = template and (template :: any).PrimaryPart
			local source = primary and primary:FindFirstChild("BillboardGui")
			if not source then
				warn("MiningController: no BillboardGui on Teava or on Assets.Petrol.PrincipalConnector's PrimaryPart")
				return
			end
			billboard = source:Clone()
			billboard.Parent = teava
		end
		local attachment = teava:FindFirstChildWhichIsA("Attachment", true)
		if attachment then
			billboard.Adornee = attachment
		end

		-- The oil's own gold, in the lobby's type (UiWorld): before showDrillRate
		-- takes the label's look to come back to
		local rateFrame = billboard:FindFirstChild("Frame")
		local rateLabel = rateFrame and rateFrame:FindFirstChild("TextLabel")
		if rateLabel and rateLabel:IsA("TextLabel") then
			shared("UiWorld").dressFloat(rateLabel, Color3.fromRGB(255, 214, 120))
		end
		local update = showDrillRate(billboard, getRate)
		local connections = {
			self.onPipesChanged:Connect(update),
			workspace:GetAttributeChangedSignal("DrillPower"):Connect(update),
			workspace:GetAttributeChangedSignal("TotemPetrol"):Connect(update),
		}
		billboard.Destroying:Connect(function()
			for _, connection in connections do
				connection:Disconnect()
			end
		end)
	end

	self:_onHoseSet(1, function(set)
		local teava = set:FindFirstChild("Teava", true)
		if teava then
			attach(teava)
			return
		end
		-- Not streamed in with the rest of the set yet
		local waiting
		waiting = set.DescendantAdded:Connect(function(descendant)
			if descendant.Name == "Teava" then
				waiting:Disconnect()
				attach(descendant)
			end
		end)
	end)
end

--[=[
	Whether this player is in the mine, kept in _inMine by QuickZone: a box over
	the inside of the pit -- not its walls, whose tops are the rim of the ground
	around it -- from the bottom of its floor up to
	MINE_HEADROOM studs over the top of its first layer. Measured off
	ReplicatedStorage.MineState -- what the mine itself is built from
	(MineController) -- and measured again whenever the server puts out a new
	one.
]=]
function MiningController:_watchMineZone()
	self._inMine = false
	local observer = QuickZone.Observer.new({
		groups = { QuickZone.Group.localPlayer() },
		zones = {},
	})
	observer:onLocalPlayerEnter(function()
		self._inMine = true
	end)
	observer:onLocalPlayerExit(function()
		self._inMine = false
	end)

	local zone = nil
	local function build(state: Instance)
		local top = state:GetAttribute("TopStartPos")
		local sizeX, sizeZ = state:GetAttribute("SizeX"), state:GetAttribute("SizeZ")
		if typeof(top) ~= "Vector3" or type(sizeX) ~= "number" or type(sizeZ) ~= "number" then
			warn("MiningController: MineState has no TopStartPos, SizeX and SizeZ -- Go To Base works nowhere")
			return
		end

		-- Every layer down from the top, and the floor under them -- waited for,
		-- as MineController does, so the zone is never short of the bottom
		local depth = tonumber(state:GetAttribute("BottomBlockThickness")) or 0
		local layers = state:WaitForChild("Layers", 10)
		if layers then
			for _, layer in layers:GetChildren() do
				depth += tonumber(layer:GetAttribute("ThicknessY")) or 0
			end
		end
		local yTop, yBottom = top.Y + MINE_HEADROOM, top.Y - depth

		if zone then
			observer:detach(zone)
			zone:destroy()
		end
		self._inMine = false
		zone = QuickZone.Zone.new({
			cframe = CFrame.new(top.X, (yTop + yBottom) / 2, top.Z),
			size = Vector3.new(sizeX, yTop - yBottom, sizeZ),
			shape = "Block",
		})
		observer:attach(zone)
	end

	local state = ReplicatedStorage:FindFirstChild("MineState")
	if state then
		task.spawn(build, state)
	end
	ReplicatedStorage.ChildAdded:Connect(function(child)
		if child.Name == "MineState" then
			build(child)
		end
	end)
end

-- One wiggle of the To Base button, unless one of its own is still going:
-- tipped one way, then the other, the last swings dying away, level again at
-- the end (NUDGE_*) -- the Cutscene place's (its DayNightController's), word
-- for word. Its Cap and Base turn, not the button itself: the button stands
-- in the column's list, and what a UIListLayout places is drawn level
-- whatever its own Rotation. The Base, under the Cap, is carried round the
-- button's middle as it turns, so the two stay one piece; the Cap's own
-- middle is near enough the button's that it only turns (its Position is the
-- press spring's: UiButton).
local nudging: { [GuiObject]: boolean } = {}
local function nudge(button: GuiObject)
	local cap = button:FindFirstChild("Cap") :: GuiObject?
	local base = button:FindFirstChild("Base") :: GuiObject?
	if nudging[button] or not cap then
		return
	end
	nudging[button] = true
	-- The Base's middle from the button's, in pixels, and how far it has been
	-- moved for the turn so far: added to its Position and taken off again,
	-- so a change made to it meanwhile is kept -- in whole pixels, as a
	-- UDim2's offset holds no fractions: steps rounded one at a time left the
	-- Base 5 pixels astray after a wiggle
	local fromMiddle = Vector2.zero
	if base then
		fromMiddle = (base.AbsolutePosition + base.AbsoluteSize / 2)
			- (button.AbsolutePosition + button.AbsoluteSize / 2)
	end
	local moved = Vector2.zero
	local function turn(degrees: number)
		cap.Rotation = degrees
		if base then
			base.Rotation = degrees
			local angle = math.rad(degrees)
			local cos, sin = math.cos(angle), math.sin(angle)
			local turned = Vector2.new(fromMiddle.X * cos - fromMiddle.Y * sin, fromMiddle.X * sin + fromMiddle.Y * cos)
			local shift = turned - fromMiddle
			local want = Vector2.new(math.round(shift.X), math.round(shift.Y))
			local step = want - moved
			base.Position += UDim2.fromOffset(step.X, step.Y)
			moved = want
		end
	end
	local angle = Instance.new("NumberValue")
	angle.Changed:Connect(turn)
	task.spawn(function()
		local swings = math.max(2, math.round(NUDGE_LENGTH / NUDGE_SWING))
		for index = 1, swings do
			-- Full swings, then the last four dying away to level
			local share = math.min(1, (swings - index) / 4)
			local side = if index % 2 == 1 then 1 else -1
			local swing = TweenService:Create(
				angle,
				TweenInfo.new(NUDGE_SWING, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
				{ Value = NUDGE_DEGREES * share * side }
			)
			swing:Play()
			swing.Completed:Wait()
		end
		angle:Destroy()
		turn(0)
		nudging[button] = nil
	end)
end

-- At or under this a UIScale has the piece shrunk away to nothing
local SHRUNK = 0.05

-- Whether `object` is on the screen: it and everything it is in shown, none
-- of it shrunk away (SHRUNK), in a ScreenGui that is on
local function onScreen(object: GuiObject): boolean
	local at: Instance? = object
	while at and not at:IsA("ScreenGui") do
		if at:IsA("GuiObject") then
			if not at.Visible then
				return false
			end
			local scale = at:FindFirstChildOfClass("UIScale")
			if scale and scale.Scale <= SHRUNK then
				return false
			end
		end
		at = at.Parent
	end
	if not (at and at:IsA("ScreenGui") and at.Enabled) then
		return false
	end
	local scale = at:FindFirstChildOfClass("UIScale")
	return not (scale and scale.Scale <= SHRUNK)
end

--[=[
	The To Base button's wiggles (nudge), as the Cutscene place has them (its
	DayNightController's _watchWiggles), but every BASE_NUDGE_EVERY seconds,
	and only till the player first goes home with it -- the button or its X
	key, goToBase -- then never again this match (the user, 12-09: "bring from
	cutscene, the wiggling of the Back to base button, but do it each 15
	seconds instead of 10 seconds. I want only the back to base button (stop
	the wiggling for all the rest of the match if the player pressed it
	once)"). Its clock runs while the button is on the screen -- down in the
	mine -- with the player alive, and goes back to the start whenever it is
	not, so the first wiggle comes NUDGE_FIRST seconds after the button does.
]=]
function MiningController:_watchBaseWiggle(button: GuiObject)
	local start = BASE_NUDGE_EVERY - NUDGE_FIRST
	local shown = start
	while true do
		local step = task.wait(1)
		if self._wentHome then
			return
		end
		if not isLocalPlayerDead() and onScreen(button) then
			shown += step
			if shown >= BASE_NUDGE_EVERY then
				shown = 0
				nudge(button)
			end
		else
			shown = start
		end
	end
end

function MiningController:onStart()
	self:_watchHoses()
	self:_showHosesRate()
	local trove = Trove.new()
	local baseAction = nil

	-- In the mine, or up to MINE_HEADROOM over it (_watchMineZone)
	self:_watchMineZone()
	local function inMine(): boolean
		local char = self._character
		return self._inMine == true and char ~= nil and char.Parent ~= nil
	end

	-- Back up to a random spot on the spawn
	local function goToBase()
		local char = self._character
		if not char or not inMine() then
			return
		end
		-- Used: the button wiggles no more this match (_watchBaseWiggle)
		self._wentHome = true
		local SpawnLocation = findSpawn()
		if not SpawnLocation then
			warn("MiningController: no SpawnLocation in the workspace -- Go To Base has nowhere to go")
			return
		end
		local halfX = SpawnLocation.Size.X / 2
		local halfZ = SpawnLocation.Size.Z / 2
		local x = SpawnLocation.Position.X + RNG:NextNumber(-halfX, halfX)
		local z = SpawnLocation.Position.Z + RNG:NextNumber(-halfZ, halfZ)
		local y = SpawnLocation.Position.Y + SpawnLocation.Size.Y / 2 + 3
		char:PivotTo(CFrame.new(x, y, z))
	end

	-- The button, among the X key's actions under the world bar (GameHud):
	-- the way home, in a deep forest green (Forest), with the key on it
	baseAction = GameHud.get().World.addAction("GoToBase", {
		style = "Forest",
		text = BASE_BUTTON_TEXT,
		glyph = "g_home",
		key = "X",
		order = 2,
		onClick = goToBase,
	})

	-- The X key is the button, while it is showing. Not while carrying: there X
	-- drops what is in hand. Not while typing in chat or a text box.
	trove:Connect(UserInputService.InputBegan, function(input, processed)
		if processed or input.KeyCode ~= Enum.KeyCode.X then
			return
		end
		-- Nothing from the respawn screen
		if isLocalPlayerDead() then
			return
		end
		if LocalPlayer:GetAttribute("Carry") or LocalPlayer:GetAttribute("Defence") then
			return
		end
		if baseAction.Button.Visible then
			baseAction.Press()
		end
		goToBase()
	end)

	task.spawn(function()
		while true do
			if self._character then
				baseAction.setVisible(inMine())
			end
			task.wait(0.5)
		end
	end)

	-- And it wiggles while it shows, till first used (_watchBaseWiggle)
	task.spawn(self._watchBaseWiggle, self, baseAction.Button)

	replicatedConnectPipe:On(function(hose, id)
		self:ConnectHose(hose, id, true)
	end)
	replicatedDisconnectPipe:On(function(id)
		self:DisconnectHose(id, true)
	end)

	-- The hoses as the server has them: NumberOfPipes1. Followed as it changes
	-- for the first count or anything going down; a pipes upgrade is the
	-- event's below, which animates the new hose in.
	for drill = 1, HOSE_SETS do
		local attribute = "NumberOfPipes" .. drill
		local function sync()
			local amount = tonumber(workspace:GetAttribute(attribute)) or 0
			local shown = self._hoseAmount[drill]
			if shown == nil or shown == 0 or amount < shown then
				self:_updateHoseVisibility(drill, amount)
			end
		end
		workspace:GetAttributeChangedSignal(attribute):Connect(sync)
		sync()
	end

	-- A pipe the server already has on a pocket, that could not be laid while
	-- there was no machine standing to lay it from: laid the moment there is
	self:_onHoseSet(1, function()
		for id, model in self._pocketModels do
			local hose = model:GetAttribute("Hose")
			if hose ~= nil and self._hoseByPocket[id] == nil then
				self:ConnectHose(hose, id, false)
			end
		end
	end)

	-- The machine itself, on its marker, for the count above
	self:_observeHoseMarker()

	increasePipeLevel:On(function(drill, level)
		drill = tonumber(drill)
		if not drill then
			return
		end

		local before = self._hoseAmount[drill] or 0
		local amount = (PipesConfig.Capacity[level] and PipesConfig.Capacity[level].amount) or PipesConfig.Init
		local old = hoseSet(drill)
		local tier = hoseTier(amount)

		-- Into the next four: the machine for them swapped in with the tycoon's
		-- level-up, still showing only the hoses there were, and the new ones
		-- arriving on it once it has landed. Not spun: pipes are hooked to it.
		-- The Pipes button stays grey through all of it.
		if old and builtTiers[drill] ~= tier then
			self._hoseAmount[drill] = amount
			local release = UpgradeLock.hold("UpgradePipes" .. drill)
			self.onPipesUpgrading:Fire(drill, true)

			playUpgradeSwap(old, function()
				return self:_buildHoseSet(drill, tier, before)
			end, { level = tier, spin = false }, function()
				self:_updateHoseVisibility(drill, amount)
				self:_hosesArrive(drill, self:_newHoses(drill, before, amount), function()
					self.onPipesUpgrading:Fire(drill, false)
					release()
				end)
			end)
			return
		end

		self:_updateHoseVisibility(drill, amount)

		-- Each hose this upgrade unlocked arrives with an animation. The Pipes
		-- button stays grey until the last of them has settled, the same way the
		-- tycoon's other upgrades hold theirs.
		local unlocked = self:_newHoses(drill, before, amount)
		if #unlocked == 0 then
			return
		end

		local release = UpgradeLock.hold("UpgradePipes" .. drill)
		self.onPipesUpgrading:Fire(drill, true)
		self:_hosesArrive(drill, unlocked, function()
			-- Before the release, so the button is already in its new spot
			-- when it lights back up
			self.onPipesUpgrading:Fire(drill, false)
			release()
		end)
	end)
end

return MiningController
