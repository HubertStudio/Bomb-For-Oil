--!nonstrict

--[=[
	The way into the game, the first time a character spawns on joining: black,
	then the map's cutscene -- a first sound rising as the camera sets off, the
	cutscene's music once it cuts off -- then the shot round the character and
	in behind it, where third person looks from, black bars over the top and
	bottom of the screen the whole way.

	  - The cutscene: the camera through the parts in workspace.Cutscene, P1 to
	    PN, exactly on each as it reaches it, at each one's Speed on to the
	    next (CutscenePath) -- coming up out of the black, and into it again
	    once it has come to rest on the last.
	  - The shot: the world coming up out of the black again, blurred and
	    drained of colour, seen from a little way off the player's character --
	    behind it and above, from a random side -- drifting slowly round it
	    whichever way it was given, then settling in behind it and over it,
	    THIRD_PERSON_ZOOM back, looking at it the way it faces: third person
	    (the user, 11-20: "start as third person instead of first person").
	    INTRO_TIME long, the bars sliding away at its end as the camera becomes
	    the player's again.

	No Cutscene, or nothing in it, and the shot comes straight out of the
	black. Anything after the first spawn is the respawn screen's business.
	All of it on this client.

	While it plays the camera is its own (Scriptable) -- the mouse turns
	nothing -- the character stands still, and there is no UI at all: not the
	game's, not Roblox's own (the items bar, chat, the top bar), no prompts,
	no labels floating in the world (_hideUI). It ends exactly where Roblox's
	third person puts the camera at THIRD_PERSON_ZOOM, looking the way the
	character faces, and Roblox's camera carries straight on from there.
]=]

local ContentProvider = game:GetService("ContentProvider")
local Profiler = shared("Profiler")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")

local FpsCamera = shared("FpsCamera")
local CutscenePath = shared("CutscenePath")
local TrainController = shared("TrainController")
local preloadAudio = shared("preloadAudio")
local SoundCatalog = shared("SoundCatalog")
local SoundController = shared("SoundController")
local zoomCameraTo = shared("zoomCameraTo")

local LocalPlayer = Players.LocalPlayer

--[=[
	The map's cutscene: the parts in workspace.Cutscene, or in a model of that
	name inside it, there by CUTSCENE_WAIT after the character is -- a
	Persistent model, so it is sent whole, not streamed in part by part. Under the black, the camera waits on
	the first part until the world it opens on has come in (_awaitWorld), and
	sets off the moment the black starts to lift, over CUT_FADE_IN -- the same
	opening every time. It goes into the black again before it reaches the
	last part: all black CUT_END_EARLY before it would, having gone into it
	over CUT_FADE_OUT.
]=]
local CUTSCENE_NAME = "Cutscene"
local CUTSCENE_WAIT = 5
local CUT_FADE_IN = 1.2
local CUT_END_EARLY = 0.6
local CUT_FADE_OUT = 0.8

-- The cutscene's music, once the first sound (FIRST_SOUND) has cut off.
-- Should the intro end while any of the intro's music still plays -- broken
-- off part way -- that fades out over CUT_MUSIC_FADE, out of the way of the
-- music the game starts with (MusicController).
local CUT_MUSIC = "CutsceneIntro"
local CUT_MUSIC_FADE = 1

-- Before it, from the moment the camera sets off on the cutscene: a riser that
-- cuts off FIRST_SOUND_CUT seconds into it as uploaded -- its first 1.5 s cut
-- off there (catalog.json) -- when the cutscene's music comes in. At
-- FIRST_SOUND_VOLUME of the catalog's level, so it peaks just under the music
-- it runs into. The music is never kept waiting on it longer than
-- FIRST_SOUND_WAIT, nor at all once FIRST_SOUND_LOAD has gone by without it
-- loading.
local FIRST_SOUND = "FirstSound"
local FIRST_SOUND_CUT = 3.08
local FIRST_SOUND_VOLUME = 0.6
local FIRST_SOUND_LOAD = 3
local FIRST_SOUND_WAIT = 10

-- The shot's music, from SHOT_MUSIC_EARLY before the shot starts -- the
-- cutscene's last moment, in the black -- swelling in (SoundFades): a riser,
-- its quiet start cut off as uploaded, that stops dead just before the camera
-- comes into the eyes -- at SHOT_MUSIC_VOLUME of the catalog's level, under
-- which its swell rode over everything
local SHOT_MUSIC = "CutsceneSpawnIntro"
local SHOT_MUSIC_VOLUME = 0.4
local SHOT_MUSIC_EARLY = 0.2

