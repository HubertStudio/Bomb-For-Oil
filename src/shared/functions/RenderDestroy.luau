local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")
-- The camera to judge a zombie by: the player's own, or the Tesla Tower
-- video's for its zombies (viewCamera)
local viewCamera = shared("viewCamera")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")

local DamageHighlight = shared("DamageHighlight")
local Electrocution = shared("Electrocution")
-- A death plays out on the world's clock, slowed in slow motion: its fall, its
-- fade and when the body goes. How often something far off is posed, and the
-- hold for a blast heard late, keep real time.
local worldClock = shared("worldClock")

-- Death animation for an NPC model: it topples over and fades out, then the
-- model is destroyed.
--
-- Deaths are queued rather than started on the spot. A wave wiped out at sunrise
-- would otherwise begin several hundred tween sets in a single frame; instead
-- one queue entry is drained per frame, each entry being a small random batch.
--
-- Takes ownership of the model. BaseRenderer:OnDespawn hands it over and forgets
-- about it, so nothing else poses or destroys it while this runs.
--
-- It hands over the model's limb joints too, and the limbs go down fighting
-- rather than frozen in whatever pose the walk left them: the arms fling up
-- and out as the body goes, flailing, a leg kicks, and the head lolls. All
-- closed form in the time since it started falling, each limb with numbers of
-- its own so no two deaths are the same.
--
-- A zombie the sun killed dies another way ("Tired"): no knock-down, it just
-- gives out. Its torso folds forward at the hips, down to level, the legs
-- staying straight under it; then the whole body, held in that pose, tips
-- over in a direction of its own.
--
-- One electrocuted ("Shocked") -- killed by a tesla's arc, or while still
-- shaking from one -- seizes on its feet: jolted stiff and buzzing hard,
-- strobing blue with arcs crackling over it (Electrocution). Then it goes over
-- backward, stiff as a board, about its heels -- slow to start and quickening
-- -- lands with a thud and a little bounce, and only then goes slack.
--
-- One blown up ("Blasted") -- by a trap or a mortar shell (RecentBlasts) --
-- is thrown high into the air away from the blast, higher and further the
-- closer it stood; one a tier II+ gun's bullet killed (RecentShots), the same
-- way along the bullet's path, higher each tier. It tumbles every which way, its limbs
-- thrashing the whole way up and down. It comes down where its lowest point
-- meets the ground, rolls on into it, bounces and skids, turning as it
-- slides, and tips over flat like dead weight -- landing with a thud and
-- rocking back once or twice -- while its limbs, not carried along stiff,
-- each fall to the ground on their own and splay there. Then it lies still,
-- gives a last twitch, more often than not, and fades.

local FALL_TIME = 0.7 -- how long the topple takes
local FADE_TIME = 0.5 -- fade runs at the end of the fall
local SINK = 1.5 -- studs the body drops as it goes over
local FALL_ANGLE = math.rad(85) -- not quite flat, so it settles at an angle

-- Far from the camera a death is posed every `interval` seconds beyond
-- `beyond` studs (furthest band first) rather than every frame. Its pose is a
-- function of the time since it started, so a skipped frame costs nothing but
-- smoothness. Every frame inside the last band.
local RATE_BANDS = {
	{ beyond = 150, interval = 1 / 5 },
	{ beyond = 90, interval = 1 / 12 },
	{ beyond = 50, interval = 1 / 20 },
	{ beyond = 25, interval = 1 / 30 },
}
for _, band in RATE_BANDS do
	band.beyondSq = band.beyond * band.beyond
end

-- More deaths falling at once than this, and every one of them -- the closest
-- too -- is posed that many times less often, so a massacre costs about what
-- this many deaths do
local FALL_CROWD = 30

-- Deaths shown in full wherever they are (death.always: a boss's, of which
-- there is only ever one): none of the savings above, faded however far off,
-- and started ahead of whatever else is waiting to die
local alwaysShown: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- How many NPCs one queue entry covers. Each frame drains exactly one entry.
local MIN_PER_ENTRY = 1
local MAX_PER_ENTRY = 3

local random = Random.new()

-- The limbs through the fall. Angles are how far each limb is turned from
-- where it was when it died: swing forward (and on up overhead), spread out
-- to its own side.
local ARM_REACH_MIN = math.rad(60) -- where an arm is flung to, picked per arm
local ARM_REACH_MAX = math.rad(150)
local ARM_SPREAD_MIN = math.rad(15)
local ARM_SPREAD_MAX = math.rad(60)
local ARM_FLING_RATE = 7 -- 1/s; how fast an arm gets there
local ARM_FLAIL = math.rad(28) -- the thrash on top, dying away
local ARM_FLAIL_RATE = 16 -- rad/s
local ARM_FLAIL_DECAY = 3 -- 1/s

local LEG_KICK_MIN = math.rad(25) -- one leg kicks out as it goes over
local LEG_KICK_MAX = math.rad(50)
local LEG_KICK_PEAK = 0.18 -- seconds to the top of the kick
local LEG_OTHER = math.rad(10) -- the other just buckles a little
local LEG_SPREAD_MAX = math.rad(18)

local HEAD_LOLL = math.rad(35) -- flops back or forward, either way
local HEAD_SHAKE = math.rad(12)

-- The tired death, two motions with nothing else moving:
--   1. The torso folds forward at the hips, TIRED_FOLD_ANGLE in
--      TIRED_FOLD_TIME. Only the upper body turns: the legs are turned back by
--      the same amount at the hips, so they stay straight and planted.
--   2. The whole body tips over, about its feet, in a random direction --
--      slow to start and quickening, like dead weight. It starts going over
--      TIRED_FALL_START into the fold, so it is still bending as it falls.
local TIRED_FOLD_ANGLE = math.rad(90)
local TIRED_FOLD_TIME = 0.6
local TIRED_FALL_START = 0.25 -- seconds into the fold that it starts to go over
local TIRED_FALL_ANGLE = math.rad(80)
local TIRED_FALL_TIME = 0.7
local TIRED_SINK = 0.8 -- studs down by the time it is on the ground
local TIRED_LIE_TIME = 0.3 -- lying there before it is gone
local TIRED_FADE_TIME = 0.5
local TIRED_TOTAL = math.max(TIRED_FOLD_TIME, TIRED_FALL_START + TIRED_FALL_TIME) + TIRED_LIE_TIME

-- A boss's death ("Colossus"): a giant felled, start to gone.
--   blow     the killing blow rocks it back, the arms coming up a little, a
--            shudder through it
--   teeter   it rocks forward a moment, as if it might stay up
--   over     backward, about its heels, slow and then all at once like a
--            felled tree, the arms coming up in front of it
--   landing  one heavy bounce off the ground, the arms flopping out to its
--            sides and the head turning over -- then still, sinking a little
--            into the ground as it fades
-- Heights are shares of how far its hips stand off the ground, so it reads the
-- same at any size.
local COLOSSUS_FALL_START = 0.7
local COLOSSUS_FALL_TIME = 1
local COLOSSUS_LANDED = COLOSSUS_FALL_START + COLOSSUS_FALL_TIME
local COLOSSUS_FALL_ANGLE = math.rad(84)
local COLOSSUS_FADE_TIME = 1
local COLOSSUS_TOTAL = 3.6
-- Its heels, behind its feet by this share of the hips' height: what it goes
-- over about
local COLOSSUS_HEELS = 0.1
-- From whatever pose it died in -- mid-stride, mid-swing -- to the death's own,
-- the body and the limbs together, over this long
local COLOSSUS_LET_GO = 0.45

-- What a boss's death is worked out from as it starts (startDeath)
type Colossus = {
	root: BasePart,
	start: CFrame, -- the root stood upright, with nothing on it
	posed: CFrame, -- the pose it died in, as a turn of `start`: let go of
	hips: Vector3,
	heels: Vector3, -- on the ground, what it goes over about
	forward: Vector3, -- the way it faced, flat
	foldAxis: Vector3, -- up × forward: tips the top of the body forward
	height: number, -- its hips off the ground
	lean: number, -- which way it turns as it goes: -1 its left, 1 its right
}

-- A kill: knocked back away from whoever is looking -- the one usually doing
-- the shooting. Thrown back fast and slowing, off the ground for a moment,
-- going over backward as it goes; then down, and fading.
local KNOCK_TIME = 0.6 -- the throw and the fall
local KNOCK_DISTANCE = 5 -- studs it is thrown back
local KNOCK_HOP = 1.2 -- studs off the ground at the top of it
local KNOCK_FALL = math.rad(85) -- over on its back, not quite flat
local KNOCK_SINK = 1 -- studs into the ground by the end, lying down
local KNOCK_TWIST = math.rad(25) -- turned up to this far either way, so no two land alike
local KNOCK_LIE_TIME = 0.05
local KNOCK_FADE_TIME = 0.4
local KNOCK_TOTAL = KNOCK_TIME + KNOCK_LIE_TIME + KNOCK_FADE_TIME

