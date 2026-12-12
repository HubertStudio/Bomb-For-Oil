--!nonstrict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local ContextActionService = game:GetService("ContextActionService")
local ContentProvider = game:GetService("ContentProvider")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")

local Network = require(ReplicatedStorage.Packages.Net)
local Observers = require(ReplicatedStorage.Packages.Observers)
local Ratelimit = require(ReplicatedStorage.Packages.Ratelimit)
local Meteor = require(ReplicatedStorage.Packages.Meteor)

local SoundController = require(ReplicatedStorage.Shared.Controllers.Effects.SoundController)

-- Whether the camera is zoomed out, where the dot follows the mouse. Through
-- shared() rather than by path: this runs from inside the tool, which has no
-- stable path to it, and Aether puts its resolver on the global shared table.
local isThirdPerson = shared("isThirdPerson")

local BombAnim = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Anims"):WaitForChild("SmallBombHandle")

local RunBigBomb = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Anims"):WaitForChild("RunSmallBomb")
local BigBombThrowFront = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Anims"):WaitForChild("SmallBombThrowFront")
local BigBombThrowUp = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Anims"):WaitForChild("SmallBombThrowUp")
local ns = Network.Client("Mine")
local dig = ns:Event("Dig")
local replicate = ns:Event("ReplicateBomb")

-- How long a throw locks the next one out, kept alongside the limiter built
-- from it: the bomb in hand comes back after exactly this long
local reloadTime = script.Parent:GetAttribute("ReloadTime")
local limit = Ratelimit(1, reloadTime)

local tool = script.Parent
local player = Players.LocalPlayer
local ACTION = "BombAction"

-- On a touch screen, which has no click: a THROW button, one of the HUD's
-- round touch buttons (ReplicatedStorage.Shared.ui.UiTouchButton), is the
-- throw -- not every touch on the screen, which walked the thumbstick and
-- turned the camera too, and kept the camera from turning at all (the
-- action sank them). Where the place has no such kit, Roblox's own action
-- button (ContextActionService's) instead. Held and dragged, THROW is an aim
-- stick, thrown as it is let go (the aim stick, further down).
local touchKit = ReplicatedStorage:FindFirstChild("Shared")
touchKit = touchKit and touchKit:FindFirstChild("ui")
touchKit = touchKit and touchKit:FindFirstChild("UiTouchButton")
local UiTouchButton = if touchKit and touchKit:IsA("ModuleScript") then require(touchKit) :: any else nil
local throwButton = nil
-- The THROW button dimmed while a press would throw nothing: winding up or
-- reloading. Not with the dot on a petrol pocket or a hose: held there, it
-- connects the pocket or takes the hose off (PromptHighlightController).
-- Filled in further down, once what it reads is there.
local showReady = function() end

local character
-- Launch speed, in studs per second. How far a throw carries goes with the
-- square of this: 80 reaches nearly twice as far as the original 60. Keep
-- the longest throw inside the server's dig range (MiningService accepts
-- digs within 50 studs).
local power = 80

-- How far above the middle of the bomb in hand the throw -- and so the arc
-- drawn before it -- starts, in studs. 0 is the very middle of the bomb.
local LAUNCH_RAISE = 0

-- True while the aiming dot is on a petrol pocket, or on a hose that runs to
-- one (PromptHighlightController says so through Meteor). The click is then
-- theirs -- the pocket connected, or the hose taken off -- held, on a touch
-- screen, on the THROW button itself; and no bomb is thrown.
local pocketTargeted = false
Meteor:Subscribe("BombPocketTargeted", function(on)
	pocketTargeted = on == true
	showReady()
end)

local humanoid
local animator
local animTrack
-- Held while moving, in place of animTrack
local runTrack
-- One per throw: up, or out in front / down
local throwUpTrack
local throwFrontTrack

-- Faster than this (studs per second, flat) counts as moving: the run plays
-- instead of the hold
local RUN_ABOVE = 0.5
-- Seconds every change between the hold, the run and the empty hand blends
-- over -- Roblox fades one track out as the other fades in, rather than
-- snapping from pose to pose
local HOLD_FADE = 0.2
-- Seconds the throw blends in over, and out again as it finishes: ended this
-- far before its last frame with a fade, rather than played to the end and
-- dropped
local THROW_FADE_IN = 0.1
local THROW_FADE_OUT = 0.2

-- A throw aimed more than this far above level plays the throw up; level or
-- below, the throw in front
local THROW_UP_ABOVE = math.rad(10)

-- The bomb leaves the hand this far through the throw animation (0.85 is
-- near the end), not on the click: the arm winds up and lets go first
local THROW_RELEASE = 0.7
-- Longest the throw animation may take to load before the bomb goes anyway
local THROW_LOAD_WAIT = 0.5

-- True from the click until the bomb leaves the hand
local winding = false

-- How the bomb in hand looks, on this player's screen only -- set through
-- LocalTransparencyModifier, so other players see it as normal, and so is a
-- thrown bomb:
--
--   the Handle      always fully see-through
--   every other part HELD_TRANSPARENCY while equipped and ready to throw;
--                    fully see-through from a throw until the reload lets
--                    the next one go -- the bomb has left the hand
local HELD_TRANSPARENCY = 0.7

local equipped = false
-- os.clock() until which the hand is empty: the reload after a throw
local emptyUntil = 0
-- os.clock() the current reload started at: the click that threw
local reloadFrom = 0
-- Seconds the bomb in hand stays seen after it leaves the hand, and the
-- os.clock() from which it is hidden for the rest of the reload
local HIDE_AFTER_THROW = 0
local hiddenFrom = 0

showReady = function()
	if throwButton then
		throwButton.setDimmed(not pocketTargeted and (winding or os.clock() < emptyUntil))
	end
end

-- The reload ring round the dot (PromptHighlightController draws it): told
-- the span the reload runs over, or nil to put it away
local RELOAD_EVENT = "BombReloading"
local function showReload()
	if equipped and os.clock() < emptyUntil then
		Meteor:Fire(RELOAD_EVENT, reloadFrom, emptyUntil)
	else
		Meteor:Fire(RELOAD_EVENT, nil)
	end
end
local fadeConnection = nil

-- What one part of the tool shows as, right now
local function fadeFor(part: BasePart): number
	if part.Name == "Handle" and part.Parent == tool then
		return 1
	end
	if not equipped then
		return 0
	end
	-- Thrown: gone from the hand until the reload, once HIDE_AFTER_THROW has
	-- passed since it left it
	local now = os.clock()
	if now < emptyUntil and now >= hiddenFrom then
		return 1
	end
	-- See-through only from first person, where it sits in front of the view;
	-- zoomed out it is seen whole in the character's hand
	return if isThirdPerson() then 0 else HELD_TRANSPARENCY
end

local function applyFade()
	for _, descendant in tool:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.LocalTransparencyModifier = fadeFor(descendant)
		end
	end
end

-- Any part added to the tool takes the look the rest have
fadeConnection = tool.DescendantAdded:Connect(function(descendant)
	if descendant:IsA("BasePart") then
		descendant.LocalTransparencyModifier = fadeFor(descendant)
	end
end)
applyFade()

local preloaded = false

function Preload()
	if preloaded then
		return
	end
	preloaded = true

	Meteor:Subscribe("BombReload", function(plr, val)
		if player == plr then
			reloadTime = val
			limit = Ratelimit(1, val)
		end
	end)

	task.spawn(function()
		local assets = ReplicatedStorage:WaitForChild("Assets", 5)
		local vfxFolder = assets and assets:WaitForChild("VFX", 5)

		if not vfxFolder then
			warn("Trap: no Assets.VFX to preload -- effects will load on first use")
			return
		end

		-- The whole folder rather than the one bomb: PreloadAsync walks
		-- descendants, and every effect in there has the same problem.
		ContentProvider:PreloadAsync({ vfxFolder })
	end)
