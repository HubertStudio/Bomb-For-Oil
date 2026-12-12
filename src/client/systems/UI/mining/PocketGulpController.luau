--!nonstrict

--[=[
	Oil gulping along every petrol pocket's pipe into the hose machine while
	the drills pump, once a pump tick (PipeGulp.forPath) -- each gulp landing in
	the hose machine just as the drill pipe's sets off from it into the tank
	(PipeGulp.intoTank), so the oil reads as one flow from the pocket to the
	tank.

	A pipe's line is its lengths end to end, through the corner of each bend
	-- where the lengths either side of it would meet, the corner pipeAnimation
	swells it about -- from the pocket back to the hose machine. A pipe hooked
	up before the eyes only starts once it has been built (BUILD_WAIT).
]=]

local RunService = game:GetService("RunService")

local MiningController = shared("MiningController")
local PipeGulp = shared("PipeGulp")
local Profiler = shared("Profiler")
local isTankFull = shared("isTankFull")

-- A pipe hooked up before the eyes is built in about a second (pipeAnimation:
-- the connector dropping on, the run out, the slam and the blup); its gulps
-- wait that long
local BUILD_WAIT = 1.2

--[=[
	Where a bend's corner is: where the length coming into it (ending at
	`ending`, heading `inDir`) and the one leaving it (starting at `starting`,
	heading `outDir`) would meet if each ran on -- the nearest the two lines
	come to each other (as pipeAnimation finds it).
]=]
local function cornerOf(ending: Vector3, inDir: Vector3, starting: Vector3, outDir: Vector3): Vector3
	local b = inDir:Dot(outDir)
	local across = 1 - b * b
	if across < 1e-6 then
		return (ending + starting) * 0.5
	end
	local w = ending - starting
	local d, e = inDir:Dot(w), outDir:Dot(w)
	local along1 = (b * e - d) / across
	local along2 = (e - b * d) / across
	return ((ending + inDir * along1) + (starting + outDir * along2)) * 0.5
end

-- Which way a length runs
local function directionOf(step): Vector3
	local run = step.to - step.from
	return if run.Magnitude > 1e-6 then run.Unit else Vector3.xAxis
end

--[=[
	A pipe's line from its steps (MiningController:PipeSteps), the hose
	machine out to the pocket: each length's two ends, and between two lengths
	with a bend the bend's corner.
]=]
local function lineOf(steps): { Vector3 }
	local points = {}
	local function add(point: Vector3)
		if #points == 0 or (points[#points] - point).Magnitude > 1e-3 then
			table.insert(points, point)
		end
	end

	local previous = nil
	local bent = false
	for _, step in steps do
		if step.run then
			if previous and bent then
				add(cornerOf(previous.to, directionOf(previous), step.from, directionOf(step)))
			end
			add(step.from)
			add(step.to)
			previous = step
			bent = false
		elseif step.joint then
			bent = true
		end
	end
	return points
end

--[=[
	How thick a pipe is: the widest across of its lengths -- near enough round
	-- measured off each length's sides other than the one it runs along. And
	the length it was measured on, for its look.
]=]
local function widthOf(steps): (number?, BasePart?)
	local width, look = nil, nil
	for _, step in steps do
		local run = step.run
		if run and run.Parent and run:IsA("BasePart") then
			local frame, size = run.CFrame, run.Size
			local along = directionOf(step)
			local x = math.abs(frame.RightVector:Dot(along))
			local y = math.abs(frame.UpVector:Dot(along))
			local z = math.abs(frame.LookVector:Dot(along))
			local across = if x >= y and x >= z
				then math.max(size.Y, size.Z)
				elseif y >= z then math.max(size.X, size.Z)
				else math.max(size.X, size.Y)
			if not width or across > width then
				width, look = across, run
			end
		end
	end
	return width, look
end

local PocketGulpController = {
	-- [hose] = { gulp, from: the os.clock() its gulps may start at }
	_gulps = {},
}

-- Hose `hose`'s pipe as it now is: its gulps put away, and new ones made on
-- `pipe` (none for a pipe taken off)
function PocketGulpController:_track(hose, pipe: Model?)
	local entry = self._gulps[hose]
	if entry then
		entry.gulp:destroy()
		self._gulps[hose] = nil
	end
	if not pipe then
		return
	end

	local steps = MiningController:PipeSteps(hose)
	if not steps then
		return
	end
	local line = lineOf(steps)
	local width, look = widthOf(steps)
	if #line < 2 or not (width and look) then
		return
	end

	-- Oil first: up out of the pocket, back to the hose machine
	local fromPocket = table.create(#line)
	for index = #line, 1, -1 do
		table.insert(fromPocket, line[index])
	end

	local gulp = PipeGulp.forPath(fromPocket, width, look, pipe, function()
		return PipeGulp.intoTank or 0
	end)
	self._gulps[hose] = { gulp = gulp, from = os.clock() + BUILD_WAIT }
end

function PocketGulpController:onStart()
	MiningController:Observe(function(hose, pipe)
		self:_track(hose, pipe)
	end)

	-- Pumping while the tank has room: the server takes from every hooked-up
	-- pocket each tick then (PetrolService)
	RunService.Heartbeat:Connect(Profiler.wrap("Pocket.Gulps", function()
		if next(self._gulps) == nil then
			return
		end
		local pumping = not isTankFull()
		local now = os.clock()
		for _, entry in self._gulps do
			entry.gulp:step(pumping and now >= entry.from)
		end
	end))
end

return PocketGulpController
