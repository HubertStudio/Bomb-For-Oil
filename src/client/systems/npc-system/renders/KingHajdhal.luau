--!nonstrict

--[=[
	KingHajdhal, the boss: a zombie like the rest, with its own walk -- a
	giant's, slow and heavy (_applyGait) -- its own attack, a two-handed
	ground pound (attackPose), and four of BaseRenderer's switches turned on
	below:

	  Unflinching    no hit flinches it, no machine gun staggers it, and a tesla
	                 arc does not make it seize up (the arcs and the strobe
	                 still show)
	  DeathStyle     whatever kills it, it goes down its own way: "Colossus",
	                 a giant felled (RenderDestroy)
	  DeathFalls     its body hitting the ground at the end of that is heard
	                 the moment it lands (zombieSounds.falls)
	  AlwaysAnimate  there is only ever one of it, so it is shown in full
	                 however far off it is

	The walk and the attack are posed in the zombie's own frame -- forward, out
	to its side -- through the limb records BaseRenderer keeps, so they read the
	same however the rig's joints were built.

	Each of its footfalls shakes the camera of a player near enough to feel it,
	harder the nearer (stompShake).
]=]

local DamageHighlight = shared("DamageHighlight")
local RenderDamage = shared("RenderDamage")
local BaseRenderer = shared("BaseRenderer")
local EnemyCombatConfig = shared("EnemyCombatConfig")
local stompShake = shared("stompShake")
local zombieSounds = shared("zombieSounds")

local applyLimb = BaseRenderer.ApplyLimb

local Npc2Renderer = {}
Npc2Renderer.__index = Npc2Renderer
setmetatable(Npc2Renderer, BaseRenderer)

-- The boss's differences (see the top of this file)
Npc2Renderer.Unflinching = true
Npc2Renderer.DeathStyle = "Colossus"
Npc2Renderer.AlwaysAnimate = true

function Npc2Renderer.DeathFalls(position: Vector3, landsIn: number)
	zombieSounds.falls("KingHajdhal", position, landsIn)
end

-- The rig's forward axis is 90 degrees off its LookVector, so every orientation
-- BaseRenderer builds gets corrected by this.
local MODEL_YAW_OFFSET = math.rad(-90)

-- Strides a second: a step with each foot. Far slower than the rest -- the
-- boss walks at Speed 6 like Blime, but it is huge, and each of its strides
-- covers far more ground than Blime's 0.76 a second do. Lower for slower
-- still, higher toward Blime's.
local WALK_RATE = 0.3

-- THE WALK (_applyGait). Lengths are shares of the leg, so they hold whatever
-- size the rig is built at.
--
-- Each leg swings this far either side of straight down, and spends this share
-- of the stride planted, the rest coming through
local STRIDE_SWING = math.rad(22)
local STANCE_SHARE = 0.5
-- How much of the planted pace a leg leaves the ground with and lands at: 0
-- stops it dead at either end of coming through
local SWING_TANGENT = 0.7
-- The leg coming through, swung out to its own side to clear the planted one,
-- and drawn up so its foot clears the ground
local LEG_ARC = math.rad(6)
local LEG_LIFT = 0.05
-- The weight going over onto each planted foot: the body carried across over
-- it, and leaning onto it
local SWAY = 0.05
local SWAY_ROLL = math.rad(3.5)
-- Each foot landing: the body dropping onto the leg -- deepest FOOTFALL_PEAK
-- of a step after -- and a shudder going through it as the weight comes down
local FOOTFALL_DROP = 0.025
local FOOTFALL_PEAK = 0.1
local SHUDDER = math.rad(1.2)
local SHUDDER_RATE = 2 * math.pi * 7 -- wobbles a step
local SHUDDER_DECAY = 0.07 -- of a step for it to die away
-- Bent over its belly, always, and rocked further forward by each landing
local HUNCH = math.rad(8)
local STEP_PITCH = math.rad(2.5)
-- The shoulders turned toward whichever arm is forward, against the stride
local TWIST = math.rad(4)
-- The arms: hanging heavy a little in front of it, swinging opposite the legs
-- and dragging behind them, splayed out by its bulk and flung out further by
-- each landing a moment after it
local ARM_HANG = math.rad(12)
local ARM_SWING = math.rad(20)
local ARM_DRAG = 0.6 -- radians of stride the arms trail the legs by
local ARM_SPLAY = math.rad(9)
local ARM_FLING = math.rad(4)
local ARM_FLING_LAG = 0.06 -- of a step
-- How much of the body's lean and roll the arms hang out of, on their weight
local ARM_LOOSE = 0.6
-- The head: held against the body's roll and twist, looking up out of some of
-- the hunch, and nodded by each landing a moment after it
local HEAD_STEADY = 0.7
local HEAD_LIFT = 0.5
local HEAD_NOD = math.rad(3)
local HEAD_LAG = 0.05 -- of a step
-- Studs a second at which the walk is all there, and how quickly it comes and
-- goes as the boss starts and stops
local WALK_FULL_SPEED = 3
local WALK_FADE = 4
-- Its footfalls shake the camera (stompShake) once the walk is at least this
-- much there, and as hard as it is
local STOMP_FROM = 0.5
-- ...and are heard this many seconds ahead of the foot coming down, by the
-- walk clock's pace (zombieSounds.stomp). Set by ear.
local STOMP_SOUND_LEAD = 0.3

