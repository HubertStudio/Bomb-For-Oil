--[=[
	The debug profiler (Profiler): what it measures, and how much it prints.
	Turn Enabled off to take it out of the game entirely -- every wrapped
	function then runs as it was, with nothing measured.
]=]
return {
	Enabled = true,

	-- Nothing is printed on its own: F4 prints a report, on both sides, of
	-- everything since the last one.

	-- A frame slower than this is a slow one (25 ms is under 40 FPS). Each
	-- report says what was running in the slow frames, apart from on average:
	-- that is what a drop is made of.
	SlowFrameMs = 25,

	-- A frame this slow or slower is a spike: counted, and the worst of them
	-- listed in the next report, with what ran in each
	SpikeMs = 100,

	-- Seconds after starting before anything is recorded: loading in is slow,
	-- and not what is being looked for
	Warmup = 10,

	-- How many names a report lists
	TopCount = 12,

	-- Every measured call named in the MicroProfiler too (Ctrl+F6 in Studio),
	-- so a single bad frame can be opened up and looked inside
	MicroProfilerLabels = true,
}
