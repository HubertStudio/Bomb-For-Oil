--!nonstrict

--[=[
	The moment of dying, before the respawn screen (the user, 12-03, passing on
	a tester's: "you kinda dont know when you die"). About two seconds that
	say so:

	  at once   the screen's edges flash (HurtVignette.flash), the world
	            drains to grey and every sound but the UI's goes dull -- the
	            death sting stays clear -- and the game's screens are already
	            gone (RespawnController)
	  0.15 s    YOU DIED, big, pops in over the middle
	  to 1.6 s  the camera lets go of the head and rises behind and over the
	            body, looking down at it: eased, the way it looked kept,
	            nothing the mouse does turns it (first-person comfort)
	  2 s       the words have faded, colour and sound come back, and the
	            respawn screen takes over (After). A cut to a teammate to
	            watch goes under a quick black (CoverCut); alone, the camera
	            stays over the body, behind the window.

	Starts on this player's humanoid dying, and on the server's word that they
	died (RespawnController), whichever comes first; once a life. All of it is
	put back when the next life starts. Not in the Cutscene place's cutscene
	(OnboardingPhase), where dying is the cutscene's end: the screen just goes
	black there (SpawnIntroController; the user, 12-08: "i dont want the
	tutorial death effect, i just want t black screen").

	The oil tank falling has a moment of its own, the same way, for everyone in
	the server, dead or alive (the user, 12-04: "look at the player dead thing
	that you've done, i want something similar for the oil tank";
	TankFallController starts it):

	  at once   grey and dull, as a death; under a quick black the camera cuts
	            to the tank -- from the side it was on, looking down on it,
	            the tank in the lower half of the screen (TANK_*)
	  breakAt   it breaks (TankFallController): the view shakes with it, as
	            the boss's footfalls shake it (SHAKE_*), and THE TANK HAS
	            FALLEN pops in over it
	  to 3.2 s  the camera drifts slowly back from it as it comes down, along
	            the way it looks, so it never turns; then colour and sound
	            come back and the respawn screen takes over (After). The
	            camera stays on where the tank stood until it is rebuilt
	            (EndTankFall), when it goes back to whoever is on their feet
	            under a quick black. Dying meanwhile, the death's own moment
	            takes over; either way, what waits on one waits on the other.

	  DeathMomentController:Begin(character)           this player's character died
	  DeathMomentController:BeginTankFall(target, at)  the tank is falling, breaking at `at`
	  DeathMomentController:EndTankFall()              the tank was rebuilt
	  DeathMomentController:After(callback)            callback once the moment is over (at once if none is on)
	  DeathMomentController:CoverCut(callback)         callback run under a quick black
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local FpsCamera = shared("FpsCamera")
local HurtVignette = shared("HurtVignette")
local OnboardingPhase = shared("OnboardingPhase")
local SoundController = shared("SoundController")
local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")

local LocalPlayer = Players.LocalPlayer

local C = UiDraw.Colors
local F = UiDraw.Fonts

-- From dying to the respawn screen, seconds
local BEAT = 2

-- The grey: the colour all but gone, a little darker and harder
local GREY = { Saturation = -0.85, Brightness = -0.05, Contrast = 0.1 }
local GREY_IN, GREY_OUT = 0.4, 0.8

-- The dull sound: the highs and some of the middle taken off every sound in
-- these groups -- not the UI's, which the death sting plays in
local MUFFLE_GROUPS = { "World", "Ambient", "Music" }
local MUFFLE = { HighGain = -25, MidGain = -8 }
local MUFFLE_IN, MUFFLE_OUT = 0.4, 0.8
local MUFFLE_NAME = "DeathMuffle"

-- The next life started with any of it still on: gone this fast
local RESET_FADE = 0.3

-- The camera: over MOVE seconds to BACK studs behind the body (the way the
-- camera looked) and RISE over it, looking down at it at about 50 degrees
local MOVE = 1.6
local BACK = 6
local RISE = 8
-- The lying body's middle: this far over the ground under it
local BODY_HIGH = 0.8
-- How fast the point looked at follows the body down (per second)
local AIM_FOLLOW = 6
-- A wall between the body and the camera: this far short of it, and never
-- nearer the body than CLOSEST, studs
local WALL_GAP = 0.6
local CLOSEST = 2

-- The words: when they come, how big they pop in from, how fast in and out
local TITLE_AT = 0.15
local TITLE_POP = 1.3
local TITLE_IN = 0.35
local TITLE_OUT = 0.35
-- The dock's YOU DIED (RespawnController)
local TITLE_COLOR = Color3.fromRGB(255, 150, 130)
-- How tall each title is, in the 1600 x 900 layout, and how wide: YOU DIED's
-- fits 600; THE TANK HAS FALLEN, smaller (TANK_TITLE_SIZE, to weigh about as
-- much as YOU DIED), is about 900 in the heading font (measured in its
-- Regular, Heavy being wider), so 1040
local TITLE_HIGH = 190
local DIED_TITLE_WIDE = 600
local DIED_TITLE_SIZE = 78
local TANK_TITLE_WIDE = 1040
local TANK_TITLE_SIZE = 66

-- Over the respawn screen (50)
local DISPLAY_ORDER = 60

-- A cut under black: down, then up once the camera has moved
local COVER_IN = 0.15
local COVER_OUT = 0.35

-- The tank's fall: from its hitpoints running out to the respawn screen,
-- seconds -- the cut to it, its break at the time it is given, and long
-- enough after for the most of it to have come down
local TANK_BEAT = 3.2
-- THE TANK HAS FALLEN comes this long after the tank breaks
local TANK_TITLE_AFTER = 0.1
--[=[
	The camera on the tank: TANK_DISTANCE times its size away from the point
	it looks at -- its size the taller of its height and TANK_WIDE of its
	width -- and TANK_PITCH degrees over it, looking down; that point TANK_AIM
	of its size over the tank's middle, so the tank stands in the lower half
	of the screen, under the words. Measured at TANK_FOV degrees, and kept to
	it at any other: from 0.42 to 0.9 down the screen, tall tank or squat, on
	16:9 or a phone's.
]=]
local TANK_DISTANCE = 2
local TANK_WIDE = 0.8
local TANK_PITCH = 18
local TANK_AIM = 0.36
local TANK_FOV = 70
-- From TANK_DRIFT of that distance back to all of it, eased, by the end of
-- the moment: the rubble spreading out
local TANK_DRIFT = 0.92
-- Seen from the side the camera was on, else the nearest way round with no
-- wall in the way: these many degrees round, in turn. Walled in all round,
-- the clearest, never nearer than TANK_CLOSEST of its size.
local TANK_TURNS = { 0, 30, -30, 60, -60, 90, -90, 135, -135, 180 }
local TANK_CLOSEST = 0.9
--[=[
	The shake as it breaks: the boss's footfall at point blank (stompShake,
	approved: a bounce down first and a little sway, SHAKE_RATE a second,
	ringing out over SHAKE_TIME), as big on the screen -- there the camera is
	about SHAKE_THIRD_PERSON studs from what it looks at; here, further, it
	moves that much further.
]=]
local SHAKE_TIME = 0.4
local SHAKE_RATE = 10
local SHAKE_BOUNCE = 0.3
local SHAKE_SWAY = 0.1
local SHAKE_THIRD_PERSON = 12.5

local DeathMomentController = {
	-- The character whose moment it is (or was, this life)
	_character = nil :: Model?,
	-- Bumped to call off everything under way
	_token = 0,
	_running = false,
	-- Whose moment is on: "Died" or "Tank"
	_kind = nil :: string?,
	-- The tank down, from its moment until it is rebuilt
	_tankFalling = false,
	_after = {} :: { () -> () },
	-- The camera made Scriptable here, and not since taken by anything else
	_ownsCamera = false,
	_loop = nil :: RBXScriptConnection?,
	_coverToken = 0,
	-- The cut waiting under the black, until it is down
	_coverPending = nil :: (() -> ())?,
	-- [name] = { frame, scale, fade }: YOU DIED ("Died") and THE TANK HAS
	-- FALLEN ("Tank")
	_titles = {},
}

-- The tween on each thing, so a new one takes over from it cleanly
local tweens: { [Instance]: Tween } = {}

local function stopTween(instance: Instance)
	local was = tweens[instance]
	if was then
		tweens[instance] = nil
		was:Cancel()
	end
end

local function tween(
	instance: Instance,
	seconds: number,
	goal,
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?
): Tween
	stopTween(instance)
	local info = TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
	local made = TweenService:Create(instance, info, goal)
	tweens[instance] = made
	made.Completed:Once(function()
		if tweens[instance] == made then
			tweens[instance] = nil
		end
	end)
	made:Play()
	return made
end

-- Still at both ends
local function ease(t: number): number
	return t * t * (3 - 2 * t)
end

-- First person kept the head (and, with a blaster out, the arms) hidden from
-- this player, and a Scriptable camera stops Roblox's camera scripts putting
-- them back
local function showBody(character: Model)
	for _, part in character:GetDescendants() do
		if
			(part:IsA("BasePart") or part:IsA("Decal"))
			and part.LocalTransparencyModifier ~= 0
			and not part:FindFirstAncestorOfClass("Tool")
		then
			part.LocalTransparencyModifier = 0
		end
	end
end

--------------------------------------------------------------------------------
-- The screen
--------------------------------------------------------------------------------

--[=[
	One of the big titles, in the top half -- the body, or the tank, is in the
	lower: `icon` drawn over `words`, the two popping in and fading out
	together (a CanvasGroup), `wide` across.
]=]
function DeathMomentController:_buildTitle(
	gui: ScreenGui,
	name: string,
	wide: number,
	words: string,
	size: number,
	icon: (parent: Instance, rect: any) -> ()
)
	local title = UiBuild.cluster(
		gui,
		name,
		Vector2.new(wide, TITLE_HIGH),
		Vector2.new(0.5, 0.5),
		UDim2.fromScale(0.5, 0.3)
	)
	title.Visible = false
	local scale = Instance.new("UIScale")
	scale.Parent = title
	local fade = Instance.new("CanvasGroup")
	fade.Name = "Fade"
	fade.BackgroundTransparency = 1
	fade.GroupTransparency = 1
	UiBuild.place(fade, title, UiBuild.fill(title))
	icon(fade, { x = wide / 2, y = 48, w = 84, h = 84, ax = 0.5, ay = 0.5 })
	UiBuild.text(fade, { x = 0, y = 92, w = wide, h = 96 }, {
		text = words,
		size = size,
		font = F.Title,
		color = TITLE_COLOR,
		outline = 3,
		name = "Words",
	})
	return { frame = title, scale = scale, fade = fade }
end

function DeathMomentController:_build()
	local gui = UiBuild.screen("DeathMoment", DISPLAY_ORDER, true)
	gui.ScreenInsets = Enum.ScreenInsets.None
	-- Its pieces are hidden while not in use; UIController leaves it be
	gui:SetAttribute("ManualEnable", true)
	gui.Enabled = true

	-- YOU DIED, the skull over it
	self._titles.Died = self:_buildTitle(gui, "Title", DIED_TITLE_WIDE, "YOU DIED", DIED_TITLE_SIZE, function(parent, rect)
		UiBuild.glyph(parent, rect, "g_skull", C.Red)
	end)
	-- THE TANK HAS FALLEN -- the respawn window's own words for it -- the
	-- tank's icon over it (the window's, and the tank card's), as tall as
	-- the skull and as wide as its own shape
	self._titles.Tank = self:_buildTitle(
		gui,
		"TankTitle",
		TANK_TITLE_WIDE,
		"THE TANK HAS FALLEN",
		TANK_TITLE_SIZE,
		function(parent, rect)
			UiBuild.image(parent, { x = rect.x, y = rect.y, w = 72, h = rect.h, ax = 0.5, ay = 0.5 }, "petrol_tank")
		end
	)

	-- The black a cut goes under, over everything
	local cover = Instance.new("Frame")
	cover.Name = "Cover"
	cover.Size = UDim2.fromScale(1, 1)
	cover.BackgroundColor3 = Color3.new(0, 0, 0)
	cover.BackgroundTransparency = 1
	cover.BorderSizePixel = 0
	cover.ZIndex = 10
	cover.Visible = false
	cover.Parent = gui
	self._cover = cover
end

--[=[
	Title `name` popping in `at` seconds from now, and fading out again by
	`beat` -- any other there gone at once.
]=]
function DeathMomentController:_showTitle(token: number, name: string, at: number, beat: number)
	self:_hideTitle(0)
	local entry = self._titles[name]
	if not entry then
		return
	end
	local title, fade, scale = entry.frame, entry.fade, entry.scale
	stopTween(fade)
	stopTween(scale)
	fade.GroupTransparency = 1
	scale.Scale = TITLE_POP
	title.Visible = true

	task.delay(at, function()
		if self._token ~= token then
			return
		end
		tween(fade, TITLE_IN, { GroupTransparency = 0 })
		-- Down onto the screen, a little past and back
		tween(scale, TITLE_IN, { Scale = 1 }, Enum.EasingStyle.Back)
	end)
	-- Gone as the moment ends
	task.delay(math.max(beat - TITLE_OUT, at + TITLE_IN), function()
		if self._token == token then
			self:_hideTitle(TITLE_OUT)
		end
	end)
end

-- The words away: faded over `seconds`, or at once with 0
function DeathMomentController:_hideTitle(seconds: number)
	for _, entry in self._titles do
		local title, fade = entry.frame, entry.fade
		if not title.Visible then
			continue
		end
		if seconds <= 0 then
			stopTween(fade)
			stopTween(entry.scale)
			title.Visible = false
			continue
		end
		local made = tween(fade, seconds, { GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		made.Completed:Once(function(state)
			if state == Enum.PlaybackState.Completed then
				title.Visible = false
			end
		end)
	end
end

--------------------------------------------------------------------------------
-- The world
--------------------------------------------------------------------------------

-- The grey on (true) or off, over `seconds`; on this client only (the camera's)
function DeathMomentController:_setGrey(on: boolean, seconds: number)
	local camera = workspace.CurrentCamera
	local effect = self._grey
	if not effect or effect.Parent ~= camera then
		if not on or not camera then
			return
		end
		if effect then
			effect:Destroy()
		end
		effect = Instance.new("ColorCorrectionEffect")
		effect.Name = "DeathGrey"
		effect.Parent = camera
		self._grey = effect
	end
	effect.Enabled = true
	local made = tween(effect, seconds, if on then GREY else { Saturation = 0, Brightness = 0, Contrast = 0 })
	if not on then
		made.Completed:Once(function(state)
			if state == Enum.PlaybackState.Completed then
				effect.Enabled = false
			end
		end)
	end
end

-- The dull sound on (true) or off, over `seconds`; switched off once clear
function DeathMomentController:_setMuffle(on: boolean, seconds: number)
	for _, name in MUFFLE_GROUPS do
		local group = SoundController:GetGroup(name)
		local equalizer = group:FindFirstChild(MUFFLE_NAME)
		if not equalizer then
			if not on then
				continue
			end
			equalizer = Instance.new("EqualizerSoundEffect")
			equalizer.Name = MUFFLE_NAME
			equalizer.LowGain = 0
			equalizer.MidGain = 0
			equalizer.HighGain = 0
			equalizer.Parent = group
		end
		equalizer.Enabled = true
		local made = tween(equalizer, seconds, if on then MUFFLE else { HighGain = 0, MidGain = 0 })
		if not on then
			made.Completed:Once(function(state)
				if state == Enum.PlaybackState.Completed then
					equalizer.Enabled = false
				end
			end)
		end
	end
end

--------------------------------------------------------------------------------
-- The camera
--------------------------------------------------------------------------------

function DeathMomentController:_stopLoop()
	if self._loop then
		self._loop:Disconnect()
		self._loop = nil
	end
end

-- The camera this one's from here: no scripts of Roblox's moving it, and no
-- first-person stand-in head left for shadows
function DeathMomentController:_ownCamera(camera: Camera)
	camera.CameraType = Enum.CameraType.Scriptable
	-- First person's stand-in head for shadows is kept in place only while
	-- first person runs (SpawnIntroController does the same)
	if FpsCamera.MirrorBin then
		FpsCamera.MirrorBin.Parent = nil
	end
	self._ownsCamera = true
end

--[=[
	The camera off the head and over the body: from where it was, eased, to
	BACK behind and RISE over the body's middle, looking down at it -- the
	way it looked, flat, kept all through, so it never turns about.
]=]
function DeathMomentController:_takeCamera(character: Model, token: number)
	local camera = workspace.CurrentCamera
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (camera and root and root:IsA("BasePart")) then
		return
	end

	-- Only what a body lies on or a wall stops: zombies and the invisible
	-- helpers have no collision
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.RespectCanCollide = true

	local from = root.Position
	local floor = workspace:Raycast(from, Vector3.new(0, -12, 0), params)
	-- An R6 root stands 3 studs over the ground
	local floorY = if floor then floor.Position.Y else from.Y - 3

	local start = camera.CFrame
	local flat = Vector3.new(start.LookVector.X, 0, start.LookVector.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	end
	flat = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
	local reach = -flat * BACK + Vector3.new(0, RISE, 0)

	self:_ownCamera(camera)

	local aim = Vector3.new(from.X, floorY + BODY_HIGH, from.Z)
	local began = os.clock()
	self:_stopLoop()
	self._loop = RunService.RenderStepped:Connect(function(dt)
		-- Called off, or the camera taken by something else (a teammate to
		-- watch): let it go
		if self._token ~= token or camera ~= workspace.CurrentCamera or camera.CameraType ~= Enum.CameraType.Scriptable then
			self:_stopLoop()
			return
		end

		-- The body's middle, followed softly as it goes down (DeathPoseController)
		local torso = character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso")
		local body = if torso and torso:IsA("BasePart") then torso.Position else root.Position
		aim = aim:Lerp(Vector3.new(body.X, floorY + BODY_HIGH, body.Z), 1 - math.exp(-AIM_FOLLOW * dt))

		local hit = workspace:Raycast(aim, reach, params)
		local eye = if hit then aim + reach.Unit * math.max(hit.Distance - WALL_GAP, CLOSEST) else aim + reach

		local t = math.min((os.clock() - began) / MOVE, 1)
		camera.CFrame = start:Lerp(CFrame.lookAt(eye, aim), ease(t))
		-- Out here it is third person to everything that asks (isThirdPerson)
		camera.Focus = CFrame.new(aim)
		showBody(character)
	end)
end

--[=[
	The camera on the fallen tank -- `target`: { centre, size } of its box,
	and `ignore`, what is its own -- cut to (under the black: CoverCut) from
	the side the camera was on, looking down on it (TANK_*). Then only
	drifting back along the way it looks, so it never turns, until `endsAt`;
	and shaken as the tank breaks, at `breakAt` (os.clock, both).
]=]
function DeathMomentController:_takeTankCamera(target, breakAt: number, endsAt: number, token: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	local size = target.size
	local across = math.max(size.Y, TANK_WIDE * math.max(size.X, size.Z), 1)
	local aim = target.centre + Vector3.new(0, TANK_AIM * across, 0)

	-- From the side the camera was on, level
	local from = camera.CFrame.Position - target.centre
	local side = Vector3.new(from.X, 0, from.Z)
	if side.Magnitude < 1e-3 then
		local look = camera.CFrame.LookVector
		side = -Vector3.new(look.X, 0, look.Z)
	end
	side = if side.Magnitude > 1e-3 then side.Unit else Vector3.new(0, 0, 1)

	-- Only a wall stops it: what collides (zombies and the invisible helpers
	-- do not), and nothing of the tank's or anyone's
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local ignore = table.clone(target.ignore or {})
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	params.FilterDescendantsInstances = ignore

	local pitch = math.rad(TANK_PITCH)
	local distance = TANK_DISTANCE * across
	local way, room = nil, -1
	for _, turn in TANK_TURNS do
		local level = CFrame.fromAxisAngle(Vector3.yAxis, math.rad(turn)):VectorToWorldSpace(side)
		local back = level * math.cos(pitch) + Vector3.yAxis * math.sin(pitch)
		local hit = workspace:Raycast(aim, back * distance, params)
		local free = if hit then hit.Distance else distance
		if free > room then
			way, room = back, free
		end
		if not hit then
			break
		end
	end
	-- How far back it may go: anywhere, the way clear; else short of the wall
	local limit = if room >= distance then math.huge else math.max(room - WALL_GAP, TANK_CLOSEST * across)
	-- Looking down along that way the whole time
	local turned = CFrame.lookAt(aim + way, aim).Rotation
	local right = turned.RightVector
	local phase = math.random() * 2 * math.pi

	self:_ownCamera(camera)

	local began = os.clock()
	local drift = math.max(endsAt - began, 0.1)
	self:_stopLoop()
	self._loop = RunService.RenderStepped:Connect(function()
		if self._token ~= token or camera ~= workspace.CurrentCamera or camera.CameraType ~= Enum.CameraType.Scriptable then
			self:_stopLoop()
			return
		end
		local now = os.clock()

		-- Framed as measured at TANK_FOV, at whatever the view is now
		local zoom = math.tan(math.rad(TANK_FOV / 2)) / math.tan(math.rad(camera.FieldOfView / 2))
		local t = math.min((now - began) / drift, 1)
		local back = math.min(distance * zoom * (TANK_DRIFT + (1 - TANK_DRIFT) * ease(t)), limit)
		local eye = aim + way * back

		-- Shaking as it breaks: down first, ringing out
		local since = now - breakAt
		if since >= 0 and since < SHAKE_TIME then
			local fade = 1 - since / SHAKE_TIME
			fade *= fade
			local bounce = fade * math.sin(2 * math.pi * SHAKE_RATE * since)
			local sway = fade * math.sin(2 * math.pi * SHAKE_RATE * 0.6 * since + phase)
			local far = back / SHAKE_THIRD_PERSON
			eye += (Vector3.yAxis * (-SHAKE_BOUNCE * bounce) + right * (SHAKE_SWAY * sway)) * far
		end

		camera.CFrame = CFrame.new(eye) * turned
		-- Out here it is third person to everything that asks (isThirdPerson)
		camera.Focus = CFrame.new(aim)
		-- This player, alive, may be in the picture: whole
		local character = LocalPlayer.Character
		if character then
			showBody(character)
		end
	end)
end

--------------------------------------------------------------------------------
-- Behaviour
--------------------------------------------------------------------------------

--[=[
	This player's `character` died: the moment starts, unless it already has
	for this character -- or this is the cutscene's death, which is only
	black (SpawnIntroController).
]=]
function DeathMomentController:Begin(character: Model?)
	if not character or character ~= LocalPlayer.Character or self._character == character then
		return
	end
	if OnboardingPhase.isCutscene() then
		return
	end
	self._character = character
	self._token += 1
	local token = self._token
	self._running = true
	self._kind = "Died"

	HurtVignette.flash()
	self:_setGrey(true, GREY_IN)
	self:_setMuffle(true, MUFFLE_IN)
	self:_takeCamera(character, token)
	self:_showTitle(token, "Died", TITLE_AT, BEAT)

	task.delay(BEAT, function()
		if self._token == token then
			self:_finish()
		end
	end)
end

--[=[
	The oil tank falling (TankFallController): `target` the tank as it stands
	({ centre, size, ignore, and onCut, called under the black before the
	camera is taken }; nil with none here to show), breaking at `breakAt`
	(os.clock). Once a fall, until EndTankFall.
]=]
function DeathMomentController:BeginTankFall(target, breakAt: number)
	if self._tankFalling then
		return
	end
	self._tankFalling = true
	self._token += 1
	local token = self._token
	self._running = true
	self._kind = "Tank"
	local endsAt = os.clock() + TANK_BEAT

	self:_setGrey(true, GREY_IN)
	self:_setMuffle(true, MUFFLE_IN)
	self:_showTitle(token, "Tank", math.max(breakAt - os.clock(), 0) + TANK_TITLE_AFTER, TANK_BEAT)
	if target then
		self:CoverCut(function()
			if self._token ~= token then
				return
			end
			-- Whatever else had the camera let go of it first
			if target.onCut then
				target.onCut()
			end
			self:_takeTankCamera(target, breakAt, endsAt, token)
		end)
	end

	task.delay(TANK_BEAT, function()
		if self._token == token then
			self:_finish()
		end
	end)
end

--[=[
	The tank rebuilt: whatever is left of its moment over, and the camera
	given back -- under a quick black -- to this player if they are on their
	feet. A fallen one is given theirs as they come back (the next life:
	_reset).
]=]
function DeathMomentController:EndTankFall()
	if not self._tankFalling then
		return
	end
	self._tankFalling = false
	if self._running and self._kind == "Tank" then
		self._token += 1
		self:_hideTitle(TITLE_OUT)
		self:_finish()
	end

	local camera = workspace.CurrentCamera
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if
		not (self._ownsCamera and camera and camera.CameraType == Enum.CameraType.Scriptable)
		or not humanoid
		or humanoid.Health <= 0
	then
		return
	end
	self:CoverCut(function()
		-- Taken meanwhile by something else
		if not self._ownsCamera or camera.CameraType ~= Enum.CameraType.Scriptable then
			return
		end
		self:_stopLoop()
		self._ownsCamera = false
		camera.CameraType = Enum.CameraType.Custom
		camera.CameraSubject = humanoid
	end)
end

-- The moment over: colour and sound back, and whatever was waiting on it
function DeathMomentController:_finish()
	self._running = false
	self._kind = nil
	-- The camera stays where it got to, until something takes it
	self:_stopLoop()
	self:_setGrey(false, GREY_OUT)
	self:_setMuffle(false, MUFFLE_OUT)

	local after = self._after
	self._after = {}
	for _, callback in after do
		task.spawn(callback)
	end
end

-- `callback` once the moment is over -- at once, with none under way
function DeathMomentController:After(callback: () -> ())
	if self._running then
		table.insert(self._after, callback)
	else
		task.spawn(callback)
	end
end

--[=[
	`callback` -- a cut of the camera -- run with the screen black: down
	quickly, and up again once the camera is where the cut put it. A cut
	still waiting for the black when another comes is made at once, under
	the new one's: both are wanted.
]=]
function DeathMomentController:CoverCut(callback: () -> ())
	local cover = self._cover
	if not cover then
		callback()
		return
	end
	local waiting = self._coverPending
	self._coverPending = nil
	if waiting then
		waiting()
	end
	self._coverToken += 1
	local mine = self._coverToken
	self._coverPending = callback

	cover.Visible = true
	local down = tween(cover, COVER_IN, { BackgroundTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	down.Completed:Once(function(state)
		if state ~= Enum.PlaybackState.Completed or self._coverToken ~= mine then
			return
		end
		self._coverPending = nil
		callback()
		-- Two frames for the camera to get there
		RunService.RenderStepped:Wait()
		RunService.RenderStepped:Wait()
		if self._coverToken ~= mine then
			return
		end
		local up = tween(cover, COVER_OUT, { BackgroundTransparency = 1 })
		up.Completed:Once(function(upState)
			if upState == Enum.PlaybackState.Completed and self._coverToken == mine then
				cover.Visible = false
			end
		end)
	end)
end

-- The next life: everything still on taken off, the camera given back
function DeathMomentController:_reset(character: Model)
	self._token += 1
	self._coverToken += 1
	-- A cut still waiting belonged to the life that ended
	self._coverPending = nil
	self._running = false
	self._kind = nil
	-- Whatever was waiting on the moment belonged to the life that ended
	self._after = {}
	self._character = nil
	self:_stopLoop()

	self:_hideTitle(0)
	local cover = self._cover
	if cover then
		stopTween(cover)
		cover.BackgroundTransparency = 1
		cover.Visible = false
	end
	self:_setGrey(false, RESET_FADE)
	self:_setMuffle(false, RESET_FADE)

	-- Given back at once, in this same event: each life's third-person start
	-- (RealismHelper) zooms a camera that is running
	local camera = workspace.CurrentCamera
	if self._ownsCamera and camera and camera.CameraType == Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Custom
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
	end
	self._ownsCamera = false
end

function DeathMomentController:onInit() end

function DeathMomentController:onStart()
	self:_build()

	local function watch(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			humanoid.Died:Connect(function()
				self:Begin(character)
			end)
		end
	end

	LocalPlayer.CharacterAdded:Connect(function(character)
		self:_reset(character)
		watch(character)
	end)
	if LocalPlayer.Character then
		task.spawn(watch, LocalPlayer.Character)
	end
end

return DeathMomentController
