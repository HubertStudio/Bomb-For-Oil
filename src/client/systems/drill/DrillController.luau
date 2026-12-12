--!nonstrict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")
local Observers = shared("Observers")
local Spr = shared("Spr")
local UpgradeLock = shared("UpgradeLock")
local playUpgradeSwap = shared("playUpgradeSwap")
local Net = shared("Net")
local Trove = shared("Trove")
local MiningController = shared("MiningController")
local ignorePlayerCollisions = shared("ignorePlayerCollisions")
local modelYawCorrection = shared("modelYawCorrection")
local DrillConfig = shared("DrillConfig")
local isTankFull = shared("isTankFull")
local SoundController = shared("SoundController")
-- The hammer swings on the world's clock: slowed in slow motion
local worldClock = shared("worldClock")
local PetrolController = shared("PetrolController")
local PipeGulp = shared("PipeGulp")
local propLift = shared("propLift")
local ProductionInfoBoard = shared("ProductionInfoBoard")

--[=[
	The drill's pipe -- its PrimaryPart, laid along its own X -- stretched
	along that X until one end touches the hose machine and the other the
	tank, whatever their sizes. Measured with rays from the drill's own spot
	along the pipe's line, out to the nearest surface each way, over the whole
	of the pipe's end: one down its middle and four round its rim, PIPE_RIM of
	its thickness out. Only what can be seen counts, so a hose not bought yet
	(hidden) does not stop it. Where nothing is met, that end stays where it is.
]=]
local PIPE_REACH = 200
local PIPE_RIM = 0.4

-- What of `model` the pipe may touch: its parts that can be seen
local function visibleParts(model: Instance): { BasePart }
	local parts = {}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part.Transparency < 1 and part.CanQuery then
			table.insert(parts, part)
		end
	end
	return parts
end

-- How far along `direction` from `origin` the nearest of `target`'s visible
-- surfaces is, over the rays at `rim` (offsets from the middle) -- nil when
-- none of them meets it
local function distanceTo(target: Instance, origin: Vector3, direction: Vector3, rim: { Vector3 }): number?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = visibleParts(target)

	local nearest = nil
	for _, offset in rim do
		local start = origin + offset
		local hit = workspace:Raycast(start, direction * PIPE_REACH, params)
		if hit then
			local distance = (hit.Position - start):Dot(direction)
			if not nearest or distance < nearest then
				nearest = distance
			end
		end
	end
	return nearest
end

-- The hammer swings this far either side of the pose it was built in, so it
-- covers the full forty degrees from one end of the stroke to the other
local CIOCAN_SWING_DEGREES = 20

-- How quickly it works at level 1, in radians a second through the stroke: a
-- full back and forward takes 2*pi of these, so this is a little over two
-- seconds a stroke. Other levels go faster or slower by DrillConfig.SwingSpeed.
local CIOCAN_SWING_SPEED = 3

-- How much faster than level 1 a drill at `level` pumps: its own entry in
-- DrillConfig.SwingSpeed, else the nearest level below that has one
local function swingSpeedFor(level: number): number
	local speeds = DrillConfig.SwingSpeed
	if type(speeds) ~= "table" then
		return 1
	end

	for at = math.floor(level), 0, -1 do
		local speed = speeds[at]
		if type(speed) == "number" then
			return speed
		end
	end

	return 1
end

-- Whether the drill only moves while a hose runs to a pocket -- while it is
-- actually pumping petrol. It pumps through the one set of hoses.
local ONLY_WHILE_DRILLING = true

-- The model that swings, and the attachment inside its PrimaryPart that it
-- swings about
local CIOCAN_NAME = "Ciocan"
local CIOCAN_MOUNT = "Rotation"

-- The rope, and the two attachments that have to stay on top of one another: one
-- on the rope itself, one on the hammer it is tied to.
local ROPE_NAME = "Franghie"
local ROPE_END = "FrAtt"
local ROPE_HAMMER_END = "FrAttCiocan"

-- The rod, and its own two ends. Unlike the rope it never changes length: it is
-- pinned to the hammer at one end and rides a straight vertical line at the
-- other, so it tilts as it works.
local ROD_NAME = "Spate"
local ROD_END = "SpateAtt"
local ROD_HAMMER_END = "SpateAttCiocan"

local ns = Net.Client("DrillsIncrease")
local increaseDrillModel = ns:Event("IncreaseDrillModel")


