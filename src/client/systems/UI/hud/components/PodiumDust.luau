--!nonstrict

--[=[
	Dust and smoke round the feet of the character on the shop's podium, in
	three layers:

	  - a soft smoke rolling up round the legs the whole time a shop is open,
	    with more of it stirred up while the podium turns
	  - a few fireflies hovering round the legs: the lobby's own Licurici
	    effect, its emitters copied here and calmed down to fit
	  - dust kicked off round the feet while the podium turns, thrown out the
	    way it spins: more and faster the faster it goes, none at rest

	Welded to the podium, so it turns with it: the kicked dust leaves from
	points riding round with the feet, along the way they move.
]=]

local PodiumDust = {}
PodiumDust.__index = PodiumDust

-- The smoke: stylized puffs from the Wind/Smoke OS pack, each a 4 x 4 flipbook
-- played once over a particle's life (a puff that billows and breaks up).
-- Solid textures, unlike Roblox's own faint smoke_main they replace, so the
-- layers are kept well see-through. The rolling smoke is its "Stylized
-- Smoke33 fading", the kicked dust its "Style Smoke 25".
local SMOKE_TEXTURE = "rbxassetid://11827618350"
local KICK_TEXTURE = "rbxassetid://98047670375459"
local FLIPBOOK = Enum.ParticleFlipbookLayout.Grid4x4

-- Studs across the patch round the feet the smoke rises from, and how far
-- above the podium's top it sits: smoke cut off by the floor reads as a hard
-- line, so it starts a little clear of it
local FEET_SPREAD = 3
local LIFT = 0.45

-- How tall the space round the legs the fireflies hover in is, from the
-- podium's top, in studs. Licurici's own fly across the whole map, at 2 studs
-- a second for up to 10 seconds; here they drift slowly and go out sooner,
-- so they stay round the legs.
local FIREFLY_HEIGHT = 2.6
local FIREFLY_SPEED = NumberRange.new(0.15, 0.4)
local FIREFLY_LIFETIME = NumberRange.new(3, 5)
-- Their colour here, in place of Licurici's yellows, and how much fainter they
-- are than Licurici's at every point of their blink: this share of the way
-- from how see-through they are to fully
local FIREFLY_COLOR = Color3.new(1, 1, 1)
-- Which of Licurici's emitters the fireflies are copied from ("1" or "2")
local FIREFLY_EMITTER = "1"
local FIREFLY_FADE = 0.35

-- The kicked dust: from this many points this far out from the middle of the
-- feet and this high off the podium, thrown along the way the feet move round,
-- with a little of it out (KICK_OUT) and up (KICK_UP) for every stud along
local KICK_POINTS = 6
local KICK_RADIUS = 1.1
local KICK_HEIGHT = 0.15
local KICK_OUT = 0.35
local KICK_UP = 0.45

-- How each layer answers the spin, by the turns a second it goes round:
-- particles a second at rest, added for every turn a second, and the most
local SMOKE_RATE, SMOKE_PER_TURN, SMOKE_MAX = 4, 8, 24
-- The smoke standing still is fainter than that: SMOKE_REST a second, rising
-- to SMOKE_RATE by the time the podium turns at SMOKE_WAKE turns a second --
-- so a turning podium smokes exactly as before
local SMOKE_REST = 1
local SMOKE_WAKE = 0.25
-- The fireflies' figures are all of them together, shared out between
-- Licurici's emitters as Licurici shares its own
local MOTE_RATE, MOTE_PER_TURN, MOTE_MAX = 1.5, 1.5, 5
local KICK_PER_TURN, KICK_MAX = 10, 16
-- The kicked dust leaves at this share of the speed the feet move round, in
-- studs a second, up to KICK_SPEED_MAX
local KICK_SPEED_SHARE = 0.9
local KICK_SPEED_MAX = 12

-- Put out at once as a shop opens, so the smoke is already there rather than
-- building up from nothing -- kept faint, like the smoke standing still
local PREWARM_SMOKE = 1
local PREWARM_MOTES = 3

