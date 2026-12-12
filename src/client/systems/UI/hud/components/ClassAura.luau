--!nonstrict

--[=[
	A class's aura round the character on the shop's podium, in the class's
	colour (its Color in Classes).

	While the class is shown:
	  - under the feet: a soft pool of glow; a circle of two rings turning
	    opposite ways, the lights on them running round; ripples spreading
	    out across the podium
	  - round the body: flames licking up from round the feet; streaks of
	    light rising; two comets spiralling up and down it, trails behind
	    them; sparkles drifting up through it; a glow behind it; an outline
	    round it and a faint wash of the colour over it, which breathe with
	    the light it gives off

	Each time the class is picked -- Inspect, Equip, the shop opening on it --
	a burst: the body flashes, a column of light erupts up through it, two
	rings sweep up it, a shockwave and rings are thrown out across the podium,
	streaks rush up the body, sparks fly and the light flares. And the class's
	own touch on top, named by its Aura in Classes (SIGNATURES):

	  Whirlwind  comets whirling up round the body, narrowing as they go
	  Blueprint  a hologram frame built up round it, welded at its corners
	  Slam       the podium cracking under it, glowing hot and cooling, and
	             dust thrown out low all round
	  Jackpot    a fountain of gold -- coins turning over, glitter -- and
	             dollar signs popping out round it
	  Heal       crosses popping out round it, its glow beating twice like a
	             heart
	  Shield     a force field bubble popping up round it
	  LockOn     a sight closing in on its chest, laser sights on it

	Made of Roblox's own particle textures, which are white and so take any
	colour, and of parts, beams, trails and labels: nothing to upload or share
	-- but the Slam's dust, the podium's own (PodiumDust).

	Held in the character's HumanoidRootPart, so it turns with the podium.
	Each flame, streak and sparkle is let go from a fresh random point round
	the body (Update) -- an emitter in an attachment only ever emits from the
	one point -- so they rise in an even ring, which the podium turning cannot
	smear, it turning about the ring's own middle.

	  local aura = ClassAura.new(character, color, floorRadius, signature)
	  aura:Burst()          -- the class picked (again)
	  aura:Update(dt)       -- every frame
	  aura:Destroy(fade)    -- gone; with `fade`, what is in the air dies away first
]=]

local TweenService = game:GetService("TweenService")

local Spr = shared("Spr")

-- Roblox's own particle textures, all white. Where each one's light lies, as
-- a share of a particle's size out from its middle, was measured off the
-- textures: RING's thin bright ring at 0.41 (a few lights on it, which run
-- round as it turns), SHOCK's soft ring at 0.2, GLOW's soft round blob out to
-- 0.24.
local RING_TEXTURE = "rbxasset://textures/particles/forcefield_vortex_main.dds"
local RING_REACH = 0.41
local SHOCK_TEXTURE = "rbxasset://textures/particles/explosion01_shockwave_main.dds"
local SHOCK_REACH = 0.2
local GLOW_TEXTURE = "rbxasset://textures/particles/explosion01_implosion_main.dds"
local GLOW_REACH = 0.24
local SPARKLE_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
-- Wisps of flame: a dim texture, so drawn brighter (FLAME_BRIGHTNESS)
local FLAME_TEXTURE = "rbxasset://textures/particles/fire_main.dds"
-- The Slam's dust: the podium's own kicked dust (PodiumDust), a stylized puff
-- played once over a particle's life, a 4 x 4 flipbook
local DUST_TEXTURE = "rbxassetid://98047670375459"

-- How far over the podium's top the flat glow and rings lie, so its surface
-- does not cut through them
local FLOOR_LIFT = 0.08

-- UNDER THE FEET
-- The pool of glow, in studs out from the middle: two or three at a time,
-- each fading in and out again, so it pulses rather than blinks
local POOL_RADIUS = 2.2
local POOL_LIFETIME = 2.2
local POOL_RATE = 1.1
-- The circle: its outer ring this far out, its inner ring this share of
-- that, each two at a time crossfading, turning opposite ways at these many
-- degrees a second, so the lights on them run round
local CIRCLE_RADIUS = 2.45
local CIRCLE_INNER = 0.6
local CIRCLE_LIFETIME = 3
local CIRCLE_SPIN = 30
local CIRCLE_INNER_SPIN = -55
-- The ripples spreading out across the podium, one every 1 / RIPPLE_RATE
-- seconds
local RIPPLE_RATE = 0.6
local RIPPLE_LIFETIME = 1.7