-- Electrocuted
local SHOCKED_SEIZE = 0.45 -- on its feet, seizing
local SHOCKED_BUZZ = 1.5 -- harder than a shock it lives through
local SHOCKED_FALL = 0.4 -- going over, stiff
local SHOCKED_FALL_ANGLE = math.rad(86) -- on its back, not quite flat
local SHOCKED_TWIST = math.rad(30) -- off straight back, either way, so no two land alike
local SHOCKED_EDGE = 0.5 -- studs behind its feet that it goes over about: its heels
local SHOCKED_SINK = 0.2 -- studs into the ground by the time it is down
local SHOCKED_BOUNCE = math.rad(5) -- back up off the ground as it lands...
local SHOCKED_BOUNCE_TIME = 0.14 -- ...and down again
local SHOCKED_SLACK = 0.55 -- how much of the stiff pose it loses once down
local SHOCKED_SLACK_TIME = 0.3
local SHOCKED_LIE_TIME = 0.15
local SHOCKED_FADE_TIME = 0.4
local SHOCKED_LANDED = SHOCKED_SEIZE + SHOCKED_FALL
local SHOCKED_TOTAL = SHOCKED_LANDED + SHOCKED_BOUNCE_TIME + SHOCKED_LIE_TIME + SHOCKED_FADE_TIME
-- How long it strobes and crackles: the seize, and the start of the fall
local SHOCKED_FLICKER_TIME = SHOCKED_SEIZE + 0.15
local SHOCKED_ARC_TIME = SHOCKED_SEIZE + 0.1

-- Blown up. Power, 0 to 1, is how close to the blast it stood (RecentBlasts):
-- each range below runs from a blast at the edge of its reach to one at its
-- feet, and every throw is then BLAST_VARY more or less of that, at random, so
-- a crowd caught in one blast scatters rather than flying as one.
local BLAST_GRAVITY = 90 -- studs/s²: lighter than the world's, so the flight reads
local BLAST_HEIGHT_MIN = 5.5 -- studs it is thrown up...
local BLAST_HEIGHT_MAX = 11
local BLAST_THROW_MIN = 5 -- ...and studs a second it is thrown out
local BLAST_THROW_MAX = 13
local BLAST_SPREAD = math.rad(25) -- off straight away from the blast, either way
-- Its tumble: two spins, each about an axis picked at random, one on top of
-- the other at speeds that do not match -- so no two bodies turn alike and
-- none turns the same way twice
local BLAST_SPIN_MIN = math.rad(360) -- the main spin, a second
local BLAST_SPIN_MAX = math.rad(900)
local BLAST_TWIST_MIN = 0.35 -- the second, as a share of the main one
local BLAST_TWIST_MAX = 0.7
local BLAST_VARY = 0.18
local BLAST_MAX_FLIGHT = 2.5 -- seconds: however far down the ground is, it is down by then

-- Coming down. It hits, rolls on a little with its spin, bounces and skids,
-- turning as it slides; tips over flat -- slow to start and quickening, the way
-- dead weight goes over -- lands with a thud, rocks back once or twice, and is
-- still.
local BLAST_ROLL_ON = 0.12 -- seconds its spin carries it on into the ground before dying away
local BLAST_BOUNCE = 1.3 -- studs it bounces back up as it hits, at full power (half that at none)
local BLAST_BOUNCE_TIME = 0.3
local BLAST_SKID = 0.18 -- seconds its skid across the ground takes to die away
local BLAST_SLIDE_TURN = math.rad(160) -- how fast it turns as it skids, at most, either way
local BLAST_SLIDE_TURN_TIME = 0.25 -- seconds that dies away over
local BLAST_TOPPLE_MIN = 0.22 -- seconds to tip over flat, from a little way off it...
local BLAST_TOPPLE_MAX = 0.42 -- ...to right over
local BLAST_THUD = 0.22 -- studs it bounces as it lands flat
local BLAST_THUD_TIME = 0.16
local BLAST_ROCK = math.rad(9) -- rocking back off the ground, having gone right over
local BLAST_ROCK_RATE = 15 -- rad/s
local BLAST_ROCK_DECAY = 6 -- 1/s
local BLAST_STILL = 0.5 -- seconds from landing flat to lying still
local BLAST_LIE_TIME = 0.45
local BLAST_FADE_TIME = 0.45
-- Looking for the ground where it will come down: from this far above where
-- its feet were to this far below
local BLAST_GROUND_ABOVE = 10
local BLAST_GROUND_BELOW = 30

-- Its limbs: flung out by the blast to a pose of their own and thrashing on
-- top of it the whole time it is in the air -- two waves each, at rates that
-- do not match, so the thrashing never settles into a rhythm. How they come
-- down is below (BLAST_LIE_*).
local BLAST_ARM_REACH_MIN = math.rad(60)
local BLAST_ARM_REACH_MAX = math.rad(170)
local BLAST_ARM_SPREAD_MIN = math.rad(30)
local BLAST_ARM_SPREAD_MAX = math.rad(90)
local BLAST_LEG_KICK = math.rad(45) -- either way
local BLAST_LEG_SPREAD_MIN = math.rad(10)
local BLAST_LEG_SPREAD_MAX = math.rad(45)
local BLAST_HEAD_THROW = math.rad(35) -- either way
local BLAST_THRASH_ARM = math.rad(60)
local BLAST_THRASH_LEG = math.rad(42)
local BLAST_THRASH_HEAD = math.rad(28)
local BLAST_THRASH_RATE_MIN = 11 -- rad/s, the slower of a limb's two waves
local BLAST_THRASH_RATE_MAX = 16
local BLAST_FLING = 14 -- 1/s: how fast the blast flings them out
-- Once it is down, each limb falls to the ground on its own -- from the moment
-- it hits, a moment apart -- and splays there: arms out to the sides, legs a
-- little apart, the head lolled over to one side, each settling as it lands
-- (the head swinging most). They jolt as the body thuds down flat, and most
-- bodies give one last twitch of an arm or a leg a moment after -- both along
-- the ground rather than up off it or down into it, which it would be on its
-- back one way and on its front the other.
local BLAST_LIE_ARM_SPREAD_MIN = math.rad(20)
local BLAST_LIE_ARM_SPREAD_MAX = math.rad(85)
local BLAST_LIE_LEG_SPREAD_MIN = math.rad(4)
local BLAST_LIE_LEG_SPREAD_MAX = math.rad(25)
local BLAST_LIE_HEAD_TURN = math.rad(40) -- either way
local BLAST_FALL_FREQ = 12 -- rad/s: how quickly a limb falls to the ground...
local BLAST_FALL_DAMPING = 0.7 -- ...and how little it swings past (much less and it dips into the ground)
local BLAST_HEAD_DAMPING = 0.5 -- the head, lolling over, swings past further
local BLAST_FALL_DELAY = 0.08 -- each starts falling up to this long after the body hits
local BLAST_CALM = 0.12 -- seconds for the thrashing to die away once it hits
local BLAST_JOLT = math.rad(10) -- as the body thuds down flat
local BLAST_TWITCH_CHANCE = 0.6
local BLAST_TWITCH = math.rad(16)
local BLAST_TWITCH_AFTER_MIN = 0.2 -- seconds after it lands flat
local BLAST_TWITCH_AFTER_MAX = 0.55

-- On a slope the ground where it lands is not at the height of its feet, so
-- it is found: a ray down onto where it will come to rest, starting this far
-- above its feet and reaching this far below them. The body follows the
-- ground down (or up) as it is thrown, and lies along the slope there.
local KNOCK_GROUND_ABOVE = 6
local KNOCK_GROUND_BELOW = 14
-- Steepest slope it will lie along, so a wall caught by the ray does not
-- stand it on its head
local KNOCK_MAX_SLOPE = math.rad(45)

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
-- Only what is solid: zombies, effects and other see-through clutter have
-- collision off and are not what it lands on
groundParams.RespectCanCollide = true
groundParams.IgnoreWater = true

