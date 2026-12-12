--[[
	CutscenePlayer (client)

	Plays Moon Animator 2 data served by ServerScriptService.CutsceneServer:
	  * Camera item      -> workspace.CurrentCamera CFrame / FieldOfView
	  * Rig items        -> Motor6D.Transform  (Transform = key:Inverse() * C1)
	  * Other items      -> plain property tracks (Transparency, Enabled, ColorCorrection...)
	  * Marker track     -> `shared.vfx.<fn>(<instance path>)` calls

	Usage:
		local player = CutscenePlayer.new(data, roots)
		player:Play()
		player.Finished:Wait()
		player:Stop()  -- skip; restores everything it touched

	`roots` (optional): the scene's own instances put into the workspace for it, by name --
	what a path into the workspace (workspace.<name>...) finds first, ahead of anything of
	the world's with the same name. The Cutscene place's world is the tutorial's, which has
	a TemplateR6 of its own standing in it, the name of one of the scene's stand-ins, and its
	map in workspace.mao, not workspace.Map, where the markers look for the scene's props.
]]

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local RESOLVE_TIMEOUT = 5
-- Moon Animator helper rigs that should not be visible on screen.
local HIDDEN_HELPER_RIGS = { Cam = true }

local CutscenePlayer = {}
CutscenePlayer.__index = CutscenePlayer

------------------------------------------------------------------------
-- VFX helpers used by the Moon marker track (shared.vfx.emit(...))
------------------------------------------------------------------------
local function emitEmitter(emitter: ParticleEmitter)
	local count = emitter:GetAttribute("EmitCount")
	local delay = emitter:GetAttribute("EmitDelay") or 0
	local duration = emitter:GetAttribute("EmitDuration") or 0
	if count == nil and duration == 0 then
		count = 10
	end
	task.delay(delay, function()
		if count and count > 0 then
			emitter:Emit(count)
		end
		if duration > 0 then
			emitter.Enabled = true
			task.delay(duration, function()
				emitter.Enabled = false
			end)
		end
	end)
end

shared.vfx = shared.vfx or {}
shared.vfx.emit = shared.vfx.emit or function(target: Instance?)
	if not target then
		return
	end
	if target:IsA("ParticleEmitter") then
		emitEmitter(target)
	end
	for _, d in target:GetDescendants() do
		if d:IsA("ParticleEmitter") then
			emitEmitter(d)
		end
	end
end

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------
local function resolvePath(names: { string }, roots: { [string]: Instance }?): Instance?
	local cur: Instance? = game
	for i = 2, #names do
		local name = names[i]
		if cur == Workspace and name == "CurrentCamera" then
			cur = Workspace.CurrentCamera
		elseif cur == Workspace and roots and roots[name] then
			-- The scene's own, ahead of the world's
			cur = roots[name]
		elseif cur == game then
			cur = game:FindFirstChild(name)
		else
			cur = (cur :: Instance):FindFirstChild(name) or (cur :: Instance):WaitForChild(name, RESOLVE_TIMEOUT)
		end
		if not cur then
			return nil
		end
	end
	return cur
end

-- Resolves a Lua-ish path expression like workspace.Map.VFX["Button Push"]
local function resolveExpression(expr: string, roots: { [string]: Instance }?): Instance?
	local root, rest = string.match(expr, "^%s*([%a_]+)(.-)%s*$")
	local cur: Instance?
	if root == "workspace" or root == "Workspace" then
		cur = Workspace
	elseif root == "game" then
		cur = game
	else
		return nil
	end
	while rest and rest ~= "" do
		local name, r = string.match(rest, "^%.([%w_]+)(.*)$")
		if not name then
			name, r = string.match(rest, '^%[%s*"(.-)"%s*%](.*)$')
		end
		if not name then
			name, r = string.match(rest, "^%[%s*'(.-)'%s*%](.*)$")
		end
		if not name or not cur then
			return nil
		end
		if cur == Workspace and roots and roots[name] then
			cur = roots[name]
		else
			cur = (cur :: Instance):FindFirstChild(name)
		end
		rest = r
	end
	return cur
end