-- The joints the walk and the attack turn, keyed by the part each Motor6D sits
-- in: every joint on these rigs is just called "Motor6D". `socket`/`limb` name
-- a pair of attachments, one either side of the joint; when both are there the
-- joint is re-seated on them, which puts the pivot exactly where the rig's
-- author placed the shoulder.
local JOINTS = {
	["Left Leg"] = {},
	["Right Leg"] = {},
	["Left Arm"] = {
		socket = "LeftCollarAttachment",
		limb = "LeftShoulderAttachment",
	},
	["Right Arm"] = {
		socket = "RightCollarAttachment",
		limb = "RightShoulderAttachment",
	},
}

-- R6 joints already pivot at the shoulder and hip, so no re-pivot is needed.
-- Turn this on for a rig whose joints sit at the middle of the limb.
local REPIVOT_TO_LIMB_TOP = false

-- THE ATTACK (attackPose): a giant's two-handed ground pound, ATTACK_ANIMATION
-- seconds start to finish. It rears back with both arms up over its head, its
-- weight going onto its back foot and the front one lifting; hangs there a
-- moment; and brings them down on the ground before it, folding right over as
-- the front foot stomps down in the same instant -- landing on the tick the
-- server deals the damage. It holds there, shuddering, and hauls itself back
-- up, stepping back onto its feet. For the rest of the interval it stands idle,
-- breathing, until the next.
--
-- Swing to swing is the NPC's own FireRate, sent with its spawn and picked up
-- in OnSpawn, and the server lands the blow EnemyCombatConfig.WindupShare of
-- the way through each swing. The animation is placed so its blow falls just
-- there: with a FireRate longer than the animation, the idle is what it waits
-- out between blows; with a shorter one, the animation plays faster to fit.
local ATTACK_CYCLE_FALLBACK = EnemyCombatConfig.DefaultFireRate
local ATTACK_ANIMATION = 3 -- seconds, start to finish
local ATTACK_HIT_AT = 1.2 -- seconds into it that the blow lands

-- When each part of it ends, in seconds into the animation: rearing back, held
-- at the top, coming down (to ATTACK_HIT_AT), held where it landed, and hauled
-- back up onto its feet. The rest of it is stood idle.
local REAR_END = 0.95
local HANG_END = 1.06
local HOLD_END = 1.38
local RECOVER_END = 2.5

-- The poses it goes through, in the body's own terms:
--   pitch      bent forward about the hips (back when negative)
--   yaw        turned toward the leading leg (coiling), or away (unwinding)
--   dy         up, as a share of the leg, on top of what the stance lowers it
--   arm        swung forward from hanging (180 straight overhead)
--   splay      out to its sides (in across the body when negative)
--   head       nodded down (up when negative) against the body's lean
--   lead       the leading leg swung forward (back when negative)...
--   trail      ...and the other
--   legSpread  both legs out to their sides: a wider stance
--   leadLift   the leading foot lifted off the ground, 0 to 1
-- Which leg leads changes from one blow to the next.
local IDLE = {
	pitch = math.rad(6), yaw = 0, dy = 0, arm = math.rad(10), splay = math.rad(8), head = math.rad(-4),
	lead = 0, trail = 0, legSpread = math.rad(4), leadLift = 0,
}
local RAISED = {
	pitch = math.rad(-14), yaw = math.rad(4), dy = 0.01, arm = math.rad(165), splay = math.rad(-12), head = math.rad(10),
	lead = math.rad(-4), trail = math.rad(-6), legSpread = math.rad(9), leadLift = 0.6,
}
local TOP = {
	pitch = math.rad(-17), yaw = math.rad(6), dy = 0.015, arm = math.rad(174), splay = math.rad(-14), head = math.rad(12),
	lead = math.rad(-5), trail = math.rad(-7), legSpread = math.rad(10), leadLift = 0.7,
}
local SLAMMED = {
	pitch = math.rad(38), yaw = math.rad(-3), dy = -0.01, arm = math.rad(8), splay = math.rad(10), head = math.rad(-6),
	lead = math.rad(16), trail = math.rad(-14), legSpread = math.rad(10), leadLift = 0,
}

