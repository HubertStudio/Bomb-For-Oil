--!nonstrict

--[=[
	What a bullet does where it hits a zombie: a hit, not a wound. Nothing wet
	-- no blood, nothing that could pass for it (the age rating) -- just the
	shot landing hard:

	  The flash   a hot white star where it struck, popping out and gone in
	              a blink, over a round glow, and a quick warm light thrown
	              on whatever is round it
	  The sparks  a spray of short, thin, hot streaks thrown back off it,
	              slowing as they go and cooling orange as they die
	  The dust    a faint puff knocked off it, drifting out and gone

	All over in about a third of a second, the flash in under a tenth. The
	same warm white as the tracer that brought it (laserBeamEffect).

	Built here from Roblox's own particle textures, nothing from the place:
	one small set of emitters on an attachment, cloned into the Terrain for
	each hit, laid with its up along the hit's normal, emitted once, and gone
	when the last of it is. Everything is pushed a little toward the camera
	(ZOffset), so the half of the flash that would be inside the zombie is not
	lost in it.

	In slow motion it goes as slowly as the world: its particles slowed with
	every other (tutorialSlowMotion), its light faded and its emitters kept
	on the world's clock (worldClock), so none of it is cut off part way.
]=]

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local worldClock = shared("worldClock")

local STAR_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local GLOW_TEXTURE = "rbxasset://textures/particles/explosion01_implosion_main.dds"
local DUST_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"

-- THE FLASH. A star FLASH_SIZE studs across at its biggest, a quarter of the
-- way through FLASH_TIME, from FLASH_START, then shrinking to nothing; over a
-- glow GLOW_SIZE studs across, swelling to GLOW_GROW as it fades over
-- GLOW_TIME. FLASH_BRIGHTNESS and GLOW_BRIGHTNESS over 1 burn to white.
local FLASH_START = 0.8
local FLASH_SIZE = 1.2
local FLASH_TIME = 0.09
local FLASH_BRIGHTNESS = 2.5
local FLASH_COLOR = Color3.fromRGB(255, 248, 232)
local GLOW_SIZE = 1.8
local GLOW_GROW = 2.4
local GLOW_TIME = 0.08
local GLOW_BRIGHTNESS = 1.2
local GLOW_COLOR = Color3.fromRGB(255, 222, 160)

-- The light it throws: LIGHT_BRIGHTNESS, LIGHT_RANGE studs, gone over LIGHT_TIME
local LIGHT_BRIGHTNESS = 1.5
local LIGHT_RANGE = 5
local LIGHT_TIME = 0.08
local LIGHT_COLOR = Color3.fromRGB(255, 214, 150)

-- THE SPARKS. SPARKS of them, thrown off at SPARK_SPEED studs a second up to
-- SPARK_SPREAD degrees either side of straight back off the zombie, losing
-- half their speed every 1/SPARK_DRAG of a second and falling a little
-- (SPARK_FALL), each lasting SPARK_LIFE seconds. SPARK_SIZE studs, then
-- shrinking to SPARK_END; stretched along their way SPARK_STRETCH (Squash)
-- and less so as they slow. Hot white cooling to orange.
local SPARKS = 6
local SPARK_SPEED = NumberRange.new(10, 20)
local SPARK_SPREAD = 55
local SPARK_DRAG = 7
local SPARK_FALL = 25
local SPARK_LIFE = NumberRange.new(0.12, 0.24)
local SPARK_SIZE = 0.45
local SPARK_END = 0.15
local SPARK_STRETCH = 2.6
local SPARK_STRETCH_END = 1
local SPARK_BRIGHTNESS = 2
local SPARK_HOT = Color3.fromRGB(255, 242, 205)
local SPARK_WARM = Color3.fromRGB(255, 196, 96)
local SPARK_COOL = Color3.fromRGB(255, 124, 44)

-- THE DUST. DUSTS puffs, DUST_SIZE studs across growing to DUST_GROW, drifting
-- out at DUST_SPEED, DUST see-through at first and fading over DUST_LIFE. Lit
-- by the world, not glowing: grey in the dark.
local DUSTS = 2
local DUST_SIZE = 0.7
local DUST_GROW = 2.2
local DUST_SPEED = NumberRange.new(2, 4)
local DUST_LIFE = NumberRange.new(0.35, 0.5)
local DUST = 0.45
local DUST_COLOR = Color3.fromRGB(215, 205, 190)

-- How long a hit's emitters are kept: past the longest of its particles
local CLEANUP_AFTER = 0.6

local function sequence(points: { { number } }): NumberSequence
	local keypoints = {}
	for _, point in points do
		table.insert(keypoints, NumberSequenceKeypoint.new(point[1], point[2]))
	end
	return NumberSequence.new(keypoints)
end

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

local template = Instance.new("Attachment")
template.Name = "ZombieHit"

