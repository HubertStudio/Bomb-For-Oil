--!nonstrict

--[=[
	The building a tycoon upgrade buys: the model of its next level,
	see-through, turning slowly on the spot. Parented to its marker in
	workspace.Buttons, so it comes and goes with it.

	Scaled down so it never reaches past the marker's footprint: its widest
	turning circle fits inside it, so however it is turned, its bounding box
	keeps that size. With its panel (TycoonController, SetBase) it rests on
	the floor behind the panel, and rises over the panel's top while it or the
	panel is looked at (RISE_SPLIT) -- unlocks and upgrades alike.

	Only something to look at. Every part is anchored and out of collisions,
	queries and touches, and anything that would make it act -- scripts,
	prompts -- is taken out of the copy.

	With UNLOCKS_ON_THEIR_SPOT on (off since the panels), something still to
	be unlocked is shown where it will stand instead, at its own size, as a
	hologram of itself (animatePlaced): hovering over its spot
	-- bobbing, tilting after the bob and drifting round, never in step with
	another -- breathing a touch more see-through at the top of each bob, and
	every few seconds a scan running up through it, each piece lifting and
	going solid as it passes. Brought back (its button green again) it builds
	itself: every piece flying in from a little out and up, the lowest first,
	settling into place as it fades in.

	Either kind is held up while its button is looked at -- higher, bigger,
	turning, scanned over and over (SELECT_LIFT and on) -- and set back down
	once it is not.

	Since 11-29 no showcase is built (TycoonController): the module reads
	the buildings' levels (CurrentLevel, LevelAttribute), and gives what is
	still to be unlocked as a still, see-through copy on its own spot
	(Unlockables, Ghost: UnlockGhostController).
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local Spr = shared("Spr")
local alignModelToMarker = shared("alignModelToMarker")
local levelTemplate = shared("levelTemplate")
local modelYawCorrection = shared("modelYawCorrection")

local PipesConfig = shared("PipesConfig")
local TankStorageConfig = shared("TankStorageConfig")
local TrainConfig = shared("TrainConfig")

--[=[
	The tank publishes what it holds (TankCapacity), not its level: its level
	is the last whose amount it holds, 0 below the first. Read this way, a
	player joining after the tank was upgraded is on the right level too --
	before, nothing published it, and their tank's panel sold level 1 again.
]=]
local function tankLevel(value: any): number?
	local capacity = tonumber(value)
	if not capacity then
		return nil
	end
	local level = 0
	for index, tier in ipairs(TankStorageConfig.Capacity) do
		if type(tier.amount) == "number" and tier.amount <= capacity then
			level = index
		end
	end
	return level
end

-- The train publishes the price range it pays (TrainPriceRange), not its
-- level: its level is the one paying that range, 0 for the first (Init)
local function trainLevel(value: any): number?
	if typeof(value) ~= "NumberRange" then
		return nil
	end
	local level = 0
	for index, tier in ipairs(TrainConfig.Capacity) do
		local range = tier.amount
		if
			typeof(range) == "NumberRange"
			and math.abs(range.Min - value.Min) < 1e-3
			and math.abs(range.Max - value.Max) < 1e-3
		then
			level = index
		end
	end
	return level
end

-- Where each button's building keeps its level models --
-- ReplicatedStorage.Assets.<folder>.<level>.<model> -- and, where it has one,
-- the workspace attribute the server keeps its current level in: the same
-- level the building in the world is built at, so the showcase is always the
-- one after what is standing there. A button with no entry shows nothing.
--
-- The pipes have no level models: what an upgrade buys is another hose on the
-- hose machine standing in the world (workspace.Hoses, its hoses named 1, 2,
-- 3...). Their showcase is one model of their own, the same at every level
-- (Assets.Showcase.PipesShowcase), and their level is worked out from how
-- many hoses are out (NumberOfPipes). The tank and the train publish no level
-- either: `read` works theirs out from what they do publish.
local PREVIEW_ASSETS = {
	UpgradeStorage = { folder = "Tank", model = "PetrolTank", level = "TankCapacity", read = tankLevel },
	UpgradeTrain = { folder = "Train", model = "TrainVisual", level = "TrainPriceRange", read = trainLevel },
	UpgradeBarracks = { folder = "Barracks", model = "BarrackModel", level = "BarrackLevel" },
	-- Unlocked from level 0 like a defence, on its own marker. Its controller
	-- only moves it onto the marker, never turns it, so its showcase does the same.
	UpgradeGrindingMachine = {
		folder = "GrindingMachine",
		model = "GrindingMachineModel",
		level = "GrindingMachineLevel",
		marker = "GrindingMachine",
		moveOnly = true,
		-- GrindingMachineController turns it by its template's Orientation
		orientation = true,
	},
	-- `marker` is the tag on the spot in the map where the defence stands (the
	-- one its controller builds it on). Unlocking it -- level 1 -- shows the
	-- building there, full size, rather than shrunk over the button.
	UpgradeFence = { folder = "Fences", model = "FenceModel", level = "FenceLevel", marker = "Fence" },
	UpgradeTrap = { folder = "Traps", model = "TrapModel", level = "TrapLevel", marker = "Trap" },
	-- Shown at half the size it was built at, as ArchersController stands it
	UpgradeArcherTower = {
		folder = "ArcherTowers",
		model = "ArcherModel",
		level = "ArcherTowerLevel",
		marker = "ArcherTower",
		modelScale = 0.5,
	},
	UpgradeCanon = { folder = "Canons", model = "CanonModel", level = "CanonLevel", marker = "Canon" },
	UpgradeMortar = { folder = "Mortars", model = "MortarModel", level = "MortarLevel", marker = "Mortar" },
	UpgradeMachineGun = {
		folder = "MachineGuns",
		model = "MachineGunModel",
		level = "MachineGunLevel",
		marker = "MachineGun",
	},
}

-- The one drill's button, and one Pipes button for the one set of hoses it
-- drills through. The drill is on the map from the start, at level 1, so its
-- showcase is always its next level, over its button like any upgrade; the
-- pipes button's, the hoses (workspace.Hoses1) with the next level's hose out.
PREVIEW_ASSETS.UpgradeDrill1 = { folder = "Drills", model = "DrillModel", level = "DrillLevel1" }
PREVIEW_ASSETS.UpgradePipes1 = { hoses = "Hoses1", level = "NumberOfPipes1" }

-- The level an unlock shows at: the one bought out of nothing
local UNLOCK_LEVEL = 1
-- Whether an unlock's showcase stands out on the building's own spot, full
-- size, as a hologram of its own (_place, animatePlaced). Off: it rests behind
-- its panel and rises over it, as an upgrade's does (the user, 11-16:
-- "showcase models for unlock should work the same as for upgrade").
local UNLOCKS_ON_THEIR_SPOT = false
--[=[
	What is still to be unlocked stands on its own spot all the time, its
	level-1 building see-through this much and still -- no hover, no scan
	(Ghost; the user, 11-29: "all the unlocked tycoon models (defences and
	grinding machine) should be visible on their place, with a specific
	transparency but no animation"). 0.1 less see-through than it was (the
	user, 12-03: "bring -0.1 transparency to the locked defences").
]=]
local GHOST_TRANSPARENCY = 0.5
local GHOST_NAME = "UnlockGhost"

