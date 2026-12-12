--!nonstrict

local Players = game:GetService("Players")

local RenderDestroy = shared("RenderDestroy")
local NetworkSettings = shared("NetworkSettings")
local SpawnConfig = shared("SpawnConfig")
local EnemyCombatConfig = shared("EnemyCombatConfig")
local RecentBlasts = shared("RecentBlasts")
local RecentShots = shared("RecentShots")
local Electrocution = shared("Electrocution")
local DamageHighlight = shared("DamageHighlight")
local Profiler = shared("Profiler")
-- What the zombie does is timed by the world's clock, which runs slow in slow
-- motion: its climb out of the ground, and its walk after the server's point
-- (OnMove's dt is the world's too, NPCSystem). What only paces the work --
-- how often something far off is posed -- and the shock, the machine gun's
-- stagger and the death, timed with the effects they belong to, keep real time.
local worldClock = shared("worldClock")
-- The camera to judge a zombie by: the player's own, or the Tesla Tower
-- video's for its zombies (viewCamera)
local viewCamera = shared("viewCamera")

-- The debug profiler: what each part of OnMove took this frame, over every
-- zombie posed, handed over once a frame by NPCSystem (FlushProfile)
local PROFILING = Profiler.enabled
local sectionTime = { steer = 0, ground = 0, facing = 0, gait = 0, effects = 0 }
local SECTION_LABELS = {
	steer = "NPC OnMove: steering",
	ground = "NPC OnMove: ground ray",
	facing = "NPC OnMove: facing",
	gait = "NPC OnMove: gait",
	effects = "NPC OnMove: flinch/stagger/shock/spawn",
}

-- Y is not replicated. The server only ever moves NPCs on X and Z, so the
-- client owns the height: it starts from the Y that came with the spawn and
-- from then on follows the ground itself.
local MOB_FOLDER_NAME = "Zombies" -- must match NPCSystem's, so NPCs ignore each other