local function runMarker(code: string, roots: { [string]: Instance }?)
	local ns, fn, arg = string.match(code, "^%s*shared%.([%w_]+)%.([%w_]+)%((.*)%)%s*;?%s*$")
	local lib = ns and shared[ns]
	local handler = lib and lib[fn]
	if type(handler) ~= "function" then
		warn("[Cutscene] Unsupported marker code: " .. code)
		return
	end
	local target = resolveExpression(arg, roots)
	if not target then
		warn("[Cutscene] Marker target not found: " .. arg)
	end
	task.spawn(handler, target)
end

local function lerpValue(a: any, b: any, t: number): any
	local ty = typeof(a)
	if ty == "number" then
		return a + (b - a) * t
	elseif ty == "CFrame" or ty == "Vector3" or ty == "Color3" or ty == "UDim2" or ty == "Vector2" then
		return a:Lerp(b, t)
	end
	return a -- booleans, strings, enums: stepped
end

local easeCache: { [string]: any } = {}
local function easeAlpha(ease: string, t: number): number
	if ease == "Linear" or ease == "" then
		return t
	end
	local cached = easeCache[ease]
	if cached == nil then
		local styleName, dirName = string.match(ease, "^([^/]+)/?(.*)$")
		local okS, style = pcall(function()
			return (Enum.EasingStyle :: any)[styleName]
		end)
		local okD, dir = pcall(function()
			return (Enum.EasingDirection :: any)[dirName ~= "" and dirName or "Out"]
		end)
		cached = if okS and style then { style, if okD and dir then dir else Enum.EasingDirection.Out } else false
		easeCache[ease] = cached
	end
	if not cached then
		return t
	end
	return TweenService:GetValue(t, cached[1], cached[2])
end

-- Largest index i with frames[i] <= frame (frames sorted, frame inside range).
local function findKey(frames: { number }, frame: number): number
	local lo, hi = 1, #frames
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if frames[mid] <= frame then
			lo = mid
		else
			hi = mid - 1
		end
	end
	return lo
end

local function sample(track, frame: number): any
	local frames, values = track.frames, track.values
	local n = #frames
	if frame <= frames[1] then
		return values[1]
	end
	if frame >= frames[n] then
		return values[n]
	end
	local i = findKey(frames, frame)
	local ease = track.eases[i]
	if ease == "Constant" then
		return values[i]
	end
	local f0, f1 = frames[i], frames[i + 1]
	local t = (frame - f0) / (f1 - f0)
	return lerpValue(values[i], values[i + 1], easeAlpha(ease, t))
end
CutscenePlayer.sample = sample

