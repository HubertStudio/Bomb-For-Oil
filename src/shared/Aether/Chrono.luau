--[[
	Aether.Chrono
	Built-in synchronized server time. Available on both contexts via shared("Chrono").

	Uses Cristian's algorithm with:
	  - Rolling minimum RTT window across all syncs (most accurate latency estimate)
	  - Clock frequency drift correction (compensates for client OS clock rate deviation)
	  - Adaptive sync interval (syncs more when unstable, backs off when stable)
	  - Exponential smoothing on offset to prevent jumps
	  - os.clock() for all interval measurements (monotonic, no wall clock drift)

	Both sides:
	  Chrono.now()        — synced server time (falls back to tick() until ready)
	  Chrono.ready()      — true once initial sync established

	Client only:
	  Chrono.ping()       — best RTT from rolling window in seconds
	  Chrono.latency()    — estimated one way latency in seconds
	  Chrono.confidence() — 0-1, how stable the current sync is
]]

local RunService = game:GetService("RunService")
local IS_SERVER = RunService:IsServer()
local IS_STUDIO = RunService:IsStudio()

-- sync tuning
local SYNC_INTERVAL_MIN = 2
local SYNC_INTERVAL_MAX = 10
local SYNC_DELAY_JOIN = 1
local SYNC_EVENT = "chronoSync"
local PING_RPC = "chronoPing"

-- sampling
local SAMPLE_COUNT = 8
-- Studio's local server adds significant RPC overhead; give each ping more room
local SAMPLE_INTERVAL = IS_STUDIO and 0.2 or 0.06

-- history window for rolling minimum RTT
local RTT_HISTORY_SIZE = 30

-- smoothing
local SMOOTH_ALPHA_STABLE = 0.08
local SMOOTH_ALPHA_UNSTABLE = 0.35
local STABILITY_THRESHOLD = 0.002 -- 2ms variance = stable

-- drift correction
local DRIFT_HISTORY_SIZE = 10

local Chrono = {}

-- ── Server ───────────────────────────────────────────────────────

if IS_SERVER then
	function Chrono._setup(net: any, playerModule: any?)
		local ns = net.Server("Aether")
		local syncEvt = ns:Event(SYNC_EVENT)
		local pingRpc = ns:Rpc(PING_RPC)

		pingRpc:OnRequest(function(_player, _t3: number)
			-- return absolute server time at receive — the client places it at
			-- the midpoint of its round trip to work out the offset
			return tick()
		end)

		local currentInterval = SYNC_INTERVAL_MAX
		local lastVariance = 0

		-- server receives client variance reports to adapt interval
		local varianceEvt = ns:Event("chronoVariance")
		varianceEvt:On(function(_player, variance: number)
			lastVariance = variance
		end)

		local function forceSync()
			syncEvt:FireAll(tick())
		end

		-- adaptive sync loop
		task.spawn(function()
			while true do
				-- tighten interval when clients report high variance
				if lastVariance > STABILITY_THRESHOLD then
					currentInterval = SYNC_INTERVAL_MIN
				else
					currentInterval = math.min(currentInterval + 0.5, SYNC_INTERVAL_MAX)
				end
				task.wait(currentInterval)
				forceSync()
			end
		end)

		if playerModule then
			playerModule:onReady(function(_player)
				task.delay(SYNC_DELAY_JOIN, forceSync)
			end)
		else
			local Players = game:GetService("Players")
			Players.PlayerAdded:Connect(function(_player)
				task.delay(SYNC_DELAY_JOIN, forceSync)
			end)
		end

		function Chrono.now(): number
			return tick()
		end

		function Chrono.ready(): boolean
			return true
		end
	end