end

local function setup()
	Observers.observeCharacter(function(plr, chr)
		if plr == player then
			character = chr
			humanoid = chr:WaitForChild("Humanoid")
			animator = humanoid:WaitForChild("Animator")
			animTrack = animator:LoadAnimation(BombAnim)
			animTrack.Looped = true
			animTrack.Priority = Enum.AnimationPriority.Action

			runTrack = animator:LoadAnimation(RunBigBomb)
			runTrack.Looped = true
			runTrack.Priority = Enum.AnimationPriority.Action

			-- Over the hold and the run, for as long as the throw lasts
			throwUpTrack = animator:LoadAnimation(BigBombThrowUp)
			throwUpTrack.Looped = false
			throwUpTrack.Priority = Enum.AnimationPriority.Action2

			throwFrontTrack = animator:LoadAnimation(BigBombThrowFront)
			throwFrontTrack.Looped = false
			throwFrontTrack.Priority = Enum.AnimationPriority.Action2
		end
		return function() end
	end)
	Preload()
end



local function playBombVFX(position: Vector3)
	local template = ReplicatedStorage.Assets.VFX:FindFirstChild("BombVFX")
	if not template then
		warn("Bomb: Assets.VFX.BombVFX not found")
		return
	end

	local vfx = template:Clone()
	vfx:PivotTo(CFrame.new(position))
	vfx.Parent = workspace

	local longest = 0
	for _, d in vfx:GetDescendants() do
		if d:IsA("ParticleEmitter") then
			d.Enabled = false
			d:Emit(math.max(math.round(d.Rate * 0.5), 1))
			longest = math.max(longest, d.Lifetime.Max)
		end
	end

	task.delay(math.min(longest, 4) + 0.1, function()
		vfx:Destroy()
	end)
end


--[=[
	The middle of the bomb in hand: the centre of the box round every visible
	part of the tool (the Handle is always hidden, so it does not count). Nil
	when the tool has nothing else to measure.
]=]
-- The parts bombCenter measures, found once rather than searched for every
-- frame, and found again only when the tool gains or loses a part
local bombParts: { BasePart }? = nil
tool.DescendantAdded:Connect(function()
	bombParts = nil
end)
tool.DescendantRemoving:Connect(function()
	bombParts = nil
end)

local function visibleParts(): { BasePart }
	if not bombParts then
		local found = {}
		for _, part in tool:GetDescendants() do
			if part:IsA("BasePart") and not (part.Name == "Handle" and part.Parent == tool) then
				table.insert(found, part)
			end
		end
		bombParts = found
	end
	return bombParts :: { BasePart }
end

local function bombCenter(): Vector3?
	local min, max = nil, nil
	for _, part in visibleParts() do
		local half = part.Size / 2
		local low = part.Position - half
		local high = part.Position + half
		min = if min then min:Min(low) else low
		max = if max then max:Max(high) else high
	end
	if not min then
		local handle = tool:FindFirstChild("Handle")
		return if handle and handle:IsA("BasePart") then handle.Position else nil
	end
	return (min + max) / 2
end

-- How much the camera's up and down tilt counts for: the throw's angle is the
-- camera's times this, so a small look up or down moves the arc a lot more.
-- 1 is the camera's own angle. Left and right are always exactly the camera's.
local PITCH_INFLUENCE = 1.6
-- The steepest the throw ever gets, up or down, in degrees -- reached only as
-- the camera looks straight up or straight down. Near 90 either way the bomb
-- lands almost at your feet: looking all the way up lobs it high and drops it
-- close, looking all the way down drives it into the ground close by, and in
-- between it carries furthest (around 45 degrees of throw).
local MAX_PITCH = 88

--[=[
	The curve from the camera's tilt to the throw's: a tanh, scaled so the
	camera looking straight up or down lands exactly on MAX_PITCH, and as steep
	as PITCH_INFLUENCE through the middle. How sharply it bends is whatever
	gives that middle steepness, found once here by halving the search.
]=]
local PITCH_CURVE = (function()
	local maxThrow = math.rad(MAX_PITCH)
	local quarter = math.pi / 2
	-- Steepness through the middle for a given bend: grows with the bend
	local function slope(k: number): number
		return maxThrow * k / math.tanh(k * quarter)
	end
	-- Asking for no more steepness than a straight line gives: no bend at all
	if PITCH_INFLUENCE <= maxThrow / quarter then
		return 1e-3
	end
	local low, high = 1e-3, 20
	for _ = 1, 40 do
		local mid = (low + high) / 2
		if slope(mid) < PITCH_INFLUENCE then
			low = mid
		else
			high = mid
		end
	end
	return (low + high) / 2
end)()

--[=[
	The way the bomb is thrown, from the way the camera looks: the same heading,
	and the camera's tilt bent onto the throw's.

	Around level it is the camera's tilt times PITCH_INFLUENCE; further out it
	eases off smoothly toward MAX_PITCH rather than hitting a wall, so every
	bit of camera movement still moves the throw. Up past about 45 degrees of
	throw the landing comes back toward you, and looking all the way up drops
	it close by -- as close as looking all the way down, with a high arc
	instead of a steep one.
]=]
local function aimDirection(look: Vector3): Vector3
	local flat = Vector3.new(look.X, 0, look.Z)
	-- Looking straight up or down: no heading to keep, so the camera's own
	if flat.Magnitude < 1e-4 then
		return look
	end
	flat = flat.Unit

	local pitch = math.asin(math.clamp(look.Y, -1, 1))
	local thrown = math.rad(MAX_PITCH) * math.tanh(PITCH_CURVE * pitch) / math.tanh(PITCH_CURVE * math.pi / 2)

	return flat * math.cos(thrown) + Vector3.yAxis * math.sin(thrown)
end

-- How far out the dot is looked through for something to land on, in studs
local AIM_RAY_LENGTH = 500

-- What both the dot's ray and the path drawn pass through: the thrower, the
-- path itself, bombs already in the air and the petrol pockets a bomb flies
-- through. One list and one set of params, refreshed once a frame and shared
-- by both, rather than a fresh table for each every frame.
local aimParams = RaycastParams.new()
aimParams.FilterType = Enum.RaycastFilterType.Exclude
local ignoreList = {}

local function refreshIgnore()
	table.clear(ignoreList)
	if character then
		table.insert(ignoreList, character)
	end
	for _, name in { "BombPath", "ThrownBombs", "PetrolPockets" } do
		local folder = workspace:FindFirstChild(name)
		if folder then
			table.insert(ignoreList, folder)
		end
	end
	aimParams.FilterDescendantsInstances = ignoreList
end

--[=[
	Where on the screen the dot is: the middle in first person, or the mouse in
	third person, where the dot follows it (DotController). Not on a touch
	screen, which has no mouse: the middle there.
]=]
local function dotRay(camera: Camera): Ray
	if isThirdPerson() and UserInputService.MouseEnabled then
		local mouse = UserInputService:GetMouseLocation()
		return camera:ViewportPointToRay(mouse.X, mouse.Y)
	end
	local size = camera.ViewportSize
	return camera:ViewportPointToRay(size.X / 2, size.Y / 2)
end

--[=[
	What the dot is on: whatever its ray from the camera hits first -- the
	mine's rock, the ground, a wall alike, so a throw lands on the dot wherever
	it is. Nil when it hits nothing (the dot on the sky): there the throw keeps
	to the camera's tilt.
]=]
local function aimTarget(camera: Camera): RaycastResult?
	local ray = dotRay(camera)
	return workspace:Raycast(ray.Origin, ray.Direction.Unit * AIM_RAY_LENGTH, aimParams)
