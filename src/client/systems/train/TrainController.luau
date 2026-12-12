--!nonstrict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiler = shared("Profiler")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local notifyError = shared("notifyError")
local notifyInfo = shared("notifyInfo")
local BoneGrind = shared("BoneGrind")
local Observers = shared("Observers")
local Trove = shared("Trove")
local Spr = shared("Spr")
local UpgradeLock = shared("UpgradeLock")
local playUpgradeSwap = shared("playUpgradeSwap")
local Net = shared("Net")
local PetrolController = shared("PetrolController")
local TrainConfig = shared("TrainConfig")
local modelYawCorrection = shared("modelYawCorrection")

local Classes = shared("Classes")
local PromptSetup = shared("PromptSetup")
local SoundController = shared("SoundController")
local trainSell = shared("trainSell")
local trainPayout = shared("trainPayout")
local trainMarkers = shared("trainMarkers")
local OnboardingPhase = shared("OnboardingPhase")

local ignorePlayerCollisions = shared("ignorePlayerCollisions")

local LocalPlayer = Players.LocalPlayer

-- The entrepreneur's multiplier if this player is one, 1 otherwise. ClassService
-- publishes which effect the class gives, same as the defence prompt reads it.
local function dollarsMultiplier(): number
	if LocalPlayer:GetAttribute("ClassEffect") ~= "Dollars" then
		return 1
	end

	local class = Classes[LocalPlayer:GetAttribute("Class")]
	local multiplier = class and class.Multiplicator

	return if type(multiplier) == "number" and multiplier > 0 then multiplier else 1
end


local nsTrain = Net.Client("TrainIncrease")
local increaseTrainModel = nsTrain:Event("IncreaseTrainModel")
-- Bones sold at the last train's BonesSell platform (TrainService)
local sellBonesRpc = Net.Client("Train"):Rpc("SellBones")

--[=[
	How far off the rails this level's model should sit, from a Height attribute
	on it. Studs, straight up, and missing means none.

	Separate from the yaw because it is a world measurement: the train is lifted
	vertically whatever heading it is on, rather than along whichever way the
	model happens to be pointing.
]=]
local function modelLift(model: Model): Vector3
	local height = model:GetAttribute("Height")

	if type(height) ~= "number" then
		if height ~= nil then
			warn(("TrainController: '%s' has a Height attribute of type %s -- expected a "
				.. "number of studs, ignoring it"):format(model.Name, typeof(height)))
		end

		return Vector3.zero
	end

	return Vector3.new(0, height, 0)
end

--[=[
	How far sideways this level's model should sit, from a Margin attribute on
	it. Studs, positive to the right and negative to the left, missing means none.

	Measured along the model's own right once the Orientation correction is
	applied, so it is composed after the yaw rather than added in world space: a
	train turned round by its attribute still moves to its own right.
]=]
local function modelMargin(model: Model): CFrame
	local margin = model:GetAttribute("Margin")

	if type(margin) ~= "number" then
		if margin ~= nil then
			warn(("TrainController: '%s' has a Margin attribute of type %s -- expected a "
				.. "number of studs, ignoring it"):format(model.Name, typeof(margin)))
		end

		return CFrame.identity
	end

	return CFrame.new(margin, 0, 0)
end

--[=[
	How far back along the track this level's model should sit, from a
	Backwards attribute on it: studs, against the way the train drives (from
	TrainStart toward TrainStop), missing means none. For a model whose length
	carries it past its mark at the station -- it stops that much further back,
	and runs the whole track that much further back with it.

	A world offset, worked out from the track's two ends (trainMarkers) rather
	than from the model's own facing, so it is right whichever way the asset
	was built. Nil while those two are not on this client yet (the map
	streams): worked out again as they come in (_markersArrived).
]=]
local function modelBackwards(model: Model): Vector3?
	local backwards = model:GetAttribute("Backwards")

	if type(backwards) ~= "number" then
		if backwards ~= nil then
			warn(("TrainController: '%s' has a Backwards attribute of type %s -- expected a "
				.. "number of studs, ignoring it"):format(model.Name, typeof(backwards)))
		end

		return Vector3.zero
	end

	local start = trainMarkers.find("TrainStart")
	local stop = trainMarkers.find("TrainStop")
	if not (start and stop) then
		return nil
	end

	local forward = stop.Position - start.Position
	forward = Vector3.new(forward.X, 0, forward.Z)
	if forward.Magnitude < 1e-3 then
		return Vector3.zero
	end

	return -forward.Unit * backwards
