--!nonstrict

--[=[
	Slow motion on this client (worldClock): the player's own character slowed
	with the world, and how it all looks and sounds.

	The character, as much slower as the world:

	  - its walking: what the controls ask of it scaled down (the
	    PlayerModule's ControlModule hands each frame's move to its
	    moveFunction) -- not its WalkSpeed, which the server sets and the
	    blaster slows while aiming, each keeping its own account of it
	  - its jumping and falling: gravity on this client at the square of the
	    world's speed and the jump at the speed, so a jump goes as high, only
	    slower -- and whatever it was already going up or down at slowed with
	    the world as it slows, or a jump under way would carry it off. Never
	    rising faster than its own jump would at the world's speed, nor
	    falling faster than FALL_CAP would (capVertical)
	  - every animation on it, the gun's in its hands too -- but the Animate
	    script's walking, running, climbing and swimming, which it already
	    paces to how fast the character goes

	Every particle in the world at the world's speed too (slowParticles). The
	rest slows on the world's clock where it is drawn: the zombies, their
	deaths, the damage numbers, the bones, the gun (worldClock).

	The look: the colour drained out of the world under a cold tint, as far as
	it is slowed.

	And its own sound (SoundCatalog's SlowMotion), from the moment time is
	told to slow till it is told to come back: a breath, then a heartbeat
	that loops for as long as it lasts -- the breath only at the start, the
	catalog's LoopRegion leaving it out of the loop. Everything else glides
	away under it, the music too -- running down like a tape, pitched down and
	muffled as it fades (applySound, hush) -- and comes back the same way as
	it ends.

	  tutorialSlowMotion.start()
]=]

local ContentProvider = game:GetService("ContentProvider")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local SoundCatalog = shared("SoundCatalog")
local TutorialConfig = shared("TutorialConfig")
local worldClock = shared("worldClock")

local LocalPlayer = Players.LocalPlayer

-- All the way in at the tutorial's slowest (SlowMotionScale): how much colour
-- goes, the contrast put on and the tint. A little light put back, so the
-- tint takes none from a night that is dark enough already.
local SATURATION = -0.6
local CONTRAST = 0.15
local TINT = Color3.fromRGB(210, 225, 255)
local BRIGHTNESS = 0.04
local SLOWEST = TutorialConfig.SlowMotionScale
local NAME = "SlowMotion"
-- Its own sound, in the catalog
local SOUND_KEY = "SlowMotion"
-- The tutorial step the player is on, an Id from TutorialConfig.Steps
-- (TutorialService): what the sound goes by
local STEP_ATTRIBUTE = "TutorialStep"
-- The rest of the sound gliding into slow motion over AUDIO_IN seconds, and
-- out of it over AUDIO_OUT: at the bottom, its pitch OCTAVE of itself and its
-- highs and mids MUFFLE_HIGH / MUFFLE_MID dB down. On a clock of its own,
-- eased at both ends -- the world's spring dips and bounces, which heard is
-- a lurch.
local AUDIO_IN = 1
local AUDIO_OUT = 1.2
local OCTAVE = 0.7
local MUFFLE_HIGH = -30
local MUFFLE_MID = -9
-- How long everything else takes to go quiet under it, and to come back after:
-- with the glide, so it runs down as it fades
local HUSH_OUT = 1
local HUSH_IN = 1.2
-- SoundController's categories, each a group it plays through: all muted
local CATEGORIES = { "Music", "Ambient", "UI", "World" }
-- Where a gun's flash comes out (the blaster's view model, and every gun in a
-- hand), and the flash's own attachment beside it (muzzleFlash)
local MUZZLE = "MuzzleAttachment"
local MUZZLE_FLASH = "MuzzleFlash"

-- The Animate script's animations it paces itself, by how fast the character
-- goes -- slowed with its going already
local PACED = { walk = true, run = true, climb = true, swim = true }

local tutorialSlowMotion = {}

local stepsById = {}
for _, step in TutorialConfig.Steps do
	stepsById[step.Id] = step
end