-- Seconds it takes to fade out entirely, or back in (SetHidden)
local HIDE_TIME = 0.3

local function keypoint(time: number, value: number, envelope: number?)
	return NumberSequenceKeypoint.new(time, value, envelope or 0)
end

local function emitter(parent: Instance, properties): ParticleEmitter
	local particles = Instance.new("ParticleEmitter")
	particles.Enabled = false
	for name, value in properties do
		particles[name] = value
	end
	particles.Parent = parent
	return particles
end

-- Where a kick point at `angle` round the feet sits, facing the way it throws
-- its dust as the podium turns `way` about its upright axis (1 anticlockwise
-- seen from above, -1 the other): the emitter throws along the attachment's up
local function kickCFrame(angle: number, way: number): CFrame
	local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
	local along = Vector3.new(math.sin(angle), 0, -math.cos(angle)) * way
	local throw = (along + out * KICK_OUT + Vector3.yAxis * KICK_UP).Unit
	local right = throw:Cross(Vector3.yAxis).Unit
	local position = out * KICK_RADIUS + Vector3.new(0, KICK_HEIGHT - LIFT, 0)
	return CFrame.fromMatrix(position, right, throw)
end

--[=[
	The dust round the feet standing at `feet` (the middle of the podium's
	top), welded to `podium` so it turns with it, with the fireflies copied
	from `fireflies` (the Licurici effect) when there is one. Off until
	SetActive.
]=]
function PodiumDust.new(podium: BasePart, feet: Vector3, fireflies: Instance?)
	local self = setmetatable({}, PodiumDust)

	-- An invisible slab just over the podium's top, round the feet, upright
	local slab = Instance.new("Part")
	slab.Name = "PodiumDust"
	slab.Size = Vector3.new(FEET_SPREAD, 0.3, FEET_SPREAD)
	slab.CFrame = CFrame.new(feet + Vector3.new(0, LIFT, 0))
	slab.Transparency = 1
	slab.CanCollide = false
	slab.CanQuery = false
	slab.CanTouch = false
	slab.CastShadow = false
	slab.Massless = true
	slab.Parent = podium.Parent
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = podium
	weld.Part1 = slab
	weld.Parent = slab
	self._slab = slab

	self._smoke = emitter(slab, {
		Texture = SMOKE_TEXTURE,
		FlipbookLayout = FLIPBOOK,
		FlipbookMode = Enum.ParticleFlipbookMode.OneShot,
		EmissionDirection = Enum.NormalId.Top,
		Speed = NumberRange.new(0.3, 0.9),
		SpreadAngle = Vector2.new(40, 40),
		-- Short-lived, so it clears rather than hanging round the podium; light sand, so the night doesn't turn
		-- it into dark blobs
		Lifetime = NumberRange.new(1.2, 1.8),
		Drag = 1.2,
		Acceleration = Vector3.new(0, 0.25, 0),
		Size = NumberSequence.new({ keypoint(0, 0.8, 0.2), keypoint(0.4, 1.8, 0.3), keypoint(1, 2.4, 0.4) }),
		Transparency = NumberSequence.new({ keypoint(0, 1), keypoint(0.2, 0.62), keypoint(0.6, 0.78), keypoint(1, 1) }),
		Color = ColorSequence.new(Color3.fromRGB(228, 212, 190), Color3.fromRGB(194, 178, 158)),
		LightInfluence = 0.25,
		LightEmission = 0.1,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-20, 20),
		ZOffset = 0.4,
		Rate = SMOKE_REST,
	})

	-- The fireflies: Licurici's emitters as they are -- texture, colour,
	-- blinking, size -- in a space round the legs, only their movement and
	-- numbers brought down to it
	self._motes = {}
	local emitters = {}
	for _, source in if fireflies then fireflies:GetDescendants() else {} do
		if source:IsA("ParticleEmitter") then
			table.insert(emitters, source)
		end
	end
	-- Only one of them: the one named FIREFLY_EMITTER, or the first there is
	table.sort(emitters, function(a, b)
		return (a.Name == FIREFLY_EMITTER) and not (b.Name == FIREFLY_EMITTER)
	end)
	emitters = { emitters[1] }
	if #emitters > 0 then
		local swarm = Instance.new("Part")
		swarm.Name = "PodiumFireflies"
		swarm.Size = Vector3.new(FEET_SPREAD, FIREFLY_HEIGHT, FEET_SPREAD)
		swarm.CFrame = CFrame.new(feet + Vector3.new(0, FIREFLY_HEIGHT / 2, 0))
		swarm.Transparency = 1
		swarm.CanCollide = false
		swarm.CanQuery = false
		swarm.CanTouch = false
		swarm.CastShadow = false
		swarm.Massless = true
		swarm.Parent = slab
		local hold = Instance.new("WeldConstraint")
		hold.Part0 = slab
		hold.Part1 = swarm
		hold.Parent = swarm

		local total = 0
		for _, source in emitters do
			total += source.Rate
		end
		for _, source in emitters do
			local firefly = source:Clone()
			firefly.Enabled = false
			firefly.Speed = FIREFLY_SPEED
			firefly.Lifetime = FIREFLY_LIFETIME
			firefly.LockedToPart = false
			firefly.Color = ColorSequence.new(FIREFLY_COLOR)
			-- The same blink, every point of it fainter
			local blink = {}
			for _, point in source.Transparency.Keypoints do
				local value = point.Value + (1 - point.Value) * FIREFLY_FADE
				table.insert(blink, NumberSequenceKeypoint.new(point.Time, value, math.min(point.Envelope, 1 - value)))
			end
			firefly.Transparency = NumberSequence.new(blink)
			firefly.Parent = swarm
			table.insert(self._motes, {
				emitter = firefly,
				share = if total > 0 then source.Rate / total else 1 / #emitters,
			})
		end
	end

	self._kick = {}
	for index = 1, KICK_POINTS do
		local attachment = Instance.new("Attachment")
		attachment.Name = "Kick"
		attachment.Parent = slab
		local dust = emitter(attachment, {
			Texture = KICK_TEXTURE,
			FlipbookLayout = FLIPBOOK,
			FlipbookMode = Enum.ParticleFlipbookMode.OneShot,
			EmissionDirection = Enum.NormalId.Top,
			SpreadAngle = Vector2.new(18, 18),
			Lifetime = NumberRange.new(0.5, 0.8),
			Drag = 3.5,
			Acceleration = Vector3.new(0, 0.5, 0),
			Size = NumberSequence.new({ keypoint(0, 0.4, 0.1), keypoint(0.3, 1.1, 0.25), keypoint(1, 1.8, 0.35) }),
			Transparency = NumberSequence.new({ keypoint(0, 1), keypoint(0.12, 0.38), keypoint(0.55, 0.62), keypoint(1, 1) }),
			Color = ColorSequence.new(Color3.fromRGB(222, 198, 160), Color3.fromRGB(186, 164, 132)),
			LightInfluence = 0.3,
			LightEmission = 0.08,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-60, 60),
			ZOffset = 0.3,
			Rate = 0,
		})
		table.insert(self._kick, {
			attachment = attachment,
			angle = (index - 1) / KICK_POINTS * math.pi * 2,
			emitter = dust,
		})
	end
	-- Which way the kick points throw right now: 1, -1, or 0 before the first
	-- spin
	self._kickWay = 0
	self._active = false

	-- Hidden (SetHidden): how far faded out it is, 0 to 1, and toward which.
	-- Every emitter's own see-through curve, kept to fade from.
	self._fade = 0
	self._hidden = false
	self._emitters = { self._smoke }
	for _, mote in self._motes do
		table.insert(self._emitters, mote.emitter)
	end
	for _, point in self._kick do
		table.insert(self._emitters, point.emitter)
	end
	self._seeThrough = {}
	for _, particles in self._emitters do
		self._seeThrough[particles] = particles.Transparency
	end

	return self