end

-- What the sell prompt says
local SELL_ACTION_TEXT = "Sell"
-- How far the sell prompt reaches, times the usual (PromptConfig.MaxDistance)
local SELL_REACH_MULTIPLIER = 2

--[=[
	What selling pays right now: the petrol in the barrels in hand -- the
	stacker's are sold by its own SELL board (StackerController) -- at the
	train's price with this player's bonuses (trainPayout). Nil while there
	is nothing to price.
]=]
local function sellPayout(): number?
	return trainPayout(LocalPlayer:GetAttribute("BarrelPetrol"))
end

-- "Sell ($123.45)", or just "Sell" when the payout cannot be worked out
local function sellText(): string
	local payout = sellPayout()
	if payout then
		return ("%s ($%s)"):format(SELL_ACTION_TEXT, tostring(payout))
	end
	return SELL_ACTION_TEXT
end

--[=[
	The last train's platform for bones, tagged BonesSell (the user, 12-02:
	"the last train has a platform for selling bones tagged BonesSell, use the
	actual grinding machine animations and the new stacking system for
	barrels to sell bones"): a prompt on it sells every bone at
	TrainConfig.bonePrice -- $3, one price -- with the class's and the totems'
	bonus, the grinder's sack heaved onto the platform and stacked there
	(BoneGrind, TrainCargoController). What it says, and what it would pay
	now: the same sum TrainService makes.
]=]
local BONES_TAG = "BonesSell"
local BONES_ACTION_TEXT = "Sell Bones"

local function bonesPayout(): number?
	local bones = tonumber(LocalPlayer:GetAttribute("Bones")) or 0
	if bones < 1 then
		return nil
	end
	local totems = workspace:GetAttribute("TotemDollars")
	local totemMultiplier = if type(totems) == "number" then 1 + totems / 100 else 1
	local base = math.floor(bones * TrainConfig.bonePrice * 100) / 100
	return math.floor(base * dollarsMultiplier() * totemMultiplier * 100) / 100
end

local function bonesText(): string
	local payout = bonesPayout()
	if payout then
		return ("%s ($%s)"):format(BONES_ACTION_TEXT, tostring(payout))
	end
	return BONES_ACTION_TEXT
end

-- "45" or "45.50": money as the toasts say it
local function money(amount: number): string
	return if amount % 1 == 0 then ("%d"):format(amount) else ("%.2f"):format(amount)
end

-- No grinding machine: a sack sold onto the train is thrown at its slot there
local function noMachine(): Instance?
	return nil
end

-- A jump bigger than this in one frame is a teleport (the snap back to
-- TrainStart), not driving, so the wheels ignore it
local WHEEL_MAX_STEP = 50

--[=[
	Collects every part under the visual's Wheels model with the Weld that holds it,
	so the wheel can be turned by rotating that weld's offset.

	The offset on the wheel's own side is what gets rotated, whichever of Part0 or
	Part1 the wheel is: turning `side` by R^-1 turns the wheel by R about its own
	centre, and the rest of the train stays put.
]=]
local function collectWheels(visual: Model): { { part: BasePart, joints: { { joint: JointInstance, side: string } }, radius: number } }
	local folder = visual:FindFirstChild("Wheels")
	if not folder then
		return {}
	end

	local joints = {}
	for _, joint in visual:GetDescendants() do
		if joint:IsA("JointInstance") then
			table.insert(joints, joint)
		end
	end

	local wheels = {}
	for _, part in folder:GetChildren() do
		if not part:IsA("BasePart") then
			continue
		end

		-- Every weld on the wheel, not just the first: a second one left alone
		-- holds the wheel where it was and it never turns
		local found = {}
		for _, joint in joints do
			if joint.Part1 == part then
				table.insert(found, { joint = joint, side = "C1" })
			elseif joint.Part0 == part then
				table.insert(found, { joint = joint, side = "C0" })
			end
		end

		if #found == 0 then
			warn(("TrainController: wheel '%s' has no Weld (a WeldConstraint cannot be "
				.. "turned), so it will not roll"):format(part:GetFullName()))
			continue
		end
		if part.Anchored then
			warn(("TrainController: wheel '%s' is anchored, so it will not roll"):format(part:GetFullName()))
			continue
		end

		local size = part.Size
		table.insert(wheels, {
			part = part,
			joints = found,
			-- Diameter is the wheel's biggest dimension; its thickness is smaller
			radius = math.max(size.X, size.Y, size.Z) / 2,
		})
	end

	return wheels
