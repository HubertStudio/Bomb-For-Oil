--!nonstrict

--[=[
	What the screen does when you are hurt: its edges flash a soft dark red
	and fade, harder the bigger the hit and hardest on the side it came from,
	with a small jolt of the view -- and, struck by a zombie, Roblox's own
	hurt sound; and while your health is low they stay faintly red, beating
	with the heartbeat you hear then.

	No blood and nothing splashed (the age rating): a clean glow at the edges,
	never over the middle of the view. Client only, like the health bar.

	The edges are four frames, one along each side, each fading out toward the
	middle (UIGradient), its strength the frame's own transparency -- so a
	side can be lit on its own. A frame runs only while something shows.

	  HurtVignette.hurt(damage, maxHealth, character)  a hit landed
	  HurtVignette.setLow(on)                          the low-health heartbeat started or stopped
	  HurtVignette.flash()                             died: every edge at once (DeathMomentController)
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local NPCController = shared("NPCController")
local SoundController = shared("SoundController")
local stompShake = shared("stompShake")

local LocalPlayer = Players.LocalPlayer

-- The red, and how far in from each edge it reaches (shares of the screen)
local COLOR = Color3.fromRGB(165, 16, 16)
local DEPTH_TOP_BOTTOM = 0.3
local DEPTH_SIDES = 0.24

-- Below everything on the HUD (GameHud is 10), over the world
local DISPLAY_ORDER = 3

-- A hit: how strong at the very edge (0 clear, 1 solid), from its share of
-- max health -- a scratch still shows, a big hit near enough fills the edge
local HIT_MIN, HIT_MAX = 0.42, 0.85
local HIT_PER_SHARE = 3
-- In fast, out slower: seconds
local HIT_RISE = 0.05
local HIT_FADE = 0.5
-- With a direction, the sides away from it keep this share of the flash
local AWAY_SHARE = 0.3
-- Smaller than this lost, and it is regeneration noise, not a hit
local MIN_DAMAGE = 0.5

-- The jolt of the view: stompShake's, at this strength, more for bigger hits
local KICK_MIN, KICK_MAX = 0.22, 0.5
local KICK_PER_SHARE = 1.5

-- Struck by a zombie: Roblox's own hurt sound, shipped in every client (its
-- other is rbxasset://sounds/ouch.ogg), through the UI group like the
-- heartbeat so the volume settings take it; a touch higher or lower each
-- time, and no closer together than HIT_SOUND_GAP however many land
local HIT_SOUND_ID = "rbxasset://sounds/oof.ogg"
local HIT_SOUND_VOLUME = 0.35
local HIT_SOUND_PITCH = 0.05
local HIT_SOUND_GAP = 0.25

-- Whatever struck you: the nearest zombie striking at you within STRIKE_REACH
-- (one with a gun stands off), or failing that the nearest at all within
-- NEAR_REACH; none (a bomb, a fall) and the flash is all round
local STRIKE_REACH = 80
local NEAR_REACH = 10

-- Low health: always this strong at the edge, and each beat of the heart up
-- by LOW_BEAT more -- swelling in and dying away as the sound does
-- (SoundFades: LowHealthHeartbeat In 1, Out 1.5)
local LOW_BASE = 0.16
local LOW_BEAT = 0.22
local LOW_FADE_IN = 1
local LOW_FADE_OUT = 1.5

-- The heartbeat loop (LowHealthHeartbeat, as uploaded: sound-build), measured:
-- 5 seconds of four lub-dubs, each thump's loudest at these seconds in
local LOOP = 5
local BEATS = { 0.16, 0.56, 1.26, 1.68, 2.57, 2.97, 3.77, 4.14 }
-- Each beat: up over BEAT_RISE before its loudest, down over BEAT_FALL after
local BEAT_RISE = 0.06
local BEAT_FALL = 0.32

local HurtVignette = {}

local gui = nil -- the ScreenGui, once built
local sides = nil -- [name] = { frame, shown }
local hitAt = nil -- os.clock() of the last hit
local hitPeak = { Top = 0, Bottom = 0, Left = 0, Right = 0 }
local lowSince = nil -- os.clock() the heartbeat started, while it plays
local lowEndedAt = nil -- and when it stopped, while the red dies away
local lowLevelAtEnd = 0
local connection = nil
local hitSound: Sound? = nil
local hitSoundAt = 0

local function build()
	if sides then
		return
	end

	gui = Instance.new("ScreenGui")
	gui.Name = "HurtVignette"
	gui.DisplayOrder = DISPLAY_ORDER
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ResetOnSpawn = false
	gui.Enabled = false

	-- Each side: where it sits, how big, and which way its fade runs (the
	-- gradient's transparency goes from the edge, 0, to the middle, 1)
	local layout = {
		Top = { UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, DEPTH_TOP_BOTTOM, 0), 90 },
		Bottom = { UDim2.new(0, 0, 1 - DEPTH_TOP_BOTTOM, 0), UDim2.new(1, 0, DEPTH_TOP_BOTTOM, 0), -90 },
		Left = { UDim2.new(0, 0, 0, 0), UDim2.new(DEPTH_SIDES, 0, 1, 0), 0 },
		Right = { UDim2.new(1 - DEPTH_SIDES, 0, 0, 0), UDim2.new(DEPTH_SIDES, 0, 1, 0), 180 },
	}

	sides = {}
	for name, spec in layout do
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.Position = spec[1]
		frame.Size = spec[2]
		frame.BorderSizePixel = 0
		frame.BackgroundColor3 = COLOR
		frame.BackgroundTransparency = 1
		frame.Active = false
		frame.Interactable = false

		local gradient = Instance.new("UIGradient")
		gradient.Rotation = spec[3]
		-- Eased: strong right at the edge, gone well before the middle
		gradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.35, 0.55),
			NumberSequenceKeypoint.new(0.7, 0.88),
			NumberSequenceKeypoint.new(1, 1),
		})
		gradient.Parent = frame

		frame.Parent = gui
		sides[name] = { frame = frame, shown = -1 }
	end

	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