-- Fetched the first time it is needed, as zombieSounds does: it waits on the
-- sounds as it loads
local soundController = nil
local color: ColorCorrectionEffect? = nil
-- The pitch shifter and the muffling equaliser on every category's group
local soundEffects: { SoundEffect } = {}
-- The sound's way into slow motion, 0 to 1 along AUDIO_IN / AUDIO_OUT
local glide = 0
-- The new audio's world bus (SoundService.Audio.Busses.World: the gun's
-- shots, and whatever else plays through it) pitched down too, by a shifter
-- put between its equaliser and its fader -- and the wire that led straight
-- from one to the other, put back after
local shifter: Instance? = nil
local shiftedWire: Wire? = nil
-- What stops its own sound, while that plays
local stopSound: (() -> ())? = nil
-- Whether it is on, as far as the sound goes; whether everything else is
-- hushed under it; where its heartbeat loops from -- where it starts again
-- without its breath; and the tutorial step it last started in
local soundOn = false
local hushing = false
local heartbeatFrom: number? = nil
local soundStep: string? = nil

-- The hush (hush): its own sound's ids, never hushed; the group the sounds of
-- no group are put in meanwhile, and which those are; what watches for more;
-- the new audio's main fader's own volume; and which hush is the latest
local soundIds: { [string]: boolean } = {}
local hushGroup: SoundGroup? = nil
local hushed: { [Sound]: boolean }? = nil
local hushWatches: { RBXScriptConnection } = {}
local faderOwn: number? = nil
local hushes = 0
-- How far in the look is, 0 to 1
local shown = 0

-- How fast the character was last slowed to: what whatever it is going at
-- is slowed from
local applied = 1
-- Gravity and the jump as they are at full speed -- their own, taken again
-- whenever something else sets them -- and as they were set here
local gravityOwn, gravitySet = nil, nil
local jumpOwn, jumpSet = nil, nil

-- The most the character goes up or down at while slowed, as at full speed
-- and times the world's speed: up, its own jump (JUMP_SLACK over it, so a
-- jump is never cut short) -- RISE_MIN at the least, for one with its jump
-- turned off going up a slope -- and down, FALL_CAP
local JUMP_SLACK = 1.1
local RISE_MIN = 30
local FALL_CAP = 150

-- While slowed: every particle emitter in the world, at its own TimeScale
-- times the world's -- [emitter] = its own -- each one put there from then on
-- as it turns up, and the speed they were last put at
local emitters: { [ParticleEmitter]: number }? = nil
local emittersAdded: RBXScriptConnection? = nil
local emittersAt = 1

-- The shifter into the world bus, the first time: nothing, and the bus left
-- as it is, should it not be laid out as expected
local function shiftWorldBus(): Instance?
	if shifter then
		return shifter
	end
	local audio = SoundService:FindFirstChild("Audio")
	local busses = audio and audio:FindFirstChild("Busses")
	local bus = busses and busses:FindFirstChild("World")
	local equalizer = bus and bus:FindFirstChild("AudioEqualizer")
	local fader = bus and bus:FindFirstChild("AudioFader")
	if not (equalizer and fader) then
		return nil
	end
	local wire = nil
	for _, child in equalizer:GetChildren() do
		if child:IsA("Wire") and child.TargetInstance == fader then
			wire = child
			break
		end
	end
	if not wire then
		return nil
	end

	-- Wired out to the fader first, and only then led in, so the bus is never
	-- left going nowhere
	local made, new = pcall(Instance.new, "AudioPitchShifter")
	if not made then
		return nil
	end
	new.Name = NAME
	new.Parent = bus
	local out = Instance.new("Wire")
	out.SourceInstance = new
	out.TargetInstance = fader
	out.Parent = new
	wire.TargetInstance = new
	shifter, shiftedWire = new, wire
	return new
end

-- The world bus straight through again
local function unshiftWorldBus()
	if shiftedWire and shiftedWire.Parent then
		local bus = shifter and shifter.Parent
		local fader = bus and bus:FindFirstChild("AudioFader")
		if fader then
			shiftedWire.TargetInstance = fader
		end
	end
	if shifter then
		shifter:Destroy()
	end
	shifter, shiftedWire = nil, nil
end

-- The look `amount` of the way in: made the first time, gone again at 0
local function apply(amount: number)
	if amount <= 0 then
		if color then
			color:Destroy()
			color = nil
		end
		return
	end

	if not color then
		color = Instance.new("ColorCorrectionEffect")
		color.Name = NAME
		color.Parent = Lighting
	end
	color.Saturation = SATURATION * amount
	color.Contrast = CONTRAST * amount
	color.Brightness = BRIGHTNESS * amount
	color.TintColor = Color3.new(1, 1, 1):Lerp(TINT, amount)