end

-- Spring settings for the visual train following the replicated one
local DAMPING = 1 -- critically damped: no overshoot when stopping at the station
local FREQUENCY = 0.2 -- higher = tighter follow, lower = floatier

-- Where in TrainArrive the train comes to a stop: the brakes and the steam let
-- off, about 10.5 s in -- the rumble at speed before it, idling after. Started
-- travelTime ahead of that, so the stop is heard as the train pulls up at the
-- station (the spring settles in about that long). Measured on the uploaded
-- file; measure again if it is replaced.
local ARRIVE_SOUND_STOP = 10.5

-- Coming in it swells up over ARRIVE_FADE_IN seconds rather than starting at
-- full: it is joined in the middle, at speed. And it is let go once the steam
-- of the stop has blown off -- the big hiss is 10.4 to 11.5 s into the file
-- (measured on the uploaded file, as above), then ten quiet seconds of idling
-- that only dragged on -- faded out over ARRIVE_FADE_OUT seconds from
-- ARRIVE_SOUND_END in, and stopped.
local ARRIVE_FADE_IN = 1.5
local ARRIVE_SOUND_END = 11.5
local ARRIVE_FADE_OUT = 2
-- Given up on, the sound never having got that far (it never loaded), after
-- this many seconds
local ARRIVE_WATCH_LIMIT = 30

-- The station the train stops at. Nil without the marker, or before it has
-- streamed in (trainMarkers).
local function stationPart(): BasePart?
	return trainMarkers.find("TrainStation")
end

-- Where the server spawns the train, the way TrainService works it out: at
-- TrainStart, turned the way the station faces. Nil without the markers, or
-- before they have streamed in (trainMarkers).
local function enterPivot(): CFrame?
	local start = trainMarkers.find("TrainStart")
	local station = stationPart()
	if not (start and station) then
		return nil
	end
	return station.CFrame.Rotation + start.Position
end

