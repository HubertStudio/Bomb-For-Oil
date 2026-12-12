--!nonstrict

--[=[
	Everything still to be unlocked -- every defence's stand and the grinding
	machine -- shown on its own spot the whole time, as a still, see-through
	copy of its level-1 building (TycoonShowcase.Ghost): what the spot is for,
	before it is bought (the user, 11-29: "now all the unlocked tycoon models
	(defences and grinding machine) should be visible on their place, with a
	specific transparency but no animation").

	Per spot in the map (the tag its controller builds it on), for as long as
	the spot is in the world: there while its level (the workspace attribute
	the server publishes) is 0, gone the moment it is bought -- its own
	controller builds the real one there then -- and back should it ever be 0
	again. Kept in a folder of this client's own, not inside the spot: the
	building's controller looks inside the spot for what it builds.

	A defence's has its name over it, as the bought stands do (standLabel;
	the user, 12-03: "locked defences should also have this billboard"), and
	floats FLOAT over its spot, turning slowly round (the user, 12-04: "the
	locked defence should float like 1 studs higher and rotate slowly on Y
	axis"); the grinding machine's stays still.

	A defence's "light" beams (LIGHT_BEAM) are off while it is locked and on
	once it is bought: every one anywhere in its spot -- its TopLighting's,
	the spot's other parts', and the bought stand's, built inside it -- and
	every one on its ghost. The spot's own parts all stay (TopLighting was
	taken out on a buy until the user, 12-04: "remove teh previous deletion
	of the top light": its beam is the light that comes on).
]=]

local RunService = game:GetService("RunService")

local TycoonShowcase = shared("TycoonShowcase")
local Observers = shared("Observers")
local Profiler = shared("Profiler")
local standLabel = shared("standLabel")

local FOLDER_NAME = "UnlockGhosts"

-- Studs a locked defence's ghost floats over its spot (1 first; then the
-- user, 12-04: "rise the locked floating defence 1 more stud", and "put the
-- locked floating defences 3 studs higher" -- 3 over the spot: 3 more, the
-- mortar's top would reach its name on the highest spot, 0.9 under the row
-- at 3)
local FLOAT = 3

