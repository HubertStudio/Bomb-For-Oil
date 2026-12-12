--!nonstrict

--[=[
	A gun going off, at its muzzle: a blink of fire, over in about three
	frames, and a wisp of smoke after.

	  The star    a hot white starburst right at the muzzle, popping out and
	              gone, over a soft warm glow
	  The flames  a short jet of fire out along the shot, thinning and going
	              orange as it dies -- what a shot looks like side-on
	  The flares  a few small tongues of fire flicking off round it
	  The light   a quick warm light on the gun, the hands and round about
	  The smoke   a faint grey wisp left hanging in the air, drifting up

	The same warm white as the tracer that flies out of it (laserBeamEffect).
	Built here from Roblox's own particle textures, nothing from the place --
	the gun's own FlashEmitter is no longer used.

	Kept on the gun: an attachment of its own beside the muzzle, made the first
	time that muzzle fires and kept for the next, laid along the shot each time
	-- from the muzzle to `aimAt` -- with the fire locked to the gun, so it
	stays on the muzzle while the gun moves. The smoke is let go into the air.

	The sizes are in studs for a gun in the world: the one in the character's
	hands. A first-person gun is a model right in front of the camera, far
	nearer than any gun in the world, so for it the flash is sized by how far
	the muzzle is from the camera instead: as big as a gun FIRST_PERSON_AS_IF
	studs away would show it, whichever gun it is.
]=]

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local STAR_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local GLOW_TEXTURE = "rbxasset://textures/particles/explosion01_implosion_main.dds"
local SMOKE_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"

-- The first-person flash: the size a gun this many studs away would show it at
local FIRST_PERSON_AS_IF = 7

-- THE STAR: STAR_START studs across, out to STAR_SIZE a fifth of the way
-- through STAR_TIME, then shrinking to nothing. Over a glow GLOW_SIZE studs
-- across, swelling a third as it fades over GLOW_TIME. Brightness over 1
-- burns to white.
local STAR_START = 0.4
local STAR_SIZE = 0.75
local STAR_TIME = 0.05
local STAR_BRIGHTNESS = 2
local STAR_COLOR = Color3.fromRGB(255, 244, 214)
local STAR_FADE_COLOR = Color3.fromRGB(255, 214, 140)
local GLOW_SIZE = 1.1
local GLOW_TIME = 0.06
local GLOW_BRIGHTNESS = 1.2
local GLOW_COLOR = Color3.fromRGB(255, 200, 110)

-- THE FLAMES: FLAMES streaks out along the shot, up to FLAME_SPREAD degrees
-- off it, at FLAME_SPEED studs a second, losing half their speed every
-- 1/FLAME_DRAG of a second, each lasting FLAME_LIFE. FLAME_SIZE studs,
-- stretched FLAME_STRETCH along their way (Squash) and thinning as they die.
local FLAMES = 3
local FLAME_SPREAD = 6
local FLAME_SPEED = { 20, 32 }
local FLAME_DRAG = 12
local FLAME_LIFE = NumberRange.new(0.04, 0.06)
local FLAME_SIZE = 0.6
local FLAME_STRETCH = 3
local FLAME_BRIGHTNESS = 2.5
local FLAME_HOT = Color3.fromRGB(255, 246, 215)
local FLAME_WARM = Color3.fromRGB(255, 200, 100)
local FLAME_COOL = Color3.fromRGB(255, 140, 50)

-- THE FLARES: FLARES little tongues of fire, up to FLARE_SPREAD degrees off
-- the shot, at FLARE_SPEED, lasting FLARE_LIFE
local FLARES = 4
local FLARE_SPREAD = 80
local FLARE_SPEED = { 8, 13 }
local FLARE_DRAG = 14
local FLARE_LIFE = NumberRange.new(0.03, 0.045)
local FLARE_SIZE = 0.38
local FLARE_BRIGHTNESS = 2.2
local FLARE_COLOR = Color3.fromRGB(255, 236, 190)
local FLARE_FADE_COLOR = Color3.fromRGB(255, 150, 60)

-- THE LIGHT: LIGHT_BRIGHTNESS, LIGHT_RANGE studs (for a first-person gun as
-- much as any: it lights the world round the player), gone over LIGHT_TIME
local LIGHT_BRIGHTNESS = 2
local LIGHT_RANGE = 8
local LIGHT_TIME = 0.06
local LIGHT_COLOR = Color3.fromRGB(255, 205, 130)

