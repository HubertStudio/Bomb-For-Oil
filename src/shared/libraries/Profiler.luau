--!nonstrict

--[=[
	The debug profiler: what each expensive piece of code costs, frame by
	frame, so a drop in frame rate can be put down to whatever caused it.

	MEASURING

	Code is measured by wrapping it where it is handed to whatever runs it:

	  RunService.Heartbeat:Connect(Profiler.wrap("Drill.Swing", function(dt)
	      ...
	  end))

	Every call is timed -- two os.clock() reads -- and named in the
	MicroProfiler too (debug.profilebegin), so the same names show there,
	frame by frame (Ctrl+F6 in Studio).

	A piece of something already measured -- the zombies' OnMove inside the
	NPC update -- is measured with wrapInner or addInner instead: listed like
	any other, but not counted a second time in the total.

	A wrapped function that yields into a later frame -- a WaitForChild that
	had to wait -- is counted as called but not timed: its MicroProfiler label
	ended when it yielded, and the time since was mostly waiting.

	Each frame is also timed whole, from the start of one to the start of the
	next, so the report can say what was NOT measured: "engine/other" is the
	frame less every measured script -- rendering, physics, animation, and
	any code not wrapped.

	REPORTING (tuned in ProfilerConfig)

	  live     Profiler.live(): the last half second -- frame rate, frame
	           time, scripts, and the costliest names -- for the FPS panel
	           (FpsController). The server writes its own to the workspace
	           once a second, as ServerProfile, for the panel to show too.
	  report   whenever Profiler.report() is called (F4), and only then:
	           everything since the last one, frame rate, how many frames
	           were slow, the engine's own numbers, and the costliest names
	           -- on average, and in the slow frames alone.
	  spike    a frame over SpikeMs: counted, and the worst of them listed in
	           the next report with what ran in each. With PrintSpikes, also
	           printed as it happens, one line, so the Output has it unasked.

	Off (ProfilerConfig.Enabled false), wrap hands the function back as it
	was, and nothing here runs at all.
]=]

local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")

local ProfilerConfig = shared("ProfilerConfig")

local ENABLED = ProfilerConfig.Enabled == true
local IS_SERVER = RunService:IsServer()
local SIDE = if IS_SERVER then "server" else "client"

local SLOW_FRAME = (ProfilerConfig.SlowFrameMs or 25) / 1000
local SPIKE = (ProfilerConfig.SpikeMs or 100) / 1000
local WARMUP = ProfilerConfig.Warmup or 10
local TOP_COUNT = ProfilerConfig.TopCount or 12
local LABELS = ProfilerConfig.MicroProfilerLabels ~= false
local PRINT_SPIKES = ProfilerConfig.PrintSpikes == true

-- Seconds the live view is taken over. The server's is written to the
-- workspace, so it is taken over longer.
local LIVE_INTERVAL = if IS_SERVER then 1 else 0.5
-- How many names the live view keeps
local LIVE_COUNT = 6
-- How many of the worst spikes a report lists, and how many names each
local SPIKES_LISTED = 3
local SPIKE_NAMES = 4
-- A spike lists only names that took at least this much of it, in seconds
local SPIKE_NAME_MIN = 0.001

-- The workspace attribute the server's live view is written to
local SERVER_ATTRIBUTE = "ServerProfile"

local Profiler = {
	enabled = ENABLED,
}

-- [name] = what has been measured under it; and the same in a list, walked
-- once a frame
local records = {}
local recordList = {}

local function recordFor(name: string, inner: boolean)
	local record = records[name]
	if record then
		return record
	end

	record = {
		name = name,
		-- Part of something else measured: not added to the frame's total
		inner = inner,
		-- Seconds this frame, over the live view, and since the last report
		frame = 0,
		live = 0,
		window = 0,
		-- Of the seconds since the last report, those in slow frames
		slow = 0,
		-- Calls since the last report, the longest of them, and the most it
		-- took of any one frame
		calls = 0,
		maxCall = 0,
		peakFrame = 0,
	}
	records[name] = record
	table.insert(recordList, record)
	return record