-- ROUND THE BODY
-- The flames licking up from round the feet: how many a second, from how far
-- out from the middle (out to FLAME_REACH of the body's reach)
local FLAME_RATE = 16
local FLAME_FROM = 0.45
local FLAME_REACH = 0.6
local FLAME_BRIGHTNESS = 3
-- The streaks rising round the body: how many a second, how fast, for how
-- long, stretched up into streaks (Squash: 0 leaves them round, 3 is the most)
local STREAK_RATE = 10
local STREAK_SPEED = NumberRange.new(2.2, 3.6)
local STREAK_LIFETIME = NumberRange.new(0.8, 1.3)
local STREAK_SQUASH = 2
-- The comets spiralling round the body: how many, how fast round it (radians
-- a second), how long each takes to rise and come back down (seconds), and
-- between what shares of the body's height; COMET_CLEAR studs out past its
-- reach (its arms); their trails COMET_WIDTH studs wide, lasting COMET_TRAIL
-- seconds
local COMETS = 2
local COMET_SPIN = 2.8
local COMET_CYCLE = 4.2
local COMET_LOW = 0.08
local COMET_HIGH = 0.96
local COMET_CLEAR = 0.35
local COMET_WIDTH = 0.2
local COMET_TRAIL = 0.45
-- The sparkles drifting up through it: how many a second
local SPARKLE_RATE = 6
-- Streaks and sparkles come this many times as thick for a moment after some
-- classes' bursts (Jackpot, Heal)
local BOOST = 3
-- The glow behind the body: out to HALO_REACH of its height from its middle,
-- drawn HALO_BEHIND studs further back than it is, so the body hides its
-- middle and it shows round the edges
local HALO_REACH = 0.55
local HALO_BEHIND = 2.5
-- The outline round the body and the faint wash of the colour over it, how
-- see-through each is as they breathe in and out every BREATH seconds
local BREATH = 1.8
local OUTLINE = NumberRange.new(0.15, 0.5)
local WASH = NumberRange.new(0.88, 0.95)
-- The light it gives off, from the chest, breathing with them
local LIGHT_BRIGHTNESS = 1.2
local LIGHT_RANGE = 10

-- THE BURST
-- The flash over the body: the wash this see-through at its height, dying
-- away over FLASH_TIME, the outline solid and the light flared to
-- FLARE_BRIGHTNESS with it
local FLASH_TIME = 0.55
local FLASH_WASH = 0.35
local FLARE_BRIGHTNESS = 6
-- The column of light erupting up through the body, out to COLUMN_REACH of
-- the body's reach (and at least COLUMN_MIN studs) from its middle
local COLUMN_PARTICLES = 14
local COLUMN_REACH = 0.6
local COLUMN_MIN = 1.1
-- The two rings sweeping up the body, the second SCAN_GAP seconds after the
-- first; the two thrown out across the podium, WAVE_GAP apart
local SCAN_GAP = 0.11
local WAVE_GAP = 0.09
-- How far the shockwave and the rings are thrown out, at most: to the
-- podium's edge, and the shockwave on past it
local SPREAD = 3.2
-- The rush of streaks up the body: for RUSH_TIME, from RUSH_RADIUS out
local RUSH_TIME = 0.35
local RUSH_RADIUS = NumberRange.new(1.2, 2)
-- The sparks streaking out every way from the chest, and the stars thrown
-- with them
local STREAKING_SPARKS = 18
local SPARKS = 12
-- The class's own touch again no sooner than this after the last: picked
-- over and over, the rest of the burst plays every time, but that doesn't
-- pile up
local SIGNATURE_COOLDOWN = 0.35

-- Long enough, once it stops, for everything already in the air to die away:
-- the longest-lived of it, a streak
local FADE_TIME = STREAK_LIFETIME.Max + 0.1

local ClassAura = {}
ClassAura.__index = ClassAura

-- The class's own touch on top of each burst, by its Aura in Classes: filled
-- in below
local SIGNATURES = {}

local function tween(
	instance: Instance,
	time: number,
	goal,
	style: Enum.EasingStyle?,
	direction: Enum.EasingDirection?,
	delay: number?
)
	local info = TweenInfo.new(
		time,
		style or Enum.EasingStyle.Quad,
		direction or Enum.EasingDirection.Out,
		0,
		false,
		delay or 0
	)
	local playing = TweenService:Create(instance, info, goal)
	playing:Play()
	return playing
end

-- `color`, `amount` of the way to white
local function lighter(color: Color3, amount: number): Color3
	return color:Lerp(Color3.new(1, 1, 1), amount)
end

local function lerp(from: number, to: number, alpha: number): number
	return from + (to - from) * alpha
end

-- A NumberSequence through { time, value } points
local function sequence(points): NumberSequence
	local keypoints = {}
	for _, point in points do
		table.insert(keypoints, NumberSequenceKeypoint.new(point[1], point[2]))
	end
	return NumberSequence.new(keypoints)
end

-- Flat and back, `turns` times over a particle's life: a coin turning over
-- and over
local function turningOver(turns: number): NumberSequence
	local points = {}
	for index = 0, turns * 2 do
		table.insert(points, { index / (turns * 2), if index % 2 == 0 then 0 else -2.6 })
	end
	return sequence(points)
end

local function between(range: NumberRange): number
	return range.Min + math.random() * (range.Max - range.Min)
end

-- A random point round the middle, `radius` out, at `height`: in the root's
-- own space, which stands upright with the character
local function around(radius: NumberRange, height: number): Vector3
	local angle = math.random() * math.pi * 2
	local out = between(radius)
	return Vector3.new(math.cos(angle) * out, height, math.sin(angle) * out)
end

-- A property newer than the rest (a Trail's or a Beam's Brightness), set
-- where this Roblox has it
local function trySet(instance: Instance, property: string, value: any)
	pcall(function()
		instance[property] = value
	end)
end

local function attachment(root: BasePart, name: string, position: Vector3): Attachment
	local point = Instance.new("Attachment")
	point.Name = name
	point.Position = position
	point.Parent = root
	return point
end

-- An emitter in `parent` that glows and is lit by nothing, making particles
-- only when told to (Emit) unless `properties` switches it on
local function emitter(parent: Instance, properties): ParticleEmitter
	local particles = Instance.new("ParticleEmitter")
	particles.LightEmission = 1
	particles.LightInfluence = 0
	particles.Enabled = false
	for property, value in properties do
		particles[property] = value
	end
	particles.Parent = parent
	return particles
end

-- A comet moved to `position`: its two attachments either side of it
local function place(comet, position: Vector3)
	comet.upper.Position = position + comet.half
	comet.lower.Position = position - comet.half
end

-- A comet stopped: no more trail or glow from it, what is drawn fading
local function retire(comet)
	comet.trail.Enabled = false
	comet.head.Enabled = false
end

--[=[
	The aura in `color` round `character`, standing on a floor that reaches
	`floorRadius` studs out from its middle -- the rings round its feet are
	kept inside that -- with the burst's own touch `signature` (a key of
	SIGNATURES; none for nil). Nil for a character with no root to hold it.
]=]
function ClassAura.new(character: Model, color: Color3, floorRadius: number?, signature: string?)
	local root = character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart
	if not (root and root:IsA("BasePart")) then
		return nil
	end

	local self = setmetatable({}, ClassAura)
	self._character = character
	self._root = root
	self._color = color
	self._signature = signature
	self._born = os.clock()
	self._due = {}
	self._rushUntil = 0
	self._boostUntil = 0
	self._signedAt = -math.huge
	-- The flashes over the body, each { start, strength, time }
	self._flashes = {}
	-- What the class's own touch moves frame by frame, each { start, time, step }
	self._anims = {}
	-- Comets passing once (Whirlwind), each { comet, path, start, time }
	self._passing = {}
	-- Attachments held as long as the aura, and those of the class's own
	-- touch, gone with it at once
	self._held = {}
	self._temps = {}

	-- The figure as it stands: the floor under its feet, in the root's space;
	-- how tall it is; how far it reaches out from its middle (its arms)
	local box, size = character:GetBoundingBox()
	self._floor = box.Position.Y - size.Y / 2 - root.Position.Y
	self._height = size.Y
	self._reach = math.clamp(math.max(size.X, size.Z) / 2, 1, 2.6)

	-- Everything round the feet stays on the podium, inside its edge
	local room = if floorRadius then floorRadius - 0.15 else math.huge
	self._room = room
	local spread = math.min(room, SPREAD)
	local poolRadius = math.min(POOL_RADIUS, room)
	local circleRadius = math.min(CIRCLE_RADIUS, room)
	self._streakRadius = NumberRange.new(math.min(self._reach * 0.85, room * 0.75), math.min(self._reach + 0.2, room))
	self._flameRadius = NumberRange.new(FLAME_FROM, math.max(self._reach * FLAME_REACH, FLAME_FROM + 0.4))
	self._sparkleRadius = NumberRange.new(0.6, self._reach + 0.2)
	self._sparkleHeight = NumberRange.new(0.3, self._height + 0.2)
	self._cometRadius = self._reach + COMET_CLEAR

	local floorPoint = self:_hold("ClassAuraFloor", Vector3.new(0, self._floor + FLOOR_LIFT, 0))
	local chest = self:_hold("ClassAuraChest", Vector3.zero)
	local middle = self:_hold("ClassAuraMiddle", Vector3.new(0, self._floor + self._height / 2, 0))
	self._floorPoint = floorPoint
	self._chest = chest
	self._middle = middle
	-- Moved to a fresh point round the body for each flame, streak, rushing
	-- streak and sparkle (Update)
	self._flamePoint = self:_hold("ClassAuraFlame", Vector3.zero)
	self._risePoint = self:_hold("ClassAuraRise", Vector3.zero)
	self._rushPoint = self:_hold("ClassAuraRush", Vector3.zero)
	self._sparklePoint = self:_hold("ClassAuraSparkle", Vector3.zero)

	-- Under the feet. The pool of glow, lying flat: barely moving up, and
	-- facing the way it moves
	self._pool = emitter(floorPoint, {
		Texture = GLOW_TEXTURE,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Speed = NumberRange.new(0.01),
		Color = ColorSequence.new(color),
		Size = NumberSequence.new(poolRadius / GLOW_REACH),
		Transparency = sequence({ { 0, 1 }, { 0.3, 0.72 }, { 0.7, 0.72 }, { 1, 1 } }),
		Lifetime = NumberRange.new(POOL_LIFETIME),
		Rate = POOL_RATE,
		Brightness = 1,
		Enabled = true,
	})
	-- ... the circle's two rings, turning opposite ways
	self._circle = emitter(floorPoint, {
		Texture = RING_TEXTURE,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Speed = NumberRange.new(0.01),
		Color = ColorSequence.new(lighter(color, 0.3)),
		Size = NumberSequence.new(circleRadius / RING_REACH),
		Transparency = sequence({ { 0, 1 }, { 0.25, 0.3 }, { 0.75, 0.3 }, { 1, 1 } }),
		Lifetime = NumberRange.new(CIRCLE_LIFETIME),
		Rate = 2 / CIRCLE_LIFETIME,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(CIRCLE_SPIN),
		Brightness = 2,
		Enabled = true,
	})
	self._innerCircle = emitter(floorPoint, {
		Texture = RING_TEXTURE,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Speed = NumberRange.new(0.01),
		Color = ColorSequence.new(color),
		Size = NumberSequence.new(circleRadius * CIRCLE_INNER / RING_REACH),
		Transparency = sequence({ { 0, 1 }, { 0.25, 0.45 }, { 0.75, 0.45 }, { 1, 1 } }),
		Lifetime = NumberRange.new(CIRCLE_LIFETIME),
		Rate = 2 / CIRCLE_LIFETIME,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(CIRCLE_INNER_SPIN),
		Brightness = 2,
		Enabled = true,
	})
	-- ... and the ripples spreading out from under the feet to the edge
	self._ripples = emitter(floorPoint, {
		Texture = SHOCK_TEXTURE,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Speed = NumberRange.new(0.01),
		Color = ColorSequence.new(color),
		Size = sequence({ { 0, 0.5 / SHOCK_REACH }, { 1, spread / SHOCK_REACH } }),
		Transparency = sequence({ { 0, 1 }, { 0.15, 0.55 }, { 1, 1 } }),
		Lifetime = NumberRange.new(RIPPLE_LIFETIME),
		Rate = RIPPLE_RATE,
		Brightness = 1.5,
		Enabled = true,
	})

	-- Round the body. The flames licking up from round the feet, upright
	-- whichever way they are looked at, stretching as they rise
	self._flames = emitter(self._flamePoint, {
		Texture = FLAME_TEXTURE,
		Orientation = Enum.ParticleOrientation.FacingCameraWorldUp,
		Color = ColorSequence.new(lighter(color, 0.35), color),
		Size = sequence({ { 0, 0.9 }, { 0.4, 1.5 }, { 1, 0.5 } }),
		Squash = sequence({ { 0, 0.4 }, { 1, 1.4 } }),
		Transparency = sequence({ { 0, 1 }, { 0.25, 0.5 }, { 0.7, 0.65 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.55, 0.9),
		Speed = NumberRange.new(1.4, 2.4),
		Acceleration = Vector3.new(0, 2, 0),
		Brightness = FLAME_BRIGHTNESS,
	})
	-- ... the streaks rising, thinning as they go and speeding up
	self._streaks = emitter(self._risePoint, {
		Texture = GLOW_TEXTURE,
		Orientation = Enum.ParticleOrientation.FacingCameraWorldUp,
		Color = ColorSequence.new(lighter(color, 0.5), color),
		Size = sequence({ { 0, 0.75 }, { 1, 0.35 } }),
		Squash = NumberSequence.new(STREAK_SQUASH),
		Transparency = sequence({ { 0, 1 }, { 0.2, 0.25 }, { 0.65, 0.45 }, { 1, 1 } }),
		Lifetime = STREAK_LIFETIME,
		Speed = STREAK_SPEED,
		Acceleration = Vector3.new(0, 2.5, 0),
		Brightness = 1.8,
	})
	-- ... the sparkles drifting up through it, twinkling: growing in and out
	self._sparkles = emitter(self._sparklePoint, {
		Texture = SPARKLE_TEXTURE,
		Color = ColorSequence.new(Color3.new(1, 1, 1), lighter(color, 0.2)),
		Size = sequence({ { 0, 0 }, { 0.35, 0.42 }, { 1, 0 } }),
		Transparency = NumberSequence.new(0.05),
		Lifetime = NumberRange.new(0.6, 1.1),
		Speed = NumberRange.new(0.3, 0.9),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-120, 120),
		Brightness = 2.2,
	})
	-- ... the glow behind it, crossfading like the pool
	self._halo = emitter(middle, {
		Texture = GLOW_TEXTURE,
		Speed = NumberRange.new(0),
		Color = ColorSequence.new(color),
		Size = NumberSequence.new(self._height * HALO_REACH / GLOW_REACH),
		Transparency = sequence({ { 0, 1 }, { 0.35, 0.8 }, { 0.65, 0.8 }, { 1, 1 } }),
		Lifetime = NumberRange.new(2.4),
		Rate = 1,
		ZOffset = -HALO_BEHIND,
		Brightness = 1,
		Enabled = true,
	})
	-- ... and the comets spiralling up and down it
	self._comets = {}
	for index = 1, COMETS do
		table.insert(self._comets, self:_comet(self:_spiral(index, 0), COMET_WIDTH, COMET_TRAIL, color, 0.6))
	end

	-- The burst's: a shockwave thrown out across the podium, quick off the
	-- mark and slowing, and rings of light behind it
	self._shock = emitter(floorPoint, {
		Texture = SHOCK_TEXTURE,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Speed = NumberRange.new(0.01),
		Color = ColorSequence.new(lighter(color, 0.2)),
		Size = sequence({
			{ 0, 0.5 / SHOCK_REACH },
			{ 0.25, spread * 0.9 / SHOCK_REACH },
			{ 1, spread * 1.4 / SHOCK_REACH },
		}),
		Transparency = sequence({ { 0, 0.05 }, { 0.3, 0.2 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.5),
		Brightness = 3,
	})
	self._wave = emitter(floorPoint, {
		Texture = RING_TEXTURE,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Speed = NumberRange.new(0.01),
		Color = ColorSequence.new(lighter(color, 0.35)),
		Size = sequence({
			{ 0, 1 / RING_REACH },
			{ 0.35, spread * 0.85 / RING_REACH },
			{ 1, spread / RING_REACH },
		}),
		Transparency = sequence({ { 0, 0 }, { 0.4, 0.15 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.45),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-180, 180),
		Brightness = 2.4,
	})
	-- ... a column of light erupting up through the body: thrown up at every
	-- speed and slowed hard, so it stands from the feet to over the head at
	-- once, drawn a little in front of it to light it up
	local column = math.max(self._reach * COLUMN_REACH, COLUMN_MIN)
	self._column = emitter(floorPoint, {
		Texture = GLOW_TEXTURE,
		Orientation = Enum.ParticleOrientation.FacingCameraWorldUp,
		Color = ColorSequence.new(lighter(color, 0.6), color),
		Size = sequence({ { 0, column / GLOW_REACH }, { 1, column * 0.4 / GLOW_REACH } }),
		Squash = NumberSequence.new(1.6),
		Transparency = sequence({ { 0, 0.3 }, { 0.5, 0.6 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.45, 0.75),
		Speed = NumberRange.new(3, 34),
		Drag = 5.5,
		ZOffset = 1,
		Brightness = 2.2,
	})
	-- ... rings sweeping up the body, slowing as they reach the head
	local scan = self._reach + 0.25
	self._scan = emitter(floorPoint, {
		Texture = RING_TEXTURE,
		Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
		Color = ColorSequence.new(lighter(color, 0.45)),
		Size = sequence({ { 0, scan / RING_REACH }, { 1, scan * 0.7 / RING_REACH } }),
		Transparency = sequence({ { 0, 0 }, { 0.65, 0.25 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.75),
		Speed = NumberRange.new(14, 17),
		Drag = 3,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(240),
		Brightness = 3,
	})
	-- ... a rush of fast streaks up the body
	self._rush = emitter(self._rushPoint, {
		Texture = GLOW_TEXTURE,
		Orientation = Enum.ParticleOrientation.FacingCameraWorldUp,
		Color = ColorSequence.new(lighter(color, 0.55), color),
		Size = sequence({ { 0, 0.9 }, { 1, 0.2 } }),
		Squash = NumberSequence.new(2.6),
		Transparency = sequence({ { 0, 0.1 }, { 1, 1 } }),
		Lifetime = NumberRange.new(0.4, 0.65),
		Speed = NumberRange.new(10, 15),
		Brightness = 2.5,
	})
	-- ... sparks streaking out every way from the chest, drawn along the way
	-- they fly
	self._streaking = emitter(chest, {
		Texture = GLOW_TEXTURE,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Color = ColorSequence.new(Color3.new(1, 1, 1), lighter(color, 0.2)),
		Size = sequence({ { 0, 0.5 }, { 1, 0 } }),
		Squash = NumberSequence.new(2.5),
		Transparency = sequence({ { 0, 0 }, { 1, 0.4 } }),
		Lifetime = NumberRange.new(0.3, 0.55),
		Speed = NumberRange.new(14, 24),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 6,
		Brightness = 3,
	})
	-- ... and stars thrown with them
	self._sparks = emitter(chest, {
		Texture = SPARKLE_TEXTURE,
		Color = ColorSequence.new(Color3.new(1, 1, 1), color),
		Size = sequence({ { 0, 0.55 }, { 1, 0 } }),
		Lifetime = NumberRange.new(0.45, 0.85),
		Speed = NumberRange.new(5, 9),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 5,
		Acceleration = Vector3.new(0, 1.5, 0),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-200, 200),
		Brightness = 2.5,
	})

	-- The outline round the body and the wash of colour over it, which the
	-- burst flashes (Update)
	local highlight = Instance.new("Highlight")
	highlight.Name = "ClassAura"
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.FillColor = lighter(color, 0.15)
	highlight.OutlineColor = lighter(color, 0.35)
	highlight.FillTransparency = 1
	highlight.OutlineTransparency = 1
	highlight.Adornee = character
	highlight.Parent = character
	self._highlight = highlight

	-- The light it gives off, which the burst flares
	self._light = Instance.new("PointLight")
	self._light.Color = color
	self._light.Range = LIGHT_RANGE
	self._light.Brightness = LIGHT_BRIGHTNESS
	self._light.Shadows = false
	self._light.Parent = chest

	-- Parts the class's own touch adds (Blueprint's frame, Slam's cracks,
	-- Shield's bubble): out in the world, not in the character, so they never
	-- count towards its size
	local fx = Instance.new("Folder")
	fx.Name = "ClassAura"
	fx.Parent = workspace
	self._fx = fx

	-- Something to stand in from the first frame, rather than once the rates
	-- come round to it
	self._pool:Emit(1)
	self._circle:Emit(1)
	self._innerCircle:Emit(1)
	self._halo:Emit(1)
	return self
end

-- An attachment in the root, held as long as the aura
function ClassAura:_hold(name: string, position: Vector3): Attachment
	local point = attachment(self._root, name, position)
	self._held[point] = true
	return point
end

-- An attachment in the root for the class's own touch, gone after `life`
-- seconds, or with the aura if that is sooner
function ClassAura:_temp(position: Vector3, life: number): Attachment
	local point = attachment(self._root, "ClassAuraTouch", position)
	self._temps[point] = true
	task.delay(life, function()
		self._temps[point] = nil
		point:Destroy()
	end)
	return point
end

-- A part that is only ever looked at, for the class's own touch: nothing
-- collides with it, no ray finds it
function ClassAura:_part(properties): BasePart
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	for property, value in properties do
		part[property] = value
	end
	part.Parent = self._fx
	return part
end

-- `callback` in `seconds`, unless the aura has gone by then
function ClassAura:_after(seconds: number, callback: () -> ())
	task.delay(seconds, function()
		if not self._gone then
			callback()
		end
	end)
end

-- `step` called every frame for `time` seconds (Update), from `delay` on,
-- with how far through it is, 0 to 1 -- and 1 the last time
function ClassAura:_animate(time: number, step: (number) -> (), delay: number?)
	table.insert(self._anims, { start = os.clock() + (delay or 0), time = time, step = step })
end

-- A flash over the body of `strength` (1 is the burst's), dying away over
-- `time` seconds, from `delay` on
function ClassAura:_flash(strength: number, time: number, delay: number?)
	table.insert(self._flashes, { start = os.clock() + (delay or 0), strength = strength, time = time })
end

-- How strong the flashes over the body are right now, 0 to 1: the strongest
-- of them, each dying away fast and then slowly
function ClassAura:_flashLevel(now: number): number
	local level = 0
	for index = #self._flashes, 1, -1 do
		local flash = self._flashes[index]
		local progress = (now - flash.start) / flash.time
		if progress >= 1 then
			table.remove(self._flashes, index)
		elseif progress >= 0 then
			level = math.max(level, flash.strength * (1 - progress) ^ 2)
		end
	end
	return level
end

-- Whether one of `kind` is due this frame, coming round `rate` times a
-- second: one a frame at most, their rates being well inside that
function ClassAura:_isDue(kind: string, rate: number, dt: number): boolean
	local due = math.min((self._due[kind] or 0) + rate * dt, 1)
	if due >= 1 then
		self._due[kind] = due - 1
		return true
	end
	self._due[kind] = due
	return false
end

--[=[
	A comet at `position`: a glowing head `headSize` across, and a trail
	behind it, drawn between two attachments `width` apart, each bit of it
	lasting `trailTime`. Held as long as the aura or, with `life`, gone after
	that many seconds (the class's own touch).
]=]
function ClassAura:_comet(position: Vector3, width: number, trailTime: number, color: Color3, headSize: number, life: number?)
	local half = Vector3.new(0, width / 2, 0)
	local upper, lower
	if life then
		upper = self:_temp(position + half, life)
		lower = self:_temp(position - half, life)
	else
		upper = self:_hold("ClassAuraComet", position + half)
		lower = self:_hold("ClassAuraComet", position - half)
	end

	local trail = Instance.new("Trail")
	trail.Attachment0 = upper
	trail.Attachment1 = lower
	trail.FaceCamera = true
	trail.Lifetime = trailTime
	trail.MinLength = 0.02
	trail.LightEmission = 1
	trail.LightInfluence = 0
	trail.Color = ColorSequence.new(lighter(color, 0.75), color)
	trail.Transparency = sequence({ { 0, 0 }, { 0.4, 0.35 }, { 1, 1 } })
	trail.WidthScale = sequence({ { 0, 1 }, { 1, 0.1 } })
	trySet(trail, "Brightness", 3)
	trail.Parent = upper

	local head = emitter(upper, {
		Texture = GLOW_TEXTURE,
		Color = ColorSequence.new(lighter(color, 0.8)),
		Size = sequence({ { 0, headSize }, { 1, 0 } }),
		Transparency = NumberSequence.new(0.1),
		Lifetime = NumberRange.new(0.12, 0.18),
		Speed = NumberRange.new(0),
		Rate = 40,
		Brightness = 3,
		Enabled = true,
	})
	return { upper = upper, lower = lower, trail = trail, head = head, half = half }
end

--[=[
	Where comet `index` is, `age` seconds in: going round the body at
	COMET_SPIN, rising and falling over COMET_CYCLE, each a share of the way
	round and along from the last -- two are opposite each other, one rising
	as the other falls.
]=]
function ClassAura:_spiral(index: number, age: number): Vector3
	local share = (index - 1) / COMETS
	local angle = age * COMET_SPIN + share * math.pi * 2
	local rise = 0.5 - 0.5 * math.cos((age / COMET_CYCLE + share) * math.pi * 2)
	local height = self._floor + self._height * lerp(COMET_LOW, COMET_HIGH, rise)
	local radius = self._cometRadius
	return Vector3.new(math.cos(angle) * radius, height, math.sin(angle) * radius)
end

-- A comet along `path` -- where it is, 0 to 1 of the way along -- over
-- `time` seconds, its trail fading after it
function ClassAura:_pass(path: (number) -> Vector3, time: number, width: number, trailTime: number, color: Color3, headSize: number)
	local comet = self:_comet(path(0), width, trailTime, color, headSize, time + trailTime + 0.1)
	table.insert(self._passing, { comet = comet, path = path, start = os.clock(), time = time })
end

-- The signs popping out round the body (Jackpot's dollars, Heal's crosses):
-- SIGN_SIZE studs tall, each floating SIGN_RISE studs up over SIGN_TIME and
-- fading out over the last of it, popping out at random over SIGN_SPREAD
-- seconds
local SIGN_SIZE = 1.1
local SIGN_RISE = 1.4
local SIGN_TIME = 1.1
local SIGN_SPREAD = 0.3

-- A sign popping out at `position` (the root's space), `text` in `color`
-- outlined in `outline`, floating up and fading
function ClassAura:_sign(text: string, position: Vector3, color: Color3, outline: Color3)
	local point = self:_temp(position, SIGN_TIME + 0.1)
	local gui = Instance.new("BillboardGui")
	gui.Name = "ClassAuraSign"
	gui.Size = UDim2.fromScale(SIGN_SIZE, SIGN_SIZE)
	gui.LightInfluence = 0
	gui.Adornee = point
	gui.Parent = point

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.Text = text
	label.TextColor3 = color
	label.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Color = outline
	stroke.Thickness = 2.5
	stroke.Parent = label

	local pop = Instance.new("UIScale")
	pop.Scale = 0.2
	pop.Parent = label
	Spr.target(pop, 0.45, 4, { Scale = 1 })

	tween(point, SIGN_TIME, { Position = position + Vector3.new(0, SIGN_RISE, 0) }, Enum.EasingStyle.Sine)
	local fadeAt = SIGN_TIME * 0.55
	tween(label, SIGN_TIME - fadeAt, { TextTransparency = 1 }, nil, nil, fadeAt)
	tween(stroke, SIGN_TIME - fadeAt, { Transparency = 1 }, nil, nil, fadeAt)
end

-- `count` signs (_sign) round the front and sides of the body, between `low`
-- and `high` shares of its height, popping out at random over SIGN_SPREAD
function ClassAura:_signs(count: number, text: string, low: number, high: number, color: Color3, outline: Color3)
	for index = 1, count do
		-- From one side round the front to the other: the root's front is -Z
		local angle = lerp(math.pi - 0.3, math.pi * 2 + 0.3, (index - 0.5) / count) + (math.random() - 0.5) * 0.3
		local out = self._reach + 0.25 + math.random() * 0.3
		local height = self._floor + self._height * lerp(low, high, math.random())
		local position = Vector3.new(math.cos(angle) * out, height, math.sin(angle) * out)
		self:_after(math.random() * SIGN_SPREAD, function()
			self:_sign(text, position, color, outline)
		end)
	end
end

-- The burst: the class has just been picked
function ClassAura:Burst()
	if self._gone then
		return
	end
	local now = os.clock()
	self:_flash(1, FLASH_TIME)
	self._shock:Emit(1)
	self._wave:Emit(1)
	self:_after(WAVE_GAP, function()
		self._wave:Emit(1)
	end)
	self._column:Emit(COLUMN_PARTICLES)
	self._scan:Emit(1)
	self:_after(SCAN_GAP, function()
		self._scan:Emit(1)
	end)
	self._streaking:Emit(STREAKING_SPARKS)
	self._sparks:Emit(SPARKS)
	self._rushUntil = now + RUSH_TIME

	local signature = SIGNATURES[self._signature]
	if signature and now - self._signedAt >= SIGNATURE_COOLDOWN then
		self._signedAt = now
		signature(self)
	end
end

--[=[
	This frame's flame, streak and sparkle, each let go from a fresh random
	point round the body when its rate comes round to one -- and the burst's
	rushing streaks while it lasts; the comets moved on; whatever the class's
	own touch moves; and the outline, wash and light, breathing and flashing.
]=]
function ClassAura:Update(dt: number)
	if self._gone then
		return
	end
	local now = os.clock()
	local age = now - self._born

	local boost = if now < self._boostUntil then BOOST else 1
	if self:_isDue("flame", FLAME_RATE, dt) then
		self._flamePoint.Position = around(self._flameRadius, self._floor + 0.15)
		self._flames:Emit(1)
	end
	if self:_isDue("streak", STREAK_RATE * boost, dt) then
		self._risePoint.Position = around(self._streakRadius, self._floor)
		self._streaks:Emit(1)
	end
	if self:_isDue("sparkle", SPARKLE_RATE * boost, dt) then
		self._sparklePoint.Position = around(self._sparkleRadius, self._floor + between(self._sparkleHeight))
		self._sparkles:Emit(1)
	end
	if now < self._rushUntil then
		self._rushPoint.Position = around(RUSH_RADIUS, self._floor)
		self._rush:Emit(1)
	end

	for index, comet in self._comets do
		place(comet, self:_spiral(index, age))
	end
	for index = #self._passing, 1, -1 do
		local passing = self._passing[index]
		local progress = (now - passing.start) / passing.time
		if progress >= 1 then
			table.remove(self._passing, index)
			retire(passing.comet)
		else
			place(passing.comet, passing.path(progress))
		end
	end

	for index = #self._anims, 1, -1 do
		local anim = self._anims[index]
		local progress = (now - anim.start) / anim.time
		if progress >= 0 then
			anim.step(math.min(progress, 1))
			if progress >= 1 then
				table.remove(self._anims, index)
			end
		end
	end

	local breath = 0.5 - 0.5 * math.cos(age * math.pi * 2 / BREATH)
	local flash = self:_flashLevel(now)
	self._highlight.OutlineTransparency = lerp(lerp(OUTLINE.Max, OUTLINE.Min, breath), 0, flash)
	self._highlight.FillTransparency = lerp(lerp(WASH.Max, WASH.Min, breath), FLASH_WASH, flash)
	self._light.Brightness = lerp(LIGHT_BRIGHTNESS * (0.8 + 0.4 * breath), FLARE_BRIGHTNESS, flash)
end

--[=[
	The aura gone. The outline and the class's own touch go at once, and so
	does what lies under the feet, for the next class's own to take its place;
	with `fade`, nothing new rises, and what is already in the air dies away
	as the light dims.
]=]
function ClassAura:Destroy(fade: boolean?)
	if self._gone then
		return
	end
	self._gone = true

	self._highlight:Destroy()
	self._fx:Destroy()
	for point in self._temps do
		point:Destroy()
	end
	table.clear(self._temps)
	table.clear(self._anims)
	table.clear(self._passing)

	local held = self._held
	local function remove()
		for point in held do
			point:Destroy()
		end
	end
	if not fade then
		remove()
		return
	end

	for _, particles in { self._pool, self._circle, self._innerCircle, self._ripples, self._halo } do
		particles.Enabled = false
		particles:Clear()
	end
	for _, comet in self._comets do
		retire(comet)
	end
	tween(self._light, FADE_TIME / 2, { Brightness = 0 })
	task.delay(FADE_TIME, remove)
end

--[=[
	THE CLASSES' OWN TOUCHES, each called with the aura on its burst
]=]

-- Whirlwind: WHIRL_COMETS comets whirling WHIRL_TURNS times round the body as
-- they rise up it over WHIRL_TIME, from out past it in to near its middle --
-- a gust lifting it -- the burst's rush of streaks kept up as long
local WHIRL_COMETS = 4
local WHIRL_TIME = 0.75
local WHIRL_TURNS = 1.75
local WHIRL_WIDTH = 0.16
local WHIRL_TRAIL = 0.22

function SIGNATURES.Whirlwind(self)
	local floor, height = self._floor, self._height
	local wide, narrow = self._cometRadius + 0.5, self._cometRadius * 0.5
	local color = lighter(self._color, 0.35)
	for index = 1, WHIRL_COMETS do
		local start = (index - 1) / WHIRL_COMETS * math.pi * 2
		self:_pass(function(progress: number): Vector3
			local angle = start + progress * WHIRL_TURNS * math.pi * 2
			local radius = lerp(wide, narrow, progress)
			local up = floor + 0.2 + (height + 0.6) * (1 - (1 - progress) ^ 2)
			return Vector3.new(math.cos(angle) * radius, up, math.sin(angle) * radius)
		end, WHIRL_TIME, WHIRL_WIDTH, WHIRL_TRAIL, color, 0.5)
	end
	self._rushUntil = os.clock() + WHIRL_TIME
end

-- Blueprint: a hologram frame round the body -- its edges drawn
-- (SelectionBox), its faces faint -- built up from the podium over
-- BUILD_TIME, flickering for BUILD_FLICKER as it settles, held, then fading
-- over BUILD_FADE; WELD_SPARKS welding sparks thrown from each of its top
-- corners as it is finished
local BUILD_TIME = 0.32
local BUILD_FLICKER = 0.2
local BUILD_HOLD = 0.45
local BUILD_FADE = 0.35
local BUILD_LINE = 0.04
local WELD_SPARKS = 9

function SIGNATURES.Blueprint(self)
	local root, floor, color = self._root, self._floor, self._color
	local width = self._reach * 2 + 0.5
	local height = self._height + 0.35

	local frame = self:_part({
		Name = "Blueprint",
		Transparency = 1,
		Size = Vector3.new(width, 0.05, width),
		CFrame = root.CFrame * CFrame.new(0, floor + 0.025, 0),
	})
	local box = Instance.new("SelectionBox")
	box.Adornee = frame
	box.Color3 = lighter(color, 0.4)
	box.LineThickness = BUILD_LINE
	box.SurfaceColor3 = color
	box.SurfaceTransparency = 1
	box.Transparency = 0
	box.Parent = frame

	local total = BUILD_TIME + BUILD_HOLD + BUILD_FADE
	self:_animate(total, function(progress: number)
		local seconds = progress * total
		local built = 1 - (1 - math.min(seconds / BUILD_TIME, 1)) ^ 3
		local tall = math.max(height * built, 0.05)
		frame.Size = Vector3.new(width, tall, width)
		frame.CFrame = root.CFrame * CFrame.new(0, floor + tall / 2, 0)
		local settling = seconds - BUILD_TIME
		local flicker = if settling > 0 and settling < BUILD_FLICKER and math.floor(settling / 0.04) % 2 == 0
			then 0.6
			else 0
		local fade = math.clamp((seconds - BUILD_TIME - BUILD_HOLD) / BUILD_FADE, 0, 1)
		box.Transparency = math.max(flicker, fade)
		box.SurfaceTransparency = lerp(0.88, 1, fade)
		if progress >= 1 then
			frame:Destroy()
		end
	end)

	self:_after(BUILD_TIME, function()
		for _, corner in { Vector2.new(1, 1), Vector2.new(-1, 1), Vector2.new(1, -1), Vector2.new(-1, -1) } do
			local point = self:_temp(Vector3.new(corner.X * width / 2, floor + height, corner.Y * width / 2), 1.2)
			emitter(point, {
				Texture = GLOW_TEXTURE,
				Orientation = Enum.ParticleOrientation.VelocityParallel,
				Color = ColorSequence.new(Color3.new(1, 1, 1), lighter(color, 0.15)),
				Size = sequence({ { 0, 0.32 }, { 1, 0 } }),
				Squash = NumberSequence.new(2.4),
				Transparency = sequence({ { 0, 0 }, { 0.7, 0.2 }, { 1, 1 } }),
				Lifetime = NumberRange.new(0.4, 0.75),
				Speed = NumberRange.new(5, 11),
				SpreadAngle = Vector2.new(55, 55),
				Acceleration = Vector3.new(0, -38, 0),
				Drag = 1.5,
				Brightness = 4,
			}):Emit(WELD_SPARKS)
		end
	end)
end

-- Slam: CRACKS cracks running out across the podium from round the feet, each
-- CRACK_SEGMENTS lengths of glowing seam appearing one after another
-- CRACK_STEP apart, white hot, cooling to the colour and darker after
-- CRACK_HOLD over CRACK_COOL; and dust thrown out low all round from
-- DUST_POINTS points round the feet
local CRACKS = 6
local CRACK_SEGMENTS = 3
local CRACK_FROM = 0.55
local CRACK_WIDTHS = { 0.18, 0.12, 0.07 }
local CRACK_STEP = 0.035
local CRACK_GROW = 0.05
local CRACK_HOLD = 0.45
local CRACK_COOL = 0.55
local DUST_POINTS = 8
local DUST_EACH = 2

function SIGNATURES.Slam(self)
	local root, floor, color = self._root, self._floor, self._color
	local hot, cooled = lighter(color, 0.65), color:Lerp(Color3.new(0, 0, 0), 0.55)
	local reach = math.max(math.min(self._room, SPREAD) * 0.95 - CRACK_FROM, 0.6)

	-- Each length of each crack: where it starts, which way it runs (about
	-- the upright: its way is -Z turned by that), how long and wide it is,
	-- and when it appears
	local seams = {}
	for crack = 1, CRACKS do
		local yaw = (crack - 1) / CRACKS * math.pi * 2 + (math.random() - 0.5) * 0.6
		local start = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw)) * CRACK_FROM
		local total = reach * (0.65 + math.random() * 0.35)
		for index = 1, CRACK_SEGMENTS do
			local length = total / CRACK_SEGMENTS * (0.8 + math.random() * 0.4)
			table.insert(seams, {
				part = self:_part({ Name = "Crack", Material = Enum.Material.Neon, Color = hot, Transparency = 1 }),
				start = start,
				yaw = yaw,
				length = length,
				width = CRACK_WIDTHS[index] or CRACK_WIDTHS[#CRACK_WIDTHS],
				from = (index - 1) * CRACK_STEP,
			})
			start += Vector3.new(-math.sin(yaw), 0, -math.cos(yaw)) * length
			yaw += (math.random() - 0.5) * 0.9
		end
	end

	local life = CRACK_HOLD + CRACK_COOL
	self:_animate(life, function(progress: number)
		local seconds = progress * life
		local cool = math.clamp((seconds - CRACK_HOLD) / CRACK_COOL, 0, 1)
		local shade = if cool < 0.4 then hot:Lerp(color, cool / 0.4) else color:Lerp(cooled, (cool - 0.4) / 0.6)
		local base = root.CFrame
		for _, seam in seams do
			local grown = math.clamp((seconds - seam.from) / CRACK_GROW, 0, 1)
			local length = math.max(seam.length * grown, 0.02)
			seam.part.Size = Vector3.new(seam.width, 0.04, length)
			seam.part.CFrame = base
				* CFrame.new(seam.start.X, floor + 0.03, seam.start.Z)
				* CFrame.fromOrientation(0, seam.yaw, 0)
				* CFrame.new(0, 0, -length / 2)
			seam.part.Transparency = if grown <= 0 then 1 else cool
			seam.part.Color = shade
		end
		if progress >= 1 then
			for _, seam in seams do
				seam.part:Destroy()
			end
		end
	end)

	-- The dust: from points round the feet, each turned to throw it out and a
	-- little up (an emitter throws along its attachment's up)
	if not self._dust then
		self._dust = {}
		for index = 1, DUST_POINTS do
			local angle = (index - 1) / DUST_POINTS * math.pi * 2
			local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
			local throw = (out + Vector3.yAxis * 0.35).Unit
			local point = self:_hold("ClassAuraDust", Vector3.zero)
			point.CFrame = CFrame.fromMatrix(out * 0.7 + Vector3.new(0, floor + 0.25, 0), throw:Cross(Vector3.yAxis).Unit, throw)
			table.insert(self._dust, emitter(point, {
				Texture = DUST_TEXTURE,
				FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4,
				FlipbookMode = Enum.ParticleFlipbookMode.OneShot,
				SpreadAngle = Vector2.new(20, 20),
				Speed = NumberRange.new(6, 10),
				Drag = 4,
				Acceleration = Vector3.new(0, 0.6, 0),
				Lifetime = NumberRange.new(0.6, 0.95),
				Size = sequence({ { 0, 0.6 }, { 0.3, 1.5 }, { 1, 2.3 } }),
				Transparency = sequence({ { 0, 1 }, { 0.1, 0.3 }, { 0.6, 0.6 }, { 1, 1 } }),
				Color = ColorSequence.new(Color3.fromRGB(222, 198, 160), Color3.fromRGB(186, 164, 132)),
				LightInfluence = 0.3,
				LightEmission = 0.08,
				Rotation = NumberRange.new(0, 360),
				RotSpeed = NumberRange.new(-60, 60),
				ZOffset = 0.3,
			}))
		end
	end
	for _, dust in self._dust do
		dust:Emit(DUST_EACH)
	end
	-- A heavier blow: the flash held longer, a second shockwave on the first
	self:_flash(1, FLASH_TIME * 1.5)
	self:_after(0.06, function()
		self._shock:Emit(1)
	end)
end

-- Jackpot: a fountain of gold up out of the chest, raining down round the
-- body -- COINS coins turning over and over, GLITTER glitter -- and DOLLARS
-- dollar signs popping out round it; sparkles and streaks thicker for
-- JACKPOT_BOOST
local COINS = 22
local GLITTER = 16
local DOLLARS = 5
local DOLLAR_OUTLINE = Color3.fromRGB(90, 50, 0)
local JACKPOT_BOOST = 0.6

function SIGNATURES.Jackpot(self)
	local color = self._color
	if not self._coins then
		self._coins = emitter(self._chest, {
			Texture = GLOW_TEXTURE,
			Color = ColorSequence.new(lighter(color, 0.45), color),
			Size = NumberSequence.new(0.9),
			Squash = turningOver(5),
			Transparency = sequence({ { 0, 0 }, { 0.8, 0 }, { 1, 1 } }),
			Lifetime = NumberRange.new(1.1, 1.5),
			Speed = NumberRange.new(10, 15),
			SpreadAngle = Vector2.new(18, 18),
			Acceleration = Vector3.new(0, -26, 0),
			Drag = 0.4,
			LightEmission = 0.5,
			Brightness = 2,
		})
		self._glitter = emitter(self._chest, {
			Texture = SPARKLE_TEXTURE,
			Color = ColorSequence.new(Color3.new(1, 1, 1), lighter(color, 0.2)),
			Size = sequence({ { 0, 0.5 }, { 1, 0 } }),
			Lifetime = NumberRange.new(0.8, 1.2),
			Speed = NumberRange.new(7, 13),
			SpreadAngle = Vector2.new(25, 25),
			Acceleration = Vector3.new(0, -16, 0),
			Drag = 0.8,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-400, 400),
			Brightness = 3,
		})
	end
	self._coins:Emit(COINS)
	self._glitter:Emit(GLITTER)
	self:_signs(DOLLARS, "$", 0.45, 0.85, lighter(color, 0.15), DOLLAR_OUTLINE)
	self._boostUntil = os.clock() + JACKPOT_BOOST
end

-- Heal: CROSSES crosses popping out round the body and floating up, its glow
-- beating a second time HEARTBEAT after the burst's flash, like a heart, and
-- sparkles and streaks drifting up thicker for HEAL_BOOST
local CROSSES = 6
local CROSS_OUTLINE = Color3.new(1, 1, 1)
local HEARTBEAT = 0.32
local HEAL_BOOST = 0.9

function SIGNATURES.Heal(self)
	self:_flash(0.75, FLASH_TIME * 0.8, HEARTBEAT)
	self:_signs(CROSSES, "+", 0.2, 0.75, lighter(self._color, 0.25), CROSS_OUTLINE)
	self._boostUntil = os.clock() + HEAL_BOOST
end

-- Shield: a bubble of force field popping up round the body over SHIELD_POP,
-- a ripple running across its front as it does, held SHIELD_HOLD, then
-- thrown off, growing as it fades over SHIELD_FADE
local SHIELD_POP = 0.35
local SHIELD_HOLD = 0.55
local SHIELD_FADE = 0.4

function SIGNATURES.Shield(self)
	local color = self._color
	local across = math.max(self._height, self._reach * 2) + 0.8
	local middle = self._root.CFrame:PointToWorldSpace(Vector3.new(0, self._floor + self._height / 2, 0))
	local bubble = self:_part({
		Name = "Shield",
		Shape = Enum.PartType.Ball,
		Material = Enum.Material.ForceField,
		Color = lighter(color, 0.1),
		Size = Vector3.one * across * 0.5,
		CFrame = CFrame.new(middle),
		Transparency = 1,
	})
	tween(bubble, SHIELD_POP, { Size = Vector3.one * across }, Enum.EasingStyle.Back)
	tween(bubble, SHIELD_POP * 0.5, { Transparency = 0 })
	self:_after(SHIELD_POP + SHIELD_HOLD, function()
		tween(bubble, SHIELD_FADE, { Size = Vector3.one * across * 1.12, Transparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	end)
	task.delay(SHIELD_POP + SHIELD_HOLD + SHIELD_FADE + 0.05, function()
		bubble:Destroy()
	end)

	-- The ripple: a ring spreading across the bubble's front, drawn as far
	-- forward as the bubble reaches
	if not self._ripple then
		self._ripple = emitter(self._middle, {
			Texture = SHOCK_TEXTURE,
			Color = ColorSequence.new(lighter(color, 0.4)),
			Size = sequence({ { 0, 0.4 / SHOCK_REACH }, { 1, across * 0.45 / SHOCK_REACH } }),
			Transparency = sequence({ { 0, 0.1 }, { 1, 1 } }),
			Lifetime = NumberRange.new(0.45),
			Speed = NumberRange.new(0),
			ZOffset = across / 2,
			Brightness = 3,
		})
	end
	self._ripple:Emit(1)
end

-- LockOn: a sight SIGHT_SIZE studs across over the chest, closing in from
-- SIGHT_FROM times that and turning SIGHT_TURN degrees as it comes, locking
-- on with a flash after SIGHT_LOCK and gone SIGHT_TIME after it came; laser
-- sights on the chest from LASERS (the root's space: its front, toward the
-- camera, is -Z) for LASER_TIME, flickering on
local SIGHT_SIZE = 2.4
local SIGHT_FROM = 2.6
local SIGHT_TURN = 90
local SIGHT_LOCK = 0.3
local SIGHT_TIME = 1
local SIGHT_FADE = 0.35
local LASERS = {
	Vector3.new(-9, 2.5, -2),
	Vector3.new(8.5, -1, -4),
	Vector3.new(-3, 7, 4),
}
local LASER_WIDTH = 0.07
local LASER_TIME = 0.75

function SIGNATURES.LockOn(self)
	local color = self._color
	local bright = lighter(color, 0.3)
	local white = Color3.new(1, 1, 1)
	local target = self:_temp(Vector3.zero, math.max(SIGHT_TIME, LASER_TIME) + 0.1)

	-- The sight, drawn over everything in the world
	local gui = Instance.new("BillboardGui")
	gui.Name = "ClassAuraSight"
	gui.Size = UDim2.fromScale(SIGHT_SIZE, SIGHT_SIZE)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Adornee = target
	gui.Parent = target

	local sight = Instance.new("Frame")
	sight.AnchorPoint = Vector2.new(0.5, 0.5)
	sight.Position = UDim2.fromScale(0.5, 0.5)
	sight.Size = UDim2.fromScale(1, 1)
	sight.BackgroundTransparency = 1
	sight.Rotation = SIGHT_TURN
	sight.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Scale = SIGHT_FROM
	scale.Parent = sight

	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(0.72, 0.72)
	ring.BackgroundTransparency = 1
	ring.Parent = sight
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = ring
	local stroke = Instance.new("UIStroke")
	stroke.Color = bright
	stroke.Thickness = 3
	stroke.Parent = ring

	-- Its four ticks, from outside the ring in across it, and the dot in the
	-- middle
	local pieces = {}
	local function piece(size: UDim2, position: UDim2, round: boolean)
		local frame = Instance.new("Frame")
		frame.AnchorPoint = Vector2.new(0.5, 0.5)
		frame.Size = size
		frame.Position = position
		frame.BackgroundColor3 = bright
		frame.BorderSizePixel = 0
		frame.Parent = sight
		if round then
			local rounded = Instance.new("UICorner")
			rounded.CornerRadius = UDim.new(0.5, 0)
			rounded.Parent = frame
		end
		table.insert(pieces, frame)
	end
	piece(UDim2.fromScale(0.05, 0.26), UDim2.fromScale(0.5, 0.1), false)
	piece(UDim2.fromScale(0.05, 0.26), UDim2.fromScale(0.5, 0.9), false)
	piece(UDim2.fromScale(0.26, 0.05), UDim2.fromScale(0.1, 0.5), false)
	piece(UDim2.fromScale(0.26, 0.05), UDim2.fromScale(0.9, 0.5), false)
	piece(UDim2.fromScale(0.07, 0.07), UDim2.fromScale(0.5, 0.5), true)

	Spr.target(scale, 0.75, 4.5, { Scale = 1 })
	tween(sight, SIGHT_LOCK, { Rotation = 0 }, Enum.EasingStyle.Quint)
	local fadeAt = SIGHT_TIME - SIGHT_FADE
	for _, frame in pieces do
		tween(frame, SIGHT_FADE, { BackgroundTransparency = 1 }, nil, nil, fadeAt)
	end
	tween(stroke, SIGHT_FADE, { Transparency = 1 }, nil, nil, fadeAt)

	-- Locked on: the sight flashing white, a glint on the chest
	if not self._glint then
		self._glint = emitter(self._chest, {
			Texture = SPARKLE_TEXTURE,
			Color = ColorSequence.new(white),
			Size = sequence({ { 0, 0 }, { 0.2, 2.2 }, { 1, 0 } }),
			Transparency = NumberSequence.new(0),
			Lifetime = NumberRange.new(0.35),
			Speed = NumberRange.new(0),
			Rotation = NumberRange.new(0, 45),
			RotSpeed = NumberRange.new(90),
			ZOffset = 1.5,
			Brightness = 4,
		})
	end
	self:_after(SIGHT_LOCK, function()
		self._glint:Emit(1)
		self:_flash(0.5, 0.3)
		for _, frame in pieces do
			frame.BackgroundColor3 = white
			tween(frame, 0.25, { BackgroundColor3 = bright })
		end
		stroke.Color = white
		tween(stroke, 0.25, { Color = bright })
	end)

	-- The laser sights, fading toward where they come from
	local beams = {}
	for _, from in LASERS do
		local source = self:_temp(from, LASER_TIME + 0.1)
		local beam = Instance.new("Beam")
		beam.Attachment0 = source
		beam.Attachment1 = target
		beam.FaceCamera = true
		beam.Segments = 1
		beam.Width0 = LASER_WIDTH
		beam.Width1 = LASER_WIDTH
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Color = ColorSequence.new(color, lighter(color, 0.6))
		beam.Transparency = NumberSequence.new(1)
		trySet(beam, "Brightness", 3)
		beam.Parent = source
		table.insert(beams, beam)
	end
	self:_animate(LASER_TIME, function(progress: number)
		local seconds = progress * LASER_TIME
		local on = if seconds < 0.15
			then (if math.floor(seconds / 0.035) % 2 == 0 then 1 else 0.25)
			else 1 - math.clamp((seconds - (LASER_TIME - 0.25)) / 0.25, 0, 1)
		local seen = NumberSequence.new(1 - 0.45 * on, 1 - 0.95 * on)
		for _, beam in beams do
			beam.Transparency = seen
		end
	end)
end

return ClassAura
