--!nonstrict

--[=[
	A defence broken by the wave: it takes the last blow and falls apart --
	the quiet counterpart to a sale's white burst (PlacedDefenceController's
	playSwapOut). Nothing is thrown up and nothing flashes: it all comes down.

	  1. The blow       a few held jolts, leaning away from the zombie that
	                    broke it, as the colour goes out of it
	  2. Falling apart  every piece breaks loose. What stands at the bottom and
	                    is taller than it is wide topples over away from the
	                    blow -- slowly, then all at once; everything above drops,
	                    tumbling and spilling outward. Each hits the ground,
	                    bounces a little, slides to a stop and rolls onto a face,
	                    with dust thrown up as it gives way and where the big
	                    pieces land
	  3. Rubble         it lies there a moment, and fades away

	The pieces are the model's biggest parts, each carrying the small ones
	nearest it, so it breaks into chunks rather than shedding its details.
	Each comes to rest on whatever ground it lands on, found as it gets there.

	It takes the model over: whoever hands it in is done with it.

	The oil tank comes down the same way when it falls (TankFallController),
	always shown in full: everyone is watching it.
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Profiler = shared("Profiler")

-- 1. THE BLOW: held jolts -- degrees tipped away from the blow, and shares of
-- its height dropped -- each from `at` seconds until the next, and then it
-- falls apart at JOLT_TIME
local JOLTS = {
	{ at = 0, tip = 2.2, drop = 0.012 },
	{ at = 0.045, tip = -1.1, drop = 0.006 },
	{ at = 0.09, tip = 0.5, drop = 0.003 },
}
local JOLT_TIME = 0.13

-- The colour going out of it: an ash-dark fill laid over the whole of it,
-- coming in over ASH_IN seconds to this see-through
local ASH_COLOR = Color3.fromRGB(34, 30, 27)
local ASH_TINT = 0.6
local ASH_IN = 0.25

-- How far past its own edge a zombie can be and still be taken for the one
-- that broke it
local BLOW_REACH = 25

-- 2. FALLING APART, at GRAVITY, each piece letting go up to STAGGER seconds
-- after the rest
local GRAVITY = 90
local STAGGER = 0.06

-- A piece standing in the bottom STANDING share of the defence, TOPPLE_RATIO
-- times as tall as it is wide the way it goes, topples over its bottom edge:
-- off at TOPPLE_KICK radians a second and pulled on over by its own weight --
-- leaning TOPPLE_BIAS radians the way it is going, so it never rights itself
-- -- until TOPPLE_RELEASE, when it falls the rest of the way loose. It goes
-- across its thin side if it has one (thinner than THIN_SIDE of the other) --
-- a wall falls flat -- on the side away from the blow; otherwise straight
-- away from the blow, give or take TOPPLE_SPREAD degrees.
local STANDING = 0.2
local TOPPLE_RATIO = 1.3
local TOPPLE_KICK = 0.5
local TOPPLE_BIAS = 0.12
local TOPPLE_RELEASE = math.rad(70)
local TOPPLE_SPREAD = 35
local THIN_SIDE = 0.7
-- Lower than this, in studs, a piece is on the ground already: one too squat
-- to topple stays where it is, the foot of the rubble
local ON_GROUND = 0.6

-- Everything else drops: spilling out from the middle at OUT_SPEED studs a
-- second (each its own share of it), carried away from the blow at up to
-- LEAN_SPEED the higher it stood, popped up by at most POP, and tumbling at
-- SPIN radians a second, the higher the faster
local OUT_SPEED = { 1.5, 4 }
local LEAN_SPEED = 5
local POP = 1.5
local SPIN = { 1.5, 5 }

-- Hitting the ground: back up at RESTITUTION of the speed it came down at --
-- unless that is under BOUNCE_MIN, when it just stops -- keeping BOUNCE_SPIN
-- of its turn; and while it lies there, slowing (FRICTION and SPIN_DAMP, a
-- second) and rolling onto whichever face is nearest down (SETTLE_RATE)
local RESTITUTION = 0.25
local BOUNCE_MIN = 3
local BOUNCE_SPIN = 0.55
local FRICTION = 6
local SPIN_DAMP = 5
local SETTLE_RATE = 7
-- Slower than this, in studs or radians a second, a piece lying flat is at rest
local AT_REST = 0.05
-- The ground under a piece is looked for once, as it comes down to where the
-- defence stood: down to this far below that, at most
local GROUND_REACH = 12
-- Steps of the fall at most this long, so a hitch cannot drop a piece through
-- the ground, and no more than MAX_FRAME seconds of them in a frame
local MAX_STEP = 1 / 40
local MAX_FRAME = 0.1

-- 3. RUBBLE: it lies there REST seconds once the last of it should be down
-- (never later than LAST_DOWN after it gives way), then fades out over
-- FADE_TIME
local REST = 0.1
local LAST_DOWN = 2.5
local FADE_TIME = 0.6
local FADE_STEPS = 6

-- The dust: smoke the colour of the ground with a little of the defence in it
-- (DUST_OWN), billowing up out of its footprint as it gives way -- DUST_COUNT
-- puffs for one DUST_FULL_SIZE studs across or more -- and LANDING_PUFF more
-- where a big piece (BIG_PIECE of the defence or more) hits the ground at
-- IMPACT_SPEED or faster, LANDING_PUFFS times at most
local DUST_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"
local DUST_COLOR = Color3.fromRGB(196, 186, 170)
local DUST_OWN = 0.35
local DUST_COUNT = 24
local DUST_FULL_SIZE = 8
local DUST_LIFE = NumberRange.new(0.9, 1.6)
local LANDING_PUFF = 4
local LANDING_PUFFS = 6
local BIG_PIECE = 0.12
local IMPACT_SPEED = 8

-- What keeps it cheap. The biggest PIECES parts break loose, carrying their
-- neighbours, up to MAX_PARTS parts in all, and the rest go with the dust.
-- Past FULL_LIMIT coming down at once the next ones are lighter --
-- LIGHT_PIECES and LIGHT_PARTS, no ash, half the dust and none where pieces
-- land -- and past LIGHT_LIMIT they simply go. So does one further off than
-- VIEW_FAR studs, or off the screen past VIEW_NEAR.
local PIECES = 40
local MAX_PARTS = 120
local LIGHT_PIECES = 10
local LIGHT_PARTS = 30
local FULL_LIMIT = 6
local LIGHT_LIMIT = 16
local VIEW_FAR = 400
local VIEW_NEAR = 120

-- Heard the moment the server takes the defence away (sound, called by
-- PlacedDefenceController), else as it falls apart: the swap's break, flat for
-- everyone wherever it stood, SOUND_VOLUME times as loud as the catalog plays
-- it -- as loud as a swap's own
local SOUND_NAME = "DefenceSwapBreak"
local SOUND_VOLUME = 2.2

local FOLDER_NAME = "DefenceCollapses"
-- Where the placed defences' parts and models are (PlacedDefenceController):
-- not ground for a piece to come to rest on
local PLACED_FOLDER_NAME = "PlacedDefences"

local UP = Vector3.yAxis

-- A box's corners, as signs
local CORNERS = {}
for _, x in { -1, 1 } do
	for _, y in { -1, 1 } do
		for _, z in { -1, 1 } do
			table.insert(CORNERS, Vector3.new(x, y, z))
		end
	end
end

local random = Random.new()

-- How many are coming down right now
local live = 0

local function getFolder(): Folder
	local folder = workspace:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = workspace
	end
	return folder
end

local function flat(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

-- Any way at all across the ground
local function anyWay(): Vector3
	local angle = random:NextNumber(0, 2 * math.pi)
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

local function between(range: { number }): number
	return random:NextNumber(range[1], range[2])
end

local function volume(part: BasePart): number
	local size = part.Size
	return size.X * size.Y * size.Z
end

-- How far a box turned `rotation`, `half` its size, reaches along `direction`
local function reach(rotation: CFrame, half: Vector3, direction: Vector3): number
	return math.abs(rotation.RightVector:Dot(direction)) * half.X
		+ math.abs(rotation.UpVector:Dot(direction)) * half.Y
		+ math.abs(rotation.LookVector:Dot(direction)) * half.Z
end

-- How far `point` is from `part`'s box: 0 inside it
local function boxDistance(part: BasePart, point: Vector3): number
	local offset = part.CFrame:PointToObjectSpace(point)
	local half = part.Size / 2
	return Vector3.new(
		math.max(math.abs(offset.X) - half.X, 0),
		math.max(math.abs(offset.Y) - half.Y, 0),
		math.max(math.abs(offset.Z) - half.Z, 0)
	).Magnitude
end

-- The box around every one of `members`, turned the way `anchor` is: its
-- middle and half its size
local function boxAround(anchor: BasePart, members: { BasePart }): (CFrame, Vector3)
	local frame = anchor.CFrame
	local lowX, lowY, lowZ = math.huge, math.huge, math.huge
	local highX, highY, highZ = -math.huge, -math.huge, -math.huge
	for _, member in members do
		local offset = frame:ToObjectSpace(member.CFrame)
		local half = member.Size / 2
		for _, corner in CORNERS do
			local point = offset * (half * corner)
			lowX, highX = math.min(lowX, point.X), math.max(highX, point.X)
			lowY, highY = math.min(lowY, point.Y), math.max(highY, point.Y)
			lowZ, highZ = math.min(lowZ, point.Z), math.max(highZ, point.Z)
		end
	end
	local middle = Vector3.new((lowX + highX) / 2, (lowY + highY) / 2, (lowZ + highZ) / 2)
	return frame * CFrame.new(middle), Vector3.new(highX - lowX, highY - lowY, highZ - lowZ) / 2
end

-- `rotation` rolled `amount` of the way onto whichever of its faces is
-- nearest down, and whether it is lying flat already
local function settle(rotation: CFrame, amount: number): (CFrame, boolean)
	local axis, along = rotation.RightVector, rotation.RightVector.Y
	if math.abs(rotation.UpVector.Y) > math.abs(along) then
		axis, along = rotation.UpVector, rotation.UpVector.Y
	end
	if math.abs(rotation.LookVector.Y) > math.abs(along) then
		axis, along = rotation.LookVector, rotation.LookVector.Y
	end

	local turn = axis:Cross(if along >= 0 then UP else -UP)
	local size = turn.Magnitude
	if size < 1e-3 then
		return rotation, true
	end
	local angle = math.asin(math.min(size, 1)) * math.min(amount, 1)
	return CFrame.fromAxisAngle(turn / size, angle) * rotation, false
end

-- How long a piece pulled over at `pull` takes from its kick to TOPPLE_RELEASE
local function toppleTime(pull: number): number
	local angle, speed, time = 0, TOPPLE_KICK, 0
	while angle < TOPPLE_RELEASE and time < LAST_DOWN do
		speed += pull * math.sin(angle + TOPPLE_BIAS) / 60
		angle += speed / 60
		time += 1 / 60
	end
	return time
end

--[=[
	Which way across the ground is away from what broke it: from the zombie
	nearest `centre`, `within` studs of it -- one hitting something before one
	that is not -- or any way at all with none about.
]=]
local function awayFromBlow(centre: Vector3, within: number): Vector3
	local system = shared("NPCController"):GetSystem()
	local entities = system and system.entities

	local best, bestDistance, bestHitting = nil, within, false
	if entities then
		for _, entity in entities do
			local position = entity.position or entity.targetPosition
			if position and not entity.dead then
				local distance = flat(position - centre).Magnitude
				local hitting = entity.state == "Attack"
				if distance <= within
					and ((hitting and not bestHitting) or (hitting == bestHitting and distance < bestDistance))
				then
					best, bestDistance, bestHitting = position, distance, hitting
				end
			end
		end
	end

	if best then
		local away = flat(centre - best)
		if away.Magnitude > 0.05 then
			return away.Unit
		end
	end
	return anyWay()
end

-- The defence's own colour, each part counting for how much of it it is
local function ownColour(parts: { BasePart }): Color3
	local r, g, b, total = 0, 0, 0, 0
	for _, part in parts do
		local weight = volume(part)
		local colour = part.Color
		r += colour.R * weight
		g += colour.G * weight
		b += colour.B * weight
		total += weight
	end
	if total <= 0 then
		return DUST_COLOR
	end
	return Color3.new(r / total, g / total, b / total)
end

local function dustEmitter(colour: Color3, size: number, life: NumberRange, speed: NumberRange): ParticleEmitter
	local dust = Instance.new("ParticleEmitter")
	dust.Texture = DUST_TEXTURE
	dust.Color = ColorSequence.new(colour)
	dust.LightEmission = 0
	dust.LightInfluence = 1
	dust.Shape = Enum.ParticleEmitterShape.Box
	dust.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	dust.EmissionDirection = Enum.NormalId.Top
	dust.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, size * 0.32),
		NumberSequenceKeypoint.new(0.4, size * 0.68),
		NumberSequenceKeypoint.new(1, size),
	})
	-- In at once, thinning as it spreads
	dust.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.08, 0.55),
		NumberSequenceKeypoint.new(0.6, 0.75),
		NumberSequenceKeypoint.new(1, 1),
	})
	dust.Lifetime = life
	dust.Speed = speed
	dust.SpreadAngle = Vector2.new(70, 70)
	dust.Drag = 3
	dust.Acceleration = UP * 1.2
	dust.Rotation = NumberRange.new(0, 360)
	dust.RotSpeed = NumberRange.new(-35, 35)
	dust.Enabled = false
	return dust