end

-- Measured this frame, leaving out what is inner
local frameScript = 0

-- Frames begun since starting: a wrapped call that ends in another frame
-- than it began in yielded on the way
local frameNumber = 0

local function finish(record, startedAt: number, startedFrame: number, ...)
	if frameNumber ~= startedFrame then
		record.calls += 1
		return ...
	end

	local spent = os.clock() - startedAt
	if LABELS then
		debug.profileend()
	end

	record.frame += spent
	record.calls += 1
	if spent > record.maxCall then
		record.maxCall = spent
	end
	if not record.inner then
		frameScript += spent
	end
	return ...
end

local function wrapAs(name: string, fn, inner: boolean)
	if not ENABLED or type(fn) ~= "function" then
		return fn
	end

	local record = recordFor(name, inner)
	return function(...)
		if LABELS then
			debug.profilebegin(name)
		end
		local startedAt = os.clock()
		return finish(record, startedAt, frameNumber, fn(...))
	end
end

-- `fn`, measured under `name` each time it is called
function Profiler.wrap(name: string, fn)
	return wrapAs(name, fn, false)
end

-- The same, for a piece of something already measured
function Profiler.wrapInner(name: string, fn)
	return wrapAs(name, fn, true)
end

local function addAs(name: string, seconds: number, calls: number?, inner: boolean)
	if not ENABLED then
		return
	end

	local record = recordFor(name, inner)
	record.frame += seconds
	record.calls += calls or 1
	if not inner then
		frameScript += seconds
	end
end

--[=[
	`seconds` measured by hand under `name`, over `calls` calls -- for a loop
	that times its pieces itself, rather than wrapping each one
]=]
function Profiler.add(name: string, seconds: number, calls: number?)
	addAs(name, seconds, calls, false)
end

-- The same, for a piece of something already measured
function Profiler.addInner(name: string, seconds: number, calls: number?)
	addAs(name, seconds, calls, true)
end

-- ── the engine's own numbers ─────────────────────────────────────────

-- One Stats property, or nil: one this build does not have, or does not let
-- a script read, is left out rather than stopping the rest
local function readStat(property: string): number?
	local ok, value = pcall(function()
		return Stats[property]
	end)
	return if ok and type(value) == "number" then value else nil
end

-- Whether Stats' frame times are in seconds rather than milliseconds -- not
-- said anywhere, so worked out the first time from FrameTime against the
-- frame time measured here
local statsInSeconds = nil

--[=[
	The engine's own numbers right now, in ms, MB and counts. `frame` is the
	frame time measured here, in seconds, for working out Stats' units.
]=]
local function sampleEngine(frame: number)
	local sample = {}

	local frameStat = readStat("FrameTime")
	if statsInSeconds == nil and frameStat and frameStat > 0 and frame > 0 then
		statsInSeconds = frameStat < frame * 30
	end
	local toMs = if statsInSeconds == false then 1 else 1000

	if not IS_SERVER then
		local cpu = readStat("RenderCPUFrameTime")
		local gpu = readStat("RenderGPUFrameTime")
		sample.renderCpu = cpu and cpu * toMs
		sample.renderGpu = gpu and gpu * toMs
		sample.draws = readStat("SceneDrawcallCount")
		sample.triangles = readStat("SceneTriangleCount")
	end

	-- The deprecated Ms ones, whose unit is in the name
	sample.physics = readStat("PhysicsStepTimeMs")
	sample.heartbeat = readStat("HeartbeatTimeMs")

	sample.instances = readStat("InstanceCount")
	sample.moving = readStat("MovingPrimitivesCount")
	sample.contacts = readStat("ContactsCount")

	local memoryOk, memory = pcall(Stats.GetTotalMemoryUsageMb, Stats)
	sample.memory = if memoryOk and type(memory) == "number" then memory else nil
	sample.heap = gcinfo() / 1024

	local zombies = workspace:GetAttribute("ZombiesLeft")
	sample.zombies = if type(zombies) == "number" then zombies else nil

	return sample
