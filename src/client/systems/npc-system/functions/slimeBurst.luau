--!nonstrict

--[=[
	Bulibasha bursting as it dies. Sick and swollen with poison, it goes the
	way one of its own boils would: it bloats, pops, and splashes the ground
	round it with slime.

	  1. Swelling    it bloats -- the whole body growing by SWELL, slowly and
	                 then fast -- shaking harder the bigger it gets, and
	                 flushing the sickly pale green of its boils
	  2. The pop     its skin gives: a film of slime blown out and gone in a
	                 blink, a sickly flash on everything round it, and out it
	                 all comes at once -- blobs of slime flung every way,
	                 stretched long by their speed, the biggest still strung
	                 back to it by strands that thin and snap; its boils, its
	                 own, torn off and thrown; shreds of its shirt fluttering
	                 down; a spray of droplets and a cloud of sickly gas
	  3. The splash  each blob slaps onto whatever ground it comes down on and
	                 spreads out flat, overshooting and settling back like
	                 jelly; a puddle swells out where it stood
	  4. The ooze    the puddle sits there bubbling -- blisters rising in it
	                 now and then and popping with a spit of droplets -- a haze
	                 creeps up off it, and it glows, faintly, in the dark
	  5. Gone        it all sinks into the ground and fades away

	Client only. The model is this one's from the moment it is handed over:
	what is left of it goes at the pop.
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Profiler = shared("Profiler")
local Spr = shared("Spr")

-- 1. SWELLING, over SWELL_TIME: the whole body growing by SWELL of its size,
-- slowly and then fast, shaking up to SHAKE studs -- a buzz, SHAKE_RATE
-- radians a second -- the bigger it gets, and flushing FLUSH_COLOR, the pale
-- green of its boils, to FLUSH see-through
local SWELL_TIME = 0.14
local SWELL = 0.18
local SHAKE = 0.1
local SHAKE_RATE = 75
local FLUSH_COLOR = Color3.fromRGB(176, 214, 112)
local FLUSH = 0.35

-- 2. THE POP. Its skin: a film of slime the size of its belly, blown out to
-- SKIN_GROW of that and gone over SKIN_TIME, from SKIN see-through
local SKIN_TIME = 0.13
local SKIN_GROW = 1.35
local SKIN = 0.3
-- The flash: sickly green light thrown on everything within FLASH_RANGE
-- studs, gone over FLASH_TIME
local FLASH_COLOR = Color3.fromRGB(150, 220, 80)
local FLASH_BRIGHTNESS = 3
local FLASH_RANGE = 20
local FLASH_TIME = 0.5

-- The slime, in these colours by how often each comes up -- the model's own,
-- gone wet: slime, its skin, its boils, and pus. SHINE of the sky caught in it.
local SLIMES = {
	{ color = Color3.fromRGB(74, 125, 46), weight = 11 },
	{ color = Color3.fromRGB(36, 84, 30), weight = 5 },
	{ color = Color3.fromRGB(143, 178, 90), weight = 3 },
	{ color = Color3.fromRGB(178, 172, 80), weight = 1 },
}
local SLIME = SLIMES[1].color
local SLIME_DARK = SLIMES[2].color
local SLIME_PALE = SLIMES[3].color
local SHINE = 0.12

-- BLOBS blobs of it, BLOB_SIZE studs across, flung from all over its body at
-- BLOB_SPEED studs a second -- the biggest BLOB_HEAVY slower -- BLOB_RISE
-- degrees up off flat. Pulled down by GRAVITY and slowed a little by DRAG,
-- they come down about 3 to 9 studs out: within its blast (its Range, 10).
-- In the air each is stretched along its way, STRETCH longer a stud a second
-- of its speed, up to STRETCH_MAX times, and thinned to keep its size -- and
-- wobbles like jelly, BLOB_WOBBLE of its size longer and thinner by turns,
-- BLOB_WOBBLE_RATE radians a second
local BLOBS = 16
local BLOB_SIZE = { 0.5, 1.5 }
local BLOB_SPEED = { 10, 24 }
local BLOB_HEAVY = 0.3
local BLOB_RISE = { 15, 70 }
local GRAVITY = 75
local DRAG = 0.6
local STRETCH = 0.04
local STRETCH_MAX = 2.4
local BLOB_WOBBLE = 0.15
local BLOB_WOBBLE_RATE = 20
-- In the air this long after the pop, it went off an edge: it is let go of
local MAX_FLIGHT = 1.4

-- The STRANDS biggest blobs trail a strand of slime from where they tore off
-- it, its far end dragged along behind (STRAND_FOLLOW of the way a second):
-- STRAND_WIDTH of the blob across at the blob, thinning as it stretches --
-- down to STRAND_THINNEST of that -- and snapping STRAND_SNAP studs long, or
-- as the blob lands, with a spit of STRAND_SPIT droplets where it breaks
local STRANDS = 5
local STRAND_WIDTH = 0.55
local STRAND_THINNEST = 0.15
local STRAND_FOLLOW = 5
local STRAND_SNAP = { 3, 5 }
local STRAND_SPIT = 2

-- Its boils -- the model's own, the green lumps on it -- torn off and thrown,
-- BOIL_OUT studs a second out from its middle and BOIL_UP up, tumbling at
-- BOIL_SPIN radians a second; each bursts where it lands, into a splat as for
-- a blob BOIL_SPLAT times its size. A boil is a lump on it no more than
-- BOIL_MAX studs across, and green.
local BOIL_OUT = { 8, 15 }
local BOIL_UP = { 6, 13 }
local BOIL_SPIN = { 6, 14 }
local BOIL_SPLAT = 0.6
local BOIL_MAX = 2.5

-- SHREDS shreds of its shirt, SHRED_SIZE studs, thrown up at SHRED_UP studs
-- a second and out at SHRED_OUT, then fluttering down -- caught by the air
-- (SHRED_DRAG), falling at SHRED_GRAVITY, swaying SHRED_SWAY studs a second
-- either way at SHRED_SWAY_RATE radians a second, tumbling at SHRED_SPIN --
-- to land flat over SHRED_LAY seconds. The shirt's own colour, or SHIRT_COLOR
-- with none found.
local SHREDS = 3
local SHRED_SIZE = { 0.6, 1.1 }
local SHRED_UP = { 11, 17 }
local SHRED_OUT = { 3, 7 }
local SHRED_DRAG = 2.4
local SHRED_GRAVITY = 40
local SHRED_SWAY = 4
local SHRED_SWAY_RATE = 9
local SHRED_SPIN = { 5, 11 }
local SHRED_LAY = 0.12
local SHIRT_NAME = "Camasa"
local SHIRT_COLOR = Color3.fromRGB(108, 50, 21)

-- The spray: DROPLETS droplets flung up and out of its body, stretched along
-- their way. The spit, wherever something splashes or pops, is the same
-- droplets, slower and fewer.
local DROPLETS = 40
local DROPLET_TEXTURE = "rbxasset://textures/particles/explosion01_implosion_main.dds"

-- The gas: GAS_PUFFS puffs of sickly GAS_COLOR billowing out of it at
-- GAS_SPEED, GAS_SIZE studs across at their biggest, and hanging low, rising
-- only GAS_LIFT studs a second a second; then a haze creeping up off the
-- puddle, from HAZE_FROM after the pop for as long as it oozes, HAZE_RATE
-- puffs a second
local GAS_PUFFS = 9
local GAS_SIZE = 9
local GAS_SPEED = NumberRange.new(2, 5)
local GAS_LIFT = 0.6
local GAS_LIFE = NumberRange.new(1.6, 2.6)
local HAZE_RATE = 2.5
local HAZE_FROM = 0.35
local HAZE_LIFE = NumberRange.new(2, 3)
local GAS_COLOR = Color3.fromRGB(132, 154, 74)
local GAS_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"

-- 3. THE SPLASH. A blob coming down spreads to SPLAT_SPREAD times its size
-- across -- SPLAT_SKID times longer the way it was going -- and settles to
-- SPLAT_HEIGHT of it high, from a squashed ball (SPLAT_SETTLE_RATE a second);
-- overshooting and settling back like jelly, JELLY_RATE radians a second,
-- dying away at JELLY_DAMP, still after SPLAT_SETTLE seconds. One SPLAT_SPIT
-- studs across or more spits SPIT droplets as it hits.
local SPLAT_SPREAD = { 2, 2.7 }
local SPLAT_SKID = 1.3
local SPLAT_HEIGHT = 0.4
-- And one DOLLOP_FROM studs across or more keeps a dollop of itself heaped on
-- its splat, DOLLOP_WIDE of it across and DOLLOP_HIGH of it high -- thick and
-- gloopy, not a coat of paint -- carried DOLLOP_AHEAD of the splat's length
-- on the way it was going
local DOLLOP_FROM = 0.8
local DOLLOP_WIDE = 0.5
local DOLLOP_HIGH = 2
local DOLLOP_AHEAD = 0.18
local SPLAT_SETTLE_RATE = 16
local SPLAT_SETTLE = 0.5
local JELLY_RATE = 26
local JELLY_DAMP = 11
local SPLAT_SPIT = 1.1
local SPIT = 3
-- How much of a splat stands above the ground: its middle SINK_IN of its
-- height up, the rest of it under
local SINK_IN = 0.25

-- The puddle where it stood: PUDDLE studs across and PUDDLE_HEIGHT high, a
-- smaller, paler pool on top of it, and LOBES more round it, LOBE_SIZE studs
-- across, LOBE_OUT studs out -- swelling out from PUDDLE_FROM after the pop,
-- over PUDDLE_GROW, a little past its size and back (PUDDLE_PUNCH)
local PUDDLE = 5.2
local PUDDLE_HEIGHT = 0.5
local LOBES = 4
local LOBE_SIZE = { 1.8, 3 }
local LOBE_OUT = { 1.8, 3 }
local PUDDLE_FROM = 0.04
local PUDDLE_GROW = 0.4
local PUDDLE_PUNCH = 1.2
-- Its glow in the dark: a faint toxic light, POOL_GLOW_RANGE studs, up as the
-- puddle spreads and out as it sinks away
local POOL_GLOW_BRIGHTNESS = 0.6
local POOL_GLOW_RANGE = 9

-- 4. THE OOZE, until OOZE seconds after the pop: BUBBLES blisters rising in
-- the puddle at random, within BUBBLE_REACH studs of its middle, each
-- BUBBLE_SIZE across: BUBBLE_RISE seconds coming up, held BUBBLE_HOLD seconds
-- wobbling (BUBBLE_WOBBLE of its size, BUBBLE_WOBBLE_RATE radians a second),
-- then popping over BUBBLE_POP with a spit of BUBBLE_SPIT droplets
local OOZE = 3.3
local BUBBLES = 7
local BUBBLE_REACH = 2.2
local BUBBLE_SIZE = { 0.35, 0.75 }
local BUBBLE_RISE = 0.28
local BUBBLE_HOLD = { 0.15, 0.45 }
local BUBBLE_POP = 0.06
local BUBBLE_WOBBLE = 0.07
local BUBBLE_WOBBLE_RATE = 11
local BUBBLE_SPIT = 3
local BUBBLE_SHINE = 0.25

-- 5. GONE: over SINK_TIME it all sinks into the ground -- down to nothing
-- high, SINK_SPREAD narrower -- and fades, in FADE_STEPS steps
local SINK_TIME = 0.9
local SINK_SPREAD = 0.35
local FADE_STEPS = 8

-- What keeps it cheap. Past FULL_LIMIT bursting at once the next ones are
-- lighter -- LIGHT_BLOBS blobs, one lobe, no flush, strands, shreds or
-- bubbles, half the spray and the gas, the ooze over at LIGHT_OOZE -- and
-- past LIGHT_LIMIT it simply goes. So does one further off than VIEW_FAR
-- studs, or off the screen past VIEW_NEAR.
local FULL_LIMIT = 3
local LIGHT_LIMIT = 8
local LIGHT_BLOBS = 7
local LIGHT_LOBES = 1
local LIGHT_OOZE = 1.6
local VIEW_FAR = 260
local VIEW_NEAR = 90

-- The ground under something coming down is looked for once, as it comes
-- within GROUND_LOOK studs of where it stood, down to GROUND_REACH under that
local GROUND_LOOK = 3
local GROUND_REACH = 12
-- Steps of the flight at most this long, and no more than MAX_FRAME seconds
-- of them in a frame
local MAX_STEP = 1 / 60
local MAX_FRAME = 0.1

local FOLDER_NAME = "SlimeBursts"
-- NPCSystem's: every zombie, not ground
local MOB_FOLDER_NAME = "Zombies"
-- DamageHighlight's: the hit's flash, put out for the flush
local DAMAGE_HIGHLIGHT_NAME = "DamageHighlight"

-- What it is made of, not lumps on it: never taken for a boil
local BODY_PARTS = {
	Torso = true,
	Camasa = true,
	Head = true,
	face = true,
	["Left Arm"] = true,
	["Right Arm"] = true,
	["Left Leg"] = true,
	["Right Leg"] = true,
}

local UP = Vector3.yAxis

local random = Random.new()

-- How many are bursting right now
local live = 0

local totalWeight = 0
for _, slime in SLIMES do
	totalWeight += slime.weight
end

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.RespectCanCollide = true
groundParams.IgnoreWater = true

local function getFolder(): Folder
	local folder = workspace:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = workspace
	end
	return folder
end

-- The ground looked for through every burst, every zombie and every player
local function refreshGroundIgnore()
	local ignore = { getFolder() }
	local zombies = workspace:FindFirstChild(MOB_FOLDER_NAME)
	if zombies then
		table.insert(ignore, zombies)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	groundParams.FilterDescendantsInstances = ignore
end

-- The ground under `point`, looked for from over it down to GROUND_REACH under
-- `floorY`: how high it is and which way it faces, or nil with none there
local function groundAt(point: Vector3, floorY: number): (number?, Vector3?)
	local top = math.max(point.Y, floorY) + 3
	local hit = workspace:Raycast(Vector3.new(point.X, top, point.Z), -UP * (top - floorY + GROUND_REACH), groundParams)
	if hit then
		return hit.Position.Y, hit.Normal
	end
	return nil, nil
end

local function between(range: { number }): number
	return random:NextNumber(range[1], range[2])
end

-- Any way at all across the ground
local function anyWay(): Vector3
	local angle = random:NextNumber(0, 2 * math.pi)
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

-- One of SLIMES, by how often each comes up
local function anySlime(): Color3
	local roll = random:NextNumber(0, totalWeight)
	for _, slime in SLIMES do
		roll -= slime.weight
		if roll <= 0 then
			return slime.color
		end
	end
	return SLIME
end

local function easeOut(x: number): number
	x = math.clamp(x, 0, 1)
	local rest = 1 - x
	return 1 - rest * rest * rest
end

-- Starts at full speed and goes a little past 1 before settling on it (k sets
-- how far; 0 is a plain ease-out), as BaseRenderer's punch
local function punch(x: number, k: number): number
	x = math.clamp(x, 0, 1)
	local d = x - 1
	return 1 + (k + 1) * d * d * d + k * d * d
end

-- 0 at the start, out past 1 and back, settling on it like jelly
local function jelly(t: number): number
	return 1 - math.exp(-JELLY_DAMP * t) * math.cos(JELLY_RATE * t)
end

-- Lying on ground facing `normal` at `at`, its length along `heading` -- any
-- way across it with none
local function onGround(at: Vector3, normal: Vector3, heading: Vector3?): CFrame
	local along = heading or anyWay()
	along -= normal * along:Dot(normal)
	if along.Magnitude < 1e-3 then
		along = normal:Cross(Vector3.xAxis)
		if along.Magnitude < 1e-3 then
			along = normal:Cross(Vector3.zAxis)
		end
	end
	return CFrame.lookAt(at, at + along.Unit, normal)
end

-- Looking along `way` from `at`
local function along(at: Vector3, way: Vector3): CFrame
	if math.abs(way.Y) > 0.999 then
		return CFrame.lookAt(at, at + way, Vector3.xAxis)
	end
	return CFrame.lookAt(at, at + way)
end

-- Anchored, out of every query and collision, casting no shadow
local function newPart(parent: Instance): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Massless = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- A blob of slime: a ball on a part a stud each way, its size its mesh's --
-- stretched and squashed as it goes without the part changing size. Out of
-- sight until it is given one.
local function newBlob(color: Color3, parent: Instance): (Part, SpecialMesh)
	local part = newPart(parent)
	part.Size = Vector3.one
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.Reflectance = SHINE
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Scale = Vector3.one * 0.01
	mesh.Parent = part
	return part, mesh
end

-- Droplets of slime: `speed` studs a second up and out, stretched along their way
local function dropletEmitter(speed: NumberRange, life: NumberRange, spread: number): ParticleEmitter
	local drops = Instance.new("ParticleEmitter")
	drops.Texture = DROPLET_TEXTURE
	drops.Color = ColorSequence.new(SLIME, SLIME_DARK)
	drops.LightEmission = 0
	drops.LightInfluence = 0.8
	drops.Orientation = Enum.ParticleOrientation.VelocityParallel
	drops.Size = NumberSequence.new(1.3, 0.5)
	drops.Squash = NumberSequence.new(1.4, 0.4)
	drops.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.75, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	drops.Lifetime = life
	drops.Speed = speed
	drops.SpreadAngle = Vector2.new(spread, spread)
	drops.EmissionDirection = Enum.NormalId.Top
	drops.Shape = Enum.ParticleEmitterShape.Box
	drops.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	drops.Acceleration = -UP * 70
	drops.Drag = 1.2
	drops.Enabled = false
	return drops
end

-- Sickly gas, `size` studs across at its biggest and `peak` see-through at its thickest
local function gasEmitter(size: number, life: NumberRange, speed: NumberRange, spread: number, peak: number): ParticleEmitter
	local gas = Instance.new("ParticleEmitter")
	gas.Texture = GAS_TEXTURE
	gas.Color = ColorSequence.new(GAS_COLOR)
	gas.LightEmission = 0
	gas.LightInfluence = 1
	gas.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, size * 0.4),
		NumberSequenceKeypoint.new(0.5, size * 0.8),
		NumberSequenceKeypoint.new(1, size),
	})
	-- In at once, thinning as it spreads
	gas.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.12, peak),
		NumberSequenceKeypoint.new(0.6, peak + (1 - peak) * 0.4),
		NumberSequenceKeypoint.new(1, 1),
	})
	gas.Lifetime = life
	gas.Speed = speed
	gas.SpreadAngle = Vector2.new(spread, spread)
	gas.EmissionDirection = Enum.NormalId.Top
	gas.Shape = Enum.ParticleEmitterShape.Box
	gas.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	gas.Drag = 2
	gas.Acceleration = UP * GAS_LIFT
	gas.Rotation = NumberRange.new(0, 360)
	gas.RotSpeed = NumberRange.new(-25, 25)
	gas.Enabled = false
	return gas
