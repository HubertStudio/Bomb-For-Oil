--!strict
---------------------------------------------------------------------
-- lerp - Simple linear interpolation animator
--
-- Copyright (c) 2025
-- Released under the MIT license.
--
-- API:
-- lerp.target(
--   Instance obj,
--   number durationSeconds,
--   dict<string, Variant> targetProperties
-- )
--
-- lerp.stop(
--   Instance obj[, string property]
-- )
--
-- lerp.completed(
--   Instance obj,
--   () -> ()
-- )
---------------------------------------------------------------------

local STRICT_RUNTIME_TYPES = true
local EPS = 1e-7

local RunService: RunService = game:GetService("RunService")
local Profiler = shared("Profiler")

-- Pseudo properties (optional niceties)
type PropertyOverride = {
	[string]: {
		class: string,
		get: (any) -> (),
		set: (any, any) -> (),
	},
}

local PSEUDO_PROPERTIES: PropertyOverride = {
	Pivot = {
		class = "PVInstance",
		get = function(inst: PVInstance)
			return inst:GetPivot()
		end,
		set = function(inst: PVInstance, value: CFrame)
			inst:PivotTo(value)
		end,
	},
	Scale = {
		class = "Model",
		get = function(inst: Model)
			return inst:GetScale()
		end,
		set = function(inst: Model, value: number)
			inst:ScaleTo(value)
		end,
	},
}

local function getProperty(instance: Instance, property: string): any
	local override = PSEUDO_PROPERTIES[property]
	if override and instance:IsA(override.class) then
		return override.get(instance)
	else
		return (instance :: any)[property]
	end
end

local function setProperty(instance: Instance, property: string, value: any)
	local override = PSEUDO_PROPERTIES[property]
	if override and instance:IsA(override.class) then
		override.set(instance, value)
	else
		(instance :: any)[property] = value
	end
end