-- The leading foot lifted this share of the leg at a leadLift of 1, and lifted
-- this much more again as it steps back after the blow
local ATTACK_LEG_LIFT = 0.06
local STEP_BACK_LIFT = 0.5

-- The landing: a shudder through the body, and the arms bouncing back up off
-- the ground, thrown out wider by it
local IMPACT_SHUDDER = math.rad(3)
local IMPACT_SHUDDER_HZ = 11
local IMPACT_DECAY = 0.12 -- seconds for it to die away
local IMPACT_REBOUND = math.rad(6)
local IMPACT_SPREAD = math.rad(8)

-- Stood idle between blows: slow, heavy breaths, as many as fit the wait
local BREATH_TIME = 2.4 -- seconds a breath, about
local BREATH_PITCH = math.rad(1.5)
local BREATH_ARM = math.rad(2.5)
local BREATH_RISE = 0.006 -- of the leg

-- How quickly the attack comes in over the walk as it stops to hit, and goes
-- again as it walks off
local ATTACK_FADE = 6

-- Moves a joint's pivot to the top face of the limb it drives, so the limb
-- swings from the shoulder or hip instead of spinning about its own centre.
--
-- Part1.CFrame = Part0.CFrame * C0 * Transform * C1:Inverse(), so the fixed
-- point is C1.Position. Offsetting C0 and C1 by the same amount cancels out
-- while Transform is identity -- the rest pose does not move -- but every
-- rotation afterwards happens about the new pivot.
local function repivotToTop(motor: Motor6D)
	local part1 = motor.Part1
	if not part1 then
		return
	end

	local offset = CFrame.new(0, part1.Size.Y / 2, 0)
	motor.C0 = motor.C0 * offset
	motor.C1 = motor.C1 * offset
end

local warnedAttachments = {}

-- Finds `name` on either side of the joint, returning the attachment and which
-- side it was on. Which part ends up as Part0 and which as Part1 is up to
-- whoever built the rig, so neither can be assumed.
local function resolveAttachment(motor: Motor6D, name: string): (Attachment?, number?)
	local part0, part1 = motor.Part0, motor.Part1

	if part0 then
		local attachment = part0:FindFirstChild(name)
		if attachment and attachment:IsA("Attachment") then
			return attachment, 0
		end
	end

	if part1 then
		local attachment = part1:FindFirstChild(name)
		if attachment and attachment:IsA("Attachment") then
			return attachment, 1
		end
	end

	return nil, nil
end

-- Re-seats a joint on a pair of attachments: C0 is where the joint sits in Part0,
-- C1 where it sits in Part1, and an Attachment's CFrame is already the local
-- offset within its parent part. So assigning them directly makes the two
-- attachments coincide, which is how Roblox's own rigs are built.
local function repivotToAttachments(motor: Motor6D, config): boolean
	if not config.socket or not config.limb then
		return false
	end

	if not motor.Part0 or not motor.Part1 then
		return false
	end

	local socket, socketSide = resolveAttachment(motor, config.socket)
	local limb, limbSide = resolveAttachment(motor, config.limb)

	-- Both on the same side means the pair does not span the joint, and there is
	-- no sensible C0/C1 to derive from them.
	if not socket or not limb or socketSide == limbSide then
		local key = config.socket .. "/" .. config.limb
		if not warnedAttachments[key] then
			warnedAttachments[key] = true
			warn(
				("KingHajdhal: could not seat joint on '%s'/'%s' across %s and %s (found: %s, %s)"):format(
					config.socket,
					config.limb,
					motor.Part0.Name,
					motor.Part1.Name,
					socket and "socket" or "no socket",
					limb and "limb" or "no limb"
				)
			)
		end
		return false
	end

	if socketSide == 0 then
		motor.C0 = socket.CFrame
		motor.C1 = limb.CFrame
	else
		motor.C0 = limb.CFrame
		motor.C1 = socket.CFrame
	end

	return true