end

--[=[
	What the dust comes out of: the footprint, flat, just off the ground --
	with the big puff as it gives way, and the little ones moved to wherever a
	big piece lands
]=]
local function makeDust(floorFrame: CFrame, size: Vector3, colour: Color3): (BasePart, ParticleEmitter, ParticleEmitter)
	local holder = Instance.new("Part")
	holder.Name = "CollapseDust"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CastShadow = false
	holder.Transparency = 1
	holder.Size = Vector3.new(math.max(size.X, 1), 0.2, math.max(size.Z, 1))
	holder.CFrame = floorFrame * CFrame.new(0, 0.3, 0)

	local across = math.clamp(math.max(size.X, size.Z), 2, 14)
	local puff = dustEmitter(colour, across * 0.5, DUST_LIFE, NumberRange.new(across * 0.45, across * 1.1))
	puff.Parent = holder
	local landing = dustEmitter(colour, 2.6, NumberRange.new(0.6, 1.1), NumberRange.new(2, 5))
	landing.SpreadAngle = Vector2.new(85, 85)
	landing.Parent = holder

	holder.Parent = getFolder()
	return holder, puff, landing
end

-- The break (SOUND_NAME, in SoundCatalog), flat, from the one Sound kept ready
-- for it (InstantSound): a new copy each time is a moment loading before it
-- is heard. Another break while it still sounds starts it over.
local function playSound()
	shared("InstantSound").play(SOUND_NAME, { gap = 0.1, volume = SOUND_VOLUME })
