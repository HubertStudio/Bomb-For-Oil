--!nonstrict

--[=[
	Draws the shots a tower is firing.

	The server never sends a shot. It says only who a tower is aiming at, and
	only when that changes -- a tower firing ten times a second at the same
	zombie is one message. The cadence is re-run here off the part's FireRate
	attribute, so the shots are simulated but the target is not guessed at.

	Where the barrel faces is guessed at, so it is never caught turning: a shot
	waits until the barrel is round on its zombie, and once the shot that kills
	a zombie has gone the barrel is already turning to the one the server will
	pick next (the nearest in range, as its Turret picks). An idle tower
	follows the nearest zombie coming, so the first shot is not a turn either.

	Shots home onto where the zombie is being drawn, not where the server last
	said it was: the client interpolates NPC positions, and a shot flying at
	the raw network position lands visibly behind a moving target.

	Purely cosmetic. Damage was applied on the server the moment the shot was
	taken, so a shot arriving is a picture of something that already happened.
]=]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LightningBolt = shared("LightningBolt")
local NPCController = shared("NPCController")
local NetworkRemotes = shared("NetworkRemotes")
local Spr = shared("Spr")
local PlacedDefenceController = shared("PlacedDefenceController")
local ShotConfig = shared("ShotConfig")
local RecentBlasts = shared("RecentBlasts")
local Trap = shared("Trap")
local Profiler = shared("Profiler")
local SoundController = shared("SoundController")
local InstantSound = shared("InstantSound")
local ShotEffects = shared("ShotEffects")
local BowRig = shared("BowRig")

-- The debug profiler: Update timed in its parts -- the towers, the chain
-- bolts, the shots in the air and the one BulkMoveTo moving barrels and shots
local PROFILING = Profiler.enabled

local FOLDER_NAME = "Projectiles"

--[=[
	What each defence's shot looks like.

	How it flies is not here: speed, arc and flight cap live in ShotConfig,
	shared with the server so a mortar's blast lands with its shell instead of
	at the moment the trigger was pulled.

	The arrow's and the canon ball's streaks, and the bursts they go off and
	land with, are ShotEffects', by the defence's name: launchShot starts them
	and the shots' loop in Update keeps them with their shot.
]=]
local LOOKS = {
	-- The authored arrow, from ReplicatedStorage.Assets.Projectiles.ArcherTower,
	-- with a folder per level holding that level's arrow. The plain part below
	-- is only the fallback for a place that does not have it.
	ArcherTower = {
		templates = { "ArcherTower" },
		size = Vector3.new(0.15, 0.15, 1.6),
		color = Color3.fromRGB(255, 236, 170),
		shape = Enum.PartType.Block,
	},

	-- The authored ball from Assets.Projectiles.Canon, laid out like the
	-- arrow's; the plain part is the fallback. Flown `scale` times the size it
	-- was built at: at 0.6 studs across it was a dark speck in the air.
	Canon = {
		templates = { "Canon" },
		size = Vector3.new(0.7, 0.7, 0.7),
		color = Color3.fromRGB(90, 90, 95),
		shape = Enum.PartType.Ball,
		scale = 1.6,
	},

	-- A tracer round: small, and stretched along its flight so a stream of
	-- them reads as a line of fire rather than a row of dots
	MachineGun = {
		size = Vector3.new(0.05, 0.05, 1.8),
		color = Color3.fromRGB(255, 214, 120),
		shape = Enum.PartType.Block,
		-- Fast enough fire that a few guns keep a lot of rounds up at once:
		-- more spares kept than MAX_SPARE_SHOTS
		maxSpare = 300,
	},

	-- Not a projectile at all: an arc of lightning from the muzzle to whatever
	-- is being shot. `bolt` is what tells spawnShot to draw one instead of
	-- throwing a part, so the tesla tower runs the same targeting and cadence as
	-- every other defence and only the drawing differs.
	TeslaTower = {
		bolt = {
			partCount = 14,
			thickness = 0.7,
			spread = 1.6,
			color = Color3.fromRGB(120, 200, 255),
			animationSpeed = 8,
			pulseSpeed = 12,
			pulseLength = 1.2,
			fadeLength = 0.3,
			-- How long each arc hangs before it is torn down
			life = 0.18,

			-- Drawn from the links the server sends rather than on the local
			-- cadence: which zombies a chain forks to is decided there, and no
			-- amount of guessing here would land on the same ones.
			chained = true,
		},
	},

	-- The authored shell from Assets.Projectiles.Mortar, laid out like the
	-- arrow's. The fallback is a heavy plain shell, big enough to read against
	-- the sky at the top of its arc, and lit so it stays readable against dark
	-- ground on the way down.
	Mortar = {
		templates = { "Mortar" },
		size = Vector3.new(2.6, 2.6, 2.6),
		color = Color3.fromRGB(255, 130, 30),
		shape = Enum.PartType.Ball,
		glow = { brightness = 5, range = 22 },
	},
}

-- Defences whose shots the server sends one by one (DefenceShot), the moment
-- each is thrown, rather than this client firing them on the tower's cadence:
-- a mortar is slow enough that a guessed cadence visibly missed shells whose
-- damage still landed
local SYNCED = { Mortar = true }

local DEFAULT_LOOK = {
	size = Vector3.new(0.3, 0.3, 0.9),
	color = Color3.fromRGB(255, 255, 255),
	shape = Enum.PartType.Block,
}

-- A shot that never reaches anything -- target died mid-flight, or ran -- is
-- dropped after this long rather than chasing forever.
--
-- Must stay above the longest maxFlight in ShotConfig, or a slow shell would be
-- deleted in mid-air before it ever landed. The mortar's is 4 seconds.
local MAX_LIFETIME = 6

-- How far rounds from several Shooting attachments bend in toward the target's
-- centre: 0 keeps them perfectly parallel, 1 meets them all on one point
local MULTI_BARREL_CONVERGE = 0.25