end

-- ── frames ───────────────────────────────────────────────────────────

local startedAt = os.clock()
local warmedUp = false
local lastFrameAt = os.clock()

-- Since the last report
local window

-- Over the live view, and over the second being counted
local liveFrames, liveTime, liveScript = 0, 0, 0
local secondFrames, secondTime = 0, 0
local liveSnapshot = nil

local function newWindow(now: number)
	return {
		startedAt = now,
		frames = 0,
		time = 0,
		script = 0,
		slowFrames = 0,
		slowTime = 0,
		slowScript = 0,
		spikes = 0,
		worstFrame = 0,
		-- The lowest frame rate over any whole second
		worstSecond = math.huge,
		-- The worst spikes, worst first
		spikeList = {},
		-- The engine's numbers, summed by key, how many of each, and the most
		engineSum = {},
		engineCount = {},
		engineMax = {},
		heapAtStart = gcinfo() / 1024,
	}
end

local function resetWindow(now: number)
	window = newWindow(now)
	for _, record in recordList do
		record.window = 0
		record.slow = 0
		record.calls = 0
		record.maxCall = 0
		record.peakFrame = 0
	end
end

-- "12.3" for a number of milliseconds, a little tighter once they are big
local function ms(seconds: number): string
	local value = seconds * 1000
	return if value >= 10 then ("%.0f"):format(value) else ("%.1f"):format(value)
end