--[=[
	Where a knocked-back body comes to rest across the ground: how far above
	(or below) its feet the ground is there, and how much further over it goes
	to lie along the slope -- more on ground falling away from it, less on
	ground rising. Remembered against the direction it was worked out for, so
	a knock turned late (RecentBlasts) works it out again.
]=]
local function knockGround(knock)
	if knock.groundFor == knock.away then
		return knock.groundRise, knock.groundTilt
	end
	knock.groundFor = knock.away

	-- Where the body comes to rest: thrown KNOCK_DISTANCE, or for one going
	-- over stiff, about half its height out from its heels
	local landing = knock.feet + knock.away * (knock.landing or KNOCK_DISTANCE)
	-- Not itself, and not a player standing where it lands
	local ignore = { knock.model }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	groundParams.FilterDescendantsInstances = ignore
	local hit = workspace:Raycast(
		landing + Vector3.new(0, KNOCK_GROUND_ABOVE, 0),
		Vector3.new(0, -(KNOCK_GROUND_ABOVE + KNOCK_GROUND_BELOW), 0),
		groundParams
	)

	local rise, tilt = 0, 0
	if hit then
		rise = hit.Position.Y - knock.feet.Y
		-- The slope along the way it is going over: positive where the
		-- ground falls away behind it, so it goes further over
		tilt = math.clamp(math.asin(math.clamp(hit.Normal:Dot(knock.away), -1, 1)), -KNOCK_MAX_SLOPE, KNOCK_MAX_SLOPE)
	end

	knock.groundRise, knock.groundTilt = rise, tilt
	return rise, tilt
end

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- How far the torso has folded at t
local function tiredFold(t: number): number
	return TIRED_FOLD_ANGLE * smoothstep(t / TIRED_FOLD_TIME)
end

-- How far the whole body has tipped over at t, and how far it has sunk
local function tiredFall(t: number): (number, number)
	local u = math.clamp((t - TIRED_FALL_START) / TIRED_FALL_TIME, 0, 1)
	local e = u * u
	return TIRED_FALL_ANGLE * e, TIRED_SINK * e
end

-- A limb through the tired death: only the legs, turned back at the hips by
-- as much as the torso has folded, so they stay straight under it. Everything
-- else rides along as it was.
local function tiredLimbPose(limb, t: number): (number, number)
	if limb.kind == "Leg" then
		return tiredFold(t), 0
	end
	return 0, 0
end

-- Rising from 0 to 1 at `peak` seconds, falling away after: (t/p)·e^(1 - t/p)
local function bump(t: number, peak: number): number
	if t <= 0 then
		return 0
	end
	local x = t / peak
	return x * math.exp(1 - x)
end

-- Numbers of its own for each limb, picked once as the death starts
local function rollLimb(limb, kicker: boolean)
	local roll = {
		phase = random:NextNumber(0, math.pi * 2),
	}
	if limb.kind == "Arm" then
		roll.reach = random:NextNumber(ARM_REACH_MIN, ARM_REACH_MAX)
		roll.spread = random:NextNumber(ARM_SPREAD_MIN, ARM_SPREAD_MAX)
	elseif limb.kind == "Leg" then
		roll.kick = if kicker then random:NextNumber(LEG_KICK_MIN, LEG_KICK_MAX) else LEG_OTHER
		roll.spread = random:NextNumber(0, LEG_SPREAD_MAX)
	else
		roll.loll = HEAD_LOLL * (if random:NextNumber() < 0.5 then -1 else 1)
	end
	return roll
end

-- How far a limb is swung and spread, t seconds into the fall
local function limbPose(limb, roll, t: number): (number, number)
	if limb.kind == "Arm" then
		local flung = 1 - math.exp(-ARM_FLING_RATE * t)
		-- Ramped in from nothing, so the first frame does not snap the arm
		local flail = ARM_FLAIL * math.exp(-ARM_FLAIL_DECAY * t) * (1 - math.exp(-20 * t))
		return roll.reach * flung + flail * math.sin(ARM_FLAIL_RATE * t + roll.phase),
			roll.spread * flung + flail * 0.6 * math.sin(ARM_FLAIL_RATE * 0.8 * t + roll.phase * 1.7)
	elseif limb.kind == "Leg" then
		-- Kicks, then settles back to half of it
		return roll.kick * (bump(t, LEG_KICK_PEAK) * 0.5 + 0.5 * (1 - math.exp(-6 * t))),
			roll.spread * (1 - math.exp(-5 * t))
	end
	-- The head: lolls one way, shaking as it goes
	return roll.loll * (1 - math.exp(-6 * t)) + HEAD_SHAKE * math.exp(-4 * t) * (1 - math.exp(-20 * t)) * math.sin(14 * t + roll.phase),
		0
end

-- 0 before `a`, 1 after `b`, easing between
local function ramp(t: number, a: number, b: number): number
	return smoothstep((t - a) / (b - a))
end

-- How far through going over a boss's death is, 0 to 1
local function colossusOver(t: number): number
	return math.clamp((t - COLOSSUS_FALL_START) / COLOSSUS_FALL_TIME, 0, 1)
end

--[=[
	The body through a boss's death, t seconds in: `fold` forward at the hips,
	`tip` forward about its heels (back when negative), `roll` its top over to
	its right, `yaw` round to its left, and `lift` up in studs.
]=]
local function colossusBody(colossus: Colossus, t: number)
	-- The blow, rocking it back, and the shudder through it
	local blow = bump(t, 0.12)
	local shudder = math.rad(2) * math.exp(-t / 0.1) * math.sin(2 * math.pi * 14 * t)

	-- Teetering forward a moment before it goes
	local catch = 0
	if t > 0.3 and t < COLOSSUS_FALL_START then
		catch = math.rad(3) * math.sin(math.pi * (t - 0.3) / (COLOSSUS_FALL_START - 0.3))
	end

	-- Going over backward: slow, then all at once
	local u = colossusOver(t)
	local over = u ^ 2.2

	-- One heavy bounce back up off the ground, and a shudder
	local since = t - COLOSSUS_LANDED
	local bounce, thud = 0, 0
	if since >= 0 then
		local v = math.clamp(since / 0.4, 0, 1)
		bounce = math.rad(4) * math.sin(math.pi * v) * (1 - v)
		thud = math.rad(1.5) * math.exp(-since / 0.12) * math.sin(2 * math.pi * 12 * since)
	end

	-- Curled a little forward at the waist as it goes back, flat once down
	local fold = math.rad(-10) * blow + shudder + math.rad(8) * math.sin(math.pi * u)
	local tip = math.rad(-5) * blow + catch - COLOSSUS_FALL_ANGLE * over + bounce + thud
	local roll = colossus.lean * math.rad(3) * smoothstep(u) + thud * 0.5
	local yaw = colossus.lean * math.rad(6) * smoothstep(u)
	local sinking = ramp(t, COLOSSUS_TOTAL - COLOSSUS_FADE_TIME - 0.2, COLOSSUS_TOTAL)
	local lift = colossus.height * (0.02 * blow - 0.04 * sinking)

	return fold, tip, roll, yaw, lift
end

--[=[
	A limb through a boss's death, t seconds in: its swing, spread and twist on
	top of the rig's rest pose. `fold` is the body's (colossusBody).
]=]
local function colossusLimb(colossus: Colossus, limb, t: number, fold: number): (number, number, number)
	local u = colossusOver(t)
	local since = t - COLOSSUS_LANDED
	local hanging = ramp(t, 0.15, 0.4)
	local goingOver = ramp(t, COLOSSUS_FALL_START - 0.05, COLOSSUS_FALL_START + 0.2)
	local landed = ramp(t, COLOSSUS_LANDED - 0.1, COLOSSUS_LANDED + 0.02)

	if limb.kind == "Arm" then
		-- Coming up a little with the blow, hanging a moment, up in front of it
		-- as it goes back, and flopped out to its sides once it is down
		local slap = if since >= 0 then math.rad(8) * math.exp(-since / 0.12) * math.sin(2 * math.pi * 6 * since) else 0
		local swing = math.rad(20) * bump(t, 0.15) * (1 - hanging)
			+ math.rad(8) * hanging * (1 - goingOver)
			+ math.rad(60) * smoothstep(u) * goingOver * (1 - landed)
			+ (math.rad(10) + slap) * landed
		local spread = math.rad(25) * bump(t, 0.18) * (1 - hanging)
			+ math.rad(10) * hanging * (1 - goingOver)
			+ (math.rad(10) + math.rad(20) * smoothstep(u)) * goingOver * (1 - landed)
			+ (math.rad(50) + slap * 0.5) * landed
		return swing, spread, 0
	elseif limb.kind == "Leg" then
		-- Kept straight under the hips however the body folds about them,
		-- lifting a little off the ground as it lands and dropping back
		local kick = if since >= 0 then math.rad(8) * bump(since, 0.1) else 0
		return fold + kick, math.rad(4) * ramp(t, 0.2, 0.6) + math.rad(6) * landed, 0
	end

	-- The head: snapped back by the blow, tucked in as it goes over, knocked
	-- as it lands and left turned over to one side
	local knock = if since >= 0 then math.rad(8) * math.exp(-since / 0.1) * math.sin(2 * math.pi * 7 * since) else 0
	local swing = math.rad(12) * bump(t, 0.1) - math.rad(18) * math.sin(math.pi * u) + knock
	return swing, 0, colossus.lean * math.rad(20) * landed