end

--[=[
	The sound `level` of the way into slow motion, 0 to 1: every category's
	group -- the music's too -- pitched down and muffled, and the new audio's
	world bus pitched down with them; made the first time, gone again at 0.
	Its own sound plays in no group (hush), so it is left as it is.
]=]
local function applySound(level: number)
	if level <= 0 then
		for _, effect in soundEffects do
			effect:Destroy()
		end
		table.clear(soundEffects)
		unshiftWorldBus()
		return
	end

	if #soundEffects == 0 then
		soundController = soundController or shared("SoundController")
		for _, category in CATEGORIES do
			local group = soundController:GetGroup(category)
			for _, class in { "PitchShiftSoundEffect", "EqualizerSoundEffect" } do
				local effect = Instance.new(class)
				effect.Name = NAME
				effect.Parent = group
				table.insert(soundEffects, effect)
			end
		end
	end
	local octave = 1 + (OCTAVE - 1) * level
	for _, effect in soundEffects do
		if effect:IsA("PitchShiftSoundEffect") then
			effect.Octave = octave
		elseif effect:IsA("EqualizerSoundEffect") then
			effect.HighGain = MUFFLE_HIGH * level
			effect.MidGain = MUFFLE_MID * level
			effect.LowGain = 0
		end
	end
	local bus = shiftWorldBus()
	if bus then
		pcall(function()
			(bus :: any).Pitch = octave
		end)
	end
end

-- The controls' every move scaled to how fast the world runs
local function slowControls()
	local scripts = LocalPlayer:WaitForChild("PlayerScripts", 5)
	local module = scripts and scripts:WaitForChild("PlayerModule", 5)
	local ok, playerModule = false, nil
	if module and module:IsA("ModuleScript") then
		ok, playerModule = pcall(require, module)
	end
	local got, controls = false, nil
	if ok and playerModule then
		got, controls = pcall(playerModule.GetControls, playerModule)
	end
	if not (got and controls and type(controls.moveFunction) == "function") then
		warn("[Tutorial] no PlayerModule controls to slow -- the character walks at full speed in slow motion")
		return
	end

	local move = controls.moveFunction
	controls.moveFunction = function(player, vector, relative)
		move(player, vector * worldClock.scale(), relative)
	end
end

-- Whether `track` is one of the Animate script's paced ones (PACED)
local function isPaced(track: AnimationTrack): boolean
	local animation = track.Animation
	local holder = animation and animation.Parent
	return holder ~= nil and PACED[holder.Name] == true and holder.Parent ~= nil and holder.Parent.Name == "Animate"
end

--[=[
	Whether `emitter` slows with the world: all but a gun's -- its muzzle's, in
	first person or in a hand. A flash is meant to be gone the instant it is
	seen; held up by the slow motion, the glow at the muzzle, right in front of
	the camera, blinds.
]=]
local function slowsWithWorld(emitter: ParticleEmitter): boolean
	return emitter:FindFirstAncestor(MUZZLE) == nil
		and emitter:FindFirstAncestor(MUZZLE_FLASH) == nil
		and emitter:FindFirstAncestorOfClass("Tool") == nil
end

--[=[
	Every particle in the world at the world's speed (but a gun's flash,
	slowsWithWorld): a spark, a puff of smoke, a slime burst. Gathered as the
	world first slows, and anything new from then on as it turns up; each given
	back its own TimeScale once it is at full speed again.
]=]
local function slowParticles(scale: number)
	if scale == 1 then
		if emitters then
			for emitter, own in emitters do
				emitter.TimeScale = own
			end
			emitters = nil
		end
		if emittersAdded then
			emittersAdded:Disconnect()
			emittersAdded = nil
		end
		emittersAt = 1
		return
	end

	if not emitters then
		local found = setmetatable({}, { __mode = "k" })
		for _, descendant in workspace:GetDescendants() do
			if descendant:IsA("ParticleEmitter") and slowsWithWorld(descendant) then
				found[descendant] = descendant.TimeScale
			end
		end
		emitters = found
		emittersAt = 1
		emittersAdded = workspace.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("ParticleEmitter") and emitters and slowsWithWorld(descendant) then
				emitters[descendant] = descendant.TimeScale
				descendant.TimeScale = descendant.TimeScale * emittersAt
			end
		end)
	end

	if scale ~= emittersAt then
		emittersAt = scale
		for emitter, own in emitters do
			emitter.TimeScale = own * scale
		end
	end