end

-- Every emitter putting out while a shop is open and it is not hidden
function PodiumDust:_applyEnabled()
	local on = self._active and not self._hidden
	for _, particles in self._emitters do
		particles.Enabled = on
	end
end

--[=[
	On while a shop is open, off when it closes -- what is already out is left
	to finish rather than cut off.
]=]
function PodiumDust:SetActive(active: boolean)
	if active == self._active then
		return
	end
	self._active = active
	self:_applyEnabled()
	if active and not self._hidden then
		self._smoke:Emit(PREWARM_SMOKE)
		for _, mote in self._motes do
			mote.emitter:Emit(math.max(math.round(PREWARM_MOTES * mote.share), 1))
		end
	end
end

--[=[
	Hidden while nothing stands on the podium -- a totem still dropping onto
	it (playPlacement) -- and back as it lands. Faded out over HIDE_TIME, what
	is already in the air included, and back in the same way.
]=]
function PodiumDust:SetHidden(hidden: boolean)
	if hidden == self._hidden then
		return
	end
	self._hidden = hidden
	self:_applyEnabled()
	-- Back as something lands: a puff of it at once, rather than building up
	-- from nothing
	if not hidden and self._active then
		self._smoke:Emit(PREWARM_SMOKE)
	end
end

-- Every emitter's see-through curve, `fade` of the way from its own to fully
local function faded(sequence: NumberSequence, fade: number): NumberSequence
	local keypoints = {}
	for _, point in sequence.Keypoints do
		local value = point.Value + (1 - point.Value) * fade
		table.insert(keypoints, NumberSequenceKeypoint.new(point.Time, value, math.min(point.Envelope, 1 - value, value)))
	end
	return NumberSequence.new(keypoints)