emitter("Flash", {
	Texture = STAR_TEXTURE,
	Lifetime = NumberRange.new(FLASH_TIME),
	Size = sequence({ { 0, FLASH_START }, { 0.25, FLASH_SIZE }, { 1, 0 } }),
	Transparency = sequence({ { 0, 0 }, { 0.6, 0.1 }, { 1, 1 } }),
	Color = ColorSequence.new(FLASH_COLOR),
	Brightness = FLASH_BRIGHTNESS,
	Rotation = NumberRange.new(0, 360),
	ZOffset = 1,
}).Parent = template

emitter("Glow", {
	Texture = GLOW_TEXTURE,
	Lifetime = NumberRange.new(GLOW_TIME),
	Size = sequence({ { 0, GLOW_SIZE }, { 1, GLOW_GROW } }),
	Transparency = sequence({ { 0, 0.15 }, { 1, 1 } }),
	Color = ColorSequence.new(GLOW_COLOR),
	Brightness = GLOW_BRIGHTNESS,
	ZOffset = 0.9,
}).Parent = template

emitter("Sparks", {
	Texture = GLOW_TEXTURE,
	Lifetime = SPARK_LIFE,
	Speed = SPARK_SPEED,
	SpreadAngle = Vector2.new(SPARK_SPREAD, SPARK_SPREAD),
	Drag = SPARK_DRAG,
	Acceleration = Vector3.new(0, -SPARK_FALL, 0),
	Orientation = Enum.ParticleOrientation.VelocityParallel,
	Size = sequence({ { 0, SPARK_SIZE }, { 1, SPARK_END } }),
	Squash = sequence({ { 0, SPARK_STRETCH }, { 1, SPARK_STRETCH_END } }),
	Transparency = sequence({ { 0, 0 }, { 0.7, 0.1 }, { 1, 1 } }),
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, SPARK_HOT),
		ColorSequenceKeypoint.new(0.45, SPARK_WARM),
		ColorSequenceKeypoint.new(1, SPARK_COOL),
	}),
	Brightness = SPARK_BRIGHTNESS,
	ZOffset = 0.6,
}).Parent = template

emitter("Dust", {
	Texture = DUST_TEXTURE,
	Lifetime = DUST_LIFE,
	Speed = DUST_SPEED,
	SpreadAngle = Vector2.new(40, 40),
	Drag = 3,
	Size = sequence({ { 0, DUST_SIZE }, { 1, DUST_GROW } }),
	Transparency = sequence({ { 0, DUST }, { 1, 1 } }),
	Color = ColorSequence.new(DUST_COLOR),
	LightEmission = 0,
	LightInfluence = 1,
	Rotation = NumberRange.new(0, 360),
	RotSpeed = NumberRange.new(-60, 60),
	ZOffset = 0.4,
}).Parent = template

local COUNTS = {
	Flash = 1,
	Glow = 1,
	Sparks = SPARKS,
	Dust = DUSTS,
}

-- One light for every hit, moved to the latest and lit again: hits come too
-- fast for each to want its own
local light: PointLight
local lightAttachment: Attachment
local lightTween: Tween?

local function flashLight(at: Vector3)
	if not lightAttachment or not lightAttachment.Parent then
		lightAttachment = Instance.new("Attachment")
		lightAttachment.Name = "ZombieHitLight"
		light = Instance.new("PointLight")
		light.Color = LIGHT_COLOR
		light.Range = LIGHT_RANGE
		light.Shadows = false
		light.Brightness = 0
		light.Parent = lightAttachment
		lightAttachment.Parent = Workspace.Terrain
	end

	if lightTween then
		lightTween:Cancel()
	end
	lightAttachment.Position = at
	light.Brightness = LIGHT_BRIGHTNESS
	local fade = TweenInfo.new(LIGHT_TIME / worldClock.scale(), Enum.EasingStyle.Quad)
	lightTween = TweenService:Create(light, fade, { Brightness = 0 })
	lightTween:Play()
end

local function zombieHitEffect(position: Vector3, normal: Vector3)
	local up = if normal.Magnitude > 1e-3 then normal.Unit else Vector3.yAxis
	local right = up:Cross(Vector3.yAxis)
	if right.Magnitude < 1e-3 then
		right = up:Cross(Vector3.xAxis)
	end
	right = right.Unit

	local hit = template:Clone()
	-- The Terrain sits at the origin, so its attachments' CFrames are the world's
	hit.CFrame = CFrame.fromMatrix(position + up * 0.05, right, up)
	hit.Parent = Workspace.Terrain

	for name, count in COUNTS do
		hit[name]:Emit(count)
	end
	flashLight(position + up * 0.5)

	worldClock.delay(CLEANUP_AFTER, function()
		hit:Destroy()
	end)
end

return zombieHitEffect