--[=[
	The turret rig a defence model may carry.

	FixPart is the base and does not move. MobilePart is the barrel: it turns to
	face what is being shot at, pivoting about the point where its Rotate1 meets
	the base's Rotate2, and shots leave from its Shooting attachment.

	All optional. A defence without them simply does not turn, and fires from
	the top of its volume.
]=]
local MOBILE_PART_NAME = "MobilePart"
local BASE_PART_NAME = "FixPart"
local MUZZLE_ATTACHMENT = "Shooting"
-- A barrel whose rounds are BIG_SHOT_SCALE times the size (the level 4
-- machine gun's big gun). Only a plain-part round grows: an authored shot
-- model is pooled by its template, and flies at its own size.
local BIG_MUZZLE_ATTACHMENT = "ShootingBig"
local BIG_SHOT_SCALE = 3
-- Both spellings, because models exist with each. The first is canonical -- it
-- is what a new model should use -- and the rest are accepted so a rig is not
-- silently inert over a letter.
local MOBILE_PIVOT_ATTACHMENTS = { "Rotate1", "Rotation1" }
local BASE_PIVOT_ATTACHMENTS = { "Rotate2", "Rotation2" }

-- The mortar aims differently to everything else: the whole model swings on Y so
-- the barrel points at the target, and the barrel alone elevates on Z. Named
-- here because the aim has to branch on it.
local MORTAR = "Mortar"

-- The machine gun (its Defence attribute, and its LOOKS key). The zombie it is
-- firing on is told so, for its next shot's worth of time and MACHINE_GUN_GRACE
-- on top, so the hits that come in for it can be told from a blaster's: only a
-- machine gun's make a zombie stagger (BaseRenderer:Flinch).
local MACHINE_GUN = "MachineGun"
local MACHINE_GUN_GRACE = 0.3

-- What each tower fires with (SoundCatalog), from the tower. `burst` is for a
-- gun firing many rounds a second: the seconds one of its sounds covers, so a
-- tower plays it again once that has run out rather than once a round -- and
-- stops it when the gun stops, rather than letting it rattle on to its end
-- (BURST_SLACK).
-- `ready` keeps it loaded on each tower from the moment it stands, played
-- again from there with its takes in turn (InstantSound.at): heard the moment
-- the shot is, where a new copy for each shot is a moment loading first --
-- `copies` of each take (1), for a tower firing again before its last shot
-- has died away. `volume` is times its catalog volume. `heardMax`: no more of
-- it heard, from any tower of the kind, while this many are sounding within
-- earshot. The tesla tower's strike sound goes with its chain strike
-- (Projectile.Chain).
local SHOT_SOUNDS = {
	ArcherTower = { name = "ArcherShoot", ready = true, volume = 2.4 },
	-- Up to three shots a second, 0.3 s each: a second copy, so a slowed one
	-- is never cut off by the next. Its blast three times as loud as the
	-- catalog had it before its tail was cut: the cut is put in quieter (0.32
	-- against 0.55, with little quiet tail left to average in), so raised to
	-- match. However many are firing, no more than three are heard booming at
	-- once.
	Canon = { name = "CanonShoot", ready = true, copies = 2, volume = 5.15, heardMax = 3 },
	Mortar = { name = "MortarShoot", ready = true, volume = 2.8 },
	-- Kept ready, so its burst starts with the gun and can be stopped with it.
	-- However many are firing, no more than three are heard rattling at once.
	MachineGun = { name = "MachineGunShoot", ready = true, burst = 1.7, volume = 3, heardMax = 3 },
}
-- A burst's sound runs on this many seconds past the round its gun had due
-- next -- a frame or two late, or a quick turn onto the next zombie, do not
-- stop it -- then fades out over BURST_FADE: the gun has stopped
local BURST_SLACK = 0.15
local BURST_FADE = 0.15
local SHOT_SOUND_CAPS = { gap = 0.04, max = 6, pitch = 0.06 }
-- What each one plays by: those, at its own volume, kept to its own heardMax
for _, shotSound in SHOT_SOUNDS do
	shotSound.caps = table.clone(SHOT_SOUND_CAPS)
	shotSound.caps.volume = shotSound.volume
	shotSound.caps.heardMax = shotSound.heardMax
end
local ZAP_SOUND_CAPS = { gap = 0.05, max = 4, pitch = 0.1 }
-- The tesla tower's strike -- the Tesla gun's shot sound -- and its big
-- discharge, this many times as loud as the catalog plays them; where the
-- Tesla gun strikes keeps the zap, by ZAP_SOUND_CAPS. The strike is heard with
-- every one, however close together and however many towers: nothing holds
-- it back (SoundController:Play's `stack`).
local TESLA_TOWER_VOLUME = 2
local TOWER_ZAP_SOUND = "TeslaGunShoot"
local TOWER_ZAP_SOUND_CAPS = { pitch = 0.1, volume = TESLA_TOWER_VOLUME, stack = true }
local BIG_ARC_SOUND_CAPS = { gap = 0.5, max = 1, volume = TESLA_TOWER_VOLUME }
-- A chain forking to this many zombies or more gets the big discharge as well
local BIG_ARC_LINKS = 3

-- How far the barrel elevates, in degrees, mapped across the tower's own range:
-- the first at point blank, the second at maximum range. Tilted on the
-- MobilePart's own Z, about its pivot point.
--
-- Level for something standing on top of it, tilting further the further out
-- the target is. Negate both to flip a mortar that leans the wrong way.
local MORTAR_PITCH_NEAR = 0
local MORTAR_PITCH_FAR = -20

-- Set on a model whose parts are posed here every frame. The wobble of its
-- prompt being held is then handed over on HOLD_WOBBLE (a CFrame, the world
-- transform it is rocked by) to fold into the pose, rather than the model being
-- moved by PromptHighlightController and the two undoing each other.
local POSED_RIG_ATTRIBUTE = "PosedRig"
local HOLD_WOBBLE_ATTRIBUTE = "HoldWobble"

-- How the aim eases onto a new heading.
--
-- The angles are sprung, not the CFrames. Springing a part's CFrame moves each
-- piece of a barrel independently, so an assembly comes apart while it travels
-- and snaps together when it settles. One angle, rebuilt into a rigid pose every
-- frame, cannot do that.
--
-- Critically damped: a gun that overshoots its target and swings back has missed.
local AIM_DAMPING = 1
local AIM_FREQUENCY = 6

-- Fallback only: the top of the server's collision volume, used until the
-- visual model exists and for defences with no muzzle of their own
local MUZZLE_HEIGHT_FRACTION = 0.5

-- What is spent on towers nobody is looking at.
--
-- A barrel further than AIM_DISTANCE from the camera, or off the screen, is not
-- turned: posing one moves every part of it, every frame. It eases back onto
-- its target the moment it is near and in view again. A tower further than
-- SHOT_DRAW_DISTANCE draws none of the shots it fires on its own cadence --
-- damage is the server's either way, so this is only what is drawn.
local AIM_DISTANCE = 150
local SHOT_DRAW_DISTANCE = 220
-- Inside AIM_DISTANCE, a barrel further than AIM_NEAR from the camera is
-- turned AIM_FAR_RATE times a second rather than every frame: with a hundred
-- defences tracking a wave, the barrels' parts were most of what moved
local AIM_NEAR = 60
local AIM_FAR_RATE = 20
-- How far off the edge of the screen still counts as on it, in pixels, so a
-- barrel just out of frame is already pointing the right way as it comes in
local ON_SCREEN_MARGIN = 120
-- A barrel whose angles moved less than this since it was last posed is left
-- where it is: a turret held on a standing target stops costing anything
local SETTLED_ANGLE = 1e-3

-- How quickly each kind of barrel swings onto a new heading: its spring's
-- frequency in hertz, AIM_FREQUENCY for anything not listed. A machine gun
-- fires every few hundredths of a second, so it comes round a touch faster.
local AIM_FREQUENCIES = { MachineGun = 8, Canon = 7 }

-- A shot is not drawn until the barrel points within this of what it is shot
-- at: it waits for the turn rather than leaving sideways out of a barrel still
-- swinging round -- for at most MAX_ALIGN_WAIT, after which it goes regardless
local ALIGN_TOLERANCE = math.rad(6)
local MAX_ALIGN_WAIT = 0.35

-- A defence only just put down is still dropping in (or thrown there first,
-- playThrow), and its barrel cannot turn until it has landed: shots wait for
-- that too, then for the turn -- for at most PLACE_WAIT, in case its model
-- never comes
local PLACE_WAIT = 3

--[=[
	Who a tower will shoot next, guessed here so its barrel is already round on
	them by the time the server says so. The server's Turret holds its mark
	while it lives and is in range, then takes the nearest in range; so once the
	shot that kills the mark has gone, the barrel turns to the nearest other
	zombie in range. With no mark at all it follows the nearest zombie up to
	IDLE_REACH studs past its range, so one walking in is met head on. Picked
	again every PREDICT_INTERVAL seconds.
]=]
local PREDICT_INTERVAL = 0.25
local IDLE_REACH = 12

-- A hit that came in this soon before the word that a tower has marked its
-- zombie is that tower's first shot at it: the server takes it as it marks,
-- and the two messages can arrive either way round
local RETARGET_HIT_WINDOW = 0.06

-- The tag BarracksService puts on placed defence parts: every tower is tracked
-- from the moment it stands, so an idle one can already be watching
local PLACED_TAG = "PlacedDefence"

local Projectile = {}

-- [towerPart] = { targetId, sinceShot, interval }
local towers = {}

-- In flight: { part, targetId, elapsed }
local active = {}

-- Lightning arcs currently drawn, with the endpoints they are attached to
local bolts = {}

-- [look] = plain parts waiting to be reused, so a steady stream of shots does
-- not churn instances at ten a second per tower. One pool per look, so a reused
-- part is already dressed for it and nothing about it changes but its CFrame.
local pools = {}

-- Where a spare shot waits: still in the world, just far out of sight. Taking
-- it out of the workspace and putting it back on every shot made the renderer
-- drop it and build it again each time; parked, reusing one is only a move.
-- Up rather than down: under FallenPartsDestroyHeight a model's welded parts
-- would be deleted.
local PARK_CFRAME = CFrame.new(0, 1e5, 0)

-- Shots in the air are only moved while they could be seen: in front of the
-- camera and inside its view, give or take SHOT_VIEW_MARGIN, or within
-- SHOT_ALWAYS_NEAR of it, where the smallest turn brings one in. One out of
-- sight is parked once and left there, its flight still timed so it lands when
-- it would have, and is put back where it should be the frame it comes into
-- view. Most of a night's shots are behind a first-person camera, and every one
-- moved is its share of the BulkMoveTo.
local SHOT_VIEW_MARGIN = math.rad(10)
local SHOT_ALWAYS_NEAR = 20

-- Spare shots kept per look (or per shot model), unless the look sets its own
-- `maxSpare`; past this a finished shot is
-- destroyed instead of parked. Above what normal play keeps in the air at once,
-- so it is only reached after an unusual burst -- whose leftovers then do not
-- sit in the world for the rest of the session.
local MAX_SPARE_SHOTS = 64

-- [spec] = lightning arcs waiting to be reused, switched off rather than
-- destroyed, so a tesla's every strike is not a fresh set of parts
local boltPools = {}
-- Spare arcs kept per kind; past this they are destroyed as before
local MAX_SPARE_BOLTS = 24

-- Reused across frames for BulkMoveTo rather than rebuilt each time
local bulkParts = {}
local bulkCFrames = {}

-- Counts Update's frames: what a tower posed this frame is stamped with, so
-- its bow (BowRig) is not placed a second time on its own
local frameNumber = 0

-- The camera as this frame's Update found it, for shotInView: where it is,
-- which way it looks, and the squared cosine of how far off that a shot can be
-- and still be seen -- nil when nothing is ruled out
local viewPosition = Vector3.zero
local viewLook = Vector3.zAxis
local viewCosSq: number? = nil

-- Whether a shot at `position` could be on screen (SHOT_VIEW_MARGIN)
local function shotInView(position: Vector3): boolean
	if not viewCosSq then
		return true
	end

	local offset = position - viewPosition
	local distSq = offset:Dot(offset)
	if distSq <= SHOT_ALWAYS_NEAR * SHOT_ALWAYS_NEAR then
		return true
	end

	local along = offset:Dot(viewLook)
	return along > 0 and along * along >= viewCosSq * distSq
end

local folder = nil

local function getFolder(): Folder
	if folder and folder.Parent then
		return folder
	end

	folder = workspace:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = workspace
	end

	return folder
end

--[=[
	A part to fly, dressed for the defence that fired it.

	Dressed once, when it is built: each look has its own pool, so a part taken
	from it is already that look and is only moved.
]=]
local function acquirePart(look): BasePart
	local pool = pools[look]
	local part = pool and table.remove(pool)
	if part and part.Parent then
		return part
	end

	part = Instance.new("Part")
	part.Name = "Shot"
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Shape = look.shape
	part.Size = look.size
	part.Color = look.color

	-- Neon makes a part look lit; only a light actually casts onto the
	-- ground it is falling toward
	if look.glow then
		local glow = Instance.new("PointLight")
		glow.Name = "Glow"
		glow.Shadows = false
		glow.Color = look.color
		glow.Brightness = look.glow.brightness
		glow.Range = look.glow.range
		glow.Parent = part
	end

	part.CFrame = PARK_CFRAME
	part.Parent = getFolder()
	return part
end

-- [look] = its rounds at BIG_SHOT_SCALE, for a ShootingBig barrel: a look of
-- their own, so they are built at that size and pooled apart
local bigLooks = {}

local function bigLookOf(look)
	local big = bigLooks[look]
	if not big then
		big = table.clone(look)
		big.size = look.size * BIG_SHOT_SCALE
		bigLooks[look] = big
	end
	return big
end

local function releasePart(part: BasePart, look)
	local pool = pools[look]
	if not pool then
		pool = {}
		pools[look] = pool
	end

	-- Full: one burst's leftovers are not kept parked for the whole session
	if #pool >= (look.maxSpare or MAX_SPARE_SHOTS) then
		part:Destroy()
		return
	end

	part.CFrame = PARK_CFRAME
	table.insert(pool, part)
end

-- The folder of authored shot models: ReplicatedStorage.Assets.Projectiles
local function templatesFolder(): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	return assets and assets:FindFirstChild("Projectiles")
end

-- [look] = the template it resolved to, or false once it is known to have none
local resolvedTemplates = {}

-- [template] = spare clones of it, ready to fly again
local templatePools = {}

local warnedTemplate = {}

-- The shot model itself inside a holder: the holder if it is one, otherwise the
-- first part or model it contains
local function shotModelIn(holder: Instance): Instance?
	if holder:IsA("BasePart") or holder:IsA("Model") then
		return holder
	end
	for _, child in holder:GetChildren() do
		if child:IsA("BasePart") or child:IsA("Model") then
			return child
		end
	end
	return nil
end

--[=[
	The authored model a shot flies as, or nil to draw the plain part.

	Laid out like the defences: Assets.Projectiles.<Defence>.<level>, the level
	folder holding that level's shot under whatever name. A defence whose entry
	is the model itself, with no level folders, uses it at every level; a level
	with no folder of its own falls back to level 1's.

	Looked up once per defence and level. Missing warns once, and the shot falls
	back to the plain part rather than the defence going quiet.
]=]
local function templateFor(look, level: number?): Instance?
	if not look.templates then
		return nil
	end

	local key = tostring(look.templates[1]) .. "@" .. tostring(level)
	local cached = resolvedTemplates[key]
	if cached ~= nil then
		return cached or nil
	end

	local folder = templatesFolder()
	local found = nil
	if folder then
		for _, name in look.templates do
			local entry = folder:FindFirstChild(name)
			if entry then
				local holder = entry:FindFirstChild(tostring(level or 1)) or entry:FindFirstChild("1")
				found = if holder then shotModelIn(holder) else shotModelIn(entry)
				if found then
					break
				end
			end
		end
	end

	if not found and not warnedTemplate[key] then
		warnedTemplate[key] = true
		warn(("Projectile: no shot model at ReplicatedStorage.Assets.Projectiles.%s.%s -- drawing a plain part"):format(
			table.concat(look.templates, "/"),
			tostring(level or 1)
		))
	end

	resolvedTemplates[key] = found or false
	return found
end

-- The part a shot model is flown by: the part itself, or the model's primary
-- part, or failing that its first part -- the same choice acquireTemplate makes
local function moverOf(template: Instance): BasePart?
	if template:IsA("BasePart") then
		return template
	end
	local model = template :: Model
	return model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
end

-- [template] = the turn worked out for it, so the measuring happens once
local offsets = {}

--[=[
	Which way a template points, as a turn applied to every pose it is given.

	A shot is posed facing along -Z, the way CFrame.lookAt faces. The template
	says how it was built with an Orientation attribute, a Vector3 in degrees,
	read the way Studio's Orientation box is -- the same attribute the defence
	models carry, but all three axes, since an arrow can be built pitched as
	well as turned.

	Without one, the arrow's longest axis is taken as the way it points: an
	arrow is longest down its shaft. That cannot tell the tip from the tail, so
	the attribute is the real answer and always wins.
]=]
local function templateOffset(template: Instance): CFrame
	local cached = offsets[template]
	if cached then
		return cached
	end

	local offset = CFrame.identity
	local authored = template:GetAttribute("Orientation")

	if typeof(authored) == "Vector3" then
		offset = CFrame.fromOrientation(math.rad(authored.X), math.rad(authored.Y), math.rad(authored.Z))
	elseif typeof(authored) == "number" then
		-- Yaw alone, as the defence models allow
		offset = CFrame.Angles(0, math.rad(authored), 0)
	else
		local mover = moverOf(template)
		if mover then
			-- Every part's corners, in the flying part's own frame
			local frame = mover.CFrame
			local low = Vector3.one * math.huge
			local high = -low

			local parts = if template:IsA("BasePart") then { template } else {}
			if not template:IsA("BasePart") then
				for _, descendant in template:GetDescendants() do
					if descendant:IsA("BasePart") then
						table.insert(parts, descendant)
					end
				end
			end

			for _, part in parts do
				local half = part.Size / 2
				for _, sx in { -1, 1 } do
					for _, sy in { -1, 1 } do
						for _, sz in { -1, 1 } do
							local corner = frame:PointToObjectSpace(
								part.CFrame:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz))
							)
							low = low:Min(corner)
							high = high:Max(corner)
						end
					end
				end
			end

			local size = high - low

			if size.X >= size.Y and size.X >= size.Z then
				-- Built down X: a quarter turn about Y puts +X where -Z was
				offset = CFrame.Angles(0, math.rad(90), 0)
			elseif size.Y >= size.Z then
				-- Built standing up: tipped forward so +Y points the way it flies
				offset = CFrame.Angles(math.rad(-90), 0, 0)
			end
			-- Built down Z already faces the way it flies
		end
	end

	offsets[template] = offset
	return offset
end

-- [template] = how far it reaches behind its flying part, along its flight
local tails = {}

--[=[
	How far a template reaches behind the part it is flown by, along its
	flight, in studs as it was built: where an arrow's nock is, behind its
	head, so its streak (ShotEffects) runs from there and not through it.

	Measured once, in the frame a shot is posed in (`offset`, templateOffset):
	every corner of every part, the furthest back of them.
]=]
local function tailOf(template: Instance, offset: CFrame): number
	local cached = tails[template]
	if cached then
		return cached
	end

	local mover = moverOf(template)
	local back = 0
	if mover then
		-- The flight's frame at the flying part: ahead is -Z, so behind is +Z
		local frame = mover.CFrame * offset:Inverse()
		local parts = if template:IsA("BasePart") then { template } else {}
		if not template:IsA("BasePart") then
			for _, descendant in template:GetDescendants() do
				if descendant:IsA("BasePart") then
					table.insert(parts, descendant)
				end
			end
		end
		for _, part in parts do
			local half = part.Size / 2
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local corner = frame:PointToObjectSpace(
							part.CFrame:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz))
						)
						back = math.max(back, corner.Z)
					end
				end
			end
		end
	end

	tails[template] = back
	return back
end