end

-- An electrocuted death, t seconds in: how much of the stiff pose is showing
-- -- jolted in, held through the fall, half let go once it is down -- and how
-- hard it is buzzing: flat out on its feet, dying away as it goes over
local function shockedEnvelope(shocked, t: number): (number, number)
	local pose = Electrocution.jolt(t, shocked.from)
	if t > SHOCKED_LANDED then
		pose *= 1 - SHOCKED_SLACK * smoothstep((t - SHOCKED_LANDED) / SHOCKED_SLACK_TIME)
	end
	return pose, SHOCKED_BUZZ * (1 - smoothstep((t - SHOCKED_SEIZE) / SHOCKED_FALL))
end

-- Numbers of its own for each limb of a body blown up, picked as it goes up:
-- how it thrashes in the air, and how it lies once it is down
local function rollBlast(limb)
	local rate = random:NextNumber(BLAST_THRASH_RATE_MIN, BLAST_THRASH_RATE_MAX)
	local roll = {
		rate = rate,
		rate2 = rate * random:NextNumber(1.6, 2.2),
		phase = random:NextNumber(0, math.pi * 2),
		phase2 = random:NextNumber(0, math.pi * 2),
		phase3 = random:NextNumber(0, math.pi * 2),
		phase4 = random:NextNumber(0, math.pi * 2),
		fallDelay = random:NextNumber(0, BLAST_FALL_DELAY),
		damping = BLAST_FALL_DAMPING,
		jolt = BLAST_JOLT * random:NextNumber(0.5, 1) * (if random:NextNumber() < 0.5 then -1 else 1),
		lieTwist = 0,
	}
	if limb.kind == "Arm" then
		roll.reach = random:NextNumber(BLAST_ARM_REACH_MIN, BLAST_ARM_REACH_MAX)
		roll.spread = random:NextNumber(BLAST_ARM_SPREAD_MIN, BLAST_ARM_SPREAD_MAX)
		roll.thrash = BLAST_THRASH_ARM
		roll.lieSwing = random:NextNumber(math.rad(-10), math.rad(15))
		roll.lieSpread = random:NextNumber(BLAST_LIE_ARM_SPREAD_MIN, BLAST_LIE_ARM_SPREAD_MAX)
	elseif limb.kind == "Leg" then
		roll.reach = random:NextNumber(-BLAST_LEG_KICK, BLAST_LEG_KICK)
		roll.spread = random:NextNumber(BLAST_LEG_SPREAD_MIN, BLAST_LEG_SPREAD_MAX)
		roll.thrash = BLAST_THRASH_LEG
		roll.lieSwing = random:NextNumber(math.rad(-8), math.rad(8))
		roll.lieSpread = random:NextNumber(BLAST_LIE_LEG_SPREAD_MIN, BLAST_LIE_LEG_SPREAD_MAX)
	else
		roll.reach = random:NextNumber(-BLAST_HEAD_THROW, BLAST_HEAD_THROW)
		roll.spread = 0
		roll.thrash = BLAST_THRASH_HEAD
		roll.damping = BLAST_HEAD_DAMPING
		roll.lieSwing = random:NextNumber(math.rad(-10), math.rad(5))
		roll.lieSpread = 0
		roll.lieTwist = random:NextNumber(-BLAST_LIE_HEAD_TURN, BLAST_LIE_HEAD_TURN)
	end
	return roll
end

-- A damped spring let go from 1 toward 0, t seconds on: swinging a little past
-- 0 on its way there, the less `damping` the further
local function springFrom(t: number, freq: number, damping: number): number
	if t <= 0 then
		return 1
	end
	local decay = damping * freq
	local swing = freq * math.sqrt(1 - damping * damping)
	return math.exp(-decay * t) * (math.cos(swing * t) + (decay / swing) * math.sin(swing * t))
end

-- A limb in the air, t seconds in: flung out to its pose with the thrashing on
-- top, `calm` (1 down to 0) of that thrashing left
local function blastAirPose(limb, roll, t: number, calm: number): (number, number)
	local flung = 1 - math.exp(-BLAST_FLING * t)
	-- Ramped in from nothing, so the first frame does not snap the limb
	local thrash = roll.thrash * (1 - math.exp(-15 * t)) * calm

	-- Two waves on each of its two ways of turning, at rates that do not match
	local swing = (math.sin(roll.rate * t + roll.phase) + 0.5 * math.sin(roll.rate2 * t + roll.phase2)) / 1.5
	local spread = (math.sin(roll.rate * 0.83 * t + roll.phase3) + 0.5 * math.sin(roll.rate2 * 1.13 * t + roll.phase4)) / 1.5

	if limb.kind == "Head" then
		return roll.reach * flung + thrash * swing, 0
	end
	return roll.reach * flung + thrash * swing, roll.spread * flung + thrash * 0.7 * spread
end

--[=[
	How far a limb of a body blown up is swung, spread and twisted, t seconds
	in. In the air, it thrashes. Once the body is down, the thrashing dies away
	and -- a moment after, its own -- the limb falls to the ground from wherever
	it was, on a spring, to lie as its roll says; it jolts as the body thuds
	down flat, and may twitch once after.
]=]
local function blastLimbPose(limb, roll, t: number, blasted: any): (number, number, number)
	local downAt = blasted.downAt
	if not downAt then
		local swing, spread = blastAirPose(limb, roll, t, 1)
		return swing, spread, 0
	end

	local fallAt = downAt + roll.fallDelay
	if t < fallAt then
		local swing, spread = blastAirPose(limb, roll, t, math.exp(-(t - downAt) / BLAST_CALM))
		return swing, spread, 0
	end

	-- Falling to the ground on its own, from where it was when it began to
	local fromSwing, fromSpread = blastAirPose(limb, roll, fallAt, math.exp(-roll.fallDelay / BLAST_CALM))
	local left = springFrom(t - fallAt, BLAST_FALL_FREQ, roll.damping)
	local swing = roll.lieSwing + (fromSwing - roll.lieSwing) * left
	local spread = roll.lieSpread + (fromSpread - roll.lieSpread) * left
	local twist = roll.lieTwist * (1 - left)

	-- Jolted as the body thuds down flat, and maybe a last twitch: along the
	-- ground, out to its side or in
	local flatFor = t - downAt - blasted.toppleTime
	if flatFor > 0 then
		spread += roll.jolt * math.exp(-8 * flatFor) * math.sin(18 * flatFor)
		local twitchAfter = roll.twitchAfter
		if twitchAfter and flatFor > twitchAfter then
			local since = flatFor - twitchAfter
			spread += math.sign(roll.jolt) * BLAST_TWITCH * math.exp(-10 * since) * math.sin(22 * since)
		end
	end

	return swing, spread, twist
end

-- How far a body blown up reaches below its middle, turned by `turn` from how
-- it stood: its box's half-sizes, along each of the box's turned axes
local function blastReach(blasted: any, turn: CFrame): number
	local frame = turn * blasted.boxRotation
	local half = blasted.half
	return math.abs(frame.XVector.Y) * half.X + math.abs(frame.YVector.Y) * half.Y + math.abs(frame.ZVector.Y) * half.Z
end

--[=[
	The turn that lays a body blown up flat, from the turn it hit the ground
	at: its long axis level, along the way it already pointed, and its thin
	axis upright -- on its back or its front, whichever was already more the
	way up.
]=]
local function blastFlat(blasted: any, turn: CFrame): CFrame
	local frame = turn * blasted.boxRotation
	local half = blasted.half
	-- The thinner of the box's two sideways axes is front to back
	local thinIsZ = half.Z <= half.X
	local thin = if thinIsZ then frame.ZVector else frame.XVector

	local long = Vector3.new(frame.YVector.X, 0, frame.YVector.Z)
	if long.Magnitude < 1e-3 then
		-- Came down standing: topples the way it was flying
		long = blasted.away
	end
	long = long.Unit
	local up = if thin.Y < 0 then -Vector3.yAxis else Vector3.yAxis

	local flat
	if thinIsZ then
		flat = CFrame.fromMatrix(Vector3.zero, long:Cross(up), long, up)
	else
		flat = CFrame.fromMatrix(Vector3.zero, up, long, up:Cross(long))
	end
	return flat * blasted.boxRotation:Inverse()