local function findMotor(model: Instance, hier: string): Motor6D?
	local parts = string.split(hier, ".")
	local part1Name = parts[#parts]
	local part0Name = parts[#parts - 1]
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") and d.Part1 and d.Part1.Name == part1Name then
			if part0Name == nil or (d.Part0 and d.Part0.Name == part0Name) then
				return d
			end
		end
	end
	return nil
end

------------------------------------------------------------------------
-- Construction
------------------------------------------------------------------------
function CutscenePlayer.new(data, roots: { [string]: Instance }?)
	local self = setmetatable({}, CutscenePlayer)
	self.data = data
	self._roots = roots
	self.fps = data.fps
	self.length = data.length
	self.cameraTracks = {} -- { prop, track }
	self.jointBindings = {} -- { motor, c1, track }
	self.propBindings = {} -- { inst, prop, track }
	self.markers = data.markers or {}
	self.hiddenParts = {}
	self._connections = {}
	self._finished = Instance.new("BindableEvent")
	self.Finished = self._finished.Event
	self.playing = false

	for _, item in data.items do
		if item.kind == "Camera" then
			for _, p in item.props do
				table.insert(self.cameraTracks, { prop = p.name, track = p.track })
			end
		else
			local inst = resolvePath(item.path, roots)
			if not inst then
				warn("[Cutscene] Missing instance: " .. table.concat(item.path, "."))
			else
				for _, j in item.joints do
					local motor = findMotor(inst, j.hier)
					if motor then
						table.insert(self.jointBindings, { motor = motor, c1 = motor.C1, track = j.track })
					else
						warn("[Cutscene] Missing joint " .. j.hier .. " in " .. inst:GetFullName())
					end
				end
				for _, p in item.props do
					local ok = pcall(function()
						return (inst :: any)[p.name]
					end)
					if ok then
						table.insert(self.propBindings, { inst = inst, prop = p.name, track = p.track })
					else
						warn("[Cutscene] " .. inst:GetFullName() .. " has no property " .. p.name)
					end
				end
				if item.kind == "Rig" and HIDDEN_HELPER_RIGS[inst.Name] then
					for _, d in inst:GetDescendants() do
						if d:IsA("BasePart") then
							table.insert(self.hiddenParts, d)
						end
					end
				end
			end
		end
	end
	return self
end

-- Camera positions sampled along the cutscene (used to pre-stream the map).
function CutscenePlayer:GetCameraPositions(stepFrames: number?): { Vector3 }
	local positions = {}
	for _, ct in self.cameraTracks do
		if ct.prop == "CFrame" then
			for f = 0, self.length, stepFrames or 60 do
				table.insert(positions, (sample(ct.track, f) :: CFrame).Position)
			end
		end
	end
	return positions
end

------------------------------------------------------------------------
-- Playback
------------------------------------------------------------------------
function CutscenePlayer:_applyScene(frame: number)
	for _, b in self.jointBindings do
		local v = sample(b.track, frame)
		b.motor.Transform = v:Inverse() * b.c1
	end
	for _, b in self.propBindings do
		local v = sample(b.track, frame)
		if b.last ~= v then
			b.last = v
			b.inst[b.prop] = v
		end
	end
end

function CutscenePlayer:_applyCamera(frame: number)
	local camera = Workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	for _, ct in self.cameraTracks do
		(camera :: any)[ct.prop] = sample(ct.track, frame)
	end
end

function CutscenePlayer:_fireMarkers(fromFrame: number, toFrame: number)
	for _, m in self.markers do
		if m.frame > fromFrame and m.frame <= toFrame then
			runMarker(m.code, self._roots)
		end
	end
end

function CutscenePlayer:GetFrame(): number
	return math.clamp((os.clock() - self.startClock) * self.fps, 0, self.length)
end

function CutscenePlayer:Play()
	if self.playing then
		return
	end
	self.playing = true

	-- Remember everything we are going to touch so Stop() can restore it.
	local camera = Workspace.CurrentCamera
	self._saved = {
		cameraType = camera.CameraType,
		fov = camera.FieldOfView,
		motors = {},
		props = {},
		hidden = {},
	}
	for _, b in self.jointBindings do
		self._saved.motors[b.motor] = b.motor.Transform
	end
	for _, b in self.propBindings do
		self._saved.props[b] = b.inst[b.prop]
		b.last = nil
	end
	for _, p in self.hiddenParts do
		self._saved.hidden[p] = p.LocalTransparencyModifier
		p.LocalTransparencyModifier = 1
	end

	self.startClock = os.clock()
	self.lastMarkerFrame = -1
	self:_applyScene(0)
	self:_applyCamera(0)

	-- Rigs + properties before physics, camera at render time -- last of
	-- everything bound to it: the game writes the camera every frame too (its
	-- field of view at Camera + 1, CameraFovController; aim assist, recoil and
	-- shakes round there), and the cutscene's shot has to be the one drawn.
	table.insert(self._connections, RunService.PreSimulation:Connect(function()
		self:_applyScene(self:GetFrame())
	end))
	RunService:BindToRenderStep("MoonCutsceneCamera", Enum.RenderPriority.Last.Value, function()
		local frame = self:GetFrame()
		self:_applyCamera(frame)
		self:_fireMarkers(self.lastMarkerFrame, frame)
		self.lastMarkerFrame = frame
		if frame >= self.length then
			self:Stop()
		end
	end)
end

function CutscenePlayer:Stop()
	if not self.playing then
		return
	end
	self.playing = false
	RunService:UnbindFromRenderStep("MoonCutsceneCamera")
	for _, c in self._connections do
		c:Disconnect()
	end
	table.clear(self._connections)

	local saved = self._saved
	for motor, transform in saved.motors do
		motor.Transform = transform
	end
	for b, value in saved.props do
		pcall(function()
			b.inst[b.prop] = value
		end)
	end
	for part, ltm in saved.hidden do
		part.LocalTransparencyModifier = ltm
	end

	local camera = Workspace.CurrentCamera
	camera.FieldOfView = saved.fov
	camera.CameraType = if saved.cameraType == Enum.CameraType.Scriptable then Enum.CameraType.Custom else saved.cameraType

	self._finished:Fire()
end

return CutscenePlayer