end

local warnedNoJoints = false

-- The Motor6Ds named in JOINTS, each with its config, seated as it says
local function collectJoints(model: Model)
	local joints = {}
	local found = {}

	for _, descendant in model:GetDescendants() do
		if not descendant:IsA("Motor6D") then
			continue
		end

		local parent = descendant.Parent
		local parentName = parent and parent.Name or "(no parent)"
		table.insert(found, parentName)

		local config = JOINTS[parentName]
		if config then
			-- Attachments win when the rig provides them; the top-face fallback
			-- only applies to joints without a named pair.
			local seated = repivotToAttachments(descendant, config)
			if not seated and REPIVOT_TO_LIMB_TOP then
				repivotToTop(descendant)
			end
			table.insert(joints, { motor = descendant, config = config })
		end
	end

	-- Say which parts hold Motor6Ds, so JOINTS can be keyed to match
	if #joints == 0 and not warnedNoJoints then
		warnedNoJoints = true
		warn(
			("KingHajdhal: no joints matched. Parts holding a Motor6D: %s"):format(
				#found > 0 and table.concat(found, ", ") or "(none)"
			)
		)
	end

	return joints
end

--[=[
	A leg through its stride, `u` of the way round since its foot landed: its
	swing, 1 reaching ahead to -1 trailing behind, and how far it is lifted, 0
	to 1.

	Planted, the foot stays where it came down and the leg sweeps back under the
	body at the pace the ground goes by. Lifted, it comes through on a curve that
	leaves the ground and lands at SWING_TANGENT of that same pace, so neither
	end of it hitches.
]=]
local function legCurve(u: number): (number, number)
	if u < STANCE_SHARE then
		return 1 - 2 * u / STANCE_SHARE, 0
	end

	-- Hermite, from behind (-1) to ahead (1), going backward at both ends
	local v = (u - STANCE_SHARE) / (1 - STANCE_SHARE)
	local pace = -2 / STANCE_SHARE * (1 - STANCE_SHARE) * SWING_TANGENT
	local v2 = v * v
	local v3 = v2 * v
	local swing = -(2 * v3 - 3 * v2 + 1)
		+ pace * (v3 - 2 * v2 + v)
		+ (3 * v2 - 2 * v3)
		+ pace * (v3 - v2)

	return swing, math.sin(math.pi * v)
end

-- How hard a landing is coming down, `x` of a step after the foot touched:
-- up at once, hardest at FOOTFALL_PEAK, then dying away
local function footfall(x: number): number
	local k = x / FOOTFALL_PEAK
	return k * math.exp(1 - k)
end

local function smootherstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * x * (x * (x * 6 - 15) + 10)
end

-- Every field a pose has (IDLE and the rest)
local POSE_FIELDS = { "pitch", "yaw", "dy", "arm", "splay", "head", "lead", "trail", "legSpread", "leadLift" }

-- Written by attackPose on each call, rather than a table made every frame
local attackOut = { roll = 0 }
for _, field in POSE_FIELDS do
	attackOut[field] = 0
end

-- `out` set `k` of the way from pose `from` to pose `to`
local function blendInto(out, from, to, k: number)
	for _, field in POSE_FIELDS do
		out[field] = from[field] + (to[field] - from[field]) * k
	end
	out.roll = 0
end