--[=[
	Where the server's train stands in `state`, as TrainService puts it: at
	TrainStation while it comes in and waits there, at TrainStop once it
	drives off -- turned the way the station faces. Nil for "None" (waiting to
	come in, or parked after a run: only the server's model says where), and
	without the markers it needs (trainMarkers: not streamed in yet).
]=]
local function statePivot(state: string?): CFrame?
	local station = stationPart()
	if not station then
		return nil
	end
	if state == "Arriving" or state == "AtStation" then
		return station.CFrame
	end
	if state == "Departing" then
		local stop = trainMarkers.find("TrainStop")
		return if stop then station.CFrame.Rotation + stop.Position else nil
	end
	return nil
end


local TrainController = {
	_character = nil,
	_trainState = nil,
	_running = false,
	_level = 0,
	_serverModel = nil,
	_visual = nil,
	_visualPart = nil,
	_visualYaw = CFrame.identity,
	_visualLift = Vector3.zero,
	_visualMargin = CFrame.identity,
	-- World offset back along the track, from the model's Backwards attribute
	_visualBack = Vector3.zero,
	-- The drawn train's own: it and what keeps it current
	_visualTrove = nil,
	-- Whether the drawn train is in the world yet: not till it is known where
	-- the server's is (_put)
	_visualDrawn = false,
	_wheelRoll = nil, -- Heartbeat connection rolling the current visual's wheels
	-- On joining, the train is kept back at TrainStart, out of the server's
	-- reach, until the joining cutscene brings it in (ReleaseIntro). Not in the
	-- Cutscene place's cutscene, which has it parked at the station: there from
	-- the switch to the tutorial on, for its intro (HoldForIntro)
	_introHold = true,
	-- Whether the intro has brought it in already (ReleaseIntro)
	_introReleased = false,
}

-- Where the visual stands for the server's train at `pivot`: the level's
-- turn, margin, lift and setback on it
function TrainController:_visualTarget(pivot: CFrame): CFrame
	return pivot * self._visualYaw * self._visualMargin + self._visualLift + self._visualBack
end

-- Where the server's own train model stands, if this client has it and a part
-- of it: the map streams, and the model -- a lone part, kept under the map
-- before the first run -- can be missing, or in without its part
function TrainController:_serverPivot(): CFrame?
	local model = self._serverModel
	if model and model:IsDescendantOf(workspace) and model:FindFirstChildWhichIsA("BasePart", true) then
		return model:GetPivot()
	end
	return nil
end

--[=[
	The visual to the server's train at `pivot`: at once if `snap`, or if it
	is only now being drawn -- never flown in from wherever its asset stood --
	else sprung there.
]=]
function TrainController:_put(pivot: CFrame, snap: boolean?)
	local visual, part = self._visual, self._visualPart
	if not (visual and part) then
		return
	end
	local target = self:_visualTarget(pivot)
	if snap or not self._visualDrawn then
		Spr.stop(part, "CFrame")
		part.CFrame = target
	else
		Spr.target(part, DAMPING, FREQUENCY, { CFrame = target })
	end
	if not self._visualDrawn then
		self._visualDrawn = true
		visual.Parent = workspace
	end
end

--[=[
	The visual sent to where the server's train is: worked out from the
	train's state and the track's markers (statePivot), as the server puts
	it -- the state is on every client, however the map streams -- and only
	for "None", or without the markers, from the server's model
	(_serverPivot). Drawn following the server's model alone, a phone's
	smaller streamed world lost it: the train stood where that model waits
	under the map before the first run, and never came out (the user, 12-04
	playtest: "the train stayed down, under the map ... he couldnt sell oil
	anymore").

	Put there at once for "None" -- the server only moves a train that is not
	running to set it back at TrainStart -- else sprung there, unless `snap`
	says. Nothing while the joining cutscene holds it back.
]=]
function TrainController:_place(snap: boolean?)
	if self._introHold then
		return
	end
	local state = workspace:GetAttribute("TrainState")
	local pivot = statePivot(state) or self:_serverPivot()
	if pivot then
		self:_put(pivot, if snap == nil then state == "None" else snap)
	end
end

--[=[
	A track marker streamed in (trainMarkers.onAdded). The map streams, so on
	Roblox Player they can come after the train is drawn, which then stood at
	the server's train instead of kept back at TrainStart, and without its
	Backwards setback (the user, 12-03: the train "was behind" on Roblox
	Player). Places it again with them: straight to TrainStart while the
	joining cutscene holds it, else on to the server's train with the setback.
]=]
function TrainController:_markersArrived()
	local visual, part = self._visual, self._visualPart
	if not (visual and part) then
		return
	end
	self._visualBack = modelBackwards(visual) or Vector3.zero

	if self._introHold then
		local enter = enterPivot()
		if enter then
			self:_put(enter, true)
		end
		return
	end

	self:_place()
end

--[=[
	The train coming in: its whistle, and TrainArrive -- the drive in and the
	stop. Heard from the train, so it comes in with it, but judged in earshot
	by the station it is coming to: it sets off from out along the track,
	which can be further than the sound carries from where the player is.

	Started partway through (ARRIVE_SOUND_STOP), so the stop in it comes as the
	train pulls up -- counted from now, however long the sound takes to load --
	swelling up as it starts (ARRIVE_FADE_IN) and faded out once the stop's
	steam has blown off (ARRIVE_SOUND_END).
	`throughMute` for the joining cutscene, which hushes every other sound.
]=]
function TrainController:_playArrival(throughMute: boolean?)
	local train = self._visualPart
	if not (train and self._visualDrawn) then
		return
	end
	local station = stationPart()
	local options = { gap = 2, heardAt = station and station.Position, throughMute = throughMute }

	SoundController:Play("TrainWhistle", train, options)
	local sound = SoundController:Play("TrainArrive", train, options)
	if not sound then
		return
	end

	local startedAt = os.clock()
	local function skipIn()
		local into = ARRIVE_SOUND_STOP - TrainConfig.travelTime + (os.clock() - startedAt)
		if into > 0 and into < sound.TimeLength then
			sound.TimePosition = into
		end
	end
	if sound.IsLoaded then
		skipIn()
	else
		sound.Loaded:Once(skipIn)
	end

	-- Swelling up as it comes (ARRIVE_FADE_IN)...
	local volume = sound.Volume
	sound.Volume = 0
	local swell = TweenService:Create(sound, TweenInfo.new(ARRIVE_FADE_IN, Enum.EasingStyle.Sine, Enum.EasingDirection.Out), { Volume = volume })
	swell:Play()

	-- ...and let go once the stop's steam has blown off (ARRIVE_SOUND_END),
	-- by where the file has got to, whenever it loaded
	local watch
	watch = RunService.Heartbeat:Connect(function()
		if not sound.Parent or os.clock() - startedAt > ARRIVE_WATCH_LIMIT then
			watch:Disconnect()
			return
		end
		if not (sound.IsLoaded and sound.TimePosition >= ARRIVE_SOUND_END) then
			return
		end
		watch:Disconnect()
		swell:Cancel()
		local fade = TweenService:Create(sound, TweenInfo.new(ARRIVE_FADE_OUT, Enum.EasingStyle.Sine, Enum.EasingDirection.In), { Volume = 0 })
		fade.Completed:Once(function()
			if sound.Parent then
				sound:Stop()
			end
		end)
		fade:Play()
	end)
end

--[=[
	The Cutscene place's switch to the tutorial (OnboardingPhase): the train
	kept back at TrainStart from now on, as on joining the Tutorial place,
	till the tutorial's intro brings it in (ReleaseIntro). Once only.
]=]
function TrainController:HoldForIntro()
	if self._introHold or self._introReleased then
		return
	end
	self._introHold = true
	local enter = enterPivot()
	if enter then
		self:_put(enter, true)
	end
end

--[=[
	The joining cutscene's cue: the train, kept back at TrainStart since the
	player joined, comes in -- driving to wherever the server's is, if it is
	coming in or at the station; anything else, straight there. From then on
	it follows the server's train as always. Once only; after that, nothing.
]=]
function TrainController:ReleaseIntro()
	if not self._introHold then
		return
	end
	self._introHold = false
	self._introReleased = true

	-- Not drawn yet (TrainStart had not streamed in): put where it is now
	if not self._visualDrawn then
		self:_place(true)
		return
	end
	local state = workspace:GetAttribute("TrainState")
	if state == "Arriving" or state == "AtStation" then
		self:_place(false)
		-- Heard coming in, through the cutscene's hush on everything else
		self:_playArrival(true)
	else
		self:_place(true)
	end
end

--[=[
	Rolls the visual's wheels by however far the visual actually moved each frame,
	so they turn with the spring rather than with the server's jumps, and stop when
	the train does.

	The axle is worked out from the direction of travel each frame (up x forward,
	flat on the ground), so it holds whichever way the train faces.
]=]
function TrainController:_startWheelRoll(visual: Model, visualPart: BasePart)
	if self._wheelRoll then
		self._wheelRoll:Disconnect()
		self._wheelRoll = nil
	end

	local wheels = collectWheels(visual)
	if #wheels == 0 then
		return
	end

	local lastPosition = visualPart.Position

	self._wheelRoll = RunService.Heartbeat:Connect(Profiler.wrap("Train.Wheels", function()
		if not visual.Parent then
			return
		end

		local position = visualPart.Position
		local delta = position - lastPosition
		lastPosition = position

		local flat = Vector3.new(delta.X, 0, delta.Z)
		local distance = flat.Magnitude
		if distance < 1e-3 or distance > WHEEL_MAX_STEP then
			return
		end

		local axle = Vector3.yAxis:Cross(flat.Unit)

		for _, wheel in wheels do
			local localAxle = wheel.part.CFrame:VectorToObjectSpace(axle)
			local turn = CFrame.fromAxisAngle(localAxle, distance / wheel.radius)
			local inverse = turn:Inverse()
			for _, entry in wheel.joints do
				entry.joint[entry.side] = inverse * entry.joint[entry.side]
			end
		end
	end))

	if self._visualTrove then
		self._visualTrove:Add(self._wheelRoll)
	end
end

-- Clones and positions the level's TrainVisual. Split out of the tag
-- observer so it can run either once (initial spawn) or again after the old
-- visual finishes shrinking away.
function TrainController:_spawnTrainVisual()
	-- The last one's watches gone with it (an upgrade has already shrunk it
	-- away; two spawns at once leave one)
	if self._visualTrove then
		self._visualTrove:Destroy()
	end
	local trove = Trove.new()
	self._visualTrove = trove

	-- The highest model there is at or under this level: the train has more
	-- levels than models
	local models = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Train")
	local holder = nil
	for level = self._level, 0, -1 do
		holder = models:FindFirstChild(tostring(level))
		if holder then
			break
		end
	end
	local visual = (holder or models:WaitForChild(tostring(self._level))):WaitForChild("TrainVisual"):Clone()
	-- Only the appearance: players walk through it, and nothing in it falls
	ignorePlayerCollisions(visual)
	-- The train drawn: its TrainSell platform is where barrels are sold
	-- (trainSell). Marked before it is in the world, so the platform's tag is
	-- seen as this train's the moment it is.
	visual:SetAttribute(trainSell.LIVE_ATTRIBUTE, true)
	-- Into the world once it is known where the server's train is (_put)
	self._visual = visual
	self._visualDrawn = false
	trove:Add(visual)

	-- How far this level's model is turned inside its own file, from an
	-- Orientation attribute on it. Degrees about Y, missing means none.
	--
	-- The station decides which way the train faces; this only corrects for how
	-- the asset was built, so a carriage modelled the other way round is one
	-- number rather than a rebuild. Per level, since each is its own model.
	self._visualYaw = modelYawCorrection(visual)
	self._visualLift = modelLift(visual)
	self._visualMargin = modelMargin(visual)
	-- None until the track's ends have streamed in (_markersArrived)
	self._visualBack = modelBackwards(visual) or Vector3.zero

	local visualPart = visual.PrimaryPart or visual:FindFirstChildWhichIsA("BasePart")
	self._visualPart = visualPart
	trove:Add(function()
		Spr.stop(visualPart)
	end)

	-- Start in sync, no fly-in from origin. The turn is composed in the station's
	-- frame, the margin in the turned frame after it, and the lift in the world's.
	-- Kept back at TrainStart instead while the joining cutscene holds it -- not
	-- drawn at all till TrainStart is in, never where the server's model waits
	-- under the map. Else where the server's train is (_place).
	if self._introHold then
		local enter = enterPivot()
		if enter then
			self:_put(enter, true)
		end
	else
		self:_place(true)
	end
	self:_startWheelRoll(visual, visualPart)
end

-- Shrinks the current visual away with Spr, then destroys it and spawns the
-- new level's visual once the shrink completes (same treatment as Tank/Drill)
function TrainController:_swapTrainVisual()
	-- None standing to shrink away: the new one straight in
	local oldVisual = self._visual
	if not (oldVisual and self._visualDrawn) then
		self:_spawnTrainVisual()
		return
	end

	-- The button stays grey from here until the new model is standing, so
	-- it cannot be pressed again while this level-up is still playing
	local release = UpgradeLock.hold("UpgradeTrain")

	-- Not where barrels are sold any more while it shrinks away: the new one's
	-- platform is, the moment it stands (trainSell)
	oldVisual:SetAttribute(trainSell.LIVE_ATTRIBUTE, nil)

	-- No spin: the train follows its station every frame, and turning it
	-- here would fight that
	playUpgradeSwap(oldVisual, function()
		self:_spawnTrainVisual()
		return self._visual
	end, { level = self._level, spin = false }, release)
end

function TrainController:onInit()
	-- The Cutscene place's cutscene: the train parked at the station, not held
	-- back (HoldForIntro does that at the switch)
	if OnboardingPhase.isCutscene() then
		self._introHold = false
	end

	increaseTrainModel:On(function(level)
		-- Down a level: the Cutscene place's top train put back for the
		-- tutorial, under the switch's black (TrainService:ResetForTutorial) --
		-- the new one straight in, no level-up played
		local down = level < self._level
		self._level = level
		if down then
			self:_spawnTrainVisual()
		else
			self:_swapTrainVisual()
		end
	end)

	Observers.observeCharacter(function(player, character)
		if player == LocalPlayer then
			self._character = character
		end
		return function() end
	end)

	--[=[
		The server's train: a lone part it moves along the track
		(TrainService), followed only where the state and the markers cannot
		say (_place). The map streams, so it can come and go, and its part
		with it: whatever part of it is in is watched, and the drawn train
		lives on without it (_spawnTrainVisual, from the start).
	]=]
	Observers.observeTag("Train", function(model)
		self._serverModel = model

		local watches = {}
		local function watch(descendant: Instance)
			if not descendant:IsA("BasePart") then
				return
			end
			table.insert(
				watches,
				descendant:GetPropertyChangedSignal("CFrame"):Connect(function()
					self:_place()
				end)
			)
			-- In now: where it stands is known
			self:_place()
		end
		for _, descendant in model:GetDescendants() do
			watch(descendant)
		end
		table.insert(watches, model.DescendantAdded:Connect(watch))

		return function()
			for _, connection in watches do
				connection:Disconnect()
			end
			if self._serverModel == model then
				self._serverModel = nil
			end
		end
	end, { workspace })
end

--[=[
	The local player's bones sold at the BonesSell platform: the grinder's
	sack out into the hands at once (BoneGrind.windUp), heaved onto the
	train's next free slot once the server agrees -- the slot it names --
	or put away if it does not.
]=]
function TrainController:_sellBones()
	if self._sellingBones then
		return
	end
	if not self._running then
		notifyError("The train is not at the station!")
		return
	end
	if (tonumber(LocalPlayer:GetAttribute("Bones")) or 0) < 1 then
		notifyError("You have no bones to sell! Zombies drop them.")
		return
	end
	self._sellingBones = true

	local cargo = shared("TrainCargoController")
	local place: number? = nil
	local wound = BoneGrind.windUp(
		LocalPlayer,
		noMachine,
		cargo:SackTarget(function()
			return place
		end)
	)
	sellBonesRpc
		:Request()
		:andThen(function(payout, slot)
			self._sellingBones = false
			payout = tonumber(payout)
			if payout then
				if type(slot) == "number" then
					place = slot
					-- Kept for the sack in the hands; with no throw playing, it is
					-- simply put there (TrainCargoController's fill)
					if wound then
						cargo:HoldSack(slot)
					end
				end
				if wound then
					wound:confirm(payout)
				end
				notifyInfo(("Bones sold for $%s!"):format(money(payout)))
			else
				if wound then
					wound:refuse()
				end
				notifyError("You can't sell bones right now!")
			end
		end)
		:catch(function(err)
			self._sellingBones = false
			if wound then
				wound:refuse()
			end
			warn("Request failed:", err)
		end)
end

function TrainController:onStart()
	-- The track's markers can stream in after the train is drawn: placed again
	-- with them (_markersArrived)
	trainMarkers.onAdded(function()
		self:_markersArrived()
	end)

	-- The train drawn from the start, whether or not the server's model has
	-- streamed in (_place); an upgrade's level swaps it later. At the level it
	-- is at: the event only comes with an upgrade, and one before this client
	-- listened -- the Cutscene place's train, bought to the top as its server
	-- starts (CutsceneService) -- would otherwise be drawn at level 0
	task.spawn(function()
		if not self._visual then
			local level = workspace:GetAttribute("TrainLevel")
			if type(level) == "number" then
				self._level = level
			end
			self:_spawnTrainVisual()
		end
	end)

	-- The Cutscene place gone on to the tutorial: held back for its intro
	OnboardingPhase.changed(function(phase)
		if phase == OnboardingPhase.TUTORIAL then
			self:HoldForIntro()
		end
	end)

	Observers.observeAttribute(workspace, "TrainState", function(state)
		self._trainState = state

		-- Where the train goes, from its state (_place): every run coming in
		-- from TrainStart, wherever the last one was left
		if not self._introHold and state == "Arriving" then
			local enter = enterPivot()
			if enter then
				self:_put(enter, true)
			end
		end
		self:_place()

		-- Heard from the train itself, so it comes and goes with it. Not while the
		-- joining cutscene holds it back at TrainStart: it is not moving, and
		-- the cutscene sounds it coming in as it brings it in (ReleaseIntro).
		local train = self._visualPart
		if not self._introHold and train and train.Parent then
			if state == "Arriving" then
				self:_playArrival()
			elseif state == "Departing" then
				-- Its whistle alone: the steam and chugging of pulling away
				-- (TrainDepart) drowned it
				SoundController:Play("TrainWhistle", train, { gap = 2 })
			end
		end

		-- Selling is open only while the train waits at the station, buying oil
		-- at workspace:GetAttribute("TrainPrice") a unit
		if state == "Arriving" or state == "Departing" then
			self._running = false
		elseif state == "AtStation" then
			self._running = true
		end

		return function() end
	end)

	-- No price board by the track any more (Assets.TrainPanel's Panel, drawn
	-- by TrainBoard): the map's SELL OIL board is it, its RESET NOW the new
	-- price (the user, 12-02: "no need for the Panel anymore";
	-- SellOilPanelController)

	--[=[
		Selling is a prompt on the train's platform, tagged TrainSell (the user,
		12-02), the barrels thrown onto it (BarrelSell). Only the platform on the
		train drawn (trainSell.isLive) -- not the level models it is cloned from,
		nor a copy standing in the map. It comes and goes with the train: a new
		level's train brings its own.
	]=]
	Observers.observeTag(trainSell.TAG, function(platform: Instance)
		if not trainSell.isLive(platform) then
			return nil
		end
		local part = trainSell.partOf(platform)
		if not part then
			warn(
				("TrainController: '%s' is tagged %s but has no part to put the sell prompt on"):format(
					platform:GetFullName(),
					trainSell.TAG
				)
			)
			return nil
		end

		local alive = true

		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "SellPrompt"
		prompt.ActionText = SELL_ACTION_TEXT
		prompt.ObjectText = "Train"
		prompt.RequiresLineOfSight = false
		prompt.Enabled = false
		-- Twice the usual reach: the platform is up on the train, out of the
		-- usual reach from beside it
		-- (the user, 12-02: "the problem ... is the distance, increase the
		-- distance for it"). BarrelSell.SELL_REACH follows this.
		prompt:SetAttribute("ReachMultiplier", SELL_REACH_MULTIPLIER)
		-- Used with a barrel in hand, which otherwise rules out every prompt
		prompt:SetAttribute("UsableWithBarrel", true)
		-- Looked at and away from with a whoosh (PromptHighlightController)
		prompt:SetAttribute("ProximitySounds", true)
		-- Pressed by the click itself, no hold (PromptHighlightController's
		-- PressOnClick; the user, 12-07: "for fill barrel and sell oil
		-- actions remove the 0.7s wait time")
		prompt:SetAttribute("PressOnClick", true)
		-- Looked at by the platform itself, never by the model round it: with
		-- the tag on a part loose in the train, that would be the whole train
		local hitTarget = Instance.new("ObjectValue")
		hitTarget.Name = "HitTarget"
		hitTarget.Value = platform
		hitTarget.Parent = prompt
		PromptSetup.apply(prompt)
		-- The part it is on, where Roblox shows it from, can be off screen
		-- while another end of the platform is looked at: pressed through
		-- PromptSetup, so a finished hold always sells
		PromptSetup.onPress(prompt, function()
			if not self._running then
				notifyError("The train is not at the station!")
			elseif not PetrolController:PlayerHasbarrel(LocalPlayer) then
				notifyError("You have no barrel to sell! Fill one at the tank.")
			else
				-- What is in hand: onto the train (the stacker's are sold by its
				-- own SELL board)
				PetrolController:SellBarrel(LocalPlayer)
			end
		end)
		prompt.Parent = part

		-- There to be used while the train is in, barrel or not: pressed
		-- empty-handed, it says a barrel is missing (above). Not on a train
		-- shrinking away for the next level's. The price on it follows the
		-- train's price, the barrel, the class and totems.
		task.spawn(function()
			while alive and prompt.Parent do
				local usable = self._running and trainSell.isLive(platform)
				if prompt.Enabled ~= usable then
					prompt.Enabled = usable
				end
				local text = sellText()
				if prompt.ActionText ~= text then
					prompt.ActionText = text
				end
				task.wait(0.1)
			end
		end)

		return function()
			alive = false
			prompt:Destroy()
		end
	end, { workspace })

	-- The bones' platform, on the last train only: a prompt on it as on the
	-- barrels' (BONES_TAG, _sellBones)
	Observers.observeTag(BONES_TAG, function(platform: Instance)
		if not trainSell.isLive(platform) then
			return nil
		end
		local part = trainSell.partOf(platform)
		if not part then
			warn(
				("TrainController: '%s' is tagged %s but has no part to put the prompt on"):format(
					platform:GetFullName(),
					BONES_TAG
				)
			)
			return nil
		end

		local alive = true
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "SellBonesPrompt"
		prompt.ActionText = BONES_ACTION_TEXT
		prompt.ObjectText = "Train"
		prompt.RequiresLineOfSight = false
		prompt.Enabled = false
		-- As far as the barrels' prompt reaches, and looked at by the platform
		-- itself, as it is (above)
		prompt:SetAttribute("ReachMultiplier", SELL_REACH_MULTIPLIER)
		prompt:SetAttribute("ProximitySounds", true)
		local hitTarget = Instance.new("ObjectValue")
		hitTarget.Name = "HitTarget"
		hitTarget.Value = platform
		hitTarget.Parent = prompt
		PromptSetup.apply(prompt)
		-- Pressed through PromptSetup, as the barrels' is (above)
		PromptSetup.onPress(prompt, function()
			self:_sellBones()
		end)
		prompt.Parent = part

		-- There while the train is in, bones or not: pressed with none, it says
		-- so. What it would pay follows the bones, the class and the totems.
		task.spawn(function()
			while alive and prompt.Parent do
				local usable = self._running and trainSell.isLive(platform)
				if prompt.Enabled ~= usable then
					prompt.Enabled = usable
				end
				local text = bonesText()
				if prompt.ActionText ~= text then
					prompt.ActionText = text
				end
				task.wait(0.1)
			end
		end)

		return function()
			alive = false
			prompt:Destroy()
		end
	end, { workspace })
end

return TrainController