end

--[=[
	Where a body blown up has its middle, t seconds in, and how it is turned
	from how it stood. Up, it is a plain throw under BLAST_GRAVITY, tumbling at
	a steady rate; past the top of it, the moment its lowest point reaches the
	ground it is down, and from then on it settles: bounces once, skids to a
	stop, and rolls flat, its lowest point kept on the ground all the while.
]=]
-- Where a body blown up is, t seconds into its flight: its middle, and how it
-- is turned -- its two spins, one on top of the other
local function blastedFlight(blasted: any, t: number): (Vector3, CFrame)
	local middle = blasted.middle + blasted.velocity * t - Vector3.new(0, 0.5 * BLAST_GRAVITY * t * t, 0)
	return middle, CFrame.fromAxisAngle(blasted.axis, blasted.spin * t) * CFrame.fromAxisAngle(blasted.axis2, blasted.spin2 * t)
end

-- How far above the ground its lowest point is, t seconds into its flight
local function blastedClearance(blasted: any, t: number): number
	local middle, turn = blastedFlight(blasted, t)
	return middle.Y - blastReach(blasted, turn) - blasted.groundY
end

local function blastedPose(blasted: any, t: number): (Vector3, CFrame)
	if not blasted.downAt then
		local middle, turn = blastedFlight(blasted, t)

		local falling = t > blasted.velocity.Y / BLAST_GRAVITY
		if not falling or (blastedClearance(blasted, t) > 0 and t < BLAST_MAX_FLIGHT) then
			blasted.airAt = t
			return middle, turn
		end

		-- Down. When exactly is found between the last pose in the air and
		-- this one, however far apart those were, so it lands on the ground
		-- rather than a frame's fall into it.
		local low, high = blasted.airAt or 0, t
		if blastedClearance(blasted, low) > 0 then
			for _ = 1, 8 do
				local mid = (low + high) / 2
				if blastedClearance(blasted, mid) > 0 then
					low = mid
				else
					high = mid
				end
			end
		end
		local downAt = high
		local downMiddle, downTurn = blastedFlight(blasted, downAt)

		-- Its lowest point on the ground from here. It lies flat however its
		-- spin has carried it on by the time it stops rolling, and takes the
		-- longer to tip over flat the further over it has to go.
		local velocity = blasted.velocity
		blasted.downAt = downAt
		blasted.downMiddle = Vector3.new(downMiddle.X, 0, downMiddle.Z)
		blasted.downTurn = downTurn
		blasted.skid = Vector3.new(velocity.X, 0, velocity.Z)
		blasted.slideTurn = random:NextNumber(-BLAST_SLIDE_TURN, BLAST_SLIDE_TURN)

		local rolledOn = CFrame.fromAxisAngle(blasted.axis, blasted.spin * BLAST_ROLL_ON) * downTurn
		local flat = blastFlat(blasted, rolledOn)
		local overAxis, over = (flat * rolledOn:Inverse()):ToAxisAngle()
		if over < 0.05 or overAxis.Magnitude < 1e-3 then
			-- Already as good as flat: rocks about the way it was going
			overAxis = Vector3.yAxis:Cross(blasted.away)
		end
		blasted.flat = flat
		blasted.toppleTime = BLAST_TOPPLE_MIN + (BLAST_TOPPLE_MAX - BLAST_TOPPLE_MIN) * math.clamp(over / math.pi, 0, 1)
		blasted.rockAxis = overAxis.Unit
		blasted.rock = BLAST_ROCK * math.clamp(over / (math.pi / 2), 0.35, 1)
	end

	local down = t - blasted.downAt

	-- Rolling on into the ground, the spin dying away...
	local rolled = CFrame.fromAxisAngle(blasted.axis, blasted.spin * BLAST_ROLL_ON * (1 - math.exp(-down / BLAST_ROLL_ON)))
		* blasted.downTurn

	-- ...tipping over flat out of it, slow to start and quickening; then flat,
	-- with a thud and a rock back off the ground, dying away
	local turn
	local thud = 0
	local topple = blasted.toppleTime
	if down < topple then
		local over = down / topple
		turn = rolled:Lerp(blasted.flat, over * over)
	else
		local flatFor = down - topple
		local rock = -blasted.rock * math.exp(-BLAST_ROCK_DECAY * flatFor) * math.sin(BLAST_ROCK_RATE * flatFor)
		turn = CFrame.fromAxisAngle(blasted.rockAxis, rock) * blasted.flat
		if flatFor < BLAST_THUD_TIME then
			thud = BLAST_THUD * math.sin(math.pi * flatFor / BLAST_THUD_TIME)
		end
	end

	-- Turning as it skids, that dying away with the skid
	local slide = blasted.slideTurn * BLAST_SLIDE_TURN_TIME * (1 - math.exp(-down / BLAST_SLIDE_TURN_TIME))
	turn = CFrame.fromAxisAngle(Vector3.yAxis, slide) * turn

	-- Bounced back up off the ground as it hits
	local bounce = 0
	if down < BLAST_BOUNCE_TIME then
		bounce = BLAST_BOUNCE * (0.5 + 0.5 * blasted.power) * math.sin(math.pi * down / BLAST_BOUNCE_TIME)
	end

	local skid = blasted.skid * (BLAST_SKID * (1 - math.exp(-down / BLAST_SKID)))
	local start = blasted.downMiddle + skid
	return Vector3.new(start.X, blasted.groundY + blastReach(blasted, turn) + bounce + thud, start.Z), turn
end

-- Writes the joint: turned about the joint by the fall, on top of `from` --
-- however the limb was already turned when it died
local function writeLimb(limb, from: CFrame, swing: number, spread: number, twist: number?)
	local motor = limb.motor
	if not motor.Parent then
		return
	end
	local joint = limb.joint
	local rotation = CFrame.fromAxisAngle(limb.right, swing)
		* CFrame.fromAxisAngle(limb.forward, -limb.side * spread)
	-- Turned about its own length too: a head lolling over to one side
	if twist and twist ~= 0 then
		rotation *= CFrame.fromAxisAngle(limb.right:Cross(limb.forward), twist)
	end
	motor[limb.field] = CFrame.new(joint) * rotation * from * CFrame.new(-joint) * limb.base
end

-- Every death with limbs to move, stepped from one Heartbeat while any are
-- falling
local falling = {}
local limbConnection: RBXScriptConnection? = nil