--[=[
	The attack `t` seconds into a swing lasting `cycle`, the server's blow
	landing at `hitAt`: a pose in the terms of IDLE and the rest, plus `roll`
	(the top tipped to its right) for the shudder.
]=]
local function attackPose(t: number, cycle: number, hitAt: number)
	local out = attackOut

	-- The animation: played faster when the swing is shorter than it, and
	-- placed so that its blow lands with the server's
	local length = math.min(ATTACK_ANIMATION, cycle)
	local pace = ATTACK_ANIMATION / length
	local start = math.max(hitAt - ATTACK_HIT_AT / pace, 0)
	local a = (t - start) * pace

	if a >= 0 and a < ATTACK_ANIMATION then
		if a < REAR_END then
			-- Rearing back, slowing into the top
			blendInto(out, IDLE, RAISED, smootherstep(a / REAR_END))
		elseif a < HANG_END then
			-- Held up there, still drawing back
			local k = (a - REAR_END) / (HANG_END - REAR_END)
			blendInto(out, RAISED, TOP, 1 - (1 - k) * (1 - k))
		elseif a < ATTACK_HIT_AT then
			-- Coming down, faster all the way
			local k = (a - HANG_END) / (ATTACK_HIT_AT - HANG_END)
			blendInto(out, TOP, SLAMMED, k * k * k)
		elseif a < HOLD_END then
			blendInto(out, SLAMMED, SLAMMED, 0)
		elseif a < RECOVER_END then
			-- Hauled back up, the leading foot lifted as it steps back
			local k = (a - HOLD_END) / (RECOVER_END - HOLD_END)
			blendInto(out, SLAMMED, IDLE, smootherstep(k))
			out.leadLift += STEP_BACK_LIFT * math.sin(math.pi * k)
		else
			blendInto(out, IDLE, IDLE, 0)
		end

		-- From the moment the blow lands: the shudder through the body, and the
		-- arms bouncing back up off the ground, thrown out wider
		if a >= ATTACK_HIT_AT then
			local since = (a - ATTACK_HIT_AT) / pace
			local fade = math.exp(-since / IMPACT_DECAY)
			local throw = fade * math.sin(math.pi * math.min(since / (2 * IMPACT_DECAY), 1))
			out.pitch += IMPACT_SHUDDER * fade * math.sin(2 * math.pi * IMPACT_SHUDDER_HZ * since)
			out.roll += IMPACT_SHUDDER * 0.6 * fade * math.sin(2 * math.pi * IMPACT_SHUDDER_HZ * 0.8 * since + 1)
			out.arm += IMPACT_REBOUND * throw
			out.splay += IMPACT_SPREAD * throw
		end

		return out
	end

	-- Stood idle, breathing: in and out over the wait, and still again by the
	-- time the next swing starts
	blendInto(out, IDLE, IDLE, 0)
	local wait = cycle - length
	if wait > 0.05 then
		local since = (t - start - length) % cycle
		local breaths = math.max(1, math.floor(wait / BREATH_TIME + 0.5))
		local breath = (1 - math.cos(2 * math.pi * breaths * since / wait)) / 2
		out.pitch += BREATH_PITCH * breath
		out.dy += BREATH_RISE * breath
		out.arm += BREATH_ARM * breath
	end

	return out
end