--[=[
	A copy of `template` ready to fly: the part that is moved, and the whole of
	it, which is what goes back to the pool. `scale` (1 if not given) is the
	size it flies at, times the size it was built at -- the same for every
	copy of one template, since a look's scale does not change.

	A model is flown by its primary part. Everything else in it is welded to
	that and unanchored, so moving the one anchored part carries the rest.
]=]
local function acquireTemplate(template: Instance, scale: number?): (BasePart?, Instance?)
	-- Parked, still in the world: taken as it is and only moved
	local spare = templatePools[template] and table.remove(templatePools[template])
	if spare and spare.Parent then
		local mover = if spare:IsA("BasePart") then spare else (spare :: Model).PrimaryPart
		if mover then
			return mover, spare
		end
	end

	local copy = template:Clone()
	if scale and scale ~= 1 then
		if copy:IsA("Model") then
			copy:ScaleTo(copy:GetScale() * scale)
		elseif copy:IsA("BasePart") then
			copy.Size *= scale
		end
	end
	local mover: BasePart? = nil

	if copy:IsA("BasePart") then
		mover = copy
	else
		local model = copy :: Model
		mover = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
		if not mover then
			copy:Destroy()
			return nil, nil
		end
		model.PrimaryPart = mover

		-- Held to the flying part by Welds with their offsets written in, read
		-- off the copy as it was built -- not WeldConstraints. One made outside
		-- the Workspace (this copy is not parented yet, and is moved before it
		-- is) can snap its part onto the flying one when it goes in: an arrow's
		-- head sunk into the middle of its shaft, flying with no tip. Any joint
		-- the model came with goes first, so nothing pulls against these.
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("WeldConstraint") or descendant:IsA("JointInstance") then
				descendant:Destroy()
			end
		end
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BasePart") and descendant ~= mover then
				local weld = Instance.new("Weld")
				weld.Part0 = mover
				weld.Part1 = descendant
				weld.C0 = mover.CFrame:ToObjectSpace(descendant.CFrame)
				weld.Parent = descendant
				descendant.Anchored = false
			end
		end
	end

	for _, descendant in copy:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.CastShadow = false
			descendant.Massless = true
		end
	end
	if copy:IsA("BasePart") then
		copy.CanCollide = false
		copy.CanQuery = false
		copy.CanTouch = false
		copy.CastShadow = false
	end

	if not mover then
		copy:Destroy()
		return nil, nil
	end

	mover.Anchored = true
	mover.CFrame = PARK_CFRAME
	copy.Parent = getFolder()
	return mover, copy
end

-- Puts a shot away, whichever kind it is: parked out of sight, not removed
local function releaseShot(shot)
	if shot.template then
		local pool = templatePools[shot.template]
		if not pool then
			pool = {}
			templatePools[shot.template] = pool
		end

		if #pool >= (shot.look.maxSpare or MAX_SPARE_SHOTS) then
			shot.root:Destroy()
			return
		end

		shot.part.CFrame = PARK_CFRAME
		table.insert(pool, shot.root)
	else
		releasePart(shot.part, shot.look)
	end
end

--[=[
	Where a zombie is currently being drawn, or nil if it is gone.

	Reads the client NPC system's interpolated position -- the same value its
	model is posed at this frame.
]=]
local function targetPosition(netId: number): Vector3?
	local system = NPCController:GetSystem()
	local entity = system and system.entities and system.entities[netId]

	if not entity then
		return nil
	end

	-- Where the client drew it, not where the server thinks it is.
	--
	-- A server NPC keeps the Y it spawned at for its whole life: only X and Z are
	-- replicated, and the renderer resolves the height itself by raycasting the
	-- ground under the model. Those two agree only on flat ground level with the
	-- spawn pad. Up a ramp, on a slope, anywhere raised, the replicated position
	-- is the height the zombie started at while the model is somewhere above it
	-- -- so a tower fires at where the data is rather than at what is on screen,
	-- and the shots go under the target.
	--
	-- lastPosition is the pivot the renderer actually moved the model to this
	-- frame, ground offset and all, which is the thing being aimed at.
	local render = entity.render
	if render and render.lastPosition then
		return render.lastPosition
	end

	-- Nothing drawn yet -- the model is still waiting its turn in the spawn
	-- stagger, so the replicated position is the best there is
	return entity.position
end

-- Faster than this a zombie's step is a correction (a resync, a knockback),
-- not a walk, and is not led
local MAX_LEAD_SPEED = 40

-- The defences whose shots are aimed ahead of a walking zombie (launchShot).
-- Not the machine gun: its stream stays on where the zombie is.
local LEADS = { ArcherTower = true, Canon = true }

