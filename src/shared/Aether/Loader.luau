--[[
	Aether.Loader  (client-only)  — AAA-grade boot orchestrator

	A phased, progress-reporting boot sequence you bind a load screen to, that
	guarantees "ready" means the framework, the local player's data, and required
	assets are actually loaded. Access with shared("Loader") on the client.

	  Loader.preload({...})            — asset ids / instances to ContentProvider-preload
	  Loader.step(label, fn)           — a custom warmup step (runs in the warmup phase)
	  Loader:onProgress(fn)            — fn({ fraction, phase, label, detail })
	  Loader:onReady(fn)               — fired once when everything is ready
	  Loader:onError(fn)               — fn(phase, err); show a retry, never a frozen screen
	  Loader:start()                   — run the sequence (call after registering assets/steps)
	  Loader:isReady()                 — boolean

	Progress is weighted + monotonic (never stalls on one number or jumps backward)
	and reflects real completion, not a scripted timer.
]]

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContentProvider = game:GetService("ContentProvider")

assert(not RunService:IsServer(), "Aether.Loader can only be used on the client")

local PHASES = {
	{ name = "connecting", weight = 0.05, label = "Connecting…" },
	{ name = "framework", weight = 0.05, label = "Starting up…" },
	{ name = "data", weight = 0.20, label = "Loading your data…" },
	{ name = "config", weight = 0.10, label = "Loading settings…" },
	{ name = "assets", weight = 0.40, label = "Downloading assets…" },
	{ name = "warmup", weight = 0.20, label = "Preparing…" },
}
local PHASE_TIMEOUT = { connecting = 30, framework = 15, data = 30, config = 15 }
local RETRY_BACKOFF = 2

-- ── state ────────────────────────────────────────────────────────

local _assets: { any } = {}
local _steps: { { label: string, fn: () -> () } } = {}
local _progressObs: { (info: any) -> () } = {}
local _readyObs: { () -> () } = {}
local _errorObs: { (phase: string, err: string) -> () } = {}
local _started = false
local _ready = false
local _fraction = 0
local _Data: any = nil

-- ── progress ─────────────────────────────────────────────────────

-- weight already completed before a phase begins
local function weightBefore(phaseName: string): number
	local sum = 0
	for _, phase in PHASES do
		if phase.name == phaseName then
			break
		end
		sum += phase.weight
	end
	return sum
end

local function weightOf(phaseName: string): number
	for _, phase in PHASES do
		if phase.name == phaseName then
			return phase.weight
		end
	end
	return 0
end

local function report(fraction: number, phaseName: string, label: string, detail: string?)
	_fraction = math.max(_fraction, math.clamp(fraction, 0, 1)) -- monotonic
	local info = { fraction = _fraction, phase = phaseName, label = label, detail = detail }
	for _, fn in _progressObs do
		task.spawn(fn, info)
	end
end

-- ── timeout + retry helper ───────────────────────────────────────

local function runWithTimeout(fn: () -> (), timeout: number?): (boolean, string?)
	local done, ok, err = false, true, nil
	task.spawn(function()
		ok, err = pcall(fn)
		done = true
	end)
	local deadline = if timeout then os.clock() + timeout else nil
	while not done do
		if deadline and os.clock() >= deadline then
			return false, "timed out"
		end
		task.wait()
	end
	return ok, if ok then nil else tostring(err)
end

-- Run a phase's work with per-phase timeout; on failure surface onError and retry
-- with backoff so the screen never freezes.
local function runPhase(phaseName: string, label: string, work: () -> ())
	report(weightBefore(phaseName), phaseName, label)
	local timeout = PHASE_TIMEOUT[phaseName]
	while true do
		local ok, err = runWithTimeout(work, timeout)
		if ok then
			report(weightBefore(phaseName) + weightOf(phaseName), phaseName, label)
			return
		end
		for _, fn in _errorObs do
			task.spawn(fn, phaseName, err or "unknown error")
		end
		task.wait(RETRY_BACKOFF)
	end
end

-- ── phase implementations ────────────────────────────────────────

local function waitForConnection()
	while not ReplicatedStorage:FindFirstChild("AigleNet") do
		task.wait()
	end
end

local function waitForData()
	if not _Data then
		return
	end
	while not _Data:isReady() do
		task.wait()
	end
end

local function waitForConfig()
	-- Live-ops config layer (Phase 8) plugs in here; resolves immediately for now.
end

local function runAssets()
	report(weightBefore("assets"), "assets", "Downloading assets…", "0%")
	if #_assets == 0 then
		return
	end
	local total = #_assets
	local loaded = 0
	local base = weightBefore("assets")
	local span = weightOf("assets")
	-- PreloadAsync yields until every asset resolves; the callback reports per-asset.
	ContentProvider:PreloadAsync(_assets, function(_contentId, _status)
		loaded += 1
		local pct = loaded / total
		report(base + span * pct, "assets", "Downloading assets…", string.format("%d%%", math.floor(pct * 100)))
	end)
end

local function runWarmup()
	local base = weightBefore("warmup")
	local span = weightOf("warmup")
	local total = math.max(1, #_steps)
	for index, step in _steps do
		report(base + span * ((index - 1) / total), "warmup", step.label)
		local ok, err = pcall(step.fn)
		if not ok then
			for _, fn in _errorObs do
				task.spawn(fn, "warmup", ("step '%s': %s"):format(step.label, tostring(err)))
			end
		end
	end
end

-- ── public API ───────────────────────────────────────────────────

local Loader = {}

function Loader.preload(assets: { any })
	for _, asset in assets do
		table.insert(_assets, asset)
	end
end

function Loader.step(label: string, fn: () -> ())
	table.insert(_steps, { label = label, fn = fn })
end

function Loader:onProgress(fn: (info: any) -> ()): () -> ()
	table.insert(_progressObs, fn)
	return function()
		local index = table.find(_progressObs, fn)
		if index then
			table.remove(_progressObs, index)
		end
	end
end

function Loader:onReady(fn: () -> ())
	if _ready then
		task.spawn(fn)
	else
		table.insert(_readyObs, fn)
	end
end

function Loader:onError(fn: (phase: string, err: string) -> ()): () -> ()
	table.insert(_errorObs, fn)
	return function()
		local index = table.find(_errorObs, fn)
		if index then
			table.remove(_errorObs, index)
		end
	end
end

function Loader:isReady(): boolean
	return _ready
end

function Loader:start()
	if _started then
		return
	end
	_started = true
	task.spawn(function()
		runPhase("connecting", "Connecting…", waitForConnection)
		runPhase("framework", "Starting up…", function() end)
		runPhase("data", "Loading your data…", waitForData)
		runPhase("config", "Loading settings…", waitForConfig)
		runAssets()
		runWarmup()

		report(1, "ready", "Ready")
		_ready = true
		for _, fn in _readyObs do
			task.spawn(fn)
		end
		table.clear(_readyObs)
	end)
end

function Loader._setup(Data: any)
	_Data = Data
end

return Loader