-- THE SMOKE: SMOKES wisps, SMOKE_SIZE studs across growing to SMOKE_GROW,
-- drifting out at SMOKE_SPEED and up, SMOKE see-through at first and fading
-- over SMOKE_LIFE. Lit by the world, not glowing.
local SMOKES = 1
local SMOKE_SIZE = 0.4
local SMOKE_GROW = 1.6
local SMOKE_SPEED = { 1.5, 3 }
local SMOKE_RISE = 1.5
local SMOKE_LIFE = NumberRange.new(0.5, 0.7)
local SMOKE = 0.6
local SMOKE_COLOR = Color3.fromRGB(200, 200, 200)

-- A flash already sized for one muzzle is sized again once it is this far off
-- the size it needs: a first-person gun's distance from the camera changes as
-- it comes up to the eye and back
local RESIZE_BY = 0.1

local function sequence(points: { { number } }, scale: number): NumberSequence
	local keypoints = {}
	for _, point in points do
		table.insert(keypoints, NumberSequenceKeypoint.new(point[1], point[2] * scale))
	end
	return NumberSequence.new(keypoints)
end

local function colors(points: { { any } }): ColorSequence
	local keypoints = {}
	for _, point in points do
		table.insert(keypoints, ColorSequenceKeypoint.new(point[1], point[2]))
	end
	return ColorSequence.new(keypoints)
end

--[=[
	Each emitter: what it always is (`fixed`), and what is in studs and so
	scaled with the flash (`sized`) -- its Size, Speed, rise and ZOffset.
]=]
local EMITTERS = {
	Star = {
		count = 1,
		fixed = {
			Texture = STAR_TEXTURE,
			Lifetime = NumberRange.new(STAR_TIME),
			Transparency = NumberSequence.new(0, 0.6),
			Color = ColorSequence.new(STAR_COLOR, STAR_FADE_COLOR),
			Brightness = STAR_BRIGHTNESS,
			Rotation = NumberRange.new(0, 360),
		},
		size = { { 0, STAR_START }, { 0.2, STAR_SIZE }, { 1, 0 } },
		zOffset = 0.25,
	},
	Glow = {
		count = 1,
		fixed = {
			Texture = GLOW_TEXTURE,
			Lifetime = NumberRange.new(GLOW_TIME),
			Transparency = NumberSequence.new(0.35, 1),
			Color = ColorSequence.new(GLOW_COLOR),
			Brightness = GLOW_BRIGHTNESS,
		},
		size = { { 0, GLOW_SIZE }, { 1, GLOW_SIZE * 1.3 } },
		zOffset = 0.2,
	},
	Flames = {
		count = FLAMES,
		fixed = {
			Texture = GLOW_TEXTURE,
			Lifetime = FLAME_LIFE,
			SpreadAngle = Vector2.new(FLAME_SPREAD, FLAME_SPREAD),
			Drag = FLAME_DRAG,
			Orientation = Enum.ParticleOrientation.VelocityParallel,
			Squash = NumberSequence.new(FLAME_STRETCH, 1.4),
			Transparency = sequence({ { 0, 0 }, { 0.6, 0.15 }, { 1, 1 } }, 1),
			Color = colors({ { 0, FLAME_HOT }, { 0.5, FLAME_WARM }, { 1, FLAME_COOL } }),
			Brightness = FLAME_BRIGHTNESS,
		},
		size = { { 0, FLAME_SIZE }, { 1, FLAME_SIZE * 0.4 } },
		speed = FLAME_SPEED,
		zOffset = 0.15,
	},
	Flares = {
		count = FLARES,
		fixed = {
			Texture = GLOW_TEXTURE,
			Lifetime = FLARE_LIFE,
			SpreadAngle = Vector2.new(FLARE_SPREAD, FLARE_SPREAD),
			Drag = FLARE_DRAG,
			Orientation = Enum.ParticleOrientation.VelocityParallel,
			Squash = NumberSequence.new(2.2, 1.2),
			Transparency = NumberSequence.new(0, 1),
			Color = ColorSequence.new(FLARE_COLOR, FLARE_FADE_COLOR),
			Brightness = FLARE_BRIGHTNESS,
		},
		size = { { 0, FLARE_SIZE }, { 1, FLARE_SIZE * 0.4 } },
		speed = FLARE_SPEED,
		zOffset = 0.15,
	},
	Smoke = {
		count = SMOKES,
		fixed = {
			Texture = SMOKE_TEXTURE,
			Lifetime = SMOKE_LIFE,
			SpreadAngle = Vector2.new(15, 15),
			Drag = 4,
			Transparency = NumberSequence.new(SMOKE, 1),
			Color = ColorSequence.new(SMOKE_COLOR),
			LightEmission = 0,
			LightInfluence = 1,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-40, 40),
			-- Left hanging in the air, not carried along with the gun
			LockedToPart = false,
		},
		size = { { 0, SMOKE_SIZE }, { 1, SMOKE_GROW } },
		speed = SMOKE_SPEED,
		rise = SMOKE_RISE,
		zOffset = 0,
	},
}