end

--[=[
	The character's going up or down held to what the world's speed allows
	(JUMP_SLACK, RISE_MIN, FALL_CAP). Only what is slowed with the world is
	right in it: a jump, a fall. Anything else -- the humanoid lifting itself
	up a ledge mid-jump, off the top of a climb, a push -- kept its full
	speed under gravity this much weaker and flew off, and was thrown on
	again by as much as the world had slowed as it sped back up (the user,
	11-17: "sometimes is just fly through the map").
]=]
local function capVertical(humanoid: Humanoid, root: BasePart, scale: number)
	local jump = if humanoid.UseJumpPower
		then jumpOwn or humanoid.JumpPower
		else math.sqrt(2 * (gravityOwn or workspace.Gravity) * humanoid.JumpHeight)
	local up = scale * math.max(jump * JUMP_SLACK, RISE_MIN)
	local down = scale * FALL_CAP
	local velocity = root.AssemblyLinearVelocity
	local held = math.clamp(velocity.Y, -down, up)
	if held ~= velocity.Y then
		root.AssemblyLinearVelocity = Vector3.new(velocity.X, held, velocity.Z)
	end
end

-- The character at the world's speed this frame
local function slowCharacter()
	local scale = worldClock.scale()
	-- At full speed with nothing left to give back
	if scale == 1 and applied == 1 then
		return
	end

	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = humanoid and humanoid.RootPart

	-- Whatever it was going up or down at, as much slower (or faster again)
	-- as the world has got since last frame. Its walking is the controls'.
	if root and scale ~= applied then
		local velocity = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(velocity.X, velocity.Y * scale / applied, velocity.Z)
	end
	applied = scale

	-- Gravity at the square of the speed: a fall that much slower covers the
	-- same ground
	if workspace.Gravity ~= gravitySet then
		gravityOwn = workspace.Gravity
	end
	workspace.Gravity = gravityOwn * scale * scale
	gravitySet = workspace.Gravity

	-- The jump at the speed: as high, with gravity slowed under it. One by
	-- JumpHeight is worked out from gravity by Roblox, slowed already.
	if humanoid and humanoid.UseJumpPower then
		if humanoid.JumpPower ~= jumpSet then
			jumpOwn = humanoid.JumpPower
		end
		humanoid.JumpPower = jumpOwn * scale
		jumpSet = humanoid.JumpPower
	end

	if humanoid and root then
		capVertical(humanoid, root, scale)
	end

	-- Every animation on it -- the gun's in its hands too -- but the paced ones
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if animator then
		worldClock.slowTracks(animator, isPaced)
	end

	-- Full speed again, everything given back: taken afresh next time
	if scale == 1 then
		gravitySet, jumpSet = nil, nil
	end
end

-- Eased at both ends, as SoundController fades its groups
local function fadeVolume(instance: Instance, volume: number, seconds: number)
	TweenService:Create(instance, TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
		Volume = volume,
	}):Play()
end

-- The new audio's main fader, everything played through it on its way out:
-- the gun's shots, the hitmarker
local function mainFader(): Instance?
	local audio = SoundService:FindFirstChild("Audio")
	local fader = audio and audio:FindFirstChild("MainFader")
	return if fader and fader:IsA("AudioFader") then fader else nil
end

-- A sound of no group, but its own: into the hush group meanwhile
local function hushSound(descendant: Instance)
	if hushed and descendant:IsA("Sound") and descendant.SoundGroup == nil and not soundIds[descendant.SoundId] then
		hushed[descendant] = true
		descendant.SoundGroup = hushGroup
	end
end

