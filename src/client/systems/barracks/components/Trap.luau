--!nonstrict

--[=[
	The game's explosion: the bomb VFX and its sound, played at a position.

	One implementation for everything that blows up. A thrown bomb landing and a
	trap going off are the same event to a player, and were two separate pieces
	of code before this.

	Client side by nature -- it clones into workspace and plays a sound. The
	server decides that something exploded and sends the position; this is what
	happens when it arrives.
]=]

local ReplicatedStorage = shared("ReplicatedStorage")
local ContentProvider = shared("ContentProvider")
local SoundController = shared("SoundController")

local VFX_NAME = "BombVFX"
local SOUND_NAME = "BOMBEXPLOSION"

-- The window the explosion was previously streamed over. Now only the yardstick
-- for how many particles each emitter is worth, since they all go at once.
local VFX_LIFETIME = 0.5

-- Floor on the burst, so an emitter left at Rate 0 still contributes rather than
-- being silently dead the way it is when merely enabled
local MIN_BURST = 1

-- Slack on the teardown, so the last particle is not cut a frame short
local TEARDOWN_MARGIN = 0.1

-- Cap, so one emitter with an enormous Lifetime cannot leave the model in the
-- world indefinitely
local MAX_PARTICLE_LIFETIME = 4

-- Long enough for the sound to finish before it cleans itself up
local SOUND_LIFETIME = 1

-- How long to wait for the assets to replicate before giving up on preloading.
-- Generous: on a heavy place ReplicatedStorage arrives well after the first
-- scripts run, and this thread is not holding anything up while it waits.
local ASSET_WAIT = 30

-- What an explosion is worth by how far it is from the camera: the share of
-- its burst drawn and of its sound's volume, both, out to `within` studs.
-- Nearest band first. Beyond the last one it is neither drawn nor heard -- a
-- line of mortars across the map used to cost a full effect per shell however
-- far off it landed.
local DISTANCE_BANDS = {
	{ within = 70, share = 1 },
	{ within = 100, share = 0.65 },
	{ within = 150, share = 0.4 },
	{ within = 200, share = 0.2 },
}

-- No two bangs closer together than SOUND_GAP seconds: a volley landing at
-- once is one loud bang rather than a stack of the same sound played over itself
local SOUND_GAP = 0.08

-- The share of an explosion `away` studs off is worth, or nil past them all
local function shareAt(away: number): number?
	for _, band in DISTANCE_BANDS do
		if away <= band.within then
			return band.share
		end
	end
	return nil
end

-- Most explosions drawn at once. Past it, a new one is skipped rather than
-- piling more particles onto a screen already full of them.
local MAX_LIVE = 12

local Trap = {}

local preloaded = false

--[=[
	Effects kept for reuse rather than cloned and destroyed per explosion.

	Each is the cloned model with what playing it needs worked out once: its
	emitters and how many each emits, and how long its longest particle lives.
	One is taken off `spare`, moved, burst, and put back once its particles have
	all gone -- so a steady rain of shells reuses the same handful of models and
	never walks a model's descendants again.
]=]
local spare = {}
local live = 0
local lastSound = -math.huge

--[=[
	Pulls the explosion's textures down before one is needed.

	A ParticleEmitter's texture is not fetched until the first particle wants to
	draw, and on a place with a real map the content queue is busy with the map
	when the first bang goes off -- so the effect arrives late however promptly
	it was told to play. This is what makes the first explosion look like every
	other one.

	Runs on its own thread and yields freely there: PreloadAsync blocks until
	every asset is down, and the caller must not wait for that.

	Idempotent, so it does not matter how many callers ask.
]=]
function Trap.Preload()
	if preloaded then
		return
	end
	preloaded = true

	task.spawn(function()
		local assets = ReplicatedStorage:WaitForChild("Assets", ASSET_WAIT)
		local vfxFolder = assets and assets:WaitForChild("VFX", ASSET_WAIT)

		if not vfxFolder then
			warn("Trap: no Assets.VFX to preload -- effects will load on first use")
			return
		end

		-- The whole folder rather than the one bomb: PreloadAsync walks
		-- descendants, and every effect in there has the same problem.
		ContentProvider:PreloadAsync({ vfxFolder })
	end)
end