--[=[
	The walk -- the boss's own, in place of BaseRenderer's shamble -- applied to
	`pivot`, with the limbs posed through BaseRenderer's records of them (their
	gaitRotation).

	One stride is a step with each foot. Each leg spends the first half of its
	stride planted, sweeping back under the body, and the second coming through:
	lifted, arcing out past the planted one, reaching ahead for the next
	landing (legCurve).

	The body rides over the planted leg like a pendulum -- highest with it
	straight under, lowest as each foot lands -- which is what a stiff-legged
	giant does, and keeps the planted foot on the ground with nothing
	stretching. On top of that:

	  weight    carried across over each planted foot, the body leaning onto
	            that side
	  landing   each one drops the body onto the leg and shudders through it,
	            the arms flung out a little and the head nodding a moment after
	  twist     the shoulders turned against the stride, toward the arm in front
	  hunch     bent over its belly the whole time
	  arms      hanging heavy, swinging opposite the legs and dragging behind
	            them, splayed out by its bulk
	  head      held against the sway, so the eyes stay on where it is going

	The legs are given the body's turn back through their own joints, so they
	stay square under it wherever the hips go, leaned over just enough that the
	planted foot does not slide as the weight comes across.
]=]
function Npc2Renderer:_applyGait(pivot: CFrame, dt: number, step: Vector3, _cameraDistSq: number?): CFrame
	-- In with walking speed; out when it stops -- or stands to hit -- and while
	-- it climbs out of the ground
	local speed = if dt > 0 then Vector3.new(step.X, 0, step.Z).Magnitude / dt else 0
	local target = if self.spawnStart == false then math.clamp(speed / WALK_FULL_SPEED, 0, 1) else 0
	local weight = self.gaitWeight + (target - self.gaitWeight) * math.clamp(dt * WALK_FADE, 0, 1)
	if weight < 0.01 and target == 0 then
		weight = 0
	end

	-- The attack: in as it stops to hit, out as it walks off -- and never
	-- while it climbs out of the ground
	local attackTarget = if self._attacking and self.spawnStart == false then 1 else 0
	local attack = self._attackWeight + (attackTarget - self._attackWeight) * math.clamp(dt * ATTACK_FADE, 0, 1)
	if attack < 0.01 and attackTarget == 0 then
		attack = 0
	end

	if weight == 0 and attack == 0 then
		-- Stood still: every limb back as the rig has it
		if (self.gaitWeight ~= 0 or self._attackWeight ~= 0) and self.limbs then
			for _, limb in self.limbs do
				if limb.gaitRotation ~= CFrame.identity then
					limb.gaitRotation = CFrame.identity
					applyLimb(limb)
				end
			end
		end
		self.gaitWeight = 0
		self._attackWeight = 0
		return pivot
	end
	self.gaitWeight = weight
	self._attackWeight = attack

	-- Which way it faces, flat, with the rig's own turn taken out
	local forward = (pivot * CFrame.Angles(0, -self.yawOffset, 0)).LookVector
	forward = Vector3.new(forward.X, 0, forward.Z)
	if forward.Magnitude < 1e-3 then
		return pivot
	end
	forward = forward.Unit
	local up = Vector3.yAxis
	local right = forward:Cross(up)

	local legLength, hipsInPivot = self:_spawnHips()
	legLength = math.max(legLength, 1)

	-- Where in its stride it is, on the clock BaseRenderer keeps (walkCycle):
	-- 0 as the left foot lands, a half as the right does
	local cycle = (self.walkCycle or os.clock() * WALK_RATE) + (self._walkPhaseOffset or 0)
	local phase = 2 * math.pi * cycle
	local leftAt = cycle % 1
	local leftSwing, leftLift = legCurve(leftAt)
	local rightSwing, rightLift = legCurve((cycle + 0.5) % 1)
	leftSwing *= STRIDE_SWING * weight
	rightSwing *= STRIDE_SWING * weight

	-- Since the last foot landed, as a share of a step
	local sinceStep = (2 * cycle) % 1
	local thud = footfall(sinceStep) * weight

	-- A foot just came down: the ground shakes under whoever is near, from
	-- under its hips. Counted only while it walks, so the first steps after a
	-- stop are held back by STOMP_FROM rather than going off on a stale count.
	local underHips = pivot:PointToWorldSpace(hipsInPivot) - up * legLength
	local landing = math.floor(2 * cycle)
	if landing ~= self._lastLanding then
		if self._lastLanding and weight >= STOMP_FROM then
			stompShake.play(underHips, weight)
		end
		self._lastLanding = landing
	end
	-- Its sound, counted the same way STOMP_SOUND_LEAD ahead: the landing the
	-- stride will have reached by then, at the pace the clock is moving
	local pace = if dt > 0 and self._lastCycle then (cycle - self._lastCycle) / dt else 0
	self._lastCycle = cycle
	local heard = math.floor(2 * (cycle + STOMP_SOUND_LEAD * math.max(pace, 0)))
	if heard ~= self._lastHeard then
		if self._lastHeard and weight >= STOMP_FROM then
			zombieSounds.stomp(underHips)
		end
		self._lastHeard = heard
	end

	-- Up and down over whichever leg is planted, and a little further down as
	-- the weight comes onto it
	local planted = if leftAt < STANCE_SHARE then leftSwing else rightSwing
	local dy = legLength * (math.cos(planted) - 1 - FOOTFALL_DROP * thud)

	-- Across over the planted foot and leaning onto it: left while the left is
	-- down, right while the right is
	local across = -math.sin(phase) * weight
	local dx = legLength * SWAY * across
	local shudder = SHUDDER * weight * math.exp(-sinceStep / SHUDDER_DECAY) * math.sin(SHUDDER_RATE * sinceStep)
	local roll = SWAY_ROLL * across + shudder

	local pitch = HUNCH * weight + STEP_PITCH * thud
	local yaw = TWIST * weight * math.cos(phase - ARM_DRAG)

	-- The attack on top (attackPose). The walk's own lean is kept apart: the
	-- arms hang out of it and the head looks up out of it, where the attack's
	-- arms and head are posed with its lean already in mind.
	local pose = attackPose(self._attackTimer, self._attackCycleTime, self._attackWindupTime)
	local lead = self._attackLead
	local walkPitch, walkRoll = pitch, roll
	pitch += pose.pitch * attack
	roll += pose.roll * attack
	yaw -= pose.yaw * lead * attack

	-- The stance lowers the hips: they sit no higher than the planted legs,
	-- slanted, reach -- the leading foot counting only once it is down
	local spreadDown = math.cos(pose.legSpread)
	local leadDown = math.cos(pose.lead) * spreadDown
	local trailDown = math.cos(pose.trail) * spreadDown
	local leadPlanted = 1 - math.clamp(pose.leadLift / 0.3, 0, 1)
	local bearing = trailDown + (math.min(leadDown, trailDown) - trailDown) * leadPlanted
	dy += legLength * (pose.dy + bearing - 1) * attack

	-- All of it about the hips: roll tips the top toward its right, pitch
	-- forward, yaw round to its left
	local hips = pivot:PointToWorldSpace(hipsInPivot)
	local turn = CFrame.fromAxisAngle(up, yaw)
		* CFrame.fromAxisAngle(forward, roll)
		* CFrame.fromAxisAngle(up:Cross(forward), pitch)
	local body = CFrame.new(hips + up * dy + right * dx) * turn * CFrame.new(-hips)

	-- Each leg leaned over just enough that the planted foot stays put as the
	-- hips go across it
	local legLean = math.asin(math.clamp(dx / legLength, -1, 1))
	local fling = footfall((sinceStep - ARM_FLING_LAG) % 1)
	local nod = HEAD_NOD * footfall((sinceStep - HEAD_LAG) % 1) * weight

	for _, limb in self:_getLimbs() do
		-- The facing frame's up, and the axis the body pitches about, as this
		-- limb's body part sees them
		local limbUp = limb.right:Cross(limb.forward)
		local pitchAxis = limbUp:Cross(limb.forward)

		if limb.kind == "Leg" then
			local isLeft = limb.side < 0
			local walkLift = (if isLeft then leftLift else rightLift) * weight

			-- Walking, its stride; hitting, its stance -- the leading foot lifted,
			-- stomping down forward with the blow and stepping back after
			local leads = limb.side == lead
			local swing = (if isLeft then leftSwing else rightSwing)
				+ (if leads then pose.lead else pose.trail) * attack
			local raise = LEG_LIFT * walkLift + (if leads then ATTACK_LEG_LIFT * pose.leadLift * attack else 0)
			local outward = LEG_ARC * walkLift + pose.legSpread * attack

			-- The body's turn given back, then drawn up, leaned across with the
			-- weight and out to its side, and swung
			limb.gaitRotation = CFrame.fromAxisAngle(pitchAxis, -pitch)
				* CFrame.fromAxisAngle(limb.forward, -roll)
				* CFrame.fromAxisAngle(limbUp, -yaw)
				* CFrame.new(limbUp * (legLength * raise))
				* CFrame.fromAxisAngle(limb.forward, legLean - limb.side * outward)
				* CFrame.fromAxisAngle(limb.right, swing)
		elseif limb.kind == "Arm" then
			-- Walking, the right forward while the left leg is and the other way
			-- round; hitting, both together through the ground pound
			local swing = (ARM_HANG + ARM_SWING * limb.side * math.cos(phase - ARM_DRAG)) * weight
				+ pose.arm * attack
			local splay = (ARM_SPLAY + ARM_FLING * fling) * weight + pose.splay * attack

			limb.gaitRotation = CFrame.fromAxisAngle(pitchAxis, -walkPitch * ARM_LOOSE)
				* CFrame.fromAxisAngle(limb.forward, -walkRoll * ARM_LOOSE)
				* CFrame.fromAxisAngle(limb.right, swing)
				* CFrame.fromAxisAngle(limb.forward, -limb.side * splay)
		elseif limb.kind == "Head" then
			limb.gaitRotation = CFrame.fromAxisAngle(limbUp, -yaw * HEAD_STEADY)
				* CFrame.fromAxisAngle(limb.forward, -walkRoll * HEAD_STEADY)
				* CFrame.fromAxisAngle(pitchAxis, nod - walkPitch * HEAD_LIFT + pose.head * attack)
		else
			continue
		end

		applyLimb(limb)
	end

	return body * pivot