--[=[
	A defence's beams of this name, under an Attachment somewhere in its spot
	or its stand: off while the defence is locked, on once it is bought (the
	user, 12-04: "You have a Beam called light in there under some
	attachment, find recursively. What you have to do is to disabel the beam
	if the defence is locked and enabled it if the defence is unlocked").
	Looked for anywhere in the spot, as it is now and as anything comes into
	it -- streamed in late, or the stand built there on a buy or level-up.
]=]
local LIGHT_BEAM = "light"
-- How fast it turns, per second: the showcases' own slow turn
-- (TycoonShowcase SPIN_SPEED)
local SPIN_SPEED = math.rad(20)
--[=[
	How much of the turning is kept up, as the showcases' is: on screen and
	within SPIN_NEAR studs of the camera, every frame; out to SPIN_FAR,
	SPIN_FAR_RATE times a second; further off or out of view, not at all
	until it is in view again -- it is turned to where it would be by then.
	SPIN_VIEW_MARGIN is added to the view on every side, so one turns a
	little before it comes into view.
]=]
local SPIN_NEAR = 60
local SPIN_FAR = 150
local SPIN_FAR_RATE = 15
local SPIN_VIEW_MARGIN = math.rad(10)

local folder: Folder? = nil

--[=[
	A turning ghost: every part of it, where each sits from the middle of
	its box, and the upright line through that middle it turns about -- the
	middle its name hangs over (standLabel), so the name stays still over
	it. From when it began turning, so it starts as it stands.
]=]
type Spinner = {
	centre: Vector3,
	parts: { BasePart },
	offsets: { CFrame },
	startedAt: number,
	spunAt: number,
}
local spinners: { [Model]: Spinner } = {}
local spinConnection: RBXScriptConnection? = nil
-- Every part moved this frame, and where to: one BulkMoveTo for them all
local moveParts: { BasePart } = {}
local moveFrames: { CFrame } = {}

local function step()
	local now = os.clock()
	table.clear(moveParts)
	table.clear(moveFrames)

	-- In view: in front of the camera and inside its view to the corners,
	-- with SPIN_VIEW_MARGIN, as a cosine (no square roots)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local cameraPos, cameraLook = camera.CFrame.Position, camera.CFrame.LookVector
	local viewport = camera.ViewportSize
	local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
	local tanV = math.tan(math.rad(camera.FieldOfView) / 2)
	local tanH = tanV * aspect
	local half = math.atan(math.sqrt(tanV * tanV + tanH * tanH)) + SPIN_VIEW_MARGIN
	local viewCosSq = if half < math.pi / 2 then math.cos(half) ^ 2 else 0

	for _, spinner in spinners do
		local toCentre = spinner.centre - cameraPos
		local distSq = toCentre:Dot(toCentre)
		if distSq > SPIN_FAR * SPIN_FAR then
			continue
		end
		if viewCosSq > 0 then
			local along = toCentre:Dot(cameraLook)
			if along <= 0 or along * along < viewCosSq * distSq then
				continue
			end
		end
		if distSq > SPIN_NEAR * SPIN_NEAR and now - spinner.spunAt < 1 / SPIN_FAR_RATE then
			continue
		end
		spinner.spunAt = now

		local angle = ((now - spinner.startedAt) * SPIN_SPEED) % (math.pi * 2)
		local frame = CFrame.new(spinner.centre) * CFrame.Angles(0, angle, 0)
		for index, part in spinner.parts do
			table.insert(moveParts, part)
			table.insert(moveFrames, frame * spinner.offsets[index])
		end
	end

	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function stopSpinning(model: Model)
	spinners[model] = nil
	if not next(spinners) and spinConnection then
		spinConnection:Disconnect()
		spinConnection = nil
	end
end

-- `model` turning slowly round from now, until it is destroyed
local function startSpinning(model: Model)
	local centre = model:GetBoundingBox().Position
	local around = CFrame.new(centre)
	local parts, offsets = {}, {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
			table.insert(offsets, around:ToObjectSpace(descendant.CFrame))
		end
	end
	spinners[model] = {
		centre = centre,
		parts = parts,
		offsets = offsets,
		startedAt = os.clock(),
		spunAt = -math.huge,
	}
	model.Destroying:Connect(function()
		stopSpinning(model)
	end)
	if not spinConnection then
		spinConnection = RunService.Heartbeat:Connect(Profiler.wrap("Tycoon.UnlockGhosts", step))
	end
end

-- Where the ghosts stand: this client's own folder in the world
local function ghosts(): Folder
	if folder and folder.Parent then
		return folder
	end
	local made = Instance.new("Folder")
	made.Name = FOLDER_NAME
	made.Parent = workspace
	folder = made
	return made
end

-- One of a defence's "light" beams (LIGHT_BEAM)
local function isLightBeam(instance: Instance): boolean
	return instance.Name == LIGHT_BEAM and instance:IsA("Beam")
end

-- Every "light" beam anywhere in `root`, on or off
local function setLightBeams(root: Instance, on: boolean)
	for _, descendant in root:GetDescendants() do
		if isLightBeam(descendant) then
			descendant.Enabled = on
		end
	end
end

local UnlockGhostController = {}

function UnlockGhostController:onStart()
	for buttonName, tag in TycoonShowcase.Unlockables() do
		local attribute = TycoonShowcase.LevelAttribute(buttonName)
		-- A defence's spot (it has a name over it): its "light" beams follow
		-- whether it is bought (LIGHT_BEAM); the grinding machine's are left be
		local isDefence = standLabel.forButton(buttonName) ~= nil
		Observers.observeTag(tag, function(marker: Instance)
			local ghost: Model? = nil
			local alive = true
			-- Building one: the asset may still be on its way (Ghost waits)
			local building = false

			local function refresh()
				if not alive then
					return
				end
				local locked = (TycoonShowcase.CurrentLevel(buttonName) or 0) < 1
				if isDefence then
					setLightBeams(marker, not locked)
				end
				if not locked then
					if ghost then
						ghost:Destroy()
						ghost = nil
					end
					return
				end
				if ghost or building then
					return
				end
				building = true
				task.spawn(function()
					local made = TycoonShowcase.Ghost(buttonName, marker)
					building = false
					-- Bought, or the spot gone, while it was being made
					local stillLocked = (TycoonShowcase.CurrentLevel(buttonName) or 0) < 1
					if not (made and alive and stillLocked and marker.Parent) then
						if made then
							made:Destroy()
						end
						return
					end
					-- A defence's: floated up before it is seen, and before its
					-- name is measured over it
					local title = standLabel.forButton(buttonName)
					if title then
						made:PivotTo(made:GetPivot() + Vector3.new(0, FLOAT, 0))
						-- Only ever there while it is locked: its lights off
						setLightBeams(made, false)
					end
					made.Parent = ghosts()
					ghost = made
					-- Named as the bought one is; the label goes with the ghost
					if title then
						standLabel.attach(made, title)
						startSpinning(made)
					end
				end)
			end

			local changed = if attribute then workspace:GetAttributeChangedSignal(attribute):Connect(refresh) else nil
			-- A "light" beam that comes into the spot after it (streamed in, or
			-- on the stand built there): on or off as the defence is now
			local beamIn = if isDefence
				then marker.DescendantAdded:Connect(function(descendant)
					if isLightBeam(descendant) then
						descendant.Enabled = (TycoonShowcase.CurrentLevel(buttonName) or 0) >= 1
					end
				end)
				else nil
			refresh()

			return function()
				alive = false
				if changed then
					changed:Disconnect()
				end
				if beamIn then
					beamIn:Disconnect()
				end
				if ghost then
					ghost:Destroy()
					ghost = nil
				end
			end
		end)
	end
end

return UnlockGhostController