--[=[
	A fresh effect to keep: the template cloned and readied once -- out of every
	collision and query, its emitters switched off and their burst sizes taken.
]=]
local function buildEffect(template: Instance)
	local vfx = template:Clone()

	-- Pure effect: nothing should ever land on it, walk into it or be hit by
	-- it. Without this its parts are in every raycast for as long as it lasts,
	-- and an explosion sits exactly where a crowd -- or a bomber -- just died:
	-- the bones they drop took its parts for the ground and came to rest on
	-- top of the blast, raised and tilted, instead of on the floor.
	for _, descendant in vfx:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
		end
	end
	if vfx:IsA("BasePart") then
		vfx.CanCollide = false
		vfx.CanQuery = false
		vfx.CanTouch = false
	end

	-- Emitted in one go rather than streamed.
	--
	-- Every emitter in this template is rate based, so enabling one produces its
	-- first particle 1/Rate seconds later -- between a seventh and half a second
	-- here, and worst on the big slow sprites that carry the explosion. The model
	-- is in the workspace on time and simply has nothing in it yet, which reads
	-- as the whole effect arriving late.
	--
	-- Emit does not wait for that: the particles exist on the frame it is called.
	-- The count is what each emitter would have produced over VFX_LIFETIME had it
	-- streamed, so the blast looks as it always did and merely happens at the
	-- moment of the bang. An EmitCount attribute on an emitter overrides its
	-- share, for one that should be denser or thinner than its rate implies.
	--
	-- Switched off first, because this template ships with them ON -- a clone
	-- starts streaming the moment it is parented, and that would run underneath
	-- the burst.
	local longest = 0
	local emitters = {}

	for _, descendant in vfx:GetDescendants() do
		if descendant:IsA("ParticleEmitter") then
			descendant.Enabled = false

			local count = descendant:GetAttribute("EmitCount")
			if type(count) ~= "number" then
				count = math.max(math.round(descendant.Rate * VFX_LIFETIME), MIN_BURST)
			end

			table.insert(emitters, { emitter = descendant, count = count })
			longest = math.max(longest, descendant.Lifetime.Max)
		end
	end

	return {
		model = vfx,
		emitters = emitters,
		-- Kept until the slowest sprite has finished rather than a fixed half
		-- second, which cut them off mid-flight
		lifetime = math.min(longest, MAX_PARTICLE_LIFETIME) + TEARDOWN_MARGIN,
	}
end

function Trap.Play(position: Vector3)
	local camera = workspace.CurrentCamera
	local away = if camera then (position - camera.CFrame.Position).Magnitude else 0

	-- Past the furthest band: neither seen nor heard
	local share = shareAt(away)
	if not share then
		return
	end

	-- The bang, quieter the further off, unless it would stack right on the
	-- last one -- whether or not the effect is drawn
	local now = os.clock()
	if now - lastSound >= SOUND_GAP then
		lastSound = now
		local sound = SoundController:GetSound(SOUND_NAME)
		sound:SetVolume(sound.Sound.Volume * share)
		-- A deeper one (SoundPitches) plays slower: given as much longer, so
		-- it is heard as far through as any other
		sound:Play():DestroyIn(SOUND_LIFETIME / sound.Sound.PlaybackSpeed)
	end

	-- The screen already full of them: not drawn
	if live >= MAX_LIVE then
		return
	end

	local effect = table.remove(spare)
	if not effect then
		local vfxFolder = ReplicatedStorage.Assets:FindFirstChild("VFX")
		local template = vfxFolder and vfxFolder:FindFirstChild(VFX_NAME)

		if not template then
			warn(("Trap: Assets.VFX.%s not found"):format(VFX_NAME))
			return
		end
		effect = buildEffect(template)
	end

	local vfx = effect.model
	vfx:PivotTo(CFrame.new(position))
	vfx.Parent = workspace

	-- The whole burst up close, a smaller share of it the further out, where
	-- fewer particles read the same
	for _, entry in effect.emitters do
		if entry.emitter.Parent then
			entry.emitter:Emit(math.max(math.round(entry.count * share), MIN_BURST))
		end
	end

	live += 1

	-- Put away once its particles have all gone, ready for the next explosion.
	-- Nothing is emitting by then, so there is nothing to switch off first.
	task.delay(effect.lifetime, function()
		live -= 1
		vfx.Parent = nil
		table.insert(spare, effect)
	end)
end

return Trap