--[=[
	An unlock's hologram, on its spot. Hovering HOVER_LIFT over it, bobbing
	HOVER_BOB either way (never down to the ground); tipping HOVER_TILT about
	its own foot after the bob, and drifting HOVER_DRIFT round and back -- each
	at its own pace, so it never looks mechanical. GHOST_BREATH more
	see-through at the top of each bob.
]=]
local HOVER_LIFT = 0.5
local HOVER_BOB = 0.35
local HOVER_BOB_SPEED = 1.5
local HOVER_TILT = math.rad(3)
local HOVER_TILT_SPEED = 1
local HOVER_DRIFT = math.rad(10)
local HOVER_DRIFT_SPEED = 0.45
local GHOST_BREATH = 0.35

-- The scan: every PULSE_EVERY seconds a band PULSE_WIDTH of its height deep
-- runs up through it over PULSE_TIME, each piece lifting PULSE_LIFT, pushed
-- PULSE_SPREAD out from the middle, and going solid as it passes
local PULSE_EVERY = 3.2
local PULSE_TIME = 1
local PULSE_WIDTH = 0.32
local PULSE_LIFT = 0.2
local PULSE_SPREAD = 0.15

-- Building itself, brought back: each piece in from ASSEMBLE_SPREAD studs out
-- and ASSEMBLE_RISE up, turned ASSEMBLE_TURN, over ASSEMBLE_EACH -- the lowest
-- first, the whole of it over ASSEMBLE_TIME -- knocked home (ASSEMBLE_OVERSHOOT)
-- and fading in as it comes
local ASSEMBLE_TIME = 1
local ASSEMBLE_EACH = 0.5
local ASSEMBLE_SPREAD = 2.8
local ASSEMBLE_RISE = 3.5
local ASSEMBLE_TURN = math.rad(80)
local ASSEMBLE_OVERSHOOT = 1.4