local GROUND_RAY_UP = 8 -- start the ray this far above the last known height
local GROUND_RAY_DOWN = 24 -- and cast this far past it
-- How quickly the height eases toward the ground: each frame closes speed * dt
-- of the remaining gap, so 20 settles twice as fast as 10.
--
-- Only the default. Each zombie's renderer sets its own as self.groundLerpSpeed
-- (its GROUND_LERP_SPEED); a renderer that does not gets this.
local GROUND_LERP_SPEED_DEFAULT = 22
local GROUND_RAY_INTERVAL = 7 -- poses between casts, per NPC, at the most...
-- ...and a cast every this many studs it walks, however seldom it is posed (the
-- LOD poses a distant zombie a few times a second): sampled further apart than
-- this, a slope rises past MAX_STEP_UP between samples, every one of them reads
-- as a wall, and the zombie is left behind at the foot of it, walking into it
local GROUND_SAMPLE_SPACING = 0.75
-- On a slope, a cast every this many studs instead: climbing, the height moves
-- on with every sample, and that far apart it climbs in steps
local GROUND_SLOPE_SPACING = 0.1
-- Ground tilted more than this off level (its normal's Y below the cosine) is a
-- slope: about 6 degrees
local SLOPE_NORMAL_Y = 0.995

-- What the ground ray found, kept per patch of ground GROUND_CACHE_CELL studs
-- across (and per GROUND_CACHE_BAND of height, for ground under ground) for
-- GROUND_CACHE_LIFE seconds. A wave walks the same few paths, so most casts
-- would find what the zombie in front already found. Dropped whole once it
-- holds GROUND_CACHE_MAX patches.
local GROUND_CACHE_CELL = 1
local GROUND_CACHE_BAND = 6
local GROUND_CACHE_LIFE = 20
local GROUND_CACHE_MAX = 20000

-- The ground ray is for following slopes, not for climbing things. A slope
-- changes height gradually; an obstacle presents a step. Anything that would
-- raise the NPC by more than this is treated as an obstacle and ignored, so it
-- keeps its height and walks past rather than up -- the server's whisker
-- avoidance is what steers it around.
local MAX_STEP_UP = 1.5
-- Dropping is allowed much more freely, so walking off a ledge still works
local MAX_STEP_DOWN = 16

-- Walking. Where the model is drawn across the ground, and which way it faces,
-- are this client's own. The server sends a point that heads straight for the
-- player and corners the instant they change direction; drawn as it is, the
-- zombie pivoted on the spot. Instead it is steered like something walking
-- (see _steer):
--
--   It walks the path the server's point took a moment ago, and reads which
--   way that path is going over MOVE_COURSE of it, so when the player changes
--   direction it carries on the way it was going for about a quarter of a
--   second before it reacts.
--
--   Its heading swings at a limited rate (MOVE_TURN_RATE), so a change of
--   course bends into a curve. It slows into a sharp turn -- right round, it
--   all but stops, turns in a tight arc and hurries back -- and closes on
--   where the server has it as it goes (MOVE_CATCHUP).
--
--   It faces the player, but never further off the way it is walking than
--   FACE_LEAD: walking at them it looks straight at them; when they cut
--   across, its body leads the turn by that much and comes round with the
--   path. Slowed to a shuffle, closed to arm's reach (FACE_NEAR..FACE_FAR) or
--   attacking, it simply faces what it is after.
--
-- Why the path is read over MOVE_COURSE rather than from one update to the
-- next: the server's positions are rounded to 0.2 studs and a zombie moves
-- about 0.3 studs between updates, so the direction from one to the next
-- swings by up to twenty degrees either way -- and the crowd shoving it adds
-- more. Turned by that, the body shook left and right.
--
-- The server only checks a shot's range, never where the model stood, so the
-- drawn zombie may stray a little: MOVE_MAX_DRIFT out in the open, tightening
-- to MOVE_CLOSE_DRIFT within reach of the player, so a bite lands where it
-- looks like it should.
local MOVE_REACTION = 0.12 -- seconds behind the server's point it walks its path (the course adds more)
local MOVE_COURSE = 0.4 -- seconds of the path its direction and pace are read over
local MOVE_LAG_SHARE = 0.5 -- most of MOVE_MAX_DRIFT that lag may take up, for a fast zombie
local MOVE_DELAY_EASE = 0.25 -- seconds for the lag to settle when that changes
local MOVE_TRAIL = 48 -- recent server points kept to walk the path from...
local MOVE_TRAIL_SPACING = 1 / 60 -- ...no closer together than this, whatever the frame rate
local MOVE_TURN_RATE = math.rad(270) -- how fast its heading can swing, a second
local MOVE_TURN_BOOST = 1.5 -- studs of drift at which it turns twice as fast
local MOVE_CATCHUP = 1.5 -- 1/s: how hard it closes on where the server has it
local MOVE_SHARP_SLOW = 0.35 -- share of its pace kept heading straight away from where it means to go
local MOVE_HURRY = 1.4 -- the most it speeds up to catch up, as a share of the server's pace...
local MOVE_HURRY_MIN = 4 -- ...or this many studs a second, whichever is more
local MOVE_STEER_FROM = 0.8 -- studs a second: slower than this it shuffles, with no turning circle
local MOVE_FOLLOW = 8 -- 1/s: how closely it keeps to the server's point within reach of the player
local MOVE_BLEND_EASE = 0.3 -- seconds to go between walking and closing in, so it cannot flap between them
local MOVE_MAX_DRIFT = 2.5 -- studs from the server's point, out in the open
local MOVE_CLOSE_DRIFT = 0.5 -- studs, within reach of the player or while attacking
local MOVE_SNAP = 8 -- studs: further than this is a correction, landed on at once

local FACE_TURN_RATE = math.rad(360) -- the fastest the body turns, a second
local FACE_SMOOTH = 0.15 -- seconds it takes to settle onto a new facing
local FACE_LEAD = math.rad(25) -- how far off the way it walks it may face, toward the player
local FACE_WALK_FROM = 1 -- studs a second: slower than this it faces what it is after...
local FACE_WALK_FULL = 2.5 -- ...and from this, the way it is walking
local FACE_NEAR = 4 -- studs from the player: closer than this it faces them...
local FACE_FAR = 8 -- ...and past this, the way it is walking

-- Hit flinch. A hit snaps the body back, away from whoever is looking at it,
-- pivoting on the feet, then it springs upright again and overshoots a little
-- forward before it settles. Pure maths -- one damped spring per NPC, stepped
-- in OnMove -- so it plays over any walk or attack the limbs are doing.
--
-- The spring is x'' = -FREQ² x - 2·DAMPING·FREQ·x'. A hit adds to its velocity
-- rather than restarting it, so a burst of shots stacks into a bigger stagger
-- instead of snapping back to upright on every one.
local FLINCH_FREQ = 18 -- rad/s; higher snaps back faster
local FLINCH_DAMPING = 0.45 -- below 1, so it overshoots forward once
local FLINCH_KICK = 7 -- velocity one hit adds; peaks at about 16 degrees
local FLINCH_MAX_ANGLE = math.rad(28) -- however many hits stack up
local FLINCH_PUSH = 1.38 -- studs shoved back per radian of tilt
local FLINCH_STEP = 1 / 60 -- the spring's largest step, so a long frame stays stable

-- The left hand flinches too: a hit jerks it up -- or up and out to the
-- side, a different way each hit -- and it springs back down. A spring of its
-- own, quicker than the body's, posed through the shoulder joint the way the
-- spawn poses the limbs, so it plays on top of the walk or the attack.
local HAND_FLINCH_FREQ = 16 -- rad/s
local HAND_FLINCH_DAMPING = 0.5
local HAND_FLINCH_KICK = 26 -- velocity one hit adds; peaks at about 50 degrees
local HAND_FLINCH_MAX_ANGLE = math.rad(85) -- however many hits stack up
local HAND_FLINCH_DIAGONAL = math.rad(55) -- the furthest out to the side a hit throws it

-- Under machine-gun fire. A machine gun lands hit after hit faster than a
-- flinch can play out, and kicked by every one the body twitched like a fault.
-- So each of its hits adds to a pressure that drains away
-- (FIRE_DRAIN), and once there is enough of it the zombie staggers instead of
-- flinching: it reels as if a shoulder had been hit -- twisted with that
-- shoulder going back, tipped away from it, leaning back and shoved back a
-- step, that arm flung back and out, the other thrown up, that leg stepping
-- back, its head snapping back a moment after -- then lunges forward out of
-- it and walks on. Still under fire, it reels again before it has quite
-- recovered, mostly to the other side, so a long burst has it lurching into
-- the hail, knocked this way and that, rather than shaking on the spot.
--
-- Only a machine gun's hits count: the zombie it is firing on is told so by
-- the client drawing its shots (Projectile, machineGunnedUntil). A blaster's
-- -- however fast it fires -- and anything else's are the ordinary flinch, as
-- is a machine gun's first hit or two.
local FIRE_DRAIN = 0.4 -- seconds for the pressure to drain to about a third
local STAGGER_FROM = 2 -- pressure at which a hit makes it stagger (one hit alone is 1)...
local STAGGER_FULL = 4 -- ...and at which it staggers its hardest (about nine hits a second)
local STAGGER_TIME = 0.9 -- one stagger, from the hit to walking on
local STAGGER_RISE = 0.07 -- seconds to the worst of it
local STAGGER_AGAIN = 0.7 -- how far through one the next hit may start another
local STAGGER_HANDOFF = 0.15 -- seconds the one before takes to fade out under the next
local STAGGER_SAME_SIDE = 0.3 -- chance the next is to the same side as the last
local STAGGER_VARY = 0.25 -- every stagger this much harder or softer, longer or shorter, at random
local STAGGER_LEAN = math.rad(12) -- leaning back...
local STAGGER_LUNGE = 0.3 -- ...and forward out of it, this share of that
local STAGGER_TWIST = math.rad(16) -- turned, the hit shoulder going back
local STAGGER_TILT = math.rad(6) -- tipped away from the hit
local STAGGER_PUSH = 0.5 -- studs shoved back
local STAGGER_ARM_BACK = math.rad(45) -- the hit side's arm, flung back...
local STAGGER_ARM_OUT = math.rad(40) -- ...and out
local STAGGER_ARM_UP = math.rad(40) -- the other thrown up...
local STAGGER_ARM_OTHER_OUT = math.rad(15) -- ...and a little out
local STAGGER_LEG_BACK = math.rad(14) -- the hit side's leg, a step back
local STAGGER_HEAD_BACK = math.rad(22) -- the head snapped back...
local STAGGER_HEAD_TILT = math.rad(10) -- ...and over
local STAGGER_LIMB_LAG = 0.05 -- seconds the limbs and head trail the body by
local STAGGER_FLOP = 0.2 -- their follow-through, a share of the throw...
local STAGGER_FLOP_RATE = 16 -- rad/s
local STAGGER_FLOP_DECAY = 6 -- 1/s

-- Past ANIM_FAR_DISTANCE from the camera the flinch is stepped at the walk's
-- far rate rather than every frame, the time in between handed over in one go.
-- The spawn rise is throttled the same way by SPAWN_RATE_BANDS below. The
-- body's last lean is still applied every frame, so it does not snap upright
-- (or out of the ground) between steps.
local ANIM_FAR_DISTANCE = 70
local ANIM_FAR_INTERVAL = 1 / 15

-- The spawn rise's own rates by distance: posed every `interval` seconds
-- beyond `beyond` studs, furthest band first. Every frame inside the last.
local SPAWN_RATE_BANDS = {
	{ beyond = 150, interval = 1 / 5 },
	{ beyond = 90, interval = 1 / 15 },
	{ beyond = 70, interval = 1 / 20 },
}

local function spawnIntervalAt(distance: number): number
	for _, band in SPAWN_RATE_BANDS do
		if distance > band.beyond then
			return band.interval
		end
	end
	return 0
end

-- Hit further than this from the camera, a zombie does not flinch at all
local FLINCH_MAX_DISTANCE = 120

-- The other way to flinch: electrocuted, by a tesla tower's or a tesla gun's
-- arc. Not knocked back -- it seizes, buzzing, strobing blue with arcs
-- crackling over it. The motion is Electrocution's, shared with the death a
-- shock can end in; the tuning is all there. Same distance rules as the
-- ordinary flinch.
--
-- The server sends a kill before the chain strike that made it, so the strike
-- that killed a zombie arrives a moment after its death has been handed over.
-- Within this long, and before that death has started, it still turns it into
-- dying of the shock.
local SHOCK_LATE_WINDOW = 0.25

-- A kill no blast accounts for yet waits this long before it starts to fall:
-- a trap's bang can come in a frame or two after the death it caused, and
-- once the fall is under way it can only be turned, not blown up
local DEATH_BLAST_GRACE = 0.1

-- The gait: what the body does on top of the renderers' leg and arm swing,
-- in step with it (each renderer hands over its stride as gaitRate). A
-- shambling, uneven walk rather than a marching one:
--   bob    the body dips on every step, one side heavier than the other --
--          a limp
--   lurch  it leans forward, rocking further in with every step -- the torso
--          only ever pitches forward and back, never to the side or round,
--          so it walks straight
--   head   lolls, trailing the sway and nodding with the steps
--   arms   loose, swaying out and in rather than hanging like rods
-- Faded in with walking speed, and out when it stops or is attacking.
-- Whether the legs keep time by the distance walked (below) or by the clock,
-- at each renderer's own WALK_RATE -- the steady rhythm they always had. Off:
-- the clock. The gait keeps step with whichever it is.
local WALK_BY_DISTANCE = false
-- By the clock, every renderer's WALK_RATE times this: 0.9 is a tenth slower
-- for all of them, each keeping its own pace against the others
local WALK_CLOCK_SCALE = 0.9
local walkClockScale = WALK_CLOCK_SCALE

-- The stride. The legs' cycle is moved on by the distance actually walked,
-- not by the clock, so the feet keep pace with the body instead of sliding:
-- one whole cycle -- a step with each leg -- per WALK_STRIDE studs, for a rig
-- whose feet are WALK_STRIDE_RIG studs under its pivot (an R6), and in
-- proportion for bigger or smaller ones.
local WALK_STRIDE = 6 -- a little past what a ±40° leg swing covers on an R6 (about 5.1): a slight shuffle
local WALK_STRIDE_RIG = 3
-- Barely moving -- blocked, shuffling -- it still steps, this share of its
-- renderer's own pace, rather than freezing mid-stride
local WALK_MIN_PACE = 0.4
-- And never faster than a walk: this many whole strides a second at most (1
-- is two steps a second). A fast zombie keeps a walking rhythm and its steps
-- carry it a little further than they reach, rather than breaking into a jog.
local WALK_MAX_PACE = 1
-- How quickly the pace follows the speed: smoothed, so the jitter in the
-- positions coming in does not jerk the legs about
local WALK_PACE_FOLLOW = 8

-- All of it at once: 1 is every amount below as written, 0.8 a fifth subtler
local GAIT_STRENGTH = 0.65
local GAIT_BOB = 0.12 -- studs: a low dip, not the bounce of a run
local GAIT_LIMP = 0.45 -- of the bob given to the heavy step
local GAIT_LEAN = math.rad(6) -- always, while walking
local GAIT_LURCH = math.rad(2) -- rocking on top of it, twice a stride
local GAIT_HEAD_ROLL = math.rad(7)
local GAIT_HEAD_NOD = math.rad(5)
local GAIT_HEAD_LAG = 0.9 -- radians of stride the head trails the body by
local GAIT_ARM_SWAY = math.rad(5)
local GAIT_FULL_SPEED = 4 -- studs a second at which the gait is at its fullest
local GAIT_FADE = 6 -- how quickly it comes and goes, per second
local GAIT_RATE_DEFAULT = 0.76 -- for a renderer that does not hand one over

-- The gait's head, arm and leg poses go through their joints -- five C0
-- writes a zombie -- the dearest part of a pose. They only need to move as
-- often as the walk moves the legs (the renderers' own 30 and 15 a second),
-- and are not worth it at all far off, where the gait fades out altogether.
-- The body's bob and lean are part of where the model is drawn, and go on
-- every pose.
local GAIT_LIMB_NEAR = 40 -- studs from the camera: inside this, the limbs GAIT_LIMB_NEAR_RATE a second...
local GAIT_LIMB_NEAR_RATE = 20
local GAIT_LIMB_FAR_RATE = 10 -- ...then this many...
local GAIT_FAR = 90 -- ...out to here, past which the gait fades out

-- Spawn: a new zombie rises out of its grave -- slowly. A hand breaks the
-- ground first, then the other; both plant on the ground and the body pushes
-- itself up between them in heavy, uneven lurches, hunched over with its
-- head hanging, swaying as it comes. As it pushes up it leans on over its
-- feet until it is out on hands and feet; then it straightens up, the hands
-- leaving the ground, and only then does the head come up and the walk take
-- over. See _applySpawn and _poseSpawnLimbs.
-- Every spawn time below is on this timeline, start to walking. It plays
-- back sped up or slowed down to last SpawnConfig.Duration -- what the server
-- waits out -- so the whole thing can be made quicker or slower in one place,
-- every part of it in proportion.
local SPAWN_DURATION = 4.6
local SPAWN_TIME_SCALE = SPAWN_DURATION / SpawnConfig.Duration
local SPAWN_DEPTH_SCALE = 1.25 -- buried this many feet-to-pivot heights deep: shallow enough that raised hands break the surface while the head stays under

-- The body's climb, SPAWN_RISE_START .. SPAWN_RISE_END: it waits for the
-- first hand to plant, then lurches -- the ease is bent by a sine so the climb
-- comes in SPAWN_LURCHES heaves with near-stops between, never sinking back.
local SPAWN_RISE_START = 0.9
local SPAWN_RISE_END = 3
local SPAWN_LURCHES = 4
local SPAWN_LURCH = 0.035 -- keep under 1 / (2π · SPAWN_LURCHES), or it sinks

local SPAWN_HUNCH = math.rad(40) -- bent forward over the hole, to start with

-- Climbing out the way a person climbs out of a pit: as it comes up, the whole
-- body rolls forward over the edge onto its hands, hips up high -- the legs
-- sloping back down from the hips to the feet, the torso sloping forward and
-- down from the hips to the hands. Then it stands up out of that, the hands
-- letting go, until only the feet are on the ground.
local SPAWN_CLIMB_LEAN = math.rad(125) -- the torso, from upright: past level. More lean, lower hips
local SPAWN_CLIMB_HIP = math.rad(90) -- legs to torso: a right angle at the hips
-- So the legs slope back from straight down by what is left over
local SPAWN_CLIMB_LEGS = SPAWN_CLIMB_LEAN - SPAWN_CLIMB_HIP
-- On top of that, the whole body tips on forward over its feet -- hip angle
-- kept -- as far as it takes for the hands to reach the ground with the arms
-- straight down. Worked out per rig (_spawnClimbTilt); this is the most.
local SPAWN_CLIMB_MAX_TILT = math.rad(60)
-- Then the lower back comes down toward the legs until torso and legs meet
-- at this angle: the hips sink, the torso turning about its shoulders (so
-- the hands stay put) and the legs sloping further back (so the feet stay
-- put). How far they sink is worked out per rig to land on it.
local SPAWN_CLIMB_FOLD = math.rad(80) -- torso to legs
local SPAWN_CLIMB_FROM = 0.3 -- share of the climb at which it starts rolling over the edge
local SPAWN_CLIMB_TO = 1 -- ...and is fully over, hips up
-- Standing up, in two goes. First the legs: the body tips back about its
-- feet until the legs stand nearly straight up from the ground, the torso
-- opening to a right angle with them as it goes, so it ends about level. Then
-- the torso comes upright, the legs the last of the way with it. The torso
-- sets off before the legs have quite arrived, so there is no pause between.
local SPAWN_STAND_AT = 2.7 -- nearly out of the hole and over the edge: starts standing up
local SPAWN_STAND_LEGS = 0.5 -- seconds to get the legs up
local SPAWN_STAND_LEG_SLOPE = math.rad(5) -- still sloping back this much: 85 degrees to the ground
local SPAWN_STAND_FOLD = math.rad(90) -- torso to legs once the legs are up
local SPAWN_STAND_OVERLAP = 0.25 -- share of the legs' time the torso starts early
local SPAWN_STAND_TORSO = 0.7 -- seconds to then bring the torso upright
local SPAWN_SWAY = math.rad(5) -- slow lean side to side
local SPAWN_SWAY_RATE = 0.45 -- sways per second
local SPAWN_TREMOR = 0.05 -- studs of shiver, too fast and small to read as anything but wrong

-- Limbs. Posed through each joint's C0 (or C1, whichever sits in the body):
-- the renderers' walk drives Transform, so the two stack instead of fighting.
-- The walk is faded back in over SPAWN_LIMB_BLEND at the end -- see
-- SpawnLimbWeight -- while this pose fades out, so the handover never pops.
local SPAWN_LIMBS = {
	["Left Arm"] = "Arm",
	["Right Arm"] = "Arm",
	["Left Leg"] = "Leg",
	["Right Leg"] = "Leg",
	["Head"] = "Head",
}

-- Arms: up through the ground one after the other, in one swing; then each comes
-- down onto the ground beside the hole and pushes, the hand held at ground
-- level while the body rises past it; then, once it is out, lifted to the
-- zombie's reach out in front. Times for the second hand run SPAWN_ARM_LAG
-- behind the first's.
local SPAWN_ARM_UP = math.rad(165) -- straight up is 180
local SPAWN_ARM_RAISE = 0.35 -- seconds to get there: a punch up through the ground
local SPAWN_ARM_PUNCH = 1.3 -- how far it shoots past and settles back (0 for none)
local SPAWN_ARM_LAG = 0.45 -- the second hand, this far behind the first
local SPAWN_ARM_SPREAD = math.rad(10)
local SPAWN_ARM_PLANT_AT = 0.75 -- comes down onto the ground
local SPAWN_ARM_PLANT = 0.45 -- seconds to get there
local SPAWN_ARM_PLANT_SPREAD = math.rad(28) -- planted out to the side, wide of the hole
local SPAWN_ARM_RELEASE_AT = SPAWN_STAND_AT + SPAWN_STAND_LEGS * 0.5 -- lets go as the legs come up
local SPAWN_ARM_RELEASE_LAG = 0.25 -- the second lets go this much later (not the full lag)
local SPAWN_ARM_RELEASE = 0.8 -- seconds to lift into the reach
local SPAWN_ARM_REACH = math.rad(85) -- where it ends: out in front

-- Legs: bent at the hips by however much the torso leans past their own
-- slope (SPAWN_CLIMB_HIP at the top), so the feet stay behind and below the
-- hips while the body goes over.
--
-- The moment its hips are up out of the ground the right leg slides out
-- sideways and gives one slow shove back, as if pushing off it. Once the
-- body has climbed far enough that its foot is up at ground level, the leg
-- starts coming back in.
local SPAWN_PUSH_LEG = math.rad(55) -- how far out to the side it braces
local SPAWN_PUSH_IN = 0.3 -- seconds to slide out, once the hips are up
local SPAWN_PUSH_OUT = 0.6 -- seconds to come back in, once the foot is up
local SPAWN_PUSH_OUT_EARLY = 0.23 -- starts coming in this long before the foot gets there (timeline seconds)
local SPAWN_PUSH_SHOVE = math.rad(15) -- the shove back
local SPAWN_PUSH_SHOVE_AFTER = 0.35 -- seconds after it starts sliding out
local SPAWN_PUSH_SHOVE_TIME = 0.7 -- out and back
-- With the leg braced out the body sits lower and leans over to the left,
-- away from it; both come and go with the brace
local SPAWN_PUSH_LOWER = 0.35 -- studs
local SPAWN_PUSH_TILT = math.rad(10)

-- Head: hanging, cocked to one side, coming up late and in jerks
local SPAWN_HEAD_DROOP = math.rad(35)
local SPAWN_HEAD_TILT = math.rad(14)
local SPAWN_HEAD_LIFT_AT = SPAWN_STAND_AT + SPAWN_STAND_LEGS * (1 - SPAWN_STAND_OVERLAP) -- comes up with the torso
local SPAWN_HEAD_LIFT = 1

local SPAWN_LIMB_BLEND = 0.7 -- seconds of handover to the walk

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- Starts at full speed and shoots a little past 1 before settling on it:
-- 1 + (k+1)(x-1)³ + k(x-1)². k sets the overshoot; 0 is a plain ease-out.
local function punch(x: number, k: number): number
	x = math.clamp(x, 0, 1)
	local d = x - 1
	return 1 + (k + 1) * d * d * d + k * d * d
end

-- Slower out of the start and into the end than smoothstep
local function smootherstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * x * (x * (x * 6 - 15) + 10)
end

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.IgnoreWater = true

-- Rebuilt as models register, rather than per NPC per cast
local ignoreList = {}

local function refreshIgnoreList()
	table.clear(ignoreList)

	local mobFolder = workspace:FindFirstChild(MOB_FOLDER_NAME)
	if mobFolder then
		table.insert(ignoreList, mobFolder)
	end

	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignoreList, player.Character)
		end
	end

	groundParams.FilterDescendantsInstances = ignoreList
end

-- How often the cached character list is rebuilt. Every NPC needs it each frame,
-- and Players:GetPlayers() allocates a fresh table per call -- at several hundred
-- NPCs that is hundreds of throwaway tables a frame.
local CHARACTER_CACHE_INTERVAL = 0.2

local cachedCharacters = {}
local cachedAt = 0

local function getCharacters()
	local now = os.clock()
	if now - cachedAt >= CHARACTER_CACHE_INTERVAL then
		cachedAt = now
		refreshIgnoreList()
		table.clear(cachedCharacters)
		for _, player in Players:GetPlayers() do
			local char = player.Character

			if char then
				-- Same two rules the server's character cache uses, because the
				-- two lists have to hold the same players to reach the same
				-- answer: fall back to the HumanoidRootPart when the rig has no
				-- PrimaryPart set, and leave out anyone who is dead
				local root = char.PrimaryPart or char:FindFirstChild("HumanoidRootPart")
				local humanoid = char:FindFirstChildOfClass("Humanoid")

				-- And, as the server does, leave out anyone standing in a safe
				-- zone: the zombies are not after them, so they do not look at
				-- them either
				if root and root:IsA("BasePart") and (humanoid == nil or humanoid.Health > 0)
					and player:GetAttribute("InSafeZone") ~= true
				then
					table.insert(cachedCharacters, root)
				end
			end
		end
	end
	return cachedCharacters
end

--[=[
	The player this NPC is chasing, worked out rather than replicated.

	The server's Chase state picks the nearest player every tick and this does
	the same every frame, so the model turns toward the player the server is
	actually walking it at without the target going over the wire.

	That only holds while both sides ask the question the same way, so two
	details here match the server's rule deliberately: the same set of players
	-- alive, with the root resolved the same way -- and the same distance,
	flat across X and Z, never Y.
]=]
local function getChasedRoot(fromPos: Vector3): BasePart?
	local nearest, nearestSquared = nil, math.huge

	for _, root in getCharacters() do
		local rootPos = root.Position
		local dx = rootPos.X - fromPos.X
		local dz = rootPos.Z - fromPos.Z
		local squared = dx * dx + dz * dz

		if squared < nearestSquared then
			nearest = root
			nearestSquared = squared
		end
	end

	return nearest
end


-- Distance from a model's pivot down to the lowest point of its parts. Rigs
-- pivot at their centre, so placing the pivot on the ground buries the bottom
-- half -- the height has to be raised by this much.
local function pivotToFeet(model: Model): number
	local ok, cframe, size = pcall(function()
		local cf, sz = model:GetBoundingBox()
		return cf, sz
	end)

	if not ok or not cframe or not size then
		return 0
	end

	return model:GetPivot().Position.Y - (cframe.Position.Y - size.Y / 2)
end

local BaseRenderer = {}
BaseRenderer.__index = BaseRenderer

-- Switches a renderer turns on for its own class -- a boss's -- read here
-- through the class like any method:
--
--   Unflinching  no hit moves it: no flinch, no stagger under a machine gun,
--                no seizing up under a tesla arc. Flinch and Electrocute
--                leave the body alone; the arcs and the strobe still show.
--   DeathStyle   whatever killed it, it dies this one way (OnDespawn): "Tired",
--                the slump the sun's victims give, or a death of its own that
--                RenderDestroy knows -- "Colossus", a boss going down
--   DeathFalls   with a death of its own that ends on the ground, a function
--                told as it starts where the body will hit the ground and in
--                how many seconds (RenderDestroy): the boss's thud is timed
--                off it
--   AlwaysAnimate
--                shown in full wherever it is: none of the distance savings
--                -- posed every frame (NPCSystem), the gait never faded or
--                slowed, the spawn and any shake stepped every pose, and its
--                death played whole, at once (RenderDestroy). For one of a
--                kind on the field, where the saving is nothing.
BaseRenderer.Unflinching = false
BaseRenderer.DeathStyle = false
BaseRenderer.DeathFalls = false
BaseRenderer.AlwaysAnimate = false

function BaseRenderer.new(model)
	local self = setmetatable({}, BaseRenderer)
	self.model = model
	self.destroyed = false
	-- Yaw correction for rigs whose forward axis is not their LookVector.
	-- Subclasses override it; every orientation this class builds includes it.
	self.yawOffset = 0

	-- Resolved before anything below measures against the pivot: without a
	-- PrimaryPart, GetPivot falls back to the bounding box centre, and the
	-- ground offset would then be taken against a different point than the one
	-- the model is actually driven from.
	--
	-- A rig with no PrimaryPart is picked one rather than left standing. Without
	-- a primary IsValid is false, OnMove returns on its first line, and the rig
	-- sits wherever it spawned looking like the server forgot about it -- which
	-- is a lot of nothing to show for a missing property.
	--
	-- Assigned onto the model, not just held here, so GetPivot and PivotTo agree
	-- with what this moves. The clone is the client's own, so nothing else sees
	-- the change.
	if not model.PrimaryPart then
		local fallback = model:FindFirstChild("HumanoidRootPart", true)
			or model:FindFirstChildWhichIsA("BasePart", true)

		if fallback then
			model.PrimaryPart = fallback
			warn(("BaseRenderer: rig '%s' has no PrimaryPart -- driving it from '%s' instead")
				:format(model.Name, fallback.Name))
		else
			warn(("BaseRenderer: rig '%s' has no parts at all -- it will never move"):format(model.Name))
		end
	end

	-- Both are fixed for the model's whole life, and both were being fetched or
	-- recomputed per NPC per frame: PrimaryPart is an instance property read,
	-- and PivotOffset:Inverse() is a CFrame inversion. At several hundred NPCs
	-- that is a few hundred of each, every frame, all returning the same value.
	self.primary = model.PrimaryPart
	self.pivotInverse = if self.primary then self.primary.PivotOffset:Inverse() else CFrame.identity

	-- The root is anchored whatever the rig says. NPCs are moved by writing
	-- CFrames from BulkMoveTo, not by physics, and an unanchored root simply
	-- falls out of the world between frames -- the position the server sends is
	-- horizontal, so nothing ever pushes it back up.
	--
	-- Only the root. The limbs hang off it through their Motor6Ds and have to
	-- stay free for the joints to pose them; anchoring those would stop the walk
	-- dead.
	if self.primary then
		self.primary.Anchored = true
	end

	-- Height state. Seeded from the spawn position in OnSpawn.
	self.currentY = nil
	self.groundFrame = 0
	-- How far above the ground the pivot has to sit for the feet to touch it
	self.groundOffset = pivotToFeet(model)

	-- How tightly this zombie follows the ground. The default here; a renderer
	-- overrides it with its own GROUND_LERP_SPEED after calling this.
	self.groundLerpSpeed = GROUND_LERP_SPEED_DEFAULT

	-- Hit flinch: the tilt (radians), how fast it is changing, and the flat
	-- direction the body leans away to. See Flinch.
	self.flinchAngle = 0
	self.flinchVelocity = 0
	self.flinchAway = nil
	-- Time not yet stepped while far off (ANIM_FAR_INTERVAL)
	self.flinchPending = 0

	-- The left hand's flinch: its swing (radians), how fast that is changing,
	-- and how far out to the side the latest hit is throwing it
	self.handFlinchAngle = 0
	self.handFlinchVelocity = 0
	self.handFlinchSlant = 0

	-- Being shot at: the pressure the hits have built up, as of `fireAt`, and
	-- draining from then (FIRE_DRAIN); the stagger it is in, and the one
	-- before, fading out under it; whether its limbs are thrown by one; and the
	-- left hand's own flinch, for the stagger to throw the arm on top of
	self.firePressure = 0
	self.fireAt = 0
	-- Until when a machine gun is firing on it (set by Projectile)
	self.machineGunnedUntil = 0
	self.stagger = nil
	self.staggerBefore = nil
	self.staggerPosed = false
	self.handSpringRotation = CFrame.identity

	-- Spawn rise: starts on the first frame it is actually drawn. Each zombie
	-- gets its own leading hand, its own noise and a little more or less
	-- time, so a wave rising together does not move as one.
	self.spawnStart = nil
	self.spawnLead = if math.random() < 0.5 then -1 else 1
	self.spawnSeed = math.random() * 1000
	self.spawnPace = 1 + SpawnConfig.PaceSpread * (2 * math.random() - 1)
	-- The limb joints the spawn and the hand flinch pose, gathered the first
	-- time either needs them (after the renderer has seated them). See _getLimbs.
	self.limbs = nil
	self.flinchHand = nil

	-- The gait: how much of it is showing, and how strongly this one walks it,
	-- so a crowd does not lurch in unison. The stride comes from the renderer.
	self.gaitWeight = 0
	self.gaitScale = 0.8 + 0.4 * math.random()

	-- Walking (see MOVE_REACTION): where it is drawn across the ground, the
	-- server's point it is steering after and that point's velocity as taken
	-- in, the way it is heading, and the way it faces -- all flat. Set up on
	-- the first update.
	self.movePos = nil
	self.moveDelay = 0
	self.moveHeading = nil
	self.faceDir = nil
	self.lastDrawn = nil
	-- How much it walks like something steering, and faces the way it walks,
	-- each 0 to 1 and eased (MOVE_BLEND_EASE)
	self.steerWeight = nil
	self.walkWeight = 0

	-- The server's recent points and when they were, a ring MOVE_TRAIL long,
	-- for where it was MOVE_REACTION ago
	self.trailTimes = table.create(MOVE_TRAIL, 0)
	self.trailPoints = table.create(MOVE_TRAIL, Vector3.zero)
	self.trailHead = 0
	self.trailCount = 0

	return self
end

--[=[
	How much of the walk to show, 0 to 1. Renderers scale their walk pose by
	it: 0 while the spawn has the limbs, easing to 1 as it hands them back.
]=]
function BaseRenderer:SpawnLimbWeight(): number
	local start = self.spawnStart
	if start == false then
		return 1
	elseif start == nil then
		return 0
	end
	local t = (worldClock.now() - start) / self.spawnPace * SPAWN_TIME_SCALE
	return smoothstep((t - (SPAWN_DURATION - SPAWN_LIMB_BLEND)) / SPAWN_LIMB_BLEND)
end

-- Finds the four limb joints and works out, for each, the body-side frame the
-- pose is applied in: the joint's position, and the zombie's right and
-- forward as that body part sees them, so "swing forward" and "spread out"
-- mean the same thing on every rig however its parts are turned.
function BaseRenderer:_collectLimbs()
	local limbs = {}
	local model = self.model
	local pivot = model:GetPivot()

	-- The pivot carries the rig's yaw correction; the facing frame does not
	local facing = CFrame.Angles(0, -self.yawOffset, 0)
	local right = facing:VectorToWorldSpace(Vector3.xAxis)
	local forward = facing:VectorToWorldSpace(-Vector3.zAxis)

	for _, motor in model:GetDescendants() do
		if not motor:IsA("Motor6D") then
			continue
		end
		local part0, part1 = motor.Part0, motor.Part1
		if not part0 or not part1 then
			continue
		end

		-- Which side is the limb is up to whoever built the rig
		local limb, body, field
		if SPAWN_LIMBS[part1.Name] and not SPAWN_LIMBS[part0.Name] then
			limb, body, field = part1, part0, "C0"
		elseif SPAWN_LIMBS[part0.Name] and not SPAWN_LIMBS[part1.Name] then
			limb, body, field = part0, part1, "C1"
		else
			continue
		end

		local base = motor[field]
		local bodyRotation = pivot:ToObjectSpace(body.CFrame).Rotation
		local limbAt = facing:PointToObjectSpace(pivot:PointToObjectSpace(limb.Position))

		-- Where it already points, as a swing: 0 hanging, 90 straight ahead.
		-- The spawn's swings are absolute, so a rig that rests with its arms
		-- out in front is posed from there, not swung on past where it meant.
		local down = facing:VectorToObjectSpace(pivot:VectorToObjectSpace(-limb.CFrame.UpVector))
		local restSwing = math.atan2(-down.Z, -down.Y)

		-- For planting a hand: how far the joint sits above the feet, and how
		-- far it is from the joint down to the end of the limb (the joint's
		-- place in the limb, measured to the limb's bottom face)
		local jointAboveFeet = pivot:PointToObjectSpace(body.CFrame:PointToWorldSpace(base.Position)).Y
			+ self.groundOffset
		local jointInLimb = if field == "C0" then motor.C1.Position else motor.C0.Position
		local reach = math.max(jointInLimb.Y + limb.Size.Y / 2, 0.5)

		table.insert(limbs, {
			motor = motor,
			field = field,
			base = base,
			joint = base.Position,
			kind = SPAWN_LIMBS[limb.Name],
			restSwing = restSwing,
			jointAboveFeet = jointAboveFeet,
			-- The joint in the model's pivot space, for finding the hips
			jointInPivot = pivot:PointToObjectSpace(body.CFrame:PointToWorldSpace(base.Position)),
			reach = reach,
			side = if limbAt.X < 0 then -1 else 1,
			right = bodyRotation:VectorToObjectSpace(right),
			forward = bodyRotation:VectorToObjectSpace(forward),

			-- What the spawn and the hand flinch each have it turned by. Kept
			-- apart so either can let go without undoing the other.
			spawnRotation = CFrame.identity,
			flinchRotation = CFrame.identity,
			gaitRotation = CFrame.identity,
		})
	end

	return limbs
end

-- The limb joints, gathered once on first use and kept: everything that poses
-- them shares the one record, so they all start from the joint as the rig
-- built it.
function BaseRenderer:_getLimbs()
	local limbs = self.limbs
	if not limbs then
		limbs = self:_collectLimbs()
		self.limbs = limbs
	end
	return limbs
end

-- The arm that flinches -- the left -- or nil on a rig without one
function BaseRenderer:_getFlinchHand()
	local hand = self.flinchHand
	if hand == nil then
		hand = false
		for _, limb in self:_getLimbs() do
			if limb.kind == "Arm" and limb.side < 0 then
				hand = limb
				break
			end
		end
		self.flinchHand = hand
	end
	return hand or nil
end

-- A turn of the limb about its joint: `swing` takes it forward (and on past
-- up overhead), `spread` out to its own side. In the body part's own frame.
local function limbRotation(limb, swing: number, spread: number): CFrame
	return CFrame.fromAxisAngle(limb.right, swing)
		* CFrame.fromAxisAngle(limb.forward, -limb.side * spread)
end

-- Writes the joint: the rig's own, turned about the joint by whatever the
-- spawn and the flinch have it at
local function applyLimb(limb)
	local joint = limb.joint
	limb.motor[limb.field] = CFrame.new(joint)
		* limb.spawnRotation
		* limb.flinchRotation
		* (limb.gaitRotation or CFrame.identity)
		* CFrame.new(-joint)
		* limb.base
end

-- The same write, for a renderer that poses the limbs through their records
-- itself (KingHajdhal's walk), so its pose composes with the spawn's and the
-- flinch's exactly as the gait's does
BaseRenderer.ApplyLimb = applyLimb

local function poseLimb(limb, swing: number, spread: number)
	limb.spawnRotation = limbRotation(limb, swing, spread)
	applyLimb(limb)
end

-- The spawn lets go of every limb; a flinch still playing on one stays
local function releaseSpawnLimbs(limbs)
	for _, limb in limbs do
		limb.spawnRotation = CFrame.identity
		applyLimb(limb)
	end
end

--[=[
	The limbs through the spawn, at t seconds in. `scale` fades the whole pose
	out during the handover to the walk.

	The leading hand comes up through the ground first, the other a moment
	behind -- one swing up, no waving about. Then each comes down
	onto the ground and pushes: `height` is how far the body is still sunk
	and `hunch` how far it is bent over, which put the shoulder some way
	above or below the ground. The swing that puts the hand exactly at ground
	level from there is acos(shoulder height / arm length) -- straight up
	while the shoulder is a whole arm under, straight down once it is a
	whole arm over -- so as the body rises the arm turns down through it the
	way a real one pushing up would. Once it is out, the hand lets go and
	comes up to the reach out in front. The legs hang still under the body
	until it is nearly out, then step up out of the hole one at a time. The
	head hangs, cocked, and comes up last.
]=]
function BaseRenderer:_poseSpawnLimbs(t: number, scale: number, hipsHeight: number, hunch: number, arch: number, push: number, tilt: number, shoveAt: number?)
	local limbs = self:_getLimbs()
	local seed = self.spawnSeed

	for _, limb in limbs do
		local leading = limb.side == self.spawnLead
		local swing, spread

		if limb.kind == "Arm" then
			local lag = if leading then 0 else SPAWN_ARM_LAG
			local releaseLag = if leading then 0 else SPAWN_ARM_RELEASE_LAG
			local up = punch((t - lag) / SPAWN_ARM_RAISE, SPAWN_ARM_PUNCH)
			local plant = smoothstep((t - lag - SPAWN_ARM_PLANT_AT) / SPAWN_ARM_PLANT)
			local release = smootherstep((t - releaseLag - SPAWN_ARM_RELEASE_AT) / SPAWN_ARM_RELEASE)

			-- Up in the world, not the body: bent over, it reaches back up past its
			-- own head to break the surface
			local raised = (SPAWN_ARM_UP + hunch) * up

			-- Hand on the ground. Spread out to the side, less of the arm points
			-- down. The swing is worked out in the world and turned into the
			-- body's: bent forward, the body has carried the arm forward with it.
			-- Leaning about the hips, which the bent legs hold up off the ground
			local hipAbove = self:_spawnHips()
			local shoulder = hipsHeight + (limb.jointAboveFeet - hipAbove) * math.cos(hunch)
			local downReach = limb.reach * math.cos(SPAWN_ARM_PLANT_SPREAD)
			local planted = math.acos(math.clamp(shoulder / downReach, -1, 1)) + hunch

			swing = raised + (planted - raised) * plant
			swing += (SPAWN_ARM_REACH - swing) * release
			spread = SPAWN_ARM_SPREAD * up
			spread += (SPAWN_ARM_PLANT_SPREAD - spread) * plant
			spread *= 1 - release
		elseif limb.kind == "Leg" then
			-- Bent forward at the hip, up under the body
			swing = arch
			spread = 0

			-- The right one braces out to the side, and shoves. The tilt to the
			-- left carries both legs over to the right, so the right goes out
			-- by what is left of its brace, and the left is turned back out by
			-- the tilt to stay where it was.
			if limb.side > 0 then
				local shove = if shoveAt
					then math.sin(math.pi * math.clamp((t - shoveAt) / SPAWN_PUSH_SHOVE_TIME, 0, 1))
					else 0
				swing -= SPAWN_PUSH_SHOVE * shove * push
				spread = SPAWN_PUSH_LEG * push - tilt
			else
				spread = tilt
			end
		else
			-- The lift is uneven: a slow ease with noise pushing it about
			local lift = smoothstep((t - SPAWN_HEAD_LIFT_AT) / SPAWN_HEAD_LIFT)
			local jerk = math.noise(seed + 200, t * 3) * 0.25 * lift * (1 - lift) * 4
			lift = math.clamp(lift + jerk, 0, 1)
			swing = -SPAWN_HEAD_DROOP * (1 - lift)
			spread = SPAWN_HEAD_TILT * self.spawnLead * (1 - lift)
		end

		poseLimb(limb, (swing - limb.restSwing) * scale, spread * scale)
	end
end

-- The hips: how high the hip joints sit above the feet, and where they are
-- in the model's pivot space, averaged over the legs. Worked out once; a rig
-- without legs bends about its pivot.
function BaseRenderer:_spawnHips(): (number, Vector3)
	local hips = self.spawnHips
	if not hips then
		local sum, above, count = Vector3.zero, 0, 0
		for _, limb in self:_getLimbs() do
			if limb.kind == "Leg" then
				sum += limb.jointInPivot
				above += limb.jointAboveFeet
				count += 1
			end
		end
		hips = if count > 0
			then { above / count, sum / count }
			else { self.groundOffset, Vector3.zero }
		self.spawnHips = hips
	end
	return hips[1], hips[2]
end

-- How much further the whole body tips forward over its feet, at the top of
-- the climb, for the hands to reach the ground with the arms straight down.
--
-- Tipping it about its feet turns the legs and the torso together, so the
-- hip angle holds. The shoulders then stand
--   hips · cos(legs + tilt) + torso · cos(lean + tilt)
-- above the ground, which only falls as the tilt grows; the tilt is found by
-- halving until that is one arm. Worked out once: it depends only on the rig.
function BaseRenderer:_spawnClimbTilt(): number
	local tilt = self.spawnClimbTilt
	if tilt then
		return tilt
	end

	local hipAbove = self:_spawnHips()
	local shoulder, down, count = 0, 0, 0
	for _, limb in self:_getLimbs() do
		if limb.kind == "Arm" then
			shoulder += limb.jointAboveFeet
			down += limb.reach * math.cos(SPAWN_ARM_PLANT_SPREAD)
			count += 1
		end
	end

	tilt = 0
	if count > 0 then
		local torso = shoulder / count - hipAbove
		down /= count

		local function shoulderHeight(extra: number): number
			return hipAbove * math.cos(SPAWN_CLIMB_LEGS + extra) + torso * math.cos(SPAWN_CLIMB_LEAN + extra)
		end

		if shoulderHeight(0) > down then
			if shoulderHeight(SPAWN_CLIMB_MAX_TILT) > down then
				tilt = SPAWN_CLIMB_MAX_TILT
			else
				local lo, hi = 0, SPAWN_CLIMB_MAX_TILT
				for _ = 1, 20 do
					local mid = (lo + hi) / 2
					if shoulderHeight(mid) > down then
						lo = mid
					else
						hi = mid
					end
				end
				tilt = hi
			end
		end
	end

	self.spawnClimbTilt = tilt
	return tilt
end

-- The pose at the top of the climb, as the torso's lean and the legs' slope
-- back: the one set by SPAWN_CLIMB_LEAN and SPAWN_CLIMB_HIP, tipped on by
-- _spawnClimbTilt, then with the lower back brought down until torso and legs
-- meet at SPAWN_CLIMB_FOLD.
--
-- The hips stand hips · cos(legs) above the ground and the shoulders
-- torso · cos(lean) above the hips. Sinking the hips by some drop with the
-- shoulders held where they were gives the new legs from the first and the
-- new lean from the second; the angle between them only closes as the drop
-- grows, so the drop is found by halving. Worked out once: it depends only on
-- the rig.
function BaseRenderer:_spawnClimbPose(): (number, number)
	local pose = self.spawnClimbPose
	if pose then
		return pose[1], pose[2]
	end

	local tilt = self:_spawnClimbTilt()
	local lean = SPAWN_CLIMB_LEAN + tilt
	local legs = SPAWN_CLIMB_LEGS + tilt

	local hipAbove = self:_spawnHips()
	local shoulder, count = 0, 0
	for _, limb in self:_getLimbs() do
		if limb.kind == "Arm" then
			shoulder += limb.jointAboveFeet
			count += 1
		end
	end

	local torso = if count > 0 then shoulder / count - hipAbove else 0
	if torso > 0.1 and hipAbove > 0.1 and lean - legs > SPAWN_CLIMB_FOLD then
		local hips = hipAbove * math.cos(legs)
		local shoulders = hips + torso * math.cos(lean)

		local function lowerBy(drop: number): (number, number)
			local lowered = hips - drop
			return math.acos(math.clamp((shoulders - lowered) / torso, -1, 1)),
				math.acos(math.clamp(lowered / hipAbove, -1, 1))
		end

		-- Down to the ground at most
		local lo, hi = 0, math.max(hips, 0)
		for _ = 1, 24 do
			local mid = (lo + hi) / 2
			local l, g = lowerBy(mid)
			if l - g > SPAWN_CLIMB_FOLD then
				lo = mid
			else
				hi = mid
			end
		end
		lean, legs = lowerBy(hi)
	end

	self.spawnClimbPose = { lean, legs }
	return lean, legs
end

-- Where the model sits before its first frame: at `position`, buried as deep
-- as the spawn rise starts
function BaseRenderer:SpawnCFrame(position: Vector3): CFrame
	return CFrame.new(position - Vector3.new(0, self.groundOffset * SPAWN_DEPTH_SCALE, 0))
		* CFrame.Angles(0, self.yawOffset, 0)
end

--[=[
	The rise out of the grave, applied to `pivot`. Closed form in the time
	since the zombie first appeared.

	Height is a smootherstep from buried to standing, starting once the
	first hand is on the ground, bent by a sine into SPAWN_LURCHES heaves. It
	starts bent forward over the hole and, as it pushes up on its hands, rolls
	forward over the edge, hips up high, legs sloping back to its feet and
	torso sloping down to its hands -- the way a person climbs out of a pit;
	then it stands up out of that. All the while it sways, slow and heavy, and shivers on top
	of that.

	The limbs are in _poseSpawnLimbs.
]=]
function BaseRenderer:_applySpawn(pivot: CFrame): CFrame
	local start = self.spawnStart
	if start == nil then
		start = worldClock.now()
		self.spawnStart = start
	elseif start == false then
		return pivot
	end

	-- Its own pace, so a wave does not stand up in unison
	local t = (worldClock.now() - start) / self.spawnPace * SPAWN_TIME_SCALE
	if t >= SPAWN_DURATION then
		self.spawnStart = false
		if self.limbs then
			releaseSpawnLimbs(self.limbs)
		end
		return pivot
	end

	-- Far off and posed more recently than its band allows (SPAWN_RATE_BANDS): the last pose again,
	-- carried along with the pivot, and the limbs left where they are
	local now = os.clock()
	local spawnLean = self.spawnLean
	local camera = viewCamera.get(pivot.Position)
	if spawnLean and camera and not self.AlwaysAnimate then
		local distance = (pivot.Position - camera.CFrame.Position).Magnitude
		if now - self.spawnPosedAt < spawnIntervalAt(distance) then
			return pivot * spawnLean
		end
	end
	self.spawnPosedAt = now

	local fade = 1 - smoothstep((t - (SPAWN_DURATION - SPAWN_LIMB_BLEND)) / SPAWN_LIMB_BLEND)

	local depth = self.groundOffset * SPAWN_DEPTH_SCALE
	local feet = pivot.Position - Vector3.new(0, self.groundOffset, 0)
	local seed = self.spawnSeed

	-- Heaves: the eased climb, bent forward and back along itself by a sine
	local u = math.clamp((t - SPAWN_RISE_START) / (SPAWN_RISE_END - SPAWN_RISE_START), 0, 1)
	local lurched = math.clamp(u + SPAWN_LURCH * math.sin(math.pi * 2 * SPAWN_LURCHES * u), 0, 1)
	local height = -depth * (1 - smootherstep(lurched))

	-- Over the edge: the torso rolls forward from the hunch it started in to
	-- past level, the legs settle to their slope back, the two meeting at the
	-- hips, which end up the highest point. Then it stands up out of it.
	local over = smootherstep((math.max(u, 0) - SPAWN_CLIMB_FROM) / (SPAWN_CLIMB_TO - SPAWN_CLIMB_FROM))
	-- The pose it goes over into: tipped on as far as the hands need, and the
	-- lower back brought down toward the legs
	local climbLean, climbLegs = self:_spawnClimbPose()
	local climbHunch = SPAWN_HUNCH + (climbLean - SPAWN_HUNCH) * over
	-- Hunched and not yet over, the legs simply follow the body
	local climbSlope = SPAWN_HUNCH + (climbLegs - SPAWN_HUNCH) * over

	-- Standing up: first the legs come up straight, the torso opening to a
	-- right angle with them; then, legs straight, the torso comes upright
	local legsUp = smootherstep((t - SPAWN_STAND_AT) / SPAWN_STAND_LEGS)
	local torsoUp = smootherstep(
		(t - SPAWN_STAND_AT - SPAWN_STAND_LEGS * (1 - SPAWN_STAND_OVERLAP)) / SPAWN_STAND_TORSO
	)
	local climbFold = climbHunch - climbSlope
	local fold = (climbFold + (SPAWN_STAND_FOLD - climbFold) * legsUp) * (1 - torsoUp)
	local legSlope = (climbSlope + (SPAWN_STAND_LEG_SLOPE - climbSlope) * legsUp) * (1 - torsoUp)
	local hunch = legSlope + fold
	-- Up off its hands: what the leg brace and the rest let go of
	local standing = legsUp
	-- Turned forward at the hip by however far the torso leans past them
	local arch = hunch - legSlope

	-- The body turns about its hips, which sit as high as the legs hold them:
	-- a leg sloping back by legSlope stands leg · cos(legSlope) tall. The
	-- hands find the ground themselves, wherever that leaves the shoulders.
	local hipAbove, hipsInPivot = self:_spawnHips()
	local hipsHeight = height + hipAbove * math.cos(legSlope)

	-- How far out the right leg is braced, 0 to 1
	-- The brace starts the moment the hips are up out of the ground -- the
	-- first frame they stand above it -- and slides out from there
	if not self.spawnPushAt and hipsHeight > 0 then
		self.spawnPushAt = t
	end
	local pushAt = self.spawnPushAt
	local push = if pushAt then smoothstep((t - pushAt) / SPAWN_PUSH_IN) * (1 - standing) else 0

	-- Where the braced foot is: the hips' height, less what the leg reaches
	-- down -- which shrinks as it swings out to the side. Still climbing, the
	-- foot is under the ground; the first frame it is up at ground level the
	-- leg starts coming back in.
	--
	-- It starts SPAWN_PUSH_OUT_EARLY before that: the foot's rise is tracked
	-- frame to frame, and it goes as soon as the foot is on course to be up
	-- within that time.
	if pushAt and not self.spawnPushReleaseAt then
		local reachDown = hipAbove * math.cos(legSlope) * math.cos(SPAWN_PUSH_LEG * push)
		local foot = hipsHeight - SPAWN_PUSH_LOWER * push - reachDown

		local lastFoot, lastT = self.spawnFootHeight, self.spawnFootAt
		local rising = if lastFoot and lastT and t > lastT then (foot - lastFoot) / (t - lastT) else 0
		self.spawnFootHeight, self.spawnFootAt = foot, t

		if foot + math.max(rising, 0) * SPAWN_PUSH_OUT_EARLY >= 0 then
			self.spawnPushReleaseAt = t
		end
	end
	local releaseAt = self.spawnPushReleaseAt
	if releaseAt then
		push *= 1 - smoothstep((t - releaseAt) / SPAWN_PUSH_OUT)
	end
	-- ...with the body lower, and leaning over to the left, while it is
	hipsHeight -= SPAWN_PUSH_LOWER * push
	local tilt = SPAWN_PUSH_TILT * push

	self:_poseSpawnLimbs(t, fade, hipsHeight, hunch, arch, push, tilt, pushAt and pushAt + SPAWN_PUSH_SHOVE_AFTER)
	local sway = SPAWN_SWAY * math.sin(math.pi * 2 * SPAWN_SWAY_RATE * t + seed) * fade
	local tremor = Vector3.new(math.noise(seed, t * 7), 0, math.noise(seed + 50, t * 7)) * (SPAWN_TREMOR * fade)

	-- Which way it is facing, flat, with the rig's yaw correction taken out
	local forward = (pivot * CFrame.Angles(0, -self.yawOffset, 0)).LookVector
	forward = Vector3.new(forward.X, 0, forward.Z)
	if forward.Magnitude < 1e-3 then
		forward = Vector3.zAxis
	end
	forward = forward.Unit
	-- up × forward tips the top of the body toward forward; the sway is about
	-- forward itself, side to side
	local hunchAxis = Vector3.yAxis:Cross(forward)

	-- About the hips: lifted or sunk to where the legs hold them, then leaned
	local hips = pivot:PointToWorldSpace(hipsInPivot)
	-- up × left tips the top of the body to the left
	local tiltAxis = Vector3.yAxis:Cross(Vector3.yAxis:Cross(forward))

	local lean = CFrame.new(hips + Vector3.new(0, hipsHeight - hipAbove, 0) + tremor)
		* CFrame.fromAxisAngle(tiltAxis, tilt)
		* CFrame.fromAxisAngle(hunchAxis, hunch)
		* CFrame.fromAxisAngle(forward, sway)
		* CFrame.new(-hips)

	local posed = lean * pivot
	-- Kept relative to the pivot, for the frames a far one is not posed
	self.spawnLean = pivot:ToObjectSpace(posed)
	return posed
end

--[=[
	The gait over the renderer's walk: the body's bob and forward lean,
	returned on `pivot`, and the head and arms posed through their joints.
	`step` is how far it moved this update, for how much of a walk to show.
]=]
function BaseRenderer:_applyGait(pivot: CFrame, dt: number, step: Vector3, cameraDistSq: number?): CFrame
	-- Walking or not: faded in with speed, never while climbing out, and out
	-- past GAIT_FAR
	local far = not self.AlwaysAnimate and cameraDistSq ~= nil and cameraDistSq > GAIT_FAR * GAIT_FAR
	local speed = if dt > 0 then Vector3.new(step.X, 0, step.Z).Magnitude / dt else 0
	local target = if self.spawnStart == false and not far then math.clamp(speed / GAIT_FULL_SPEED, 0, 1) else 0
	local weight = self.gaitWeight + (target - self.gaitWeight) * math.clamp(dt * GAIT_FADE, 0, 1)
	if weight < 0.01 and target == 0 then
		weight = 0
	end

	local limbs = self.limbs
	if weight == 0 then
		-- Stood still: put down whatever the head and arms were last given
		if self.gaitWeight ~= 0 and limbs then
			for _, limb in limbs do
				if limb.gaitRotation and limb.gaitRotation ~= CFrame.identity then
					limb.gaitRotation = CFrame.identity
					applyLimb(limb)
				end
			end
		end
		self.gaitWeight = 0
		return pivot
	end
	self.gaitWeight = weight

	-- Where in the stride it is: the same clock and offset the legs swing by
	local cycle = self.walkCycle or os.clock() * (self.gaitRate or GAIT_RATE_DEFAULT)
	local phase = math.pi * 2 * (cycle + (self._walkPhaseOffset or 0))
	local amount = weight * self.gaitScale * GAIT_STRENGTH

	-- Two dips a stride, the one on the heavy side deeper: a limp
	local bob = -GAIT_BOB * amount * (
		(1 - GAIT_LIMP) * (0.5 - 0.5 * math.cos(2 * phase))
		+ GAIT_LIMP * (0.5 - 0.5 * math.cos(phase))
	)
	-- Forward and back only: the torso never rolls to the side or twists
	local lean = (GAIT_LEAN + GAIT_LURCH * math.cos(2 * phase)) * amount

	-- Which way it is facing, flat, with the rig's yaw correction taken out
	local forward = (pivot * CFrame.Angles(0, -self.yawOffset, 0)).LookVector
	forward = Vector3.new(forward.X, 0, forward.Z)
	if forward.Magnitude < 1e-3 then
		return pivot
	end
	forward = forward.Unit

	-- up × forward tips it forward.
	--
	-- The upper body only. It all turns about the hips, and dips onto them;
	-- the legs below are given the exact opposite through their own joints,
	-- so they stay straight under it with the feet where they were -- moving
	-- the feet with the body is what made it slide over the ground.
	local _, hipsInPivot = self:_spawnHips()
	local hips = pivot:PointToWorldSpace(hipsInPivot)
	local body = CFrame.new(hips + Vector3.new(0, bob, 0))
		* CFrame.fromAxisAngle(Vector3.yAxis:Cross(forward), lean)
		* CFrame.new(-hips)

	-- Only as often as its distance calls for (GAIT_LIMB_NEAR_RATE): the body
	-- moves on every pose, the joints catch up on theirs
	local limbsDue = false
	if limbs then
		local now = os.clock()
		local rate = if cameraDistSq ~= nil and cameraDistSq > GAIT_LIMB_NEAR * GAIT_LIMB_NEAR
			then GAIT_LIMB_FAR_RATE
			else GAIT_LIMB_NEAR_RATE
		if self.AlwaysAnimate or now - (self.gaitLimbsAt or 0) >= 1 / rate then
			self.gaitLimbsAt = now
			limbsDue = true
		end
	end

	-- The head trails the body and nods with the steps; the arms swing loose,
	-- out and in, opposite each other; the legs undo the body's gait
	if limbsDue then
		local trail = phase - GAIT_HEAD_LAG
		for _, limb in limbs do
			if limb.kind == "Leg" then
				-- The body's lean and dip, undone in the body's own frame, about
				-- the hip
				local up = limb.right:Cross(limb.forward)
				local leanAxis = up:Cross(limb.forward)
				limb.gaitRotation = CFrame.fromAxisAngle(leanAxis, -lean)
					* CFrame.new(up * -bob)
				applyLimb(limb)
			elseif limb.kind == "Head" then
				limb.gaitRotation = limbRotation(
					limb,
					-GAIT_HEAD_NOD * amount * (0.5 - 0.5 * math.cos(2 * trail)),
					GAIT_HEAD_ROLL * amount * math.sin(trail)
				)
				applyLimb(limb)
			elseif limb.kind == "Arm" then
				limb.gaitRotation = limbRotation(limb, 0, GAIT_ARM_SWAY * amount * math.sin(phase) * limb.side)
				applyLimb(limb)
			end
		end
	end

	return body * pivot
end

-- How hard a stagger is reeling, t seconds into one lasting `time`, 0 to 1:
-- hard at once, then easing back out of it
local function staggerCurve(t: number, time: number): number
	if t <= 0 then
		return 0
	end
	if t < STAGGER_RISE then
		local x = 1 - t / STAGGER_RISE
		return 1 - x * x * x
	end
	local u = (t - STAGGER_RISE) / (time - STAGGER_RISE)
	if u >= 1 then
		return 0
	end
	return 1 - smootherstep(u)
end

-- The lunge forward out of a stagger, 0 to 1, over the back half of its way out
local function staggerLunge(t: number, time: number): number
	local u = (t - STAGGER_RISE) / (time - STAGGER_RISE)
	local x = math.sin(math.pi * math.clamp((u - 0.4) / 0.6, 0, 1))
	return x * x
end

-- How far a stagger throws the limbs, t seconds in: the body's reel a moment
-- late, and a flop past it as they come to a stop
local function staggerThrow(t: number, time: number): number
	local late = t - STAGGER_LIMB_LAG
	if late <= 0 then
		return 0
	end
	return staggerCurve(late, time)
		+ STAGGER_FLOP * math.sin(STAGGER_FLOP_RATE * late) * math.exp(-STAGGER_FLOP_DECAY * late)
end

--[=[
	Kicks the body back from a hit. Renderers call it next to their damage
	highlight. Leans away from the camera, since the one looking is usually
	the one shooting.
]=]
function BaseRenderer:Flinch(source: string?)
	-- Remembered whatever it was, so a death can tell what the killing blow was
	self.lastDamageSource = source

	-- Nothing knocks it about (Unflinching)
	if self.Unflinching then
		return
	end

	-- The sun does not knock anything about: it just wears them down
	if source == EnemyCombatConfig.SunDamageSource then
		return
	end

	-- Being electrocuted: the shock is the flinch. The arc's damage arrives as
	-- an ordinary hit, and the knock-back on top of the lock-up read as two
	-- reactions to the one strike.
	if self.shockStart and os.clock() - self.shockStart < Electrocution.TIME then
		return
	end

	local primary = self.primary
	local camera = viewCamera.get(primary and primary.Position)
	if not primary or not camera then
		return
	end

	local away = primary.Position - camera.CFrame.Position

	-- Too far off for a flinch to read: not started at all
	if away.Magnitude > FLINCH_MAX_DISTANCE then
		return
	end

	away = Vector3.new(away.X, 0, away.Z)
	if away.Magnitude < 1e-3 then
		return
	end

	self.flinchAway = away.Unit

	-- A machine gun's hit: one more toward the pressure (FIRE_DRAIN). Anything
	-- else's -- a blaster's, however fast -- is the ordinary flinch below.
	local now = os.clock()
	local machineGunned = self.machineGunnedUntil > now
	if machineGunned then
		self.firePressure = self.firePressure * math.exp(-(now - self.fireAt) / FIRE_DRAIN) + 1
		self.fireAt = now
	end

	-- Under its fire: it staggers instead, and no hit kicks it on its own. A
	-- new stagger once the last is far enough through, mostly to the other
	-- side, harder the heavier the fire.
	if machineGunned and self.firePressure >= STAGGER_FROM then
		local current = self.stagger
		if not current or (now - current.start) / current.time >= STAGGER_AGAIN then
			local side
			if current then
				side = if math.random() < STAGGER_SAME_SIDE then current.side else -current.side
			else
				side = if math.random() < 0.5 then -1 else 1
			end
			local vary = 1 + (math.random() * 2 - 1) * STAGGER_VARY
			local heavy = smoothstep((self.firePressure - STAGGER_FROM) / (STAGGER_FULL - STAGGER_FROM))
			self.staggerBefore = current
			self.stagger = {
				start = now,
				side = side,
				strength = (0.4 + 0.6 * heavy) * vary,
				time = STAGGER_TIME * vary,
			}
		end
		return
	end

	self.flinchVelocity += FLINCH_KICK

	-- And the left hand jerks up, slanting out to the side by a different
	-- amount each hit
	self.handFlinchVelocity += HAND_FLINCH_KICK
	self.handFlinchSlant = math.random() * HAND_FLINCH_DIAGONAL
end

--[=[
	The electrocuted flinch: called for each zombie a tesla arc lands on (the
	tower's or the gun's), drawn by the same client that draws the arc. It
	seizes and buzzes (_applyShock), strobes blue, and arcs crackle over it --
	see Electrocution.

	Struck again while still shaking, it jolts again from wherever it had got
	to rather than from nothing, so a tower holding its arc on one zombie keeps
	it locked up, kicked anew by every strike.

	Already dead -- the server sends the kill before the strike that made it --
	it is the death that is changed: into dying of the shock, if that has not
	started yet.
]=]
function BaseRenderer:Electrocute()
	local now = os.clock()

	if self.destroyed then
		local dying = self.dying
		if dying and not dying.death.started and not dying.death.blast and now - dying.at < SHOCK_LATE_WINDOW then
			dying.death.style = "Shocked"
			dying.death.shockFrom = 0
			dying.death.seed = math.random() * 100
		end
		return
	end

	local primary = self.primary
	local camera = viewCamera.get(primary and primary.Position)
	if not primary or not camera or not self:IsValid() then
		return
	end

	if (primary.Position - camera.CFrame.Position).Magnitude > FLINCH_MAX_DISTANCE then
		return
	end

	-- Nothing knocks it about (Unflinching): the strike still shows -- the
	-- strobe and the arcs -- but the body never seizes up
	if self.Unflinching then
		DamageHighlight.Shock(self.model, Electrocution.TIME)
		local anchors = self:_shockAnchors()
		if anchors then
			Electrocution.Arcs(anchors, Electrocution.TIME)
		end
		return
	end

	local from = 0
	local start = self.shockStart
	if start and now - start < Electrocution.TIME then
		from = (Electrocution.envelope(now - start, self.shockFrom))
	end

	self.shockStart = now
	self.shockFrom = from
	self.shockSeed = math.random() * 100
	self.shockLean = nil

	-- The left hand's jerk would pull against the shock on the same joint: let
	-- go of it -- and of where it had the arm, which a stagger builds on. The
	-- body's lean is left to die away under the buzz.
	self.handFlinchAngle, self.handFlinchVelocity = 0, 0
	self.handSpringRotation = CFrame.identity

	DamageHighlight.Shock(self.model, Electrocution.TIME)

	local anchors = self:_shockAnchors()
	if anchors then
		Electrocution.Arcs(anchors, Electrocution.TIME)
	end
end

-- Where arcs can land on this body (Electrocution.Anchors), worked out once
function BaseRenderer:_shockAnchors()
	local anchors = self.shockAnchors
	if anchors == nil then
		anchors = Electrocution.Anchors(self:_getLimbs()) or false
		self.shockAnchors = anchors
	end
	return anchors or nil
end

--[=[
	The shock applied to `pivot` -- the body jolted about its feet -- with the
	limbs posed through their joints. Far off it is posed only every
	ANIM_FAR_INTERVAL and its last jolt carried along in between, as the spawn
	is.
]=]
function BaseRenderer:_applyShock(pivot: CFrame): CFrame
	local start = self.shockStart
	if not start then
		return pivot
	end

	local now = os.clock()
	local t = now - start
	local limbs = self:_getLimbs()

	if t >= Electrocution.TIME then
		self.shockStart = nil
		self.shockLean = nil
		for _, limb in limbs do
			limb.flinchRotation = CFrame.identity
			applyLimb(limb)
		end
		return pivot
	end

	local shockLean = self.shockLean
	if shockLean and now - self.shockPosedAt < ANIM_FAR_INTERVAL and not self.AlwaysAnimate then
		local camera = viewCamera.get(pivot.Position)
		if camera and (pivot.Position - camera.CFrame.Position).Magnitude > ANIM_FAR_DISTANCE then
			return pivot * shockLean
		end
	end
	self.shockPosedAt = now

	local pose, buzz, slump = Electrocution.envelope(t, self.shockFrom)
	local seed = self.shockSeed

	for i, limb in limbs do
		local swing, spread = Electrocution.limbPose(limb.kind, seed, i, t, pose, buzz, slump)
		limb.flinchRotation = limbRotation(limb, swing, spread)
		applyLimb(limb)
	end

	-- Which way it is facing, flat, with the rig's yaw correction taken out
	local forward = (pivot * CFrame.Angles(0, -self.yawOffset, 0)).LookVector
	forward = Vector3.new(forward.X, 0, forward.Z)
	forward = if forward.Magnitude > 1e-3 then forward.Unit else Vector3.zAxis

	local feet = pivot.Position - Vector3.new(0, self.groundOffset, 0)
	local posed = Electrocution.bodyJolt(feet, forward, seed, t, pose, buzz, slump) * pivot

	-- Kept relative to the pivot, for the frames a far one is not posed
	self.shockLean = pivot:ToObjectSpace(posed)
	return posed
end

-- Steps the left hand's flinch spring by dt and poses the arm by it
function BaseRenderer:_stepHandFlinch(dt: number)
	local angle, velocity = self.handFlinchAngle, self.handFlinchVelocity
	if angle == 0 and velocity == 0 then
		return
	end

	local k = HAND_FLINCH_FREQ * HAND_FLINCH_FREQ
	local c = 2 * HAND_FLINCH_DAMPING * HAND_FLINCH_FREQ
	local remaining = dt
	while remaining > 0 do
		local step = math.min(remaining, FLINCH_STEP)
		velocity += (-k * angle - c * velocity) * step
		angle = math.clamp(angle + velocity * step, -HAND_FLINCH_MAX_ANGLE, HAND_FLINCH_MAX_ANGLE)
		remaining -= step
	end

	if math.abs(angle) < 1e-3 and math.abs(velocity) < 1e-2 then
		angle, velocity = 0, 0
	end
	self.handFlinchAngle, self.handFlinchVelocity = angle, velocity

	local hand = self:_getFlinchHand()
	if not hand then
		return
	end

	-- Split between up and out by this hit's slant. Kept as well, for a
	-- stagger to throw the arm on top of (_applyStagger).
	local slant = self.handFlinchSlant
	local rotation = if angle == 0
		then CFrame.identity
		else limbRotation(hand, angle * math.cos(slant), angle * math.sin(slant))
	self.handSpringRotation = rotation
	hand.flinchRotation = rotation
	applyLimb(hand)
end

-- Steps the flinch spring by dt and returns `pivot` leaned back by it, about
-- the feet so they stay planted.
function BaseRenderer:_applyFlinch(pivot: CFrame, dt: number): CFrame
	-- Nothing flinching: nothing to step or lean
	if self.flinchAngle == 0 and self.flinchVelocity == 0
		and self.handFlinchAngle == 0 and self.handFlinchVelocity == 0
	then
		self.flinchPending = 0
		return pivot
	end

	-- Far off: only stepped every ANIM_FAR_INTERVAL, with all the time since
	local pending = (self.flinchPending or 0) + dt
	local camera = viewCamera.get(pivot.Position)
	local far = not self.AlwaysAnimate
		and camera ~= nil
		and (pivot.Position - camera.CFrame.Position).Magnitude > ANIM_FAR_DISTANCE
	if far and pending < ANIM_FAR_INTERVAL then
		self.flinchPending = pending
	else
		self.flinchPending = 0
		self:_stepHandFlinch(pending)

		local angle, velocity = self.flinchAngle, self.flinchVelocity
		if angle ~= 0 or velocity ~= 0 then
			local k = FLINCH_FREQ * FLINCH_FREQ
			local c = 2 * FLINCH_DAMPING * FLINCH_FREQ
			local remaining = pending
			while remaining > 0 do
				local step = math.min(remaining, FLINCH_STEP)
				velocity += (-k * angle - c * velocity) * step
				angle = math.clamp(angle + velocity * step, -FLINCH_MAX_ANGLE, FLINCH_MAX_ANGLE)
				remaining -= step
			end

			-- Settled: stop stepping until the next hit
			if math.abs(angle) < 1e-3 and math.abs(velocity) < 1e-2 then
				angle, velocity = 0, 0
			end
			self.flinchAngle, self.flinchVelocity = angle, velocity
		end
	end

	local angle = self.flinchAngle

	local away = self.flinchAway
	if angle == 0 or not away then
		return pivot
	end

	-- Rotating about up × away tips the top of the body toward `away`
	local axis = Vector3.yAxis:Cross(away)
	local feet = pivot.Position - Vector3.new(0, self.groundOffset, 0)
	local lean = CFrame.new(feet + away * (angle * FLINCH_PUSH))
		* CFrame.fromAxisAngle(axis, angle)
		* CFrame.new(-feet)

	return lean * pivot
end

-- The limbs a stagger throws, through their joints, by how far it is reeling
-- to each side (`right`, `left`, 0 and up) -- or back to the left hand's own
-- flinch alone when both are 0
function BaseRenderer:_poseStaggerLimbs(right: number, left: number)
	local hand = self:_getFlinchHand()
	for _, limb in self:_getLimbs() do
		local hit = if limb.side > 0 then right else left
		local other = if limb.side > 0 then left else right
		local swing, spread = 0, 0
		if limb.kind == "Arm" then
			swing = -STAGGER_ARM_BACK * hit + STAGGER_ARM_UP * other
			spread = STAGGER_ARM_OUT * hit + STAGGER_ARM_OTHER_OUT * other
		elseif limb.kind == "Leg" then
			swing = -STAGGER_LEG_BACK * hit
		else
			swing = STAGGER_HEAD_BACK * (right + left)
			spread = STAGGER_HEAD_TILT * (left - right)
		end

		local rotation = if swing == 0 and spread == 0 then CFrame.identity else limbRotation(limb, swing, spread)
		if limb == hand then
			rotation *= self.handSpringRotation
		end
		limb.flinchRotation = rotation
		applyLimb(limb)
	end
end

--[=[
	A stagger under fire (see STAGGER_FROM) applied to `pivot`: the body
	twisted, tipped and leant back about its feet and shoved back a step, its
	limbs thrown through their joints. The stagger before, if there is one, is
	faded out under it over STAGGER_HANDOFF rather than cut off.
]=]
function BaseRenderer:_applyStagger(pivot: CFrame): CFrame
	local current = self.stagger
	local now = os.clock()

	-- Played out: let go of the limbs, once
	if current and now - current.start >= current.time + STAGGER_LIMB_LAG + 0.3 then
		self.stagger = nil
		self.staggerBefore = nil
		current = nil
	end
	if not current then
		if self.staggerPosed then
			self.staggerPosed = false
			self:_poseStaggerLimbs(0, 0)
		end
		return pivot
	end

	local lean, tilt, twist, push = 0, 0, 0, 0
	local right, left = 0, 0
	local function add(stagger, weight: number)
		local t = now - stagger.start
		local strength = stagger.strength * weight
		local reel = staggerCurve(t, stagger.time) * strength
		lean += STAGGER_LEAN * (reel - STAGGER_LUNGE * strength * staggerLunge(t, stagger.time))
		tilt += -stagger.side * STAGGER_TILT * reel
		twist += -stagger.side * STAGGER_TWIST * reel
		push += STAGGER_PUSH * reel

		local throw = staggerThrow(t, stagger.time) * strength
		if stagger.side > 0 then
			right += throw
		else
			left += throw
		end
	end

	add(current, 1)
	local before = self.staggerBefore
	if before then
		local fade = 1 - smoothstep((now - current.start) / STAGGER_HANDOFF)
		if fade > 0 then
			add(before, fade)
		else
			self.staggerBefore = nil
		end
	end

	self:_poseStaggerLimbs(right, left)
	self.staggerPosed = true

	-- Which way it faces, flat, with the rig's yaw correction taken out
	local forward = (pivot * CFrame.Angles(0, -self.yawOffset, 0)).LookVector
	forward = Vector3.new(forward.X, 0, forward.Z)
	forward = if forward.Magnitude > 1e-3 then forward.Unit else Vector3.zAxis
	-- forward × up is its right: turning about that tips the top of it back
	local sideways = forward:Cross(Vector3.yAxis)

	local feet = pivot.Position - Vector3.new(0, self.groundOffset, 0)
	local reel = CFrame.new(feet - forward * push)
		* CFrame.fromAxisAngle(sideways, lean)
		* CFrame.fromAxisAngle(forward, tilt)
		* CFrame.fromAxisAngle(Vector3.yAxis, twist)
		* CFrame.new(-feet)
	return reel * pivot
end

function BaseRenderer:IsValid()
	-- self.primary is cached at construction, so this is one instance property
	-- read (Parent) rather than three
	return not self.destroyed and self.model ~= nil and self.primary ~= nil and self.model.Parent ~= nil
end

function BaseRenderer:OnSpawn(initialPosition, entityData)
	-- The only Y the server ever sends. Recorded before the validity check, since
	-- the model may not be parented yet and OnMove needs a height regardless.
	self.currentY = initialPosition.Y

	if not self:IsValid() then return end
	self.model:PivotTo(CFrame.new(initialPosition) * CFrame.Angles(0, self.yawOffset, 0))
end

-- [patch] = { point, normal, at }: where the ray hit in that patch, and the
-- surface's normal there (see GROUND_CACHE_CELL). Point is false where the ray
-- found nothing.
local groundCache = {}
local groundCacheSize = 0

-- Below this a normal is too near level to tilt the ground by: a wall's face
local GROUND_NORMAL_MIN_Y = 0.2

--[=[
	Ground height under an X/Z, and the surface's normal there, or nil when the
	ray finds nothing. Taken from
	the cache when a zombie has cast for this patch lately -- not as the one
	height the ray found, wherever in the patch it was cast, but on the
	surface it hit, tilted by its normal to this X/Z: a slope stays a slope,
	rather than a run of steps a patch wide that the zombies bob up and down.
]=]
function BaseRenderer:_sampleGroundY(x: number, z: number): (number?, Vector3?)
	local fromY = (self.currentY or 0) + GROUND_RAY_UP
	local key = (math.floor(x / GROUND_CACHE_CELL) * 65536 + math.floor(z / GROUND_CACHE_CELL)) * 4096
		+ math.floor(fromY / GROUND_CACHE_BAND)
	local now = os.clock()

	local cached = groundCache[key]
	if cached and now - cached[3] < GROUND_CACHE_LIFE then
		local point, normal = cached[1], cached[2]
		if not point then
			return nil
		end
		if normal.Y < GROUND_NORMAL_MIN_Y then
			return point.Y, normal
		end
		return point.Y - (normal.X * (x - point.X) + normal.Z * (z - point.Z)) / normal.Y, normal
	end

	local result = workspace:Raycast(Vector3.new(x, fromY, z), Vector3.new(0, -GROUND_RAY_DOWN, 0), groundParams)

	if not cached then
		groundCacheSize += 1
		if groundCacheSize > GROUND_CACHE_MAX then
			table.clear(groundCache)
			groundCacheSize = 1
		end
	end
	if result then
		groundCache[key] = { result.Position, result.Normal, now }
		return result.Position.Y, result.Normal
	end
	groundCache[key] = { false, nil, now }
	return nil
end

-- `from` turned toward `to` by at most `maxAngle` radians, about the vertical.
-- Both flat and of unit length; so is what comes back.
local function turnToward(from: Vector3, to: Vector3, maxAngle: number): Vector3
	if math.acos(math.clamp(from:Dot(to), -1, 1)) <= maxAngle then
		return to
	end

	-- Round whichever way is shorter: the side `to` is on, about up
	local side = from.Z * to.X - from.X * to.Z
	local angle = if side < 0 then -maxAngle else maxAngle
	local c, s = math.cos(angle), math.sin(angle)
	return Vector3.new(from.X * c + from.Z * s, 0, -from.X * s + from.Z * c)
end

-- Keeps the server's point as it was at `now`, the oldest falling off the
-- end. No closer together than MOVE_TRAIL_SPACING, so the trail reaches back
-- as far at 240 frames a second as at 60.
function BaseRenderer:_pushTrail(now: number, point: Vector3)
	if self.trailCount > 0 and now - self.trailTimes[self.trailHead] < MOVE_TRAIL_SPACING then
		return
	end
	local head = self.trailHead % MOVE_TRAIL + 1
	self.trailHead = head
	self.trailTimes[head] = now
	self.trailPoints[head] = point
	self.trailCount = math.min(self.trailCount + 1, MOVE_TRAIL)
end

-- Where the server's point was at `when`: between the two kept either side of
-- it, or -- after the newest kept -- between that and `live`, where it is
-- `now`. The oldest kept, if `when` is earlier than all of them.
function BaseRenderer:_trailAt(when: number, now: number, live: Vector3): Vector3
	local times, points = self.trailTimes, self.trailPoints
	local index = self.trailHead
	local newerTime, newerPoint = times[index], points[index]
	if when >= newerTime then
		local span = now - newerTime
		return if span > 0 then newerPoint:Lerp(live, math.min((when - newerTime) / span, 1)) else live
	end

	for _ = 2, self.trailCount do
		index = if index == 1 then MOVE_TRAIL else index - 1
		local time, point = times[index], points[index]
		if time <= when then
			local span = newerTime - time
			return if span > 0 then point:Lerp(newerPoint, (when - time) / span) else newerPoint
		end
		newerTime, newerPoint = time, point
	end

	return newerPoint
end

-- Starts again from `point`: nothing to walk but where it is now
function BaseRenderer:_resetSteer(now: number, point: Vector3)
	self.movePos = point
	self.moveDelay = 0
	self.trailCount = 0
	self:_pushTrail(now, point)
end

--[=[
	Steps where the zombie is drawn across the ground after `target`, where the
	server has it (flat), and returns it with how fast it moved. See
	MOVE_REACTION for what it is after.

	`steer` is how much it walks like something with a turning circle, 0 to 1:
	none while it is attacking or within reach of the player, where it keeps
	close to the server's point as the old easing did.
]=]
function BaseRenderer:_steer(target: Vector3, dt: number, steer: number): (Vector3, number)
	local now = worldClock.now()
	local pos = self.movePos
	if not pos or self.trailCount == 0 then
		self:_resetSteer(now, target)
		return target, 0
	end
	if dt <= 0 then
		return pos, 0
	end

	-- A jump -- a full sync's correction -- is landed on, not walked to
	if (target - pos).Magnitude > MOVE_SNAP then
		self:_resetSteer(now, target)
		return target, 0
	end

	self:_pushTrail(now, target)

	-- How far behind the server's point it walks: MOVE_REACTION out in the
	-- open, none within reach of the player -- and never so far that the lag
	-- alone uses up more than MOVE_LAG_SHARE of what it may stray, which a
	-- fast zombie otherwise would. Eased, so it does not jump along the path.
	local liveSpeed = (target - self:_trailAt(now - MOVE_COURSE, now, target)).Magnitude / MOVE_COURSE
	local delay = MOVE_REACTION * steer
	if liveSpeed > 1e-3 then
		delay = math.min(delay, MOVE_MAX_DRIFT * MOVE_LAG_SHARE / liveSpeed)
	end
	self.moveDelay += (delay - self.moveDelay) * (1 - math.exp(-dt / MOVE_DELAY_EASE))

	-- Where it is walking after, and which way and how fast that is going --
	-- over the last MOVE_COURSE of it, not since the last update
	local leadTime = now - self.moveDelay
	local lead = self:_trailAt(leadTime, now, target)
	local velocity = (lead - self:_trailAt(leadTime - MOVE_COURSE, now, target)) / MOVE_COURSE

	-- Where it means to go: along with that, closing what it has drifted from
	-- it, never much faster than it moves
	local offset = lead - pos
	local drift = offset.Magnitude
	local want = velocity + offset * MOVE_CATCHUP
	local wantSpeed = want.Magnitude
	local hurry = math.max(velocity.Magnitude * MOVE_HURRY, MOVE_HURRY_MIN)
	if wantSpeed > hurry then
		want *= hurry / wantSpeed
		wantSpeed = hurry
	end

	-- Walking: turns toward it at a limited rate -- faster the further it has
	-- strayed, so a sharp turn cannot carry it off -- and goes the way it is
	-- heading, slower the further that is from where it means to go
	local heading = self.moveHeading
	local walked
	if wantSpeed > MOVE_STEER_FROM then
		local wantDir = want / wantSpeed
		heading = if heading
			then turnToward(heading, wantDir, MOVE_TURN_RATE * (1 + drift / MOVE_TURN_BOOST) * dt)
			else wantDir
		local along = math.max(heading:Dot(wantDir), 0)
		walked = pos + heading * (wantSpeed * (MOVE_SHARP_SLOW + (1 - MOVE_SHARP_SLOW) * along) * dt)
	else
		-- Barely moving: shuffles, with no turning circle
		walked = pos + want * dt
	end
	self.moveHeading = heading

	-- Closing in: kept close to where the server has it now, eased the way it
	-- always was. The two blended by `steer`.
	local closing = pos:Lerp(target, 1 - math.exp(-dt * MOVE_FOLLOW))
	local moved = closing:Lerp(walked, steer)

	-- Never further from where the server has it now than it may stray:
	-- MOVE_MAX_DRIFT out in the open, closing to MOVE_CLOSE_DRIFT as it
	-- closes on the player
	local limit = MOVE_CLOSE_DRIFT + (MOVE_MAX_DRIFT - MOVE_CLOSE_DRIFT) * steer
	local away = target - moved
	local awayDistance = away.Magnitude
	if awayDistance > limit then
		moved = target - away * (limit / awayDistance)
	end

	self.movePos = moved
	return moved, (moved - pos).Magnitude / dt
end

function BaseRenderer:OnMove(oldPos, newPos, dt, entityData)
	if not self:IsValid() then return end

	local primary = self.primary

	-- What it is after, for which way it faces and how it walks: the defence
	-- it has stopped to break, when there is one -- the server sends that with
	-- the state change, and it wins, since a zombie chewing through a fence
	-- should be looking at the fence -- otherwise the nearest player, worked
	-- out here the way the server's Chase state does.
	--
	-- Parent, because the target is a defence that another zombie may already
	-- have finished off. The server sends a fresh state when that happens, but
	-- this runs every frame and the notice is a round trip away.
	local sectionAt = if PROFILING then os.clock() else 0

	local target = Vector3.new(newPos.X, 0, newPos.Z)
	local from = self.movePos or target
	local attackTarget = entityData and entityData.attackTarget
	local hitting = attackTarget ~= nil and attackTarget.Parent ~= nil
	local attacking = hitting or (entityData ~= nil and entityData.state == "Attack")

	-- A zombie given something of its own to go for -- entityData.chase, a
	-- part -- goes for that rather than the nearest player: the Tesla Tower
	-- video's horde goes for its tower (VideoHorde)
	local chased = (entityData and entityData.chase) or getChasedRoot(from)
	local chasedDistance = math.huge
	if chased then
		local chasedPos = chased.Position
		chasedDistance = Vector3.new(chasedPos.X - from.X, 0, chasedPos.Z - from.Z).Magnitude
	end

	-- How much it walks like something steering: not at all while it is
	-- attacking or within reach of the player, fully out in the open. Eased,
	-- so a zombie on the edge of either does not flap between the two.
	local steerWant = if attacking then 0 else smoothstep((chasedDistance - FACE_NEAR) / (FACE_FAR - FACE_NEAR))
	local steer = self.steerWeight or steerWant
	steer += (steerWant - steer) * (1 - math.exp(-dt / MOVE_BLEND_EASE))
	self.steerWeight = steer

	-- Where it is drawn across the ground. Pinned to the server's point while
	-- it climbs out of the ground; steered after it from then on.
	local drawn, moveSpeed
	if self.spawnStart == false then
		drawn, moveSpeed = self:_steer(target, dt, steer)
	else
		drawn, moveSpeed = target, 0
		self.movePos = nil
		self.moveHeading = nil
	end

	-- What it actually moved this update, for the stride and the gait
	local direction = drawn - (self.lastDrawn or drawn)
	self.lastDrawn = drawn

	-- The stride, moved on by how far it walked -- see WALK_STRIDE -- or, keeping
	-- time by the clock, the renderer's own rate scaled by WALK_CLOCK_SCALE.
	-- The renderers' legs and the gait both read it.
	local moved = Vector3.new(direction.X, 0, direction.Z).Magnitude
	local speed = if dt > 0 then moved / dt else 0
	self.walkSpeed = (self.walkSpeed or speed)
		+ (speed - (self.walkSpeed or speed)) * math.clamp(dt * WALK_PACE_FOLLOW, 0, 1)
	local stride = WALK_STRIDE * math.max(self.groundOffset, 0.5) / WALK_STRIDE_RIG
	local pace = math.clamp(
		self.walkSpeed / stride,
		(self.gaitRate or GAIT_RATE_DEFAULT) * WALK_MIN_PACE,
		math.max(WALK_MAX_PACE, (self.gaitRate or GAIT_RATE_DEFAULT) * WALK_MIN_PACE)
	)
	-- By the clock, it is still added up a step at a time rather than read off
	-- the clock outright, so a change of speed carries on from where the legs
	-- are instead of jumping them to somewhere else in the stride
	local clockPace = (self.gaitRate or GAIT_RATE_DEFAULT) * walkClockScale
	self.walkCycle = if WALK_BY_DISTANCE
		then (self.walkCycle or 0) + dt * pace
		else (self.walkCycle or os.clock() * clockPace) + dt * clockPace

	if PROFILING then
		local now = os.clock()
		sectionTime.steer += now - sectionAt
		sectionAt = now
	end

	-- X and Z come from the server; Y is resolved here. The ray is throttled --
	-- one cast per NPC every GROUND_SAMPLE_SPACING studs it walks (every
	-- GROUND_SLOPE_SPACING on a slope), or every GROUND_RAY_INTERVAL poses
	-- standing still -- because a wave of several hundred casting every frame is
	-- far too much.
	self.groundFrame = (self.groundFrame + 1) % GROUND_RAY_INTERVAL
	local sampledAt = self.groundSampledAt
	local walked = math.huge
	if sampledAt then
		local dx, dz = drawn.X - sampledAt.X, drawn.Z - sampledAt.Z
		walked = math.sqrt(dx * dx + dz * dz)
	end
	local spacing = if self.onSlope then GROUND_SLOPE_SPACING else GROUND_SAMPLE_SPACING
	if self.currentY == nil or walked >= spacing or self.groundFrame == 0 then
		self.groundSampledAt = drawn
		local groundY, normal = self:_sampleGroundY(drawn.X, drawn.Z)
		-- Sampled closer together from here while the ground is tilted
		self.onSlope = normal ~= nil and normal.Y < SLOPE_NORMAL_Y
		if groundY then
			if self.currentY == nil then
				self.targetY = groundY
			else
				-- Accept the sample only if it reads as ground rather than the top
				-- of something in the way. Rejecting it leaves the NPC at its
				-- current height instead of stepping up onto the obstacle.
				--
				-- MAX_STEP_UP is for one GROUND_SAMPLE_SPACING of walking. A
				-- zombie posed too seldom to sample that often -- far off, out of
				-- sight -- walked further since its last sample, and a slope rose
				-- that much further with it, so it is allowed as much more. Only
				-- the gap since the last sample counts, never the ones refused
				-- before it, or walking alongside a fence would add up to stepping
				-- onto it.
				local gap = if walked == math.huge then 0 else walked
				local maxRise = MAX_STEP_UP * math.max(1, gap / GROUND_SAMPLE_SPACING)

				local rise = groundY - self.currentY
				if rise <= maxRise and rise >= -MAX_STEP_DOWN then
					self.targetY = groundY
				end
			end
		end
	end

	if self.currentY == nil then
		self.currentY = self.targetY or newPos.Y
	elseif self.targetY then
		-- Ease rather than snap, so stairs and slopes do not jolt the model
		self.currentY += (self.targetY - self.currentY)
			* math.clamp((self.groundLerpSpeed or GROUND_LERP_SPEED_DEFAULT) * dt, 0, 1)
	end

	if PROFILING then
		local now = os.clock()
		sectionTime.ground += now - sectionAt
		sectionAt = now
	end

	local basePos = Vector3.new(drawn.X, self.currentY + self.groundOffset, drawn.Z)

	-- Kept for the walk loop's distance check, so it does not have to ask the
	-- model for its pivot once per NPC per frame
	self.lastPosition = basePos

	-- Which way what it is after lies: the defence it is breaking, or the
	-- player it is chasing
	local look = nil
	if hitting then
		local targetPos = attackTarget.Position
		look = Vector3.new(targetPos.X - basePos.X, 0, targetPos.Z - basePos.Z)
	elseif chased then
		local chasedPos = chased.Position
		look = Vector3.new(chasedPos.X - basePos.X, 0, chasedPos.Z - basePos.Z)
	end

	-- Toward what it is after -- but, walking, no further off the way it walks
	-- than FACE_LEAD, so its body leads a turn rather than snapping round to
	-- the player ahead of it. How much it walks (speed, closeness, attacking)
	-- is eased, so it cannot flap between the two.
	local heading = self.moveHeading
	local walkWant = 0
	if heading and not attacking then
		walkWant = steer * smoothstep((moveSpeed - FACE_WALK_FROM) / (FACE_WALK_FULL - FACE_WALK_FROM))
	end
	local walking = self.walkWeight + (walkWant - self.walkWeight) * (1 - math.exp(-dt / MOVE_BLEND_EASE))
	self.walkWeight = walking

	local faceWant = nil
	if look and look.Magnitude > 1e-3 then
		faceWant = look.Unit
		if heading and walking > 0 then
			local led = turnToward(heading, faceWant, FACE_LEAD)
			faceWant = faceWant:Lerp(led, walking)
			faceWant = if faceWant.Magnitude > 1e-3 then faceWant.Unit else led
		end
	else
		-- Nothing to look at: the way it is walking
		faceWant = heading
	end

	-- From last frame's pose before any flinch or spawn lean, so neither feeds
	-- back into the facing. The first frame takes only the model's rotation,
	-- since it sits buried for its spawn rise.
	local currentCFrame = self.uprightPivot or CFrame.new(basePos) * primary.CFrame.Rotation
	local pivotCFrame

	if self.spawnStart ~= false then
		-- Rising out of the ground: faces the way the server spawned it --
		-- toward the oil tank -- from the moment it appears, then holds that
		-- facing, unturned, until it is out
		local spawnYaw = if self.uprightPivot then nil else entityData and entityData.spawnYaw

		if type(spawnYaw) == "number" then
			pivotCFrame = CFrame.new(basePos) * CFrame.Angles(0, spawnYaw + self.yawOffset, 0)
		else
			pivotCFrame = CFrame.new(basePos) * currentCFrame.Rotation
		end

		-- Picked up from the rise's facing once it is out
		self.faceDir = nil
	else
		-- Turned toward where it means to face at FACE_TURN_RATE, never
		-- snapped. Taken up from the model's own facing the first time.
		local face = self.faceDir
		if not face then
			local current = (currentCFrame * CFrame.Angles(0, -self.yawOffset, 0)).LookVector
			current = Vector3.new(current.X, 0, current.Z)
			face = if current.Magnitude > 1e-3 then current.Unit else (faceWant or Vector3.zAxis)
		end
		if faceWant then
			-- Settles onto it over FACE_SMOOTH, never faster than FACE_TURN_RATE
			local angle = math.acos(math.clamp(face:Dot(faceWant), -1, 1))
			face = turnToward(face, faceWant, math.min(FACE_TURN_RATE * dt, angle * (1 - math.exp(-dt / FACE_SMOOTH))))
		end
		self.faceDir = face

		pivotCFrame = CFrame.lookAt(basePos, basePos + face) * CFrame.Angles(0, self.yawOffset, 0)
	end

	self.uprightPivot = pivotCFrame

	if PROFILING then
		local now = os.clock()
		sectionTime.facing += now - sectionAt
		sectionAt = now
	end

	pivotCFrame = self:_applyGait(pivotCFrame, dt, direction, entityData and entityData.cameraDistSq)

	if PROFILING then
		local now = os.clock()
		sectionTime.gait += now - sectionAt
		sectionAt = now
	end

	pivotCFrame = self:_applyFlinch(pivotCFrame, dt)
	pivotCFrame = self:_applyStagger(pivotCFrame)
	pivotCFrame = self:_applyShock(pivotCFrame)
	pivotCFrame = self:_applySpawn(pivotCFrame)

	if PROFILING then
		sectionTime.effects += os.clock() - sectionAt
	end

	-- Returned rather than applied: NPCSystem collects every NPC's part and
	-- CFrame and issues one workspace:BulkMoveTo per frame, instead of a
	-- PivotTo per NPC. PivotOffset is folded in here, since BulkMoveTo sets the
	-- part's CFrame directly and knows nothing about model pivots.
	return primary, pivotCFrame * self.pivotInverse
end

-- Hands the profiler what each part of OnMove took this frame, over every
-- zombie, and starts the next frame's count. Called once a frame by NPCSystem.
function BaseRenderer.FlushProfile()
	for key, spent in sectionTime do
		if spent > 0 then
			Profiler.addInner(SECTION_LABELS[key], spent)
			sectionTime[key] = 0
		end
	end
end

function BaseRenderer:OnDespawn()
	self.destroyed = true

	-- Hand the model over rather than destroying it here: RenderDestroy plays the
	-- death animation and destroys it when that finishes. Clearing self.model
	-- first means IsValid goes false immediately, so nothing keeps posing it.
	local model = self.model

	-- Dead from here, though it keeps its NPC tag while it goes down: nothing
	-- for the blasters' aim assist to pull onto
	if model then
		model:SetAttribute(NetworkSettings.NPC_DEAD_ATTRIBUTE, true)
	end

	-- Its limb joints go with it, so the death can flail them. Gathered while
	-- the model is still this renderer's; a model never put in the world has
	-- nothing to show and dies without them.
	local limbs = if model and model.Parent then self:_getLimbs() else nil

	-- Which way it was facing, flat, with the rig's yaw correction taken out:
	-- the tired death folds that way, the shocked one goes over the other
	local forward = nil
	if self.uprightPivot then
		local look = (self.uprightPivot * CFrame.Angles(0, -self.yawOffset, 0)).LookVector
		look = Vector3.new(look.X, 0, look.Z)
		if look.Magnitude > 1e-3 then
			forward = look.Unit
		end
	end

	-- One that only ever dies its own way (DeathStyle) needs a way to go over
	-- even if it was never posed: whichever way the model itself faces
	if not forward and self.DeathStyle and model then
		local look = (model:GetPivot() * CFrame.Angles(0, -self.yawOffset, 0)).LookVector
		look = Vector3.new(look.X, 0, look.Z)
		if look.Magnitude > 1e-3 then
			forward = look.Unit
		end
	end

	-- How it dies. One with a death of its own (DeathStyle) dies that way,
	-- whatever killed it. Killed by the sun, it slumps forward like a man too
	-- tired to stand. Killed while being electrocuted, it dies of that.
	-- Anything else knocks it down.
	local death = nil
	if self.DeathStyle and forward then
		death = { style = self.DeathStyle, forward = forward, falls = self.DeathFalls or nil }

		-- Played from the body as it stands with nothing on it -- upright, over
		-- the ground it is on -- with the pose it died in, mid-stride or
		-- mid-swing, let go of over its first moments (RenderDestroy). Played
		-- from the pose itself, a body folded over in a blow went over past
		-- flat and into the ground.
		local upright = self.uprightPivot
		if upright and self.currentY then
			local _, hipsInPivot = self:_spawnHips()
			death.upright = upright * self.pivotInverse
			death.hips = upright:PointToWorldSpace(hipsInPivot)
			death.groundY = self.currentY
		end
	elseif self.lastDamageSource == EnemyCombatConfig.SunDamageSource and forward then
		death = { style = "Tired", forward = forward }
	elseif self.killed and self.primary then
		-- Killed by a blast -- a trap, a mortar shell -- blown up: thrown into
		-- the air away from where it went off, harder the closer it stood.
		-- Killed by a tier II+ gun's bullet, blown up the same way, thrown along
		-- the bullet's path and higher each tier (RecentShots). Killed by any
		-- other hit (tier I, Tesla): knocked
		-- back away from whoever is looking -- the one usually doing the
		-- shooting, the same way the flinch leans.
		local position = self.primary.Position
		local blastAway, blastPower = RecentBlasts.Near(position)
		local shotAway, shotPower, shotLift = nil, 0, 1
		if not blastAway then
			shotAway, shotPower, shotLift = RecentShots.Near(if model then tonumber(model.Name) else nil, position)
		end
		local camera = viewCamera.get(position)
		if blastAway then
			-- A blast's own throw wins over a shock: it is what killed it
			death = { style = "Blasted", away = blastAway, power = blastPower, blast = true }
		elseif shotAway then
			-- So does a bullet's, kept closer to its line than a blast
			-- scatters a crowd
			death = {
				style = "Blasted",
				away = shotAway,
				power = shotPower,
				lift = shotLift,
				spread = RecentShots.SPREAD,
				blast = true,
			}
		elseif camera then
			local away = position - camera.CFrame.Position
			away = Vector3.new(away.X, 0, away.Z)
			if away.Magnitude > 1e-3 then
				-- Unless a blast that killed it is heard a moment later -- or
				-- another player's tier V bullet -- held that long before it
				-- starts, so either can still blow it up. For a shot, the hold
				-- is a beat of hit-stop on the kill.
				death = { style = "Knockback", away = away.Unit, holdUntil = os.clock() + DEATH_BLAST_GRACE }
				RecentBlasts.Watch(position, death)
				RecentShots.Watch(position, death)
			end
		end

		-- Always something to hand over for a kill, even the plain topple, so a
		-- strike drawn a moment late can still claim it (Electrocute)
		death = death or { style = "Topple" }
		death.forward = forward

		-- Still shaking from a strike: dies of it, carrying on from wherever
		-- the shock had got to
		local shockStart = self.shockStart
		local now = os.clock()
		if shockStart and now - shockStart < Electrocution.TIME and not death.blast then
			death.style = "Shocked"
			death.shockFrom = (Electrocution.envelope(now - shockStart, self.shockFrom))
			death.seed = self.shockSeed
		end
	end

	self.model = nil

	-- Shown in full however far off (AlwaysAnimate): RenderDestroy plays the
	-- whole death, at once, rather than its distance and crowd savings
	if death and self.AlwaysAnimate then
		death.always = true
	end

	if model then
		-- Open to a late strike turning it into a shock (Electrocute) -- not the
		-- sun's slump, nor a death of its own
		if self.killed and death and death.style ~= "Tired" and not self.DeathStyle then
			self.dying = { at = os.clock(), death = death }
		end
		task.spawn(RenderDestroy, model, limbs, death)
	end
end

function BaseRenderer:OnTargetUpdated(target, entityData)
end

return BaseRenderer