--[=[
	The shortest turn that takes `from` onto `to`.

	Composed onto a part's resting rotation, this swings it onto a new heading and
	leaves everything else about how it was built alone -- which is the point.
	Building the turn out of two lookAt frames instead needs an up vector for each,
	and any rule for picking one flips somewhere: pass that point and the two
	frames disagree by a quarter turn, so the part rolls ninety degrees about its
	own length in the middle of a stroke.

	Identity when the two already agree, and half a turn about any perpendicular
	when they are exactly opposed, since then every axis is as good as any other.
]=]
local function turnBetween(from: Vector3, to: Vector3): CFrame
	local axis = from:Cross(to)
	local dot = math.clamp(from:Dot(to), -1, 1)

	if axis.Magnitude > 1e-6 then
		return CFrame.fromAxisAngle(axis.Unit, math.acos(dot))
	end

	if dot > 0 then
		return CFrame.identity
	end

	local sideways = if math.abs(from.X) < 0.9 then Vector3.xAxis else Vector3.yAxis

	return CFrame.fromAxisAngle(from:Cross(sideways).Unit, math.pi)
end

--[=[
	The one drill, DrillModel1 in the workspace -- the marker its model is
	built on, at its level (DrillLevel1) -- working through the one set of
	hoses (MiningController). On the map from the start, at level 1, and never
	unlocked: built as soon as its marker is in the world.
]=]
local DRILL_COUNT = 1
-- The level it stands at from the start, until the server's says otherwise
local START_LEVEL = 1

local Drill = {}
Drill.__index = Drill

function Drill.new(index: number)
	return setmetatable({
		index = index,
		_model = nil,
		_serverModel = nil,
		_level = START_LEVEL,
		_trove = nil,

		-- The hammer's swing, kept so an upgrade can stop the old model's before the
		-- new one starts its own
		_swing = nil,

		-- Whether anything is actually being drilled: a hose runs to a pocket, so
		-- the drill has work to do
		_drilling = false,
		-- The oil gulping through its pipe (PipeGulp), and what steps it
		_gulp = nil,
		_gulpStep = nil,
	}, Drill)
end

-- Whether it is pumping: as the server has it (PetrolService) -- a hose on a
-- pocket, and room in the tank
function Drill:_working(): boolean
	return (self._drilling or not ONLY_WHILE_DRILLING) and not isTankFull()
end

--[=[
	The oil gulping through `model`'s pipe into the tank while it pumps, once
	a pump tick (PipeGulp) -- the last model's put away first.
]=]
function Drill:_startGulp(model: Model)
	self:_stopGulp()
	local pipe = model.PrimaryPart
	if not pipe then
		return
	end
	local gulp = PipeGulp.forPart(pipe, function()
		return PetrolController:GetTankModel()
	end)
	self._gulp = gulp
	self._gulpStep = RunService.Heartbeat:Connect(Profiler.wrap("Drill.Gulp", function()
		gulp:step(self:_working())
	end))
end

function Drill:_stopGulp()
	if self._gulpStep then
		self._gulpStep:Disconnect()
		self._gulpStep = nil
	end
	if self._gulp then
		self._gulp:destroy()
		self._gulp = nil
	end
end

--[=[
	Builds the drill on its marker if nothing is standing there and nothing is
	already being built: building waits on the marker and the template, and a
	level arriving meanwhile must not build a second one on top of it. Built
	again at once if the level has gone down by the time it stands (_rebuild).
]=]
function Drill:_spawnOnce()
	if self._model or self._spawning then
		return
	end
	self._spawning = true
	self:_spawnDrillModel()
	self._spawning = false

	if self._model and self._builtLevel ~= self._level then
		self:_rebuild()
	end
end

local DrillController = {
	-- [index] = its Drill
	_drills = {},
}

-- Clones and positions the level's drill model, then wires it up as self._model.
-- Split out of IncreaseDrill so it can run either immediately (first spawn)
-- or after the old model has finished its shrink-away animation.
-- Longest to wait at the start for the marker and the template to be whole
local ATTACHMENT_WAIT = 10

-- What each level's model is called, in Assets.Drills.<level>
local TEMPLATE_NAME = "DrillModel"
-- [level] = true once said that it has no model of its own
local warnedBorrowed = {}
-- [level] = true once said that its drill has no ProductionInfo part
local warnedNoInfo = {}

local function findTemplate(drills: Instance, level: number): Instance?
	local holder = drills:FindFirstChild(tostring(level))
	return holder and holder:FindFirstChild(TEMPLATE_NAME)
end

