--!nonstrict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiler = shared("Profiler")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local DamageHighlight = shared("DamageHighlight")
local StatsIndicator = shared("StatsIndicator")
local RenderDamage = shared("RenderDamage")
local BaseRenderer = shared("BaseRenderer")
local Spr = shared("Spr")
-- Its limbs' springs as much slower as the world is when they are set off
local worldClock = shared("worldClock")
local EnemyCombatConfig = shared("EnemyCombatConfig")

local Npc2Renderer = {}
Npc2Renderer.__index = Npc2Renderer
setmetatable(Npc2Renderer, BaseRenderer)

-- Rotation tuning
local MIN_MOVE_DIR = 0.01 -- ignore tiny moves

-- The rig's forward axis is 90 degrees off its LookVector, so every orientation
-- BaseRenderer builds gets corrected by this.
local MODEL_YAW_OFFSET = math.rad(-90)

-- Used to settle the limbs back to rest when the walk stops -- a one-shot, so a
-- spring is still the right tool. The walk itself no longer uses them.
local LEG_SPRING = { damping = 0.8, frequency = 2.4 }
local ARM_SPRING = { damping = 0.6, frequency = 1.1 }

-- Walk cycle. Rather than an animation asset, each limb's Motor6D Transform is
-- driven from a shared Heartbeat: the swing angle is a sine of the clock, so the
-- pose is closed-form and there is no per-joint state to step.
--
-- Keyed by the name of the part the Motor6D sits in, not the motor's own name:
-- every joint on this rig is just called "Motor6D".
--
-- `lead` says which extreme a limb sits at on the first half of the cycle, so
-- the legs oppose each other and each arm opposes the leg on its own side.
-- `socket`/`limb` name a pair of attachments -- one on the joint's Part0, one on
-- its Part1. When both are present the joint is re-seated on them, which puts
-- the pivot exactly where the rig author placed the attachment. Limbs without a
-- pair keep whatever C0/C1 the rig shipped with.
--
-- `rate` multiplies the body-wide cadence for that limb. The arms run at half
-- the legs' rate, so they take two strides to complete one swing -- a heavier,
-- lumbering read than limbs all moving in lockstep.
-- In step with the legs, each arm opposite its leg -- a walk. Faster than the
-- legs, the arms pump like a run.
local ARM_RATE = 1

local WALK_MOTORS = {
	["Left Leg"] = {
		min = math.rad(-26),
		max = math.rad(26),
		lead = true,
		rate = 1,
		spring = LEG_SPRING,
	},
	["Right Leg"] = {
		min = math.rad(-26),
		max = math.rad(26),
		lead = false,
		rate = 1,
		spring = LEG_SPRING,
	},
	-- Swung the opposite way to Blime's. This rig's shoulder joints are built
	-- facing the other direction, so Blime's negative range put the arms behind
	-- the body for the whole cycle rather than in front of it.
	["Left Arm"] = {
		min = math.rad(60),
		max = math.rad(90),
		lead = false,
		rate = ARM_RATE,
		spring = ARM_SPRING,
		socket = "LeftCollarAttachment",
		limb = "LeftShoulderAttachment",
	},
	["Right Arm"] = {
		min = math.rad(60),
		max = math.rad(90),
		lead = true,
		rate = ARM_RATE,
		spring = ARM_SPRING,
		socket = "RightCollarAttachment",
		limb = "RightShoulderAttachment",
	},
}

-- Which joint-space axis a limb swings about. This rig's joints swing forward
-- and back about their local Z.
local SWING_AXIS = Vector3.zAxis

-- R6 joints already pivot at the shoulder and hip, so no re-pivot is needed.
-- Turn this on for a rig whose joints sit at the middle of the limb.
local REPIVOT_TO_LIMB_TOP = false

-- One cadence for the whole body, in full strides per second. 0.7 is a stride
-- every ~1.4s.
-- Bulibasha moves at 5 against the regular zombies' 6: a slightly slower step and a
-- slightly shorter one (legs ±26), together covering that much less ground
local WALK_RATE = 0.69