end

function Npc2Renderer:_setAttacking(attacking: boolean)
	if self._attacking == attacking then
		return
	end
	self._attacking = attacking

	-- From the top of a swing, as the server starts one: rearing back for the
	-- first blow. Stopping, the pose it was in fades out where it is.
	if attacking then
		self._attackTimer = 0
	end
end

-- Runs the swing on for as long as it is attacking, round and round on its
-- FireRate the way the server's Attack does
function Npc2Renderer:_stepAttack(dt: number)
	if not self._attacking then
		return
	end

	local timer = self._attackTimer + dt
	if timer >= self._attackCycleTime then
		timer %= self._attackCycleTime
		-- The other foot forward for the next blow
		self._attackLead = -self._attackLead
	end
	self._attackTimer = timer
end

function Npc2Renderer.new(model)
	local self = BaseRenderer.new(model)
	setmetatable(self, Npc2Renderer)

	self.model = model
	self.turnSpeed = 8
	self.lastHealth = 100
	self.yawOffset = MODEL_YAW_OFFSET

	-- Seated where the rig's author put the shoulders, before BaseRenderer
	-- records the joints the walk and the attack are posed through
	collectJoints(model)
	-- Where in its stride it starts, so two of it would not step together
	self._walkPhaseOffset = math.random()
	-- The stride's pace, for the walk clock BaseRenderer keeps (walkCycle)
	self.gaitRate = WALK_RATE

	-- Hitting, how far into the swing, and how much of the attack is showing
	-- over the walk (_applyGait)
	self._attacking = false
	self._attackTimer = 0
	self._attackWeight = 0
	-- The leg that steps into the blow, -1 left or 1 right, the other each time
	self._attackLead = if math.random() < 0.5 then -1 else 1
	-- Replaced in OnSpawn once the server's FireRate for this NPC arrives
	self:_setFireRate(ATTACK_CYCLE_FALLBACK)

	return self