--[=[
	Looked at (its button's LookedAt, which PromptHighlightController sets), a
	hologram is held up to be seen: it rises SELECT_LIFT higher, grows to
	SELECT_SCALE of its size -- the whole of it, evenly, up off its foot --
	turns slowly on the spot at SELECT_SPIN, and scans every
	SELECT_PULSE_EVERY, harder: each piece lifting SELECT_PULSE_LIFT and pushed
	SELECT_PULSE_SPREAD out as it passes. All of it on a spring
	(SELECT_DAMPING, SELECT_FREQUENCY), so it comes up with a bounce and
	settles back down the same way, turning back round to face the way it
	stands at SPIN_RETURN. Its pieces stay just as they are put together: only
	the scan moves them.
]=]
local SELECT_LIFT = 0.8
-- (1.15 before the panels; the user, 11-16: "make bigger the scale up
-- animation")
local SELECT_SCALE = 1.35
local SELECT_SPIN = math.rad(40)
local SELECT_PULSE_EVERY = 1.3
local SELECT_PULSE_LIFT = 0.45
local SELECT_PULSE_SPREAD = 0.35
local SELECT_DAMPING = 0.55
local SELECT_FREQUENCY = 2.6
local SPIN_RETURN = 5
-- Set on the marker by the look-and-hold while the showcase is looked at, and
-- by the panel while it is (UpgradePanel): either holds the showcase up
local LOOKED_AT_ATTRIBUTE = "LookedAt"
local PANEL_LOOKED_AT_ATTRIBUTE = "PanelLookedAt"

-- Further from the camera than this, a hologram is left as it is: nobody is
-- near enough to see it move
local CULL_DISTANCE = 260

local TRANSPARENCY = 0.4
local SPIN_SPEED = math.rad(20) -- per second: slow
local HOVER = 0.5 -- studs between the button's top and the building's bottom
local SHOWCASE_NAME = "Showcase"
--[=[
	An upgrade's showcase rests down behind its panel (SetBase's `rest`), and
	selected -- it or its panel looked at -- rises to where it is shown over
	the panel (the user, 11-16: "showcase model should also be down, behind
	the panel, and when the panel or the model is raycasted, the showcase
	model should rise at the actual height"): straight up over the first
	RISE_SPLIT of its select, so it clears the panel's top, then forward over
	it. Set down, the same way back.
]=]
local RISE_SPLIT = 0.55
-- Seen only while selected, it comes up from behind the panel this small and
-- grows to SELECT_SCALE as it rises; closed, out of the world, once its
-- select has settled back under CLOSED_BELOW
local EMERGE_SCALE = 0.35
local CLOSED_BELOW = 0.02
-- Set on the button model while what it buys is an unlock -- its showcase
-- out on its own spot, nothing over the button: looked at, the button's box
-- is taller (PromptHighlightController)
local UNLOCK_BUTTON_ATTRIBUTE = "UnlockButton"
-- Set on an unlock's showcase: the world height of the foot of it at rest,
-- the ground its building will stand on. Looked at, its box reaches down to
-- there from wherever it hovers (PromptHighlightController).
local LOOK_BOX_FLOOR_ATTRIBUTE = "LookBoxFloor"

-- Hidden while a press is being bought, and brought back when the button is
-- green again: it pops up from nothing, overshooting its size a little and
-- settling, with a quick extra turn on top of the slow spin.
local REVEAL_TIME = 0.45
local REVEAL_OVERSHOOT = 1.7 -- how far past full size it goes (back-out easing)
local REVEAL_TURN = math.rad(90) -- extra turn over the pop, easing off

-- What the look-and-hold system measures a model by, when it has one. A copy
-- keeping one would be measured instead of the button it is parented to.
local HITBOX_NAME = "Hitbox"

-- What makes a copy do anything: taken out, so it only looks like the building
local STRIP = {
	"LuaSourceContainer",
	"ProximityPrompt",
	"ClickDetector",
	"Sound",
}

local showcases = {}
local spinConnection: RBXScriptConnection? = nil
local rng = Random.new()

-- Back-out: past 1 a little before settling on it
local function backOut(t: number): number
	local c = REVEAL_OVERSHOOT
	local u = t - 1
	return 1 + (c + 1) * u * u * u + c * u * u
end

local function clamp01(x: number): number
	if x < 0 then
		return 0
	elseif x > 1 then
		return 1
	end
	return x
end

local function smoothstep(x: number): number
	x = clamp01(x)
	return x * x * (3 - 2 * x)
end

-- A piece knocked home: past its place a touch, and settled
local function assembleEase(x: number): number
	local c = ASSEMBLE_OVERSHOOT
	local u = clamp01(x) - 1
	return 1 + (c + 1) * u * u * u + c * u * u
end

-- The frame's moves for every hologram, gathered for one BulkMoveTo
local moveParts: { BasePart } = {}
local moveFrames: { CFrame } = {}

--[=[
	How much more see-through a hologram's piece is on this screen, and what is
	drawn on it with it. None while the look outline has made it solid (it sets
	the piece's own Transparency to 0 for as long as it is looked at), or the
	outline would not show on it.
]=]
local function setFade(entry, fade: number)
	if entry.part.Transparency <= 1e-3 then
		fade = 0
	end
	if math.abs(fade - entry.fade) < 0.005 then
		return
	end
	entry.fade = fade
	entry.part.LocalTransparencyModifier = fade
	for _, look in entry.looks do
		if look.Parent then
			look.LocalTransparencyModifier = fade
		end
	end
end

--[=[
	An unlock's hologram this frame, piece by piece: hovering, tipping after
	its bob and drifting round, breathing see-through with the bob, the scan
	lifting each piece and making it solid as it runs up through it -- and,
	brought back, building itself from the ground up. Looked at, held up
	higher and bigger and turning, the scan running round and round.
]=]
local function animatePlaced(showcase, now: number, dt: number)
	local held = showcase.parts
	local home = showcase.placedAt
	local revealed = showcase.revealedAt

	-- How far open it is, on its spring: 0 shut, 1 open, a little past either
	-- way as it bounces
	local open = showcase.select.Value
	local opened = clamp01(open)

	-- Nobody near enough to see it move: left as it is, unless it is building
	-- itself or held up, and must finish
	local camera = workspace.CurrentCamera
	if
		not revealed
		and opened < 1e-3
		and camera
		and (camera.CFrame.Position - home.Position).Magnitude > CULL_DISTANCE
	then
		return
	end

	-- Turning on the spot while it is looked at; turned back round to face the
	-- way it stands, the near way, once it is not
	if showcase.selected then
		showcase.spin += SELECT_SPIN * dt
	else
		local facing = math.round(showcase.spin / (2 * math.pi)) * 2 * math.pi
		showcase.spin += (facing - showcase.spin) * (1 - math.exp(-SPIN_RETURN * dt))
	end

	-- Its own clock, so no two bob in step
	local t = now + showcase.phase
	local bob = math.sin(t * HOVER_BOB_SPEED)
	local lift = HOVER_LIFT + HOVER_BOB * bob + SELECT_LIFT * open
	local tipX = HOVER_TILT * math.sin(t * HOVER_TILT_SPEED + 1.1)
	local tipZ = HOVER_TILT * math.sin(t * HOVER_TILT_SPEED * 0.77 + 2.3)
	local drift = HOVER_DRIFT * math.sin(t * HOVER_DRIFT_SPEED) + showcase.spin
	local foot = held.foot
	local frame = CFrame.new(0, lift, 0)
		* home
		* CFrame.new(foot)
		* CFrame.Angles(tipX, drift, tipZ)
		* CFrame.new(-foot)
	local up = frame.UpVector
	local breath = GHOST_BREATH * (0.5 + 0.5 * bob) * (1 - opened)

	-- Grown as a whole, up off its foot, as it is held up: the parts' own sizes
	-- through the model's scale, only when that changes, and where each stands
	-- spread out from the foot by as much
	local grow = 1 + (SELECT_SCALE - 1) * open
	local model = showcase.model
	local wanted = showcase.scale * grow
	if math.abs(model:GetScale() - wanted) > 1e-4 then
		model:ScaleTo(wanted)
	end

	-- Where the scan is, up the model (0 its foot, 1 its top), while one runs:
	-- each one right through at its own pace, the next sooner and harder the
	-- further open it is -- never cut short, turned back or started part-way up
	local every = PULSE_EVERY + (SELECT_PULSE_EVERY - PULSE_EVERY) * opened
	local pulseLift = PULSE_LIFT + (SELECT_PULSE_LIFT - PULSE_LIFT) * opened
	local pulseSpread = PULSE_SPREAD + (SELECT_PULSE_SPREAD - PULSE_SPREAD) * opened
	showcase.scanClock += dt
	if showcase.scanClock >= every then
		showcase.scanClock = 0
	end
	local cycle = showcase.scanClock / PULSE_TIME
	local scan = if cycle < 1 then -PULSE_WIDTH + cycle * (1 + 2 * PULSE_WIDTH) else nil

	local building = if revealed then now - revealed else nil
	if building and building >= ASSEMBLE_TIME then
		showcase.revealedAt = nil
		building = nil
	end

	for _, entry in held.list do
		local part = entry.part
		if not part.Parent then
			continue
		end
		local rest = entry.rest
		local cframe = if grow == 1
			then frame * rest
			else frame * (CFrame.new(foot + (rest.Position - foot) * grow) * rest.Rotation)

		-- The scan passing: lifted, pushed out a little, and solid
		local solid = 0
		if scan then
			local away = math.abs(entry.height - scan) / PULSE_WIDTH
			if away < 1 then
				solid = smoothstep(1 - away)
				cframe += up * (pulseLift * solid) + frame:VectorToWorldSpace(entry.outward) * (pulseSpread * solid)
			end
		end
		local fade = breath * (1 - solid)

		-- Building itself: in from out and up, turning home, fading in
		if building then
			local u = clamp01((building - entry.height * (ASSEMBLE_TIME - ASSEMBLE_EACH)) / ASSEMBLE_EACH)
			local away = 1 - assembleEase(u)
			if math.abs(away) > 1e-4 then
				local offset = frame:VectorToWorldSpace(entry.outward * ASSEMBLE_SPREAD + Vector3.yAxis * ASSEMBLE_RISE)
				cframe = (cframe + offset * away) * CFrame.fromAxisAngle(entry.axis, ASSEMBLE_TURN * away)
			end
			fade = 1 - (1 - fade) * smoothstep(u / 0.6)
		end

		moveParts[#moveParts + 1] = part
		moveFrames[#moveFrames + 1] = cframe
		setFade(entry, fade)
	end
end

--[=[
	A hologram over its button this frame: turning slowly on the spot at
	`angle`, and popping in when brought back -- and, looked at, held up the
	way an unlock's is (animatePlaced): higher, bigger, turning faster, the
	scan running up through it every SELECT_PULSE_EVERY. It has no scan of its
	own otherwise: one starts as it is held up (step), and one under way when
	it is set down runs on to the top.

	Moved whole, by its pivot, while nothing moves piece by piece -- one
	PivotTo rather than every part -- and piece by piece, the way
	animatePlaced moves an unlock's, while it is held up, scanned or popping
	in. `pieced` says which it was last frame: its parts are put back where
	they rest before it is moved whole again, its pivot with them.
]=]
--[=[
	Where a showcase over its panel stands, `open` of the way to selected:
	from its resting place, straight up to the height it is shown at, then
	forward to over the panel -- or, with no resting place, lifted SELECT_LIFT.
]=]
local function standing(showcase, open: number): Vector3
	local rest = showcase.rest
	if not rest then
		return showcase.anchor + Vector3.yAxis * (SELECT_LIFT * open)
	end
	local shown = showcase.anchor
	local up = smoothstep(open / RISE_SPLIT)
	local over = smoothstep((open - RISE_SPLIT) / (1 - RISE_SPLIT))
	local flat = rest:Lerp(shown, over)
	return Vector3.new(flat.X, rest.Y + (shown.Y - rest.Y) * up, flat.Z)
end

local function animateOver(showcase, now: number, dt: number, angle: number)
	local held = showcase.parts
	local open = showcase.select.Value
	if math.abs(open) < 1e-3 then
		open = 0
	end
	local opened = clamp01(open)

	-- Turning faster while it is looked at; back round to where the slow turn
	-- alone has it, the near way, once it is not
	if showcase.selected then
		showcase.spin += SELECT_SPIN * dt
	else
		local facing = math.round(showcase.spin / (2 * math.pi)) * 2 * math.pi
		showcase.spin += (facing - showcase.spin) * (1 - math.exp(-SPIN_RETURN * dt))
	end
	local turn = angle + showcase.spin

	-- Popping in: grown from nothing about its base, with a quick extra turn
	local pop = 1
	local revealed = showcase.revealedAt
	if revealed then
		local t = math.clamp((now - revealed) / REVEAL_TIME, 0, 1)
		pop = if t >= 1 then 1 else math.max(backOut(t), 0.01)
		turn += REVEAL_TURN * (1 - t) * (1 - t)
		if t >= 1 then
			showcase.revealedAt = nil
		end
	end

	local frame = CFrame.new(standing(showcase, open)) * CFrame.Angles(0, turn, 0)
	-- Grown as it is held up; one coming up from behind its panel starts small
	-- (EMERGE_SCALE). Never down to nothing: a spring settling bounces under 0.
	local from = if showcase.rest then EMERGE_SCALE else 1
	local grow = math.max(pop * (from + (SELECT_SCALE - from) * open), 0.05)
	local model = showcase.model
	local wanted = showcase.scale * grow
	if math.abs(model:GetScale() - wanted) > 1e-4 then
		model:ScaleTo(wanted)
	end

	if showcase.selected or showcase.scanClock < PULSE_TIME then
		showcase.scanClock += dt
		if showcase.scanClock >= SELECT_PULSE_EVERY then
			showcase.scanClock = 0
		end
	end
	local cycle = showcase.scanClock / PULSE_TIME
	local scan = if cycle < 1 then -PULSE_WIDTH + cycle * (1 + 2 * PULSE_WIDTH) else nil

	local still = grow == 1 and not scan
	if still and not showcase.pieced then
		model:PivotTo(frame * showcase.offset)
		return
	end

	local pulseLift = PULSE_LIFT + (SELECT_PULSE_LIFT - PULSE_LIFT) * opened
	local pulseSpread = PULSE_SPREAD + (SELECT_PULSE_SPREAD - PULSE_SPREAD) * opened
	local foot = held.foot
	for _, entry in held.list do
		local part = entry.part
		if not part.Parent then
			continue
		end
		local rest = entry.rest
		local cframe = if grow == 1
			then frame * rest
			else frame * (CFrame.new(foot + (rest.Position - foot) * grow) * rest.Rotation)

		-- The scan passing: lifted and pushed out a little
		if scan then
			local away = math.abs(entry.height - scan) / PULSE_WIDTH
			if away < 1 then
				local solid = smoothstep(1 - away)
				cframe += Vector3.yAxis * (pulseLift * solid)
					+ frame:VectorToWorldSpace(entry.outward) * (pulseSpread * solid)
			end
		end

		moveParts[#moveParts + 1] = part
		moveFrames[#moveFrames + 1] = cframe
	end

	-- Every piece back where it rests: moved whole again from here, its pivot
	-- (one of its own, with no PrimaryPart to go by) put back with them
	showcase.pieced = not still
	if still and not model.PrimaryPart then
		model.WorldPivot = frame * showcase.offset
	end
end

local lastStep = os.clock()

-- How much of the spinning is kept up: on screen and within SPIN_NEAR studs
-- of the camera, every frame; out to SPIN_FAR, SPIN_FAR_RATE times a second;
-- further off or out of view, not at all until it is looked at again. The
-- holograms stood where a building will go are left to their own animation.
local SPIN_NEAR = 60
local SPIN_FAR = 150
local SPIN_FAR_RATE = 15
-- Added to the camera's view on every side, so one turns a little before it
-- comes into view
local SPIN_VIEW_MARGIN = math.rad(10)

local function step()
	local now = os.clock()
	local dt = math.min(now - lastStep, 0.1)
	lastStep = now
	local angle = (now * SPIN_SPEED) % (math.pi * 2)
	table.clear(moveParts)
	table.clear(moveFrames)

	-- Which ones are on screen: in front of the camera and inside its view to
	-- the corners, with SPIN_VIEW_MARGIN, as a cosine (no square roots)
	local camera = workspace.CurrentCamera
	local cameraCFrame = if camera then camera.CFrame else CFrame.identity
	local cameraPos, cameraLook = cameraCFrame.Position, cameraCFrame.LookVector
	local viewCosSq = 0
	if camera then
		local viewport = camera.ViewportSize
		local aspect = if viewport.Y > 0 then viewport.X / viewport.Y else 16 / 9
		local tanV = math.tan(math.rad(camera.FieldOfView) / 2)
		local tanH = tanV * aspect
		local half = math.atan(math.sqrt(tanV * tanV + tanH * tanH)) + SPIN_VIEW_MARGIN
		viewCosSq = if half < math.pi / 2 then math.cos(half) ^ 2 else 0
	end

	for showcase in showcases do
		local model = showcase.model
		if not (model and showcase.parts and showcase.select) then
			continue
		end

		-- Held up while it or its panel is looked at, set back down once neither
		-- is -- read even while it is out of sight, closed (below)
		local selected = showcase.parent:GetAttribute(LOOKED_AT_ATTRIBUTE) == true
			or showcase.parent:GetAttribute(PANEL_LOOKED_AT_ATTRIBUTE) == true
		if selected ~= showcase.selected then
			showcase.selected = selected
			Spr.target(showcase.select, SELECT_DAMPING, SELECT_FREQUENCY, { Value = if selected then 1 else 0 })
			-- One over its button has no scan of its own: one starts as it is
			-- held up, unless one is still running
			if selected and not showcase.placedAt and showcase.scanClock >= PULSE_TIME then
				showcase.scanClock = 0
			end
		end

		-- One with a panel to rest behind is seen only while it or its panel is
		-- selected (the user, 11-16: "show case model actually should be
		-- visible only when selected"): out of the world once it has sunk back
		-- all the way, in again the moment it is selected
		if showcase.rest then
			local closed = not selected and math.abs(showcase.select.Value) < CLOSED_BELOW
			if closed ~= showcase.closed then
				showcase.closed = closed
				showcase:_applyParent()
			end
		end
		if not model.Parent then
			continue
		end

		-- Stood where the building will stand: its hologram
		if showcase.placedAt then
			animatePlaced(showcase, now, dt)
			continue
		end

		-- Turned as often as it can be seen (SPIN_NEAR, SPIN_FAR) -- every frame
		-- while it is held up or going back down, so that runs through
		if not (selected or showcase.pieced or math.abs(showcase.select.Value) >= 1e-3) then
			local toAnchor = showcase.anchor - cameraPos
			local distSq = toAnchor:Dot(toAnchor)
			if distSq > SPIN_FAR * SPIN_FAR then
				continue
			end
			if viewCosSq > 0 then
				local along = toAnchor:Dot(cameraLook)
				if along <= 0 or along * along < viewCosSq * distSq then
					continue
				end
			end
			if distSq > SPIN_NEAR * SPIN_NEAR and now - (showcase.spunAt or 0) < 1 / SPIN_FAR_RATE then
				continue
			end
		end
		showcase.spunAt = now
		animateOver(showcase, now, dt, angle)
	end

	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function track(showcase, on: boolean)
	showcases[showcase] = if on then true else nil
	if next(showcases) and not spinConnection then
		spinConnection = RunService.Heartbeat:Connect(Profiler.wrap("Tycoon.Showcase", step))
	elseif not next(showcases) and spinConnection then
		spinConnection:Disconnect()
		spinConnection = nil
	end
end

-- The smallest box, in `frame`'s axes, round every part of `instance`
local function extents(instance: Instance, frame: CFrame): (Vector3?, Vector3?)
	local min, max = nil, nil
	local parts = if instance:IsA("BasePart") then { instance } else instance:GetDescendants()
	for _, part in parts do
		if not part:IsA("BasePart") then
			continue
		end
		local half = part.Size / 2
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local corner = frame:PointToObjectSpace(
						part.CFrame:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz))
					)
					min = if min then min:Min(corner) else corner
					max = if max then max:Max(corner) else corner
				end
			end
		end
	end
	return min, max
end

--[=[
	What a hologram moves, piece by piece, stood on its spot `home`: each part
	where it rests from there, how high up the model it sits (0 its foot, 1 its
	top), which way is out from the model's middle, and a turn of its own to
	come in with -- and the middle of the model's foot, which it tips about.
]=]
local function capturePlaced(model: Model, home: CFrame)
	local min, max = extents(model, home)
	if not (min and max) then
		return nil
	end
	local middle = (min + max) * 0.5
	local tall = math.max(max.Y - min.Y, 1e-3)

	local list = {}
	for _, descendant in model:GetDescendants() do
		if not descendant:IsA("BasePart") then
			continue
		end
		local at = home:PointToObjectSpace(descendant.Position)
		local out = Vector3.new(at.X - middle.X, 0, at.Z - middle.Z)
		out = if out.Magnitude > 1e-3 then out.Unit else Vector3.xAxis
		local axis = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), rng:NextNumber(-1, 1))
		axis = if axis.Magnitude > 1e-3 then axis.Unit else Vector3.yAxis

		local looks = {}
		for _, child in descendant:GetChildren() do
			if child:IsA("Decal") or child:IsA("Texture") then
				table.insert(looks, child)
			end
		end

		table.insert(list, {
			part = descendant,
			rest = home:ToObjectSpace(descendant.CFrame),
			height = math.clamp((at.Y - min.Y) / tall, 0, 1),
			outward = out,
			axis = axis,
			looks = looks,
			fade = 0,
		})
	end
	return { list = list, foot = Vector3.new(middle.X, min.Y, middle.Z) }
end

-- A copy that only looks like the building, see-through `transparency`
-- (TRANSPARENCY by default)
local function makeInert(model: Model, transparency: number?)
	local seeThrough = transparency or TRANSPARENCY
	-- No tags. A copy keeps its original's, and systems pick things up by tag
	-- the moment they are in the world -- a defence's "Defence" tag gets it a
	-- Pick up prompt, for one. Cleared before it is parented anywhere, so
	-- nothing ever sees it as more than something to look at.
	local function untag(instance: Instance)
		for _, tag in instance:GetTags() do
			instance:RemoveTag(tag)
		end
	end
	untag(model)
	for _, descendant in model:GetDescendants() do
		untag(descendant)
	end

	for _, descendant in model:GetDescendants() do
		if descendant.Name == HITBOX_NAME and descendant:IsA("BasePart") then
			descendant:Destroy()
			continue
		end
		for _, class in STRIP do
			if descendant:IsA(class) then
				descendant:Destroy()
				break
			end
		end
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.CastShadow = false
			-- Hidden parts stay hidden; everything seen is see-through
			if descendant.Transparency < 1 then
				descendant.Transparency = seeThrough
			end
		elseif descendant:IsA("Decal") or descendant:IsA("Texture") then
			descendant.Transparency = math.max(descendant.Transparency, seeThrough)
		elseif descendant:IsA("ParticleEmitter") then
			descendant.Enabled = false
		end
	end
end

--[=[
	`model` stood on `marker` as the building's own controller builds it
	there: its Attachment on the marker's, turned the marker's way
	(alignModelToMarker) -- or, `moveOnly`, only moved so the attachments
	meet, first turned by its template's Orientation (`orientation`) and
	half a turn on a Reverted marker (GrindingMachineController). On the
	marker's pivot when there are no attachments to meet by.
]=]
local function placeOnMarker(model: Model, marker: Instance, moveOnly: boolean?, orientation: boolean?)
	local placed = false
	if moveOnly then
		-- Turned by the template's Orientation attribute first, for a building
		-- whose controller turns it that way (GrindingMachineController), then
		-- moved onto the marker
		if orientation then
			local pivot = model:GetPivot()
			model:PivotTo(CFrame.new(pivot.Position) * modelYawCorrection(model) * pivot.Rotation)
		end

		local markerPart = if marker:IsA("Model") then marker.PrimaryPart else marker
		local target = markerPart and markerPart:FindFirstChild("Attachment")
		local own = model:FindFirstChild("Attachment", true)
		if target and own and target:IsA("Attachment") and own:IsA("Attachment") then
			model:PivotTo(model:GetPivot() + (target.WorldPosition - own.WorldPosition))
			-- Half a turn about the attachment on a Reverted marker, as the
			-- building's controller builds it there
			if marker:GetAttribute("Reverted") == true then
				local at = target.WorldPosition
				model:PivotTo(CFrame.new(at) * CFrame.Angles(0, math.pi, 0) * CFrame.new(-at) * model:GetPivot())
			end
			placed = true
		end
	else
		placed = alignModelToMarker(model, marker)
	end

	if not placed then
		-- No attachments to meet by: on the marker's pivot instead
		model:PivotTo((marker :: any):GetPivot())
	end
end

local TycoonShowcase = {}
TycoonShowcase.__index = TycoonShowcase

-- How much bigger one grows held up (SELECT_SCALE): what its resting place
-- has to leave room for, as it grows rising (TycoonController)
TycoonShowcase.SelectScale = SELECT_SCALE

--[=[
	How tall the shown model stands held up, and how far round it reaches
	turning (SELECT_SCALE): the room it takes over its panel once risen --
	where the panel's look box reaches while it is open (UpgradePanel
	SetCrown). Nothing while no model is built.
]=]
function TycoonShowcase:Crown(): (number, number)
	if not (self.model and self.height and self.radius) then
		return 0, 0
	end
	return self.height * SELECT_SCALE, self.radius * SELECT_SCALE
end

-- The workspace attribute holding the level of the building `buttonName`
-- buys, or nil when it has none
function TycoonShowcase.LevelAttribute(buttonName: string): string?
	local asset = PREVIEW_ASSETS[buttonName]
	return asset and asset.level
end

--[=[
	The level of the building `buttonName` buys, as the server publishes it --
	what is standing in the world -- or nil when it publishes none. The pipes
	publish how many hoses are out rather than a level: their level is the last
	one with no more hoses than that, 0 before the first.
]=]
function TycoonShowcase.CurrentLevel(buttonName: string): number?
	local asset = PREVIEW_ASSETS[buttonName]
	if asset and asset.level and asset.read then
		return asset.read(workspace:GetAttribute(asset.level))
	end
	local value = asset and asset.level and tonumber(workspace:GetAttribute(asset.level))
	if not value then
		return nil
	end
	if asset.hoses then
		local level = 0
		for index, capacity in ipairs(PipesConfig.Capacity) do
			if capacity.amount <= value then
				level = index
			end
		end
		return level
	end
	return value
end

--[=[
	What is unlocked out of level 0 onto a spot of its own in the map: every
	defence's stand and the grinding machine, as [its button's name] = the
	tag on its spot (the one its controller builds it on).
]=]
function TycoonShowcase.Unlockables(): { [string]: string }
	local out = {}
	for buttonName, asset in PREVIEW_ASSETS do
		if asset.marker then
			out[buttonName] = asset.marker
		end
	end
	return out
end

--[=[
	What `buttonName` unlocks, as a still, see-through copy (GHOST_TRANSPARENCY)
	of its level-1 building stood on `marker` as its controller will build it
	there -- at the size it builds it -- and nothing more: no collisions, rays
	or touches, no scripts, prompts or tags. Not parented. Nil with no model
	to show. Waits for the asset to arrive (levelTemplate).
]=]
function TycoonShowcase.Ghost(buttonName: string, marker: Instance): Model?
	local asset = PREVIEW_ASSETS[buttonName]
	if not (asset and asset.marker and asset.folder and asset.model) then
		return nil
	end
	local template = levelTemplate(asset.folder, UNLOCK_LEVEL, asset.model)
	if not template then
		return nil
	end
	local model = template:Clone()
	makeInert(model, GHOST_TRANSPARENCY)
	if asset.modelScale then
		model:ScaleTo(model:GetScale() * asset.modelScale)
	end
	placeOnMarker(model, marker, asset.moveOnly, asset.orientation)
	model.Name = GHOST_NAME
	return model
end

-- What the pipes button shows, at every level: its own model,
-- ReplicatedStorage.Assets.Showcase.PipesShowcase
local PIPES_SHOWCASE_FOLDER = "Showcase"
local PIPES_SHOWCASE_NAME = "PipesShowcase"
local warnedPipesShowcase = false

--[=[
	A copy of the pipes showcase model, or nil -- said once, not every refresh
	-- when there is none to copy.
]=]
local function buildPipesShowcase(): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild(PIPES_SHOWCASE_FOLDER)
	local template = folder and folder:FindFirstChild(PIPES_SHOWCASE_NAME)
	if not (template and template:IsA("Model")) then
		if not warnedPipesShowcase then
			warnedPipesShowcase = true
			warn(("TycoonShowcase: no Model at ReplicatedStorage.Assets.%s.%s -- the pipes buttons show nothing")
				:format(PIPES_SHOWCASE_FOLDER, PIPES_SHOWCASE_NAME))
		end
		return nil
	end
	return template:Clone()
end

--[=[
	A showcase over `button` -- the button model, already placed. The footprint
	and the height to hover at are measured off it now, flat, in the direction
	the button's marker faces.
]=]
function TycoonShowcase.new(button: Model, facing: CFrame, parent: Instance?)
	local look = facing.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector3.zAxis
	end
	local origin = facing.Position
	local frame = CFrame.lookAt(origin, origin + flat.Unit)

	local min, max = extents(button, frame)
	local self = setmetatable({
		button = button,
		-- What the showcase is parented into: the tycoon button model, so it is
		-- outlined with it (TycoonController); the button itself by default
		parent = parent or button,
		model = nil,
		key = nil,
		anchor = origin,
		offset = CFrame.identity,
		-- Room to turn in: the narrower side of the button's footprint
		room = 0,
		-- The model's scale at its full showcase size, for the pop to grow to
		scale = 1,
		-- Put away (Hide) until it may come back -- see _tryReveal
		hidden = false,
		-- The level of the model built, and the level it has to be at least
		-- before a hidden showcase comes back: the one after the level being
		-- bought, so the old one is never what pops in
		level = 0,
		awaitLevel = nil,
		-- The button has gone green since the hide (Reveal)
		wantReveal = false,
		-- os.clock() the pop started, while it runs
		revealedAt = nil,
		-- Kept out of sight while the button is grey -- unaffordable or mid
		-- level-up -- whatever else is going on (SetSuppressed)
		suppressed = false,
	}, TycoonShowcase)

	if min and max then
		local center = Vector3.new((min.X + max.X) / 2, max.Y + HOVER, (min.Z + max.Z) / 2)
		self.anchor = frame:PointToWorldSpace(center)
		self.room = math.min(max.X - min.X, max.Z - min.Z)
	end

	return self
end

--[=[
	Shows the model of level `level` of the building `buttonName` buys. Nothing
	shown if there is no such model -- past the last level, or a button with no
	building to show.
]=]
function TycoonShowcase:Show(buttonName: string, level: number)
	local key = buttonName .. "#" .. tostring(level)
	if self.key == key and self.model and self.model.Parent then
		return
	end
	self:Clear()

	local asset = PREVIEW_ASSETS[buttonName]
	if not asset then
		return
	end

	-- Unlocking a defence: shown where it will stand, at its own size -- only
	-- while unlocks are (UNLOCKS_ON_THEIR_SPOT); else over its panel, as an
	-- upgrade's is
	local marker = nil
	if UNLOCKS_ON_THEIR_SPOT and level == UNLOCK_LEVEL and asset.marker then
		marker = CollectionService:GetTagged(asset.marker)[1]
	end

	if not marker and self.room <= 0 then
		return
	end

	local model
	if asset.hoses then
		model = buildPipesShowcase()
	else
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local levels = assets and assets:FindFirstChild(asset.folder)
		local holder = levels and levels:FindFirstChild(tostring(level))
		local template = holder and holder:FindFirstChild(asset.model)
		if template and template:IsA("Model") then
			model = template:Clone()
		end
	end
	if not model then
		return
	end
	makeInert(model)

	-- At the size its controller builds it, for one that is not built at the
	-- size of its asset
	if asset.modelScale then
		model:ScaleTo(model:GetScale() * asset.modelScale)
	end

	if marker then
		self:_place(model, key, level, marker, asset.moveOnly, asset.orientation)
		return
	end

	-- Down to where its widest turning circle -- the diagonal of its flat
	-- footprint -- fits across the button. Never scaled up.
	local min, max = extents(model, CFrame.identity)
	if not (min and max) then
		model:Destroy()
		return
	end
	local diagonal = math.sqrt((max.X - min.X) ^ 2 + (max.Z - min.Z) ^ 2)
	if diagonal > self.room then
		model:ScaleTo(model:GetScale() * (self.room / diagonal))
		min, max = extents(model, CFrame.identity)
	end
	-- How tall it stands, and how far round it reaches turning (Crown)
	self.height = max.Y - min.Y
	self.radius = math.sqrt((max.X - min.X) ^ 2 + (max.Z - min.Z) ^ 2) / 2

	-- Turned about the middle of its footprint, standing on its bottom: the
	-- pivot, as seen from that point
	local base = Vector3.new((min.X + max.X) / 2, min.Y, (min.Z + max.Z) / 2)
	self.offset = CFrame.new(-base) * model:GetPivot()

	model.Name = SHOWCASE_NAME
	self.parent:SetAttribute(UNLOCK_BUTTON_ATTRIBUTE, nil)
	-- Where it stands unselected: resting behind its panel, if it has one
	local home = CFrame.new(standing(self, 0))
	model:PivotTo(home * self.offset)

	self.model = model
	self.key = key
	self.level = level
	self.scale = model:GetScale()
	self.revealedAt = nil
	-- Held up when looked at, as an unlock's is: no scan until then
	self:_hologram(home, PULSE_TIME)
	-- Built but kept out of the world while hidden (Reveal brings it in) --
	-- and, with a panel to rest behind, until it is selected (step)
	self.closed = self.rest ~= nil
	self:_applyParent()
	track(self, true)

	-- The new level arriving may be the last thing a hidden one was waiting on
	self:_tryReveal()
end

--[=[
	Brings a hidden showcase back, popping in, once both are true: the button
	is green again (Reveal), and the model built is the level it is waiting
	for (Await) -- the next one, not the one just bought, which is still what
	is built until the building's new level comes through.
]=]
function TycoonShowcase:_tryReveal()
	if not (self.hidden and self.wantReveal and self.model) or self.suppressed then
		return
	end
	if self.awaitLevel and self.level < self.awaitLevel then
		return
	end

	self.hidden = false
	self.wantReveal = false
	self.awaitLevel = nil
	self:_applyParent()
	self.revealedAt = os.clock()
end

--[=[
	The model in the world or out of it, as it should be now: out while hidden
	for a purchase (Hide), suppressed (SetSuppressed), or closed -- one with a
	panel to rest behind, not selected (step).
]=]
function TycoonShowcase:_applyParent()
	local model = self.model
	if not model then
		return
	end
	local parent = if self.hidden or self.suppressed or self.closed then nil else self.parent
	if model.Parent ~= parent then
		model.Parent = parent
	end
end

--[=[
	Shows `model` standing on `marker`, the way the defence's controller will
	build it there (alignModelToMarker): full size, facing the marker's way, not
	turning. Still parented to the button, so it comes and goes with it and is
	outlined with it.
]=]
function TycoonShowcase:_place(
	model: Model,
	key: string,
	level: number,
	marker: Instance,
	moveOnly: boolean?,
	orientation: boolean?
)
	placeOnMarker(model, marker, moveOnly, orientation)

	model.Name = SHOWCASE_NAME
	self.parent:SetAttribute(UNLOCK_BUTTON_ATTRIBUTE, true)

	self.model = model
	-- (Stood on its own spot, it is never closed: it has no panel to rest behind)
	self.closed = false
	self:_applyParent()
	self.key = key
	self.level = level
	self.scale = model:GetScale()
	self.placedAt = model:GetPivot()
	self.revealedAt = nil
	self:_hologram(self.placedAt, rng:NextNumber(0, PULSE_EVERY))
	if self.parts then
		model:SetAttribute(LOOK_BOX_FLOOR_ATTRIBUTE, (self.placedAt * self.parts.foot).Y)
	end
	track(self, true)

	self:_tryReveal()
end

--[=[
	The model shown, standing at `home`, readied to be moved piece by piece:
	every piece where it rests, and a clock of its own -- and how far it is
	held up for being looked at, on a spring (Spr drives instances), how far
	round it has turned, and where its scan is (`scanClock`).
]=]
function TycoonShowcase:_hologram(home: CFrame, scanClock: number)
	self.parts = capturePlaced(self.model, home)
	self.phase = rng:NextNumber(0, 100)
	if not self.select then
		self.select = Instance.new("NumberValue")
	end
	Spr.stop(self.select)
	self.select.Value = 0
	self.selected = false
	self.spin = 0
	self.scanClock = scanClock
	self.pieced = false
end

--[=[
	Puts the showcase out of sight while its button is grey, and back -- popping
	in -- once it is green. On top of a press's Hide: a showcase put away for a
	purchase stays away until that is settled too (_tryReveal), whichever
	lifts last.
]=]
function TycoonShowcase:SetSuppressed(suppressed: boolean)
	if self.suppressed == suppressed then
		return
	end
	self.suppressed = suppressed

	local model = self.model
	if suppressed then
		if model then
			-- Mid-pop: left at its full size for when it comes back
			if self.revealedAt then
				self.revealedAt = nil
				model:ScaleTo(self.scale)
			end
			model.Parent = nil
		end
		return
	end

	if self.hidden then
		-- Still put away for a purchase: that decides when it comes back
		self:_tryReveal()
	elseif model then
		self:_applyParent()
		self.revealedAt = os.clock()
	end
end

-- Moves the showcase by `delta` along with the button it stands over: where it
-- hovers and turns, where it stands if out on its own spot, and the model
-- itself if one is built -- shown or put away
function TycoonShowcase:Shift(delta: Vector3)
	self.anchor += delta
	if self.rest then
		self.rest += delta
	end
	if self.placedAt then
		self.placedAt += delta
		local floor = self.model and self.model:GetAttribute(LOOK_BOX_FLOOR_ATTRIBUTE)
		if floor then
			self.model:SetAttribute(LOOK_BOX_FLOOR_ATTRIBUTE, floor + delta.Y)
		end
	end
	if self.model then
		self.model:PivotTo(self.model:GetPivot() + delta)
	end
end

--[=[
	Where the base of a showcase over its panel stands: the middle of the
	bottom of the model, which turns about this point -- `position` where it
	is shown, risen over the panel, and `rest` where it waits until it is
	selected, down behind the panel (RISE_SPLIT). No `rest`: it hovers at
	`position`, lifted SELECT_LIFT when selected. Not an unlock's showcase out
	on its own spot, which stands where the building will.
]=]
function TycoonShowcase:SetBase(position: Vector3, rest: Vector3?)
	self.anchor = position
	self.rest = rest
	if self.model and not self.placedAt then
		local open = if self.select then self.select.Value else 0
		self.model:PivotTo(CFrame.new(standing(self, open)) * self.offset)
	end
end

-- Takes the showcase out of sight -- a press on the button, while the level
-- it showed is being bought. Held hidden until told which level to wait for.
function TycoonShowcase:Hide()
	self.hidden = true
	self.wantReveal = false
	self.awaitLevel = math.huge
	self.revealedAt = nil
	if self.model then
		self.model:ScaleTo(self.scale)
		self.model.Parent = nil
	end
end

-- The level a hidden showcase waits to be built before it comes back: the
-- next one after a bought level, or 0 for a press that bought nothing
function TycoonShowcase:Await(level: number)
	if not self.hidden then
		return
	end
	self.awaitLevel = level
	self:_tryReveal()
end

-- The button is green again: a hidden showcase comes back, popping in, as
-- soon as it has the level it is waiting for. Nothing if it was not hidden.
function TycoonShowcase:Reveal()
	if not self.hidden then
		return
	end
	self.wantReveal = true
	self:_tryReveal()
end

-- Takes away whatever is shown
function TycoonShowcase:Clear()
	track(self, false)
	self.placedAt = nil
	self.parts = nil
	if self.parent.Parent then
		self.parent:SetAttribute(UNLOCK_BUTTON_ATTRIBUTE, nil)
	end
	if self.select then
		Spr.stop(self.select)
		self.select:Destroy()
		self.select = nil
	end
	if self.model then
		self.model:Destroy()
		self.model = nil
	end
	self.key = nil
	self.height = nil
	self.radius = nil
end

TycoonShowcase.Destroy = TycoonShowcase.Clear

return TycoonShowcase