end

-- Whether a collapse at `position` is shown: not one nobody would see, nor
-- one with too many coming down already -- those are simply gone, as they
-- always went
local function shown(position: Vector3): boolean
	local camera = workspace.CurrentCamera
	if camera then
		local away = (position - camera.CFrame.Position).Magnitude
		local _, onScreen = camera:WorldToViewportPoint(position)
		if away > VIEW_FAR or (not onScreen and away > VIEW_NEAR) then
			return false
		end
	end
	return live < LIGHT_LIMIT
end

local playCollapse = {}

-- The break made and fetched ahead, so even the first is heard at once
function playCollapse.preload()
	shared("InstantSound").preload({ SOUND_NAME })
end

--[=[
	The break of the defence that stood on `part` -- the server's part, gone
	now -- heard the moment it goes, ahead of its collapse (play, told it was
	`heard`): only for one whose collapse is shown. Whether it was.
]=]
function playCollapse.sound(part: BasePart): boolean
	if not shown(part.Position) then
		return false
	end
	playSound()
	return true
end

--[=[
	Brings `model` down where `part` -- the server's part it stood on, gone
	now -- stood: its box (anything with a CFrame and a Size will do) is the
	footprint, and its bottom the floor. `model` is this one's from here on,
	and gone at the end. Silent if its break was `heard` already (sound).
	`always`: shown in full however far off it is, wherever the camera looks
	and however many are coming down already -- the oil tank's fall, which
	every camera is on (TankFallController).
]=]
function playCollapse.play(model: Model, part: BasePart, heard: boolean?, always: boolean?)
	local frame = part.CFrame
	local size = part.Size
	local floorFrame = frame * CFrame.new(0, -size.Y / 2, 0)
	local floor = floorFrame.Position
	local height = math.max(size.Y, 0.5)
	local footprint = math.max(size.X, size.Z)

	if not always and not shown(frame.Position) then
		model:Destroy()
		return
	end
	local light = not always and live >= FULL_LIMIT

	-- Every visible part, loose -- a joint would drag the rest along with
	-- whichever piece moved -- and anything that glows, streams or hums put
	-- out: the life goes out of it
	local parts = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("JointInstance") or descendant:IsA("WeldConstraint") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			if descendant.Transparency < 1 then
				table.insert(parts, descendant)
				-- Solid again if it was faded for a gun aimed through it
				-- (DefenceSeeThroughController): the one breaking is most often
				-- the very one being aimed through, at the zombies breaking it,
				-- and faded it came down as a faint flicker that read as it
				-- simply vanishing. The see-through lets go of it as the model
				-- goes, below, so nothing fades it again.
				descendant.LocalTransparencyModifier = 0
			end
		elseif descendant:IsA("ParticleEmitter") or descendant:IsA("Beam") or descendant:IsA("Trail")
			or descendant:IsA("Light")
		then
			descendant.Enabled = false
		elseif descendant:IsA("Sound") then
			descendant:Stop()
		end
	end
	if #parts == 0 then
		model:Destroy()
		return
	end

	-- The biggest parts are the pieces, and every other part goes with the
	-- piece nearest it
	local volumes = {}
	for _, member in parts do
		volumes[member] = volume(member)
	end
	table.sort(parts, function(a, b)
		return volumes[a] > volumes[b]
	end)
	for index = (if light then LIGHT_PARTS else MAX_PARTS) + 1, #parts do
		parts[index] = nil
	end

	local pieces = {}
	for index = 1, math.min(if light then LIGHT_PIECES else PIECES, #parts) do
		pieces[index] = { anchor = parts[index], members = { parts[index] } }
	end
	for index = #pieces + 1, #parts do
		local member = parts[index]
		local point = member.Position
		local nearest, nearestDistance = pieces[1], math.huge
		for _, piece in pieces do
			local distance = boxDistance(piece.anchor, point)
			if distance < nearestDistance then
				nearest, nearestDistance = piece, distance
			end
		end
		table.insert(nearest.members, member)
	end

	-- Lifted out into a model of their own; what did not make a piece goes
	-- with the old one, at once
	local debris = Instance.new("Model")
	debris.Name = "CollapseDebris"
	for _, member in parts do
		member.Parent = debris
	end
	debris.Parent = getFolder()
	model:Destroy()

	local lean = awayFromBlow(floor + UP * (height / 2), footprint / 2 + BLOW_REACH)

	-- Each piece as one box -- its members laid out inside it -- and how it
	-- comes down
	local totalVolume = 0
	local lastDown = 0
	for _, piece in pieces do
		local start, half = boxAround(piece.anchor, piece.members)
		piece.start = start
		piece.half = half
		piece.relative = {}
		for index, member in piece.members do
			piece.relative[index] = start:ToObjectSpace(member.CFrame)
		end
		piece.volume = 8 * half.X * half.Y * half.Z
		totalVolume += piece.volume

		local rotation = start.Rotation
		local centre = start.Position
		local rise = reach(rotation, half, UP)
		local low = centre.Y - rise - floor.Y
		local standing = math.clamp((centre.Y - floor.Y) / height, 0, 1)
		piece.delay = random:NextNumber(0, STAGGER)

		-- Which way it would go over: across its thin side, the side away
		-- from the blow, or else away from the blow, give or take
		local sideA, halfA, sideB, halfB = nil, 0, nil, 0
		for _, entry in {
			{ rotation.RightVector, half.X },
			{ rotation.UpVector, half.Y },
			{ rotation.LookVector, half.Z },
		} do
			local across = flat(entry[1])
			if across.Magnitude > 0.5 then
				if not sideA then
					sideA, halfA = across.Unit, entry[2]
				elseif not sideB then
					sideB, halfB = across.Unit, entry[2]
				end
			end
		end
		local towards
		if sideA and sideB and math.min(halfA, halfB) < THIN_SIDE * math.max(halfA, halfB) then
			towards = if halfA < halfB then sideA else sideB
			if towards:Dot(lean) < 0 then
				towards = -towards
			end
		else
			towards = CFrame.fromAxisAngle(UP, math.rad(random:NextNumber(-TOPPLE_SPREAD, TOPPLE_SPREAD)))
				:VectorToWorldSpace(lean)
		end

		local width = reach(rotation, half, towards)
		local tall = 2 * rise >= TOPPLE_RATIO * 2 * width
		if tall and low <= math.max(STANDING * height, ON_GROUND) then
			-- Over its bottom edge, the way it goes
			piece.mode = "topple"
			piece.pivot = Vector3.new(centre.X, floor.Y + low, centre.Z) + towards * width
			piece.axis = UP:Cross(towards)
			piece.angle = 0
			piece.speed = TOPPLE_KICK * random:NextNumber(0.8, 1.2)
			piece.pull = 3 * GRAVITY / (4 * math.max(rise, 0.25))
			lastDown = math.max(lastDown, piece.delay + toppleTime(piece.pull)
				+ math.sqrt(2 * math.max(low, 0) / GRAVITY) + 0.5)
		elseif low <= ON_GROUND then
			-- Too squat to go over, and on the ground already: the foot of it
			piece.mode = "rest"
			piece.resting = true
		else
			-- Loose, and falling
			piece.mode = "fall"
			local out = flat(centre - floor)
			local outward = if out.Magnitude > 0.05 then out.Unit else anyWay()
			piece.velocity = outward * between(OUT_SPEED)
				+ lean * (LEAN_SPEED * standing * random:NextNumber(0.6, 1))
				+ UP * random:NextNumber(0, POP)
			local heading = flat(piece.velocity)
			local roll = UP:Cross(if heading.Magnitude > 0.05 then heading.Unit else anyWay())
			piece.spin = (roll + random:NextUnitVector() * 0.5).Unit * between(SPIN) * (0.6 + 0.4 * standing)
			lastDown = math.max(lastDown, piece.delay + math.sqrt(2 * math.max(low, 0) / GRAVITY) + 0.5)
		end
		piece.position = centre
		piece.rotation = rotation
	end

	local fadeFrom = JOLT_TIME + math.min(lastDown, LAST_DOWN) + REST
	local ends = fadeFrom + FADE_TIME

	-- What a piece comes to rest on: the ground under it, looked through
	-- everything that is not -- this and every other defence, and the players
	local groundParams = RaycastParams.new()
	groundParams.FilterType = Enum.RaycastFilterType.Exclude
	groundParams.RespectCanCollide = true
	local ignore = { getFolder() }
	local placed = workspace:FindFirstChild(PLACED_FOLDER_NAME)
	if placed then
		table.insert(ignore, placed)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	groundParams.FilterDescendantsInstances = ignore

	local function groundUnder(point: Vector3, rise: number): number
		local top = math.max(point.Y, floor.Y) + rise + 2
		local hit = workspace:Raycast(
			Vector3.new(point.X, top, point.Z),
			-UP * (top - floor.Y + GROUND_REACH),
			groundParams
		)
		return if hit then hit.Position.Y else floor.Y
	end

	-- Every part in one list, piece by piece, for one BulkMoveTo a frame; how
	-- see-through each was to begin with, to fade from; and where each stood,
	-- for the blow
	local list, cframes, transparencies, starts = {}, {}, {}, {}
	for _, piece in pieces do
		for _, member in piece.members do
			table.insert(list, member)
			table.insert(transparencies, member.Transparency)
			table.insert(starts, member.CFrame)
		end
	end

	-- The ash, over the whole of it at once
	local ash = nil
	if not light then
		ash = Instance.new("Highlight")
		ash.FillColor = ASH_COLOR
		ash.FillTransparency = 1
		ash.OutlineTransparency = 1
		ash.DepthMode = Enum.HighlightDepthMode.Occluded
		ash.Adornee = debris
		ash.Parent = debris
		TweenService:Create(ash, TweenInfo.new(ASH_IN, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			FillTransparency = ASH_TINT,
		}):Play()
	end

	local holder, dust, landing = makeDust(floorFrame, size, DUST_COLOR:Lerp(ownColour(parts), DUST_OWN))
	local puff = math.round(DUST_COUNT * math.clamp(footprint / DUST_FULL_SIZE, 0.5, 1) * (if light then 0.5 else 1))
	local puffsLeft = if light then 0 else LANDING_PUFFS

	-- A big piece hitting the ground hard throws up a little dust where it hits
	local function landed(piece, at: Vector3)
		if puffsLeft <= 0 or piece.volume < BIG_PIECE * totalVolume then
			return
		end
		puffsLeft -= 1
		local across = math.clamp(2 * math.max(piece.half.X, piece.half.Z), 1, 6)
		holder.Size = Vector3.new(across, 0.2, across)
		holder.CFrame = CFrame.new(at + UP * 0.3)
		landing:Emit(LANDING_PUFF)
	end

	-- A loose piece, `dt` on: falling and turning, and on the ground,
	-- bouncing, sliding to a stop and rolling onto a face
	local function fall(piece, dt: number)
		local velocity = piece.velocity - UP * (GRAVITY * dt)
		local position = piece.position + velocity * dt
		local spin = piece.spin
		local rotation = piece.rotation
		local turning = spin.Magnitude
		if turning > 1e-4 then
			rotation = CFrame.fromAxisAngle(spin / turning, turning * dt) * rotation
		end

		local rise = reach(rotation, piece.half, UP)
		local ground = piece.ground or floor.Y
		local above = position.Y - rise - ground
		-- Coming down to where it stood: what it will land on, found the once
		if not piece.ground and above < 0.5 then
			piece.ground = groundUnder(position, rise)
			above = position.Y - rise - piece.ground
		end

		local touching = above <= 0.02
		if above < 0 then
			position += UP * -above
			if velocity.Y < 0 then
				local hit = -velocity.Y
				if hit > BOUNCE_MIN then
					velocity = Vector3.new(velocity.X, hit * RESTITUTION, velocity.Z)
					spin *= BOUNCE_SPIN
					if hit >= IMPACT_SPEED then
						landed(piece, position - UP * rise)
					end
				else
					velocity = Vector3.new(velocity.X, 0, velocity.Z)
				end
			end
		end

		local flatNow = false
		if touching then
			local keep = math.exp(-FRICTION * dt)
			velocity = Vector3.new(velocity.X * keep, velocity.Y, velocity.Z * keep)
			spin *= math.exp(-SPIN_DAMP * dt)
			rotation, flatNow = settle(rotation, SETTLE_RATE * dt)
		end

		piece.velocity, piece.position, piece.spin, piece.rotation = velocity, position, spin, rotation
		if touching and flatNow and velocity.Magnitude < AT_REST and spin.Magnitude < AT_REST then
			piece.resting = true
		end
	end

	-- A standing piece, `dt` on: going over its edge, and let go once it is
	-- far enough over to fall the rest of the way loose
	local function topple(piece, dt: number)
		piece.speed += piece.pull * math.sin(piece.angle + TOPPLE_BIAS) * dt
		piece.angle += piece.speed * dt
		if piece.angle < TOPPLE_RELEASE then
			return
		end

		local pivot = piece.pivot
		local body = CFrame.new(pivot) * CFrame.fromAxisAngle(piece.axis, piece.angle) * CFrame.new(-pivot) * piece.start
		piece.mode = "fall"
		piece.position = body.Position
		piece.rotation = body.Rotation
		piece.velocity = piece.axis:Cross(body.Position - pivot) * piece.speed
		piece.spin = piece.axis * piece.speed
	end

	local function bodyOf(piece): CFrame
		if piece.mode == "topple" then
			local pivot = piece.pivot
			return CFrame.new(pivot) * CFrame.fromAxisAngle(piece.axis, piece.angle) * CFrame.new(-pivot) * piece.start
		elseif piece.mode == "fall" then
			return CFrame.new(piece.position) * piece.rotation
		end
		return piece.start
	end

	local joltAxis = UP:Cross(lean)
	local shownJolt = nil
	local fallen = false -- given way yet
	local stopped = false -- every piece at rest, so nothing more to move
	local fading = false
	local fadeStep = 0

	live += 1
	local began = os.clock()
	local connection
	connection = RunService.Heartbeat:Connect(Profiler.wrap("Defence.Collapse", function(frameTime: number)
		local t = os.clock() - began
		if t >= ends or not debris.Parent then
			connection:Disconnect()
			live -= 1
			debris:Destroy()
			-- Once the last of the dust has thinned away
			task.delay(DUST_LIFE.Max, function()
				holder:Destroy()
			end)
			return
		end

		-- 1. The blow: each jolt held, so written only as it comes
		if t < JOLT_TIME then
			local jolt = JOLTS[1]
			for _, step in JOLTS do
				if t >= step.at then
					jolt = step
				end
			end
			if jolt ~= shownJolt then
				shownJolt = jolt
				local moved = CFrame.new(floor - UP * (jolt.drop * height))
					* CFrame.fromAxisAngle(joltAxis, math.rad(jolt.tip))
					* CFrame.new(-floor)
				for index, start in starts do
					cframes[index] = moved * start
				end
				workspace:BulkMoveTo(list, cframes, Enum.BulkMoveMode.FireCFrameChanged)
			end
			return
		end

		-- 2. Falling apart, in a puff of dust
		if not fallen then
			fallen = true
			dust:Emit(puff)
			if not heard then
				playSound()
			end
		end

		if not stopped then
			local since = t - JOLT_TIME
			local left = math.min(frameTime, MAX_FRAME)
			while left > 1e-6 do
				local dt = math.min(left, MAX_STEP)
				left -= dt
				for _, piece in pieces do
					if not piece.resting and since >= piece.delay then
						if piece.mode == "topple" then
							topple(piece, dt)
						else
							fall(piece, dt)
						end
					end
				end
			end

			local index = 0
			local still = true
			for _, piece in pieces do
				local body = bodyOf(piece)
				for _, relative in piece.relative do
					index += 1
					cframes[index] = body * relative
				end
				if not piece.resting then
					still = false
				end
			end
			workspace:BulkMoveTo(list, cframes, Enum.BulkMoveMode.FireCFrameChanged)
			-- All down, or as down as it is getting: nothing more to move
			stopped = still or t >= fadeFrom + FADE_TIME * 0.5
		end

		-- 3. Rubble, fading away in steps, so each part is written a handful of
		-- times rather than every frame
		if t >= fadeFrom then
			if not fading then
				fading = true
				-- Shadows go first: a fading part still casts a whole one
				for _, member in list do
					member.CastShadow = false
				end
			end
			local fade = math.clamp((t - fadeFrom) / FADE_TIME, 0, 1)
			local step = math.floor(fade * FADE_STEPS)
			if step ~= fadeStep then
				fadeStep = step
				local amount = step / FADE_STEPS
				for position, member in list do
					local from = transparencies[position]
					member.Transparency = from + (1 - from) * amount
				end
				if ash then
					ash.FillTransparency = ASH_TINT + (1 - ASH_TINT) * amount
				end
			end
		end
	end))
end

return playCollapse
