--[=[
	The debug profiler (Profiler): what it measures, and how much it prints.
	Turn Enabled off to take it out of the game entirely -- every wrapped
	function then runs as it was, with nothing measured.

	Off for launch (12-04). Its readouts were taken out with it -- the F3
	panel and the F4 report (FpsController, ProfilerService) -- and are in
	git history, to bring back if it is ever turned on again.
]=]
return {
	Enabled = false,

	-- F4 printed a report (FpsController), on both sides, of everything since
	-- the last one.
	-- Apart from spikes (PrintSpikes), nothing is printed on its own.

	-- A frame slower than this is a slow one (25 ms is under 40 FPS). Each
	-- report says what was running in the slow frames, apart from on average:
	-- that is what a drop is made of.
	SlowFrameMs = 25,

	-- A frame this slow or slower is a spike: counted, and the worst of them
	-- listed in the next report, with what ran in each
	SpikeMs = 100,

	-- Each spike also printed as it happens, one line on the side it happened
	-- on, so the Output -- and Studio's log -- has it without pressing F4
	PrintSpikes = false,

	-- Seconds after starting before anything is recorded: loading in is slow,
	-- and not what is being looked for
	Warmup = 10,

	-- How many names a report lists
	TopCount = 12,

	-- Every measured call named in the MicroProfiler too (Ctrl+F6 in Studio),
	-- so a single bad frame can be opened up and looked inside
	MicroProfilerLabels = true,
}