local function stepLimbs()
	local now = worldClock.now()
	local real = os.clock()
	local camera = workspace.CurrentCamera
	local ownPos = if camera then camera.CFrame.Position else nil
	-- A video showing zombies (viewCamera): each judged from the camera nearest it
	local judged = viewCamera.active()

	-- How crowded the falling is (FALL_CROWD)
	local fallingCount = 0
	for _ in falling do
		fallingCount += 1
	end
	local crowd = math.max(fallingCount / FALL_CROWD, 1)

	for model, entry in falling do
		if not model.Parent then
			falling[model] = nil
			continue
		end

		-- Far off: only posed as often as its band allows (RATE_BANDS). Not a
		-- body blown up: its flight is quick and wild, and a few poses of it
		-- a second read as a still body jumping about the sky. Nor one shown in
		-- full wherever it is (alwaysShown).
		local cameraPos = if judged then viewCamera.position(entry.root.Position) else ownPos
		if cameraPos and not entry.blasted and not entry.always then
			local offset = entry.root.Position - cameraPos
			local distSq = offset:Dot(offset)
			local interval = 0
			for _, band in RATE_BANDS do
				if distSq > band.beyondSq then
					interval = band.interval
					break
				end
			end
			if crowd > 1 then
				interval = math.max(interval, 1 / 60) * crowd
			end
			if real - entry.posedAt < interval then
				continue
			end
		end
		entry.posedAt = real

		local t = now - entry.start

		local knock = entry.knock
		if knock then
			-- Thrown back -- fast, then slowing -- with a hop over the top of
			-- it, going over backward about its feet as it goes
			local u = math.clamp(t / KNOCK_TIME, 0, 1)
			local out = 1 - (1 - u) ^ 3
			local hop = 4 * KNOCK_HOP * u * (1 - u)
			local feet = knock.feet
			local rise, tilt = knockGround(knock)
			local over = 1 - (1 - u) ^ 2
			knock.root.CFrame = CFrame.new(
				feet + knock.away * (KNOCK_DISTANCE * out) + Vector3.new(0, rise * out + hop - KNOCK_SINK * u * u, 0)
			)
				* CFrame.fromAxisAngle(Vector3.yAxis, knock.twist * out)
				* CFrame.fromAxisAngle(knock.axis, (KNOCK_FALL + tilt) * over)
				* CFrame.new(-feet)
				* knock.start
		end

		local tired = entry.tired
		if tired then
			-- Folded about the hips toward the way it faced, then the whole
			-- folded body tipped about its feet the way it is going over
			local hips, feet = tired.hips, tired.feet
			local fall, sink = tiredFall(t)
			local folded = CFrame.new(hips)
				* CFrame.fromAxisAngle(tired.foldAxis, tiredFold(t))
				* CFrame.new(-hips)
			local tipped = CFrame.new(feet - Vector3.new(0, sink, 0))
				* CFrame.fromAxisAngle(tired.fallAxis, fall)
				* CFrame.new(-feet)
			tired.root.CFrame = tipped * folded * tired.start
		end

		local shocked = entry.shocked
		local shockPose, shockBuzz = 0, 0
		if shocked then
			shockPose, shockBuzz = shockedEnvelope(shocked, t)

			-- Seizing on its feet...
			local jolt = Electrocution.bodyJolt(shocked.feet, shocked.forward, shocked.seed, t, shockPose, shockBuzz, 0)

			-- ...then over about its heels, gathering speed, following the
			-- ground down (or up) to where it lands, with a bounce off it
			local u = math.clamp((t - SHOCKED_SEIZE) / SHOCKED_FALL, 0, 1)
			local rise, tilt = knockGround(shocked)
			local angle = (SHOCKED_FALL_ANGLE + tilt) * u * u
			if t > SHOCKED_LANDED then
				local v = math.clamp((t - SHOCKED_LANDED) / SHOCKED_BOUNCE_TIME, 0, 1)
				angle -= SHOCKED_BOUNCE * math.sin(math.pi * v)
			end

			local edge = shocked.edge
			local topple = CFrame.new(edge + Vector3.new(0, (rise - SHOCKED_SINK) * u, 0))
				* CFrame.fromAxisAngle(shocked.axis, angle)
				* CFrame.new(-edge)
			shocked.root.CFrame = topple * jolt * shocked.start
		end

		local blasted = entry.blasted
		if blasted then
			-- Turned about its middle, wherever that has been thrown to
			local middle, turn = blastedPose(blasted, t)
			blasted.root.CFrame = CFrame.new(middle) * turn * CFrame.new(-blasted.middle) * blasted.start
		end

		-- A boss's: folded at the hips, then the whole of it tipped, rolled and
		-- turned about its heels
		local colossus = entry.colossus
		local colossusFold = 0
		if colossus then
			local fold, tip, roll, yaw, lift = colossusBody(colossus, t)
			colossusFold = fold
			local hips, heels = colossus.hips, colossus.heels
			local folded = CFrame.new(hips) * CFrame.fromAxisAngle(colossus.foldAxis, fold) * CFrame.new(-hips)
			local toppled = CFrame.new(heels + Vector3.new(0, lift, 0))
				* CFrame.fromAxisAngle(Vector3.yAxis, yaw)
				* CFrame.fromAxisAngle(colossus.forward, roll)
				* CFrame.fromAxisAngle(colossus.foldAxis, tip)
				* CFrame.new(-heels)
			-- Out of the pose it died in, on the same curve the limbs come out of
			-- theirs: a leg's lean against a bent-over body goes as the bend does
			local stood = colossus.start * colossus.posed:Lerp(CFrame.identity, smoothstep(t / COLOSSUS_LET_GO))
			colossus.root.CFrame = toppled * folded * stood
		end

		for i, limb in entry.limbs do
			if colossus then
				-- Out of the pose it died in, into the death's own
				local from = entry.from[i]:Lerp(CFrame.identity, smoothstep(t / COLOSSUS_LET_GO))
				local swing, spread, twist = colossusLimb(colossus, limb, t, colossusFold)
				writeLimb(limb, from, swing, spread, twist)
				continue
			end

			local swing, spread
			if tired then
				swing, spread = tiredLimbPose(limb, t)
			elseif blasted then
				local twist
				swing, spread, twist = blastLimbPose(limb, entry.rolls[i], t, blasted)
				writeLimb(limb, entry.from[i], swing, spread, twist)
				continue
			elseif shocked then
				swing, spread = Electrocution.limbPose(limb.kind, shocked.seed, i, t, shockPose, shockBuzz, 0)
			else
				swing, spread = limbPose(limb, entry.rolls[i], t)
			end
			writeLimb(limb, entry.from[i], swing, spread)
		end
	end

	if next(falling) == nil and limbConnection then
		limbConnection:Disconnect()
		limbConnection = nil
	end
end

local function startLimbs(model: Model, limbs, tired: any?, knock: any?, shocked: any?, blasted: any?, colossus: Colossus?)
	local rolls = {}

	-- One leg kicks; which one is down to chance
	local legs = {}
	for i, limb in limbs do
		if limb.kind == "Leg" then
			table.insert(legs, i)
		end
	end
	local kicker = if #legs > 0 then legs[random:NextInteger(1, #legs)] else nil

	-- Where each limb already was -- mid-rise, mid-flinch -- so the fall
	-- carries on from that pose instead of snapping back to the rig's own first.
	-- (The walk's part of the pose is in Transform, which nothing touches now,
	-- so it carries on by itself.)
	--
	-- Electrocuted, without the flinch's turn: that is where a shock still
	-- playing has the limbs, and the death's own seize takes over from it.
	local from = {}
	for i, limb in limbs do
		rolls[i] = if blasted then rollBlast(limb) else rollLimb(limb, i == kicker)
		local flinch = if shocked then CFrame.identity else (limb.flinchRotation or CFrame.identity)
		from[i] = (limb.spawnRotation or CFrame.identity)
			* flinch
			* (limb.gaitRotation or CFrame.identity)
	end

	falling[model] = {
		start = worldClock.now(),
		posedAt = -math.huge,
		root = model.PrimaryPart,
		limbs = limbs,
		rolls = rolls,
		from = from,
		tired = tired,
		knock = knock,
		shocked = shocked,
		blasted = blasted,
		colossus = colossus,
		-- Shown in full wherever it is (alwaysShown)
		always = alwaysShown[model] == true,
	}

	if not limbConnection then
		limbConnection = RunService.Heartbeat:Connect(Profiler.wrap("FX.Death limbs", stepLimbs))
	end
end

-- Every body fading out, stepped from one Heartbeat while any are, rather than
-- a tween per part: a wave dying at sunrise was hundreds of tweens at once.
-- Stepped as often as its distance band allows, like the fall (RATE_BANDS).
-- Past NO_FADE_DISTANCE it does not fade at all -- it is simply gone when the
-- death ends.
local NO_FADE_DISTANCE = 150

local fading = {}
local fadeConnection: RBXScriptConnection? = nil