end

-- How loud the heartbeat is `since` seconds after the loop started, 0 to 1
local function beatAt(since: number): number
	local phase = since % LOOP
	local level = 0
	for _, peak in BEATS do
		-- This beat, and the one a loop earlier still dying away past the wrap
		for _, at in { peak, peak - LOOP } do
			local d = phase - at
			local v = if d < 0 then 1 + d / BEAT_RISE else 1 - d / BEAT_FALL
			if v > level then
				level = v
			end
		end
	end
	return math.clamp(level, 0, 1)
end

-- The low-health red now, at the edge, 0 to 1
local function lowLevel(now: number): number
	if lowSince then
		local swell = math.min((now - lowSince) / LOW_FADE_IN, 1)
		return (LOW_BASE + LOW_BEAT * beatAt(now - lowSince)) * swell
	elseif lowEndedAt then
		local left = 1 - (now - lowEndedAt) / LOW_FADE_OUT
		if left <= 0 then
			lowEndedAt = nil
			return 0
		end
		return lowLevelAtEnd * left
	end
	return 0
end

-- A hit's flash now, as a share of its peak: up fast, eased down
local function hitLevel(now: number): number
	if not hitAt then
		return 0
	end
	local s = now - hitAt
	if s < HIT_RISE then
		return s / HIT_RISE
	end
	local t = (s - HIT_RISE) / HIT_FADE
	if t >= 1 then
		hitAt = nil
		return 0
	end
	return (1 - t) * (1 - t)
end

local function step()
	local now = os.clock()
	local low = lowLevel(now)
	local hit = hitLevel(now)

	local showing = false
	for name, side in sides do
		local level = math.max(low, hitPeak[name] * hit)
		if level > 0.004 then
			showing = true
		end
		-- Written only when it has visibly moved
		if math.abs(level - side.shown) > 0.004 then
			side.shown = level
			side.frame.BackgroundTransparency = 1 - level
		end
	end

	if not showing and not hitAt and not lowSince and not lowEndedAt then
		gui.Enabled = false
		if connection then
			connection:Disconnect()
			connection = nil
		end
	end
end

local function run()
	build()
	gui.Enabled = true
	if not connection then
		connection = RunService.RenderStepped:Connect(step)
	end
end

