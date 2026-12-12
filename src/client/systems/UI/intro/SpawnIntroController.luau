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

	In the Cutscene place (OnboardingPhase) the first character is the
	cutscene's, and none of this is for it: nothing is put up or away on
	joining. Its death is the cutscene's end, and all it does is go black --
	at once, the sound effects dying away with it (_blackOut; the user,
	12-08: "i dont want the tutorial death effect, i just want t black
	screen"). The rest comes with the switch to the tutorial
	(CutsceneService): armed as the screen goes black for it (the
	TutorialSwitch attribute) -- the first character spawned after that is
	the one it plays on -- and its black, the UI put away and the hush in
	place as the phase moves on, the game's prompts and hotbar given back
	first (CutsceneController:LetGo). And there it is neither the cutscene
	nor the shot but the character coming to (_wake; the user: "an effect
	like the character is blinking and dizzy"):

	  - Eyes opening out of the black (buildLids): soft black lids from the
	    top and the bottom of the screen, the corners darker while they are
	    half shut -- a heavy slit, shut again; wider, a blink; then open
	    (BLINKS). Seen through the character's own eyes, where first person
	    looks from, the head hanging at first and lifting as they open (the
	    user, 12-08, on the first try: the eye's pointed shape and seeing it
	    from behind the character were what was wrong).
	  - Behind them the world blurred and grey, coming clear, and dizzy --
	    rolling, swaying, its width breathing -- steadying; then the camera
	    drawn back out of the head to where third person looks from, the head
	    showing again, and handed back from there as the shot hands it back.
	    A slow heartbeat under it, dying away.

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
local UserInputService = game:GetService("UserInputService")

local FpsCamera = shared("FpsCamera")
local CutscenePath = shared("CutscenePath")
local TrainController = shared("TrainController")
local preloadAudio = shared("preloadAudio")
local SoundCatalog = shared("SoundCatalog")
local SoundController = shared("SoundController")
local zoomCameraTo = shared("zoomCameraTo")
local OnboardingPhase = shared("OnboardingPhase")
local CutsceneController = shared("CutsceneController")

-- On the player while the screen is black for the switch from the cutscene to
-- the tutorial (CutsceneService): the next character spawned is the one this
-- plays on
local SWITCH_ATTRIBUTE = "TutorialSwitch"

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

--[=[
	The Cutscene place's way into the tutorial instead (_wake): the character
	coming to, WAKE_TIME long from the black to the camera back in the
	player's hands -- after WAKE_SETTLE of black, for the world put back round
	the new character to come in.

	Its eyes (buildLids): how far open, 0 shut to 1 wide, at each of BLINKS'
	times, eased from one to the next -- shut a while; a slit, heavily, and
	shut again; wider, a blink; and open.
]=]
-- Shortened from 6.2 seconds, every beat of it kept (the user, 12-10: one
-- in ten were leaving during it), and the player's own again as the camera
-- comes back out of the head (_wakeFrame), not only once it is all over
local WAKE_TIME = 3.4
-- (the user, 12-10: "for blinking, the black screen is too long": 0.5 before, the eyes shut
-- 0.25 longer, the avatar and the world round it waited for up to 5 + 2 seconds -- now
-- not the avatar, the first person sees none of it, and the world WAKE_STREAM_WAIT)
local WAKE_SETTLE = 0.2
local WAKE_STREAM_WAIT = 0.75
-- Any key, click, tap or button WAKE_SKIP_FROM into it hurries it on: on to
-- WAKE_SKIP_TO, the eyes' last blink, the camera drawn back out of the head
-- right after (the user, 12-10: "any key or tap ends it")
local WAKE_SKIP_FROM = 0.3
local WAKE_SKIP_TO = 1.9
local BLINKS = {
	{ 0, 0 },
	{ 0.1, 0 },
	{ 0.55, 0.3 },
	{ 0.75, 0.24 },
	{ 1.0, 0 },
	{ 1.15, 0 },
	{ 1.55, 0.62 },
	{ 1.7, 0.58 },
	{ 1.8, 0.05 },
	{ 1.9, 0.05 },
	{ 2.3, 1 },
}

--[=[
	The eyelids: black from the top of the screen and from the bottom, each
	fading out over the last LID_SOFT of the screen's height -- smoothly, a
	gradient eased at both ends (LID_STEPS keypoints), so there is no edge or
	ring to see. Shut, they overlap by LID_OVERLAP of it, so not a speck
	shows. While they are half shut the sides darken too, towards the corners
	-- LID_CORNER of the screen's width in from either side, up to
	LID_CORNER_DARK there with the eyes shut, none with them open -- so the
	eye is rounded rather than a slot.
]=]
local LID_SOFT = 0.15
local LID_OVERLAP = 0.01
local LID_STEPS = 12
local LID_CORNER = 0.3
local LID_CORNER_DARK = 0.8

-- Behind them: blurred by WAKE_BLUR, coming clear from WAKE_BLUR_FROM to
-- WAKE_BLUR_CLEAR; drained of colour and darker (WAKE_SATURATION,
-- WAKE_BRIGHTNESS), its own again by WAKE_COLOR_CLEAR
local WAKE_BLUR = 24
local WAKE_BLUR_FROM = 0.8
local WAKE_BLUR_CLEAR = 2.9
local WAKE_SATURATION = -0.7
local WAKE_BRIGHTNESS = -0.12
local WAKE_COLOR_CLEAR = 3

--[=[
	Dizzy: the view rolling by up to DIZZY_ROLL degrees, swaying by DIZZY_YAW
	and DIZZY_PITCH, its width breathing by DIZZY_FOV -- slowly, and never the
	same way twice (each two waves out of step) -- steadying from DIZZY_EASE
	on, still by WAKE_TIME.
]=]
local DIZZY_ROLL = 7
local DIZZY_YAW = 3
local DIZZY_PITCH = 2
local DIZZY_FOV = 4
local DIZZY_EASE = 1.4

--[=[
	Seen through the character's eyes: from where the game's first person
	looks (FpsCamera:GetHeadPosition -- EYE_UP of the head's height over its
	middle, EYE_AHEAD studs in front of it), the way the character faces. The
	head hangs at first, WAKE_HEAD_DOWN degrees and WAKE_SLUMP studs low, and
	lifts as the eyes open, from WAKE_LIFT_FROM to WAKE_LIFT_TO, to
	WAKE_HEAD_LEVEL degrees down.

	Over the last WAKE_PULL seconds the camera is drawn back out of the head
	to the player's own third-person camera -- the very view Roblox's camera
	scripts hold by then (_handOver), not a guess at it. On the way it rises
	over the head rather than going through it: up the head's height and
	WAKE_RISE more as it starts back, and the last of the way back along the
	very line it ends looking down (WAKE_LEAD studs of it), so it comes to
	rest without turning. The head shows again once the camera is clear of
	it: from WAKE_HEAD_CLEAR studs past its own size out from its middle,
	over WAKE_HEAD_FADE more -- while it is still under the view.
]=]
local EYE_UP = 1 / 2.5
local EYE_AHEAD = 1
local WAKE_HEAD_DOWN = 25
local WAKE_HEAD_LEVEL = 6
local WAKE_SLUMP = 0.6
local WAKE_LIFT_FROM = 0.2
local WAKE_LIFT_TO = 2.6
local WAKE_PULL = 1
local WAKE_RISE = 0.8
local WAKE_LEAD = 4
local WAKE_HEAD_CLEAR = 0.25
local WAKE_HEAD_FADE = 0.5

-- A slow heartbeat under it (the low-health one, at WAKE_HEART_SPEED of its
-- own pace): swelling in over WAKE_HEART_IN, dying away from WAKE_HEART_FADE,
-- gone by WAKE_HEART_GONE. In the Music group, as the shot's music is: the
-- sound effects are hushed till the end (_muteSfx).
local WAKE_HEART = "LowHealthHeartbeat"
local WAKE_HEART_SPEED = 0.85
local WAKE_HEART_IN = 0.6
local WAKE_HEART_FADE = 2
local WAKE_HEART_GONE = 3

-- The cutscene's death (_blackOut): black over DEATH_FADE, the sound effects
-- dying away over DEATH_HUSH. Never left black for good: should the tutorial
-- not have come by DEATH_GIVE_UP, the black lifts again.
local DEATH_FADE = 0.35
local DEATH_HUSH = 0.6
local DEATH_GIVE_UP = 30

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
-- The camera scripts' own view put back under the wake-up's (_handOver):
-- before they run, and before anything else just ahead of them looks at it
local RESTORE_NAME = "SpawnIntroRestore"
local RESTORE_PRIORITY = Enum.RenderPriority.Camera.Value - 2

local rng = Random.new()

local function smootherstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * x * (x * (x * 6 - 15) + 10)
end

-- How far `t` is from `from` to `to`, 0 to 1 -- either way round
local function span(t: number, from: number, to: number): number
	return math.clamp((t - from) / (to - from), 0, 1)
end

-- How far open the eyes are `t` seconds into coming to (BLINKS)
local function openAt(t: number): number
	for i = 2, #BLINKS do
		local from, to = BLINKS[i - 1], BLINKS[i]
		if t <= to[1] then
			return from[2] + (to[2] - from[2]) * smootherstep(span(t, from[1], to[1]))
		end
	end
	return BLINKS[#BLINKS][2]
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
local function streamAround(positions: { Vector3 }, longest: number?)
	if not workspace.StreamingEnabled then
		return
	end
	local wait = longest or STREAM_WAIT
	local pending = #positions
	for _, position in positions do
		task.spawn(function()
			pcall(LocalPlayer.RequestStreamAroundAsync, LocalPlayer, position, wait)
			pending -= 1
		end)
	end
	local since = os.clock()
	while pending > 0 and os.clock() - since < wait do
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
	the one it finds. The zoom is held there ZOOM_SETTLE_TIME, or `hold`.
]=]
local function handBack(camera: Camera, cameraType: Enum.CameraType, distance: number, hold: number?)
	-- Switched back first: only a camera that is running takes the zoom below
	camera.CameraType = if cameraType == Enum.CameraType.Scriptable then Enum.CameraType.Custom else cameraType
	zoomCameraTo(distance, hold or ZOOM_SETTLE_TIME)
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

-- What the camera's way is tried against: the world -- not anyone's
-- character, nor anything a character could walk through
local function worldParams(): RaycastParams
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
	return params
end

-- How far down the screen the upper lid reaches when shut, to where it has
-- faded to nothing: past the middle by LID_OVERLAP, then its soft edge
local LID_DEEP = 0.5 + LID_OVERLAP + LID_SOFT

--[=[
	The eyelids, in `gui` over its black (buildScreen): the upper and the
	lower, black as wide as the screen and LID_DEEP of its height, each
	fading out over its inner LID_SOFT (a UIGradient, eased at both ends);
	and the two sides' darkening, from either edge in (LID_CORNER). Where the
	lids are, and how dark the sides, is _setLids' to say.
]=]
local function buildLids(gui: ScreenGui)
	-- Black up to `from` of the way along, then eased all the way to clear
	local function fade(from: number): NumberSequence
		local points = { NumberSequenceKeypoint.new(0, 0) }
		if from > 0 then
			table.insert(points, NumberSequenceKeypoint.new(from, 0))
		end
		for i = 1, LID_STEPS do
			local u = i / LID_STEPS
			table.insert(points, NumberSequenceKeypoint.new(from + (1 - from) * u, smootherstep(u)))
		end
		return NumberSequence.new(points)
	end
	-- `rotation` the way the gradient runs from black to clear: 90 down, 270
	-- up, 0 to the right, 180 to the left
	local function add(name: string, size: UDim2, anchor: Vector2, rotation: number, from: number): Frame
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.BackgroundColor3 = Color3.new(0, 0, 0)
		frame.BorderSizePixel = 0
		frame.Size = size
		frame.AnchorPoint = anchor
		frame.ZIndex = 3
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = rotation
		gradient.Transparency = fade(from)
		gradient.Parent = frame
		frame.Parent = gui
		return frame
	end
	local edge = (LID_DEEP - LID_SOFT) / LID_DEEP
	return {
		upper = add("UpperLid", UDim2.fromScale(1.02, LID_DEEP), Vector2.new(0.5, 1), 90, edge),
		lower = add("LowerLid", UDim2.fromScale(1.02, LID_DEEP), Vector2.new(0.5, 0), 270, edge),
		left = add("LeftCorner", UDim2.fromScale(LID_CORNER, 1.02), Vector2.new(0, 0.5), 0, 0),
		right = add("RightCorner", UDim2.fromScale(LID_CORNER, 1.02), Vector2.new(1, 0.5), 180, 0),
	}
end

--[=[
	Where the camera comes to rest (_wake), round `middle` (subjectOf): where
	third person looks from, `distance` back (behind) -- an offset in the way
	the character faces, brought in short of anything behind it, as Roblox's
	camera would be.
]=]
local function planWake(middle: Vector3, facing: Vector3, distance: number): Vector3
	local turn = CFrame.lookAt(Vector3.zero, facing)
	local offset = behind(distance)
	local hit = workspace:Raycast(middle, turn:VectorToWorldSpace(offset), worldParams())
	if not hit then
		return offset
	end
	return offset.Unit * math.max(hit.Distance - CLEARANCE, 0.5)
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
	local params = worldParams()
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
	-- Whether the next character spawned is the one: at once on joining, but
	-- in the Cutscene place only from the switch to the tutorial on
	_armed = false,
	-- Whether it is that switch's: the character coming to (_wake), not the
	-- cutscene and the shot (_play)
	_waking = false,
	-- Whether its black is up, the UI away and the hush in place (_prepare)
	_prepared = false,
	-- Whether it is over, played out or given up on
	_done = false,
	-- What is waiting for it to be over (OnDone)
	_onDone = {},
	_gui = nil :: any,
	_black = nil :: any,
	_top = nil :: any,
	_bottom = nil :: any,
	-- The eyelids, while the character comes to (buildLids)
	_lids = nil :: any,
	-- What it all runs round -- the character -- and what it changed; and the
	-- shot's way, once it starts
	_shot = nil :: any,
	-- Which part is playing, "cutscene" or "shot" -- or "wake", coming to --
	-- and how far into it it is, in seconds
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
	A wake-up already handed over (_handOver) is left just as the camera
	scripts hold it, with nothing of its own laid on top.
]=]
function SpawnIntroController:_finish()
	-- Over, whichever way: no loading sign left on (CutsceneClient)
	LocalPlayer:SetAttribute("WakeOpening", true)
	if self._done then
		return
	end
	self._done = true
	RunService:UnbindFromRenderStep(BIND_NAME)
	RunService:UnbindFromRenderStep(RESTORE_NAME)
	if self._wakeSkip then
		self._wakeSkip:Disconnect()
		self._wakeSkip = nil
	end

	local shot = self._shot
	if shot then
		local camera = workspace.CurrentCamera
		if camera then
			if shot.handedOver then
				if camera.CameraType ~= Enum.CameraType.Scriptable then
					camera.CFrame = shot.own
					camera.Focus = shot.ownFocus
					camera.FieldOfView = shot.ownFov
				end
			else
				camera.FieldOfView = shot.fov
				if camera.CameraType == Enum.CameraType.Scriptable then
					-- On this character, whatever the camera was left on before
					if shot.humanoid.Parent and camera.CameraSubject ~= shot.humanoid then
						camera.CameraSubject = shot.humanoid
					end
					handBack(camera, shot.cameraType, shot.distance or thirdPersonZoom())
				end
			end
		end
		if shot.blur then
			shot.blur:Destroy()
			shot.color:Destroy()
		end
		if shot.heart then
			shot.heart:Destroy()
		end
		-- The head the wake-up hid, should it have ended before showing it again
		if shot.headHidden then
			shot.headHidden = false
			fadeHead(shot.character, 0)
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
	-- The eyelids go with it
	self._lids = nil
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
	if self._phase == "wake" then
		return self:_wakeFrame(t) and t < WAKE_TIME
	end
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
	The eyes `open`, 0 shut to 1 wide: the upper lid's faded-out edge from
	LID_DEEP down the screen shut to its very top open, the lower's the same
	from the bottom, and the sides as dark as the eyes are shut. All in
	fractions of the screen, so any screen, any shape.
]=]
function SpawnIntroController:_setLids(open: number)
	local lids = self._lids
	if not lids then
		return
	end
	local edge = LID_DEEP * (1 - open)
	lids.upper.Position = UDim2.fromScale(0.5, edge)
	lids.lower.Position = UDim2.fromScale(0.5, 1 - edge)
	local clear = 1 - LID_CORNER_DARK * (1 - open)
	lids.left.BackgroundTransparency = clear
	lids.right.BackgroundTransparency = clear