-- Attack pose. The left arm holds a guard, while the right winds up high and
-- then drops fast into the strike, over and over while the NPC is attacking.
--
-- Swing signs reversed against Blime's, the same as the walk above: on this rig
-- Blime's angles wound the arms up behind the body. The twist is about a
-- different axis and keeps Blime's sign.
local ATTACK_LEFT_SWING = math.rad(50)
local ATTACK_LEFT_TWIST = math.rad(-15) -- the "bit" of twist on the guard arm
local ATTACK_RIGHT_RAISED = math.rad(150)
local ATTACK_RIGHT_STRIKE = math.rad(50)

-- Swing to swing is the NPC's own FireRate, sent with its spawn and picked up
-- in OnSpawn, with the wind-up a fixed share of it -- so the strike lands on the
-- tick the server deals the damage however this enemy is tuned. Both used to be
-- constants here, matched by hand to numbers in ServerStorage.
local ATTACK_CYCLE_FALLBACK = EnemyCombatConfig.DefaultFireRate

-- The raise is lazy, the strike is hard and critically damped so it does not
-- bounce back up past the target.
local ATTACK_RAISE_SPRING = { damping = 0.7, frequency = 2.2 }
local ATTACK_STRIKE_SPRING = { damping = 1, frequency = 9 }

-- (kept in case you use it later)
local function getClosestCharacter(pos)
	local closestChar = nil
	local closestDist = math.huge

	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		if char and char.PrimaryPart then
			local d = (char.PrimaryPart.Position - pos).Magnitude
			if d < closestDist then
				closestDist = d
				closestChar = char
			end
		end
	end

	return closestChar, closestDist
end

-- Always face 180° opposite of movement direction whenever position updates
function Npc2Renderer:_FaceOppositeOfMove(oldPos, newPos, dt)
	local model = self.model
	if not model then
		return
	end

	local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart", true)
	if not root then
		return
	end

	local moveDir = newPos - oldPos
	moveDir = Vector3.new(moveDir.X, 0, moveDir.Z)

	if moveDir.Magnitude < MIN_MOVE_DIR then
		return
	end

	local oppositeDir = -moveDir.Unit
	local targetCFrame = CFrame.lookAt(root.Position, root.Position + oppositeDir)

	local turnSpeed = self.turnSpeed or 8
	local alpha = math.clamp(turnSpeed * dt, 0, 1)

	root.CFrame = root.CFrame:Lerp(targetCFrame, alpha)
end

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