-- ── Client ───────────────────────────────────────────────────────
else
	-- sync state
	local _offset = 0
	local _bestRTT = math.huge
	local _oneWayLatency = 0
	local _initialized = false

	-- rolling RTT history for minimum estimation
	local _rttHistory: { number } = {}

	-- offset samples for variance calculation
	local _offsetSamples: { number } = {}
	local _variance = 0
	local _confidence = 0

	-- drift correction: tracks (localClock, offset) pairs over time
	local _driftHistory: { { clock: number, offset: number } } = {}
	local _driftRate = 0 -- seconds of drift per second of local time

	local function getMinRTT(): number
		if #_rttHistory == 0 then
			return math.huge
		end
		local min = _rttHistory[1]
		for i = 2, #_rttHistory do
			if _rttHistory[i] < min then
				min = _rttHistory[i]
			end
		end
		return min
	end

	local function computeVariance(samples: { number }): number
		if #samples < 2 then
			return 0
		end
		local sum = 0
		for _, v in samples do
			sum += v
		end
		local mean = sum / #samples
		local sqSum = 0
		for _, v in samples do
			sqSum += (v - mean) ^ 2
		end
		return sqSum / #samples
	end

	local function updateDriftRate(localClock: number, offset: number)
		table.insert(_driftHistory, { clock = localClock, offset = offset })
		if #_driftHistory > DRIFT_HISTORY_SIZE then
			table.remove(_driftHistory, 1)
		end

		if #_driftHistory < 3 then
			return
		end

		-- linear regression over (clock, offset) pairs to find drift rate
		local n = #_driftHistory
		local sumX = 0
		local sumY = 0
		local sumXY = 0
		local sumX2 = 0

		for _, p in _driftHistory do
			sumX += p.clock
			sumY += p.offset
			sumXY += p.clock * p.offset
			sumX2 += p.clock ^ 2
		end

		local denom = n * sumX2 - sumX ^ 2
		if math.abs(denom) < 1e-10 then
			return
		end

		_driftRate = (n * sumXY - sumX * sumY) / denom
	end

	function Chrono._setup(net: any)
		local ns = net.Client("Aether")
		local syncEvt = ns:Event(SYNC_EVENT)
		local pingRpc = ns:Rpc(PING_RPC)
		local varianceEvt = ns:Event("chronoVariance")

		-- The server's sync event is only a trigger: its send time is not used.
		-- Pairing it with the ping meant mixing the downlink of one message with
		-- the uplink of another, and the downlink was read whenever this handler
		-- happened to run -- seconds late on a client still loading in, which
		-- skewed the offset by half that delay and failed every shot it fired.
		local syncing = false

		local function runSync()
			if syncing then
				return
			end
			syncing = true

			local clockAtT2 = os.clock()

			local bestRTT = math.huge
			local bestOffset = 0
			local completed = 0
			local results: { { rtt: number, offset: number } } = {}

			-- extracted so both the success and failure paths can trigger it
			local function finalize()
				syncing = false

				if #results == 0 then
					-- every sample timed out — nothing useful to commit
					return
				end

				-- push rtt into rolling history
				table.insert(_rttHistory, bestRTT)
				if #_rttHistory > RTT_HISTORY_SIZE then
					table.remove(_rttHistory, 1)
				end

				local minRTT = getMinRTT()
				_oneWayLatency = minRTT / 2

				-- compute variance of offsets from this batch
				local offsets = {}
				for _, r in results do
					table.insert(offsets, r.offset)
				end
				local batchVariance = computeVariance(offsets)
				_variance = batchVariance

				-- confidence: low variance = high confidence, capped 0-1
				_confidence = math.clamp(1 - batchVariance / STABILITY_THRESHOLD, 0, 1)

				-- choose smoothing alpha based on stability
				local alpha = batchVariance > STABILITY_THRESHOLD and SMOOTH_ALPHA_UNSTABLE or SMOOTH_ALPHA_STABLE

				if not _initialized then
					-- snap on first sync, no smoothing
					_offset = bestOffset
					_initialized = true
				else
					_offset = _offset + alpha * (bestOffset - _offset)
				end

				_bestRTT = minRTT

				-- update drift correction from the measured offset, not the
				-- smoothed one: _offset already carries the Heartbeat drift nudge,
				-- so regressing over it would feed the estimate back into itself
				updateDriftRate(clockAtT2, bestOffset)

				-- report variance back so server can adapt interval
				varianceEvt:Fire(batchVariance)
			end

			local function sample()
				local t3 = tick()
				local clockT3 = os.clock()

				pingRpc
					:Request(t3)
					:andThen(function(t4server: number)
						-- t4server = absolute server tick() at ping receive
						-- rtt via monotonic clock for accuracy
						local rtt = os.clock() - clockT3

						-- Cristian's algorithm on this one round trip: the server
						-- stamped t4server roughly halfway through it, so the
						-- client's clock at that moment was t3 + rtt / 2.
						-- offset = client minus server, wrong by at most rtt / 2,
						-- which is why the lowest-rtt sample is the one kept.
						local offset = (t3 + rtt / 2) - t4server

						table.insert(results, { rtt = rtt, offset = offset })

						if rtt < bestRTT then
							bestRTT = rtt
							bestOffset = offset
						end

						completed += 1
						if completed == SAMPLE_COUNT then
							finalize()
						end
					end)
					:catch(function(_err)
						-- count the failed sample so the batch can still close out
						-- with whatever successful results we have
						completed += 1
						if completed == SAMPLE_COUNT then
							finalize()
						end
					end)
			end

			for i = 0, SAMPLE_COUNT - 1 do
				task.delay(i * SAMPLE_INTERVAL, sample)
			end
		end

		syncEvt:On(runSync)

		-- Sync straight away rather than waiting on the server's first push,
		-- which waits on player data that may never load. Until a sync lands,
		-- now() is this machine's own clock, and every shot is judged by it.
		task.defer(runSync)

		-- use the actual heartbeat dt instead of a hardcoded 1/60.
		-- The original value assumed exactly 60fps — on higher-framerate clients
		-- the correction fired more times per second than intended, causing the
		-- offset to drift in the opposite direction over time.
		RunService.Heartbeat:Connect(function(dt: number)
			if not _initialized or _driftRate == 0 then
				return
			end
			-- nudge offset by drift rate × elapsed time to keep now() accurate
			-- between syncs as the local OS clock drifts relative to the server.
			-- _offset is client minus server and _driftRate its rate of change,
			-- so it is carried forward along that rate.
			_offset += _driftRate * dt
		end)
	end

	function Chrono.now(): number
		if not _initialized then
			return tick()
		end
		-- _offset is how far this client's clock runs ahead of the server's
		-- (the NTP formula in the sync above yields client minus server), so
		-- the server's time is this clock with it taken off. Adding it doubled
		-- the error instead of cancelling it -- invisible in Studio, where both
		-- sides share one clock and the offset is ~0, but out by twice the skew
		-- between machines on a live server.
		return tick() - _offset
	end

	function Chrono.ready(): boolean
		return _initialized
	end

	function Chrono.ping(): number
		return _bestRTT
	end

	function Chrono.latency(): number
		return _oneWayLatency
	end

	function Chrono.confidence(): number
		return _confidence
	end
end

return Chrono