end

--[=[
	The character coming to, starting with its eyes shut: where its eyes
	look from, against its root -- kept, so the head's own idle sway doesn't
	move them -- and the head put out of sight, the camera being inside it;
	where the camera comes to rest after (planWake), the dizziness's waves
	set going out of step, the world behind the eyes blurred and grey, the
	heartbeat, and the eyelids taking over from the black.
]=]
function SpawnIntroController:_beginWake()
	local shot = self._shot
	local camera = workspace.CurrentCamera
	shot.facing = flat(shot.root.CFrame.LookVector) or shot.facing
	shot.distance = thirdPersonZoom()
	shot.finish = planWake(subjectOf(shot.humanoid, shot.root), shot.facing, shot.distance)
	shot.eye = shot.head.Position + Vector3.new(0, shot.head.Size.Y * EYE_UP, 0) - shot.root.Position
	fadeHead(shot.character, 1)
	shot.headHidden = true
	shot.phases = {}
	for i = 1, 6 do
		shot.phases[i] = rng:NextNumber(0, 2 * math.pi)
	end

	local blur = Instance.new("BlurEffect")
	blur.Name = "SpawnIntroBlur"
	blur.Size = WAKE_BLUR
	blur.Parent = camera
	local color = Instance.new("ColorCorrectionEffect")
	color.Name = "SpawnIntroColor"
	color.Saturation = WAKE_SATURATION
	color.Brightness = WAKE_BRIGHTNESS
	color.Parent = camera
	shot.blur = blur
	shot.color = color

	local entry = SoundCatalog[WAKE_HEART]
	local variant = entry and entry.Variants[1]
	if variant then
		local heart = Instance.new("Sound")
		heart.Name = "WakeHeartbeat"
		heart.SoundId = variant.Id
		heart.Looped = true
		heart.PlaybackSpeed = WAKE_HEART_SPEED
		heart.Volume = 0
		heart.SoundGroup = SoundController:GetGroup("Music")
		heart.Parent = self._gui
		heart:Play()
		shot.heart = heart
		shot.heartVolume = variant.Volume
	end

	-- Shut, then the black they shut over lifted from under them
	self._lids = buildLids(self._gui)
	self:_setLids(0)
	self._black.BackgroundTransparency = 1

	self._phase = "wake"
	self._phaseTime = 0

	-- Hurried on by any key, click, tap or button (WAKE_SKIP_TO), once
	if self._wakeSkip then
		self._wakeSkip:Disconnect()
	end
	self._wakeSkip = UserInputService.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		local pressed = kind == Enum.UserInputType.Keyboard
			or kind == Enum.UserInputType.MouseButton1
			or kind == Enum.UserInputType.Touch
			or kind.Name:find("^Gamepad") ~= nil and input.KeyCode ~= Enum.KeyCode.Thumbstick1 and input.KeyCode ~= Enum.KeyCode.Thumbstick2
		if not pressed or self._phase ~= "wake" then
			return
		end
		-- Too soon: a press still meant for what came before
		if self._phaseTime < WAKE_SKIP_FROM then
			return
		end
		if self._phaseTime < WAKE_SKIP_TO then
			self._phaseTime = WAKE_SKIP_TO
		end
		if self._wakeSkip then
			self._wakeSkip:Disconnect()
			self._wakeSkip = nil
		end
	end)