-- Whatever just struck `character` (standing at `at`): a zombie's position, or nil
local function attackerOf(character: Model, at: Vector3): Vector3?
	local system = NPCController:GetSystem()
	local entities = system and system.entities
	if not entities then
		return nil
	end

	local striking, strikingAway = nil, STRIKE_REACH
	local nearest, nearestAway = nil, NEAR_REACH
	for _, entity in entities do
		local render = entity.render
		local where = (render and render.lastPosition) or entity.position
		if not where then
			continue
		end
		local away = (where - at).Magnitude
		if entity.state == "Attack" and entity.target == character and away < strikingAway then
			striking, strikingAway = where, away
		elseif away < nearestAway then
			nearest, nearestAway = where, away
		end
	end
	return striking or nearest
end

-- Roblox's hurt sound, unless one was only just heard
local function playHitSound()
	local now = os.clock()
	if now - hitSoundAt < HIT_SOUND_GAP then
		return
	end
	hitSoundAt = now

	if not hitSound then
		local sound = Instance.new("Sound")
		sound.Name = "HurtSound"
		sound.SoundId = HIT_SOUND_ID
		sound.Volume = HIT_SOUND_VOLUME
		sound.SoundGroup = SoundController:GetGroup("UI")
		sound.Parent = SoundService
		hitSound = sound
	end
	local sound = hitSound :: Sound
	sound.PlaybackSpeed = 1 + (math.random() * 2 - 1) * HIT_SOUND_PITCH
	sound.TimePosition = 0
	sound:Play()
end

--[=[
	A hit of `damage` landed, out of `maxHealth`, on `character`: the edges
	flash, hardest on the side it came from, and the view jolts -- and, a
	zombie having struck it, the hurt sound plays.
]=]
function HurtVignette.hurt(damage: number, maxHealth: number, character: Model?)
	if damage < MIN_DAMAGE then
		return
	end
	local share = if maxHealth > 0 then damage / maxHealth else 0.2
	local strength = math.clamp(HIT_MIN + share * HIT_PER_SHARE, HIT_MIN, HIT_MAX)

	-- Which side: the attacker against the way the camera looks, flat
	local camera = workspace.CurrentCamera
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local from = if root and character then attackerOf(character, root.Position) else nil
	local weights = { Top = 1, Bottom = 1, Left = 1, Right = 1 }
	if from and camera and root then
		local look = camera.CFrame.LookVector
		local forward = Vector3.new(look.X, 0, look.Z)
		local toward = Vector3.new(from.X - root.Position.X, 0, from.Z - root.Position.Z)
		if forward.Magnitude > 1e-3 and toward.Magnitude > 1e-3 then
			forward = forward.Unit
			toward = toward.Unit
			local right = forward:Cross(Vector3.yAxis)
			local ahead, across = toward:Dot(forward), toward:Dot(right)
			local function weigh(v)
				return AWAY_SHARE + (1 - AWAY_SHARE) * math.max(v, 0)
			end
			weights = { Top = weigh(ahead), Bottom = weigh(-ahead), Left = weigh(-across), Right = weigh(across) }
		end
	end

	-- A new hit over one still fading: as strong as whichever is stronger now
	local now = os.clock()
	local fading = hitLevel(now)
	for name, weight in weights do
		hitPeak[name] = math.max(strength * weight, hitPeak[name] * fading)
	end
	hitAt = now
	run()

	if camera then
		stompShake.play(camera.Focus.Position, math.clamp(KICK_MIN + share * KICK_PER_SHARE, KICK_MIN, KICK_MAX))
	end

	-- A zombie did it (a bomb or a fall has no one to find)
	if from then
		playHitSound()
	end
end

-- The low-health heartbeat started (true) or stopped (false): the edges beat
-- with it, swelling in and dying away as it does
function HurtVignette.setLow(on: boolean)
	local now = os.clock()
	if on then
		if not lowSince then
			lowSince = now
			lowEndedAt = nil
			run()
		end
	elseif lowSince then
		lowLevelAtEnd = lowLevel(now)
		lowSince = nil
		lowEndedAt = now
		run()
	end
end

--[=[
	Died (DeathMomentController): every edge at once, as hard as the biggest
	hit, fading as a hit's does -- no jolt and no hurt sound, the death sting
	is heard instead.
]=]
function HurtVignette.flash()
	local now = os.clock()
	local fading = hitLevel(now)
	for name in hitPeak do
		hitPeak[name] = math.max(HIT_MAX, hitPeak[name] * fading)
	end
	hitAt = now
	run()
end

return HurtVignette