end

-- Whether `part` is one of its boils: a green lump on it, not what it is made of
local function isBoil(part: Instance): boolean
	if not part:IsA("BasePart") or BODY_PARTS[part.Name] or part.Transparency >= 1 then
		return false
	end
	local size = part.Size
	if math.max(size.X, size.Y, size.Z) > BOIL_MAX then
		return false
	end
	local colour = part.Color
	return colour.G > colour.R * 1.15 and colour.G > colour.B * 1.15
end

-- How big a splat `u` seconds down is: from a squashed ball to flat,
-- spreading past its size and back like jelly
local function splatShape(splat, u: number): Vector3
	local j = jelly(u)
	local width = splat.size * 0.9 + (splat.spread - splat.size * 0.9) * j
	local skid = 1 + (splat.skid - 1) * math.clamp(j, 0, 1)
	local height = splat.height + (splat.size * 0.75 - splat.height) * math.exp(-SPLAT_SETTLE_RATE * u)
	return Vector3.new(width, height, width * skid)
end

local slimeBurst = {}

--[=[
	Bursts `model` -- a Bulibasha, dying -- where it stands, on ground `groundY`
	high (its renderer's, else found under it). `model` is this one's from here
	on, and gone at the pop.
]=]
function slimeBurst.play(model: Model, groundY: number?)
	if not model.Parent then
		model:Destroy()
		return
	end

	-- Its belly, where it bursts from, and how big it is
	local okBox, box, boxSize = pcall(function()
		return model:GetBoundingBox()
	end)
	if not okBox then
		model:Destroy()
		return
	end
	local torso = model:FindFirstChild("Torso", true)
	local belly = if torso and torso:IsA("BasePart") then torso else nil
	local centre = if belly then belly.Position else box.Position
	local bodySize = if belly then belly.Size else boxSize
	local radius = math.max(bodySize.X, bodySize.Z) / 2

	-- Nobody would see it, or too many are bursting already: it just goes
	local camera = workspace.CurrentCamera
	if camera then
		local away = (centre - camera.CFrame.Position).Magnitude
		local _, onScreen = camera:WorldToViewportPoint(centre)
		if away > VIEW_FAR or (not onScreen and away > VIEW_NEAR) then
			model:Destroy()
			return
		end
	end
	if live >= LIGHT_LIMIT then
		model:Destroy()
		return
	end
	local light = live >= FULL_LIMIT

	local blobCount = if light then LIGHT_BLOBS else BLOBS
	local strandCount = if light then 0 else STRANDS
	local shredCount = if light then 0 else SHREDS
	local bubbleCount = if light then 0 else BUBBLES
	local lobeCount = if light then LIGHT_LOBES else LOBES
	local ooze = if light then LIGHT_OOZE else OOZE
	local droplets = if light then DROPLETS // 2 else DROPLETS
	local puffs = if light then math.ceil(GAS_PUFFS / 2) else GAS_PUFFS

	-- The ground it stands on
	refreshGroundIgnore()
	local floorY = groundY or (box.Position.Y - boxSize.Y / 2)
	local foundY, foundNormal = groundAt(centre, floorY)
	floorY = foundY or floorY
	local floorNormal = foundNormal or UP
	local floor = Vector3.new(centre.X, floorY, centre.Z)
	local floorFrame = onGround(floor, floorNormal)

	local folder = Instance.new("Folder")
	folder.Name = "SlimeBurst"
	folder.Parent = getFolder()

	-- Everything to see, the holders below aside: faded from solid as it sinks,
	-- and gone when it is over
	local pieces = {}

	-- 1. Swelling: the hit's red put out -- two flashes on one body fight --
	-- and the flush come up in its place
	local baseScale = model:GetScale()
	local basePivot = model:GetPivot()
	local flush = nil
	if not light then
		local damage = model:FindFirstChild(DAMAGE_HIGHLIGHT_NAME)
		if damage and damage:IsA("Highlight") then
			Spr.stop(damage)
			damage.Enabled = false
		end
		flush = Instance.new("Highlight")
		flush.Name = "SlimeFlush"
		flush.FillColor = FLUSH_COLOR
		flush.FillTransparency = 1
		flush.OutlineTransparency = 1
		flush.DepthMode = Enum.HighlightDepthMode.Occluded
		flush.Adornee = model
		flush.Parent = model
	end
	local shirt = model:FindFirstChild(SHIRT_NAME, true)
	local shirtColor = if shirt and shirt:IsA("BasePart") then shirt.Color else SHIRT_COLOR

	-- What the spray, the gas and the flash come out of: its body
	local core = newPart(folder)
	core.Name = "Core"
	core.Transparency = 1
	core.Size = bodySize
	core.CFrame = CFrame.new(centre)
	local spray = dropletEmitter(NumberRange.new(14, 32), NumberRange.new(0.45, 0.85), 80)
	spray.Parent = core
	local gas = gasEmitter(GAS_SIZE, GAS_LIFE, GAS_SPEED, 85, 0.35)
	gas.Parent = core
	local flash = Instance.new("PointLight")
	flash.Color = FLASH_COLOR
	flash.Range = FLASH_RANGE
	flash.Brightness = 0
	flash.Shadows = false
	flash.Parent = core

	-- The haze and the glow off the puddle
	local pool = newPart(folder)
	pool.Name = "Pool"
	pool.Transparency = 1
	pool.Size = Vector3.new(PUDDLE, 0.4, PUDDLE)
	pool.CFrame = floorFrame * CFrame.new(0, 0.3, 0)
	local haze = gasEmitter(GAS_SIZE * 0.5, HAZE_LIFE, NumberRange.new(0.5, 1.5), 20, 0.55)
	haze.Parent = pool
	local glow = Instance.new("PointLight")
	glow.Color = FLASH_COLOR
	glow.Range = POOL_GLOW_RANGE
	glow.Brightness = 0
	glow.Shadows = false
	glow.Parent = pool

	-- The spit, moved to wherever something splashes or pops
	local spitter = newPart(folder)
	spitter.Name = "Spit"
	spitter.Transparency = 1
	spitter.Size = Vector3.one * 0.4
	local spit = dropletEmitter(NumberRange.new(5, 11), NumberRange.new(0.3, 0.55), 55)
	spit.Size = NumberSequence.new(0.9, 0.35)
	spit.Parent = spitter

	-- Every moving part this frame, for one BulkMoveTo
	local list, cframes = {}, {}
	local function place(part: BasePart, cframe: CFrame)
		table.insert(list, part)
		table.insert(cframes, cframe)
	end

	local function spitAt(at: Vector3, count: number)
		spitter.CFrame = CFrame.new(at)
		spit:Emit(count)
	end

	local blobs = {}
	local boils = {}
	local shreds = {}
	local lobes = {}
	local bubbles = {}
	local skinPart, skinMesh = nil, nil

	-- A blob come down at `at` on ground facing `normal`, heading `heading`:
	-- it spreads out flat from there
	local function splat(blob, at: Vector3, normal: Vector3, heading: Vector3?, since: number)
		blob.state = "splat"
		blob.landed = since
		blob.frame = onGround(at, normal, heading)
		blob.spread = blob.size * between(SPLAT_SPREAD)
		blob.skid = if heading then SPLAT_SKID else 1
		blob.height = blob.size * SPLAT_HEIGHT
		if blob.size >= DOLLOP_FROM then
			blob.dollop, blob.dollopMesh = newBlob(blob.part.Color, folder)
			table.insert(pieces, blob.dollop)
		end
		if blob.size >= SPLAT_SPIT then
			spitAt(at + normal * blob.size * 0.3, SPIT)
		end
	end

	-- A splat at `scale`, and its dollop with it
	local function placeSplat(blob, scale: Vector3)
		blob.mesh.Scale = scale
		place(blob.part, blob.frame * CFrame.new(0, scale.Y * SINK_IN, 0))
		if blob.dollop then
			local heap = Vector3.new(scale.X * DOLLOP_WIDE, scale.Y * DOLLOP_HIGH, scale.Z * DOLLOP_WIDE)
			-- On ahead, the way it skidded: forward is the splat's -Z
			local ahead = if blob.skid > 1 then -scale.Z * DOLLOP_AHEAD else 0
			blob.dollopMesh.Scale = heap
			place(blob.dollop, blob.frame * CFrame.new(0, heap.Y * SINK_IN, ahead))
		end
	end

	-- In the air `dt` on: pulled down, slowed a little, and come down on the
	-- ground below it -- looked for once, as it comes near where it stood
	local function fall(thing, dt: number, gravity: number, drag: number): boolean
		thing.velocity = (thing.velocity - UP * (gravity * dt)) * math.exp(-drag * dt)
		thing.position += thing.velocity * dt
		if thing.ground == nil and thing.velocity.Y < 0 and thing.position.Y < floorY + GROUND_LOOK then
			local y, normal = groundAt(thing.position, floorY)
			thing.ground = if y then y else false
			thing.normal = normal or UP
		end
		return thing.ground and thing.position.Y - thing.low <= thing.ground
	end

	-- 2. The pop
	local function pop()
		-- Its boils torn off it, before the rest of it goes
		if model.Parent then
			for _, descendant in model:GetDescendants() do
				if isBoil(descendant) then
					local frame = descendant.CFrame
					local size = descendant.Size
					local out = descendant.Position - centre
					out = Vector3.new(out.X, 0, out.Z)
					local way = (if out.Magnitude > 0.1 then out.Unit else anyWay()) + UP * 0.2
					descendant.Anchored = true
					descendant.CanCollide = false
					descendant.CanQuery = false
					descendant.CanTouch = false
					descendant.CastShadow = false
					descendant.Parent = folder
					table.insert(boils, {
						part = descendant,
						size = math.max(size.X, size.Y, size.Z),
						low = math.min(size.X, size.Y, size.Z) / 2,
						position = frame.Position,
						rotation = frame.Rotation,
						velocity = way.Unit * between(BOIL_OUT) + UP * between(BOIL_UP),
						spin = random:NextUnitVector() * between(BOIL_SPIN),
						state = "fly",
					})
				end
			end
		end
		-- The rest of it, gone
		model:Destroy()

		-- Its skin, blown out
		skinPart, skinMesh = newBlob(SLIME_PALE, folder)
		skinPart.Transparency = SKIN
		skinPart.CFrame = CFrame.new(centre)
		skinMesh.Scale = bodySize * (1 + SWELL)

		flash.Brightness = FLASH_BRIGHTNESS
		spray:Emit(droplets)
		gas:Emit(puffs)

		-- The blobs, biggest first: round it evenly, each its own way give or
		-- take, so no side is left bare -- the slots shuffled, so the big ones
		-- are not all thrown the one way
		local sizes = table.create(blobCount)
		local slots = table.create(blobCount)
		for index = 1, blobCount do
			sizes[index] = between(BLOB_SIZE)
			slots[index] = index
		end
		table.sort(sizes, function(a, b)
			return a > b
		end)
		for index = blobCount, 2, -1 do
			local other = random:NextInteger(1, index)
			slots[index], slots[other] = slots[other], slots[index]
		end
		local turn = random:NextNumber(0, 2 * math.pi)
		for index, size in sizes do
			local share = (size - BLOB_SIZE[1]) / (BLOB_SIZE[2] - BLOB_SIZE[1])
			local around = turn + (slots[index] + random:NextNumber(-0.35, 0.35)) * 2 * math.pi / blobCount
			local rise = math.rad(between(BLOB_RISE))
			local way = Vector3.new(math.cos(rise) * math.cos(around), math.sin(rise), math.cos(rise) * math.sin(around))
			local part, mesh = newBlob(anySlime(), folder)
			local blob = {
				part = part,
				mesh = mesh,
				size = size,
				low = size * 0.3,
				position = centre + way * radius * random:NextNumber(0.35, 0.75),
				velocity = way * between(BLOB_SPEED) * (1 - BLOB_HEAVY * share),
				phase = random:NextNumber(0, 2 * math.pi),
				state = "fly",
			}
			if index <= strandCount then
				-- Its far end loose, where it tore off: an attachment of its own,
				-- in the terrain, moved along behind it
				local tail = Instance.new("Attachment")
				tail.Name = "StrandTail"
				tail.Parent = workspace.Terrain
				tail.WorldPosition = blob.position
				local head = Instance.new("Attachment")
				head.Parent = part
				local beam = Instance.new("Beam")
				beam.Attachment0 = tail
				beam.Attachment1 = head
				beam.Color = ColorSequence.new(SLIME_PALE, SLIME)
				beam.Transparency = NumberSequence.new(0)
				beam.LightEmission = 0
				beam.LightInfluence = 1
				beam.FaceCamera = true
				beam.Segments = 1
				local width = size * STRAND_WIDTH
				beam.Width0 = width * 0.6
				beam.Width1 = width
				beam.Parent = part
				blob.strand = {
					beam = beam,
					tail = tail,
					at = blob.position,
					width = width,
					snap = between(STRAND_SNAP),
				}
			end
			table.insert(blobs, blob)
			table.insert(pieces, part)
		end

		-- Shreds of its shirt
		for _ = 1, shredCount do
			local part = newPart(folder)
			local wide = between(SHRED_SIZE)
			part.Size = Vector3.new(wide, 0.05, wide * random:NextNumber(0.55, 0.85))
			part.Color = shirtColor
			part.Material = Enum.Material.Fabric
			local away = anyWay()
			table.insert(shreds, {
				part = part,
				low = 0.05,
				position = centre + UP * radius * 0.5 + away * radius * 0.6,
				velocity = away * between(SHRED_OUT) + UP * between(SHRED_UP),
				rotation = CFrame.fromAxisAngle(random:NextUnitVector(), random:NextNumber(0, math.pi)),
				spin = random:NextUnitVector() * between(SHRED_SPIN),
				sway = away:Cross(UP),
				phase = random:NextNumber(0, 2 * math.pi),
				state = "fly",
			})
			table.insert(pieces, part)
		end

		-- The puddle: a dark pool, a paler one on top, and lobes round it
		local function lobe(offset: Vector3, wide: number, long: number, high: number, color: Color3, delay: number)
			local part, mesh = newBlob(color, folder)
			local frame = floorFrame * CFrame.new(offset) * CFrame.Angles(0, random:NextNumber(0, 2 * math.pi), 0)
			part.CFrame = frame
			table.insert(lobes, { part = part, mesh = mesh, frame = frame, size = Vector3.new(wide, high, long), delay = delay })
			table.insert(pieces, part)
		end
		lobe(Vector3.zero, PUDDLE, PUDDLE * 0.9, PUDDLE_HEIGHT, SLIME_DARK, 0)
		local drift = anyWay() * random:NextNumber(0, PUDDLE * 0.12)
		lobe(Vector3.new(drift.X, 0, drift.Z), PUDDLE * 0.62, PUDDLE * 0.55, PUDDLE_HEIGHT * 1.25, SLIME, 0.03)
		local lobeTurn = random:NextNumber(0, 2 * math.pi)
		for index = 1, lobeCount do
			local angle = lobeTurn + (index + random:NextNumber(-0.3, 0.3)) * 2 * math.pi / lobeCount
			local out = between(LOBE_OUT)
			local wide = between(LOBE_SIZE)
			lobe(
				Vector3.new(math.cos(angle) * out, 0, math.sin(angle) * out),
				wide,
				wide * random:NextNumber(0.7, 1.1),
				PUDDLE_HEIGHT * 0.75,
				if random:NextNumber() < 0.5 then SLIME_DARK else SLIME,
				0.06 + index * 0.02
			)
		end

		-- Blisters to come up in it, each at a time of its own
		for _ = 1, bubbleCount do
			local part, mesh = newBlob(SLIME_PALE, folder)
			part.Reflectance = BUBBLE_SHINE
			local angle = random:NextNumber(0, 2 * math.pi)
			local reach = BUBBLE_REACH * math.sqrt(random:NextNumber())
			-- On the pool's top, there
			local top = PUDDLE_HEIGHT * (SINK_IN + 0.5 * math.sqrt(math.max(0, 1 - (2 * reach / PUDDLE) ^ 2)))
			local frame = floorFrame * CFrame.new(math.cos(angle) * reach, top, math.sin(angle) * reach)
			part.CFrame = frame
			table.insert(bubbles, {
				part = part,
				mesh = mesh,
				frame = frame,
				size = between(BUBBLE_SIZE),
				start = random:NextNumber(0.5, ooze - 0.7),
				hold = between(BUBBLE_HOLD),
				state = "waiting",
			})
			table.insert(pieces, part)
		end
	end

	local popped = false
	local finished = false
	local fadeStep = 0
	local hazing = false
	local began = os.clock()
	local connection = nil

	local function finish()
		if finished then
			return
		end
		finished = true
		if connection then
			connection:Disconnect()
		end
		live -= 1
		if model.Parent then
			model:Destroy()
		end
		-- All there is to see, gone; the holders kept until the last of the
		-- gas has thinned away
		for _, piece in pieces do
			piece:Destroy()
		end
		for _, boil in boils do
			boil.part:Destroy()
		end
		-- A strand's loose end is in the terrain, not with the rest
		for _, blob in blobs do
			if blob.strand then
				blob.strand.tail:Destroy()
			end
		end
		if skinPart then
			skinPart:Destroy()
		end
		haze.Rate = 0
		glow.Enabled = false
		flash.Enabled = false
		task.delay(math.max(GAS_LIFE.Max, HAZE_LIFE.Max), function()
			folder:Destroy()
		end)
	end

	local function step(frameTime: number)
		local t = os.clock() - began
		if not folder.Parent then
			finish()
			return
		end

		-- 1. Swelling: written every frame, the whole body
		if t < SWELL_TIME then
			if model.Parent then
				local amount = (t / SWELL_TIME) ^ 2
				model:ScaleTo(baseScale * (1 + SWELL * amount))
				local shake = SHAKE * amount
				local w = t * SHAKE_RATE
				model:PivotTo(
					basePivot
						* CFrame.new(math.sin(w) * shake, math.sin(w * 1.3 + 1) * shake * 0.5, math.cos(w * 0.8) * shake)
				)
				if flush then
					flush.FillTransparency = 1 - (1 - FLUSH) * amount
				end
			end
			return
		end

		-- 2. The pop
		if not popped then
			popped = true
			pop()
		end
		local since = t - SWELL_TIME

		-- Everything in the air, in steps
		local left = math.min(frameTime, MAX_FRAME)
		while left > 1e-6 do
			local dt = math.min(left, MAX_STEP)
			left -= dt
			for _, blob in blobs do
				if blob.state == "fly" and fall(blob, dt, GRAVITY, DRAG) then
					local heading = Vector3.new(blob.velocity.X, 0, blob.velocity.Z)
					splat(
						blob,
						Vector3.new(blob.position.X, blob.ground, blob.position.Z),
						blob.normal,
						if heading.Magnitude > 0.5 then heading.Unit else nil,
						since
					)
				end
			end
			for _, boil in boils do
				if boil.state == "fly" then
					local turning = boil.spin.Magnitude
					if turning > 1e-4 then
						boil.rotation = CFrame.fromAxisAngle(boil.spin / turning, turning * dt) * boil.rotation
					end
					if fall(boil, dt, GRAVITY, DRAG) then
						-- Burst where it lands, into a splat of its own colour
						boil.state = "gone"
						local part, mesh = newBlob(boil.part.Color, folder)
						boil.part.Transparency = 1
						local blob = { part = part, mesh = mesh, size = boil.size * BOIL_SPLAT }
						splat(blob, Vector3.new(boil.position.X, boil.ground, boil.position.Z), boil.normal, nil, since)
						table.insert(blobs, blob)
						table.insert(pieces, part)
					end
				end
			end
			for _, shred in shreds do
				if shred.state == "fly" then
					local turning = shred.spin.Magnitude
					if turning > 1e-4 then
						shred.rotation = CFrame.fromAxisAngle(shred.spin / turning, turning * dt) * shred.rotation
					end
					-- Swaying as it flutters down, on top of the fall
					shred.position += shred.sway * (math.sin(shred.phase + since * SHRED_SWAY_RATE) * SHRED_SWAY * dt)
					if fall(shred, dt, SHRED_GRAVITY, SHRED_DRAG) then
						shred.state = "lying"
						shred.landed = since
						shred.from = CFrame.new(shred.position) * shred.rotation
						shred.to = onGround(Vector3.new(shred.position.X, shred.ground + 0.03, shred.position.Z), shred.normal)
					end
				end
			end
		end

		table.clear(list)
		table.clear(cframes)

		-- The blobs: stretched along their way in the air, spreading on the ground
		for _, blob in blobs do
			if blob.state == "fly" then
				if since > MAX_FLIGHT then
					-- Gone off an edge: let go of where it is
					blob.state = "lost"
					blob.part.Transparency = 1
				else
					local velocity = blob.velocity
					local speed = velocity.Magnitude
					local long = blob.size * math.min(1 + STRETCH * speed, STRETCH_MAX)
					local wide = blob.size * math.sqrt(blob.size / long)
					local wobble = BLOB_WOBBLE * math.sin(BLOB_WOBBLE_RATE * since + blob.phase)
					place(blob.part, along(blob.position, if speed > 0.1 then velocity / speed else UP))
					blob.mesh.Scale = Vector3.new(wide * (1 + wobble), wide * (1 + wobble), long * (1 - wobble))
				end
			elseif blob.state == "splat" and not blob.settled then
				local u = since - blob.landed
				local scale = splatShape(blob, math.min(u, SPLAT_SETTLE))
				placeSplat(blob, scale)
				if u >= SPLAT_SETTLE then
					blob.settled = true
					blob.scale = scale
				end
			end

			-- Its strand: the loose end dragged along behind it, stretching thin
			local strand = blob.strand
			if strand then
				strand.at = strand.at:Lerp(blob.position, 1 - math.exp(-STRAND_FOLLOW * frameTime))
				local length = (blob.position - strand.at).Magnitude
				if blob.state ~= "fly" or length >= strand.snap then
					-- Snapped, with a spit where it broke
					strand.beam:Destroy()
					strand.tail:Destroy()
					blob.strand = nil
					spitAt(strand.at:Lerp(blob.position, 0.5), STRAND_SPIT)
				else
					local thin = math.clamp(1 - length / strand.snap, STRAND_THINNEST, 1)
					strand.tail.WorldPosition = strand.at
					strand.beam.Width0 = strand.width * 0.6 * thin
					strand.beam.Width1 = strand.width * (0.5 + 0.5 * thin)
				end
			end
		end

		for _, boil in boils do
			if boil.state == "fly" then
				place(boil.part, CFrame.new(boil.position) * boil.rotation)
			end
		end

		for _, shred in shreds do
			if shred.state == "fly" then
				place(shred.part, CFrame.new(shred.position) * shred.rotation)
			elseif shred.state == "lying" then
				local u = (since - shred.landed) / SHRED_LAY
				place(shred.part, shred.from:Lerp(shred.to, easeOut(u)))
				if u >= 1 then
					shred.state = "down"
				end
			end
		end

		-- Its skin, blown out and gone
		if skinPart then
			if since < SKIN_TIME then
				local k = easeOut(since / SKIN_TIME)
				skinMesh.Scale = bodySize * (1 + SWELL) * (1 + (SKIN_GROW - 1) * k)
				skinPart.Transparency = SKIN + (1 - SKIN) * k
			else
				skinPart:Destroy()
				skinPart = nil
			end
		end

		-- The flash, dying away
		if flash.Enabled then
			if since < FLASH_TIME then
				local rest = 1 - since / FLASH_TIME
				flash.Brightness = FLASH_BRIGHTNESS * rest * rest
			else
				flash.Enabled = false
			end
		end

		-- The puddle swelling out, each lobe after its own delay
		local sinking = since >= ooze
		for _, piece in lobes do
			if not piece.grown then
				local g = math.clamp((since - PUDDLE_FROM - piece.delay) / PUDDLE_GROW, 0, 1)
				if g > 0 then
					local grow = punch(g, PUDDLE_PUNCH)
					local scale = Vector3.new(piece.size.X * grow, piece.size.Y * math.min(1, g * 1.6), piece.size.Z * grow)
					piece.mesh.Scale = scale
					place(piece.part, piece.frame * CFrame.new(0, scale.Y * SINK_IN, 0))
					if g >= 1 then
						piece.grown = true
						piece.scale = scale
					end
				end
			end
		end
		-- Its glow coming up with it
		if since < PUDDLE_FROM + PUDDLE_GROW + MAX_FRAME then
			glow.Brightness = POOL_GLOW_BRIGHTNESS * easeOut((since - PUDDLE_FROM) / PUDDLE_GROW)
		end

		-- The ooze: blisters rising and popping
		for _, bubble in bubbles do
			local u = since - bubble.start
			if u >= 0 and bubble.state ~= "done" then
				local size = bubble.size
				if u < BUBBLE_RISE then
					size *= easeOut(u / BUBBLE_RISE)
				elseif u < BUBBLE_RISE + bubble.hold then
					size *= 1 + BUBBLE_WOBBLE * math.sin(BUBBLE_WOBBLE_RATE * u)
				elseif u < BUBBLE_RISE + bubble.hold + BUBBLE_POP then
					local p = (u - BUBBLE_RISE - bubble.hold) / BUBBLE_POP
					if bubble.state ~= "popping" then
						bubble.state = "popping"
						spitAt(bubble.frame.Position + bubble.frame.UpVector * bubble.size * 0.4, BUBBLE_SPIT)
					end
					size *= 1 + 0.35 * p
					bubble.part.Transparency = p
				else
					bubble.state = "done"
					bubble.part.Transparency = 1
				end
				if bubble.state ~= "done" then
					bubble.mesh.Scale = Vector3.new(size, size * 0.9, size)
					place(bubble.part, bubble.frame * CFrame.new(0, size * 0.2, 0))
				end
			end
		end

		-- The haze, for as long as it oozes
		local hazeNow = since >= HAZE_FROM and not sinking
		if hazeNow ~= hazing then
			hazing = hazeNow
			haze.Rate = if hazeNow then HAZE_RATE else 0
		end

		-- 5. Gone: all of it sinking into the ground and fading, in steps
		if sinking then
			local u = math.clamp((since - ooze) / SINK_TIME, 0, 1)
			local spread = 1 - SINK_SPREAD * u
			local shrink = Vector3.new(spread, 1 - u, spread)
			for _, blob in blobs do
				if blob.settled then
					placeSplat(blob, blob.scale * shrink)
				end
			end
			for _, piece in lobes do
				if piece.grown then
					local scale = piece.scale * shrink
					piece.mesh.Scale = scale
					place(piece.part, piece.frame * CFrame.new(0, scale.Y * SINK_IN, 0))
				end
			end
			glow.Brightness = POOL_GLOW_BRIGHTNESS * (1 - u)

			local stepNow = math.floor(u * FADE_STEPS)
			if stepNow ~= fadeStep then
				fadeStep = stepNow
				local amount = stepNow / FADE_STEPS
				for _, piece in pieces do
					if piece.Transparency < 1 then
						piece.Transparency = amount
					end
				end
			end
		end

		if #list > 0 then
			workspace:BulkMoveTo(list, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		end

		if since >= ooze + SINK_TIME then
			finish()
		end
	end

	live += 1
	connection = RunService.Heartbeat:Connect(Profiler.wrap("Bulibasha.Burst", function(frameTime: number)
		local ok, err = pcall(step, frameTime)
		if not ok then
			warn("Bulibasha: slime burst failed -- " .. tostring(err))
			finish()
		end
	end))
end

return slimeBurst