end

--[=[
	The camera handed back to Roblox's camera scripts as the wake-up's last
	stretch starts (WAKE_PULL) rather than once it is over: in third person
	(handBack), the zoom held there until the end. From here the wake-up only
	lays its own view over theirs, less and less (_wakeFrame), and puts
	theirs back under it before they next run (RESTORE_PRIORITY), so they
	carry on from their own view, never from the wake-up's. It comes to rest,
	then, just where they hold the camera, whatever holds it there -- the
	walls round the character, the player's own hand turning it -- and with
	their field of view (CameraFovController's), so letting go of it moves
	nothing. They start from where third person looks from, as near as the
	wake-up can tell (planWake): they keep the way the camera looks.
]=]
function SpawnIntroController:_handOver(middle: Vector3, turn: CFrame)
	local shot = self._shot
	local camera = workspace.CurrentCamera
	shot.own = CFrame.lookAt(middle + turn:VectorToWorldSpace(shot.finish), middle)
	shot.ownFocus = CFrame.new(middle)
	shot.ownFov = shot.fov
	shot.handedOver = true
	-- On this character: the camera may still be on the one that died
	if camera.CameraSubject ~= shot.humanoid then
		camera.CameraSubject = shot.humanoid
	end
	RunService:BindToRenderStep(RESTORE_NAME, RESTORE_PRIORITY, function()
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CFrame = shot.own
			camera.Focus = shot.ownFocus
		end
	end)
	handBack(camera, shot.cameraType, shot.distance, WAKE_PULL + ZOOM_SETTLE_TIME)
end

--[=[
	Coming to, at `t` seconds in: the eyes opening and shutting (BLINKS),
	and behind them the world through the character's eyes, its head
	lifting as they open, dizzy -- less and less, until it is the player's
	own view -- then drawn back out of the head, up over it, to the
	player's own camera (_handOver), the head showing again once the camera
	is clear of it; the blur and the grey clearing, the heartbeat dying
	away. False once there is no living character left to come to.
]=]
function SpawnIntroController:_wakeFrame(t: number): boolean
	local shot = self._shot
	local root, camera = shot.root, workspace.CurrentCamera
	if not (camera and shot.head.Parent and root.Parent and shot.humanoid.Health > 0) then
		return false
	end

	-- The way the character faced as it started, kept (as the shot keeps it)
	local facing = shot.facing
	local turn = CFrame.lookAt(Vector3.zero, facing)
	local middle = subjectOf(shot.humanoid, root)

	-- Through its eyes: the head hanging, lifting as they open
	local lift = smootherstep(span(t, WAKE_LIFT_FROM, WAKE_LIFT_TO))
	local eye = root.Position + shot.eye + facing * EYE_AHEAD - Vector3.new(0, WAKE_SLUMP * (1 - lift), 0)
	local down = math.rad(WAKE_HEAD_DOWN + (WAKE_HEAD_LEVEL - WAKE_HEAD_DOWN) * lift)
	local view = CFrame.lookAt(eye, eye + facing) * CFrame.Angles(-down, 0, 0)

	local dizzy = 1 - smootherstep(span(t, DIZZY_EASE, WAKE_TIME))
	local phases = shot.phases
	local fov = shot.fov + DIZZY_FOV * dizzy * math.sin(t * 1.7 + phases[2])
	local focus = CFrame.new(middle)

	-- Then drawn back out of the head to the player's own camera: up over
	-- the head as it starts back, and the last of the way back along the
	-- line it ends looking down, coming to rest on it
	local from = WAKE_TIME - WAKE_PULL
	if t >= from then
		-- On their feet from here: the camera comes back to wherever they go
		if self._controls then
			self._controls:Enable()
			self._controls = nil
		end
		if not shot.handedOver then
			self:_handOver(middle, turn)
		elseif camera.CameraType ~= Enum.CameraType.Scriptable then
			-- The camera scripts' own this frame, before the wake-up's goes over it
			shot.own = camera.CFrame
			shot.ownFocus = camera.Focus
			shot.ownFov = camera.FieldOfView
		end
		local own = shot.own
		local back = smootherstep(span(t, from, WAKE_TIME))
		local over = eye + Vector3.new(0, shot.head.Size.Y + WAKE_RISE, 0)
		local position = bezier(eye, over, own.Position + own.LookVector * WAKE_LEAD, own.Position, back)
		view = CFrame.new(position) * view.Rotation:Lerp(own.Rotation, back)
		fov += (shot.ownFov - fov) * back
		focus = shot.ownFocus

		-- The head seen again once the camera is clear of it, and for good
		if shot.headHidden then
			local clear = shot.head.Size.Magnitude / 2 + WAKE_HEAD_CLEAR
			local away = (position - shot.head.Position).Magnitude
			local show = if back >= 1 then 1 else smootherstep(span(away, clear, clear + WAKE_HEAD_FADE))
			shot.headShown = math.max(show, shot.headShown or 0)
			fadeHead(shot.character, 1 - shot.headShown)
			shot.headHidden = shot.headShown < 1
		end
	end

	local roll = math.rad(DIZZY_ROLL)
		* dizzy
		* (0.7 * math.sin(t * 1.5 + phases[1]) + 0.3 * math.sin(t * 2.6 + phases[2]))
	local yaw = math.rad(DIZZY_YAW) * dizzy * (0.6 * math.sin(t * 1.1 + phases[3]) + 0.4 * math.sin(t * 1.9 + phases[4]))
	local pitch = math.rad(DIZZY_PITCH)
		* dizzy
		* (0.6 * math.sin(t * 1.3 + phases[5]) + 0.4 * math.sin(t * 2.2 + phases[6]))
	camera.CFrame = view * CFrame.Angles(pitch, yaw, roll)
	camera.Focus = focus
	camera.FieldOfView = fov

	self:_setLids(openAt(t))
	shot.blur.Size = WAKE_BLUR * (1 - smootherstep(span(t, WAKE_BLUR_FROM, WAKE_BLUR_CLEAR)))
	local grey = 1 - smootherstep(span(t, 0, WAKE_COLOR_CLEAR))
	shot.color.Saturation = WAKE_SATURATION * grey
	shot.color.Brightness = WAKE_BRIGHTNESS * grey
	if shot.heart then
		shot.heart.Volume = shot.heartVolume
			* smootherstep(span(t, 0, WAKE_HEART_IN))
			* (1 - smootherstep(span(t, WAKE_HEART_FADE, WAKE_HEART_GONE)))
	end
	return true
end

--[=[
	`character`, the one it plays on, once it has what the intro needs --
	its humanoid, root and head, returned -- held still, and with its own
	look come in (APPEARANCE_WAIT at most). Nothing returned, and the intro
	ended, should it be without them; nothing either once it is over.
]=]
-- `quick`: not waiting on the avatar's look (the wake-up, seen from inside the head)
function SpawnIntroController:_holdStill(character: Model, quick: boolean?)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	local head = character:WaitForChild("Head", 10)
	if self._done then
		return nil
	end
	if
		not (humanoid and humanoid:IsA("Humanoid"))
		or not (root and root:IsA("BasePart"))
		or not (head and head:IsA("BasePart"))
	then
		self:_finish()
		return nil
	end

	self._controls = controlsOf()
	if self._controls then
		self._controls:Disable()
	end

	if not quick and not LocalPlayer:HasAppearanceLoaded() then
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
	return humanoid, root, head
end

--[=[
	The camera taken for it, should `character` still be the player's and
	alive: the camera as it was kept, to be put back (_finish), and from here
	nothing the mouse does turns it. False, and the intro ended, if not;
	false too once it is over.
]=]
function SpawnIntroController:_takeCamera(character: Model, humanoid: Humanoid, root: BasePart, head: BasePart): boolean
	local camera = workspace.CurrentCamera
	if self._done then
		return false
	end
	if not camera or LocalPlayer.Character ~= character or humanoid.Health <= 0 or not head.Parent then
		self:_finish()
		return false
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
	-- On this character: after a death the camera may still be on the one
	-- that died, and first person hides only its subject's head (fadeHead)
	if camera.CameraSubject ~= humanoid then
		camera.CameraSubject = humanoid
	end
	return true
end

-- Whichever part is playing, every frame (_step), until all of it is over
-- and the camera handed back (_finish): a frame longer than MAX_STEP -- a
-- hitch -- slowing it down rather than skipping it ahead
function SpawnIntroController:_run()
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

--[=[
	All of it for `character`, the first one here. Under the black, the
	character is held still while its look comes in, and the world round it
	and round the cutscene's parts; then the camera is taken, and the
	cutscene and the shot run, every frame, until the camera is handed back.
]=]
function SpawnIntroController:_play(character: Model)
	local humanoid, root, head = self:_holdStill(character)
	if not humanoid then
		return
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

	if not self:_takeCamera(character, humanoid, root, head) then
		return
	end
	local camera = workspace.CurrentCamera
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
	self:_run()
end

--[=[
	The Cutscene place's way into the tutorial, for `character`, the first
	one after the switch: under the black, held still while its look comes
	in, and the world round it; the camera taken; a moment more of black for
	the world put back round it to come in (WAKE_SETTLE); then the character
	coming to, every frame, until the camera is handed back. No cutscene, no
	shot (the user, 12-08: "dont run cutscene path and spawncharacter intro
	after that").
]=]
function SpawnIntroController:_wake(character: Model)
	local humanoid, root, head = self:_holdStill(character, true)
	if not humanoid then
		return
	end
	streamAround({ root.Position }, WAKE_STREAM_WAIT)
	if not self:_takeCamera(character, humanoid, root, head) then
		return
	end
	task.wait(WAKE_SETTLE)
	if self._done then
		return
	end
	TrainController:ReleaseIntro()
	-- The loading sign on the black taken away (CutsceneClient's WakeOpening)
	LocalPlayer:SetAttribute("WakeOpening", true)
	self:_beginWake()
	-- The Cutscene place's analytics: the player got to the blinking
	shared("FunnelClient").track("WakeStarted")
	self:_run()
end

-- Its screen put up -- the black, and the bars -- over everything
function SpawnIntroController:_putUpScreen(): ScreenGui
	local gui, black, top, bottom = buildScreen()
	self._gui, self._black, self._top, self._bottom = gui, black, top, bottom
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	return gui
end

-- No bars: coming to, the eyes are all the frame there is (_wake)
function SpawnIntroController:_barsAway()
	self._top.Position = UDim2.fromScale(0, -BARS)
	self._bottom.Position = UDim2.fromScale(0, 1 + BARS)
end

--[=[
	The cutscene's end, on this player dying in it: their screen black, over
	DEATH_FADE -- nothing else of dying shows (DeathMomentController keeps
	out of it) -- and the sound effects dying away with it. The switch to the
	tutorial goes on under this same black (_prepare); should it never come,
	the black lifts again at DEATH_GIVE_UP.
]=]
function SpawnIntroController:_blackOut()
	if self._gui or self._done then
		return
	end
	local gui = self:_putUpScreen()
	self:_barsAway()
	self._black.BackgroundTransparency = 1
	TweenService:Create(
		self._black,
		TweenInfo.new(DEATH_FADE, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 0 }
	):Play()
	for _, category in SoundController.SFX do
		SoundController:SetMuted(category, true, DEATH_HUSH)
	end

	task.delay(DEATH_GIVE_UP, function()
		if self._gui == gui and not self._prepared and not self._done then
			warn("[SpawnIntro] no tutorial after the cutscene's end: its black lifts")
			self._gui = nil
			gui:Destroy()
			self:_muteSfx(false)
		end
	end)
end

--[=[
	Black, before anything of the world shows -- on joining, or as the
	Cutscene place's cutscene gives way to the tutorial, where it may be up
	already (_blackOut) -- the UI put away, the sound effects hushed, the
	sounds to come fetched, and never left black for good (GIVE_UP). Once.
]=]
function SpawnIntroController:_prepare()
	if self._prepared or self._done then
		return
	end
	self._prepared = true

	if not self._gui then
		self:_putUpScreen()
		if self._waking then
			self:_barsAway()
		end
	end
	self:_hideUI()
	self:_muteSfx(true)

	-- The sounds to come fetched under the black, so each comes in on its cue
	-- rather than once it has downloaded -- the shot's riser most of all, which
	-- is timed to stop as the shot ends
	task.spawn(function()
		local ids = {}
		local keys: { string } = if self._waking then { WAKE_HEART } else { FIRST_SOUND, CUT_MUSIC, SHOT_MUSIC }
		for _, key in keys do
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

function SpawnIntroController:onInit()
	-- The Cutscene place's cutscene first: nothing of this till the switch to
	-- the tutorial (onStart)
	if OnboardingPhase.isCutscene() then
		return
	end
	self._armed = true
	self:_prepare()
end

function SpawnIntroController:onStart()
	local function spawned(character: Model)
		if self._claimed or self._done or not self._armed then
			return
		end
		self._claimed = true
		-- Its black up first, should the character have come before the phase
		self:_prepare()
		task.spawn(function()
			local ok, problem = pcall(if self._waking then self._wake else self._play, self, character)
			if not ok then
				warn("[SpawnIntro] the shot broke off:", problem)
				self:_finish()
			end
		end)
	end

	LocalPlayer.CharacterAdded:Connect(spawned)
	if self._armed then
		if LocalPlayer.Character then
			spawned(LocalPlayer.Character)
		end
		return
	end

	-- In the Cutscene place: armed as the screen goes black for the switch to
	-- the tutorial, for the character spawned after it -- not the one there
	-- now, the cutscene's -- and prepared as the phase moves on, once the
	-- server's black is all the way in. Coming to, there (_wake).
	local function arm()
		self._armed = true
		self._waking = true
	end
	local function toTutorial()
		arm()
		-- The game's prompts and hotbar back first, so the intro puts them away
		-- and gives them back as the game has them (_hideUI, _showUI)
		CutsceneController:LetGo()
		self:_prepare()
	end
	LocalPlayer:GetAttributeChangedSignal(SWITCH_ATTRIBUTE):Connect(function()
		if LocalPlayer:GetAttribute(SWITCH_ATTRIBUTE) then
			arm()
		end
	end)
	if LocalPlayer:GetAttribute(SWITCH_ATTRIBUTE) then
		arm()
	end
	OnboardingPhase.changed(function(phase)
		if phase ~= OnboardingPhase.CUTSCENE then
			toTutorial()
		end
	end)

	-- The cutscene's character dying is its end: black, at once (_blackOut)
	local function watchDeath(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not (humanoid and humanoid:IsA("Humanoid")) then
			return
		end
		humanoid.Died:Connect(function()
			if OnboardingPhase.isCutscene() and LocalPlayer.Character == character then
				self:_blackOut()
			end
		end)
	end
	LocalPlayer.CharacterAdded:Connect(function(character)
		if OnboardingPhase.isCutscene() then
			watchDeath(character)
		end
	end)
	if LocalPlayer.Character then
		task.spawn(watchDeath, LocalPlayer.Character)
	end
end

return SpawnIntroController
