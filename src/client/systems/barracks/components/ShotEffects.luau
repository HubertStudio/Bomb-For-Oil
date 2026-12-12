--!nonstrict

--[=[
	How the archer tower's arrows, the canon's balls and the mortar's shells
	show up: drawn over the shot models Projectile flies, which on their own
	could hardly be seen -- a thin dark arrow, and a ball half a stud across
	that crosses the canon's whole range in a fifth of a second.

	  Arrow   a glowing streak behind it, inked at the edge, in its tower's
	          level's colour (amber, orange, violet, ice blue), laid along
	          the way it really flew -- a Trail on the arrow, bending with a
	          bolt's dip -- and fading where it strikes; and there a glint, a
	          few splinters of the arrow thrown back off it and a puff of dust
	  Canon   it goes off with a flash, a lick of fire, sparks and a cloud
	          of smoke rolling out of the barrel and up, with light thrown
	          round it; the ball (1.6 times the size it was built at,
	          Projectile's LOOKS) leaves a streak of smoke, hot just behind
	          it, that hangs and spreads once it lands; and where it lands a
	          flash, a ring, sparks and a burst of dust
	  Mortar  it goes off with a thump: a flash, a ring of smoke blown out
	          of the tube, a lick of fire, sparks and smoke rolling up. The
	          shell flies with its fuse alight -- a glow and sparks at its
	          back -- trailing a band of smoke laid along its arc and puffs
	          that hang and drift up behind it. It lands with the game's
	          explosion (Trap), so it has no hit of its own here.

	Nothing wet, as with every hit (zombieHitEffect, the age rating): a
	zombie is struck with light, splinters and dust.

	Built from Roblox's own particle textures, nothing from the place. A
	burst is an Attachment of emitters in the Terrain, taken from a pool,
	emitted once and put back once the last of its particles is gone. A
	streak is beams between two Terrain attachments that Projectile lays
	along its shot's path every frame -- not a Trail on the shot itself,
	which would draw a line out to wherever a spare shot is parked. Its beams
	are taken from a pool only while its shot is on screen, so a shot fired
	or flying out of sight costs nothing but a table. A burst's light is one
	per kind of burst, moved to the latest, faded in update and switched off
	once dark.

	Purely cosmetic and client only, like the shots.

	  ShotEffects.styleOf(defence)                        a defence's style, or nil for none
	  ShotEffects.streak(style, level)                    a streak for one shot, or nil
	  ShotEffects.follows(style)                          whether its streak is Trails on the shot
	  ShotEffects.follow(style, level, part, back, across, speed)  that streak, for one shot
	  ShotEffects.draw(streak, tail, head, ...)           laid between two points, this frame (or along an arc)
	  ShotEffects.hide(streak)                            not drawn (its shot is out of sight)
	  ShotEffects.land(streak)                            its shot has landed: it closes up, or hangs and fades
	  ShotEffects.drop(streak)                            gone at once (its shot never landed)
	  ShotEffects.muzzle(style, position, direction)      the burst a shot leaves the barrel with
	  ShotEffects.hit(style, position, direction, level)  the burst where it lands
	  ShotEffects.update(dt)                              the landed streaks and the lights, every frame
]=]

local Workspace = game:GetService("Workspace")

local STAR = "rbxasset://textures/particles/sparkles_main.dds"
local GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
-- Smoke and dust are soft round puffs of the glow's texture, greyed: Roblox's
-- own smoke texture is a third opaque at its thickest, and a cloud of it
-- hardly showed against a pale sky. Round puffs suit the game's look too.
-- Its blob fills only the middle two fifths of the texture, against four
-- fifths for the smoke, so a puff is sized about twice what a smoke sprite
-- would be.
local PUFF = GLOW
local FIRE = "rbxasset://textures/particles/explosion01_core_main.dds"
local RING = "rbxasset://textures/particles/explosion01_shockwave_main.dds"
local SQUARE = "rbxasset://textures/particles/SquareParticle.png"

local ShotEffects = {}

local WHITE = Color3.new(1, 1, 1)

-- Past this far from the camera a burst is not drawn: a few pixels of it
-- would not be worth its particles
local BURST_DISTANCE = 180

-- At most this many of one kind of burst going at once; past it a new one is
-- skipped rather than more built
local MAX_LIVE = 40

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local function sequence(points: { { number } }): NumberSequence
	local keypoints = {}
	for _, point in points do
		table.insert(keypoints, NumberSequenceKeypoint.new(point[1], point[2]))
	end
	return NumberSequence.new(keypoints)
end

local function colors(points): ColorSequence
	local keypoints = {}
	for _, point in points do
		table.insert(keypoints, ColorSequenceKeypoint.new(point[1], point[2]))
	end
	return ColorSequence.new(keypoints)
end

-- The steps a hanging streak fades through, each one's sequence made once
-- rather than a new one every frame: about as many as the frames a canon's
-- smoke hangs for at 60 a second, so no step shows
local FADE_STEPS = 32

-- [base] = its faded sequences, by step
local fadedSteps: { [NumberSequence]: { [number]: NumberSequence } } = {}

-- `base` faded `t` of the way to clear (0 as it is, 1 gone), to the nearest
-- of FADE_STEPS steps
local function faded(base: NumberSequence, t: number): NumberSequence
	local step = math.clamp(math.round(t * FADE_STEPS), 0, FADE_STEPS)
	local steps = fadedSteps[base]
	if not steps then
		steps = {}
		fadedSteps[base] = steps
	end
	local made = steps[step]
	if made then
		return made
	end

	local amount = step / FADE_STEPS
	local keypoints = {}
	for _, keypoint in base.Keypoints do
		local value = keypoint.Value + (1 - keypoint.Value) * amount
		table.insert(keypoints, NumberSequenceKeypoint.new(keypoint.Time, value))
	end
	made = NumberSequence.new(keypoints)
	steps[step] = made
	return made
end

--------------------------------------------------------------------------------
-- The looks
--------------------------------------------------------------------------------

-- An arrow's colour by its tower's level: its streak, its glint and the light
-- it throws. Amber and orange for the two wooden arrows, violet for the
-- third's purple one, ice blue for the fourth's dark steel -- strong enough
-- to show against a pale sky by day. A level past these takes the last.
local ARROW_COLORS = {
	rgb(255, 204, 112),
	rgb(255, 160, 56),
	rgb(186, 124, 255),
	rgb(88, 196, 255),
}

--[=[
	Each style: its streak, the bursts it leaves with and lands with, and,
	for a style coloured by level, its colours.

	A streak runs `length` studs behind its shot (cut short at the barrel),
	in `beams` laid over one another, each from a point at its tail to
	`width` at its head (`tailWidth` at the tail, 0 if not given), drawn
	`zOffset` studs nearer the camera so the later ones lie on top. A beam
	without a `color` takes the level's colour, `whiten` of the way to white.
	`lightEmission` 1 (the default) glows, adding to what is behind it --
	lost against a bright sky -- and 0 is painted on like anything else.
	Once its shot lands a streak either closes up (`close`: its tail runs into
	its head over that many seconds) or hangs (`linger` seconds), spreading
	to `spread` times its width as it fades; a `hot` beam goes as it lands.

	A `curved` streak is laid along an arc rather than straight: draw is
	handed which way the arc leaves its tail and arrives at its head, and its
	beams bend to that in `segments` pieces. A style's `fuse` (FUSES) rides
	with its shot while the shot is drawn.
]=]
local STYLES = {
	ArcherTower = {
		colors = ARROW_COLORS,
		streak = {
			length = 11,
			-- Trails on the arrow, so it bends with the bolt's dip (follow)
			follow = true,
			beams = {
				-- A dark edge under it, as the game's art is inked: what keeps it
				-- standing out against a bright sky or sand by day (lost in the
				-- dark at night, where the glow does the work)
				{
					width = 0.8,
					color = ColorSequence.new(rgb(60, 36, 20)),
					transparency = sequence({ { 0, 1 }, { 1, 0.62 } }),
					lightEmission = 0,
				},
				-- The glow: wide, in the level's colour, painted on half and
				-- glowing half, so it holds its colour by day
				{
					width = 0.65,
					whiten = 0,
					transparency = sequence({ { 0, 1 }, { 1, 0.4 } }),
					lightEmission = 0.5,
					zOffset = 0.05,
				},
				-- The core: thin and nearly white
				{
					width = 0.17,
					whiten = 0.6,
					transparency = sequence({ { 0, 1 }, { 0.5, 0.45 }, { 1, 0 } }),
					zOffset = 0.1,
				},
			},
		},
		hit = "ArrowHit",
	},

	Canon = {
		streak = {
			-- Longer than the canon reaches: from the barrel all the way
			length = 60,
			linger = 0.55,
			spread = 1.8,
			beams = {
				-- The smoke: a soft band, widest where the ball left from, warm
				-- just behind the ball, grey enough to show against a pale sky
				{
					width = 0.7,
					tailWidth = 1.4,
					color = colors({
						{ 0, rgb(178, 172, 164) },
						{ 0.8, rgb(206, 198, 186) },
						{ 1, rgb(255, 196, 130) },
					}),
					transparency = sequence({ { 0, 1 }, { 0.25, 0.78 }, { 0.8, 0.52 }, { 1, 0.38 } }),
					lightEmission = 0.1,
					lightInfluence = 0.6,
				},
				-- Wisps of smoke rolling along it, wider than the band, softening
				-- its edges
				{
					width = 1.2,
					tailWidth = 2.4,
					texture = SMOKE,
					textureLength = 2.6,
					textureSpeed = 0.6,
					color = colors({
						{ 0, rgb(186, 180, 172) },
						{ 0.8, rgb(214, 206, 194) },
						{ 1, rgb(255, 204, 146) },
					}),
					transparency = sequence({ { 0, 1 }, { 0.2, 0.5 }, { 0.8, 0.15 }, { 1, 0.05 } }),
					lightEmission = 0.1,
					lightInfluence = 0.6,
					zOffset = 0.02,
				},
				-- The hot streak right behind the ball
				{
					width = 0.46,
					hot = true,
					color = ColorSequence.new(rgb(255, 160, 72)),
					transparency = sequence({ { 0, 1 }, { 0.78, 1 }, { 1, 0.05 } }),
					zOffset = 0.05,
				},
			},
		},
		muzzle = "CanonMuzzle",
		hit = "CanonHit",
	},

	Mortar = {
		streak = {
			-- Measured along the straight line to the target, as for every
			-- streak: on a lob that is a good deal more of the arc
			length = 24,
			linger = 0.8,
			spread = 1.6,
			curved = true,
			segments = 10,
			beams = {
				-- The smoke it trails: a soft band, thin at the shell and
				-- widening behind it, a mid grey so it shows against a pale sky
				-- and the sand alike
				{
					width = 0.9,
					tailWidth = 2.2,
					color = colors({ { 0, rgb(150, 146, 140) }, { 1, rgb(186, 180, 170) } }),
					transparency = sequence({ { 0, 1 }, { 0.3, 0.7 }, { 1, 0.25 } }),
					lightEmission = 0.05,
					lightInfluence = 0.6,
				},
				-- Wisps of smoke rolling along it, wider, softening its edges
				-- (the texture is a third opaque at most, so near solid here)
				{
					width = 1.6,
					tailWidth = 3.2,
					texture = SMOKE,
					textureLength = 3,
					textureSpeed = 0.6,
					color = colors({ { 0, rgb(160, 156, 150) }, { 1, rgb(196, 190, 180) } }),
					transparency = sequence({ { 0, 1 }, { 0.25, 0.4 }, { 1, 0 } }),
					lightEmission = 0.05,
					lightInfluence = 0.6,
					zOffset = 0.02,
				},
				-- The fuse's glow on the smoke just behind the shell
				{
					width = 0.5,
					hot = true,
					color = ColorSequence.new(rgb(255, 170, 80)),
					transparency = sequence({ { 0, 1 }, { 0.8, 1 }, { 1, 0.15 } }),
					zOffset = 0.05,
				},
			},
		},
		muzzle = "MortarMuzzle",
		fuse = "MortarFuse",
		-- No hit: a shell lands with the game's explosion (Trap)
	},
}

-- The colour of a style at `level`, for one coloured by level
local function colorOf(style, level: number?): Color3
	local list = style.colors
	if not list then
		return WHITE
	end
	local index = math.clamp(math.floor(tonumber(level) or 1), 1, #list)
	return list[index]
end

function ShotEffects.styleOf(defence: unknown)
	return if type(defence) == "string" then STYLES[defence] else nil
end

--------------------------------------------------------------------------------
-- The bursts
--------------------------------------------------------------------------------

local function emitter(name: string, properties): ParticleEmitter
	local particles = Instance.new("ParticleEmitter")
	particles.Name = name
	particles.Enabled = false
	particles.Rate = 0
	particles.LockedToPart = false
	particles.EmissionDirection = Enum.NormalId.Top
	particles.Speed = NumberRange.new(0)
	particles.LightEmission = 1
	particles.LightInfluence = 0
	for key, value in properties do
		particles[key] = value
	end
	return particles
end

-- Thin hot streaks thrown out, slowing, falling a little, cooling orange
local function sparks(speed: NumberRange, spread: number): ParticleEmitter
	return emitter("Sparks", {
		Texture = GLOW,
		Lifetime = NumberRange.new(0.14, 0.3),
		Speed = speed,
		SpreadAngle = Vector2.new(spread, spread),
		Drag = 4,
		Acceleration = Vector3.new(0, -22, 0),
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Size = sequence({ { 0, 0.5 }, { 1, 0.14 } }),
		Squash = sequence({ { 0, 3 }, { 1, 1 } }),
		Transparency = sequence({ { 0, 0 }, { 0.7, 0.1 }, { 1, 1 } }),
		Color = colors({ { 0, rgb(255, 244, 210) }, { 0.45, rgb(255, 196, 96) }, { 1, rgb(255, 120, 40) } }),
		Brightness = 2,
		ZOffset = 0.6,
	})
end

--[=[
	Each kind of burst: its emitters and how many each throws, how long its
	particles last (it is reused after that), the light it throws, and which
	emitters take the level's colour (`tinted`, how far toward white).
]=]
local BURSTS = {
	--[=[
		An arrow striking: a glint popping out and gone in a blink over a
		round glow, a few splinters of the arrow thrown back off what it hit,
		falling, and a faint puff of dust.
	]=]
	ArrowHit = {
		life = 0.6,
		light = { color = WHITE, brightness = 1.4, range = 6, time = 0.09 },
		tinted = { Glint = 0.55, Glow = 0 },
		emitters = {
			{
				count = 1,
				emitter = emitter("Glint", {
					Texture = STAR,
					Lifetime = NumberRange.new(0.12),
					Size = sequence({ { 0, 0.7 }, { 0.25, 2 }, { 1, 0 } }),
					Transparency = sequence({ { 0, 0 }, { 0.6, 0.1 }, { 1, 1 } }),
					Brightness = 2.5,
					Rotation = NumberRange.new(0, 360),
					ZOffset = 1,
				}),
			},
			{
				count = 1,
				emitter = emitter("Glow", {
					Texture = GLOW,
					Lifetime = NumberRange.new(0.1),
					Size = sequence({ { 0, 2.2 }, { 1, 4 } }),
					Transparency = sequence({ { 0, 0.2 }, { 1, 1 } }),
					Brightness = 1.2,
					ZOffset = 0.9,
				}),
			},
			{
				count = 6,
				emitter = emitter("Splinters", {
					Texture = SQUARE,
					Lifetime = NumberRange.new(0.3, 0.5),
					Speed = NumberRange.new(8, 16),
					SpreadAngle = Vector2.new(50, 50),
					Drag = 5,
					Acceleration = Vector3.new(0, -35, 0),
					Orientation = Enum.ParticleOrientation.VelocityParallel,
					Size = sequence({ { 0, 0.24 }, { 1, 0.12 } }),
					Squash = sequence({ { 0, 2.4 }, { 1, 1.4 } }),
					Transparency = sequence({ { 0, 0 }, { 0.75, 0 }, { 1, 1 } }),
					Color = colors({ { 0, rgb(226, 190, 130) }, { 1, rgb(160, 118, 74) } }),
					LightEmission = 0,
					LightInfluence = 1,
					ZOffset = 0.6,
				}),
			},
			{
				count = 2,
				emitter = emitter("Dust", {
					Texture = PUFF,
					Lifetime = NumberRange.new(0.35, 0.55),
					Speed = NumberRange.new(2, 4),
					SpreadAngle = Vector2.new(40, 40),
					Drag = 3,
					Size = sequence({ { 0, 1 }, { 1, 3 } }),
					Transparency = sequence({ { 0, 0.55 }, { 1, 1 } }),
					Color = ColorSequence.new(rgb(215, 205, 190)),
					LightEmission = 0,
					LightInfluence = 1,
					Rotation = NumberRange.new(0, 360),
					RotSpeed = NumberRange.new(-60, 60),
					ZOffset = 0.4,
				}),
			},
		},
	},

	--[=[
		The canon going off, thrown out along the barrel: a flash and a star
		at the muzzle, a lick of fire, sparks, and a cloud of smoke rolling
		out, slowing, spreading and drifting up as it thins.
	]=]
	CanonMuzzle = {
		life = 1.5,
		light = { color = rgb(255, 190, 110), brightness = 4, range = 16, time = 0.1 },
		emitters = {
			{
				count = 1,
				emitter = emitter("Flash", {
					Texture = GLOW,
					Lifetime = NumberRange.new(0.1),
					Size = sequence({ { 0, 3 }, { 1, 6 } }),
					Transparency = sequence({ { 0, 0 }, { 1, 1 } }),
					Color = ColorSequence.new(rgb(255, 224, 160)),
					Brightness = 2.5,
					ZOffset = 1,
				}),
			},
			{
				count = 1,
				emitter = emitter("Star", {
					Texture = STAR,
					Lifetime = NumberRange.new(0.08),
					Size = sequence({ { 0, 1.2 }, { 0.3, 3 }, { 1, 0 } }),
					Transparency = sequence({ { 0, 0 }, { 1, 1 } }),
					Color = ColorSequence.new(rgb(255, 246, 220)),
					Brightness = 2,
					Rotation = NumberRange.new(0, 360),
					ZOffset = 1.1,
				}),
			},
			{
				count = 3,
				emitter = emitter("Fire", {
					Texture = FIRE,
					Lifetime = NumberRange.new(0.12, 0.2),
					Speed = NumberRange.new(10, 18),
					SpreadAngle = Vector2.new(12, 12),
					Drag = 8,
					Size = sequence({ { 0, 1 }, { 1, 2.4 } }),
					Transparency = sequence({ { 0, 0 }, { 0.5, 0.3 }, { 1, 1 } }),
					Color = colors({ { 0, rgb(255, 236, 190) }, { 0.5, rgb(255, 170, 80) }, { 1, rgb(200, 90, 40) } }),
					Brightness = 1.5,
					Rotation = NumberRange.new(0, 360),
					ZOffset = 0.8,
				}),
			},
			{
				count = 6,
				emitter = sparks(NumberRange.new(14, 26), 18),
			},
			{
				-- Six: the biggest puffs of any burst, see-through and piled
				-- up, the most a phone's graphics pay for of all of these
				count = 6,
				emitter = emitter("Smoke", {
					Texture = PUFF,
					Lifetime = NumberRange.new(0.9, 1.4),
					Speed = NumberRange.new(5, 13),
					SpreadAngle = Vector2.new(22, 22),
					Drag = 2.8,
					Acceleration = Vector3.new(0, 2.5, 0),
					Size = sequence({ { 0, 1.5 }, { 0.5, 5.2 }, { 1, 7 } }),
					Transparency = sequence({ { 0, 0.35 }, { 0.4, 0.55 }, { 1, 1 } }),
					-- Grey enough to show against a pale sky
					Color = colors({ { 0, rgb(226, 220, 210) }, { 1, rgb(160, 155, 148) } }),
					LightEmission = 0,
					LightInfluence = 0.6,
					Rotation = NumberRange.new(0, 360),
					RotSpeed = NumberRange.new(-45, 45),
					ZOffset = 0,
				}),
			},
		},
	},

	--[=[
		A ball striking: a flash and a star, a ring thrown out round it,
		sparks, and a burst of dust knocked back off it, rising as it thins.
	]=]
	CanonHit = {
		life = 0.9,
		light = { color = rgb(255, 200, 130), brightness = 2.5, range = 10, time = 0.12 },
		emitters = {
			{
				count = 1,
				emitter = emitter("Flash", {
					Texture = GLOW,
					Lifetime = NumberRange.new(0.1),
					Size = sequence({ { 0, 3.2 }, { 1, 6 } }),
					Transparency = sequence({ { 0, 0 }, { 1, 1 } }),
					Color = ColorSequence.new(rgb(255, 226, 170)),
					Brightness = 1.8,
					ZOffset = 1,
				}),
			},
			{
				count = 1,
				emitter = emitter("Star", {
					Texture = STAR,
					Lifetime = NumberRange.new(0.1),
					Size = sequence({ { 0, 1 }, { 0.25, 2.6 }, { 1, 0 } }),
					Transparency = sequence({ { 0, 0 }, { 1, 1 } }),
					Color = ColorSequence.new(rgb(255, 248, 230)),
					Brightness = 2.5,
					Rotation = NumberRange.new(0, 360),
					ZOffset = 1.1,
				}),
			},
			{
				-- Two on top of each other: its texture is a third opaque
				count = 2,
				emitter = emitter("Ring", {
					Texture = RING,
					Lifetime = NumberRange.new(0.3),
					Size = sequence({ { 0, 1.2 }, { 1, 8 } }),
					Transparency = sequence({ { 0, 0 }, { 1, 1 } }),
					Color = ColorSequence.new(rgb(255, 236, 200)),
					-- Half painted on, so it still shows against a bright sky
					LightEmission = 0.5,
					Brightness = 1.5,
					ZOffset = 0.9,
				}),
			},
			{
				count = 6,
				emitter = sparks(NumberRange.new(12, 22), 60),
			},
			{
				count = 7,
				emitter = emitter("Dust", {
					Texture = PUFF,
					Lifetime = NumberRange.new(0.5, 0.85),
					Speed = NumberRange.new(4, 11),
					SpreadAngle = Vector2.new(70, 70),
					Drag = 3.5,
					Acceleration = Vector3.new(0, 1.5, 0),
					Size = sequence({ { 0, 2 }, { 1, 6 } }),
					Transparency = sequence({ { 0, 0.4 }, { 1, 1 } }),
					Color = ColorSequence.new(rgb(206, 186, 154)),
					LightEmission = 0,
					LightInfluence = 1,
					Rotation = NumberRange.new(0, 360),
					RotSpeed = NumberRange.new(-50, 50),
					ZOffset = 0.3,
				}),
			},
		},
	},

	--[=[
		A mortar going off, thrown up the arc its shell leaves along: a
		flash, a ring of smoke blown out of the tube round its mouth, a lick
		of fire, sparks, and smoke rolling out and up, slowing and spreading
		as it thins.
	]=]
	MortarMuzzle = {
		life = 2,
		light = { color = rgb(255, 190, 110), brightness = 3, range = 14, time = 0.12 },
		emitters = {
			{
				count = 1,
				emitter = emitter("Flash", {
					Texture = GLOW,
					Lifetime = NumberRange.new(0.1),
					Size = sequence({ { 0, 4 }, { 1, 8 } }),
					Transparency = sequence({ { 0, 0 }, { 1, 1 } }),
					Color = ColorSequence.new(rgb(255, 224, 160)),
					Brightness = 3,
					ZOffset = 1,
				}),
			},
			{
				-- Laid across its way out (VelocityPerpendicular), so it rings
				-- the tube's mouth; three on top of each other, its texture
				-- being a third opaque
				count = 3,
				emitter = emitter("Ring", {
					Texture = RING,
					Lifetime = NumberRange.new(0.4),
					Speed = NumberRange.new(6),
					Drag = 3,
					Orientation = Enum.ParticleOrientation.VelocityPerpendicular,
					Size = sequence({ { 0, 2.2 }, { 1, 7 } }),
					Transparency = sequence({ { 0, 0 }, { 0.6, 0.4 }, { 1, 1 } }),
					Color = ColorSequence.new(rgb(245, 240, 232)),
					LightEmission = 0.2,
					LightInfluence = 0.3,
					Brightness = 1.2,
					ZOffset = 0.9,
				}),
			},
			{
				-- The glow's texture coloured, not the fire's: that one is
				-- dark, and hardly adds anything once tinted
				count = 3,
				emitter = emitter("Fire", {
					Texture = GLOW,
					Lifetime = NumberRange.new(0.1, 0.18),
					Speed = NumberRange.new(10, 18),
					SpreadAngle = Vector2.new(10, 10),
					Drag = 8,
					Size = sequence({ { 0, 1.6 }, { 1, 3.4 } }),
					Transparency = sequence({ { 0, 0 }, { 0.5, 0.25 }, { 1, 1 } }),
					Color = colors({ { 0, rgb(255, 236, 190) }, { 0.5, rgb(255, 170, 80) }, { 1, rgb(200, 90, 40) } }),
					Brightness = 2,
					ZOffset = 0.8,
				}),
			},
			{
				count = 8,
				emitter = sparks(NumberRange.new(16, 28), 14),
			},
			{
				count = 10,
				emitter = emitter("Smoke", {
					Texture = PUFF,
					Lifetime = NumberRange.new(1.2, 1.8),
					Speed = NumberRange.new(6, 14),
					SpreadAngle = Vector2.new(24, 24),
					Drag = 3,
					Acceleration = Vector3.new(0, 2.5, 0),
					Size = sequence({ { 0, 2.4 }, { 0.4, 6.5 }, { 1, 9 } }),
					Transparency = sequence({ { 0, 0.2 }, { 0.4, 0.4 }, { 1, 1 } }),
					Color = colors({ { 0, rgb(210, 204, 194) }, { 1, rgb(150, 146, 140) } }),
					LightEmission = 0,
					LightInfluence = 0.6,
					Rotation = NumberRange.new(0, 360),
					RotSpeed = NumberRange.new(-45, 45),
					ZOffset = 0,
				}),
			},
		},
	},
}

-- Each burst's template: an Attachment holding its emitters
for name, burst in BURSTS do
	local template = Instance.new("Attachment")
	template.Name = name
	for _, entry in burst.emitters do
		entry.emitter.Parent = template
	end
	burst.template = template
	burst.spare = {}
	burst.live = 0
end

-- [attachment] = its emitters by name, so a reused burst is not searched
local emittersOf: { [Attachment]: { [string]: ParticleEmitter } } = setmetatable({}, { __mode = "k" }) :: any

-- The lights going out: [its state] = true while it fades
local lit = {}

-- The light a burst throws: one per kind, moved to the latest and lit again,
-- since they come too fast for each to want its own. Faded by update rather
-- than a tween made for every hit, and switched off once dark.
local function flashLight(burst, at: Vector3, color: Color3?)
	local spec = burst.light
	if not spec then
		return
	end
	local state = burst.lightState
	if not state or not state.attachment.Parent then
		local attachment = Instance.new("Attachment")
		attachment.Name = "ShotLight"
		local light = Instance.new("PointLight")
		light.Range = spec.range
		light.Shadows = false
		light.Brightness = 0
		light.Enabled = false
		light.Parent = attachment
		attachment.Parent = Workspace.Terrain
		state = { attachment = attachment, light = light, spec = spec, left = 0 }
		burst.lightState = state
	end

	-- The Terrain sits at the origin, so its attachments' positions are the world's
	state.attachment.Position = at
	state.light.Color = color or spec.color
	state.light.Brightness = spec.brightness
	state.light.Enabled = true
	state.left = spec.time
	lit[state] = true
end

-- Each lit light dimming over its time, as a Quad tween out would, and off
-- once dark
local function updateLights(dt: number)
	for state in lit do
		state.left -= dt
		if state.left <= 0 then
			state.light.Brightness = 0
			state.light.Enabled = false
			lit[state] = nil
		else
			local left = state.left / state.spec.time
			state.light.Brightness = state.spec.brightness * left * left
		end
	end
end

-- Whether a burst at `position` is near enough the camera to be worth drawing
local function nearCamera(position: Vector3): boolean
	local camera = Workspace.CurrentCamera
	return camera == nil or (position - camera.CFrame.Position).Magnitude <= BURST_DISTANCE
end

-- A frame at `position` with its up along `up` (the emitters throw along up)
local function frameAlong(position: Vector3, up: Vector3): CFrame
	up = if up.Magnitude > 1e-3 then up.Unit else Vector3.yAxis
	local right = up:Cross(Vector3.yAxis)
	if right.Magnitude < 1e-3 then
		right = up:Cross(Vector3.xAxis)
	end
	return CFrame.fromMatrix(position, right.Unit, up)
end

--[=[
	Plays the burst `name` at `frame` (its up the way it throws), its tinted
	emitters in `tint`. Taken from the kind's spares, or built while fewer
	than MAX_LIVE are going.
]=]
local function play(name: string, frame: CFrame, tint: Color3?)
	local burst = BURSTS[name]
	if not burst then
		return
	end

	local attachment = table.remove(burst.spare)
	if not attachment or not attachment.Parent then
		if burst.live >= MAX_LIVE then
			return
		end
		attachment = burst.template:Clone()
		local byName = {}
		for _, child in attachment:GetChildren() do
			if child:IsA("ParticleEmitter") then
				byName[child.Name] = child
			end
		end
		emittersOf[attachment] = byName
		attachment.Parent = Workspace.Terrain
	end

	attachment.CFrame = frame
	local byName = emittersOf[attachment]
	for _, entry in burst.emitters do
		local particles = byName and byName[entry.emitter.Name]
		if particles then
			-- Coloured now, while none of its last burst is still showing
			local whiten = tint and burst.tinted and burst.tinted[particles.Name]
			if whiten then
				particles.Color = ColorSequence.new((tint :: Color3):Lerp(WHITE, whiten))
			end
			particles:Emit(entry.count)
		end
	end

	burst.live += 1
	task.delay(burst.life, function()
		burst.live -= 1
		table.insert(burst.spare, attachment)
	end)
end

--------------------------------------------------------------------------------
-- The fuses
--------------------------------------------------------------------------------

--[=[
	What rides with a shot while it is drawn: an Attachment of emitters at
	the back of the shot, throwing behind it as it flies (each emitter's
	`Rate`), held to it by draw every frame. Its smoke is left in the air
	where it was thrown; its glow is held to it (LockedToPart).
]=]
local FUSES = {
	-- A shell's lit fuse: a flickering glow, sparks spat out behind it and
	-- falling, and puffs of smoke left hanging along its arc, drifting up
	MortarFuse = {
		emitter("Glow", {
			Texture = GLOW,
			Rate = 30,
			LockedToPart = true,
			Lifetime = NumberRange.new(0.08, 0.12),
			Size = sequence({ { 0, 2.2 }, { 1, 3 } }),
			Transparency = sequence({ { 0, 0.15 }, { 1, 1 } }),
			Color = ColorSequence.new(rgb(255, 190, 90)),
			Brightness = 2.5,
			ZOffset = 0.3,
		}),
		emitter("Sparks", {
			Texture = GLOW,
			Rate = 40,
			Lifetime = NumberRange.new(0.15, 0.32),
			Speed = NumberRange.new(5, 10),
			SpreadAngle = Vector2.new(40, 40),
			Drag = 3,
			Acceleration = Vector3.new(0, -18, 0),
			Orientation = Enum.ParticleOrientation.VelocityParallel,
			Size = sequence({ { 0, 0.35 }, { 1, 0.08 } }),
			Squash = sequence({ { 0, 2 }, { 1, 1 } }),
			Transparency = sequence({ { 0, 0 }, { 0.7, 0.1 }, { 1, 1 } }),
			Color = colors({ { 0, rgb(255, 244, 210) }, { 0.45, rgb(255, 196, 96) }, { 1, rgb(255, 120, 40) } }),
			Brightness = 2,
			ZOffset = 0.6,
		}),
		-- Close enough together at a shell's speed to read as one trail
		emitter("Smoke", {
			Texture = PUFF,
			Rate = 30,
			Lifetime = NumberRange.new(1.1, 1.6),
			Speed = NumberRange.new(0.5, 1.5),
			SpreadAngle = Vector2.new(60, 60),
			Drag = 1.5,
			Acceleration = Vector3.new(0, 1.6, 0),
			Size = sequence({ { 0, 1.6 }, { 0.3, 4 }, { 1, 5.5 } }),
			Transparency = sequence({ { 0, 0.3 }, { 0.5, 0.5 }, { 1, 1 } }),
			Color = colors({ { 0, rgb(176, 170, 162) }, { 1, rgb(140, 136, 130) } }),
			LightEmission = 0,
			LightInfluence = 0.6,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-40, 40),
			ZOffset = 0,
		}),
	},
}

-- A put-out fuse goes back in its pool once its glow (held to it) is gone
local FUSE_REST = 0.2

-- Each fuse's template, and its spares
for name, emitters in FUSES do
	local template = Instance.new("Attachment")
	template.Name = name
	for _, particles in emitters do
		particles.Parent = template
	end
	FUSES[name] = { template = template, spare = {} }
end

-- A lit-able fuse of kind `name`, from its spares or new, not yet lit
local function takeFuse(name: string)
	local kind = FUSES[name]
	local fuse = table.remove(kind.spare)
	if fuse and fuse.attachment.Parent then
		return fuse
	end

	local attachment = kind.template:Clone()
	local emitters = {}
	for _, child in attachment:GetChildren() do
		if child:IsA("ParticleEmitter") then
			table.insert(emitters, child)
		end
	end
	attachment.Parent = Workspace.Terrain
	return { kind = kind, attachment = attachment, emitters = emitters }
end

-- `streak`'s fuse put out, if it has one: what it threw is left to finish
local function putOut(streak)
	local fuse = streak.fuse
	if not fuse then
		return
	end
	streak.fuse = nil
	for _, particles in fuse.emitters do
		particles.Enabled = false
	end
	task.delay(FUSE_REST, function()
		table.insert(fuse.kind.spare, fuse)
	end)
end

-- A frame at `position` with its X axis along `along`: a beam's curve
-- leaves its Attachment0 along X, and comes into its Attachment1 along X
local function frameAlongX(position: Vector3, along: Vector3): CFrame
	local x = if along.Magnitude > 1e-4 then along.Unit else Vector3.xAxis
	local up = if math.abs(x.Y) < 0.99 then Vector3.yAxis else Vector3.zAxis
	local z = x:Cross(up).Unit
	return CFrame.fromMatrix(position, x, z:Cross(x), z)
end

--------------------------------------------------------------------------------
-- The streaks
--------------------------------------------------------------------------------

--[=[
	A shot's streak is a handle: its style, its tower's level, its length,
	whether it is showing. Its beams -- two attachments in the Terrain and the
	style's beams between them, its `body` -- are taken from the style's pool
	the first time it is drawn and put back when it is hidden or done, so a
	shot fired or flying out of sight holds none.
]=]

-- [style] = bodies waiting to be reused
local bodyPools = {}
-- Landed, closing up or hanging
local fading = {}
-- [style] = [level] = its beams' colours, made once
local beamColors = {}

-- A style's beams' colours at `level`, and the level they are for
local function beamColorsOf(style, level: number?)
	local key = if style.colors then math.clamp(math.floor(tonumber(level) or 1), 1, #style.colors) else 1
	local byLevel = beamColors[style]
	if not byLevel then
		byLevel = {}
		beamColors[style] = byLevel
	end
	local list = byLevel[key]
	if not list then
		local tint = colorOf(style, key)
		list = {}
		for index, spec in style.streak.beams do
			list[index] = spec.color or ColorSequence.new(tint:Lerp(WHITE, spec.whiten or 0))
		end
		byLevel[key] = list
	end
	return list, key
end

-- A body of `style`'s beams, hidden
local function newBody(style)
	local tail = Instance.new("Attachment")
	tail.Name = "StreakTail"
	local head = Instance.new("Attachment")
	head.Name = "StreakHead"

	local beams = {}
	for index, spec in style.streak.beams do
		local beam = Instance.new("Beam")
		beam.Name = "Streak" .. index
		beam.Attachment0 = tail
		beam.Attachment1 = head
		beam.FaceCamera = true
		-- More than one only for a curved streak: a straight one is straight
		beam.Segments = style.streak.segments or 1
		beam.LightEmission = spec.lightEmission or 1
		beam.LightInfluence = spec.lightInfluence or 0
		beam.ZOffset = spec.zOffset or 0
		if spec.texture then
			beam.Texture = spec.texture
			beam.TextureMode = Enum.TextureMode.Wrap
			beam.TextureLength = spec.textureLength or 1
			beam.TextureSpeed = spec.textureSpeed or 0
		end
		beam.Enabled = false
		beam.Parent = tail
		beams[index] = beam
	end

	tail.Parent = Workspace.Terrain
	head.Parent = Workspace.Terrain
	-- `dressed`: the level it is coloured for at full width and strength, nil
	-- once a landing has spread and faded it
	return { tail = tail, head = head, beams = beams, dressed = nil }
end

--[=[
	A body for `streak`, from its style's pool or new: in its level's colours
	at its full width and strength, written only if the body is not already.
]=]
local function takeBody(streak)
	local style = streak.style
	local pool = bodyPools[style]
	local body = pool and table.remove(pool)
	if not body or not body.tail.Parent then
		body = newBody(style)
	end

	local list, key = beamColorsOf(style, streak.level)
	if body.dressed ~= key then
		for index, spec in style.streak.beams do
			local beam = body.beams[index]
			beam.Color = list[index]
			beam.Width0 = spec.tailWidth or 0
			beam.Width1 = spec.width
			beam.Transparency = spec.transparency
		end
		body.dressed = key
	end

	streak.body = body
	return body
end

-- `streak` not drawn, its fuse put out and its body (if it has one) back in
-- the pool
local function putBack(streak)
	putOut(streak)
	local body = streak.body
	if body then
		for _, beam in body.beams do
			beam.Enabled = false
		end
		local pool = bodyPools[streak.style]
		if not pool then
			pool = {}
			bodyPools[streak.style] = pool
		end
		table.insert(pool, body)
		streak.body = nil
	end
	streak.shown = false
	streak.landed = nil
end

--------------------------------------------------------------------------------
-- The streaks that follow their shot
--------------------------------------------------------------------------------

--[=[
	A style's streak can instead be Trails on the shot itself (`follow`): the
	engine lays them along where the shot really went, so the streak bends
	with a crossbow bolt's dip, and nothing is placed from here each frame.
	Its layers are the style's beams, as Trails sharing two attachments at
	the shot's back, as far apart as the widest layer: each one's `width` its
	WidthScale, tapering to nothing at the tail, and its transparency the
	beam's turned round (a Trail's runs from the shot back, a beam's from its
	tail). zOffset has no Trail equivalent and is not used.

	A shot from the pool is parked far off between flights: its trail goes
	out before it is moved there, and is cleared and lit again only on the
	update after it is back -- so it never draws a line out to the parking
	spot. Landing, it is put out and what it has laid fades.
]=]

-- [part] = the trail built on a shot's flying part, kept with it in the pool
local trailRigs: { [BasePart]: any } = setmetatable({}, { __mode = "k" }) :: any
-- [streak] = true for a trail to light on the next update
local toLight = {}

-- A beam's transparency (its tail at 0) turned round for a Trail (the shot at 0)
local function turnedRound(base: NumberSequence): NumberSequence
	local keypoints = {}
	local points = base.Keypoints
	for index = #points, 1, -1 do
		table.insert(keypoints, NumberSequenceKeypoint.new(1 - points[index].Time, points[index].Value))
	end
	return NumberSequence.new(keypoints)
end

-- The trail on `part` for `style`, built the first time that part flies it:
-- its two attachments at `back`, `across` apart by the widest layer
local function trailRigOf(style, part: BasePart, back: Vector3, across: Vector3)
	local rig = trailRigs[part]
	if rig and rig.style == style then
		return rig
	end

	local widest = 0
	for _, spec in style.streak.beams do
		widest = math.max(widest, spec.width)
	end

	local top = Instance.new("Attachment")
	top.Name = "StreakTop"
	top.Position = back + across * (widest / 2)
	top.Parent = part
	local bottom = Instance.new("Attachment")
	bottom.Name = "StreakBottom"
	bottom.Position = back - across * (widest / 2)
	bottom.Parent = part

	local trails = {}
	for index, spec in style.streak.beams do
		local trail = Instance.new("Trail")
		trail.Name = "Streak" .. index
		trail.Attachment0 = top
		trail.Attachment1 = bottom
		trail.FaceCamera = true
		trail.Enabled = false
		trail.MaxLength = style.streak.length
		trail.LightEmission = spec.lightEmission or 1
		trail.LightInfluence = spec.lightInfluence or 0
		trail.WidthScale = NumberSequence.new(spec.width / widest, 0)
		trail.Transparency = turnedRound(spec.transparency)
		trail.Parent = part
		trails[index] = trail
	end

	rig = { style = style, trails = trails, level = nil, lifetime = nil }
	trailRigs[part] = rig
	return rig
end

-- Whether `style`'s streak is Trails on the shot (ShotEffects.follow)
function ShotEffects.follows(style): boolean
	return style ~= nil and style.streak ~= nil and style.streak.follow == true
end

--[=[
	A streak for one shot of a style that follows: Trails on its flying
	`part`, from `back` (its tail, in the part's own space) and as wide along
	`across` (likewise) as its widest layer, in the tower's `level`'s colours,
	lasting as long as the shot takes at `speed` to cover its length. Not lit
	until ShotEffects.draw says it is drawn.
]=]
function ShotEffects.follow(style, level: number?, part: BasePart, back: Vector3, across: Vector3, speed: number)
	local rig = trailRigOf(style, part, back, across)

	local list, key = beamColorsOf(style, level)
	if rig.level ~= key then
		rig.level = key
		for index, trail in rig.trails do
			trail.Color = list[index]
		end
	end

	local lifetime = style.streak.length / math.max(speed, 1)
	if rig.lifetime == nil or math.abs(rig.lifetime - lifetime) > 1e-3 then
		rig.lifetime = lifetime
		for _, trail in rig.trails do
			trail.Lifetime = lifetime
		end
	end

	return { style = style, rig = rig, follows = true, length = style.streak.length, shown = false }
end

-- A following streak's trail out: what it has laid fades out, or goes at
-- once if `clear`
local function putOutTrail(streak, clear: boolean?)
	streak.shown = false
	toLight[streak] = nil
	for _, trail in streak.rig.trails do
		trail.Enabled = false
		if clear then
			trail:Clear()
		end
	end
end

--[=[
	A streak for one shot of `style`, at its tower's `level`: nothing in the
	world until ShotEffects.draw lays it. Nil for a style without one.
]=]
function ShotEffects.streak(style, level: number?)
	if not (style and style.streak) then
		return nil
	end
	return {
		style = style,
		level = level,
		length = style.streak.length,
		curved = style.streak.curved == true,
		shown = false,
		body = nil,
	}
end

--[=[
	Lays `streak` from `tail` to `head` this frame, and shows it, its fuse
	(if its style has one) at the head and alight while near the camera.

	A curved streak is also handed `tailAlong` and `headAlong`: the way its
	arc leaves the tail and comes into the head, each as long as the curve
	reaches along it (a third of the arc's own rate there, for a cubic to
	follow a parabola). A straight one leaves them out.
]=]
function ShotEffects.draw(streak, tail: Vector3?, head: Vector3?, tailAlong: Vector3?, headAlong: Vector3?)
	-- One that follows lays itself: lit on the next update, if it is not
	if streak.follows then
		if not streak.shown then
			streak.shown = true
			toLight[streak] = true
		end
		return
	end

	local body = streak.body or takeBody(streak)
	-- The Terrain sits at the origin, so its attachments' frames are the world's
	if tailAlong and headAlong then
		body.tail.CFrame = frameAlongX(tail, tailAlong)
		body.head.CFrame = frameAlongX(head, headAlong)
		local reach0, reach1 = tailAlong.Magnitude, headAlong.Magnitude
		for _, beam in body.beams do
			beam.CurveSize0 = reach0
			beam.CurveSize1 = reach1
		end
	else
		body.tail.Position = tail
		body.head.Position = head
	end

	-- Its fuse: alight while the shot is near enough the camera to be worth
	-- its particles (BURST_DISTANCE, as for a burst), put out past that
	local fuseName = streak.style.fuse
	if fuseName then
		local fuse = streak.fuse
		if not nearCamera(head) then
			if fuse then
				putOut(streak)
			end
		else
			local lighting = fuse == nil
			if lighting then
				fuse = takeFuse(fuseName)
				streak.fuse = fuse
			end
			-- Throwing out behind the shot
			fuse.attachment.CFrame = frameAlong(head, if headAlong then -headAlong else tail - head)
			if lighting then
				for _, particles in fuse.emitters do
					particles.Enabled = true
				end
			end
		end
	end

	if not streak.shown then
		streak.shown = true
		for _, beam in body.beams do
			beam.Enabled = true
		end
	end
end

-- Not drawn, for now: its shot is out of sight. Its beams go back to the
-- pool meanwhile, for a shot on screen.
function ShotEffects.hide(streak)
	if streak.follows then
		if streak.shown then
			putOutTrail(streak)
		end
		return
	end
	putBack(streak)
end

--[=[
	Its shot has landed. An arrow's streak runs into where it struck; a ball's
	or a shell's smoke is left hanging along its path, spreading as it fades,
	the hot streak behind a ball gone with it, a shell's fuse put out. One
	not being drawn (its shot out of sight) is simply done with.
]=]
function ShotEffects.land(streak)
	-- One that follows: what it laid fades where the shot struck
	if streak.follows then
		putOutTrail(streak)
		return
	end

	putOut(streak)
	local body = streak.body
	if not body then
		putBack(streak)
		return
	end
	streak.landed = 0
	streak.from = body.tail.Position

	local spec = streak.style.streak
	if not spec.close then
		-- About to spread and fade, so dressed afresh when it is next taken
		body.dressed = nil
		for index, beamSpec in spec.beams do
			if beamSpec.hot then
				body.beams[index].Enabled = false
			end
		end
	end
	table.insert(fading, streak)
end

-- Gone at once: its shot never landed
function ShotEffects.drop(streak)
	if streak.follows then
		putOutTrail(streak, true)
		return
	end
	putBack(streak)
end

-- The landed streaks closing up or fading, and the lights going out, every frame
function ShotEffects.update(dt: number)
	-- Trails drawn since the last update: their shots are where they fly by
	-- now, so lit from there, nothing left from before
	for streak in toLight do
		toLight[streak] = nil
		for _, trail in streak.rig.trails do
			trail:Clear()
			trail.Enabled = true
		end
	end

	for index = #fading, 1, -1 do
		local streak = fading[index]
		local body = streak.body
		local spec = streak.style.streak
		streak.landed += dt

		local t
		if spec.close then
			-- The tail runs into the head, quickly at first
			t = math.min(streak.landed / spec.close, 1)
			local eased = 1 - (1 - t) * (1 - t)
			body.tail.Position = streak.from:Lerp(body.head.Position, eased)
		else
			-- Hanging where it was, spreading as it thins
			t = math.min(streak.landed / (spec.linger or 0.3), 1)
			local grow = 1 + ((spec.spread or 1) - 1) * t
			for beamIndex, beamSpec in spec.beams do
				if not beamSpec.hot then
					local beam = body.beams[beamIndex]
					beam.Transparency = faded(beamSpec.transparency, t)
					beam.Width0 = (beamSpec.tailWidth or 0) * grow
					beam.Width1 = beamSpec.width * grow
				end
			end
		end

		if t >= 1 then
			table.remove(fading, index)
			putBack(streak)
		end
	end

	updateLights(dt)
end

--------------------------------------------------------------------------------
-- The bursts, played
--------------------------------------------------------------------------------

-- The burst a shot of `style` leaves the barrel with, thrown along `direction`
function ShotEffects.muzzle(style, position: Vector3, direction: Vector3)
	if not (style and style.muzzle) or not nearCamera(position) then
		return
	end
	play(style.muzzle, frameAlong(position, direction))
	flashLight(BURSTS[style.muzzle], position + direction.Unit * 1.5)
end

--[=[
	The burst where a shot of `style` lands at `position`, having come in
	along `direction`: thrown back off what it hit, and a little up. Coloured
	by its tower's `level`, for a style that is.
]=]
function ShotEffects.hit(style, position: Vector3, direction: Vector3, level: number?)
	if not (style and style.hit) or not nearCamera(position) then
		return
	end
	local back = if direction.Magnitude > 1e-3 then -direction.Unit else Vector3.yAxis
	local tint = if style.colors then colorOf(style, level) else nil
	play(style.hit, frameAlong(position + back * 0.1, back + Vector3.yAxis * 0.35), tint)
	flashLight(BURSTS[style.hit], position + back * 0.6, tint)
end

return ShotEffects