--[=[
	How zombie `netId` is being drawn walking, flat: across its current leg
	-- from where it was drawn when the last update came to where that update
	put it, over the gap between updates (NPCSystem's interpolation). Zero
	once the leg has run out and it is waiting on the next, or with no leg.
]=]
local function targetVelocity(netId: number): Vector3
	local system = NPCController:GetSystem()
	local entity = system and system.entities and system.entities[netId]
	if not entity then
		return Vector3.zero
	end

	local from, to = entity.prevPosition, entity.targetPosition
	local interval, start = entity.interpInterval, entity.interpStart
	if not (from and to and interval and start) or interval <= 0 or os.clock() - start > interval * 1.5 then
		return Vector3.zero
	end

	local velocity = Vector3.new(to.X - from.X, 0, to.Z - from.Z) / interval
	return if velocity.Magnitude <= MAX_LEAD_SPEED then velocity else Vector3.zero
end

-- The zombie an arc just landed on locks up and shakes (BaseRenderer
-- :Electrocute), drawn alongside the arc rather than waiting on the damage
-- update, which says nothing about what did the damage
-- The zombie `netId` is under a machine gun's fire, as of now, for `interval`
-- (the time to its next shot) and MACHINE_GUN_GRACE on top
local function markMachineGunned(netId: number?, interval: number)
	if not netId then
		return
	end
	local system = NPCController:GetSystem()
	local entity = system and system.entities and system.entities[netId]
	local render = entity and entity.render
	if render then
		render.machineGunnedUntil = os.clock() + interval + MACHINE_GUN_GRACE
	end
end

local function electrocute(netId: number)
	local system = NPCController:GetSystem()
	local entity = system and system.entities and system.entities[netId]
	local render = entity and entity.render
	if render and render.Electrocute then
		render:Electrocute()
	end
end

local function entityOf(netId: number?)
	if not netId then
		return nil
	end
	local system = NPCController:GetSystem()
	local entities = system and system.entities
	return entities and entities[netId]
end

--[=[
	Every hit a zombie takes, from the server's one-per-hit health updates:
	how many it has taken, when the last came in, and its health as of then.
	Keyed by the entity rather than its net id, which is handed on to the next
	zombie once this one is gone.
]=]
local hitCount = setmetatable({}, { __mode = "k" })
local hitAt = setmetatable({}, { __mode = "k" })
local hitHealth = setmetatable({}, { __mode = "k" })

-- Listening for those updates, once the NPC system is up to listen on
local hitsHooked = false
local function hookHits()
	if hitsHooked then
		return
	end
	local system = NPCController:GetSystem()
	local remote = system and system.remotes and system.remotes[NetworkRemotes.CustomDataChanged]
	if not remote then
		return
	end
	hitsHooked = true

	remote.OnClientEvent:Connect(function(netId, data)
		local entity = system.entities and system.entities[netId]
		if not entity or type(data) ~= "table" or type(data.health) ~= "number" then
			return
		end
		local before = hitHealth[entity] or entity.maxHealth
		if type(before) == "number" and data.health < before then
			hitCount[entity] = (hitCount[entity] or 0) + 1
			hitAt[entity] = os.clock()
		end
		hitHealth[entity] = data.health
	end)
end

--[=[
	The record for the tower on `towerPart`, made if it has none -- nil for a
	defence that does not fire, unless `force` (a synced shot is drawn
	regardless).

	Kept for as long as the tower stands, whether or not it is shooting at
	anything: its rig and its barrel's angles live here, and an idle tower is
	still turning to meet what is coming.
]=]
local function towerOf(towerPart: BasePart, force: boolean?)
	local tower = towers[towerPart]
	if tower then
		return tower
	end

	local fireRate = towerPart:GetAttribute("FireRate") or 0
	if fireRate <= 0 and not force then
		return nil
	end
	fireRate = math.max(fireRate, 1e-3)

	local defence = towerPart:GetAttribute("Defence")

	tower = {
		targetId = nil,
		interval = 1 / fireRate,
		-- What the pitch is measured against, for a defence that elevates
		range = towerPart:GetAttribute("Range") or 0,
		-- Nearer than this it cannot shoot (a mortar), so never turns onto it
		deadRange = towerPart:GetAttribute("DeadRange") or 0,
		-- The name is kept, not the profile: flight comes from ShotConfig and
		-- the look from LOOKS, and both are keyed by it
		defence = defence,
		-- Which level's shot model it flies
		level = towerPart:GetAttribute("Level"),
		look = (type(defence) == "string" and LOOKS[defence]) or DEFAULT_LOOK,
		-- What one shot takes off a zombie: the config's damage is per second
		-- (Turret's _shotDamage), so this is what says a shot will kill
		shotDamage = (towerPart:GetAttribute("Damage") or 0) / fireRate,
		aimFrequency = if type(defence) == "string" then AIM_FREQUENCIES[defence] else nil,
		-- Loaded: the first shot goes the moment it has a target
		sinceShot = 1 / fireRate,
	}
	-- Its report kept ready on it (SHOT_SOUNDS' `ready`), fetching while the
	-- tower drops in, so even its first shot is heard at once
	local shotSound = type(defence) == "string" and SHOT_SOUNDS[defence]
	if shotSound and shotSound.ready then
		tower.readySound = InstantSound.at(shotSound.name, towerPart, shotSound.copies)
	end
	towers[towerPart] = tower
	return tower
end

-- The record for a tower the server has pointed at `netId`
local function towerFor(towerPart: BasePart, netId: number, force: boolean?)
	local tower = towerOf(towerPart, force)
	if not tower then
		return nil
	end

	if tower.targetId ~= netId then
		tower.targetId = netId
		tower.doomed = nil
		tower.dueAt = nil

		-- Hits on it are counted from here (killsIt) -- from one back, when the
		-- server's first shot at it came in just ahead of this
		local entity = entityOf(netId)
		local hits = if entity then hitCount[entity] or 0 else 0
		local lastHit = entity and hitAt[entity]
		if lastHit and os.clock() - lastHit < RETARGET_HIT_WINDOW then
			hits -= 1
		end
		tower.hitsFrom = hits
		tower.draws = 0
		-- The server takes its first shot at a new mark the moment it marks it,
		-- so one is due here now -- once the barrel is round on it
		tower.sinceShot = math.max(tower.sinceShot, tower.interval)
	end
	return tower
end

--[=[
	Points a tower at a zombie, or at nothing.

	`netId` nil means it has stopped shooting -- nothing in range -- so it stops
	producing shots until it is given a target again. The record stays: the
	barrel keeps its heading, and goes on watching for the next one.
]=]
function Projectile.SetTarget(towerPart: BasePart, netId: number?)
	if not netId then
		local tower = towers[towerPart]
		if tower then
			tower.targetId = nil
			tower.doomed = nil
			tower.dueAt = nil
		end
		return
	end

	towerFor(towerPart, netId)
end

--------------------------------------------------------------------------------
-- Who is shot next

-- Still standing, as far as this client can tell
local function standing(entity): boolean
	return entity ~= nil and entity.state ~= "Death" and (type(entity.health) ~= "number" or entity.health > 0)
end

--[=[
	The zombie the server would mark next from `towerPart`: the nearest one
	standing within `reach`, and no nearer than `inner` -- a mortar's dead
	range -- on the ground plane, by where the server last put it -- as Turret
	picks with QueryNearestFlat -- leaving out `except`.
]=]
local function nearestFrom(towerPart: BasePart, reach: number, inner: number, except: number?): number?
	local system = NPCController:GetSystem()
	local entities = system and system.entities
	if not entities or reach <= 0 then
		return nil
	end

	local base = towerPart.Position
	local best, bestDistance = nil, reach * reach
	local innerSq = inner * inner
	for netId, entity in entities do
		if netId ~= except and standing(entity) then
			local position = entity.targetPosition or entity.position
			if position then
				local dx, dz = position.X - base.X, position.Z - base.Z
				local distance = dx * dx + dz * dz
				if distance <= bestDistance and distance >= innerSq then
					best, bestDistance = netId, distance
				end
			end
		end
	end
	return best
end

--[=[
	Who `tower`'s barrel should face now: its mark, while that is standing and
	not already finished off -- otherwise who it will be shooting next.
]=]
local function aimIdFor(towerPart: BasePart, tower, now: number): number?
	local target = tower.targetId
	local entity = entityOf(target)
	if target and standing(entity) and tower.doomed ~= target then
		return target
	end

	local predicted = tower.predicted
	if not tower.predictedAt or now - tower.predictedAt >= PREDICT_INTERVAL or (predicted and not standing(entityOf(predicted))) then
		tower.predictedAt = now
		local reach = if target then tower.range else tower.range + IDLE_REACH
		predicted = nearestFrom(towerPart, reach, tower.deadRange, target)
		tower.predicted = predicted
	end

	-- Nothing else to turn to: stay on the one going down
	if not predicted and entity then
		return target
	end
	return predicted
end

--[=[
	Whether the shot just drawn at `target` is the one that kills it, so the
	barrel can turn to the next one straight away.

	Its health is the server's, and comes in at about the moment the shot is
	drawn -- before or after it, either way round. So it is read against how
	many shots this tower has drawn at it and how many hits on it have come in:
	with at least as many hits as shots, this one's damage is already counted;
	otherwise it is still to come off. Hits from other defences count too,
	which only ever makes this later to call it, never early.
]=]
local function killsIt(tower, target: number): boolean
	local entity = entityOf(target)
	if not entity or type(entity.health) ~= "number" or tower.shotDamage <= 0 then
		return false
	end
	local hits = (hitCount[entity] or 0) - (tower.hitsFrom or 0)
	local counted = hits >= (tower.draws or 0)
	-- What the shot really takes off: the server adds the placed totems' Defences percent to every defence's
	-- damage (Turret), published on workspace as TotemDefences (TotemsService)
	local boost = 1 + (tonumber(workspace:GetAttribute("TotemDefences")) or 0) / 100
	local left = entity.health - (if counted then 0 else tower.shotDamage * boost)
	return left <= 0
end

-- Whether a barrel has come round to where it is turning, within ALIGN_TOLERANCE
local function aligned(tower): boolean
	local value = tower.yawValue
	if not (value and tower.yawTarget) then
		return true
	end
	return math.abs(tower.yawTarget - value.Value) <= ALIGN_TOLERANCE
end

-- Every placed defence that fires, from the moment it stands
local watching = false
local function watchTowers()
	if watching then
		return
	end
	watching = true

	local function add(part: Instance)
		if part:IsA("BasePart") then
			towerOf(part)
		end
	end
	CollectionService:GetInstanceAddedSignal(PLACED_TAG):Connect(add)
	for _, part in CollectionService:GetTagged(PLACED_TAG) do
		add(part)
	end
end

--[=[
	Finds a tower's rig on its visual model, once.

	Looked up through the model rather than the server's part: the part is a
	plain box standing in the volume, and the barrel only exists on the
	appearance.

	Nothing is retried once a model has been seen. A defence either has these
	parts or it does not, and searching a model every frame for something that
	was never there is not free.
]=]
--[=[
	The first attachment matching any of `names`, looked for inside `part` and
	then anywhere in the model.
]=]
local function findAttachment(part: Instance?, model: Model, names: { string }): Attachment?
	for _, name in names do
		local found = (part and part:FindFirstChild(name, true)) or model:FindFirstChild(name, true)
		if found and found:IsA("Attachment") then
			return found
		end
	end

	return nil
end

local function resolveRig(towerPart: BasePart, tower)
	if tower.rigChecked then
		return
	end

	-- The part is tagged before the model is built, so this is expected to miss
	-- for the first frames of a fresh defence
	local model = PlacedDefenceController:GetModel(towerPart)
	if not model then
		return
	end

	-- Still dropping into place: its parts are not where they rest yet
	if model:GetAttribute("Placing") then
		return
	end
	tower.rigChecked = true
	-- Landed: a shot held for that now waits for the barrel to come round
	tower.rigAt = os.clock()

	-- The base first: its Rotate2 is where the barrel turns, needed below
	local base = model:FindFirstChild(BASE_PART_NAME, true)
	if base then
		-- The part as well as its attachment: its up axis is the one the barrel
		-- swings about, which on a slope is not the world's
		tower.basePart = base
		tower.anchor = findAttachment(base, model, BASE_PIVOT_ATTACHMENTS)
	end
	-- Read once, at rest: the base swings with a mortar, and tips with the
	-- wobble of a held prompt, neither of which may tilt the axis it turns on
	tower.axis = if base and base:IsA("BasePart") then base.CFrame.UpVector else Vector3.yAxis

	-- What turns, if anything does. A tesla tower has neither of these and
	-- simply stands still.
	local mobile = model:FindFirstChild(MOBILE_PART_NAME, true)
	if mobile then
		tower.mobile = mobile

		-- Inside the barrel if it is there, anywhere in the model if it is not.
		-- The parts and the muzzle are already found anywhere; requiring these
		-- two to be direct children was a trap rather than a rule, and a rig
		-- built any other way simply refused to turn.
		tower.pivot = findAttachment(mobile, model, MOBILE_PIVOT_ATTACHMENTS)

		-- The barrel is whatever sits inside MobilePart. Taken from the hierarchy
		-- rather than from the welds: a real model hangs its base geometry inside
		-- FixPart, and a weld from the barrel to any of that walks straight into
		-- the base and turns the whole defence.
		--
		-- Parenting is the model's own statement of what belongs to what, and it
		-- cannot lead anywhere it should not. Anchored parts do not follow their
		-- parent, so they are moved here explicitly.
		--
		-- Resolved once: the set cannot change while the defence stands.
		local turning = { mobile }

		for _, descendant in mobile:GetDescendants() do
			if descendant:IsA("BasePart") then
				table.insert(turning, descendant)
			end
		end

		tower.turning = turning
	end

	-- Where the model sits when it is not aiming at anything, and where every
	-- moving piece sits relative to that.
	--
	-- A mortar is posed from this each frame rather than nudged from wherever it
	-- happened to end up: the whole model swings and the barrel elevates, and
	-- driving both incrementally means each one reads a pose the other has
	-- already moved. Rebuilt from a fixed rest pose, they stay independent.
	tower.model = model
	tower.homePivot = model:GetPivot()

	if mobile then
		local home = tower.homePivot:Inverse()

		-- Every part of it at rest, the barrel's and the rest: all of them are
		-- posed from here, so nothing depends on where the model's pivot is
		tower.restOf = {}
		tower.still = {}
		local turningSet = {}
		for _, part in tower.turning do
			turningSet[part] = true
		end
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") then
				tower.restOf[part] = home * part.CFrame
				if not turningSet[part] then
					table.insert(tower.still, part)
				end
			end
		end

		if tower.pivot then
			tower.pivotHome = home * tower.pivot.WorldCFrame
		end

		if tower.anchor then
			tower.anchorHome = home * tower.anchor.WorldCFrame
		end

		-- A crossbow's string and bolt, worked as it shoots (BowRig); nil for
		-- anything without a string
		local shooting = model:FindFirstChild(MUZZLE_ATTACHMENT, true)
		tower.bow = BowRig.find(
			mobile,
			tower.homePivot,
			tower.restOf,
			if shooting and shooting:IsA("Attachment") then shooting else nil
		)

		-- Spr drives instance properties, so the angles are held on instances.
		-- Parented into the model, which means they go when it does.
		tower.yawValue = Instance.new("NumberValue")
		tower.yawValue.Name = "AimYaw"
		tower.yawValue.Parent = model

		tower.pitchValue = Instance.new("NumberValue")
		tower.pitchValue.Name = "AimPitch"
		tower.pitchValue.Parent = model

		-- Posed from here every frame: the wobble of a held prompt is handed
		-- over to be folded in (PromptHighlightController), not moved and fought
		model:SetAttribute(POSED_RIG_ATTRIBUTE, true)
	end

	-- A turret that cannot turn used to be indistinguishable from one that is
	-- not meant to: aim() returns on its first line and nothing is ever said. A
	-- tesla tower legitimately has neither part, so silence is only right when
	-- BOTH are absent -- half a rig is always a mistake in the model.
	--
	-- Rotate1 and Rotate2 have to be direct children of the two parts, unlike
	-- MobilePart, FixPart and Shooting, which are found anywhere in the model.
	-- An attachment one level deeper is the easy way to get here.
	if mobile or base then
		local missing = {}

		if not mobile then
			table.insert(missing, MOBILE_PART_NAME)
		elseif not tower.pivot then
			table.insert(missing, MOBILE_PIVOT_ATTACHMENTS[1])
		end

		-- A mortar swings its whole body and elevates about its own mount, so it
		-- needs neither of these. Everything else pivots a barrel against a base
		-- and needs both.
		if tower.defence ~= MORTAR then
			if not base then
				table.insert(missing, BASE_PART_NAME)
			elseif not tower.anchor then
				table.insert(missing, BASE_PIVOT_ATTACHMENTS[1])
			end
		end

		if #missing > 0 then
			-- What the model actually holds, so a name that is merely spelled
			-- differently is obvious rather than being another round of looking
			local found = {}
			for _, descendant in model:GetDescendants() do
				if descendant:IsA("Attachment") then
					table.insert(found, ("%s (in %s)"):format(descendant.Name, descendant.Parent.Name))
				end
			end

			warn(("Projectile: '%s' will not turn -- missing %s. Its attachments are: %s")
				:format(
					model.Name,
					table.concat(missing, " and "),
					if #found > 0 then table.concat(found, ", ") else "none at all"
				))
		end
	end

	-- The muzzle is decided by name and nothing else, wherever it sits. A model
	-- can hold several attachments for several jobs -- a tesla tower has
	-- Attachment for where it is held and Shooting for where the arc leaves --
	-- and only the name tells them apart.
	local named = model:FindFirstChild(MUZZLE_ATTACHMENT, true) or model:FindFirstChild(BIG_MUZZLE_ATTACHMENT, true)

	if named and named:IsA("Attachment") then
		tower.muzzle = named

		-- Every Shooting attachment, not just the first: a model with several
		-- barrels -- the level 3 machine gun -- fires a round out of each. A
		-- ShootingBig is one too, its rounds bigger (spawnShot).
		tower.muzzles = {}
		for _, descendant in model:GetDescendants() do
			if
				(descendant.Name == MUZZLE_ATTACHMENT or descendant.Name == BIG_MUZZLE_ATTACHMENT)
				and descendant:IsA("Attachment")
			then
				table.insert(tower.muzzles, descendant)
			end
		end

		return
	end

	-- Falling back to some other attachment is a guess, and a guess that fires
	-- out of the wrong end of the model is worth complaining about rather than
	-- doing quietly.
	local any = model:FindFirstChildWhichIsA("Attachment", true)
	if any then
		warn(("Projectile: '%s' has no %s attachment -- firing from '%s' instead")
			:format(model.Name, MUZZLE_ATTACHMENT, any.Name))
		tower.muzzle = any
	end
end

--[=[
	Turns the barrel to face `targetPos`.

	Rotate1 is carried on the barrel and Rotate2 on the base; the barrel is
	placed so the two meet, which is what makes it swing about the mounting
	point rather than about its own centre.

	Yaw only. Pitching toward a target standing below would drive a long barrel
	into the ground, and a level gun reads fine at these ranges.
]=]
--[=[
	Rotates `cframe` by `angle` about `axis`, around the point `pivot`.
]=]
local function rotateAbout(cframe: CFrame, pivot: Vector3, axis: Vector3, angle: number): CFrame
	local turn = CFrame.new(pivot) * CFrame.fromAxisAngle(axis, angle) * CFrame.new(-pivot)
	return turn * cframe
end

--[=[
	Eases an angle toward `target`, taking the short way round.

	Springing a raw angle from +179 degrees to -179 sends it the long way, most of
	a full turn, because nothing in the number says the two are neighbours. So the
	target is unwrapped onto a continuous line before it is handed over.

	Unwrapped against the PREVIOUS TARGET, not against the value the spring has
	currently reached. Rebasing on the current value looks equivalent and is not:
	once the target sits near half a turn away, which side is nearer flips on
	numerical noise, so the target jumps a full turn back and forth between frames
	and the spring is dragged in opposite directions -- a barrel that thrashes
	instead of turning. The previous target moves smoothly as the enemy walks, so
	unwrapping against it never flips.

	`state` is the tower, which carries the last target under `key`.
]=]
local function springAngle(state, key: string, value: NumberValue, target: number)
	local previous = state[key]

	if previous == nil then
		-- Nothing to be continuous with yet: start where the rig rests, so the
		-- first aim eases out of the rest pose rather than snapping to it
		previous = value.Value
	end

	local delta = (target - previous + math.pi) % (math.pi * 2) - math.pi
	local unwrapped = previous + delta

	state[key] = unwrapped
	Spr.target(value, AIM_DAMPING, state.aimFrequency or AIM_FREQUENCY, { Value = unwrapped })
end

--[=[
	Poses a rig from its rest pose, given a heading, an elevation, and the
	wobble of a held prompt (or nil).

	Rebuilt rather than nudged. Two rotations applied to whatever the parts
	happen to be at read each other's work -- the yaw measuring a barrel the
	pitch already tilted -- and drift apart within seconds. From a fixed rest
	pose they stay independent however long they run. Every part is placed
	itself, never the model by its pivot: a pivot can sit anywhere, even on the
	barrel, and turning about it swung the whole thing round a point off to one
	side, or tipped it further every frame.

	The heading turns about the upright line through the mount -- Rotate2 on
	the base, or the barrel's own Rotate1 without one -- and the elevation
	tilts the barrel on its own Z about the MobilePart's pivot point. A
	mortar's whole body takes the heading; a turret's only its barrel.
]=]
local function poseTurret(tower, axis: Vector3, yaw: number, pitch: number, swingBody: boolean, wobble: CFrame?)
	local home, restOf, pivotHome = tower.homePivot, tower.restOf, tower.pivotHome
	if not (tower.model and home and restOf and pivotHome) then
		return
	end

	local hinge = (home * pivotHome).Position
	local mount = if tower.anchorHome then (home * tower.anchorHome).Position else hinge
	local turn = CFrame.new(mount) * CFrame.fromAxisAngle(axis, yaw) * CFrame.new(-mount)

	-- Tilted at rest, before the heading is applied: on the barrel's own Z, so
	-- the muzzle rises and the breech drops, about the MobilePart's pivot
	local tilt = CFrame.identity
	local barrelRest = tower.mobile and restOf[tower.mobile]
	if pitch ~= 0 and barrelRest and tower.mobile:IsA("BasePart") then
		local barrelAt = home * barrelRest
		local tiltAt = (barrelAt * tower.mobile.PivotOffset).Position
		tilt = CFrame.new(tiltAt) * CFrame.fromAxisAngle(barrelAt.ZVector, pitch) * CFrame.new(-tiltAt)
	end

	local rocked = wobble or CFrame.identity
	local barrel = rocked * turn * tilt
	local body = if swingBody then rocked * turn else rocked

	-- Gathered into the frame's one BulkMoveTo with the shots, rather than a
	-- CFrame written part by part -- a detailed barrel on every tower shooting
	-- was the most expensive thing done here each frame. A crossbow's string
	-- and bolt are slid as BowRig has them now.
	local shift = if tower.bow then tower.bow.shift else nil
	for _, part in tower.turning do
		local rest = restOf[part]
		if rest and part.Parent then
			local slide = shift and shift[part]
			table.insert(bulkParts, part)
			table.insert(bulkCFrames, barrel * home * (if slide then slide * rest else rest))
		end
	end
	tower.barrelAt = barrel * home
	tower.posedFrame = frameNumber

	-- The rest of it: swung with a mortar's heading, rocked by a wobble -- and
	-- put back once more after one, then left alone
	if swingBody or wobble or tower.wobbled then
		for _, part in tower.still do
			local rest = restOf[part]
			if rest and part.Parent then
				table.insert(bulkParts, part)
				table.insert(bulkCFrames, body * home * rest)
			end
		end
	end
	tower.wobbled = wobble ~= nil
end

--[=[
	Poses a rig at the angles its springs have reached, and the wobble of a
	held prompt -- unless none of that has moved since it was last posed: a
	turret held on a standing target costs nothing.
]=]
local function poseRig(tower)
	local model, mobile = tower.model, tower.mobile
	local yawValue, pitchValue = tower.yawValue, tower.pitchValue
	if not (model and mobile and mobile.Parent and yawValue and pitchValue) then
		return
	end

	local isMortar = tower.defence == MORTAR
	local yaw = yawValue.Value
	local pitch = if isMortar then pitchValue.Value else 0
	local wobble = model:GetAttribute(HOLD_WOBBLE_ATTRIBUTE)
	if typeof(wobble) ~= "CFrame" then
		wobble = nil
	end

	if
		tower.posedYaw
		and math.abs(yaw - tower.posedYaw) < SETTLED_ANGLE
		and math.abs(pitch - tower.posedPitch) < SETTLED_ANGLE
		and wobble == tower.posedWobble
	then
		return
	end
	tower.posedYaw, tower.posedPitch, tower.posedWobble = yaw, pitch, wobble

	poseTurret(tower, tower.axis or Vector3.yAxis, yaw, pitch, isMortar, wobble)
end

--[=[
	A crossbow's string and bolt placed on their own, with the barrel where it
	was last turned to (or at rest): for a frame they moved in without the
	tower turning.
]=]
local function placeBow(tower)
	local bow, restOf = tower.bow, tower.restOf
	local at = tower.barrelAt or tower.homePivot
	if not (bow and restOf and at) then
		return
	end
	for _, part in bow.parts do
		local rest = restOf[part]
		if rest and part.Parent then
			local slide = bow.shift[part]
			table.insert(bulkParts, part)
			table.insert(bulkCFrames, at * (if slide then slide * rest else rest))
		end
	end
end

-- Moves everything gathered for this frame -- barrels and shots -- in one go
local function flushBulk()
	if #bulkParts > 0 then
		local startedAt = if PROFILING then os.clock() else 0
		-- FireCFrameChanged is the quiet option: BulkMoveMode has only this and
		-- FireAllEvents, and the latter raises every property signal per part
		workspace:BulkMoveTo(bulkParts, bulkCFrames, Enum.BulkMoveMode.FireCFrameChanged)
		if PROFILING then
			Profiler.addInner("Defence.Projectiles > BulkMoveTo", os.clock() - startedAt, #bulkParts)
		end
	end
	table.clear(bulkParts)
	table.clear(bulkCFrames)
end

--[=[
	Turns a defence onto a target.

	Everything swings about the base's up axis rather than the world's, so a
	defence standing on a slope stays square to what it is bolted to. On level
	ground the two are the same.

	A mortar turns its whole body and elevates its barrel with range; everything
	else turns the barrel alone and stays level.
]=]
local function aim(tower, targetPos: Vector3)
	local mobile, pivot = tower.mobile, tower.pivot
	local home, pivotHome = tower.homePivot, tower.pivotHome
	local yawValue, pitchValue = tower.yawValue, tower.pitchValue

	if not (mobile and pivot and home and pivotHome and yawValue and pitchValue) then
		return
	end

	if not mobile.Parent then
		return
	end

	local isMortar = tower.defence == MORTAR

	local axis = tower.axis or Vector3.yAxis

	-- Where the barrel points at rest and where it needs to point, both flattened
	-- against the turn axis so an elevated barrel never leaks into the heading
	local rest = home * pivotHome

	local from = rest.LookVector
	from = from - axis * from:Dot(axis)

	local to = targetPos - rest.Position
	to = to - axis * to:Dot(axis)

	if from.Magnitude < 1e-3 or to.Magnitude < 1e-3 then
		return
	end

	from, to = from.Unit, to.Unit

	springAngle(tower, "yawTarget", yawValue, math.atan2(from:Cross(to):Dot(axis), from:Dot(to)))

	if isMortar then
		-- Level for something on top of it, tilting further the further out the
		-- target is, measured against this mortar's own reach
		local range = tower.range or 0
		local reach = if range > 0
			then math.clamp((targetPos - rest.Position).Magnitude / range, 0, 1)
			else 0

		springAngle(
			tower,
			"pitchTarget",
			pitchValue,
			math.rad(MORTAR_PITCH_NEAR + (MORTAR_PITCH_FAR - MORTAR_PITCH_NEAR) * reach)
		)
	end

	poseRig(tower)
end

--[=[
	Where a tower's shots leave from.

	The attachment is resolved once and kept, but its position is read every
	shot: the barrel turns to track, so the muzzle moves with it and a cached
	point would fire out of wherever it used to be.
]=]
local function muzzlePosition(towerPart: BasePart, tower): Vector3
	local muzzle = tower.muzzle
	if muzzle and muzzle.Parent then
		return muzzle.WorldPosition
	end

	return towerPart.Position + Vector3.new(0, towerPart.Size.Y * MUZZLE_HEIGHT_FRACTION, 0)
end

--[=[
	Strikes the target with an arc of lightning instead of throwing something.

	Both ends are plain tables rather than real Attachments. The bolt library
	only reads WorldPosition and WorldAxis off whatever it is handed, and stubs
	let both ends be moved every frame -- so the arc stays joined to a barrel
	that is turning and a zombie that is walking, instead of hanging in the air
	between where the two used to be.
]=]
--[=[
	An arc of `spec`'s kind between two stub attachments: a spare one switched
	back on if there is one, a new one otherwise.

	A spare is the same bolt with its parts still in place, hidden; it is
	restarted from now and pointed at the new ends. One the library has torn
	down itself in the meantime (its pulse ran out) is no use and is dropped.
]=]
local function acquireBolt(spec, a0, a1, tier: number?)
	local pool = boltPools[spec]
	local bolt = nil
	while pool and #pool > 0 do
		local spare = table.remove(pool)
		local first = spare.Parts[1]
		if first and first.Parent then
			bolt = spare
			break
		end
	end

	if bolt then
		bolt.Attachment0, bolt.Attachment1 = a0, a1
		bolt.StartT = os.clock()
		bolt.RanNum = math.random() * 100
	else
		bolt = LightningBolt.new(a0, a1, spec.partCount)
		bolt.Color = spec.color
		bolt.Thickness = spec.thickness
		bolt.MinRadius, bolt.MaxRadius = 0, spec.spread
		bolt.AnimationSpeed = spec.animationSpeed
		bolt.PulseSpeed = spec.pulseSpeed
		bolt.PulseLength = spec.pulseLength
		bolt.FadeLength = spec.fadeLength
	end

	-- Each fork is drawn fainter than the one it came from: full strength on the
	-- strike, a half on the first fork, a third on the next. Deliberately gentler
	-- than the damage falloff, which quarters -- a bolt at a quarter is close
	-- enough to nothing that a chain looks like it stopped one jump short.
	--
	-- MinTransparency is the most opaque the bolt ever gets, so raising it takes
	-- the whole pulse down rather than only its dimmest moment.
	bolt.MinTransparency = 1 - 1 / (tier or 1)
	bolt.Enabled = true

	return bolt
end

-- Puts an arc away: switched off -- its parts hidden where they are, once --
-- and kept for the next strike of its kind
local function releaseBolt(entry)
	local pool = boltPools[entry.spec]
	if not pool then
		pool = {}
		boltPools[entry.spec] = pool
	end

	if #pool >= MAX_SPARE_BOLTS then
		entry.bolt:Destroy()
		return
	end

	entry.bolt.Enabled = false
	table.insert(pool, entry.bolt)
end

local function spawnBolt(towerPart: BasePart, targetId: number, look, tower, to: Vector3, fromId: number?, tier: number?)
	local spec = look.bolt

	-- A link starting at zero comes off the tower's muzzle; anything else
	-- starts on the zombie it forked from
	local from = if fromId and fromId ~= 0
		then (targetPosition(fromId) or muzzlePosition(towerPart, tower))
		else muzzlePosition(towerPart, tower)

	local offset = to - from
	local axis = if offset.Magnitude > 1e-4 then offset.Unit else Vector3.yAxis

	local a0 = { WorldPosition = from, WorldAxis = axis }
	local a1 = { WorldPosition = to, WorldAxis = -axis }

	local bolt = acquireBolt(spec, a0, a1, tier)

	table.insert(bolts, {
		spec = spec,
		bolt = bolt,
		a0 = a0,
		a1 = a1,
		targetId = targetId,
		fromId = fromId,
		towerPart = towerPart,
		tower = tower,
		expires = os.clock() + spec.life,
	})
end

-- A Tesla gun shot that found nothing to strike: a crackle of current out of
-- the muzzle into the air ahead -- a few arcs one after another, most of them
-- throwing a small fork partway along, and a flickering glow at the muzzle while
-- they last -- so a miss still reads as the gun going off rather than as
-- nothing happening. Drawn a few studs from the camera in first person, so a
-- good deal thinner than a tower's arc across the map; gone before the bolt
-- library would end it (as the tower's).
local FIZZLE = {
	partCount = 10, -- enough that a long arc stays jagged rather than going straight
	thickness = 0.1,
	spread = 0.42, -- studs it zigzags off straight
	color = Color3.fromRGB(180, 230, 255),
	animationSpeed = 30,
	pulseSpeed = 22,
	pulseLength = 4,
	fadeLength = 0.3,
	life = 0.16,
}
-- Its forks: the same, finer
local FIZZLE_FORK = table.clone(FIZZLE)
FIZZLE_FORK.partCount = 7
FIZZLE_FORK.thickness = 0.065
FIZZLE_FORK.spread = 0.28

local FIZZLE_ARCS = 4 -- to one shot
local FIZZLE_STAGGER = 0.055 -- seconds between them, give or take
local FIZZLE_REACH_MIN = 5 -- studs out from the muzzle
local FIZZLE_REACH_MAX = 8
local FIZZLE_CONE = math.rad(18) -- off straight ahead, any way round
local FIZZLE_FORK_CHANCE = 0.6 -- of an arc throwing a fork
local FIZZLE_FORK_ANGLE = math.rad(35) -- off its arc, at most
local FIZZLE_FORK_REACH_MIN = 0.35 -- as a share of its arc's reach
local FIZZLE_FORK_REACH_MAX = 0.6

-- The glow: a light just in front of the muzzle, flickering, while any arc of
-- a fizzle is up
local FIZZLE_GLOW_AHEAD = 0.8 -- studs in front of the muzzle
local FIZZLE_GLOW_RANGE = 7
local FIZZLE_GLOW_BRIGHTNESS = 2.5

local fizzleRandom = Random.new()

-- The way `aim` points, turned off it by `turn`
local function fizzleAhead(aim: Vector3, turn: CFrame): Vector3
	-- Straight up or down has no side to it: lookAt is given another up
	local up = if math.abs(aim.Unit.Y) > 0.99 then Vector3.zAxis else Vector3.yAxis
	return (CFrame.lookAt(Vector3.zero, aim, up) * turn).LookVector
end

-- Where a fizzle's arc starts, from the muzzle at `from`: there, or for a fork
-- partway along the arc it branches off
local function fizzleStart(entry, from: Vector3, aim: Vector3): Vector3
	local fork = entry.fork
	if fork then
		return from + fizzleAhead(aim, fork.turn) * (fork.reach * fork.share)
	end
	return from
end

local glowPart: BasePart? = nil
local glow: PointLight? = nil
local glowing = false

-- The glow at the muzzle `origin` gives, ahead of where `aim` points; off with
-- no origin
local function updateFizzleGlow(origin: (() -> Vector3?)?, aim: (() -> Vector3)?)
	local from = if origin then origin() else nil
	if not from or not aim then
		if glowing and glow then
			glow.Enabled = false
		end
		glowing = false
		return
	end

	if not glowPart or not glowPart.Parent or not glow then
		local part = Instance.new("Part")
		part.Name = "FizzleGlow"
		part.Size = Vector3.one * 0.2
		part.Transparency = 1
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false

		local light = Instance.new("PointLight")
		light.Color = FIZZLE.color
		light.Range = FIZZLE_GLOW_RANGE
		light.Shadows = false
		light.Parent = part

		part.Parent = getFolder()
		glowPart, glow = part, light
	end

	local direction = aim()
	direction = if direction.Magnitude > 1e-3 then direction.Unit else Vector3.zAxis
	;(glowPart :: BasePart).CFrame = CFrame.new(from + direction * FIZZLE_GLOW_AHEAD)
	local light = glow :: PointLight
	light.Brightness = FIZZLE_GLOW_BRIGHTNESS * fizzleRandom:NextNumber(0.55, 1)
	light.Enabled = true
	glowing = true
end

--[=[
	Moves every live arc onto its current endpoints, and clears the spent ones.
]=]
local function updateBolts()
	local now = os.clock()

	local glowOrigin, glowAim = nil, nil

	for index = #bolts, 1, -1 do
		local entry = bolts[index]

		-- A fizzle (FizzleFrom): off the muzzle -- or, a fork, off its arc --
		-- into the air ahead, held there as the gun moves, turned off where it
		-- points the same way throughout
		if entry.reach then
			local from = if now < entry.expires then entry.origin() else nil
			if not from then
				releaseBolt(entry)
				table.remove(bolts, index)
				continue
			end
			local aim = entry.aim()
			local start = fizzleStart(entry, from, aim)
			entry.a0.WorldPosition = start
			entry.a1.WorldPosition = start + fizzleAhead(aim, entry.turn) * entry.reach
			glowOrigin, glowAim = entry.origin, entry.aim
			continue
		end

		local target = targetPosition(entry.targetId)

		local gone = if entry.towerPart then not entry.towerPart.Parent else false
		if now >= entry.expires or gone or not target then
			releaseBolt(entry)
			table.remove(bolts, index)
			continue
		end

		-- Both ends follow whatever they are joined to: the barrel if the arc
		-- came off the tower, otherwise the zombie it forked from
		if entry.fromId and entry.fromId ~= 0 then
			entry.a0.WorldPosition = targetPosition(entry.fromId) or entry.a0.WorldPosition
		elseif entry.origin then
			-- A gun's muzzle, wherever the one holding it has moved it
			entry.a0.WorldPosition = entry.origin() or entry.a0.WorldPosition
		else
			entry.a0.WorldPosition = muzzlePosition(entry.towerPart, entry.tower)
		end

		entry.a1.WorldPosition = target
	end

	updateFizzleGlow(glowOrigin, glowAim)
end

--[=[
	Sends one shot from `from` toward `to`.
]=]
local function launchShot(from: Vector3, to: Vector3, targetId: number, defence, look, level: number?)
	-- An arrow or a ball (LEADS, both loosed rather than guided) is aimed where
	-- its zombie will be when it gets there, not where it stands: it walks on
	-- while the shot flies, and one aimed at where it was struck its back. Led
	-- by its walk over the flight, worked out twice since the flight's length
	-- depends on the lead.
	if LEADS[defence] then
		local velocity = targetVelocity(targetId)
		if velocity.Magnitude > 1e-3 then
			local led = to
			for _ = 1, 2 do
				led = to + velocity * ShotConfig.flightTime(defence, (led - from).Magnitude)
			end
			to = led
		end
	end

	-- A level shot holds its barrel's height the whole way: across to where
	-- the target is, not down or up to it. Each barrel of several keeps its
	-- own. A crossbow bolt comes down onto its target at the end but never
	-- climbs to one: a target higher than the bow is shot level, straight
	-- ahead. One right under or over the muzzle, with no way across to it, is
	-- still shot straight at.
	local holdsHeight = ShotConfig.horizontal(defence)
		or (ShotConfig.dropShare(defence, 0) ~= nil and to.Y > from.Y)
	if holdsHeight then
		local across = Vector3.new(to.X, from.Y, to.Z)
		if (across - from).Magnitude > 1e-4 then
			to = across
		end
	end

	-- The whole flight is decided here, and progress along it is what moves the
	-- shot -- not a per-frame step toward the target. A stepped shot cannot
	-- arc, because it has no idea how far through the flight it is.
	-- Both from the shared profile, so what is drawn matches the delay the
	-- server waits before landing a mortar's blast
	local distance = (to - from).Magnitude
	local flightTime = ShotConfig.flightTime(defence, distance)
	local arcHeight = ShotConfig.arcHeight(defence, distance)

	-- A shell's kills come in within a frame of it landing, either side: told
	-- now where and when it will, so they are blown up however they arrive
	if defence == MORTAR then
		RecentBlasts.Expect(to, to - from, flightTime)
	end

	local facing = CFrame.lookAt(from, to)

	-- The authored model if there is one, the plain part otherwise
	local template = templateFor(look, level)
	local part, root = nil, nil
	if template then
		part, root = acquireTemplate(template, look.scale)
	end
	if not part then
		template = nil
		part = acquirePart(look)
		root = part
	end

	-- A crossbow bolt leaves level, pointing across the ground at the target
	-- rather than down at it
	if ShotConfig.dropShare(defence, 0) ~= nil then
		local flat = Vector3.new(to.X, from.Y, to.Z)
		if (flat - from).Magnitude > 1e-4 then
			facing = CFrame.lookAt(from, flat)
		end
	end

	local offset = if template then templateOffset(template) else CFrame.identity
	part.CFrame = facing * offset

	local shot = {
		part = part,
		root = root,
		template = template,
		-- Which pool a plain part goes back to
		look = look,
		offset = offset,
		targetId = targetId,
		from = from,
		elapsed = 0,
		flightTime = flightTime,
		arcHeight = arcHeight,
		-- For the shape of the arc: a lob, or a crossbow's late dip
		defence = defence,
		lastPosition = from,

		-- Where the target was last seen, for a guided shot whose target dies
		-- before it lands
		lastTo = to,
	}

	-- Its streak and the burst it goes off with, for a defence that has them
	-- (ShotEffects). The streak runs from behind it: from the nock of an
	-- arrow, the back of a ball.
	local style = ShotEffects.styleOf(defence)
	if style then
		shot.style = style
		shot.level = level
		shot.back = if template then tailOf(template, offset) * (look.scale or 1) else look.size.Z / 2
		if ShotEffects.follows(style) then
			-- Trails on the shot itself, from its back and as wide across its
			-- up -- both in the part's own space: it is posed facing * offset,
			-- so the flight's back (+Z) and up are the offset's turned round
			shot.streak = ShotEffects.follow(
				style,
				level,
				part,
				offset:VectorToObjectSpace(Vector3.zAxis) * shot.back,
				offset:VectorToObjectSpace(Vector3.yAxis),
				distance / math.max(flightTime, 1e-3)
			)
		else
			shot.streak = ShotEffects.streak(style, level)
		end
		if shotInView(from) then
			-- Thrown out the way it leaves: up the arc, for a lob (the
			-- arc's rate at its start, flightTangent's at 0)
			local leaving = if arcHeight > 0 then (to - from) + Vector3.new(0, 4 * arcHeight, 0) else facing.LookVector
			ShotEffects.muzzle(style, from, leaving)
		end
	end

	-- An unguided round settles its whole path here: a direction, a length, and
	-- the one rotation it will keep. Advancing it costs a multiply-add and a
	-- CFrame add per frame -- no target lookup, no lookAt, no re-aiming.
	--
	-- That fixed rotation is the point. A guided shot is turned to face where it
	-- moved since last frame, and a bullet crossing its range in four frames
	-- takes a big enough sideways correction each one to visibly cant away from
	-- the target it is flying at.
	if not ShotConfig.homes(defence) then
		-- The aim point is fixed here. An unguided shot commits to where the
		-- target was standing when it left, and never looks it up again -- which
		-- is both how a loosed arrow behaves and the cost of a target lookup
		-- saved every frame.
		shot.to = to

		-- A flat unguided shot gets the cheapest path there is: a direction, a
		-- length, and one rotation held for the whole flight, advanced with a
		-- multiply-add. An arced one cannot use it -- the lift changes both the
		-- height and the facing as it goes -- so it takes the curve below with
		-- its fixed target instead.
		-- A crossbow bolt is not a straight line from muzzle to target, so it
		-- takes the curve below even though it has no arc
		if arcHeight <= 0 and ShotConfig.dropShare(defence, 0) == nil then
			shot.direction = if distance > 1e-4 then (to - from).Unit else facing.LookVector
			shot.distance = distance
			-- Rotation only, so a position can simply be added to it
			shot.rotation = facing - from
		end
	end

	table.insert(active, shot)
end

local function spawnShot(towerPart: BasePart, targetId: number, defence, look, tower, fallbackTo: Vector3?)
	-- Where the target is drawn, or -- for a shot the server says was thrown
	-- -- where it aimed, when this client cannot see that zombie
	local to = targetPosition(targetId) or fallbackTo
	if not to then
		return
	end

	-- Lightning does not travel: it is simply there, from the muzzle to the
	-- target, for as long as the arc lasts
	if look.bolt then
		spawnBolt(towerPart, targetId, look, tower, to)
		return
	end

	-- The report, once a shot whatever the barrels -- or once a burst
	local shotSound = SHOT_SOUNDS[defence]
	if shotSound then
		local now = os.clock()
		tower.firedAt = now
		if not (shotSound.burst and tower.shotSoundAt and now - tower.shotSoundAt < shotSound.burst) then
			local played = if tower.readySound
				then tower.readySound.play(shotSound.caps)
				else SoundController:Play(shotSound.name, towerPart, shotSound.caps) ~= nil
			-- Not heard -- as many sounding as may be, or out of earshot: a
			-- burst is tried again with the next round, not only once this one
			-- would have run out
			if played then
				tower.shotSoundAt = now
			end
		end
	end

	-- One shot per Shooting attachment still on the model. Only the drawing
	-- multiplies: damage is settled on the server by the config, however many
	-- barrels it appears to leave from.
	local origins = {}
	-- [index in origins] = true for a ShootingBig barrel
	local bigs = {}
	for _, muzzle in tower.muzzles or {} do
		if muzzle.Parent then
			table.insert(origins, muzzle.WorldPosition)
			bigs[#origins] = muzzle.Name == BIG_MUZZLE_ATTACHMENT
		end
	end

	-- Several barrels fire side by side rather than converging on one point.
	-- The aim is taken from their middle, and each round travels that same
	-- line shifted over to its own barrel, so the stream stays parallel.
	local centre = Vector3.zero
	for _, origin in origins do
		centre += origin
	end

	if #origins > 0 then
		centre /= #origins
	end

	local offsetToTarget = to - centre

	for index, origin in origins do
		-- Mostly parallel, pulled a touch toward the target's centre
		local parallel = origin + offsetToTarget
		local roundLook = if bigs[index] then bigLookOf(look) else look
		launchShot(origin, parallel:Lerp(to, MULTI_BARREL_CONVERGE), targetId, defence, roundLook, tower.level)
	end

	if #origins == 0 then
		launchShot(muzzlePosition(towerPart, tower), to, targetId, defence, look, tower.level)
	end
end

--[=[
	Draws a chain strike that did not come off a tower -- the Tesla gun's -- the
	same arcs the tesla tower draws. `origin` says where link 0 starts, asked
	again every frame the arc is up so it stays on a muzzle that is moving;
	every other link starts on the zombie it forked from, as a tower's do.
]=]
function Projectile.ChainFrom(origin: () -> Vector3?, links: { { number } })
	local spec = LOOKS.TeslaTower.bolt

	-- The crackle where it strikes; the gun's own shot is its own
	local struck = links[1] and targetPosition(links[1][2])
	if struck then
		SoundController:Play("TeslaZap", struck, ZAP_SOUND_CAPS)
	end

	for _, link in links do
		local fromId, toId, tier = link[1], link[2], link[3]
		local to = targetPosition(toId)
		if not to then
			continue
		end

		local from = if fromId ~= 0 then targetPosition(fromId) else origin()
		from = from or to

		local offset = to - from
		local axis = if offset.Magnitude > 1e-4 then offset.Unit else Vector3.yAxis
		local a0 = { WorldPosition = from, WorldAxis = axis }
		local a1 = { WorldPosition = to, WorldAxis = -axis }

		-- Fainter down the fork, as a tower's (see acquireBolt)
		local bolt = acquireBolt(spec, a0, a1, tier)
		electrocute(toId)

		table.insert(bolts, {
			spec = spec,
			bolt = bolt,
			a0 = a0,
			a1 = a1,
			targetId = toId,
			fromId = fromId,
			origin = origin,
			expires = os.clock() + spec.life,
		})
	end
end

--[=[
	Draws a Tesla gun shot that struck nothing: FIZZLE_ARCS small arcs out of
	the muzzle `origin` gives, into the air ahead of where `aim` points, one a
	moment after another. Both are asked again every frame, so the arcs stay
	on the gun as it moves.
]=]
function Projectile.FizzleFrom(origin: () -> Vector3?, aim: () -> Vector3)
	-- One arc, `turn` off where the gun points and `reach` long -- or, given
	-- `fork`, branching off that arc partway along it
	local function arc(spec, turn: CFrame, reach: number, fork)
		local from = origin()
		if not from then
			return
		end

		local entry = {
			spec = spec,
			origin = origin,
			aim = aim,
			turn = turn,
			reach = reach,
			fork = fork,
			expires = os.clock() + spec.life,
		}
		local pointing = aim()
		local start = fizzleStart(entry, from, pointing)
		local ahead = fizzleAhead(pointing, turn)
		entry.a0 = { WorldPosition = start, WorldAxis = ahead }
		entry.a1 = { WorldPosition = start + ahead * reach, WorldAxis = -ahead }
		entry.bolt = acquireBolt(spec, entry.a0, entry.a1)
		table.insert(bolts, entry)
	end

	local function spark()
		-- Off straight ahead by up to FIZZLE_CONE, round any way
		local turn = CFrame.Angles(0, 0, fizzleRandom:NextNumber(0, math.pi * 2))
			* CFrame.Angles(fizzleRandom:NextNumber(0, FIZZLE_CONE), 0, 0)
		local reach = fizzleRandom:NextNumber(FIZZLE_REACH_MIN, FIZZLE_REACH_MAX)
		arc(FIZZLE, turn, reach, nil)

		-- Most throw a fork, from partway along, off at an angle of its own
		if fizzleRandom:NextNumber() < FIZZLE_FORK_CHANCE then
			local forkTurn = turn
				* CFrame.Angles(0, 0, fizzleRandom:NextNumber(0, math.pi * 2))
				* CFrame.Angles(FIZZLE_FORK_ANGLE * fizzleRandom:NextNumber(0.5, 1), 0, 0)
			arc(
				FIZZLE_FORK,
				forkTurn,
				reach * fizzleRandom:NextNumber(FIZZLE_FORK_REACH_MIN, FIZZLE_FORK_REACH_MAX),
				{ turn = turn, reach = reach, share = fizzleRandom:NextNumber(0.35, 0.65) }
			)
		end
	end

	spark()
	for k = 2, FIZZLE_ARCS do
		task.delay((k - 1) * FIZZLE_STAGGER * fizzleRandom:NextNumber(0.7, 1.3), spark)
	end
end

--[=[
	Draws one shot the server has just thrown -- a mortar's shell (SYNCED) --
	from `towerPart` at `netId`, homing on it like any other. `aimedAt` is
	where the server aimed, flown to instead when this client cannot see that
	zombie, so the shell is never missing over damage that lands.
]=]
function Projectile.Shoot(towerPart: BasePart, netId: number, aimedAt: Vector3?)
	if not towerPart.Parent then
		return
	end

	local tower = towerFor(towerPart, netId, true)
	if not tower then
		return
	end
	-- Shelled again: whatever was guessed about it having been finished off
	tower.doomed = nil

	resolveRig(towerPart, tower)
	local targetPos = targetPosition(netId) or aimedAt
	if targetPos then
		aim(tower, targetPos)
		-- Turned now, so the shell leaves the barrel where it points
		flushBulk()
	end
	spawnShot(towerPart, netId, tower.defence, tower.look, tower, aimedAt)
end

--[=[
	Draws a chain strike: one arc per link the server sent.

	`links` is a flat list of { fromNetId, toNetId } pairs, with zero meaning
	the tower's own muzzle. Drawing it as separate arcs rather than one path is
	what lets it fork -- two links can share the same source.
]=]
function Projectile.Chain(towerPart: BasePart, links: { { number } })
	local tower = towers[towerPart]
	if not tower or not tower.look.bolt then
		return
	end

	-- A strike can arrive before the update loop has looked the rig up, and an
	-- unresolved muzzle falls back to the middle of the volume
	resolveRig(towerPart, tower)

	SoundController:Play(TOWER_ZAP_SOUND, towerPart, TOWER_ZAP_SOUND_CAPS)
	if #links >= BIG_ARC_LINKS then
		SoundController:Play("TeslaArc", towerPart, BIG_ARC_SOUND_CAPS)
	end

	for _, link in links do
		local fromId, toId, tier = link[1], link[2], link[3]
		local to = targetPosition(toId)

		if to then
			spawnBolt(towerPart, toId, tower.look, tower, to, fromId, tier)
			electrocute(toId)
		end
	end
end

--------------------------------------------------------------------------------
-- Turning while it drops in

--[=[
	A turret only just put down turns onto its first zombie on the way down
	(playPlacement's pose), so it lands already aimed and the first shot goes
	the moment it is down: [towerPart] = how it is being turned.

	Its own rig is not read until it has settled -- its parts are moving and
	squashing until then -- so this keeps a rig of its own for the fall, laid
	out from where playPlacement puts the model each frame. Every part is laid
	out, not just the barrel: whichever part the model pivots on, the rest stay
	where they belong. It carries on through the landing bounce, at whatever
	size that has it, and once settled the tower's own rig takes over from the
	heading it was left at.
]=]
local placing = {}

-- How quickly the heading follows its zombie while it drops in, per second
local PLACING_FOLLOW = 14

local function startPlacingPose(towerPart: BasePart, model: Model): ((CFrame, number) -> ())?
	local mobile = model:FindFirstChild(MOBILE_PART_NAME, true)
	if not (mobile and mobile:IsA("BasePart")) then
		return nil
	end

	local swingBody = towerPart:GetAttribute("Defence") == MORTAR
	local pivot = findAttachment(mobile, model, MOBILE_PIVOT_ATTACHMENTS)
	local base = model:FindFirstChild(BASE_PART_NAME, true)
	local anchor = if base then findAttachment(base, model, BASE_PIVOT_ATTACHMENTS) else nil

	-- What turns: the barrel and all in it -- or, for a mortar, the whole body
	local parts, turning = {}, {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
			if swingBody then
				turning[descendant] = true
			end
		end
	end
	if not swingBody then
		turning[mobile] = true
		for _, descendant in mobile:GetDescendants() do
			if descendant:IsA("BasePart") then
				turning[descendant] = true
			end
		end
	end

	-- Shots that go while it is still bouncing leave from its own barrels
	local tower = towerOf(towerPart)
	if tower then
		local muzzles = {}
		for _, descendant in model:GetDescendants() do
			if
				(descendant.Name == MUZZLE_ATTACHMENT or descendant.Name == BIG_MUZZLE_ATTACHMENT)
				and descendant:IsA("Attachment")
			then
				table.insert(muzzles, descendant)
			end
		end
		if #muzzles > 0 then
			tower.muzzle = muzzles[1]
			tower.muzzles = muzzles
		end
	end

	local state = {
		model = model,
		landed = false,
		yaw = 0,
		home = nil,
		predicted = nil,
		predictedAt = nil,
	}
	placing[towerPart] = state

	local rest, lookRel, mountRel, axisRel, fullScale
	local cframes = {}
	local lastAt = nil

	-- Where a part laid out `rel` from `frame` sits, at `scale` of its size
	local function at(frame: CFrame, rel: CFrame, scale: number): CFrame
		return frame * CFrame.new(rel.Position * scale) * rel.Rotation
	end

	-- Its mark if it has one standing, otherwise who it will be given
	local function targetNow(now: number): Vector3?
		local id = tower and tower.targetId
		if not (id and standing(entityOf(id))) then
			if not state.predictedAt or now - state.predictedAt >= PREDICT_INTERVAL then
				state.predictedAt = now
				local range = if tower then tower.range else towerPart:GetAttribute("Range") or 0
				local inner = if tower then tower.deadRange else towerPart:GetAttribute("DeadRange") or 0
				state.predicted = nearestFrom(towerPart, range, inner, nil)
			end
			id = state.predicted
		end
		return if id then targetPosition(id) else nil
	end

	function state.pose(frame: CFrame, alpha: number)
		if not model.Parent then
			return
		end
		local now = os.clock()

		-- Measured once, on the first move: where everything rests
		if not rest then
			rest = {}
			for _, part in parts do
				rest[part] = frame:ToObjectSpace(part.CFrame)
			end
			lookRel = frame:ToObjectSpace(if pivot then pivot.WorldCFrame else mobile.CFrame)
			-- The same upright line the rig turns it about once it has landed
			-- (poseTurret), a mortar's whole body included
			mountRel = frame:ToObjectSpace(
				CFrame.new(if anchor then anchor.WorldPosition elseif pivot then pivot.WorldPosition else mobile.Position)
			)
			axisRel = if base then frame:VectorToObjectSpace(base.CFrame.UpVector) else Vector3.yAxis
			fullScale = model:GetScale()
		end

		local scale = if fullScale > 0 then model:GetScale() / fullScale else 1
		local axis = frame:VectorToWorldSpace(axisRel)
		local look = at(frame, lookRel, scale)
		local mount = at(frame, mountRel, scale).Position

		-- The heading onto its zombie, followed rather than jumped to
		local targetPos = targetNow(now)
		if targetPos then
			local from = look.LookVector
			from -= axis * from:Dot(axis)
			local to = targetPos - look.Position
			to -= axis * to:Dot(axis)
			if from.Magnitude > 1e-3 and to.Magnitude > 1e-3 then
				from, to = from.Unit, to.Unit
				local wanted = math.atan2(from:Cross(to):Dot(axis), from:Dot(to))
				local step = if lastAt then math.min((now - lastAt) * PLACING_FOLLOW, 1) else 1
				local delta = (wanted - state.yaw + math.pi) % (math.pi * 2) - math.pi
				state.yaw += delta * step
			end
		end
		lastAt = now

		-- Turned over the fall, all the way round by the time it lands
		local turn = state.yaw * (if alpha >= 1 then 1 else alpha * alpha * (3 - 2 * alpha))

		for index, part in parts do
			local posed = at(frame, rest[part], scale)
			if turning[part] and turn ~= 0 then
				posed = rotateAbout(posed, mount, axis, turn)
			end
			cframes[index] = posed
		end
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)

		if alpha >= 1 then
			state.landed = true
			state.home = frame
		end
	end

	return state.pose
end

--[=[
	Where an arced or guided shot is, `alpha` of the way to `to`.
]=]
local function flightPosition(shot, to: Vector3, alpha: number): Vector3
	-- Guided shots re-read the target, so the arc tracks a walking zombie;
	-- unguided ones lerp toward the point they committed to at spawn
	local ground = shot.from:Lerp(to, alpha)

	local dropShare = ShotConfig.dropShare(shot.defence, alpha)
	if dropShare then
		-- A crossbow bolt: across the ground at a steady rate, but held at the
		-- height it left at until near the end, then brought down onto the
		-- target's -- held there the whole way for one higher up (launchShot)
		local height = shot.from.Y + (to.Y - shot.from.Y) * dropShare
		return Vector3.new(ground.X, height, ground.Z)
	end

	-- 4t(1-t) peaks at exactly 1 when t is 0.5, so the arc tops out at
	-- arcHeight over the midpoint and returns to zero at both ends
	local lift = shot.arcHeight * 4 * alpha * (1 - alpha)
	return ground + Vector3.new(0, lift, 0)
end

--[=[
	A straight shot's streak (ShotEffects) this frame: its head at the back of
	the shot, `travelled` studs out from the muzzle, its tail its length
	behind that or at the muzzle. Nothing while the shot is still leaving the
	barrel.
]=]
local function drawStraightStreak(shot, travelled: number)
	if shot.streak.follows then
		ShotEffects.draw(shot.streak)
		return
	end

	local headAt = travelled - shot.back
	if headAt <= 0 then
		return
	end
	local tailAt = math.max(0, headAt - shot.streak.length)
	ShotEffects.draw(shot.streak, shot.from + shot.direction * tailAt, shot.from + shot.direction * headAt)
end

--[=[
	Which way a lobbed shot is moving `alpha` of the way to `to`, and how fast
	per unit of alpha: flightPosition's rate of change, for a streak laid
	along its arc. Not for a crossbow's dropping bolt.
]=]
local function flightTangent(shot, to: Vector3, alpha: number): Vector3
	return (to - shot.from) + Vector3.new(0, shot.arcHeight * 4 * (1 - 2 * alpha), 0)
end

--[=[
	An arced or dropping shot's streak this frame: from `back` studs behind
	the shot (its own back if not given), at `position` and moving along
	`travelled`, back along the path it came by for its length, or to the
	muzzle. A streak that follows its shot (a Trail on it, ShotEffects.follow)
	lays itself, and is only told it is being drawn.

	A curved streak (the mortar's) is laid along the arc itself rather than
	straight across it: its ends are given the arc's way there, each a third
	of the stretch of alpha between them long, which bends its beams onto
	the parabola exactly.
]=]
local function drawCurvedStreak(shot, to: Vector3, alpha: number, position: Vector3, travelled: Vector3, back: number?)
	if shot.streak.follows then
		ShotEffects.draw(shot.streak)
		return
	end

	local behind = back or shot.back
	local out = position - shot.from
	if out.Magnitude <= behind then
		return
	end
	local along = if travelled.Magnitude > 1e-4 then travelled.Unit else out.Unit
	local span = math.max((to - shot.from).Magnitude, 1e-3)
	local tailAlpha = math.max(0, alpha - shot.streak.length / span)
	local tail = flightPosition(shot, to, tailAlpha)
	local head = position - along * behind
	if not shot.streak.curved then
		ShotEffects.draw(shot.streak, tail, head)
		return
	end

	-- The head's place on the arc: `behind` studs back along it
	local headAlpha = alpha
	local rate = flightTangent(shot, to, alpha).Magnitude
	if rate > 1e-3 then
		headAlpha = math.max(tailAlpha, alpha - behind / rate)
	end
	local third = (headAlpha - tailAlpha) / 3
	ShotEffects.draw(
		shot.streak,
		tail,
		head,
		flightTangent(shot, to, tailAlpha) * third,
		flightTangent(shot, to, headAlpha) * third
	)
end

--[=[
	A shot with ShotEffects' looks landing at `at`, having come in along
	`direction`: what it does there (if that is in view), its streak closing
	up or left to hang, and the shot put away.
]=]
local function landShot(shot, at: Vector3, direction: Vector3)
	if shotInView(at) then
		ShotEffects.hit(shot.style, at, direction, shot.level)
	end
	if shot.streak then
		ShotEffects.land(shot.streak)
		shot.streak = nil
	end
	releaseShot(shot)
end

-- A shot put away without landing -- its streak with it, at once
local function dropShot(shot)
	if shot.streak then
		ShotEffects.drop(shot.streak)
		shot.streak = nil
	end
	releaseShot(shot)
end

--[=[
	Runs every tower's cadence and advances every shot in flight.

	One BulkMoveTo for the whole batch: at ten shots a second per tower this is
	the difference between one property write and dozens.
]=]
function Projectile.Update(dt: number)
	-- Barrels and shots alike are gathered into this frame's one BulkMoveTo
	table.clear(bulkParts)
	table.clear(bulkCFrames)
	frameNumber += 1

	local camera = workspace.CurrentCamera
	local cameraPosition = camera and camera.CFrame.Position
	local viewport = camera and camera.ViewportSize
	local now = os.clock()
	local towerCount = 0

	-- The view the shots in the air are judged against (shotInView): to its
	-- corners, as a cosine, with the margin
	viewCosSq = nil
	if camera then
		local cameraCFrame = camera.CFrame
		viewPosition = cameraCFrame.Position
		viewLook = cameraCFrame.LookVector

		local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
		local tanV = math.tan(math.rad(camera.FieldOfView) / 2)
		local tanH = tanV * aspect
		local half = math.atan(math.sqrt(tanV * tanV + tanH * tanH)) + SHOT_VIEW_MARGIN
		if half < math.pi / 2 then
			viewCosSq = math.cos(half) ^ 2
		end
	end

	watchTowers()
	hookHits()

	-- Turrets landed and still bouncing: kept on their zombie until they settle
	for towerPart, state in placing do
		local model = state.model
		if not model.Parent or not towerPart.Parent or not model:GetAttribute("Placing") then
			placing[towerPart] = nil
		elseif state.landed and state.home then
			state.pose(state.home, 1)
		end
	end

	for towerPart, tower in towers do
		-- Removed from the world while it was shooting
		if not towerPart.Parent then
			if tower.readySound then
				tower.readySound.destroy()
			end
			towers[towerPart] = nil
			continue
		end
		towerCount += 1

		-- Cheap once found, and the miss path stops after the model appears
		resolveRig(towerPart, tower)

		-- How far it is from the camera, and whether it is anywhere near the
		-- screen: what decides whether its barrel is turned and its shots drawn
		local away = if cameraPosition then (towerPart.Position - cameraPosition).Magnitude else 0
		local inView = true
		if camera and away <= AIM_DISTANCE then
			local point, onScreen = camera:WorldToViewportPoint(towerPart.Position)
			inView = onScreen
				or (
					point.Z > 0
					and point.X > -ON_SCREEN_MARGIN
					and point.X < viewport.X + ON_SCREEN_MARGIN
					and point.Y > -ON_SCREEN_MARGIN
					and point.Y < viewport.Y + ON_SCREEN_MARGIN
				)
		end

		local target = tower.targetId
		local entity = entityOf(target)

		-- A shell's damage comes when it lands, not when it is thrown, so a
		-- mortar's mark is finished off once the shells already flying at it
		-- carry enough to kill it
		if SYNCED[tower.defence] and target and tower.doomed ~= target and entity
			and type(entity.health) == "number" and now - (tower.shellsCheckedAt or 0) >= PREDICT_INTERVAL
		then
			tower.shellsCheckedAt = now
			local shells = 0
			for _, shot in active do
				if shot.targetId == target and shot.defence == MORTAR then
					shells += 1
				end
			end
			if shells > 0 and entity.health <= shells * tower.shotDamage then
				tower.doomed = target
			end
		end

		-- A chained defence is drawn by Projectile.Chain when the server says it
		-- struck, and a synced one by Projectile.Shoot when the server throws
		-- it, so the cadence here draws nothing for either
		local drawsHere = not (tower.look.bolt and tower.look.bolt.chained) and not SYNCED[tower.defence]

		-- The cadence: a shot due at its mark. Not at one already dead -- the
		-- server is choosing again, not shooting it -- and one guessed to have
		-- been finished off that is still being shot at was not.
		tower.sinceShot += dt
		local due = target ~= nil and tower.sinceShot >= tower.interval
		if not target then
			tower.sinceShot = math.min(tower.sinceShot, tower.interval)
		end
		if due and not standing(entity) then
			due = false
		elseif due and drawsHere and tower.doomed == target then
			tower.doomed = nil
		end
		if due then
			tower.dueAt = tower.dueAt or now
		end

		-- Tracked every frame rather than per shot, so the barrel follows a
		-- walking zombie smoothly instead of snapping on the cadence -- while
		-- near enough and in view to be seen doing it. Round on whoever it is
		-- about to shoot: its mark, or the next one once the mark is done for.
		local turned = false
		local seen = away <= AIM_DISTANCE and inView

		-- Its crossbow's string and bolt, while it can be seen: worked before
		-- the barrel is turned, so a turn this frame places them as they are now
		local bowMoved = tower.bow ~= nil and seen and BowRig.update(tower.bow, now)
		local turnNow = seen and (away <= AIM_NEAR or now - (tower.turnedAt or 0) >= 1 / AIM_FAR_RATE)
		if turnNow then
			tower.turnedAt = now
			local aimId = aimIdFor(towerPart, tower, now)
			local targetPos = aimId and targetPosition(aimId)
			if targetPos then
				aim(tower, targetPos)
				turned = aimId == target
			else
				-- Nothing to turn onto, but still rocked by a held prompt
				poseRig(tower)
			end
			tower.turnedOntoMark = turned
		elseif seen then
			-- Between its turns: on its mark as it was at the last one
			turned = tower.turnedOntoMark == true
		end

		-- Moved without a turn to place them: placed on their own
		if bowMoved and tower.posedFrame ~= frameNumber then
			placeBow(tower)
		end

		-- Only once the defence has landed, if it was only just put down, and
		-- its barrel is round on it -- or has had MAX_ALIGN_WAIT to get there,
		-- counted from the landing. Out of sight there is nothing to wait for.
		-- Still on its way in: thrown there and dropping, until it lands
		-- (turned onto its zombie as it falls, so it fires the moment it is down)
		local landing = false
		if seen and due and not tower.rigChecked and now - tower.dueAt < PLACE_WAIT then
			local model = PlacedDefenceController:GetModel(towerPart)
			local dropping = placing[towerPart]
			landing = model ~= nil and model:GetAttribute("Placing") == true and not (dropping and dropping.landed)
		end
		local waitedFrom = math.max(tower.dueAt or now, tower.rigAt or 0)
		local ready = due
			and not landing
			and (not turned or aligned(tower) or now - waitedFrom >= MAX_ALIGN_WAIT or not tower.mobile)
		if ready then
			tower.sinceShot -= tower.interval
			-- A stall should not loose a whole volley at once
			if tower.sinceShot > tower.interval then
				tower.sinceShot = 0
			end
			tower.dueAt = nil

			-- Its crossbow snaps and reloads (BowRig), seen or not, so it is
			-- right whenever it is next looked at
			if tower.bow then
				BowRig.loose(tower.bow, now, tower.interval)
			end

			-- A machine gun's target is told it is under its fire, drawn or
			-- not: the hits that follow stagger it, where a blaster's only
			-- flinch it
			if tower.defence == MACHINE_GUN then
				markMachineGunned(target, tower.interval)
			end

			-- Too far off to make out, it draws nothing at all
			if drawsHere then
				if away <= SHOT_DRAW_DISTANCE then
					spawnShot(towerPart, target, tower.defence, tower.look, tower)
				end

				-- The shot that kills it: the barrel can go to the next one now
				tower.draws = (tower.draws or 0) + 1
				if killsIt(tower, target) then
					tower.doomed = target
					tower.predictedAt = nil
				end
			end
		end

		-- Its burst's sound goes quiet with the gun: no round since the one it
		-- had due, and what is left of the sound fades out. Its next round
		-- starts it again.
		local sounding = tower.shotSoundAt and SHOT_SOUNDS[tower.defence]
		if sounding and sounding.burst and now - tower.firedAt > tower.interval + BURST_SLACK then
			tower.shotSoundAt = nil
			if tower.readySound then
				tower.readySound.stop(BURST_FADE)
			end
		end
	end

	local boltsAt = if PROFILING then os.clock() else 0
	if PROFILING then
		Profiler.addInner("Defence.Projectiles > towers", boltsAt - now, towerCount)
	end

	updateBolts()

	if PROFILING then
		Profiler.addInner("Defence.Projectiles > chain bolts", os.clock() - boltsAt)
	end

	-- Streaks whose shots have landed, closing up or fading, shots or none
	ShotEffects.update(dt)

	if #active == 0 then
		flushBulk()
		return
	end
	local shotsAt = if PROFILING then os.clock() else 0

	-- Walked backwards so removing a shot does not skip the next one
	for index = #active, 1, -1 do
		local shot = active[index]

		-- Struck last frame, its trail run up to the hit: put away now, what
		-- the trail laid left to fade
		if shot.plunged then
			if shot.streak then
				ShotEffects.land(shot.streak)
				shot.streak = nil
			end
			releaseShot(shot)
			table.remove(active, index)
			continue
		end

		shot.elapsed += dt

		-- How far through the shot it is, rather than how far it has left to go
		local alpha = shot.elapsed / shot.flightTime

		-- Unguided: the line was settled at spawn, so this is a multiply-add and
		-- a CFrame add. It never looks the target up, which is most of the cost
		-- of a shot, and a burst of them stays a straight stream.
		if shot.direction then
			if alpha >= 1 then
				if shot.style then
					-- Its streak laid up to where it lands, then the landing
					if shot.streak and shot.streak.shown then
						drawStraightStreak(shot, shot.distance)
					end
					landShot(shot, shot.from + shot.direction * shot.distance, shot.direction)
				else
					releaseShot(shot)
				end
				table.remove(active, index)
				continue
			end

			local travelled = shot.distance * alpha
			local position = shot.from + shot.direction * travelled
			if shotInView(position) then
				table.insert(bulkParts, shot.part)
				table.insert(bulkCFrames, (shot.rotation + position) * shot.offset)
				shot.parked = false
				if shot.streak then
					drawStraightStreak(shot, travelled)
				end
			elseif not shot.parked then
				-- Out of sight: parked once, then left until it is in view again
				table.insert(bulkParts, shot.part)
				table.insert(bulkCFrames, PARK_CFRAME)
				shot.parked = true
				if shot.streak then
					ShotEffects.hide(shot.streak)
				end
			end
			continue
		end

		-- Out of sight, judged from where its target was last seen before
		-- looking the target up -- most of what a shot costs. Parked once and
		-- left there until it is in view again, or lands.
		local seenTo = shot.to or shot.lastTo
		if seenTo and alpha < 1 and shot.elapsed <= MAX_LIFETIME
			and not shotInView(flightPosition(shot, seenTo, alpha))
		then
			if not shot.parked then
				table.insert(bulkParts, shot.part)
				table.insert(bulkCFrames, PARK_CFRAME)
				shot.parked = true
				if shot.streak then
					ShotEffects.hide(shot.streak)
				end
			end
			continue
		end

		-- Fixed for an unguided shot, re-read for a guided one. The fixed case
		-- also means a shot already in the air is not deleted because what it
		-- was aimed at fell over.
		local to = shot.to or targetPosition(shot.targetId)

		-- A guided target that died mid-flight is flown to where it was last seen
		-- rather than deleted in the air. The server still blasts when the flight
		-- time is up, so a vanishing shell hid a hit that really happened.
		if to then
			shot.lastTo = to
		else
			to = shot.lastTo
		end

		if not to or shot.elapsed > MAX_LIFETIME then
			-- Never had a target, or it has been flying too long
			dropShot(shot)
			table.remove(active, index)
			continue
		end

		if alpha >= 1 then
			-- Landed. A mortar shell blasts where it comes down, so whatever it
			-- kills is thrown away from it -- or on along its flight, when it
			-- lands right on top of one.
			if shot.defence == MORTAR then
				-- The bang where it lands: the same explosion a trap and a
				-- bomb make, drawn here since the shell is this client's own
				Trap.Play(to)
				RecentBlasts.Record(to, to - shot.from)
			end
			if shot.style then
				-- Coming in along its last frame's way; its streak laid right up
				-- to where it struck, to close up into it
				local approach = to - shot.lastPosition
				if approach.Magnitude < 1e-3 then
					approach = to - shot.from
				end
				if shot.streak and shot.streak.follows and shot.streak.shown and approach.Magnitude > 1e-4 then
					-- A trail on the shot (an arrow's): carried on into what it
					-- struck by its own length for this one frame, so its trail
					-- runs right up to the hit and the hit goes off at its end.
					-- Put away on the next frame (top of this loop).
					local along = approach.Unit
					local plunge = to + along * shot.back
					table.insert(bulkParts, shot.part)
					table.insert(bulkCFrames, CFrame.lookAt(plunge, plunge + along) * shot.offset)
					if shotInView(to) then
						ShotEffects.hit(shot.style, to, approach, shot.level)
					end
					shot.plunged = true
					continue
				end
				if shot.streak and shot.streak.shown then
					drawCurvedStreak(shot, to, 1, to, approach, 0)
				end
				landShot(shot, to, approach)
			else
				releaseShot(shot)
			end
			table.remove(active, index)
			continue
		end

		local position = flightPosition(shot, to, alpha)

		-- Aimed along where it actually travelled since last frame, which is
		-- what tips the shot up as it rises and down as it falls. Taking the
		-- direction to the target instead would keep it level through the arc.
		local travelled = position - shot.lastPosition
		local facing = if travelled.Magnitude > 1e-4
			then CFrame.lookAt(position, position + travelled) * shot.offset
			else CFrame.new(position) * (shot.part.CFrame - shot.part.Position)

		if shot.streak then
			drawCurvedStreak(shot, to, alpha, position, travelled)
		end

		shot.lastPosition = position
		shot.parked = false

		table.insert(bulkParts, shot.part)
		table.insert(bulkCFrames, facing)
	end

	if PROFILING then
		Profiler.addInner("Defence.Projectiles > shots in the air", os.clock() - shotsAt, #active)
	end

	-- Every barrel turned and every shot moved this frame, together
	flushBulk()
end

-- Turrets dropping in are turned from here (PlacedDefenceController drops them)
PlacedDefenceController:SetPlacingPose(startPlacingPose)

return Projectile