end

--[=[
	Times the swing against this NPC's own fire rate, so the strike lands on the
	tick the server damages on at any cadence. The wind-up is a share of the
	interval rather than fixed -- a fixed one longer than the interval would
	never play out, and the arm would sit raised and never come down.
]=]
function Npc2Renderer:_setFireRate(fireRate: number)
	self._attackCycleTime = fireRate
	self._attackWindupTime = fireRate * EnemyCombatConfig.WindupShare
end

function Npc2Renderer:OnCustomDataChanged(newData)
	local newHealth = newData.health
	local oldHealth = self.lastHealth

	if oldHealth == nil then
		self.lastHealth = newHealth
		return
	end

	-- The server sends each hit's real damage. Worked out from health instead,
	-- a killing blow showed only what health was left, and the first hit on a
	-- zombie with more than 100 health showed nothing at all.
	local damage = if type(newData.lastDamage) == "number" then newData.lastDamage else oldHealth - newHealth

	if damage and damage > 0 then
		task.spawn(RenderDamage, self.model, damage)
		DamageHighlight.Apply(self.model)
		self:Flinch(newData.lastDamageSource)
	end

	self.lastHealth = newHealth
end

function Npc2Renderer:OnSpawn(initialPosition, entityData)
	BaseRenderer.OnSpawn(self, initialPosition, entityData)

	if entityData and entityData.health ~= nil then
		self.lastHealth = entityData.health
	end

	if entityData and entityData.fireRate then
		self:_setFireRate(entityData.fireRate)
	end
end

function Npc2Renderer:OnMove(oldPos, newPos, dt, entityData)
	-- The swing moved on first, so this pose is where it is now
	self:_stepAttack(dt)

	-- BaseRenderer hands back the part and CFrame for NPCSystem's BulkMoveTo
	-- batch rather than moving anything itself, so they have to be forwarded on.
	-- The walk and the attack are in there: BaseRenderer calls _applyGait above.
	return BaseRenderer.OnMove(self, oldPos, newPos, dt, entityData)
end

function Npc2Renderer:OnStateChanged(newState, entityData)
	-- Stood its ground to hit: the walk fades out by itself as it stops
	-- (_applyGait), and the arms take up the attack
	self:_setAttacking(newState == "Attack")
end

function Npc2Renderer:OnTargetUpdated(target, entityData) end

function Npc2Renderer:OnDespawn()
	self._attacking = false
	BaseRenderer.OnDespawn(self)
end

return Npc2Renderer