local function stepFades()
	local now = worldClock.now()
	local real = os.clock()
	local camera = workspace.CurrentCamera
	local ownPos = if camera then camera.CFrame.Position else nil
	-- A video showing zombies (viewCamera): each judged from the camera nearest it
	local judged = viewCamera.active()

	for index = #fading, 1, -1 do
		local entry = fading[index]
		if now < entry.start then
			continue
		end

		local t = math.clamp((now - entry.start) / entry.duration, 0, 1)
		local cameraPos = if judged then viewCamera.position(entry.root.Position) else ownPos
		if t < 1 and cameraPos and entry.root.Parent and not entry.always then
			local offset = entry.root.Position - cameraPos
			local distSq = offset:Dot(offset)
			local interval = 0
			for _, band in RATE_BANDS do
				if distSq > band.beyondSq then
					interval = band.interval
					break
				end
			end
			if real - entry.posedAt < interval then
				continue
			end
		end
		entry.posedAt = real

		local from = entry.from
		for i, part in entry.parts do
			part.Transparency = from[i] + (1 - from[i]) * t
		end

		if t >= 1 then
			-- Swapped with the last rather than shifted down
			fading[index] = fading[#fading]
			fading[#fading] = nil
		end
	end

	if #fading == 0 and fadeConnection then
		fadeConnection:Disconnect()
		fadeConnection = nil
	end
end

-- Fades `parts` out over `duration`, starting `delay` from now
local function startFade(root: BasePart, parts: { BasePart }, delay: number, duration: number)
	-- Shown in full wherever it is (alwaysShown): faded however far off
	local model = root.Parent
	local always = model ~= nil and alwaysShown[model] == true

	local camera = viewCamera.get(root.Position)
	if not always and camera and (root.Position - camera.CFrame.Position).Magnitude > NO_FADE_DISTANCE then
		return
	end

	local from = table.create(#parts)
	for i, part in parts do
		from[i] = part.Transparency
	end

	table.insert(fading, {
		root = root,
		parts = parts,
		from = from,
		start = worldClock.now() + delay,
		duration = duration,
		posedAt = -math.huge,
		always = always,
	})

	if not fadeConnection then
		fadeConnection = RunService.Heartbeat:Connect(Profiler.wrap("FX.Death fades", stepFades))
	end
end

-- The limbs handed over with each model, and how it dies, until its death
-- starts
local pendingLimbs = setmetatable({}, { __mode = "k" })
local pendingDeath = setmetatable({}, { __mode = "k" })

-- Ring-style queue with explicit head/tail: table.remove(queue, 1) would shift
-- every remaining element, which is O(n) per frame on a wave of hundreds.
local queue = {}
local head = 1
local tail = 0
local connection: RBXScriptConnection? = nil

-- Where a body bends at the waist: the hip joints, averaged. Each leg's joint
-- sits in its body part at limb.joint, which no turn about the joint ever
-- moves. `fallback` for a rig with no legs.
local function hipsOf(limbs: { any }?, fallback: Vector3): Vector3
	if not limbs then
		return fallback
	end

	local sum, count = Vector3.zero, 0
	for _, limb in limbs do
		if limb.kind == "Leg" then
			local motor = limb.motor
			local bodyPart = if limb.field == "C0" then motor.Part0 else motor.Part1
			if bodyPart then
				sum += bodyPart.CFrame:PointToWorldSpace(limb.joint)
				count += 1
			end
		end
	end
	return if count > 0 then sum / count else fallback
end

local function startDeath(model: Model)
	if not model:IsDescendantOf(workspace) then
		model:Destroy()
		return
	end

	local root = model.PrimaryPart
	if not root then
		model:Destroy()
		return
	end

	-- Anchor the root so the corpse is driven by the tween rather than physics.
	-- The rest of the rig is jointed to it and follows. Collisions go off so a
	-- pile of bodies cannot shove players around.
	root.Anchored = true

	local parts = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false

			-- Skip parts that are already invisible: fading them to 1 is a no-op,
			-- and tweening them wastes a tween per part on a large wave.
			if descendant.Transparency < 1 then
				table.insert(parts, descendant)
			end
		end
	end

	local limbs = pendingLimbs[model]
	pendingLimbs[model] = nil
	local death = pendingDeath[model]
	pendingDeath[model] = nil

	-- Under way: too late now for a strike drawn after the death to change how
	-- it goes (BaseRenderer:Electrocute)
	if death then
		death.started = true
	end

	if death and death.style == "Colossus" and death.forward then
		-- A boss going down (COLOSSUS_*): driven every frame from the shared
		-- step, the body and the limbs on one clock
		local ok, box, size = pcall(function()
			local cf, sz = model:GetBoundingBox()
			return cf, sz
		end)
		-- Stood upright over the ground it is on, as its renderer hands it over,
		-- and the pose it died in -- mid-stride, mid-swing -- as a turn of that.
		-- Played from that pose instead, a body folded over in a blow went over
		-- past flat and into the ground.
		local posed = root.CFrame
		local start = death.upright or posed
		local feetY = death.groundY or (if ok and box then box.Position.Y - size.Y / 2 else start.Position.Y)
		local hips = death.hips or hipsOf(limbs, start.Position)
		local height = math.max(hips.Y - feetY, 1)
		local forward = death.forward

		local colossus: Colossus = {
			root = root,
			start = start,
			posed = start:ToObjectSpace(posed),
			hips = hips,
			heels = Vector3.new(hips.X, feetY, hips.Z) - forward * (height * COLOSSUS_HEELS),
			forward = forward,
			foldAxis = Vector3.yAxis:Cross(forward),
			height = height,
			-- Which way it turns as it goes, down to chance
			lean = if random:NextNumber() < 0.5 then -1 else 1,
		}
		startLimbs(model, limbs or {}, nil, nil, nil, nil, colossus)

		-- Whoever asked is told where and when it will hit the ground, its hips
		-- coming down behind its heels: the boss's thud is timed off this
		-- (BaseRenderer.DeathFalls)
		if death.falls then
			task.spawn(death.falls, colossus.heels - forward * height, COLOSSUS_LANDED)
		end

		startFade(root, parts, COLOSSUS_TOTAL - COLOSSUS_FADE_TIME, COLOSSUS_FADE_TIME)

		worldClock.delay(COLOSSUS_TOTAL, function()
			model:Destroy()
		end)
		return
	end

	if death and death.style == "Tired" and death.forward then
		-- Given out: driven every frame from the shared step rather than a
		-- tween, the body and the limbs on one clock. Turned about the bottom
		-- of the body, so it goes over its own feet.
		local ok, box, size = pcall(function()
			local cf, sz = model:GetBoundingBox()
			return cf, sz
		end)
		local start = root.CFrame
		local feetY = if ok and box then box.Position.Y - size.Y / 2 else start.Position.Y
		local feet = Vector3.new(start.Position.X, feetY, start.Position.Z)

		-- Where it folds
		local hips = hipsOf(limbs, start.Position)

		-- Goes over any way at all
		local yaw = random:NextNumber(0, math.pi * 2)
		local fallDirection = Vector3.new(math.cos(yaw), 0, math.sin(yaw))

		local tired = {
			root = root,
			start = start,
			hips = hips,
			feet = feet,
			-- up × d tips the top of the body toward d
			foldAxis = Vector3.yAxis:Cross(death.forward),
			fallAxis = Vector3.yAxis:Cross(fallDirection),
		}
		startLimbs(model, limbs or {}, tired)

		startFade(root, parts, TIRED_TOTAL - TIRED_FADE_TIME, TIRED_FADE_TIME)

		worldClock.delay(TIRED_TOTAL, function()
			model:Destroy()
		end)
		return
	end

	if death and death.style == "Blasted" and death.away then
		local ok, box, size = pcall(function()
			local cf, sz = model:GetBoundingBox()
			return cf, sz
		end)
		local start = root.CFrame
		local boxFrame = if ok and box then box else start
		local half = (if ok and size then size else Vector3.new(2, 5, 1)) / 2
		local middle = boxFrame.Position
		local feetY = middle.Y - half.Y

		local power = math.clamp(death.power or 0.6, 0, 1)
		local function vary(): number
			return 1 + random:NextNumber(-BLAST_VARY, BLAST_VARY)
		end

		-- Away from the blast, a little either way -- along a bullet's path,
		-- less (death.spread); up by enough to reach its height under
		-- BLAST_GRAVITY
		local spread = death.spread or BLAST_SPREAD
		local away = CFrame.fromAxisAngle(Vector3.yAxis, random:NextNumber(-spread, spread))
			:VectorToWorldSpace(death.away)
		-- A higher-tier gun's kill goes up `lift` times as high (RecentShots'
		-- LAUNCH_BY_TIER); a blast's is 1
		local height = (BLAST_HEIGHT_MIN + (BLAST_HEIGHT_MAX - BLAST_HEIGHT_MIN) * power) * vary() * (death.lift or 1)
		local rise = math.sqrt(2 * BLAST_GRAVITY * height)
		local throw = (BLAST_THROW_MIN + (BLAST_THROW_MAX - BLAST_THROW_MIN) * power) * vary()

		-- Tumbling every which way: two spins about axes of their own
		local spin = (BLAST_SPIN_MIN + (BLAST_SPIN_MAX - BLAST_SPIN_MIN) * power) * vary()
		local spin2 = spin * random:NextNumber(BLAST_TWIST_MIN, BLAST_TWIST_MAX)

		-- Where it comes down, and so where to look for the ground: first as
		-- if that were level with its feet, then again at the ground found
		-- there. Lying, its middle rests its thinnest half above the ground.
		local lying = math.min(half.X, half.Z)
		local function flightTo(groundY: number): number
			local drop = middle.Y - (groundY + lying)
			local root2 = rise * rise + 2 * BLAST_GRAVITY * drop
			return if root2 > 0 then (rise + math.sqrt(root2)) / BLAST_GRAVITY else 2 * rise / BLAST_GRAVITY
		end
		local groundY = feetY
		local flight = flightTo(groundY)
		local landing = middle + away * (throw * flight)

		-- Not itself, and not a player standing where it lands
		local ignore: { Instance } = { model }
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(ignore, player.Character)
			end
		end
		groundParams.FilterDescendantsInstances = ignore
		local hit = workspace:Raycast(
			Vector3.new(landing.X, feetY + BLAST_GROUND_ABOVE, landing.Z),
			Vector3.new(0, -(BLAST_GROUND_ABOVE + BLAST_GROUND_BELOW), 0),
			groundParams
		)
		if hit then
			groundY = hit.Position.Y
			flight = flightTo(groundY)
		end
		flight = math.min(flight, BLAST_MAX_FLIGHT)

		local blasted = {
			root = root,
			start = start,
			boxRotation = boxFrame.Rotation,
			half = half,
			middle = middle,
			away = away,
			velocity = away * throw + Vector3.new(0, rise, 0),
			axis = random:NextUnitVector(),
			spin = spin,
			axis2 = random:NextUnitVector(),
			spin2 = spin2,
			power = power,
			groundY = groundY,
		}
		startLimbs(model, limbs or {}, nil, nil, nil, blasted)

		-- More often than not, one arm or leg gives a last twitch once it is down
		local entry = falling[model]
		if entry and random:NextNumber() < BLAST_TWITCH_CHANCE then
			local twitchers = {}
			for i, limb in entry.limbs do
				if limb.kind ~= "Head" then
					table.insert(twitchers, i)
				end
			end
			if #twitchers > 0 then
				local roll: any = entry.rolls[twitchers[random:NextInteger(1, #twitchers)]]
				roll.twitchAfter = random:NextNumber(BLAST_TWITCH_AFTER_MIN, BLAST_TWITCH_AFTER_MAX)
			end
		end

		-- Down (at the latest), over flat, still, lain there, faded
		local total = flight + BLAST_TOPPLE_MAX + BLAST_STILL + BLAST_LIE_TIME + BLAST_FADE_TIME
		startFade(root, parts, total - BLAST_FADE_TIME, BLAST_FADE_TIME)

		worldClock.delay(total, function()
			model:Destroy()
		end)
		return
	end

	if death and death.style == "Shocked" then
		local ok, box, size = pcall(function()
			local cf, sz = model:GetBoundingBox()
			return cf, sz
		end)
		local start = root.CFrame
		local feetY = if ok and box then box.Position.Y - size.Y / 2 else start.Position.Y
		local feet = Vector3.new(start.Position.X, feetY, start.Position.Z)
		local height = if ok and size then size.Y else 5

		-- Faces the way it was facing; goes over backward, a little off
		-- straight back. Without a facing, away from the shot.
		local forward = death.forward
		if not forward then
			local away = death.away
			if not away then
				local yaw = random:NextNumber(0, math.pi * 2)
				away = Vector3.new(math.cos(yaw), 0, math.sin(yaw))
			end
			forward = -away
		end
		local fallDirection = CFrame.fromAxisAngle(Vector3.yAxis, random:NextNumber(-SHOCKED_TWIST, SHOCKED_TWIST))
			:VectorToWorldSpace(-forward)

		local shocked = {
			-- Left out of the ground ray, which would otherwise land on itself
			model = model,
			root = root,
			start = start,
			feet = feet,
			forward = forward,
			-- What knockGround measures the landing along, and how far out
			away = fallDirection,
			landing = height * 0.5,
			edge = feet + fallDirection * SHOCKED_EDGE,
			-- up x direction tips the top of the body that way
			axis = Vector3.yAxis:Cross(fallDirection),
			seed = death.seed or random:NextNumber(0, 100),
			from = death.shockFrom or 0,
		}
		startLimbs(model, limbs or {}, nil, nil, shocked)

		-- The strobe and the arcs, on the same clock as the seize
		DamageHighlight.Shock(model, SHOCKED_FLICKER_TIME)
		local anchors = if limbs then Electrocution.Anchors(limbs) else nil
		if anchors then
			Electrocution.Arcs(anchors, SHOCKED_ARC_TIME)
		end

		startFade(root, parts, SHOCKED_TOTAL - SHOCKED_FADE_TIME, SHOCKED_FADE_TIME)

		worldClock.delay(SHOCKED_TOTAL, function()
			model:Destroy()
		end)
		return
	end

	if death and death.style == "Knockback" and death.away then
		-- Killed: thrown back from the shot and over backward, the limbs
		-- flailing as for any other death. Stepped every frame, body and limbs
		-- on one clock, about the bottom of the body.
		local ok, box, size = pcall(function()
			local cf, sz = model:GetBoundingBox()
			return cf, sz
		end)
		local start = root.CFrame
		local feetY = if ok and box then box.Position.Y - size.Y / 2 else start.Position.Y

		local knock = {
			-- Left out of the ground ray, which would otherwise land on itself
			model = model,
			root = root,
			start = start,
			feet = Vector3.new(start.Position.X, feetY, start.Position.Z),
			away = death.away,
			-- up × away tips the top of the body away: over on its back
			axis = Vector3.yAxis:Cross(death.away),
			twist = random:NextNumber(-KNOCK_TWIST, KNOCK_TWIST),
		}
		-- Handed back on the death, so a direction learnt a moment late -- a
		-- blast heard after the death it caused -- can still turn it
		death.knock = knock
		startLimbs(model, limbs or {}, nil, knock)

		startFade(root, parts, KNOCK_TOTAL - KNOCK_FADE_TIME, KNOCK_FADE_TIME)

		worldClock.delay(KNOCK_TOTAL, function()
			model:Destroy()
		end)
		return
	end

	if limbs and #limbs > 0 then
		startLimbs(model, limbs)
	end

	-- Topple sideways, direction randomised so a crowd does not fall as one.
	local start = root.CFrame
	local tipDirection = if random:NextNumber() < 0.5 then 1 else -1
	local target = start
		* CFrame.Angles(0, random:NextNumber(-math.pi, math.pi), 0)
		* CFrame.Angles(FALL_ANGLE * tipDirection, 0, 0)
	target = target - Vector3.new(0, SINK, 0)

	-- At the world's speed as it starts, the length of a fall that much slower
	TweenService:Create(
		root,
		TweenInfo.new(FALL_TIME / worldClock.scale(), Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ CFrame = target }
	):Play()

	-- Fade at the tail of the fall so the body is visibly on the ground first
	startFade(root, parts, FALL_TIME - FADE_TIME, FADE_TIME)

	worldClock.delay(FALL_TIME, function()
		model:Destroy()
	end)
end

-- Drains a single queue entry: between MIN_PER_ENTRY and MAX_PER_ENTRY NPCs.
local function stepQueue()
	local count = random:NextInteger(MIN_PER_ENTRY, MAX_PER_ENTRY)

	local now = os.clock()
	for _ = 1, count do
		if head > tail then
			break
		end

		local model = queue[head]

		-- Held a moment for a blast that may yet claim it (BaseRenderer's
		-- DEATH_BLAST_GRACE). The ones behind wait with it, in order.
		local death = model and pendingDeath[model]
		if death and death.holdUntil and now < death.holdUntil then
			break
		end

		queue[head] = nil
		head += 1

		-- It may have been destroyed by something else while it sat in the queue
		if model and model.Parent then
			startDeath(model)
		end
	end

	if head > tail then
		-- Drained: reset the indices and stop stepping until the next death
		head, tail = 1, 0
		if connection then
			connection:Disconnect()
			connection = nil
		end
	end
end

-- `death` says how it dies: nil (or "Topple") for the plain topple,
-- { style = "Knockback", away = <flat direction> } for a kill,
-- { style = "Tired", forward = <flat facing> } for one the sun wore out,
-- { style = "Colossus", forward = <flat facing>, falls = <function>? } for a
-- boss going down -- `falls(where, inSeconds)` told as it starts when its body
-- will hit the ground -- or
-- { style = "Shocked", forward = <flat facing>, shockFrom = <0..>, seed } for
-- one electrocuted, or { style = "Blasted", away = <flat direction>, power =
-- <0..1>, spread = <radians>?, lift = <number>? } for one blown up -- `spread`
-- how far off `away` it may go either way, BLAST_SPREAD if not given; `lift`
-- times as high as a blast throws it, 1 if not given. It may be changed until the
-- death starts, which marks it `started`.
local function RenderDestroy(model: Model?, limbs: { any }?, death: { [string]: any }?)
	if not model then
		return
	end

	if limbs then
		pendingLimbs[model] = limbs
	end
	if death then
		pendingDeath[model] = death
	end

	if death and death.always then
		-- Shown in full wherever it is: ahead of the rest, started on the next
		-- step rather than after however many are already waiting to die
		alwaysShown[model] = true
		head -= 1
		queue[head] = model
	else
		tail += 1
		queue[tail] = model
	end

	if not connection then
		connection = RunService.Heartbeat:Connect(Profiler.wrap("FX.Death queue", stepQueue))
	end
end

return RenderDestroy