end

--[=[
	The way to throw at `power` from `from` so the bomb comes down on `target`:
	the flatter of the two arcs that reach it, so it flies about where the dot
	is pointing rather than lobbing high over. Too far to reach at this power:
	the longest throw there is -- 45 degrees up, toward it -- which lands as
	near to it as a throw can. Never harder than `power`, so never past the
	bomb's range.
]=]
local function throwAt(from: Vector3, target: Vector3): Vector3?
	local offset = target - from
	local flat = Vector3.new(offset.X, 0, offset.Z)
	local across = flat.Magnitude
	if across < 1e-3 then
		return nil
	end
	local heading = flat / across
	local rise = offset.Y
	local gravity = workspace.Gravity
	local speedSquared = power * power

	local reach = speedSquared * speedSquared - gravity * (gravity * across * across + 2 * rise * speedSquared)
	local angle = if reach >= 0 then math.atan((speedSquared - math.sqrt(reach)) / (gravity * across)) else math.rad(45)

	return heading * math.cos(angle) + Vector3.yAxis * math.sin(angle)
end

-- ── the aim stick: THROW held and dragged, on a touch screen ─────────

--[=[
	On a touch screen the THROW button is an aim stick (the user, 11-29: "i
	cannot move the arch" -- in third person the middle of the screen, where
	a throw lands, is right behind the character's own head, so the arc only
	ever ran from the hand to there). Held and dragged, the arc and its blast
	follow the thumb round the player, the camera's way: up the screen is
	further ahead, sideways is to the left or right, from STICK_NEAREST out to
	as far as a throw carries as the drag gets to the stick's end. Let go, the
	bomb goes there. Let go back on the button, having dragged, nothing is
	thrown. A tap that never drags throws where a press always did: at the
	middle of the screen (lockAim). The bomb picture on the button slides the
	drag's way, as a stick's knob does. The same in first and third person.
]=]
-- A drag shorter than this, in pixels, is still a tap
local STICK_DEAD = 14
-- How far the thumb goes for the furthest throw: shares of the button's width
-- as it is drawn (so a smaller button on a small screen, a shorter drag)
local STICK_REACH_SHARE = 0.9
-- Studs from the character the throw comes down at as the drag leaves
-- STICK_DEAD -- at the least: never inside the blast's reach of the rock
-- underfoot, but SAFE_MARGIN clear of it, or the player blows the floor out
-- from under themselves and falls in (the user, 11-29: "the player falls
-- when shooting"; a bomb carves out its whole Damage, 6 to 12 studs, and
-- more on the layers above its tier) -- and how much of the furthest throw
-- over level ground (speed squared over gravity) the stick's end reaches
local STICK_NEAREST = 4
local SAFE_MARGIN = 2
local STICK_RANGE_SHARE = 0.95
-- How quickly the character turns to face the stick's way while it is
-- pulled, in third person (the user, 11-29: "you should rotate while the
-- player is aiming"):
-- the Responsiveness of the constraint that turns it (faceRig) -- higher is
-- snappier, eased either way
local FACE_RESPONSIVENESS = 30

-- What is there is found looking straight down onto the spot, from this far
-- over the character's middle and at most this far down: the pit's floor in
-- front, or the top of whatever stands on it
local STICK_PROBE_UP = 1.5
local STICK_PROBE_DOWN = 150
-- The knob: how far the picture slides at the stick's end, as a share of the
-- button's width, and how quickly it follows the thumb (and springs back)
local KNOB_TRAVEL = 0.22
local KNOB_EASE = 25

-- The finger on THROW, where it came down, and whether it has dragged out past
-- STICK_DEAD since
local stickInput: InputObject? = nil
local stickFrom = Vector2.zero
local stickDragged = false
-- Ahead for the stick: the camera's way along the ground as the finger came
-- down, kept for the whole drag -- the character it turns does not turn the
-- way the stick points with it, should the camera swing round behind it
local stickAhead: Vector3? = nil
-- Where the knob is drawn: shares of the button's width off its middle
local knob = Vector2.zero

-- How far the thumb has to go for the furthest throw, in pixels
local function stickReach(): number
	local button = throwButton and throwButton.Button
	local width = if button then button.AbsoluteSize.X else 0
	return math.max(width * STICK_REACH_SHARE, STICK_DEAD * 2)
end

-- The finger on THROW from where it came down, in pixels (nil with none)
local function stickDrag(): Vector2?
	local input = stickInput
	if not input then
		return nil
	end
	return Vector2.new(input.Position.X, input.Position.Y) - stickFrom
end

--[=[
	The aim stick as it is pulled: the way across the screen (a unit, down the
	screen positive, as the screen's own), and how far out, 0 at STICK_DEAD to
	1 at the stick's end. Nil while no finger is on THROW, or it has not left
	STICK_DEAD -- and the drag counted as made once it has.
]=]
local function stickPull(): (Vector2?, number)
	local drag = stickDrag()
	if not drag then
		return nil, 0
	end
	local length = drag.Magnitude
	if length < STICK_DEAD then
		return nil, 0
	end
	stickDragged = true
	local reach = stickReach()
	return drag / length, math.clamp((length - STICK_DEAD) / (reach - STICK_DEAD), 0, 1)
end

-- The drag taken back onto the button: let go now, nothing is thrown, and
-- no path is drawn meanwhile
local function stickCancelling(): boolean
	if not stickInput then
		return false
	end
	local way = stickPull()
	return way == nil and stickDragged
end

-- How far a blast carves into the rock the character stands on: filled in
-- further down, with the mine's rock (underfootReach)
local underfootReach: (root: BasePart) -> number = function()
	return 0
end

--[=[
	The way the aim stick points along the ground, round the character the
	camera's way as the finger came down (stickAhead) -- up the screen ahead,
	sideways to the left or right -- and how far out it is pulled, 0 to 1. Nil
	while it points nowhere (stickPull).
]=]
-- The camera's way along the ground; looking straight down, the screen's up.
-- Nil with no camera.
local function cameraAhead(): Vector3?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local look = camera.CFrame.LookVector
	local forward = Vector3.new(look.X, 0, look.Z)
	if forward.Magnitude < 1e-3 then
		local up = camera.CFrame.UpVector
		forward = Vector3.new(up.X, 0, up.Z)
	end
	return if forward.Magnitude >= 1e-3 then forward.Unit else nil
end

local function stickHeading(): (Vector3?, number)
	local way, along = stickPull()
	-- Ahead as it was when the finger came down (stickAhead)
	local forward = stickAhead
	if not (way and forward) then
		return nil, 0
	end
	local right = forward:Cross(Vector3.yAxis)
	-- Up the screen (its y going down) is ahead
	return right * way.X - forward * way.Y, along
end

--[=[
	Where the aim stick points: its way along the ground (stickHeading), as far
	out as it is pulled -- from just clear of the blast's reach of the rock
	underfoot (underfootReach, SAFE_MARGIN) to as far as a throw carries --
	the spot looked down onto, with what is there (nil over nothing, the spot
	then at the character's own height). Nil while it points nowhere.
]=]
local function stickTarget(): (Vector3?, RaycastResult?)
	local heading, along = stickHeading()
	local root = character and character.PrimaryPart
	if not (heading and root) then
		return nil, nil
	end

	-- Past what the dot's ray passes: the thrower, the path, bombs in the air
	-- and the petrol pockets a bomb flies through
	refreshIgnore()

	local furthest = power * power / math.max(workspace.Gravity, 1) * STICK_RANGE_SHARE
	local reachUnderfoot = underfootReach(root)
	local nearest = math.min(math.max(STICK_NEAREST, reachUnderfoot + SAFE_MARGIN), furthest)
	local distance = nearest + (furthest - nearest) * along
	local over = root.Position + heading * distance
	local hit =
		workspace:Raycast(over + Vector3.new(0, STICK_PROBE_UP, 0), Vector3.new(0, -STICK_PROBE_DOWN, 0), aimParams)
	if hit then
		return hit.Position, hit
	end
	return over, nil
end

-- The knob a frame on: after the thumb while it is on THROW, springing back
-- to the middle once it is not
local function updateKnob(dt: number)
	local button = throwButton and throwButton.Button
	local skin = button and button:FindFirstChild("HudSkin")
	local icon = skin and skin:FindFirstChild("Icon")
	if not (icon and icon:IsA("GuiObject")) then
		return
	end

	local wanted = Vector2.zero
	local drag = stickDrag()
	if drag and drag.Magnitude > 1e-3 then
		wanted = drag.Unit * (KNOB_TRAVEL * math.min(drag.Magnitude / stickReach(), 1))
	end
	-- Settled in the middle: left alone
	if wanted == Vector2.zero and knob.Magnitude < 1e-3 then
		if knob ~= Vector2.zero then
			knob = Vector2.zero
			icon.Position = UDim2.fromScale(0.5, 0.5)
		end
		return
	end
	knob += (wanted - knob) * math.min(1, dt * KNOB_EASE)
	icon.Position = UDim2.fromScale(0.5 + knob.X, 0.5 + knob.Y)
end

--[=[
	Where a throw right now would leave from, and which way: from the middle of
	the bomb in hand, at whatever the dot is on -- the arc worked out so the
	bomb comes down right there, mine or no mine. With the dot on nothing (the
	sky), along the camera's tilt (aimDirection) instead. One answer for both
	the throw and the path drawn before it, so the path is exactly where the
	bomb goes -- though the path is only drawn over the mine's rock.
]=]
-- Where a throw already asked for is going (lockAim): the spot the dot was
-- on, and the way it would have gone with nothing there to come down on
type LockedAim = { target: Vector3?, direction: Vector3 }

local function launch(locked: LockedAim?): (CFrame?, Vector3?, RaycastResult?)
	if not character or not character.PrimaryPart then
		return nil, nil, nil
	end

	local camera = workspace.CurrentCamera
	if not camera then
		return nil, nil, nil
	end

	-- From the bomb in hand, so it flies from where it is seen to be -- and
	-- the path drawn before it starts there too. In front of the character
	-- when there is no bomb to measure.
	local root = character.PrimaryPart
	local center = bombCenter()
	local start = if center
		then CFrame.new(center + Vector3.new(0, LAUNCH_RAISE, 0)) * camera.CFrame.Rotation
		else root.CFrame * CFrame.new(0, 1 + LAUNCH_RAISE, -2)

	-- A throw asked for already keeps to what was aimed at then, from wherever
	-- the hand has got to since. Walked out of reach of it meanwhile, it goes
	-- as far as a throw goes toward it and no further: as hard as any other,
	-- never past the bomb's range (the user, 11-21: "the bomb should not
	-- exceed its range")
	if locked then
		local direction = locked.target and throwAt(start.Position, locked.target)
		return start, direction or locked.direction, nil
	end

	-- The aim stick held out (THROW dragged, on a touch screen): at the spot
	-- it points to, whatever the dot is on
	if stickInput then
		local target, below = stickTarget()
		if target then
			local direction = throwAt(start.Position, target)
			return start, direction or aimDirection(camera.CFrame.LookVector), below
		end
	end

	-- Looked through as the path is: past the thrower, the path, bombs in the
	-- air and the petrol pockets a bomb flies through
	refreshIgnore()

	-- Also handed back, so the path can tell at once whether the dot is on
	-- the mine's rock at all
	local hit = aimTarget(camera)
	local direction = (hit and throwAt(start.Position, hit.Position)) or aimDirection(camera.CFrame.LookVector)

	return start, direction, hit
end

--[=[
	Where a throw goes, fixed the moment it is asked for: the spot the dot is
	on -- where the path drawn showed it coming down -- and, should there be
	nothing there to come down on (the sky), the way the camera's tilt throws
	it (aimDirection).

	The bomb only leaves the hand once the arm has wound up, its animation
	loaded and played to THROW_RELEASE, and the player may walk on all the
	while. Thrown from wherever the hand is by then, at what was fixed here,
	it still comes down where they were shown (the user, 11-21: "when i throw
	a bomb and move away while throwing, the bomb will be thrown on other
	place that was initially showed to the player") -- or, walked out of the
	bomb's reach of it by then, as near to it as a throw goes (launch).
]=]
local function lockAim(): LockedAim?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	refreshIgnore()
	local hit = aimTarget(camera)
	return {
		target = hit and hit.Position,
		direction = aimDirection(camera.CFrame.LookVector),
	}
end

-- Petrol pockets: a thrown bomb flies straight through them rather than going
-- off on them
local POCKETS_FOLDER_NAME = "PetrolPockets"

local function isPocket(part: Instance): boolean
	local pockets = workspace:FindFirstChild(POCKETS_FOLDER_NAME)
	return pockets ~= nil and part:IsDescendantOf(pockets)
end

-- Lets `bomb` pass through every pocket in the world: no bounce off them
-- either, not only no blast
local function passThroughPockets(bomb: BasePart)
	local pockets = workspace:FindFirstChild(POCKETS_FOLDER_NAME)
	if not pockets then
		return
	end

	for _, part in pockets:GetDescendants() do
		if part:IsA("BasePart") then
			local constraint = Instance.new("NoCollisionConstraint")
			constraint.Part0 = bomb
			constraint.Part1 = part
			constraint.Parent = bomb
		end
	end
end

-- ── the mine's rock, and the layers a bomb cannot break ──────────────

-- Where the mine's rock is: MineGenerator's folder, and Frag's inside it
local MINE_FOLDER_NAME = "_MINE"
local FRAGMENTS_FOLDER_NAME = "_FRAGMENTS_"
-- The layer a piece of rock came from, 1 at the top (MineGenerator's
-- LAYER_ATTRIBUTE), and the deepest layer this player's bombs break
-- (MiningService publishes it on the player)
local LAYER_ATTRIBUTE = "Layer"
local TIER_ATTRIBUTE = "BombTier"

-- What the player is told: a bomb gone off on rock too deep for it (an error,
-- with its sound), and the arc held on such rock (a plain hint, no sound)
local LANDED_TOO_DEEP = "Your bomb can't break this layer! Upgrade your Bomb Tier."
local AIMED_TOO_DEEP = "Upgrade your Bomb Tier to break this layer!"

--[=[
	Whether `part` is the mine's rock: one of its fragments (what
	MineController builds and carves, in workspace._MINE._FRAGMENTS_)
]=]
local function isMineRock(part: Instance): boolean
	local mine = workspace:FindFirstChild(MINE_FOLDER_NAME)
	local fragments = mine and mine:FindFirstChild(FRAGMENTS_FOLDER_NAME)
	return fragments ~= nil and part:IsDescendantOf(fragments)
end

local function onMineRock(hit: RaycastResult): boolean
	return isMineRock(hit.Instance)
end

--[=[
	Whether `part` is rock deeper than this player's bombs can break: its layer
	below their Bomb Tier -- the rule every client carves the mine by
	(MineController). Never while the tier is not known yet.
]=]
local function tooDeep(part: Instance): boolean
	if not isMineRock(part) then
		return false
	end
	local layer = part:GetAttribute(LAYER_ATTRIBUTE)
	local tier = player:GetAttribute(TIER_ATTRIBUTE)
	return type(layer) == "number" and type(tier) == "number" and layer > tier
end

-- How much farther a blast reaches into each layer above the bomb's tier, a
-- share of its power for every tier past it (BombTierConfig.LayerPowerBonus,
-- as MineController carves by)
local LAYER_BONUS = (function()
	local ok, config = pcall(function()
		return shared("BombTierConfig")
	end)
	return if ok and type(config) == "table" then tonumber(config.LayerPowerBonus) or 0 else 0
end)()
-- How far down from the character's middle the rock it stands on is looked for
local UNDERFOOT_PROBE = 8

--[=[
	How far a blast carves into the rock right under `root`: the bomb's
	Damage, reaching that much farther into a layer above its tier, as every
	client carves it (MineController's reachIn). 0 with nothing under it this
	bomb breaks -- the ground round the pit, or a layer too deep for its tier.
	Up in the air, the bomb's own Damage.
]=]
underfootReach = function(root: BasePart): number
	local radius = tool:GetAttribute("Damage")
	if type(radius) ~= "number" or radius <= 0 then
		return 0
	end
	local floor = workspace:Raycast(root.Position, Vector3.new(0, -UNDERFOOT_PROBE, 0), aimParams)
	if not floor then
		return radius
	end
	if not isMineRock(floor.Instance) then
		return 0
	end
	local layer = floor.Instance:GetAttribute(LAYER_ATTRIBUTE)
	local tier = player:GetAttribute(TIER_ATTRIBUTE)
	if type(layer) ~= "number" or type(tier) ~= "number" then
		return radius
	end
	if layer > tier then
		return 0
	end
	return radius * (1 + LAYER_BONUS * (tier - layer))
end

-- Shown as the game's messages (notifyError, notifyAlert): looked up only
-- when one is needed, since this runs from inside the tool
local function tell(kind: string, message: string)
	local ok, err = pcall(function()
		if kind == "error" then
			shared("notifyError")(message)
		else
			shared("notifyAlert")(message, false)
		end
	end)
	if not ok then
		warn("Bomb: could not show a message:", err)
	end
end

local function throw(locked: LockedAim?)
	local start, direction = launch(locked)
	if not start then return nil end

	local bombClone = script.Parent.Handle:Clone()
	-- The held bomb's fade is for the one in hand; the thrown one is seen
	-- as normal
	bombClone.LocalTransparencyModifier = 0
	for _, descendant in bombClone:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.LocalTransparencyModifier = 0
		end
	end
	bombClone.CFrame = start
	bombClone.Anchored = false
	bombClone.CanCollide = false
	bombClone.Parent = workspace.ThrownBombs
	passThroughPockets(bombClone)

	bombClone.AssemblyLinearVelocity = direction * power

	-- turn collision on after it clears the character
	task.delay(0.15, function()
		if bombClone and bombClone.Parent then
			bombClone.CanCollide = true
		end
	end)

	local landed = false
	local landPos = nil
	local conn

	conn = bombClone.Touched:Connect(function(hit)
		if landed then return end
		if hit:IsDescendantOf(character) then return end
		if hit.Parent == workspace.ThrownBombs then return end
		if isPocket(hit) then return end
		landed = true
		conn:Disconnect()
		playBombVFX(bombClone.Position)
		landPos = bombClone.Position
		bombClone:Destroy()
		SoundController:GetSound("BOMBEXPLOSION"):Play():DestroyIn(1)
		-- Gone off on rock its tier cannot break: said so, and what to do
		if tooDeep(hit) then
			tell("error", LANDED_TOO_DEEP)
		end
	end)
	-- And how long the hand stays empty from here, so everyone else takes the
	-- bomb out of this player's hand for as long as this screen does
	replicate:Fire(bombClone.Position, direction, power, tool.Name, math.max(emptyUntil - os.clock(), 0))

	-- safety timeout so it doesn't fly forever
	task.delay(6, function()
		if not landed then
			landed = true
			pcall(function() conn:Disconnect() end)
			if bombClone and bombClone.Parent then
				landPos = bombClone.Position
				playBombVFX(bombClone.Position)
				bombClone:Destroy()
				SoundController:GetSound("BOMBEXPLOSION"):Play():DestroyIn(1)
			end
		end
	end)

	while not landed do
		task.wait()
	end

	return landPos
end

-- ── the path drawn before a throw ────────────────────────────────────

-- How the path looks: spheres this far apart along the arc, in a pattern of
-- three small ones then a bigger one, white and this see-through -- red the
-- moment it comes down on rock too deep for this player's bombs (tooDeep)
local PATH_SPACING = 1.6
local PATH_SMALL = 0.35
local PATH_BIG = 0.7
local PATH_EVERY_BIG = 4
local PATH_TRANSPARENCY = 0.3
local PATH_COLOR = Color3.new(1, 1, 1)
local PATH_BLOCKED_COLOR = Color3.fromRGB(255, 40, 40)
-- The arc held on such rock this many seconds tells the player to upgrade:
-- once for as long as it stays there, and never again within HINT_GAP of the
-- last time, should the aim flick on and off it
local HINT_AFTER = 0.3
local HINT_GAP = 4
-- How far out from the middle of the bomb the first sphere is
local PATH_FIRST = 0.8

-- The blast where it would land: the very sphere a bomb carves out of the
-- rock -- centred where it hits, as wide as its Damage -- drawn as a glowing
-- ForceField dome. The half inside the ground is hidden by the rock, so what
-- shows is a dome on the pit floor holding exactly what will be dug out, with
-- a bright seam where it cuts into the rock.
local BLAST_COLOR = Color3.fromRGB(255, 150, 50)
-- How big the dome is drawn, against the real blast: 1 is the exact sphere
-- the bomb carves; less draws it smaller than what will actually be dug
local BLAST_SCALE = 0.4
-- ForceField draws brighter the less see-through it is
local BLAST_TRANSPARENCY = 0.2
-- A small solid marker right on the point of impact
local CORE_COLOR = Color3.fromRGB(255, 235, 200)
local CORE_SIZE = 0.6
local CORE_TRANSPARENCY = 0.1
-- How it comes and goes: grows in from nothing when the aim first lands on
-- rock and shrinks away when it leaves -- the share of the way covered per
-- second, eased
local BLAST_GROW_SPEED = 12
-- A slow, easy breath while it is up, on the floor and the walls alike: this
-- much bigger and smaller than its size (0.08 is 8% either way), this many
-- times a second
local BLAST_PULSE = 0.08
local BLAST_PULSE_SPEED = 0.6

-- How the arc is followed: in steps of this many seconds of flight, for at
-- most this long -- past that it is off into the distance anyway
local PATH_STEP = 0.07
local PATH_MAX_TIME = 3

-- How often the path is worked out, a second, at most, on a touch-only device
-- (a phone or tablet), where every raycast counts. Every frame anywhere else.
local PATH_RATE_TOUCH = 30

local pathFolder = Instance.new("Folder")
pathFolder.Name = "BombPath"
pathFolder.Parent = workspace

-- The spheres, made once and reused frame after frame
local pathDots = {}
-- How many of them are out in the world right now (the first this many)
local pathShown = 0
-- Whether they are red: the path coming down on rock too deep to break
local pathBlocked = false

local function pathDot(index: number): BasePart
	local dot = pathDots[index]
	if not dot then
		local size = if index % PATH_EVERY_BIG == 0 then PATH_BIG else PATH_SMALL
		dot = Instance.new("Part")
		dot.Name = "PathDot"
		dot.Shape = Enum.PartType.Ball
		dot.Size = Vector3.new(size, size, size)
		dot.Color = if pathBlocked then PATH_BLOCKED_COLOR else PATH_COLOR
		dot.Material = Enum.Material.SmoothPlastic
		dot.Transparency = PATH_TRANSPARENCY
		dot.Anchored = true
		dot.CanCollide = false
		dot.CanQuery = false
		dot.CanTouch = false
		dot.CastShadow = false
		pathDots[index] = dot
	end
	return dot
end

-- The blast dome and its core: made once, moved and sized every frame
local function marker(name: string, size: number, color: Color3, material: Enum.Material, transparency: number): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.new(size, size, size)
	part.Color = color
	part.Material = material
	part.Transparency = transparency
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	return part
end

local blastDome = marker("BlastDome", 1, BLAST_COLOR, Enum.Material.ForceField, BLAST_TRANSPARENCY)
local blastCore = marker("BlastCore", CORE_SIZE, CORE_COLOR, Enum.Material.Neon, CORE_TRANSPARENCY)

-- How far grown in it is, 0 to 1, and where it last stood -- kept while it
-- shrinks away, so it does not jump as it goes
local blastShown = 0
local blastAt: Vector3? = nil

--[=[
	Moves the blast dome along a frame: onto `position` if there is one, growing
	in toward full size, or shrinking away where it was when there is not.
	Breathing slowly in and out the whole time it is up.
]=]
local function updateBlast(position: Vector3?, dt: number)
	local radius = tool:GetAttribute("Damage")
	if type(radius) ~= "number" or radius <= 0 then
		position = nil
	end

	if position then
		blastAt = position
	end

	local target = if position then 1 else 0
	blastShown += (target - blastShown) * math.min(1, dt * BLAST_GROW_SPEED)
	if target == 0 and blastShown < 0.01 then
		blastShown = 0
	end

	if blastShown <= 0 or not blastAt then
		if blastDome.Parent then
			blastDome.Parent = nil
			blastCore.Parent = nil
		end
		return
	end

	-- Eased so it overshoots nothing and settles softly
	local grown = 1 - (1 - blastShown) ^ 3
	-- It swells and shrinks in place, smoothly, round where it hits
	local swell = 1 + BLAST_PULSE * math.sin(os.clock() * BLAST_PULSE_SPEED * math.pi * 2)
	local diameter = (radius :: number) * 2 * BLAST_SCALE * grown * swell

	blastDome.Size = Vector3.new(diameter, diameter, diameter)
	blastDome.Position = blastAt
	blastCore.Size = Vector3.new(CORE_SIZE, CORE_SIZE, CORE_SIZE) * grown
	blastCore.Position = blastAt

	if blastDome.Parent ~= pathFolder then
		blastDome.Parent = pathFolder
		blastCore.Parent = pathFolder
	end
end

-- Every sphere red, or every one white, as the path turns onto rock too deep
-- to break or off it -- at once, the frame it does
local function setPathBlocked(blocked: boolean)
	if blocked == pathBlocked then
		return
	end
	pathBlocked = blocked
	local color = if blocked then PATH_BLOCKED_COLOR else PATH_COLOR
	for _, dot in pathDots do
		dot.Color = color
	end
end

-- Since when the path has come down on rock too deep to break, whether the
-- hint has been shown for this stay on it, and when it last was (HINT_AFTER)
local blockedSince: number? = nil
local hinted = false
local hintedAt = -math.huge

local function noteBlocked(blocked: boolean, now: number)
	if not blocked then
		blockedSince = nil
		hinted = false
		return
	end
	blockedSince = blockedSince or now
	if not hinted and now - (blockedSince :: number) >= HINT_AFTER and now - hintedAt >= HINT_GAP then
		hinted = true
		hintedAt = now
		tell("hint", AIMED_TOO_DEEP)
	end
end

-- Takes away every sphere from `from` on -- only as far as any are out, so a
-- path already hidden costs nothing to hide again every frame
local function hidePath(from: number)
	for index = from, pathShown do
		local dot = pathDots[index]
		if dot and dot.Parent then
			dot.Parent = nil
		end
	end
	pathShown = math.min(pathShown, from - 1)
end

-- When the path was last worked out, and where its blast stood then: on a
-- touch-only device it is worked out PATH_RATE_TOUCH times a second, and the
-- frames between keep the blast breathing where it was
local pathUpdatedAt = 0
local lastBlastAt: Vector3? = nil

--[=[
	Draws where a throw right now would fly: the same start, direction and
	speed as the throw, falling with the world's gravity, up to the first thing
	it would hit. Only while a bomb could actually be thrown -- in hand, not
	reloading, and not with the dot on a petrol pocket, where the click is
	the hose's.
]=]
local function updatePath(dt: number)
	-- The aim stick's knob, every frame
	updateKnob(dt)

	local now = os.clock()
	-- With the aim stick held, the dot on a pocket keeps nothing back: the
	-- stick aims, not the dot. Its drag taken back onto THROW draws nothing.
	local ready = equipped
		and now >= emptyUntil
		and not (pocketTargeted and not stickInput)
		and not winding
		and not stickCancelling()
	if not ready then
		hidePath(1)
		lastBlastAt = nil
		updateBlast(nil, dt)
		-- Not held while it is not shown: counted afresh once it is again
		blockedSince = nil
		return
	end

	-- On a phone or tablet, worked out at most PATH_RATE_TOUCH times a second:
	-- the frames between leave the path where it is and keep the blast
	-- breathing in place
	local touchOnly = UserInputService.TouchEnabled and not UserInputService.MouseEnabled
	if touchOnly and now - pathUpdatedAt < 1 / PATH_RATE_TOUCH then
		updateBlast(lastBlastAt, dt)
		return
	end
	pathUpdatedAt = now

	local start, direction, aimHit = launch()

	-- Nothing to draw unless the dot is on the mine's rock: the path is only
	-- ever shown there, so off the mine it is not worked out at all -- the
	-- whole walk down the arc, a raycast a step, is skipped
	if not (start and aimHit and onMineRock(aimHit)) then
		hidePath(1)
		lastBlastAt = nil
		updateBlast(nil, dt)
		noteBlocked(false, now)
		return
	end

	local origin = start.Position
	local velocity = direction * power
	local gravity = Vector3.new(0, -workspace.Gravity, 0)
	-- Past the same things the dot's ray passes: the thrower, the path, bombs
	-- in the air and the petrol pockets the bomb flies through (launch has
	-- just brought that list up to date)
	local pathParams = aimParams

	local count = 0
	-- How far along the arc since the last sphere: set so the first one is
	-- PATH_FIRST out from the middle of the bomb
	local sinceDot = PATH_SPACING - PATH_FIRST
	local position = origin
	local t = 0
	local landing = nil

	while t < PATH_MAX_TIME do
		local nextT = t + PATH_STEP
		local nextPosition = origin + velocity * nextT + gravity * (0.5 * nextT * nextT)

		local hit = workspace:Raycast(position, nextPosition - position, pathParams)
		local segmentEnd = if hit then hit.Position else nextPosition
		local segment = segmentEnd - position
		local length = segment.Magnitude

		if length > 1e-4 then
			local unit = segment / length
			-- Spheres every PATH_SPACING along this stretch, carrying on from
			-- wherever the last stretch left off
			local along = PATH_SPACING - sinceDot
			while along <= length do
				count += 1
				local dot = pathDot(count)
				dot.Position = position + unit * along
				if dot.Parent ~= pathFolder then
					dot.Parent = pathFolder
				end
				along += PATH_SPACING
			end
			sinceDot = length - (along - PATH_SPACING)
		end

		if hit then
			landing = hit
			break
		end
		position = nextPosition
		t = nextT
	end

	-- The path and the blast where it lands, on the mine's rock only -- floor
	-- and walls. Anywhere else nothing is drawn at all: the throw still goes,
	-- it just is not shown.
	local onRock = landing ~= nil and onMineRock(landing)
	pathShown = math.max(pathShown, count)
	hidePath(if onRock then count + 1 else 1)
	lastBlastAt = if onRock then landing.Position else nil
	updateBlast(lastBlastAt, dt)

	-- Coming down on rock too deep for this player's bombs: red at once, and
	-- the hint once it has stayed there HINT_AFTER
	local blocked = onRock and tooDeep(landing.Instance)
	setPathBlocked(blocked)
	noteBlocked(blocked, now)
end

local pathConnection = RunService.RenderStepped:Connect(updatePath)

-- Zooming between first and third person changes how the bomb in hand is
-- seen (fadeFor), so it is looked at afresh the moment that flips
local wasThirdPerson = isThirdPerson()
local zoomConnection = RunService.RenderStepped:Connect(function()
	local now = isThirdPerson()
	if now ~= wasThirdPerson then
		wasThirdPerson = now
		applyFade()
	end
end)

-- The bomb going (a respawn, a different bomb equipped from the shop) takes
-- its path with it, rather than leaving spheres hanging in the air
tool.Destroying:Connect(function()
	pathConnection:Disconnect()
	zoomConnection:Disconnect()
	pathFolder:Destroy()
end)

-- ── the arms: held, running, throwing ────────────────────────────────

-- Whichever of the hold and the run is on, swapped as the player starts and
-- stops moving -- and neither while the hand is empty, from the throw until
-- the reload brings the bomb back: "hold", "run" or "empty"
local holdConnection = nil
local holdMode = nil

local function isMoving(): boolean
	local root = character and character.PrimaryPart
	if not (humanoid and root) then
		return false
	end
	local velocity = root.AssemblyLinearVelocity
	return humanoid.MoveDirection.Magnitude > 0.1
		and Vector3.new(velocity.X, 0, velocity.Z).Magnitude > RUN_ABOVE
end

--[=[
	Roblox's character Animate script plays a "hold a tool" pose (toolnone)
	the whole time any Tool is equipped, and it holds the right arm up. With
	the bomb gone from the hand that just leaves the arm raised over nothing,
	so it is weighted down to nothing while the hand is empty -- the arm drops
	into the ordinary idle and run with the other one -- and back up once the
	bomb is in hand again. Weighted rather than stopped: Animate would start a
	stopped one again.
]=]
local function setToolPoseWeight(weight: number)
	if not animator then
		return
	end
	for _, track in animator:GetPlayingAnimationTracks() do
		local animation = track.Animation
		if animation and (animation.Name == "ToolNoneAnim" or (animation.Parent and animation.Parent.Name == "toolnone")) then
			if track.WeightTarget ~= weight then
				track:AdjustWeight(weight, HOLD_FADE)
			end
		end
	end
end

local function updateHold()
	if not (animTrack and runTrack) then
		return
	end

	-- Kept down every frame the hand is empty, in case Animate starts the
	-- tool pose afresh meanwhile
	if os.clock() < emptyUntil then
		setToolPoseWeight(0)
	end

	local mode = if os.clock() < emptyUntil
		then "empty"
		elseif isMoving() then "run"
		else "hold"
	if mode == holdMode then
		return
	end
	holdMode = mode

	if mode == "run" then
		setToolPoseWeight(1)
		animTrack:Stop(HOLD_FADE)
		runTrack:Play(HOLD_FADE)
	elseif mode == "hold" then
		setToolPoseWeight(1)
		runTrack:Stop(HOLD_FADE)
		animTrack:Play(HOLD_FADE)
	else
		-- Nothing in the hand: nothing to hold it with
		animTrack:Stop(HOLD_FADE)
		runTrack:Stop(HOLD_FADE)
	end
end

local function startHold()
	holdMode = nil
	if holdConnection then
		holdConnection:Disconnect()
	end
	holdConnection = RunService.Heartbeat:Connect(updateHold)
	updateHold()
end

local function stopHold()
	if holdConnection then
		holdConnection:Disconnect()
		holdConnection = nil
	end
	-- Whatever tool comes out next holds it as usual
	setToolPoseWeight(1)
	for _, track in { animTrack, runTrack, throwUpTrack, throwFrontTrack } do
		if track then
			track:Stop()
		end
	end
end

-- The throw that matches where this one is going: up, or out in front / down.
-- Judged on the aim the bomb actually flies along, not the camera's raw tilt.
-- Returns the track playing, if any.
local function playThrow(locked: LockedAim?): AnimationTrack?
	local _, direction = launch(locked)
	if not direction then
		return nil
	end
	local up = math.asin(math.clamp(direction.Y, -1, 1)) > THROW_UP_ABOVE
	local track = if up then throwUpTrack else throwFrontTrack
	if track then
		track:Play(THROW_FADE_IN)

		-- Faded out over its last THROW_FADE_OUT seconds, back into whatever
		-- is underneath -- the hold, the run or the empty hand -- instead of
		-- stopping dead on its final frame
		task.spawn(function()
			local waited = 0
			while track.Length <= 0 and waited < THROW_LOAD_WAIT do
				waited += task.wait()
			end
			local fadeFrom = math.max(track.Length - THROW_FADE_OUT, 0)
			while track.IsPlaying and track.TimePosition < fadeFrom do
				task.wait()
			end
			if track.IsPlaying then
				track:Stop(THROW_FADE_OUT)
			end
		end)
	end
	return track
end

-- Waits for the moment the bomb leaves the hand: THROW_RELEASE of the way
-- through the throw animation. False if the bomb was put away meanwhile.
local function waitForRelease(track: AnimationTrack?): boolean
	if track then
		local waited = 0
		while track.Length <= 0 and waited < THROW_LOAD_WAIT do
			waited += task.wait()
		end
		local releaseAt = track.Length * THROW_RELEASE
		while equipped and track.IsPlaying and track.TimePosition < releaseAt do
			task.wait()
		end
	end
	return equipped
end

--[=[
	Throws, if one can go now (the limiter): at `given` -- where the aim stick
	pointed as it was let go -- or, with none, at what the dot is on as it is
	asked for (lockAim). True if one went.
]=]
local function throwNow(given: LockedAim?): boolean
	if not limit() then
		return false
	end

	local reload = reloadTime or 0
	local clickedAt = os.clock()
	-- Where it goes, fixed now: the stick's spot, or the dot's as the click
	-- came (lockAim)
	local aim = given or lockAim()

	-- The arm winds up first; the bomb goes as the throw nears its end.
	-- Off the input's thread, so the click is answered at once.
	winding = true
	showReady()
	task.spawn(function()
		local released = waitForRelease(playThrow(aim))
		winding = false
		if not released then
			showReady()
			return
		end

		-- Thrown: the hand is empty until the reload lets the next one go, at
		-- the same moment the limiter does -- counted from the click
		emptyUntil = clickedAt + reload
		reloadFrom = clickedAt
		-- The bomb in hand stays seen a moment past the release, so it does not
		-- vanish from the fingers the very frame the thrown one appears
		hiddenFrom = os.clock() + HIDE_AFTER_THROW
		task.delay(HIDE_AFTER_THROW, applyFade)
		showReload()
		task.delay(math.max(emptyUntil - os.clock(), 0), applyFade)
		-- (lit again the moment the next one can go)
		showReady()
		task.delay(math.max(emptyUntil - os.clock(), 0), showReady)

		local pos = throw(aim)
		if pos then
			dig:Fire(pos)
		end
	end)
	return true
end

local function handleAction(_, state)
	if state ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	-- Looking at a petrol pocket: let the click through to the hose instead
	if pocketTargeted then
		return Enum.ContextActionResult.Pass
	end
	throwNow(nil)
	return Enum.ContextActionResult.Sink
end

-- A finger down on THROW: the aim stick taken hold of. Not with the dot on a
-- petrol pocket or a hose, where the press is the hold on its prompt
-- (HoldsPrompt), nor with no bomb out.
local function stickPress(input: InputObject)
	if pocketTargeted or not equipped then
		return
	end
	stickInput = input
	stickFrom = Vector2.new(input.Position.X, input.Position.Y)
	stickDragged = false
	stickAhead = cameraAhead()
end

-- The aim stick let go of without a throw
local function stickDrop()
	stickInput = nil
	stickDragged = false
	stickAhead = nil
end

-- The humanoid whose AutoRotate the turning holds off, and what that was
local faceHeld: Humanoid? = nil
local faceAutoRotate = true

--[=[
	What turns the character: a constraint on its root, eased round to the way
	it is given (FACE_RESPONSIVENESS) and keeping it upright -- never its
	CFrame set frame after frame, which the character fell and slid about
	under as it was turned (the user, 11-29: "i am still falling when
	shooting, also i move while aiming"). Made on the root the first time it
	is wanted, again on a new root after a respawn; off whenever nothing is
	being faced.
]=]
local faceAttachment: Attachment? = nil
local faceAlign: AlignOrientation? = nil

local function faceRig(root: BasePart): AlignOrientation
	if faceAlign and faceAttachment and faceAlign.Parent == root and faceAttachment.Parent == root then
		return faceAlign
	end
	if faceAlign then
		faceAlign:Destroy()
	end
	if faceAttachment then
		faceAttachment:Destroy()
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = "BombFacing"
	attachment.Parent = root
	local align = Instance.new("AlignOrientation")
	align.Name = "BombFacing"
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.Responsiveness = FACE_RESPONSIVENESS
	align.MaxTorque = math.huge
	align.Enabled = false
	align.Parent = root
	faceAttachment = attachment
	faceAlign = align
	return align
end

-- The turn about the vertical that faces `direction` (CFrame.Angles' own)
local function yawOf(direction: Vector3): number
	return math.atan2(-direction.X, -direction.Z)
end

-- The turning let go of: the constraint off, and the humanoid given its
-- AutoRotate back
local function releaseFacing()
	if faceAlign and faceAlign.Enabled then
		faceAlign.Enabled = false
	end
	local held = faceHeld
	faceHeld = nil
	if held and held.Parent then
		held.AutoRotate = faceAutoRotate
	end
end

--[=[
	The character a frame on, toward where the bomb is aimed (the user, 11-29:
	"you should rotate while the player is aiming"; "i dont want to move, only
	to rotate"):

	- while the aim stick is pulled it stands where it is, in either view --
	  told not to move after the control scripts have moved it this frame
	  (bound just after them), so the stick turns it and it walks nowhere
	- in third person it turns to the stick's way while it is pulled, so the
	  throw plays toward where it goes rather than out over the shoulder:
	  turned by its constraint (faceRig), with its AutoRotate off for that
	  long, as a gun aimed in third person holds it (ThirdPersonAimController).
	  Let go of the moment the stick is: never held round through the throw
	  itself, which tripped the character as the throw played (the user,
	  11-29, "i am still falling"; measured FallingDown while throwing, every
	  time, never while aiming). In first person the camera turns it already.
]=]
local function updateFacing()
	local root = character and character.PrimaryPart
	local turning = character and character:FindFirstChildOfClass("Humanoid")
	if not (root and turning) then
		releaseFacing()
		return
	end

	local heading = (stickHeading())
	if heading then
		turning:Move(Vector3.zero)
	end

	local wanted = if isThirdPerson() then heading else nil
	if not wanted then
		releaseFacing()
		return
	end

	if faceHeld ~= turning then
		releaseFacing()
		faceHeld = turning
		faceAutoRotate = turning.AutoRotate
	end
	-- Checked every frame: the camera scripts turn it back on whenever the
	-- rotation type changes
	if turning.AutoRotate then
		turning.AutoRotate = false
	end
	local align = faceRig(root)
	align.CFrame = CFrame.Angles(0, yawOf(wanted), 0)
	if not align.Enabled then
		align.Enabled = true
	end
end

--[=[
	The finger let go of THROW: the bomb thrown where the stick points, or --
	a tap that never dragged -- at what the dot is on, as a press always threw;
	or nothing, the drag taken back onto the button. Nothing either when it
	was let go because the button went (put away, a mouse taken up).
]=]
local function stickRelease()
	if not stickInput then
		return
	end
	local target = stickTarget()
	local dragged = stickDragged
	stickDrop()
	if not (equipped and throwButton and throwButton.Button.Visible) then
		return
	end
	if target then
		local camera = workspace.CurrentCamera
		local fallback = if camera then aimDirection(camera.CFrame.LookVector) else Vector3.new(0, 0, -1)
		throwNow({ target = target, direction = fallback })
	elseif not dragged and not pocketTargeted then
		-- (a tap with the dot on a pocket or a hose is theirs, as a click is)
		throwNow(nil)
	end
end

-- Let go wherever on the screen the finger is lifted
local stickEnded = UserInputService.InputEnded:Connect(function(input: InputObject)
	if input == stickInput then
		stickRelease()
	end
end)
-- And a finger whose end went unseen: let go the frame it is over -- one the
-- system took away (Cancel) throwing nothing
local stickWatch = RunService.Heartbeat:Connect(function()
	local input = stickInput
	if not input then
		return
	end
	if input.UserInputState == Enum.UserInputState.Cancel then
		stickDrop()
	elseif input.UserInputState == Enum.UserInputState.End then
		stickRelease()
	end
end)
-- The turning and the standing still, every frame: just after the control
-- scripts have moved the character for this frame (theirs is bound at
-- Input), so the stop has the last word. Named for this one tool: every bomb
-- carried runs its own.
local FACE_BIND = "BombFacing" .. HttpService:GenerateGUID(false)
RunService:BindToRenderStep(FACE_BIND, Enum.RenderPriority.Input.Value + 1, updateFacing)
tool.Destroying:Connect(function()
	stickEnded:Disconnect()
	stickWatch:Disconnect()
	RunService:UnbindFromRenderStep(FACE_BIND)
	releaseFacing()
	if faceAlign then
		faceAlign:Destroy()
	end
	if faceAttachment then
		faceAttachment:Destroy()
	end
end)
setup()
tool.Equipped:Connect(function()

	-- Held still, or carried at a run, swapping as the player moves
	if character then
		startHold()
	end

	equipped = true
	applyFade()
	-- Put away mid-reload and back out: the ring picks up where it is
	showReload()
	ContextActionService:BindAction(
		ACTION,
		handleAction,
		UiTouchButton == nil,
		Enum.UserInputType.MouseButton1,
		Enum.KeyCode.ButtonR2
	)
	if UiTouchButton then
		if not throwButton then
			throwButton = UiTouchButton.add({
				name = "Throw",
				spot = "main",
				art = "bomb",
				-- Held, the aim stick; thrown as it is let go (stickRelease)
				onPress = function(input: InputObject)
					stickPress(input)
				end,
			})
			-- With the dot on a pocket or a hose, its press is the hold on that
			-- prompt: a phone's way to connect the pocket, or take the hose off
			-- (PromptHighlightController's HoldsPrompt) -- no stick then
			throwButton.Button:SetAttribute("HoldsPrompt", true)
		end
		throwButton.setVisible(true)
		showReady()
	end
end)

tool.Unequipped:Connect(function()
	stopHold()

	equipped = false
	-- Put away: the next time out, the hint can come again
	hinted = false
	applyFade()
	showReload()
	ContextActionService:UnbindAction(ACTION)
	-- A drag under way when it is put away throws nothing
	stickDrop()
	if throwButton then
		throwButton.setVisible(false)
	end
end)

-- The tool gone (died with, swapped for another): its button with it
tool.Destroying:Connect(function()
	if throwButton then
		throwButton.destroy()
		throwButton = nil
	end
end)
