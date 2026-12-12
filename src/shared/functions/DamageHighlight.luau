local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")
-- The camera to judge a zombie by: the player's own, or the Tesla Tower
-- video's for its zombies (viewCamera)
local viewCamera = shared("viewCamera")

local Spr = shared("Spr")
-- The red flash fades at the world's speed, slowed in slow motion. The
-- electric strobe keeps real time, with the shock it belongs to.
local worldClock = shared("worldClock")

local HIGHLIGHT_NAME = "DamageHighlight"

-- The flash is there the instant the hit lands, at full strength, then fades
-- away on the spring. A hit that arrives while one is still fading restarts
-- it, so rapid fire reads as repeated strikes instead of one long stain.
local FILL_COLOR = Color3.fromRGB(255, 60, 60)
local FILL_STRONG = 0.6 -- on the hit
local FILL_GONE = 1 -- faded out

-- No outline. Highlight draws one at a fixed screen-space width with no way to
-- thin it, and at these sizes it read as a border rather than an edge -- so the
-- flash is the fill alone.
local OUTLINE_TRANSPARENCY = 1

-- How it fades out. Frequency is what sets the speed -- the same easing the
-- flash used to come in with, so it goes the way it used to arrive.
local DAMPING = 0.723
local FREQUENCY = 1.5

-- By distance from the camera: the faded flash up close; past SIMPLE_DISTANCE
-- just on, at full strength, and off again SIMPLE_TIME later -- no spring;
-- past NONE_DISTANCE no flash at all
local SIMPLE_DISTANCE = 70
local NONE_DISTANCE = 150
local SIMPLE_TIME = 0.15

-- Electrocuted (Shock): an electric-blue strobe instead of the red flash, for
-- as long as the shock lasts -- mostly on and off in turn, now and then held
-- for a step -- fading out over its end. Past SIMPLE_DISTANCE the simple flash,
-- in blue; past NONE_DISTANCE nothing, as for a hit.
local SHOCK_COLOR = Color3.fromRGB(150, 225, 255)
local SHOCK_BRIGHT = 0.15
local SHOCK_DIM = 0.7
local SHOCK_RATE = 22 -- strobe steps a second
local SHOCK_FADE = 0.15 -- seconds at the end it fades out over

--[=[
	Which flash is currently running on each highlight.

	Weak keys, so a highlight going away with its zombie takes its entry with
	it -- three hundred zombies a night would otherwise leave three hundred
	entries behind by morning.
]=]
local flashes = setmetatable({}, { __mode = "k" })

-- [highlight] = the strobe running on it. Cleared when it ends, which is never
-- more than a shock's length away, so these do not outlive their zombies.
local shocks: { [Highlight]: any } = {}
local shockConnection: RBXScriptConnection? = nil

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

local function getHighlight(model: Model): Highlight
	local found = model:FindFirstChild(HIGHLIGHT_NAME)
	if found and found:IsA("Highlight") then
		return found
	end

	local highlight = Instance.new("Highlight")
	highlight.Name = HIGHLIGHT_NAME
	highlight.FillColor = FILL_COLOR
	highlight.OutlineTransparency = OUTLINE_TRANSPARENCY
	highlight.Parent = model
	return highlight
end

local function distanceTo(model: Model): number
	local at = model:GetPivot().Position
	local camera = viewCamera.get(at)
	return if camera then (at - camera.CFrame.Position).Magnitude else 0
end

local DamageHighlight = {}

-- Briefly flashes the model so a hit reads on screen. Reuses an existing
-- highlight rather than stacking one per hit, and bails if the model is gone.
function DamageHighlight.Apply(model: Model?)
	if not model or not model:IsDescendantOf(workspace) then
		return
	end

	local away = distanceTo(model)
	if away > NONE_DISTANCE then
		return
	end

	local highlight = getHighlight(model)

	-- Being electrocuted: the strobe is the flash. The arc's own damage comes
	-- in as an ordinary hit, and a red flash over the blue would cut it short.
	if shocks[highlight] then
		return
	end

	-- Stopped before the value is set, or the spring still running from the last
	-- hit carries on from where it was and pulls against this one
	Spr.stop(highlight, "FillTransparency")

	-- On at full strength the instant it is hit
	highlight.FillTransparency = FILL_STRONG
	highlight.Enabled = true

	-- Each flash carries a token so the completion below can tell whether it is
	-- still the one that is running
	local token = (flashes[highlight] or 0) + 1
	flashes[highlight] = token

	-- Far off: on, then simply off again
	if away > SIMPLE_DISTANCE then
		worldClock.delay(SIMPLE_TIME, function()
			if flashes[highlight] == token and highlight.Parent then
				highlight.Enabled = false
			end
		end)
		return
	end

	-- Then fading away, and switched off once it has -- the spring as much
	-- slower as the world is as it starts
	Spr.target(highlight, DAMPING, FREQUENCY * worldClock.scale(), { FillTransparency = FILL_GONE })

	Spr.completed(highlight, function()
		-- Hit again since this flash started, so the newer one owns it now
		if flashes[highlight] ~= token then
			return
		end

		if highlight.Parent then
			highlight.Enabled = false
		end
	end)
end

local function stepShocks()
	local now = os.clock()

	for highlight, shock in shocks do
		local t = now - shock.start
		if t >= shock.duration or not highlight.Parent then
			-- Handed back to the red flash, switched off
			shocks[highlight] = nil
			highlight.FillColor = FILL_COLOR
			highlight.FillTransparency = FILL_GONE
			highlight.Enabled = false
			continue
		end

		if shock.simple then
			continue
		end

		local step = math.floor(t * SHOCK_RATE)
		local on = (step % 2 == 0) ~= (math.noise(shock.seed, step * 0.618 + 0.3, 0.7) > 0.2)
		local level = if on then SHOCK_BRIGHT else SHOCK_DIM
		level += (1 - level) * smoothstep((t - (shock.duration - SHOCK_FADE)) / SHOCK_FADE)

		-- Only written when it changes: it holds for a step at a time
		if level ~= shock.shown then
			shock.shown = level
			highlight.FillTransparency = level
		end
	end

	if next(shocks) == nil and shockConnection then
		shockConnection:Disconnect()
		shockConnection = nil
	end
end

--[=[
	Strobes the model electric blue for `duration` seconds: it is being
	electrocuted (see Electrocution). Takes the highlight over from a red flash
	still fading, and holds off new ones until it is done. Struck again while
	strobing, it carries on from now.
]=]
function DamageHighlight.Shock(model: Model?, duration: number)
	if not model or not model:IsDescendantOf(workspace) then
		return
	end

	local away = distanceTo(model)
	if away > NONE_DISTANCE then
		return
	end

	local highlight = getHighlight(model)

	-- The red flash's spring let go of, and its completion told it no longer
	-- owns the highlight, so it does not switch the strobe off halfway
	Spr.stop(highlight, "FillTransparency")
	flashes[highlight] = (flashes[highlight] or 0) + 1

	highlight.FillColor = SHOCK_COLOR
	highlight.FillTransparency = SHOCK_BRIGHT
	highlight.Enabled = true

	local simple = away > SIMPLE_DISTANCE
	shocks[highlight] = {
		start = os.clock(),
		duration = if simple then math.min(SIMPLE_TIME, duration) else duration,
		simple = simple,
		seed = math.random() * 100,
		shown = SHOCK_BRIGHT,
	}

	if not shockConnection then
		shockConnection = RunService.Heartbeat:Connect(Profiler.wrap("FX.DamageShock", stepShocks))
	end
end

return DamageHighlight