-- Re-seats a joint on a pair of attachments: C0 is where the joint sits in Part0,
-- C1 where it sits in Part1, and an Attachment's CFrame is already the local
-- offset within its parent part. So assigning them directly makes the two
-- attachments coincide, which is how Roblox's own rigs are built.
--
-- Unlike repivotToTop this can move Part1, since the arm is snapped so its
-- attachment meets the torso's socket.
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
				("Blime: could not seat joint on '%s'/'%s' across %s and %s (found: %s, %s)"):format(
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

local warnedNoMotors = false

-- Collects the Motor6Ds named in WALK_MOTORS, paired with their swing config.
local function collectWalkMotors(model: Model)
	local motors = {}
	local byPart = {}
	local found = {}

	for _, descendant in model:GetDescendants() do
		if not descendant:IsA("Motor6D") then
			continue
		end

		local parent = descendant.Parent
		local parentName = parent and parent.Name or "(no parent)"
		table.insert(found, parentName)

		local config = WALK_MOTORS[parentName]
		if config then
			-- Attachments win when the rig provides them; the top-face fallback
			-- only applies to joints without a named pair.
			local seated = repivotToAttachments(descendant, config)
			if not seated and REPIVOT_TO_LIMB_TOP then
				repivotToTop(descendant)
			end
			table.insert(motors, { motor = descendant, config = config })
			byPart[parentName] = descendant
		end
	end

	-- Nothing to animate is silent otherwise: the walk simply never plays. Say
	-- which parts hold Motor6Ds so WALK_MOTORS can be keyed to match.
	if #motors == 0 and not warnedNoMotors then
		warnedNoMotors = true
		warn(
			("Blime: no walk motors matched. Parts holding a Motor6D: %s"):format(
				#found > 0 and table.concat(found, ", ") or "(none)"
			)
		)
	end

	return motors, byPart
end

-- Rotation quaternion about `axis`, handed straight to CFrame's quaternion
-- constructor. The axis must already be unit length.
local function quatCFrame(axis: Vector3, angle: number): CFrame
	local half = angle * 0.5
	local s = math.sin(half)
	return CFrame.new(0, 0, 0, axis.X * s, axis.Y * s, axis.Z * s, math.cos(half))
end

-- The pose for a limb depends only on where it is in the cycle, so every
-- possible pose can be built once at load and looked up thereafter. Without this
-- each NPC recomputed a sine and constructed a CFrame per joint per frame --
-- 1200 of each at 300 NPCs, every frame, all of it repeating the same handful of
-- values. Quantising the phase into buckets makes that a table index instead.
--
-- 24 buckets is 15 degrees of cycle per step; the limbs move far less than their
-- own width between adjacent buckets, so the quantisation is not visible.
local PHASE_BUCKETS = 24

local poseCache = {}

for _, config in WALK_MOTORS do
	local poses = table.create(PHASE_BUCKETS)

	local mid = (config.min + config.max) * 0.5
	local amplitude = (config.max - config.min) * 0.5
	local offset = if config.lead then 0 else math.pi

	for bucket = 0, PHASE_BUCKETS - 1 do
		local phase = (bucket / PHASE_BUCKETS) * math.pi * 2
		poses[bucket] = quatCFrame(SWING_AXIS, mid + amplitude * math.sin(phase + offset))
	end

	poseCache[config] = poses
end

-- Every walking NPC is driven from one Heartbeat rather than a spring per joint.
-- The pose is a closed-form function of the clock, so there is no per-NPC state
-- to step -- just a phase offset so the crowd does not march in lockstep.
local activeWalkers = {}
local walkConnection: RBXScriptConnection? = nil

-- Beyond this the limbs are not worth animating: four Motor6D writes per NPC
-- per frame for something too far away to read.
local WALK_LOD_DISTANCE = 140

-- The walk does not need a pose every frame. A stride takes well over a second,
-- so a limb only moves a few degrees between updates, and the Motor6D writes are
-- what the animation actually costs now that the poses themselves are
-- precomputed.
--
-- Two rates by distance: full quality up close, half that once an NPC is far
-- enough away that the difference cannot be read.
local WALK_NEAR_INTERVAL = 1 / 30
local WALK_FAR_INTERVAL = 1 / 15
local WALK_NEAR_DISTANCE = 70

-- Tracked separately, so the far group is not held back by a near-group update
-- having just run (or vice versa)
local lastNearStep = 0
local lastFarStep = 0

local function stepWalkers()
	local now = os.clock()

	local doNear = now - lastNearStep >= WALK_NEAR_INTERVAL
	local doFar = now - lastFarStep >= WALK_FAR_INTERVAL

	-- Neither group is due yet: nothing to walk the list for
	if not doNear and not doFar then
		return
	end

	if doNear then
		lastNearStep = now
	end
	if doFar then
		lastFarStep = now
	end

	local camera = workspace.CurrentCamera
	local cameraPos = if camera then camera.CFrame.Position else nil

	local nearSq = WALK_NEAR_DISTANCE * WALK_NEAR_DISTANCE
	local cutoffSq = WALK_LOD_DISTANCE * WALK_LOD_DISTANCE

	for renderer in activeWalkers do
		local pos = renderer.lastPosition

		if cameraPos and pos then
			local dx = pos.X - cameraPos.X
			local dy = pos.Y - cameraPos.Y
			local dz = pos.Z - cameraPos.Z
			local distSq = dx * dx + dy * dy + dz * dz

			-- Too far to animate at all
			if distSq > cutoffSq then
				continue
			end

			-- Otherwise only pose it if its own group is due this pass
			if distSq > nearSq then
				if not doFar then
					continue
				end
			elseif not doNear then
				continue
			end
		elseif not doNear then
			-- No camera or no known position yet: treat it as near
			continue
		end

		renderer:_updateWalkPose(now)
	end
end

local function addWalker(renderer)
	activeWalkers[renderer] = true

	if not walkConnection then
		walkConnection = RunService.Heartbeat:Connect(Profiler.wrap("NPC.Walk Bulibasha", stepWalkers))
	end
end

local function removeWalker(renderer)
	activeWalkers[renderer] = nil

	-- Drop the connection once nothing is walking, so an idle night costs nothing
	if walkConnection and next(activeWalkers) == nil then
		walkConnection:Disconnect()
		walkConnection = nil
	end
end

-- Poses every limb for this instant. Each limb sweeps between its min and max
-- on a sine, with trailing limbs half a cycle out of phase with leading ones.
function Npc2Renderer:_updateWalkPose(now: number)
	-- Nothing while it climbs out of the ground, easing in as the spawn hands
	-- the limbs back
	local limbWeight = self:SpawnLimbWeight()

	-- How far through its stride it is: advanced by the distance actually
	-- walked (BaseRenderer.walkCycle), so the feet keep pace with the body
	-- rather than sliding. The clock only until it has first moved.
	local elapsed = (self.walkCycle or now * WALK_RATE) + self._walkPhaseOffset

	for _, entry in self.walkMotors do
		local config = entry.config

		-- Cycle position as a 0-1 fraction, then which bucket that falls in. The
		-- rate is applied before the wrap, not after -- scaling a wrapped value
		-- would make the limb jump every time the cycle rolled over.
		local cycle = (elapsed * config.rate) % 1
		local bucket = math.floor(cycle * PHASE_BUCKETS)

		-- Guard the edge: a cycle of exactly 1 would index one past the end
		if bucket >= PHASE_BUCKETS then
			bucket = PHASE_BUCKETS - 1
		end

		local pose = poseCache[config][bucket]
		entry.motor.Transform = if limbWeight < 1 then CFrame.identity:Lerp(pose, limbWeight) else pose
	end
end

-- Springs the limbs back to their rest pose and leaves them there.
function Npc2Renderer:_restWalkPose()
	for _, entry in self.walkMotors do
		local spring = entry.config.spring
		Spr.target(entry.motor, spring.damping, spring.frequency * worldClock.scale(), {
			Transform = CFrame.identity,
		})
	end
end

function Npc2Renderer:_setWalking(walking: boolean)
	if self._walking == walking then
		return
	end

	self._walking = walking

	if walking then
		-- Spr and the walk loop both write Transform. Any spring still running
		-- from the rest pose or an attack would fight the loop for the property
		-- and never settle, so hand ownership over cleanly.
		for _, entry in self.walkMotors do
			Spr.stop(entry.motor)
		end
		addWalker(self)
	else
		removeWalker(self)
		self:_restWalkPose()
	end
end

-- Left arm holds its guard for the whole attack; only the right arm cycles.
function Npc2Renderer:_applyAttackGuard()
	local left = self.motorsByPart["Left Arm"]
	if not left then
		return
	end

	Spr.target(left, ATTACK_RAISE_SPRING.damping, ATTACK_RAISE_SPRING.frequency * worldClock.scale(), {
		Transform = CFrame.Angles(ATTACK_LEFT_TWIST, 0, ATTACK_LEFT_SWING),
	})
end

-- `raised` winds the right arm up high on the slow spring; otherwise it drops to
-- the strike angle on the fast one.
function Npc2Renderer:_applyAttackSwing(raised: boolean)
	local right = self.motorsByPart["Right Arm"]
	if not right then
		return
	end

	local spring = if raised then ATTACK_RAISE_SPRING else ATTACK_STRIKE_SPRING
	local angle = if raised then ATTACK_RIGHT_RAISED else ATTACK_RIGHT_STRIKE

	Spr.target(right, spring.damping, spring.frequency * worldClock.scale(), {
		Transform = CFrame.Angles(0, 0, angle),
	})
end

function Npc2Renderer:_setAttacking(attacking: boolean)
	if self._attacking == attacking then
		return
	end

	self._attacking = attacking
	self._attackTimer = 0
	self._attackRaised = true

	if attacking then
		self:_applyAttackGuard()
		self:_applyAttackSwing(true)
	else
		self:_restWalkPose()
	end
end

-- Runs the raise/strike cycle for as long as the NPC is attacking.
function Npc2Renderer:_stepAttack(dt: number)
	if not self._attacking then
		return
	end

	self._attackTimer += dt

	if self._attackRaised then
		-- Held at the top: drop into the strike once the windup has elapsed
		if self._attackTimer >= self._attackWindupTime then
			self._attackRaised = false
			self:_applyAttackSwing(false)
		end
	elseif self._attackTimer >= self._attackCycleTime then
		-- Swing finished: reset the timer and wind up again
		self._attackTimer -= self._attackCycleTime
		self._attackRaised = true
		self:_applyAttackSwing(true)
	end
end

function Npc2Renderer.new(model)
	local self = BaseRenderer.new(model)
	setmetatable(self, Npc2Renderer)

	self.model = model
	self.turnSpeed = 8
	self.lastHealth = 100
	self.yawOffset = MODEL_YAW_OFFSET

	self.walkMotors, self.motorsByPart = collectWalkMotors(model)
	self._walking = false
	-- Randomised so 500 zombies do not stride in perfect unison
	self._walkPhaseOffset = math.random()
	-- The stride, for the body's gait in BaseRenderer to keep step with
	self.gaitRate = WALK_RATE

	self._attacking = false
	self._attackTimer = 0
	self._attackRaised = true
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
	-- BaseRenderer hands back the part and CFrame for NPCSystem's BulkMoveTo
	-- batch rather than moving anything itself, so they have to be forwarded on.
	local part, cframe = BaseRenderer.OnMove(self, oldPos, newPos, dt, entityData)

	self:_stepAttack(dt)

	-- Always rotate 180° opposite of movement direction on every position update
	--self:_FaceOppositeOfMove(oldPos, newPos, dt)

	return part, cframe
end

--[=[
	Bulibasha is the Venomous enemy: it bursts when it is killed. The server
	deals the blast's damage; this is how it looks -- swelling, popping and
	splashing the ground with slime (slimeBurst) -- where the model actually
	stands, which only the client knows. Marked here as the Death state comes
	in, and burst as the body is let go of (OnDespawn), in place of the ordinary
	death animation. What is heard is its own death (BulibashaDeath,
	zombieSounds).
]=]
function Npc2Renderer:_explodeOnDeath()
	self._exploded = true
end

function Npc2Renderer:OnStateChanged(newState, entityData)
	if newState == "Idle" or newState == "Death" then
		self:_setAttacking(false)
		self:_setWalking(false)

		if newState == "Death" then
			self:_explodeOnDeath()
		end
	elseif newState == "Chase" then
		self:_setAttacking(false)
		self:_setWalking(true)
	elseif newState == "Attack" then
		-- Attackers hold their ground, so the legs should not keep striding.
		-- _setWalking springs every limb back to rest, so the attack pose has to
		-- be applied after it or the arms would be pulled to identity instead.
		self:_setWalking(false)
		self:_setAttacking(true)
	end
end

function Npc2Renderer:OnTargetUpdated(target, entityData) end

function Npc2Renderer:OnDespawn()
	-- Burst already, the body with it: the removal that follows a death has
	-- nothing left to do
	if self._burst then
		return
	end

	self._attacking = false
	removeWalker(self)

	-- Drop the springs before the model is destroyed, otherwise Spr keeps
	-- stepping motors that no longer exist.
	for _, entry in self.walkMotors do
		Spr.stop(entry.motor)
	end
	table.clear(self.walkMotors)

	-- Killed: it bursts rather than going down, and the burst takes the body,
	-- as RenderDestroy would have -- on the ground it was standing on
	local model = self.model
	if self._exploded and self.killed and model and model.Parent then
		self._burst = true
		self.destroyed = true
		self.model = nil
		local ok, err = pcall(shared("slimeBurst").play, model, self.currentY)
		if not ok then
			warn("Bulibasha: burst failed to play -- " .. tostring(err))
			model:Destroy()
		end
		return
	end

	BaseRenderer.OnDespawn(self)
end

return Npc2Renderer