-- Type-specific lerp helpers
local function lerpNumber(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function lerpUDim(a: UDim, b: UDim, t: number): UDim
	return UDim.new(lerpNumber(a.Scale, b.Scale, t), math.floor(lerpNumber(a.Offset, b.Offset, t) + 0.5))
end

local function lerpUDim2(a: UDim2, b: UDim2, t: number): UDim2
	return UDim2.new(
		lerpNumber(a.X.Scale, b.X.Scale, t),
		math.floor(lerpNumber(a.X.Offset, b.X.Offset, t) + 0.5),
		lerpNumber(a.Y.Scale, b.Y.Scale, t),
		math.floor(lerpNumber(a.Y.Offset, b.Y.Offset, t) + 0.5)
	)
end

local lerpImpl: { [string]: (a: any, b: any, t: number) -> any } = {
	["number"] = lerpNumber,
	["Vector2"] = function(a: Vector2, b: Vector2, t: number)
		return a:Lerp(b, t)
	end,
	["Vector3"] = function(a: Vector3, b: Vector3, t: number)
		return a:Lerp(b, t)
	end,
	["Color3"] = function(a: Color3, b: Color3, t: number)
		return a:Lerp(b, t)
	end,
	["UDim"] = lerpUDim,
	["UDim2"] = lerpUDim2,
	["CFrame"] = function(a: CFrame, b: CFrame, t: number)
		return a:Lerp(b, t)
	end,
	["NumberRange"] = function(a: NumberRange, b: NumberRange, t: number)
		return NumberRange.new(lerpNumber(a.Min, b.Min, t), lerpNumber(a.Max, b.Max, t))
	end,
	-- booleans snap at 0.5
	["boolean"] = function(a: boolean, b: boolean, t: number)
		if a == b then
			return a
		end
		return t < 0.5 and a or b
	end,
}

local function assertType(argNum: number, fnName: string, expectedType: string, value: any)
	if not expectedType:find(typeof(value)) then
		error(`bad argument #{argNum} to {fnName} ({expectedType} expected, got {typeof(value)})`, 3)
	end
end

-- Animation state
type PropAnim = {
	start: any,
	goal: any,
	elapsed: number,
	duration: number,
	typ: string,
}

local anim_other: { [Instance]: { [string]: PropAnim } } = {}
local anim_render: { [Instance]: { [string]: PropAnim } } = {}
local completedCallbacks: { [Instance]: { () -> () } } = {}

local function stepBucket(bucket: { [Instance]: { [string]: PropAnim } }, dt: number)
	for inst, props in bucket do
		for name, rec in props do
			rec.elapsed += dt
			local t = rec.duration <= 0 and 1 or math.clamp(rec.elapsed / rec.duration, 0, 1)

			local lerpFn = lerpImpl[rec.typ]
			if not lerpFn then
				-- fallback: direct set at end if unsupported
				if t >= 1 then
					setProperty(inst, name, rec.goal)
					props[name] = nil
				end
			else
				local value = (t >= 1) and rec.goal or lerpFn(rec.start, rec.goal, t)
				setProperty(inst, name, value)
				if t >= 1 - EPS then
					props[name] = nil
				end
			end
		end

		if not next(props) then
			bucket[inst] = nil
			local callbacks = completedCallbacks[inst]
			if callbacks then
				completedCallbacks[inst] = nil
				for _, cb in callbacks do
					task.spawn(cb)
				end
			end
		end
	end
end

RunService.PreSimulation:Connect(Profiler.wrap("Lerp tweens", function(dt)
	stepBucket(anim_other, dt)
end))

RunService.PostSimulation:Connect(Profiler.wrap("Lerp tweens (render)", function(dt)
	stepBucket(anim_render, dt)
end))

local function pickBucket(instance: Instance)
	-- animate Camera on PostSimulation to avoid visible latency
	return instance:IsA("Camera") and anim_render or anim_other
end

local lerp = {}

function lerp.target(instance: Instance, duration: number, properties: { [string]: any })
	if STRICT_RUNTIME_TYPES then
		assertType(1, "lerp.target", "Instance", instance)
		assertType(2, "lerp.target", "number", duration)
		assertType(3, "lerp.target", "table", properties)
	end

	if duration ~= duration or duration < 0 then
		error(("expected duration >= 0; got %.3f"):format(duration), 2)
	end

	local bucket = pickBucket(instance)
	local state = bucket[instance]
	if not state then
		state = {}
		bucket[instance] = state
	end

	for propName, goal in properties do
		local current = getProperty(instance, propName)

		if STRICT_RUNTIME_TYPES and typeof(goal) ~= typeof(current) then
			error(`bad property {propName} to lerp.target ({typeof(current)} expected, got {typeof(goal)})`, 2)
		end

		-- instantaneous if duration is 0 or infinity equivalent
		if duration == 0 or duration == math.huge then
			setProperty(instance, propName, goal)
			state[propName] = nil
		else
			state[propName] = {
				start = current,
				goal = goal,
				elapsed = 0,
				duration = duration,
				typ = typeof(goal),
			}
		end
	end

	if not next(state) then
		bucket[instance] = nil
	end
end

function lerp.stop(instance: Instance, property: string?)
	if STRICT_RUNTIME_TYPES then
		assertType(1, "lerp.stop", "Instance", instance)
		assertType(2, "lerp.stop", "string|nil", property)
	end

	if property then
		local s = anim_other[instance] or anim_render[instance]
		if s then
			s[property] = nil
		end
	else
		anim_other[instance] = nil
		anim_render[instance] = nil
	end
end

function lerp.completed(instance: Instance, callback: () -> ())
	if STRICT_RUNTIME_TYPES then
		assertType(1, "lerp.completed", "Instance", instance)
		assertType(2, "lerp.completed", "function", callback)
	end

	local list = completedCallbacks[instance]
	if list then
		table.insert(list, callback)
	else
		completedCallbacks[instance] = { callback }
	end
end

return table.freeze(lerp)