-- The part the camera reaches as the train sets off to come in: on joining,
-- the train is held back until then (TrainController:ReleaseIntro). Without
-- such a part, or without a cutscene, it comes in straight away. P4 since
-- 12-03 (the user: "start the train movement when the Cutscenepath camera
-- reaches P3", then "P4 instead of P3"); was P6.
local TRAIN_CUE = "P4"

-- Waiting on the world the cutscene opens on: at most LOAD_WAIT seconds, for
-- the game to have loaded and LOAD_SETTLE frames in a row with no asset left
-- to fetch
local LOAD_WAIT = 0--3
local LOAD_SETTLE =0 --10

-- All black for this long more, every time, before the black starts to lift:
-- the map given time to load
local BLACK_WAIT = 1

-- The most the cutscene or the shot moves on in one frame, in seconds: a
-- frame that takes longer -- a hitch -- slows it down rather than skipping it
-- ahead
local MAX_STEP = 1 / 20

-- Where the camera's focus is kept through the cutscene: this far ahead of
-- it, so what it looks at is drawn in full detail
local FOCUS_AHEAD = 20

-- The whole shot, in seconds: the black to the camera back in the player's hands
local INTRO_TIME = 4.2

-- All black for this long once the shot starts, then fading off over BLACK_FADE
local BLACK_HOLD = 0.3
local BLACK_FADE = 1.1

-- How blurred the world comes up: all of it until BLUR_FROM, clear by
-- BLUR_CLEAR -- a pair of eyes finding their focus
local BLUR = 28
local BLUR_FROM = 0.5
local BLUR_CLEAR = 3

--[=[
	Its colour: drained (SATURATION), darker (BRIGHTNESS), a little harder
	(CONTRAST) and cold (TINT) at first, the world's own again by COLOR_CLEAR.
]=]
local SATURATION = -0.85
local BRIGHTNESS = -0.25
local CONTRAST = 0.15
local TINT = Color3.fromRGB(205, 220, 255)
local COLOR_CLEAR = 3.3

-- Black bars over the top and bottom of the screen, each BARS of its height,
-- slid off over the last BARS_OUT seconds
local BARS = 0.1
local BARS_OUT = 0.8

-- The sound effects, silent through the intro, come back up over this many
-- seconds as it ends, rather than all at once
local SFX_FADE_IN = 1.5

--[=[
	Where the shot runs, round where the camera looks at the character from
	(subjectOf: its head, as Roblox's camera finds it). It starts DISTANCE
	studs out and HEIGHT up, round from straight behind by up to SPREAD degrees
	either side, and drifts DRIFT degrees on round -- whichever way it was
	given -- coming DRIFT_IN closer and DRIFT_DOWN lower. Then it comes round
	behind the character and settles where third person looks from:
	THIRD_PERSON_ZOOM back (Roblox's own first distance), THIRD_PERSON_PITCH
	degrees up, the last of the way drawn back APPROACH_SHORT studs along that
	very line, so it comes to rest without turning. Out there it looks
	AIM_AHEAD studs past the character, the way it faces -- at it, and at
	what lies ahead -- and at it by the end, where the player's camera looks.
]=]
local DISTANCE_MIN, DISTANCE_MAX = 8.5, 10.5
local HEIGHT_MIN, HEIGHT_MAX = 2.6, 3.6
local SPREAD = 75
local DRIFT = 28
local DRIFT_IN = 1.5
local DRIFT_DOWN = 0.5
local THIRD_PERSON_ZOOM = 12.5
local THIRD_PERSON_PITCH = math.rad(15)
local APPROACH_SHORT = 2
local AIM_AHEAD = 1.5

-- How much later than an even pace the camera gets going: the first stretch a
-- slow drift, then the glide round, then settling in behind
local LAG = 1.5

-- How many starts are tried, for the one the world leaves most room; and how
-- far short of anything in the way the camera stops
local TRIES = 12
local CLEARANCE = 1

-- How narrow the view starts, in degrees, opening out to the camera's own as
-- it comes in
local FOV_START = 50

-- Tipped by up to ROLL degrees at the start and unsteady by up to SHAKE --
-- someone holding it -- both gone by the end
local ROLL = 5
local SHAKE = 0.5

-- Handed back in third person, as RealismHelper starts each life in it: the
-- zoom closed onto where the shot ended for a moment, then opened back up
local ZOOM_SETTLE_TIME = 0.15

-- Waited on under the black before anything starts, at most: the character's
-- own look, and the world round it and round every part of the cutscene. No
-- camera taken by GIVE_UP, and the black lifts without, LIFT_TIME long.
local APPEARANCE_WAIT = 2
local STREAM_WAIT = 2
local GIVE_UP = 20
local LIFT_TIME = 0.4

-- Roblox's own UI tried every CORE_RETRY seconds, CORE_TRIES times, until it
-- lets itself be hidden
local CORE_RETRY = 0.25
local CORE_TRIES = 40

local GUI_NAME = "SpawnIntro"
-- What shrinks a screen or a label away for the shot
local HIDE_NAME = "SpawnIntroHide"
local BIND_NAME = "SpawnIntro"
-- After the camera scripts, as every other shot that takes the camera
local BIND_PRIORITY = Enum.RenderPriority.Camera.Value + 3

local rng = Random.new()

local function smootherstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * x * (x * (x * 6 - 15) + 10)
end

-- How far `t` is from `from` to `to`, 0 to 1 -- either way round
local function span(t: number, from: number, to: number): number
	return math.clamp((t - from) / (to - from), 0, 1)
end

local function bezier(a: Vector3, b: Vector3, c: Vector3, d: Vector3, u: number): Vector3
	local v = 1 - u
	return a * (v * v * v) + b * (3 * v * v * u) + c * (3 * v * u * u) + d * (u * u * u)
end

-- `look` laid flat, or nil if it points straight up or down
local function flat(look: Vector3): Vector3?
	local level = Vector3.new(look.X, 0, look.Z)
	if level.Magnitude < 1e-3 then
		return nil
	end
	return level.Unit
end

--[=[
	Where Roblox's camera looks at the character from: its root, raised to its
	head as the camera scripts raise it (BaseCamera:GetSubjectPosition -- 1.5
	studs, more for a scaled R15 root), with its CameraOffset. The shot ends
	looking at this very spot, so the player's camera takes over without a jump.
]=]
local function subjectOf(humanoid: Humanoid, root: BasePart): Vector3
	local height = Vector3.new(0, 1.5, 0)
	if humanoid.RigType == Enum.HumanoidRigType.R15 then
		height = if humanoid.AutomaticScalingEnabled
			then Vector3.new(0, 1.5 + (root.Size.Y - 2) / 2, 0)
			else Vector3.new(0, 2, 0)
	end
	return root.CFrame.Position + root.CFrame:VectorToWorldSpace(height + humanoid.CameraOffset)
end

-- Straight behind the character and over it, `distance` back along a view
-- tipped THIRD_PERSON_PITCH down: the way the character faces is -Z
local function behind(distance: number): Vector3
	return Vector3.new(0, math.sin(THIRD_PERSON_PITCH) * distance, math.cos(THIRD_PERSON_PITCH) * distance)
end

-- `character`'s head, and what is worn on it, `fade` out of sight: the parts
-- first person hides
local function fadeHead(character: Model, fade: number)
	for _, descendant in character:GetDescendants() do
		if (descendant:IsA("BasePart") or descendant:IsA("Decal")) and FpsCamera:IsValidPartToModify(descendant) then
			descendant.LocalTransparencyModifier = fade
		end
	end
end

-- The world round every one of `positions`, asked for all at once and
-- waited on together for at most STREAM_WAIT -- where it streams at all
local function streamAround(positions: { Vector3 })
	if not workspace.StreamingEnabled then
		return
	end
	local pending = #positions
	for _, position in positions do
		task.spawn(function()
			pcall(LocalPlayer.RequestStreamAroundAsync, LocalPlayer, position, STREAM_WAIT)
			pending -= 1
		end)
	end
	local since = os.clock()
	while pending > 0 and os.clock() - since < STREAM_WAIT do
		task.wait()
	end
end

-- The player's controls (the PlayerModule's), to hold the character still by
local function controlsOf()
	local scripts = LocalPlayer:WaitForChild("PlayerScripts", 5)
	local module = scripts and scripts:WaitForChild("PlayerModule", 5)
	if not (module and module:IsA("ModuleScript")) then
		return nil
	end
	local ok, playerModule = pcall(require, module)
	if not ok or not playerModule then
		return nil
	end
	local got, controls = pcall(playerModule.GetControls, playerModule)
	return if got then controls else nil
end

-- How far back third person starts, within what the player may zoom to
local function thirdPersonZoom(): number
	return math.clamp(THIRD_PERSON_ZOOM, LocalPlayer.CameraMinZoomDistance, LocalPlayer.CameraMaxZoomDistance)
end

--[=[
	The camera back to Roblox's camera scripts, in third person `distance`
	back -- where the shot ended -- through zoomCameraTo, as RealismHelper
	starts each life. The way it looks it keeps: Roblox's camera turns from
	the one it finds.
]=]
local function handBack(camera: Camera, cameraType: Enum.CameraType, distance: number)
	-- Switched back first: only a camera that is running takes the zoom below
	camera.CameraType = if cameraType == Enum.CameraType.Scriptable then Enum.CameraType.Custom else cameraType
	zoomCameraTo(distance, ZOOM_SETTLE_TIME)
end

--[=[
	The black, and the bars over it: a screen over everything else, the whole
	of it, past the top bar and any notch.
]=]
local function buildScreen()
	local gui = Instance.new("ScreenGui")
	gui.Name = GUI_NAME
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.DisplayOrder = 10000
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	-- Not one for UIController:Start to switch on: it is up while it is wanted
	gui:SetAttribute("ManualEnable", true)

	local function cover(name: string, size: UDim2, position: UDim2, anchor: Vector2, zIndex: number): Frame
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.BackgroundColor3 = Color3.new(0, 0, 0)
		frame.BorderSizePixel = 0
		frame.Size = size
		frame.Position = position
		frame.AnchorPoint = anchor
		frame.ZIndex = zIndex
		frame.Parent = gui
		return frame
	end

	local black = cover("Black", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), Vector2.zero, 2)
	local top = cover("Top", UDim2.fromScale(1, BARS), UDim2.fromScale(0, 0), Vector2.zero, 1)
	local bottom = cover("Bottom", UDim2.fromScale(1, BARS), UDim2.fromScale(0, 1), Vector2.new(0, 1), 1)
	return gui, black, top, bottom
end

--[=[
	Where the shot runs, round `middle` (subjectOf): where it starts, where it
	drifts to, and where it comes round behind and settles, `distance` back --
	each an offset in the way the character faces, so they go with it should
	it still be settling onto the ground. The start is the best of TRIES at
	random: the one the world cuts shortest the least, and never, if any will
	do, one that runs through something. Where it settles is brought in short
	of anything behind the character, as Roblox's camera would be.
]=]
local function planShot(middle: Vector3, facing: Vector3, distance: number)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local characters = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(characters, player.Character)
		end
	end
	params.FilterDescendantsInstances = characters

	local turn = CFrame.lookAt(Vector3.zero, facing)

	-- `offset` brought in short of anything between it and the head, and by
	-- how much
	local function clear(offset: Vector3): (Vector3, number)
		local hit = workspace:Raycast(middle, turn:VectorToWorldSpace(offset), params)
		if not hit then
			return offset, 0
		end
		local reach = math.max(hit.Distance - CLEARANCE, 0.5)
		return offset.Unit * reach, offset.Magnitude - reach
	end

	-- Whether nothing stands between one offset and the other
	local function open(from: Vector3, to: Vector3): boolean
		local a = middle + turn:VectorToWorldSpace(from)
		local b = middle + turn:VectorToWorldSpace(to)
		return workspace:Raycast(a, b - a, params) == nil
	end

	-- Round from straight behind by `angle`: the way the character faces is -Z
	local function around(angle: number, reach: number, height: number): Vector3
		return Vector3.new(math.sin(angle) * reach, height, math.cos(angle) * reach)
	end

	local finish, finishShort = clear(behind(distance))
	local approach, approachShort = clear(behind(math.max(distance - APPROACH_SHORT, 1)))
	local best, bestCost = nil, math.huge
	for _ = 1, TRIES do
		local angle = math.rad(rng:NextNumber(-SPREAD, SPREAD))
		local way = if rng:NextNumber() < 0.5 then -1 else 1
		local out = rng:NextNumber(DISTANCE_MIN, DISTANCE_MAX)
		local height = rng:NextNumber(HEIGHT_MIN, HEIGHT_MAX)

		local start, startShort = clear(around(angle, out, height))
		local drift, driftShort = clear(around(angle + way * math.rad(DRIFT), out - DRIFT_IN, height - DRIFT_DOWN))

		local cost = startShort + driftShort + approachShort + finishShort
		if not open(start, drift) then
			cost += 100
		end
		if not open(drift, approach) then
			cost += 100
		end
		if cost < bestCost then
			best, bestCost = { start = start, drift = drift, approach = approach, finish = finish }, cost
		end
	end

	best.roll = math.rad(rng:NextNumber(-ROLL, ROLL))
	best.phases = {}
	for i = 1, 4 do
		best.phases[i] = rng:NextNumber(0, 2 * math.pi)
	end
	return best
end

local SpawnIntroController = {
	-- Whether the first character has been given its shot
	_claimed = false,
	-- Whether it is over, played out or given up on
	_done = false,
	-- What is waiting for it to be over (OnDone)
	_onDone = {},
	_gui = nil :: any,
	_black = nil :: any,
	_top = nil :: any,
	_bottom = nil :: any,
	-- What it all runs round -- the character -- and what it changed; and the
	-- shot's way, once it starts
	_shot = nil :: any,
	-- Which part is playing, "cutscene" or "shot", and how far into it it is,
	-- in seconds
	_phase = nil :: string?,
	_phaseTime = 0,
	-- The cutscene while it plays: its way, and its parts out of sight
	_cut = nil :: any,
	-- The cutscene's and the shot's music (CUT_MUSIC, SHOT_MUSIC), once started
	_music = {} :: { Sound },
	-- Whether the shot's music has been started (_startShotMusic)
	_shotMusicStarted = false,
	-- The player's controls, while the character is held still
	_controls = nil :: any,
	-- { [LayerCollector]: { scale: UIScale, was: number? } } every screen and
	-- label shrunk away, by what, and what its own UIScale was if that did it
	_hidden = {},
	-- New screens and labels looked out for, while the shot plays
	_watching = {},
	-- { [CoreGuiType]: true } Roblox's own UI put away, and whether its top
	-- bar is
	_core = {},
	_topbar = false,
	-- How the prompts were, and the chat bubbles if they were on
	_prompts = nil :: boolean?,
	_bubbles = nil :: any,
}

--[=[
	`gui`'s contents shrunk away to nothing for the shot, by a UIScale -- its
	own turned down, if it has one. Never switched off: whatever switches a
	screen on or off meanwhile, as the game does at join, is left to, so it
	comes back exactly as the game has it. Switching them off, and guessing
	afterwards which to switch back on, left screens on that the game had put
	away -- and one with a Modal button in it freed the mouse for good.
]=]
function SpawnIntroController:_hide(gui: LayerCollector)
	if gui == self._gui or self._hidden[gui] then
		return
	end
	local scale = gui:FindFirstChildOfClass("UIScale")
	if scale then
		self._hidden[gui] = { scale = scale, was = scale.Scale }
	else
		scale = Instance.new("UIScale")
		scale.Name = HIDE_NAME
		self._hidden[gui] = { scale = scale }
	end
	scale.Scale = 0
	scale.Parent = gui
end

--[=[
	Every bit of UI out of the way of the shot, each to be put back as it was
	(_showUI):

	  - Roblox's own, which is drawn over everything, the black included: the
	    player list, chat, emotes and the rest, and the top bar -- not its
	    health display, which HealthController keeps off for good, nor its
	    items bar, which Satchel switches off for good and stands in for:
	    switched back on at the end, Roblox's bar came up beside Satchel's.
	    Satchel's own is a screen in PlayerGui, put away with the rest below.
	    Tried until it takes: the CoreGui refuses while it is still starting.
	  - Every prompt, and the chat bubbles.
	  - Every screen in PlayerGui, and every label floating in the world,
	    shrunk away (_hide) -- and any that turns up while the shot plays.
]=]
function SpawnIntroController:_hideUI()
	task.spawn(function()
		local pending = {}
		for _, coreType in Enum.CoreGuiType:GetEnumItems() do
			if
				coreType ~= Enum.CoreGuiType.All
				and coreType ~= Enum.CoreGuiType.Health
				and coreType ~= Enum.CoreGuiType.Backpack
			then
				pending[coreType] = true
			end
		end
		local topbar = true
		for _ = 1, CORE_TRIES do
			if self._done then
				return
			end
			for coreType in pending do
				local ok, enabled = pcall(StarterGui.GetCoreGuiEnabled, StarterGui, coreType)
				if ok and not enabled then
					pending[coreType] = nil
				elseif ok and pcall(StarterGui.SetCoreGuiEnabled, StarterGui, coreType, false) then
					pending[coreType] = nil
					self._core[coreType] = true
				end
			end
			if topbar and pcall(StarterGui.SetCore, StarterGui, "TopbarEnabled", false) then
				topbar = false
				self._topbar = true
			end
			if not topbar and next(pending) == nil then
				return
			end
			task.wait(CORE_RETRY)
		end
	end)

	self._prompts = ProximityPromptService.Enabled
	ProximityPromptService.Enabled = false
	local bubbles = TextChatService:FindFirstChildOfClass("BubbleChatConfiguration")
	if bubbles and bubbles.Enabled then
		bubbles.Enabled = false
		self._bubbles = bubbles
	end

	-- Each of `kind` in `root`, now and as it turns up
	local function hideAll(root: Instance, kind: string)
		for _, descendant in root:GetDescendants() do
			if descendant:IsA(kind) then
				self:_hide(descendant)
			end
		end
		table.insert(
			self._watching,
			root.DescendantAdded:Connect(function(descendant)
				if descendant:IsA(kind) then
					self:_hide(descendant)
				end
			end)
		)
	end
	hideAll(LocalPlayer:WaitForChild("PlayerGui"), "LayerCollector")
	hideAll(workspace, "BillboardGui")
end

-- Every bit of UI put away for the shot back as it was
function SpawnIntroController:_showUI()
	for _, connection in self._watching do
		connection:Disconnect()
	end
	table.clear(self._watching)
	for _, hidden in self._hidden do
		if hidden.was then
			hidden.scale.Scale = hidden.was
		else
			hidden.scale:Destroy()
		end
	end
	table.clear(self._hidden)

	for coreType in self._core do
		pcall(StarterGui.SetCoreGuiEnabled, StarterGui, coreType, true)
	end
	table.clear(self._core)
	if self._topbar then
		pcall(StarterGui.SetCore, StarterGui, "TopbarEnabled", true)
		self._topbar = false
	end
	if self._prompts ~= nil then
		ProximityPromptService.Enabled = self._prompts
		self._prompts = nil
	end
	if self._bubbles then
		self._bubbles.Enabled = true
		self._bubbles = nil
	end
end

-- No sound effects from the black to the end of the shot, the cutscene's
-- included -- the train coming in on it too -- and then back up over
-- SFX_FADE_IN. The music goes on.
function SpawnIntroController:_muteSfx(mute: boolean)
	for _, category in SoundController.SFX do
		SoundController:SetMuted(category, mute, if mute then nil else SFX_FADE_IN)
	end
end

--[=[
	`fn` once the intro is over -- played out or given up on -- or at once if
	it already is: for what should only begin as the player is handed the
	game, rather than under the intro's hush (the ambience).
]=]
function SpawnIntroController:OnDone(fn: () -> ())
	if self._done then
		task.spawn(fn)
	else
		table.insert(self._onDone, fn)
	end
end

--[=[
	Ends it, played out or not: the camera back with the camera scripts, in
	third person and at its own width; the effects gone, the UI back, the
	sound effects heard again and the character free. The black, if it is
	still up, lifts rather than vanishing. Then whatever waited for it (OnDone).
]=]
function SpawnIntroController:_finish()
	if self._done then
		return
	end
	self._done = true
	RunService:UnbindFromRenderStep(BIND_NAME)

	local shot = self._shot
	if shot then
		local camera = workspace.CurrentCamera
		if camera then
			camera.FieldOfView = shot.fov
			if camera.CameraType == Enum.CameraType.Scriptable then
				handBack(camera, shot.cameraType, shot.distance or thirdPersonZoom())
			end
		end
		if shot.blur then
			shot.blur:Destroy()
			shot.color:Destroy()
		end
	end

	self:_endCutscene()
	-- The intro's music, any of it the intro was cut short under
	for _, music in self._music do
		if music.Parent then
			TweenService:Create(music, TweenInfo.new(CUT_MUSIC_FADE), { Volume = 0 }):Play()
		end
	end
	table.clear(self._music)
	self:_showUI()
	self:_muteSfx(false)
	-- However it ended, the train is not kept back any longer
	TrainController:ReleaseIntro()
	if self._controls then
		self._controls:Enable()
		self._controls = nil
	end
	for _, fn in self._onDone do
		task.spawn(fn)
	end
	table.clear(self._onDone)

	local gui = self._gui
	self._gui = nil
	if not gui then
		return
	end
	if self._black.BackgroundTransparency >= 1 then
		gui:Destroy()
		return
	end
	local lift = TweenInfo.new(LIFT_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(self._black, lift, { BackgroundTransparency = 1 }):Play()
	TweenService:Create(self._top, lift, { Position = UDim2.fromScale(0, -BARS) }):Play()
	TweenService:Create(self._bottom, lift, { Position = UDim2.fromScale(0, 1 + BARS) }):Play()
	task.delay(LIFT_TIME, function()
		gui:Destroy()
	end)
end

--[=[
	The map's cutscene starting, on the first of its parts. The parts
	themselves are put out of sight: they mark where the camera goes, and are
	not to be seen from it. The character is seen whole should the camera pass
	it -- its head is only hidden from inside it.
]=]
function SpawnIntroController:_beginCutscene(path)
	-- The first sound as the camera sets off, and the cutscene's music once it
	-- cuts off. Music, not one of the sound effects muted for the intro
	-- (_muteSfx).
	local first = SoundController:Play(FIRST_SOUND, nil, { volume = FIRST_SOUND_VOLUME })
	if first then
		table.insert(self._music, first)
	end
	task.spawn(function()
		local since = os.clock()
		while
			first
			and first.Parent
			and first.TimePosition < FIRST_SOUND_CUT
			and (first.IsLoaded or os.clock() - since < FIRST_SOUND_LOAD)
			and os.clock() - since < FIRST_SOUND_WAIT
			and not self._done
		do
			task.wait()
		end
		if self._done then
			return
		end
		local music = SoundController:Play(CUT_MUSIC, nil)
		if music then
			table.insert(self._music, music)
		end
	end)

	local hidden = {}
	for _, knot in path.knots do
		local pieces = knot.instance:GetDescendants()
		table.insert(pieces, knot.instance)
		for _, piece in pieces do
			if piece:IsA("BasePart") or piece:IsA("Decal") then
				piece.LocalTransparencyModifier = 1
				table.insert(hidden, piece)
			end
		end
	end
	fadeHead(self._shot.character, 0)

	-- All black again CUT_END_EARLY before it reaches the last part -- though
	-- never before it has come all the way out of the black
	local ends = math.max(path.arrives - CUT_END_EARLY, CUT_FADE_IN + CUT_FADE_OUT)
	local trainAt = path:reaches(TRAIN_CUE)
	if not trainAt then
		TrainController:ReleaseIntro()
	end
	self._cut = {
		path = path,
		hidden = hidden,
		-- Going into the black, and gone
		fading = ends - CUT_FADE_OUT,
		ends = ends,
		-- When the train is let come in, until it has been
		trainAt = trainAt,
	}
	self._phase = "cutscene"
	self._phaseTime = 0
end

-- The cutscene's parts back as they were
function SpawnIntroController:_endCutscene()
	local cut = self._cut
	if not cut then
		return
	end
	self._cut = nil
	for _, piece in cut.hidden do
		piece.LocalTransparencyModifier = 0
	end
end

--[=[
	The cutscene at `t` seconds in: the camera on its way, coming up out of the
	black at the start and going into it at the end. False once it is over.
]=]
function SpawnIntroController:_cutsceneFrame(t: number): boolean
	local cut = self._cut
	local camera = workspace.CurrentCamera
	local cframe, fov = cut.path:sample(t, self._shot.fov)
	camera.CFrame = cframe
	camera.Focus = cframe * CFrame.new(0, 0, -FOCUS_AHEAD)
	camera.FieldOfView = fov

	-- At TRAIN_CUE: the train sets off to come in
	if cut.trainAt and t >= cut.trainAt then
		cut.trainAt = nil
		TrainController:ReleaseIntro()
	end

	local black = math.max(1 - smootherstep(span(t, 0, CUT_FADE_IN)), smootherstep(span(t, cut.fading, cut.ends)))
	self._black.BackgroundTransparency = 1 - black

	-- The shot's music, SHOT_MUSIC_EARLY ahead of the shot
	if t >= cut.ends - SHOT_MUSIC_EARLY then
		self:_startShotMusic()
	end
	return t < cut.ends
end

-- The shot's music (SHOT_MUSIC), once: ahead of the shot, or with it when
-- there is no cutscene before it
function SpawnIntroController:_startShotMusic()
	if self._shotMusicStarted then
		return
	end
	self._shotMusicStarted = true
	local music = SoundController:Play(SHOT_MUSIC, nil, { volume = SHOT_MUSIC_VOLUME })
	if music then
		table.insert(self._music, music)
	end
end

--[=[
	Under the black, the camera already on the cutscene's first part: waits
	for the world it looks out on to have come in -- the game loaded, and
	LOAD_SETTLE frames in a row with no asset left to fetch -- at most
	LOAD_WAIT. So the cutscene opens on the world drawn in full, and starts
	from the first frame the black lifts on.
]=]
function SpawnIntroController:_awaitWorld()
	local since = os.clock()
	local quiet = 0
	while quiet < LOAD_SETTLE and os.clock() - since < LOAD_WAIT and not self._done do
		RunService.RenderStepped:Wait()
		quiet = if game:IsLoaded() and ContentProvider.RequestQueueSize == 0 then quiet + 1 else 0
	end
end

--[=[
	The shot round the character and in behind it starting, out of the black:
	its way, planned round the character as it stands now, to end where third
	person looks from; and its blur and colour.
]=]
function SpawnIntroController:_beginIntro()
	local shot = self._shot
	local camera = workspace.CurrentCamera
	shot.facing = flat(shot.root.CFrame.LookVector) or shot.facing
	shot.distance = thirdPersonZoom()
	for key, value in planShot(subjectOf(shot.humanoid, shot.root), shot.facing, shot.distance) do
		shot[key] = value
	end

	local blur = Instance.new("BlurEffect")
	blur.Name = "SpawnIntroBlur"
	blur.Size = BLUR
	blur.Parent = camera
	local color = Instance.new("ColorCorrectionEffect")
	color.Name = "SpawnIntroColor"
	color.Saturation = SATURATION
	color.Brightness = BRIGHTNESS
	color.Contrast = CONTRAST
	color.TintColor = TINT
	color.Parent = camera
	shot.blur = blur
	shot.color = color

	self:_startShotMusic()

	self._phase = "shot"
	self._phaseTime = 0
end

--[=[
	One frame of whichever part is playing, the cutscene handing over to the
	shot the moment it is over. False once all of it is, or once there is no
	living character left to end it on.
]=]
function SpawnIntroController:_step(): boolean
	local shot = self._shot
	if not (shot.head.Parent and shot.root.Parent and shot.humanoid.Health > 0) then
		return false
	end

	local t = self._phaseTime
	if self._phase == "cutscene" then
		if self:_cutsceneFrame(t) then
			return true
		end
		self:_endCutscene()
		self:_beginIntro()
		t = 0
	end
	return self:_frame(t) and t < INTRO_TIME
end

--[=[
	The shot at `t` seconds in. False once there is no living character left
	to run round.
]=]
function SpawnIntroController:_frame(t: number): boolean
	local shot = self._shot
	local head, root, camera = shot.head, shot.root, workspace.CurrentCamera
	if not (camera and head.Parent and root.Parent and shot.humanoid.Health > 0) then
		return false
	end

	-- The way the character faced as the shot started, kept: followed every
	-- frame, anything turning the character towards the camera turned the
	-- camera on round it, and it after the camera -- spinning
	local facing = shot.facing
	local turn = CFrame.lookAt(Vector3.zero, facing)
	-- Where the player's camera will look at it from, followed as it settles
	local middle = subjectOf(shot.humanoid, root)

	-- Along the way: slowly at first, then gliding round, then settling in
	-- behind, drawn back along the very line it will look down
	local along = smootherstep(math.clamp(t / INTRO_TIME, 0, 1) ^ LAG)
	local position = bezier(
		middle + turn:VectorToWorldSpace(shot.start),
		middle + turn:VectorToWorldSpace(shot.drift),
		middle + turn:VectorToWorldSpace(shot.approach),
		middle + turn:VectorToWorldSpace(shot.finish),
		along
	)

	-- Watching the character the whole way: a little past it out there, the
	-- way it faces, and right at where the player's camera looks by the end
	local view = CFrame.lookAt(position, (middle + facing * AIM_AHEAD):Lerp(middle, along))

	-- Tipped and unsteady, less and less, until it is the player's own view
	local still = 1 - along
	local shake = math.rad(SHAKE) * still * still
	local phases = shot.phases
	local yaw = shake * (0.6 * math.sin(t * 1.3 + phases[1]) + 0.4 * math.sin(t * 2.3 + phases[2]))
	local pitch = shake * (0.6 * math.sin(t * 1.1 + phases[3]) + 0.4 * math.sin(t * 1.9 + phases[4]))
	camera.CFrame = view * CFrame.Angles(pitch, yaw, shot.roll * still)
	camera.Focus = CFrame.new(middle)
	camera.FieldOfView = FOV_START + (shot.fov - FOV_START) * along

	-- The black lifting, the blur clearing, the colour coming back, the bars
	-- sliding away
	self._black.BackgroundTransparency = smootherstep(span(t, BLACK_HOLD, BLACK_HOLD + BLACK_FADE))
	shot.blur.Size = BLUR * (1 - smootherstep(span(t, BLUR_FROM, BLUR_CLEAR)))
	local grey = 1 - smootherstep(span(t, 0, COLOR_CLEAR))
	shot.color.Saturation = SATURATION * grey
	shot.color.Brightness = BRIGHTNESS * grey
	shot.color.Contrast = CONTRAST * grey
	shot.color.TintColor = Color3.new(1, 1, 1):Lerp(TINT, grey)
	local away = smootherstep(span(t, INTRO_TIME - BARS_OUT, INTRO_TIME))
	self._top.Position = UDim2.fromScale(0, -BARS * away)
	self._bottom.Position = UDim2.fromScale(0, 1 + BARS * away)
	return true
end

--[=[
	All of it for `character`, the first one here. Under the black, the
	character is held still while its look comes in, and the world round it
	and round the cutscene's parts; then the camera is taken, and the
	cutscene and the shot run, every frame, until the camera is handed back.
]=]
function SpawnIntroController:_play(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	local head = character:WaitForChild("Head", 10)
	if self._done then
		return
	end
	if
		not (humanoid and humanoid:IsA("Humanoid"))
		or not (root and root:IsA("BasePart"))
		or not (head and head:IsA("BasePart"))
	then
		self:_finish()
		return
	end

	self._controls = controlsOf()
	if self._controls then
		self._controls:Disable()
	end

	if not LocalPlayer:HasAppearanceLoaded() then
		local loaded = false
		local connection = LocalPlayer.CharacterAppearanceLoaded:Connect(function()
			loaded = true
		end)
		local since = os.clock()
		while not loaded and os.clock() - since < APPEARANCE_WAIT do
			task.wait()
		end
		connection:Disconnect()
	end
	-- The map's cutscene, if it has one, and the world round every part of it
	local folder = workspace:FindFirstChild(CUTSCENE_NAME) or workspace:WaitForChild(CUTSCENE_NAME, CUTSCENE_WAIT)
	-- Its parts in a model of the same name inside it, if kept that way
	local inner = if folder and folder:IsA("Folder")
		then folder:FindFirstChild(CUTSCENE_NAME) or folder:WaitForChild(CUTSCENE_NAME, CUTSCENE_WAIT)
		else nil
	if inner then
		folder = inner
	end
	if
		folder
		and workspace.StreamingEnabled
		and not (folder:IsA("Model") and folder.ModelStreamingMode == Enum.ModelStreamingMode.Persistent)
	then
		-- Streamed like the rest of the world, its parts are only here once the
		-- character is near them: on a live server, most of them not yet
		warn(
			`[SpawnIntro] the cutscene's parts should be in a Model with ModelStreamingMode Persistent (workspace.{CUTSCENE_NAME}.{CUTSCENE_NAME}), or they may not have streamed in yet`
		)
	end
	local path = if folder then CutscenePath.fromFolder(folder) else nil
	local positions = { root.Position }
	if path then
		for _, knot in path.knots do
			table.insert(positions, knot.position)
		end
	end
	streamAround(positions)

	local camera = workspace.CurrentCamera
	if self._done then
		return
	end
	if not camera or LocalPlayer.Character ~= character or humanoid.Health <= 0 or not head.Parent then
		self:_finish()
		return
	end

	self._shot = {
		character = character,
		humanoid = humanoid,
		root = root,
		head = head,
		facing = flat(root.CFrame.LookVector) or flat(camera.CFrame.LookVector) or Vector3.new(0, 0, -1),
		-- The camera as it was, to be put back
		fov = camera.FieldOfView,
		cameraType = camera.CameraType,
	}

	-- The camera all its own: nothing the mouse does turns it. First person's
	-- stand-in head for shadows is only kept in place while first person runs.
	camera.CameraType = Enum.CameraType.Scriptable
	if FpsCamera.MirrorBin then
		FpsCamera.MirrorBin.Parent = nil
	end

	if path then
		-- On the first part, under the black, until the world it opens on is in
		local start, fov = path:sample(0, self._shot.fov)
		camera.CFrame = start
		camera.Focus = start * CFrame.new(0, 0, -FOCUS_AHEAD)
		camera.FieldOfView = fov
		self:_awaitWorld()
	end
	-- All black a while longer, whatever else was waited on, for the map to load
	task.wait(BLACK_WAIT)
	if self._done then
		return
	end
	if path then
		self:_beginCutscene(path)
	else
		TrainController:ReleaseIntro()
		self:_beginIntro()
	end

	local last = os.clock()
	local function step()
		local now = os.clock()
		self._phaseTime += math.min(now - last, MAX_STEP)
		last = now
		local ok, going = pcall(self._step, self)
		if not ok then
			warn("[SpawnIntro] broke off:", going)
			self:_finish()
		elseif not going then
			self:_finish()
		end
	end
	RunService:BindToRenderStep(BIND_NAME, BIND_PRIORITY, Profiler.wrap("Intro.Camera", step))
	step()
end

function SpawnIntroController:onInit()
	-- Black from the very start, before anything of the world shows
	local gui, black, top, bottom = buildScreen()
	self._gui, self._black, self._top, self._bottom = gui, black, top, bottom
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	self:_hideUI()
	self:_muteSfx(true)

	-- The intro's music fetched under the black, so each comes in on its cue
	-- rather than once it has downloaded -- the shot's riser most of all, which
	-- is timed to stop as the shot ends
	task.spawn(function()
		local ids = {}
		for _, key in { FIRST_SOUND, CUT_MUSIC, SHOT_MUSIC } do
			local entry = SoundCatalog[key]
			for _, variant in if entry then entry.Variants else {} do
				table.insert(ids, variant.Id)
			end
		end
		preloadAudio(ids)
	end)

	-- Never left black for good: no shot under way by GIVE_UP, and it lifts
	task.delay(GIVE_UP, function()
		if not self._shot then
			self:_finish()
		end
	end)
end

function SpawnIntroController:onStart()
	local function spawned(character: Model)
		if self._claimed or self._done then
			return
		end
		self._claimed = true
		task.spawn(function()
			local ok, problem = pcall(self._play, self, character)
			if not ok then
				warn("[SpawnIntro] the shot broke off:", problem)
				self:_finish()
			end
		end)
	end

	LocalPlayer.CharacterAdded:Connect(spawned)
	if LocalPlayer.Character then
		spawned(LocalPlayer.Character)
	end
end

return SpawnIntroController