local function onSpike(frameTime: number, script: number, contributors)
	window.spikes += 1

	table.sort(contributors, function(a, b)
		return a.spent > b.spent
	end)
	local names = {}
	for index = 1, math.min(SPIKE_NAMES, #contributors) do
		local entry = contributors[index]
		if entry.spent < SPIKE_NAME_MIN then
			break
		end
		table.insert(names, ("%s %s"):format(entry.name, ms(entry.spent)))
	end
	-- When, by the wall clock, so it can be matched against the Output's own
	-- times -- what else was logged as it came
	local at = DateTime.now()
	local summary = ("%s ms at %s.%03d (scripts %s): %s"):format(
		ms(frameTime),
		at:FormatLocalTime("HH:mm:ss", "en-us"),
		at.UnixTimestampMillis % 1000,
		ms(script),
		if #names > 0 then table.concat(names, ", ") else "nothing measured"
	)

	if PRINT_SPIKES then
		print(("[Profiler %s] spike %s"):format(SIDE, summary))
	end

	-- Kept among the worst for the report
	local list = window.spikeList
	table.insert(list, { time = frameTime, summary = summary })
	table.sort(list, function(a, b)
		return a.time > b.time
	end)
	if #list > SPIKES_LISTED then
		list[#list] = nil
	end
end

-- The server's live view, short enough for one line of the FPS panel
local function publishServer(snapshot)
	local names = {}
	for index = 1, math.min(3, #snapshot.top) do
		local entry = snapshot.top[index]
		table.insert(names, ("%s %.1f"):format(entry.name, entry.ms))
	end
	workspace:SetAttribute(SERVER_ATTRIBUTE, ("%d fps, scripts %.1f ms: %s"):format(
		math.round(snapshot.fps), snapshot.scriptMs, table.concat(names, ", ")))
end

local function updateLive()
	local costly = {}
	for _, record in recordList do
		if record.live > 0 then
			table.insert(costly, record)
		end
	end
	table.sort(costly, function(a, b)
		return a.live > b.live
	end)

	local top = {}
	for index = 1, math.min(LIVE_COUNT, #costly) do
		local record = costly[index]
		top[index] = { name = record.name, ms = record.live / liveFrames * 1000, inner = record.inner }
	end
	for _, record in recordList do
		record.live = 0
	end

	local frame = liveTime / liveFrames
	local engine = sampleEngine(frame)
	for key, value in engine do
		window.engineSum[key] = (window.engineSum[key] or 0) + value
		window.engineCount[key] = (window.engineCount[key] or 0) + 1
		window.engineMax[key] = math.max(window.engineMax[key] or value, value)
	end

	liveSnapshot = {
		fps = liveFrames / liveTime,
		frameMs = frame * 1000,
		scriptMs = liveScript / liveFrames * 1000,
		top = top,
		engine = engine,
	}
	liveFrames, liveTime, liveScript = 0, 0, 0

	if IS_SERVER then
		publishServer(liveSnapshot)
	end
end

local function rollover()
	frameNumber += 1
	local now = os.clock()
	local frameTime = now - lastFrameAt
	lastFrameAt = now

	local script = frameScript
	frameScript = 0

	if not warmedUp then
		for _, record in recordList do
			record.frame = 0
		end
		if now - startedAt >= WARMUP then
			warmedUp = true
			resetWindow(now)
		end
		return
	end

	local slow = frameTime >= SLOW_FRAME
	local contributors = if frameTime >= SPIKE then {} else nil

	for _, record in recordList do
		local spent = record.frame
		if spent > 0 then
			record.frame = 0
			record.window += spent
			record.live += spent
			if slow then
				record.slow += spent
			end
			if spent > record.peakFrame then
				record.peakFrame = spent
			end
			if contributors then
				table.insert(contributors, { name = record.name, spent = spent })
			end
		end
	end

	window.frames += 1
	window.time += frameTime
	window.script += script
	if slow then
		window.slowFrames += 1
		window.slowTime += frameTime
		window.slowScript += script
	end
	if frameTime > window.worstFrame then
		window.worstFrame = frameTime
	end

	secondFrames += 1
	secondTime += frameTime
	if secondTime >= 1 then
		window.worstSecond = math.min(window.worstSecond, secondFrames / secondTime)
		secondFrames, secondTime = 0, 0
	end

	liveFrames += 1
	liveTime += frameTime
	liveScript += script
	if liveTime >= LIVE_INTERVAL then
		updateLive()
	end

	if contributors then
		onSpike(frameTime, script, contributors)
	end
end

-- ── reports ──────────────────────────────────────────────────────────

-- The engine's numbers over the window, as one line; nil with none
local function engineLine(w): string?
	local function average(key: string): number?
		local count = w.engineCount[key]
		return if count and count > 0 then w.engineSum[key] / count else nil
	end

	local parts = {}
	local function add(format: string, value: number?)
		if value then
			table.insert(parts, format:format(value))
		end
	end

	add("render cpu %.1f ms", average("renderCpu"))
	add("gpu %.1f ms", average("renderGpu"))
	add("physics %.1f ms", average("physics"))
	add("heartbeat %.1f ms", average("heartbeat"))
	local triangles = average("triangles")
	local instances = average("instances")
	add("%.0f draw calls", average("draws"))
	add("%.2fM triangles", triangles and triangles / 1e6)
	add("%.0fk instances", instances and instances / 1000)
	add("%.0f moving parts", average("moving"))
	add("%.0f contacts", average("contacts"))
	add("%.0f MB memory", average("memory"))

	local heap = average("heap")
	if heap then
		local seconds = math.max(os.clock() - w.startedAt, 1)
		local growth = ((w.engineMax.heap or heap) - w.heapAtStart) / seconds
		table.insert(parts, ("Lua heap %.0f MB (%+.2f MB/s)"):format(heap, growth))
	end

	local zombies = average("zombies")
	if zombies then
		table.insert(parts, ("zombies %.0f avg, %.0f max"):format(zombies, w.engineMax.zombies or zombies))
	end

	return if #parts > 0 then table.concat(parts, ", ") else nil
end

--[=[
	Prints what was measured since the last report, and starts the next. A
	full report when anything was slow or a spike came, or when `reason` says
	it was asked for; one line when the window was smooth.
]=]
function Profiler.report(reason: string?)
	if not ENABLED then
		return
	end
	if not warmedUp then
		if reason then
			print(("[Profiler %s] still warming up -- recording starts %.0fs after joining"):format(SIDE, WARMUP))
		end
		return
	end

	local w = window
	local now = os.clock()
	if w.frames == 0 then
		return
	end

	local seconds = now - w.startedAt
	local frameMs = w.time / w.frames * 1000
	local scriptMs = w.script / w.frames * 1000
	local worstSecond = if w.worstSecond < math.huge then ("%.0f"):format(w.worstSecond) else "-"
	local otherName = if IS_SERVER then "engine/idle" else "engine/other"

	local lines = {}
	table.insert(lines, ("[Profiler %s] %s%.0fs: %.0f fps avg, worst second %s fps, %.1f%% frames slow (>%d ms), %d spikes (>%d ms), worst frame %s ms"):format(
		SIDE,
		if reason then reason .. ", " else "",
		seconds,
		w.frames / w.time,
		worstSecond,
		w.slowFrames / w.frames * 100,
		math.round(SLOW_FRAME * 1000),
		w.spikes,
		math.round(SPIKE * 1000),
		ms(w.worstFrame)))

	-- Smooth all the way through: nothing worth the lines
	if not reason and w.slowFrames == 0 and w.spikes == 0 then
		-- print(lines[1])
		resetWindow(now)
		return
	end

	table.insert(lines, ("  frame %.1f ms avg = measured scripts %.1f + %s %.1f"):format(
		frameMs, scriptMs, otherName, frameMs - scriptMs))
	if w.slowFrames > 0 then
		local slowFrameMs = w.slowTime / w.slowFrames * 1000
		local slowScriptMs = w.slowScript / w.slowFrames * 1000
		table.insert(lines, ("  slow frames: %.1f ms avg = measured scripts %.1f + %s %.1f"):format(
			slowFrameMs, slowScriptMs, otherName, slowFrameMs - slowScriptMs))
	end

	local engine = engineLine(w)
	if engine then
		table.insert(lines, "  engine: " .. engine)
	end

	-- The costliest names: by what they took of the slow frames when there
	-- were any -- what the drops were made of -- else on average
	local bySlow = w.slowFrames > 0
	local costly = {}
	for _, record in recordList do
		if record.window > 0 then
			table.insert(costly, record)
		end
	end
	table.sort(costly, function(a, b)
		if bySlow and a.slow ~= b.slow then
			return a.slow > b.slow
		end
		return a.window > b.window
	end)

	if #costly > 0 then
		table.insert(lines, ("  %-34s %8s %8s %8s %8s %8s"):format(
			"name (sorted by " .. (if bySlow then "slow ms" else "avg ms") .. ")",
			"avg ms", "slow ms", "peak ms", "max call", "calls/f"))
		for index = 1, math.min(TOP_COUNT, #costly) do
			local record = costly[index]
			table.insert(lines, ("  %-34s %8.2f %8s %8.1f %8.1f %8.1f"):format(
				(if record.inner then "  " else "") .. record.name,
				record.window / w.frames * 1000,
				if bySlow then ("%.2f"):format(record.slow / w.slowFrames * 1000) else "-",
				record.peakFrame * 1000,
				record.maxCall * 1000,
				record.calls / w.frames))
		end
	end

	for _, spike in w.spikeList do
		table.insert(lines, "  spike " .. spike.summary)
	end

	-- Printed only when asked for (F4, and the server's when a client asks):
	-- never on its own, so it does not crowd the Output
	if reason then
		print(table.concat(lines, "\n"))
	end
	resetWindow(now)
end

--[=[
	The last live view: { fps, frameMs, scriptMs, top = { { name, ms, inner } },
	engine }, or nil before the first is ready
]=]
function Profiler.live()
	return liveSnapshot
end

if ENABLED then
	window = newWindow(os.clock())

	-- At the very start of each frame on the client, before anything is drawn
	-- or moved; the server has no rendering, so it starts with the physics
	if IS_SERVER then
		RunService.PreSimulation:Connect(rollover)
	else
		RunService:BindToRenderStep("ProfilerFrame", Enum.RenderPriority.First.Value, rollover)
	end
end

return Profiler