--[=[
	The model a drill at `level` is built from: Assets.Drills.<level>.DrillModel,
	else the nearest level below that has one -- said once per level, so a
	level whose model is not made yet still builds a drill rather than leaving
	none. Borrowed only once the game has loaded, since right at the start a
	level's own may simply not have arrived; and waited for when no level
	below has one either.
]=]
local function drillTemplate(level: number): Instance
	local drills = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Drills")
	local wanted = math.max(1, math.floor(tonumber(level) or START_LEVEL))

	local own = findTemplate(drills, wanted)
	if own then
		return own
	end
	if not game:IsLoaded() then
		game.Loaded:Wait()
		own = findTemplate(drills, wanted)
		if own then
			return own
		end
	end

	for below = wanted - 1, 1, -1 do
		local template = findTemplate(drills, below)
		if template then
			if not warnedBorrowed[wanted] then
				warnedBorrowed[wanted] = true
				warn(("DrillController: no Assets.Drills.%d.%s -- level %d is built from level %d's")
					:format(wanted, TEMPLATE_NAME, wanted, below))
			end
			return template
		end
	end

	return drills:WaitForChild(tostring(wanted)):WaitForChild(TEMPLATE_NAME)
end

-- The oil a connected hose pumps a second with the drill at `level`, as the
-- server pumps it (DrillConfig: Init plus the level's amount)
local function productionAt(level: number): number
	local tier = DrillConfig.Capacity[math.floor(tonumber(level) or START_LEVEL)]
	return (DrillConfig.Init or 0) + (if tier then tier.amount or 0 else 0)
end

-- `deferSwing`: leave the hammer still for the caller to start once the model
-- has stopped moving (an upgrade's arrival animation)
function Drill:_spawnDrillModel(deferSwing: boolean?)
	local marker = self._serverModel

	-- Right as the game starts, both sides can be there but not yet whole:
	-- the marker's PrimaryPart and its Attachment still streaming in, and the
	-- template found by WaitForChild before its own children have arrived.
	-- Waited for, briefly, rather than placing the drill from half a model.
	--
	-- The template looked up again on every try, for the level as it is then:
	-- the levels the Cutscene place's server buys as it starts
	-- (CutsceneService:_maxOut) can arrive while this waits, and the drill
	-- built is the last of them, not the one there was when it began.
	local level, template
	local deadline = os.clock() + ATTACHMENT_WAIT
	while true do
		level = self._level
		template = drillTemplate(level)
		local ready = marker.PrimaryPart
			and marker.PrimaryPart:FindFirstChild("Attachment")
			and template:FindFirstChild("Attachment", true)
		if ready or os.clock() >= deadline then
			break
		end
		task.wait()
	end
	-- The marker gone, or another in its place, while that was waited on
	if not marker.Parent or self._serverModel ~= marker then
		return
	end

	local newModel = template:Clone()
	-- The scale it was built at -- not always 1 -- that a level-up scales it
	-- away from and back to
	self._fullScale = newModel:GetScale()
	-- Only the appearance: players walk through it, and nothing in it falls
	ignorePlayerCollisions(newModel)

	-- Turned first by the template's own Orientation attribute, if it has one
	-- -- yaw only, about where it stands, the same correction the defences take
	-- -- and only then moved, since turning it moves its Attachment. No
	-- attribute is no turn: the drill faces the way it was built.
	local pivot = newModel:GetPivot()
	newModel:PivotTo(CFrame.new(pivot.Position) * modelYawCorrection(newModel) * pivot.Rotation)

	-- Align the new clone's Attachment to the marker's PrimaryPart.Attachment
	local targetAttachment = marker.PrimaryPart and marker.PrimaryPart:FindFirstChild("Attachment")
	local modelAttachment = newModel:FindFirstChild("Attachment", true)
	if targetAttachment and modelAttachment then
		local delta = targetAttachment.WorldPosition - modelAttachment.WorldPosition
		newModel:PivotTo(newModel:GetPivot() + delta)

		-- A marker with Reverted set faces its drill the other way: half a turn
		-- about the attachment, so it still stands on the same spot
		if marker:GetAttribute("Reverted") == true then
			local at = targetAttachment.WorldPosition
			newModel:PivotTo(CFrame.new(at) * CFrame.Angles(0, math.pi, 0) * CFrame.new(-at) * newModel:GetPivot())
		end
	else
		-- Says which side is missing, so the asset or the map can be fixed
		warn(("DrillController: cannot place level %s drill -- %s"):format(
			tostring(level),
			if not marker.PrimaryPart
				then ("drill marker %s has no PrimaryPart (or it has not streamed in)"):format(marker:GetFullName())
				elseif not targetAttachment
				then ("drill marker's PrimaryPart %s has no child named Attachment"):format(marker.PrimaryPart:GetFullName())
				else ("%s has no Attachment anywhere in it"):format(template:GetFullName())
		))
	end
	-- Out of the Cutscene place's cutscene's way while it plays (propLift)
	if propLift.offset ~= Vector3.zero then
		newModel:PivotTo(newModel:GetPivot() + propLift.offset)
	end
	newModel.Parent = marker
	self._model = newModel
	self._builtLevel = level
	-- Its ProductionInfo boards: what it pumps at its level -- the drill's own,
	-- even on a model borrowed from a level below. Looked for on the whole
	-- marker, as its upgrade board's parts are (ModelUpgradePanel): in the
	-- level's model or on the marker itself.
	if ProductionInfoBoard.drawOn(marker, productionAt(level)) == 0 and not warnedNoInfo[level] then
		warnedNoInfo[level] = true
		warn(
			("DrillController: no part named ProductionInfo in %s or on %s -- the level %s drill has no production board"):format(
				template:GetFullName(),
				marker:GetFullName(),
				tostring(level)
			)
		)
	end
	-- Where it stands at rest: what the pipe is fitted in, whatever a level-up
	-- is doing to it at the time
	self._restPivot = newModel:GetPivot()

	if self._trove then
		self._trove:Add(newModel)
	end

	-- At its full size here, before an upgrade's arrival scales it down
	self:_fitPipe()

	-- The oil through the pipe: drawn on it however it is sized or moved
	self:_startGulp(newModel)

	-- Started from where the hammer stands now, and posed from there every
	-- frame. Not while an upgrade's arrival still scales and spins the model:
	-- read mid-animation, the pose was a shrunken one, and the model growing
	-- back out flung the hammer far off the drill and left the rope tied to
	-- whatever was in front.
	if not deferSwing then
		self:_swingCiocan(newModel)
	end

end

--[=[
	Stretches the drill's pipe (its PrimaryPart) from the hose machine to the
	tank, as they stand now (see PIPE_REACH).

	Always measured with the drill at rest, where it was built: a level-up
	spinning it round would otherwise tilt the pipe's line off the two it runs
	between and measure it short. Worked out on the pipe as it would stand at
	rest, then put back onto the model as it stands now. Not while the drill
	is scaled away from its size mid level-up: it is fitted again once it has
	landed. Anything jointed to the pipe stays where it is, and so does the
	model's pivot.
]=]
function Drill:_fitPipe()
	local model = self._model
	local marker = self._serverModel
	local pipe = model and model.PrimaryPart
	if not (pipe and marker and model.Parent and self._restPivot) then
		return
	end
	if math.abs(model:GetScale() / (self._fullScale or 1) - 1) > 1e-3 then
		return
	end

	-- From the model as it stands now to the model at rest, and the pipe there
	local now = model:GetPivot()
	local toRest = self._restPivot * now:Inverse()
	local restPipe = toRest * pipe.CFrame

	local hoses = MiningController:GetHoseSet(1)
	local tank = PetrolController:GetTankModel()
	if not (hoses or tank) then
		return
	end

	local axis = restPipe.RightVector
	local center = restPipe.Position
	local half = pipe.Size.X / 2

	-- From the drill's own spot, on the pipe's line: between the two, and
	-- inside neither
	local spot = marker.PrimaryPart and marker.PrimaryPart:FindFirstChild("Attachment")
	local from = if spot then spot.WorldPosition else marker:GetPivot().Position
	local origin = center + axis * (from - center):Dot(axis)

	local reach = PIPE_RIM * math.min(pipe.Size.Y, pipe.Size.Z)
	local up, side = restPipe.UpVector * reach, restPipe.LookVector * reach
	local rim = { Vector3.zero, up, -up, side, -side }

	-- How far each end is from the origin, along +axis and -axis
	local plusEnd = (center + axis * half - origin):Dot(axis)
	local minusEnd = (origin - (center - axis * half)):Dot(axis)

	local function reachTo(target: Model?)
		if not target then
			return
		end
		local toward = (target:GetPivot().Position - origin):Dot(axis) >= 0
		local distance = distanceTo(target, origin, if toward then axis else -axis, rim)
		if distance then
			if toward then
				plusEnd = distance
			else
				minusEnd = distance
			end
		end
	end
	reachTo(hoses)
	reachTo(tank)

	local length = plusEnd + minusEnd
	if length < 0.1 then
		return
	end

	-- Joints let go of while it moves, then held again where everything stands
	local held = {}
	for _, joint in pipe:GetJoints() do
		if (joint:IsA("WeldConstraint") or joint:IsA("JointInstance")) and joint.Enabled then
			joint.Enabled = false
			table.insert(held, joint)
		end
	end

	-- Laid at rest, then carried onto the model as it stands now
	pipe.Size = Vector3.new(length, pipe.Size.Y, pipe.Size.Z)
	pipe.CFrame = toRest:Inverse() * (restPipe.Rotation + (origin + axis * ((plusEnd - minusEnd) / 2)))

	for _, joint in held do
		if joint:IsA("JointInstance") then
			if joint.Part0 == pipe and joint.Part1 then
				joint.C0 = pipe.CFrame:Inverse() * joint.Part1.CFrame * joint.C1
			elseif joint.Part1 == pipe and joint.Part0 then
				joint.C1 = pipe.CFrame:Inverse() * joint.Part0.CFrame * joint.C0
			end
		end
		joint.Enabled = true
	end

	-- The model's pivot is the pipe's: kept where it was, for the level-up's
	-- spin and scale
	pipe.PivotOffset = pipe.CFrame:Inverse() * now
end

--[=[
	Swings the drill's hammer back and forward about its own mount.

	Rebuilt from the pose it was found in on every frame rather than nudged along
	from wherever it has got to. A rotation applied to the result of the last one
	accumulates every rounding error it makes, and within a minute the hammer is
	swinging about somewhere other than its mount -- or has wandered off the drill
	altogether.

	The axis is the attachment's own Z rather than the world's, so a drill standing
	at any angle still swings the way it was built to, and the turn is taken about
	that attachment's position, which is what makes it a hinge rather than a spin
	about the model's middle.
]=]
function Drill:_swingCiocan(model: Model)
	-- The old model's swing goes before the new one starts, or an upgrade leaves
	-- a connection running against a hammer that has been destroyed
	if self._swing then
		self._swing:Disconnect()
		self._swing = nil
	end

	local ciocan = model:FindFirstChild(CIOCAN_NAME)
	if not ciocan or not ciocan:IsA("Model") then
		warn(("DrillController: this drill has no %s model to swing"):format(CIOCAN_NAME))
		return
	end

	local primary = ciocan.PrimaryPart
	local mount = primary and primary:FindFirstChild(CIOCAN_MOUNT)

	if not (primary and mount and mount:IsA("Attachment")) then
		warn(("DrillController: %s needs a PrimaryPart with a %s attachment inside it")
			:format(CIOCAN_NAME, CIOCAN_MOUNT))
		return
	end

	-- Everything this moves is placed by hand every frame it moves, so it is
	-- anchored: left to physics, an unanchored hammer dropped off the drill the
	-- moment the swing stopped posing it -- every idle drill, now that a drill
	-- only works while it pumps.
	for _, piece in { ciocan, model:FindFirstChild(ROPE_NAME, true), model:FindFirstChild(ROD_NAME, true) } do
		if piece then
			if piece:IsA("BasePart") then
				piece.Anchored = true
			end
			for _, descendant in piece:GetDescendants() do
				if descendant:IsA("BasePart") then
					descendant.Anchored = true
				end
			end
		end
	end

	-- Read once, while the hammer is still standing as it was built: the pose to
	-- rebuild from, and the hinge to rebuild it about
	local rest = ciocan:GetPivot()
	local hinge = mount.WorldPosition
	local axis = mount.WorldCFrame.ZVector
	local reach = math.rad(CIOCAN_SWING_DEGREES)

	-- The rope is tied to the hammer and has to go where it goes. Resolved once
	-- here; the swing below only reads their positions.
	--
	-- A drill with no rope at all is left alone quietly -- not every model need
	-- have one -- but a rope missing one of its two ends is worth saying, since
	-- it will hang in the air while the hammer works.
	local rope = model:FindFirstChild(ROPE_NAME, true)
	local ropeEnd = rope and rope:IsA("BasePart") and rope:FindFirstChild(ROPE_END)
	local hammerEnd = primary:FindFirstChild(ROPE_HAMMER_END)
	local ropeFollows = rope and ropeEnd and hammerEnd

	if rope and not ropeFollows then
		warn(("DrillController: %s needs a %s on it and a %s inside %s's PrimaryPart")
			:format(ROPE_NAME, ROPE_END, ROPE_HAMMER_END, CIOCAN_NAME))
	end

	-- Which way the rope runs inside itself, and where its far end is standing.
	--
	-- FrAtt sits at one end of the part, so the line from the middle out to it is
	-- the way the rope runs, and the same distance the other way is the end that
	-- is tied down. That far end is read once and never moves again: the rope
	-- lengthens from there, so only the hammer end travels.
	local ropeAxis, ropeAnchor = Vector3.yAxis, Vector3.zero

	-- How it stands at rest, and which way it runs in the world from there: every
	-- pose is that one swung onto a new heading, so whatever roll it was built
	-- with is kept rather than picked afresh each frame.
	local ropeRest, ropeHeading = CFrame.identity, Vector3.yAxis

	if ropeFollows then
		local toEnd = ropeEnd.Position

		ropeAxis = if toEnd.Magnitude > 1e-3 then toEnd.Unit else Vector3.yAxis
		ropeAnchor = rope.CFrame * -toEnd
		ropeRest = rope.CFrame.Rotation
		ropeHeading = rope.CFrame:VectorToWorldSpace(ropeAxis).Unit
	end

	-- The rod works like a connecting rod on a piston: one end pinned to the
	-- hammer, the other running up and down a fixed line.
	local rod = model:FindFirstChild(ROD_NAME, true)
	local rodEnd = rod and rod:IsA("BasePart") and rod:FindFirstChild(ROD_END)
	local rodPin = primary:FindFirstChild(ROD_HAMMER_END)
	local rodWorks = rod and rodEnd and rodPin

	if rod and not rodWorks then
		warn(("DrillController: %s needs a %s on it and a %s inside %s's PrimaryPart")
			:format(ROD_NAME, ROD_END, ROD_HAMMER_END, CIOCAN_NAME))
	end

	-- Read once, at rest: which way it runs inside itself, how long it is from end
	-- to end, and where its far end stands.
	--
	-- That far end's X and Z are the line it rides -- only its height changes from
	-- here on -- and whether it started above or below the pin is what picks which
	-- way the rod leans, since a length and a line give two answers and only one
	-- of them is the pose it was built in.
	local rodAxis, rodLength, rodGuide, rodAbove = Vector3.yAxis, 0, Vector3.zero, true

	-- Same as the rope: the pose it was built in, and the heading that pose runs
	-- along, so every lean is that one turned rather than rebuilt
	local rodRest, rodHeading = CFrame.identity, Vector3.yAxis

	if rodWorks then
		local toEnd = rodEnd.Position

		rodAxis = if toEnd.Magnitude > 1e-3 then toEnd.Unit else Vector3.yAxis
		rodLength = toEnd.Magnitude * 2
		rodGuide = rod.CFrame * -toEnd
		rodAbove = rodGuide.Y >= rodPin.WorldPosition.Y
		rodRest = rod.CFrame.Rotation
		rodHeading = rod.CFrame:VectorToWorldSpace(rodAxis).Unit
	end

	-- Whether the drill has already been put back at rest, so an idle one is
	-- settled once rather than posed all over again on every frame it stands still
	local parked = false

	-- How far through the stroke it is, run on frame by frame at the speed of the
	-- drill's level now. Kept rather than read off the clock, so a level going up
	-- mid-stroke quickens it from where it is instead of jumping it elsewhere.
	local phase = 0

	-- The engine, running while it works (stops the loop; nil while idle), and
	-- which end of the stroke it creaked at last. Both sound from the hammer,
	-- so they go with the model when an upgrade replaces it.
	local stopMotor = nil
	local lastStroke = nil

	self._swing = RunService.Heartbeat:Connect(Profiler.wrap("Drill.Swing", function(dt)
		-- Torn down mid-frame by an upgrade or the tag going away
		if not ciocan.Parent then
			return
		end

		-- Still while the tank is full, whatever is connected: there is nowhere
		-- for petrol to go, so none is pumped
		local working = self:_working()

		-- An idle drill is put back the way it was built and then left alone. The
		-- first idle frame still runs, so the hammer settles at rest with the rope
		-- and rod following it there rather than stopping mid-stroke; every frame
		-- after that does nothing at all until there is work again.
		if not working and parked then
			return
		end

		parked = not working

		if working and not stopMotor then
			stopMotor = SoundController:Loop("DrillMotor", primary)
		elseif not working and stopMotor then
			stopMotor()
			stopMotor = nil
		end

		-- A sine of the clock, so it runs from one end of the stroke to the other
		-- and eases at both rather than snapping back at the ends
		if working then
			phase += dt * worldClock.scale() * CIOCAN_SWING_SPEED * swingSpeedFor(tonumber(self._level) or 1)

			-- A creak as it turns at either end (sin(phase) at +-1)
			local stroke = math.floor(phase / math.pi + 0.5)
			if stroke ~= lastStroke then
				lastStroke = stroke
				SoundController:Play("DrillStroke", primary, { max = 6, pitch = 0.06 })
			end
		else
			-- Back from rest at the top of the stroke's swing, as it always started
			phase = 0
		end
		local angle = if working then reach * math.sin(phase) else 0
		local turn = CFrame.new(hinge) * CFrame.fromAxisAngle(axis, angle) * CFrame.new(-hinge)

		ciocan:PivotTo(turn * rest)

		-- Then the rope, on the same frame as the stroke that moved the hammer, so
		-- it cannot be seen a frame behind it.
		--
		-- Stretched rather than moved: its tied-down end stays where it is and the
		-- part grows or shrinks along its own run until FrAtt reaches the hammer.
		-- It swivels as it goes, because the hammer swings sideways as well as up,
		-- and a rope that only changed length could not keep hold of it.
		--
		-- Rebuilt from the two ends every frame rather than nudged, for the same
		-- reason the hammer is: a length worked out from the last length drifts.
		if ropeFollows and rope.Parent then
			local span = hammerEnd.WorldPosition - ropeAnchor
			local length = span.Magnitude

			if length > 1e-3 then
				local size = rope.Size
				local run = Vector3.new(math.abs(ropeAxis.X), math.abs(ropeAxis.Y), math.abs(ropeAxis.Z))

				-- Only the side it runs along changes; it stays as thick as it was built
				if run.X >= run.Y and run.X >= run.Z then
					rope.Size = Vector3.new(length, size.Y, size.Z)
				elseif run.Y >= run.Z then
					rope.Size = Vector3.new(size.X, length, size.Z)
				else
					rope.Size = Vector3.new(size.X, size.Y, length)
				end

				-- Turned so its own run lies along the line to the hammer, then
				-- stood between the two ends -- which leaves the tied-down end
				-- exactly where it was read
				-- Swung from the way it was built onto the way it has to lie now,
				-- then stood between the two ends
				rope.CFrame = turnBetween(ropeHeading, span.Unit) * ropeRest + (ropeAnchor + span / 2)

				-- And FrAtt kept on the end it belongs to, since resizing a part
				-- leaves its attachments where they were
				ropeEnd.Position = ropeAxis * (length / 2)
			end
		end

		-- Then the rod, which keeps the length it was built at and tilts instead.
		--
		-- Its far end may only travel straight up and down, so its X and Z are the
		-- ones read at rest and the whole question is how high it sits: far enough
		-- from the pin that the rod still spans the two. Pythagoras on what is left
		-- after the sideways distance is taken out of the rod's length.
		if rodWorks and rod.Parent then
			local pin = rodPin.WorldPosition
			local offsetX = rodGuide.X - pin.X
			local offsetZ = rodGuide.Z - pin.Z
			local square = rodLength * rodLength - offsetX * offsetX - offsetZ * offsetZ

			-- Nothing left over means the hammer has swung further out than the rod
			-- can reach. It lies as flat as it goes -- level with the pin -- rather
			-- than the root going imaginary and the part vanishing.
			local rise = if square > 0 then math.sqrt(square) else 0
			local far = Vector3.new(rodGuide.X, pin.Y + (if rodAbove then rise else -rise), rodGuide.Z)

			local span = pin - far

			if span.Magnitude > 1e-3 then
				-- Swung from the way it was built onto the line from that end to the
				-- pin, and stood midway between the two -- its size never touched
				rod.CFrame = turnBetween(rodHeading, span.Unit) * rodRest + (far + span / 2)

				-- Then slid until SpateAtt sits on the hammer's own attachment. The
				-- position only -- the lean above is what decides its facing, and
				-- taking the hammer attachment's would tip the rod over with every
				-- stroke.
				--
				-- Standing it between its two ends already lands it there when the
				-- attachment sits dead on the end of the part; this is what makes it
				-- so when it sits a little off.
				rod.CFrame = rod.CFrame + (pin - rodEnd.WorldPosition)
			end
		end
	end))

	if self._trove then
		self._trove:Add(self._swing)
	end
end


function Drill:IncreaseDrill()
	if not self._serverModel then
		return
	end

	local oldModel = self._model
	if not oldModel then
		self:_spawnOnce()
		return
	end

	-- The button stays grey from here until the new model is standing, so
	-- it cannot be pressed again while this level-up is still playing
	local release = UpgradeLock.hold("UpgradeDrill" .. self.index)

	-- The old hammer stops being posed as the old model shrinks away, or it is
	-- flung about the same way -- and its pipe stops gulping
	if self._swing then
		self._swing:Disconnect()
		self._swing = nil
	end
	self:_stopGulp()

	playUpgradeSwap(oldModel, function()
		self:_spawnDrillModel(true)
		return self._model
	end, { level = self._level }, function()
		-- Settled at its full size where it stands: only now is its hammer's
		-- resting pose the real one
		if self._model and self._model.Parent then
			self:_fitPipe()
			self:_swingCiocan(self._model)
		end
		release()
	end)
end

--[=[
	The drill built again for the level it is at now, if the one standing is
	another's: at once, the old one simply gone, with no level-up played -- a
	level gone down, the Cutscene place's top drill put back for the tutorial
	under the switch's black (PetrolService:ResetForTutorial). A build already
	under way is left to it: it looks at the level again once it stands
	(_spawnOnce).
]=]
function Drill:_rebuild()
	if not self._serverModel or self._spawning then
		return
	end
	if self._model and self._builtLevel == self._level then
		return
	end

	if self._swing then
		self._swing:Disconnect()
		self._swing = nil
	end
	self:_stopGulp()
	if self._model then
		self._model:Destroy()
		self._model = nil
	end
	self:_spawnOnce()
end

--[=[
	Moved by `delta` where it stands: the Cutscene place's lift (propLift). Its
	hammer's swing and the oil in its pipe started again from there, as both
	pose from where the drill stood when they began. Only ever at rest: it
	works only while a hose runs to a pocket, and none does while the
	cutscene plays.
]=]
function Drill:_shift(delta: Vector3)
	local model = self._model
	if not (model and model.Parent) then
		return
	end
	if self._swing then
		self._swing:Disconnect()
		self._swing = nil
	end
	self:_stopGulp()

	model:PivotTo(model:GetPivot() + delta)
	if self._restPivot then
		self._restPivot += delta
	end

	self:_startGulp(model)
	self:_swingCiocan(model)
end

function DrillController:onInit() end

--[=[
	Calls `callback(marker)` with the marker named `name` once it is in the
	world, wherever in the workspace it sits, and the function it returns when
	that marker leaves again -- after which it waits for it to come back
	(streamed out and in, or rebuilt).
]=]
local function observeNamed(name: string, callback: (Instance) -> (() -> ())?)
	local function attach(marker: Instance)
		local cleanup = callback(marker)
		local leaving
		leaving = marker.AncestryChanged:Connect(function()
			if marker:IsDescendantOf(workspace) then
				return
			end
			leaving:Disconnect()
			if cleanup then
				cleanup()
			end
			observeNamed(name, callback)
		end)
	end

	local marker = workspace:FindFirstChild(name, true)
	if marker then
		task.spawn(attach, marker)
		return
	end

	local waiting
	waiting = workspace.DescendantAdded:Connect(function(descendant)
		if descendant.Name == name then
			waiting:Disconnect()
			attach(descendant)
		end
	end)
end

function DrillController:onStart()
	for index = 1, DRILL_COUNT do
		self._drills[index] = Drill.new(index)
	end

	-- The pipe reaches again whenever what it runs between is rebuilt: a tank
	-- upgrade, or the hose machine standing for the first time (it only grows
	-- taller after, but whichever of the three is built first finds the others
	-- not there yet)
	local function refitPipes()
		for _, drill in self._drills do
			drill:_fitPipe()
		end
	end
	PetrolController.onTankBuilt:Connect(refitPipes)
	MiningController.onHoseSetBuilt:Connect(refitPipes)

	-- Up out of the Cutscene place's cutscene's way as it starts, back down
	-- where it was built as it ends (propLift) -- with the tank and the hose
	-- machine it runs between, so the pipe still meets both
	propLift.changed:Connect(function(delta: Vector3)
		for _, drill in self._drills do
			drill:_shift(delta)
		end
	end)

	-- The drill works while any hose runs to a pocket, and stands still
	-- otherwise.
	--
	-- Taken from the pipes themselves rather than from a count kept here: the
	-- mining controller is what builds and removes them, and it reports the ones
	-- already standing as soon as this asks, so a player joining a server midway
	-- through sees the drill working rather than waiting for the next change.
	local connected = {}

	MiningController:Observe(function(hose, pipeClone)
		connected[tostring(hose)] = if pipeClone then true else nil

		local drilling = next(connected) ~= nil
		for _, drill in self._drills do
			drill._drilling = drilling
		end
	end)

	for index, drill in self._drills do
		observeNamed("DrillModel" .. index, function(marker)
			drill._serverModel = marker
			drill._trove = Trove.new()
			-- The event only fires on an upgrade, so a player joining midway would
			-- otherwise build the starting level. The server writes this attribute
			-- on every upgrade, so it is the current level for everyone.
			drill._level = workspace:GetAttribute("DrillLevel" .. index) or drill._level

			-- There from the start: built as soon as its marker is
			drill:_spawnOnce()

			return function()
				drill:_stopGulp()
				if drill._trove then
					drill._trove:Destroy()
				end
				drill._serverModel = nil
				drill._model = nil
				drill._builtLevel = nil
			end
		end)
	end

	increaseDrillModel:On(function(index, level)
		local drill = self._drills[tonumber(index)]
		if not drill then
			return
		end
		local down = level < drill._level
		drill._level = level

		if down then
			-- Put back down, under the switch's black: straight in (_rebuild)
			drill:_rebuild()
		else
			-- An upgrade, swapping the model
			drill:IncreaseDrill()
		end
	end)
end

return DrillController