type Flash = {
	attachment: Attachment,
	emitters: { [string]: ParticleEmitter },
	light: PointLight,
	scale: number,
	tween: Tween?,
}

-- Every muzzle's flash, by the muzzle; let go of with the gun
local flashes: { [Attachment]: Flash } = setmetatable({}, { __mode = "k" }) :: any

local function resize(flash: Flash, scale: number)
	flash.scale = scale
	for name, spec in EMITTERS do
		local emitter = flash.emitters[name]
		emitter.Size = sequence(spec.size, scale)
		emitter.ZOffset = spec.zOffset * scale
		if spec.speed then
			emitter.Speed = NumberRange.new(spec.speed[1] * scale, spec.speed[2] * scale)
		end
		if spec.rise then
			emitter.Acceleration = Vector3.new(0, spec.rise * scale, 0)
		end
	end
end

local function build(part: BasePart, scale: number): Flash
	local attachment = Instance.new("Attachment")
	attachment.Name = "MuzzleFlash"
	-- Not carried into copies of the gun (the hotbar's model of it)
	attachment.Archivable = false

	local emitters = {}
	for name, spec in EMITTERS do
		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = name
		emitter.Enabled = false
		emitter.Rate = 0
		emitter.LockedToPart = true
		emitter.EmissionDirection = Enum.NormalId.Top
		emitter.Speed = NumberRange.new(0)
		emitter.LightEmission = 1
		emitter.LightInfluence = 0
		for key, value in spec.fixed do
			emitter[key] = value
		end
		emitter.Parent = attachment
		emitters[name] = emitter
	end

	local light = Instance.new("PointLight")
	light.Color = LIGHT_COLOR
	light.Range = LIGHT_RANGE
	light.Shadows = false
	light.Brightness = 0
	light.Parent = attachment

	attachment.Parent = part

	local flash: Flash = {
		attachment = attachment,
		emitters = emitters,
		light = light,
		scale = scale,
		tween = nil,
	}
	resize(flash, scale)
	return flash
end

--[=[
	Fires `muzzle`'s flash, toward `aimAt` -- where the shot went. `firstPerson`
	for the gun in front of the camera (ViewModelController).
]=]
local function muzzleFlash(muzzle: Attachment, aimAt: Vector3?, firstPerson: boolean?)
	local part = muzzle.Parent
	if not (part and part:IsA("BasePart")) then
		return
	end

	local from = muzzle.WorldPosition
	local camera = Workspace.CurrentCamera

	local scale = 1
	if firstPerson and camera then
		scale = math.max((from - camera.CFrame.Position).Magnitude / FIRST_PERSON_AS_IF, 0.05)
	end

	local flash = flashes[muzzle]
	if not flash or flash.attachment.Parent ~= part then
		if flash then
			flash.attachment:Destroy()
		end
		flash = build(part, scale)
		flashes[muzzle] = flash
	elseif math.abs(scale / flash.scale - 1) > RESIZE_BY then
		resize(flash, scale)
	end

	-- Laid along the shot: up from the muzzle toward where it went
	local direction = if aimAt then aimAt - from else Vector3.zero
	if direction.Magnitude < 0.5 then
		direction = if firstPerson and camera then camera.CFrame.LookVector else muzzle.WorldCFrame.LookVector
	end
	local up = direction.Unit
	local right = up:Cross(Vector3.yAxis)
	if right.Magnitude < 1e-3 then
		right = up:Cross(Vector3.xAxis)
	end
	flash.attachment.WorldCFrame = CFrame.fromMatrix(from, right.Unit, up)

	for name, spec in EMITTERS do
		flash.emitters[name]:Emit(spec.count)
	end

	if flash.tween then
		flash.tween:Cancel()
	end
	flash.light.Brightness = LIGHT_BRIGHTNESS
	flash.tween = TweenService:Create(flash.light, TweenInfo.new(LIGHT_TIME, Enum.EasingStyle.Quad), { Brightness = 0 })
	flash.tween:Play()
end

return muzzleFlash