--[=[
	Everything but its own sound gone quiet over HUSH_OUT, or back up over
	HUSH_IN: every category muted (SoundController), the music among them; the
	new audio's main fader down; and the sounds of no group at all -- the
	characters' footsteps -- put in a group of their own, faded with the rest,
	and let out of it again once back up.
]=]
local function hush(on: boolean)
	hushes += 1
	local this = hushes
	soundController = soundController or shared("SoundController")
	for _, category in CATEGORIES do
		soundController:SetMuted(category, on, if on then HUSH_OUT else HUSH_IN)
	end

	local fader = mainFader()
	if fader and on then
		faderOwn = faderOwn or (fader :: any).Volume
		fadeVolume(fader, 0, HUSH_OUT)
	elseif fader and faderOwn then
		fadeVolume(fader, faderOwn, HUSH_IN)
	end

	if on then
		if not hushGroup then
			local group = Instance.new("SoundGroup")
			group.Name = "SlowMotionHush"
			group.Volume = 1
			group.Parent = SoundService
			hushGroup = group
		end
		fadeVolume(hushGroup :: SoundGroup, 0, HUSH_OUT)
		if not hushed then
			hushed = setmetatable({}, { __mode = "k" })
			for _, root in { workspace, SoundService, LocalPlayer:FindFirstChildOfClass("PlayerGui") } do
				if root then
					for _, descendant in root:GetDescendants() do
						hushSound(descendant)
					end
					table.insert(hushWatches, root.DescendantAdded:Connect(hushSound))
				end
			end
		end
		return
	end

	if hushGroup then
		fadeVolume(hushGroup, 1, HUSH_IN)
	end
	task.delay(HUSH_IN, function()
		-- Hushed again since: left as it is
		if hushes ~= this then
			return
		end
		for _, watch in hushWatches do
			watch:Disconnect()
		end
		table.clear(hushWatches)
		for sound in hushed or {} do
			if sound.SoundGroup == hushGroup then
				sound.SoundGroup = nil
			end
		end
		hushed = nil
		faderOwn = nil
	end)
end

--[=[
	Its own sound on as time is told to slow, and dying away (SoundFades) as it
	is told to come back: by where it is going, not where the spring has it, so
	the spring's dip back past full speed never starts the breath again. Heard
	through the hush that comes with it.

	By the tutorial step it is slowed for (TutorialStep, TutorialConfig): none
	at all through a "Silent" one, and nothing hushed either; its breath the
	first time in a step, and its heartbeat alone each time after -- slowed
	again after a break, the breath once was enough.
]=]
local function soundFor(slowing: boolean)
	if slowing == soundOn then
		return
	end
	soundOn = slowing
	if slowing then
		local stepId = LocalPlayer:GetAttribute(STEP_ATTRIBUTE)
		local step = stepId and stepsById[stepId]
		if step and step.SlowMotion == "Silent" then
			return
		end
		local again = stepId ~= nil and stepId == soundStep
		soundStep = stepId
		soundController = soundController or shared("SoundController")
		stopSound = soundController:Loop(SOUND_KEY, SoundService, {
			throughMute = true,
			from = if again then heartbeatFrom else nil,
		})
		hushing = true
		hush(true)
		return
	end
	if stopSound then
		stopSound()
		stopSound = nil
	end
	if hushing then
		hushing = false
		hush(false)
	end
end

function tutorialSlowMotion.start()
	task.spawn(slowControls)

	-- Fetched ahead, so its breath is heard the moment time slows -- and known
	-- by its ids, so the hush passes it by
	local entry = SoundCatalog[SOUND_KEY]
	if entry then
		local ids = {}
		for _, variant in entry.Variants do
			table.insert(ids, variant.Id)
			soundIds[variant.Id] = true
			if variant.LoopRegion then
				heartbeatFrom = variant.LoopRegion[1]
			end
		end
		task.spawn(function()
			pcall(ContentProvider.PreloadAsync, ContentProvider, ids)
		end)
	end

	RunService.Heartbeat:Connect(function(dt: number)
		local slowing = worldClock.target() < 1
		soundFor(slowing)
		slowCharacter()
		slowParticles(worldClock.scale())

		-- The sound gliding in or out, along a smoothstep
		local goal = if slowing then 1 else 0
		if glide ~= goal then
			glide = if goal > glide then math.min(glide + dt / AUDIO_IN, 1) else math.max(glide - dt / AUDIO_OUT, 0)
			applySound(glide * glide * (3 - 2 * glide))
		end

		local amount = math.clamp((1 - worldClock.scale()) / math.max(1 - SLOWEST, 0.01), 0, 1)
		if amount ~= shown then
			shown = amount
			apply(amount)
		end
	end)
end

return tutorialSlowMotion
