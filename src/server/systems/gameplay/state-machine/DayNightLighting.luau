--!nonstrict

--[=[
	The lighting of the day and of the night, as laid out in Lighting (the
	user, 12-02: "use the attributes in it and also the children that it has
	based on daytime/nightime"): a Configuration for each, Day_LightingSetup
	and Night_LightingSetup. Its attributes are the Lighting's own properties
	by name -- Ambient, Brightness, ClockTime, ColorShift_Top, GlobalShadows
	and the rest -- and its children what shows by then: the Sky, the
	Atmosphere, the post effects (Bloom, ColorCorrection, SunRays ...) and
	Clouds. Anything else in it -- its VFX (VFX_Day) -- is left out (the
	user, 12-02: "remove the vfx placing, just igonre the vfx").

	The setups are patterns only: taken out of Lighting into ServerStorage
	(STORE_NAME) the first time either is wanted, so nothing in either shows
	by being there, and copies of the one in force put where each kind works
	-- the sky, the air and the post effects into Lighting, Clouds onto the
	Terrain.

	  DayNightLighting.set(state)            "Day" or "Night", at once
	  DayNightLighting.fade(state, seconds)  over that long: every property
	      eased there, the clock the short way round as it always went; the
	      air and the post effects eased from one setup's to the other's --
	      one only the old setup has eased out to nothing and gone, one only
	      the new has eased in from nothing -- and what cannot be eased (the
	      sky, a true or false) changed over halfway through.

	A setup with no ClockTime of its own is at DayNightConfig's clockTime.
	Done on the server: Lighting and what is in it reach every player, one
	joining later included, as they stand.
]=]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")

local DayNightConfig = shared("DayNightConfig")

local DayNightLighting = {}

local STATES = { "Day", "Night" }
-- A state's setup in Lighting: its name and this
local SETUP_SUFFIX = "_LightingSetup"
-- Where the setups are kept once out of Lighting
local STORE_NAME = "LightingSetups"

-- What each kind of child eases, and its values at nothing: coming in, it
-- starts there; going, it ends there and is gone
local EASED = {
	Atmosphere = {
		props = { "Density", "Offset", "Color", "Decay", "Glare", "Haze" },
		none = { Density = 0, Glare = 0, Haze = 0 },
	},
	BloomEffect = {
		props = { "Intensity", "Size", "Threshold" },
		none = { Intensity = 0 },
	},
	ColorCorrectionEffect = {
		props = { "Brightness", "Contrast", "Saturation", "TintColor" },
		none = { Brightness = 0, Contrast = 0, Saturation = 0, TintColor = Color3.new(1, 1, 1) },
	},
	SunRaysEffect = {
		props = { "Intensity", "Spread" },
		none = { Intensity = 0 },
	},
	BlurEffect = {
		props = { "Size" },
		none = { Size = 0 },
	},
	DepthOfFieldEffect = {
		props = { "FarIntensity", "FocusDistance", "InFocusRadius", "NearIntensity" },
		none = { FarIntensity = 0, NearIntensity = 0 },
	},
	Clouds = {
		props = { "Cover", "Density", "Color" },
		none = { Cover = 0, Density = 0 },
	},
}

-- [state] = its setup, once out of Lighting
local setups: { [string]: Instance } = {}
-- Setups looked for and not there, and properties the Lighting or a child
-- would not take: each said once
local missing: { [string]: boolean } = {}
local refused: { [string]: boolean } = {}

-- The copies of the setup in force (or being faded to), and those of the one
-- before still on their way out
local live: { Instance } = {}
local leaving: { Instance } = {}

-- Bumped by every set and fade: a fade cut short stops writing
local generation = 0

local function store(): Folder
	local folder = ServerStorage:FindFirstChild(STORE_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = STORE_NAME
		folder.Parent = ServerStorage
	end
	return folder
end

-- Both setups out of Lighting the first time either is wanted (patterns only)
local function takeOut()
	for _, state in STATES do
		if setups[state] or missing[state] then
			continue
		end
		local name = state .. SETUP_SUFFIX
		local setup = Lighting:FindFirstChild(name)
		if setup then
			setup.Parent = store()
			setups[state] = setup
		else
			missing[state] = true
			warn(
				("[DayNightLighting] no %s in Lighting: the %s keeps the lighting it finds, but for the clock"):format(
					name,
					string.lower(state)
				)
			)
		end
	end
end

-- The Lighting's properties for `state`: its setup's attributes, and the
-- clock at DayNightConfig's when the setup sets none
local function lightingFor(state: string): { [string]: any }
	local values = {}
	local setup = setups[state]
	if setup then
		for name, value in setup:GetAttributes() do
			values[name] = value
		end
	end
	if values.ClockTime == nil then
		local config = DayNightConfig[state]
		values.ClockTime = config and config.clockTime
	end
	return values
end

local function refuse(instance: Instance, name: string)
	local key = instance.ClassName .. "." .. name
	if not refused[key] then
		refused[key] = true
		warn(("[DayNightLighting] %s would not take %s: left out"):format(instance.ClassName, name))
	end
end

-- `instance`'s `name`, or nil for one it has not
local function read(instance: Instance, name: string): any
	local target: any = instance
	local ok, value = pcall(function()
		return target[name]
	end)
	if not ok then
		refuse(instance, name)
		return nil
	end
	return value
end

local function write(instance: Instance, name: string, value: any)
	local target: any = instance
	local ok = pcall(function()
		target[name] = value
	end)
	if not ok then
		refuse(instance, name)
	end
end

-- `from` eased `alpha` of the way to `to`: numbers and colours, and anything
-- else -- a true or false -- changed over halfway
local function blend(from: any, to: any, alpha: number): any
	if type(from) == "number" and type(to) == "number" then
		return from + (to - from) * alpha
	end
	if typeof(from) == "Color3" and typeof(to) == "Color3" then
		return from:Lerp(to, alpha)
	end
	return if alpha < 0.5 then from else to
end

-- The clock eased the short way round the day
local function blendClock(from: number, to: number, alpha: number): number
	local delta = to - from
	if delta > 12 then
		delta -= 24
	elseif delta < -12 then
		delta += 24
	end
	return (from + delta * alpha) % 24
end

-- The sky, the air and the post effects: in force only straight in Lighting
local function isAir(instance: Instance): boolean
	return instance:IsA("PostEffect") or instance:IsA("Sky") or instance:IsA("Atmosphere")
end

-- Where a setup's child works, or nil for one that is left out (VFX)
local function homeOf(instance: Instance): Instance?
	if isAir(instance) then
		return Lighting
	end
	if instance:IsA("Clouds") then
		return workspace.Terrain
	end
	return nil
end

-- A setup's children that are put out: all but what is left out (homeOf)
local function placed(setup: Instance): { Instance }
	local children = {}
	for _, child in setup:GetChildren() do
		if homeOf(child) then
			table.insert(children, child)
		end
	end
	return children
end

-- Whether `instance` is switched off and on (post effects, clouds), and on
local function switchable(instance: Instance): boolean
	return instance:IsA("PostEffect") or instance:IsA("Clouds")
end
local function isOn(instance: Instance): boolean
	return not switchable(instance) or (instance :: any).Enabled
end

-- What `spec` eases on `instance`, as it is -- or at nothing, `none`
local function valuesOf(instance: Instance, spec, none: boolean): { [string]: any }
	local values = {}
	for _, name in spec.props do
		local value = if none then spec.none[name] else nil
		if value == nil then
			value = read(instance, name)
		end
		values[name] = value
	end
	return values
end

-- What was on its way out of a fade cut short, gone at once
local function flushLeaving()
	for _, copy in leaving do
		copy:Destroy()
	end
	table.clear(leaving)
end

function DayNightLighting.set(state: string)
	takeOut()
	generation += 1
	flushLeaving()
	for name, value in lightingFor(state) do
		write(Lighting, name, value)
	end
	local setup = setups[state]
	if not setup then
		return
	end
	for _, copy in live do
		copy:Destroy()
	end
	table.clear(live)
	for _, pattern in placed(setup) do
		local copy = pattern:Clone()
		if copy then
			copy.Parent = homeOf(copy)
			table.insert(live, copy)
		end
	end
end

function DayNightLighting.fade(state: string, duration: number)
	takeOut()
	generation += 1
	local mine = generation
	flushLeaving()

	-- Eased every frame: { instance, name, from, to, clock }
	local tracks = {}
	local function track(instance: Instance, name: string, from: any, to: any, clock: boolean?)
		if from ~= nil and to ~= nil and from ~= to then
			table.insert(tracks, { instance = instance, name = name, from = from, to = to, clock = clock })
		end
	end
	-- Done halfway through, and at the end
	local halfway: { () -> () } = {}
	local finally: { () -> () } = {}

	for name, to in lightingFor(state) do
		local from = read(Lighting, name)
		track(Lighting, name, from, to, name == "ClockTime" and type(from) == "number" and type(to) == "number")
	end

	local setup = setups[state]
	if setup then
		-- The copies in force: those that ease, to be eased on into the new
		-- setup's, and the rest, to go. One a fade cut short had yet to put
		-- out goes now.
		local eased, others = {}, {}
		for _, copy in live do
			if not copy.Parent then
				copy:Destroy()
			elseif EASED[copy.ClassName] then
				table.insert(eased, copy)
			else
				table.insert(others, copy)
			end
		end
		table.clear(live)

		local patterns, incoming = {}, {}
		for _, pattern in placed(setup) do
			table.insert(if EASED[pattern.ClassName] then patterns else incoming, pattern)
		end

		-- Each easing pattern with the copy in force it takes over from: the
		-- same kind and name, or else the same kind
		local partner = {}
		for _, sameName in { true, false } do
			for _, pattern in patterns do
				if partner[pattern] then
					continue
				end
				for index, copy in eased do
					if copy.ClassName == pattern.ClassName and (not sameName or copy.Name == pattern.Name) then
						partner[pattern] = copy
						table.remove(eased, index)
						break
					end
				end
			end
		end

		for _, pattern in patterns do
			local spec = EASED[pattern.ClassName]
			local willBeOn = isOn(pattern)
			local copy = partner[pattern]
			local from
			if copy then
				from = valuesOf(copy, spec, not isOn(copy))
			else
				-- In from nothing
				copy = pattern:Clone()
				from = valuesOf(pattern, spec, true)
			end
			if copy then
				local wasOn = partner[pattern] ~= nil and isOn(copy)
				for name, value in from do
					write(copy, name, value)
				end
				if switchable(copy) then
					-- On through the fade if on at either end of it
					(copy :: any).Enabled = wasOn or willBeOn
				end
				if not copy.Parent then
					copy.Parent = homeOf(copy)
				end
				local to = valuesOf(pattern, spec, not willBeOn)
				for name, value in from do
					track(copy, name, value, to[name])
				end
				local name = pattern.Name
				table.insert(finally, function()
					if switchable(copy) then
						(copy :: any).Enabled = willBeOn
					end
					copy.Name = name
				end)
				table.insert(live, copy)
			end
		end

		-- Only the old setup's: eased out to nothing, and gone at the end
		for _, copy in eased do
			local spec = EASED[copy.ClassName]
			local from = valuesOf(copy, spec, not isOn(copy))
			local to = valuesOf(copy, spec, true)
			for name, value in from do
				track(copy, name, value, to[name])
			end
			table.insert(leaving, copy)
		end

		-- What cannot be eased -- the sky: the old one gone and the new one
		-- in halfway
		for _, copy in others do
			table.insert(leaving, copy)
			table.insert(halfway, function()
				copy:Destroy()
			end)
		end
		for _, pattern in incoming do
			local copy = pattern:Clone()
			if copy then
				table.insert(live, copy)
				table.insert(halfway, function()
					copy.Parent = homeOf(copy)
				end)
			end
		end
	end

	task.spawn(function()
		local start = os.clock()
		local pastHalf = false
		while generation == mine do
			local t = if duration > 0 then math.min((os.clock() - start) / duration, 1) else 1
			local alpha = TweenService:GetValue(t, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			for _, entry in tracks do
				if entry.instance.Parent then
					local value = if entry.clock
						then blendClock(entry.from, entry.to, alpha)
						else blend(entry.from, entry.to, alpha)
					write(entry.instance, entry.name, value)
				end
			end
			if not pastHalf and t >= 0.5 then
				pastHalf = true
				for _, fn in halfway do
					fn()
				end
			end
			if t >= 1 then
				for _, fn in finally do
					fn()
				end
				flushLeaving()
				return
			end
			RunService.Heartbeat:Wait()
		end
	end)
end

return DayNightLighting