end

function PodiumDust:_stepFade(dt: number)
	local target = if self._hidden then 1 else 0
	if self._fade == target then
		return
	end
	local step = dt / HIDE_TIME
	self._fade = if target > self._fade then math.min(self._fade + step, 1) else math.max(self._fade - step, 0)
	for _, particles in self._emitters do
		particles.Transparency = faded(self._seeThrough[particles], self._fade)
	end
end

--[=[
	Sets every layer going for a frame of the podium turning at `spin`
	degrees a second about its upright axis, anticlockwise seen from above
	being positive, `dt` seconds after the last.
]=]
function PodiumDust:Update(spin: number, dt: number)
	self:_stepFade(dt)

	local turns = math.abs(spin) / 360
	local base = SMOKE_REST + (SMOKE_RATE - SMOKE_REST) * math.min(turns / SMOKE_WAKE, 1)
	self._smoke.Rate = math.min(base + turns * SMOKE_PER_TURN, SMOKE_MAX)
	local moteRate = math.min(MOTE_RATE + turns * MOTE_PER_TURN, MOTE_MAX)
	for _, mote in self._motes do
		mote.emitter.Rate = moteRate * mote.share
	end

	-- Thrown the way the feet are moving: turned round when the spin is
	local way = if spin > 0 then 1 elseif spin < 0 then -1 else 0
	if way ~= 0 and way ~= self._kickWay then
		self._kickWay = way
		for _, point in self._kick do
			point.attachment.CFrame = kickCFrame(point.angle, way)
		end
	end

	local rate = math.min(turns * KICK_PER_TURN, KICK_MAX)
	local feetSpeed = math.rad(math.abs(spin)) * KICK_RADIUS
	local speed = math.min(feetSpeed * KICK_SPEED_SHARE, KICK_SPEED_MAX)
	local speeds = NumberRange.new(speed * 0.8, speed * 1.2)
	for _, point in self._kick do
		point.emitter.Rate = rate
		point.emitter.Speed = speeds
	end
end

function PodiumDust:Destroy()
	self._slab:Destroy()
end

return PodiumDust
