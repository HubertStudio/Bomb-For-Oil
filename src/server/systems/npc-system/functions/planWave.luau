--!nonstrict

--[=[
	Decides what a wave is made of.

	Pure: given a wave number and what enemies exist, it hands back a list of
	enemy names, one per zombie to spawn. Nothing here touches the world, so the
	pacing and the composition can be reasoned about -- and changed -- without
	running a wave.

	The wave's conversion index, 0 to 1, is a position on the cost ladder:

	    target = cheapest + (dearest - cheapest) * conversion

	Most of the wave is then the blend of the two tiers either side of that
	price, in whatever proportion averages out to it. A target of 1.6 against
	tiers of 1, 2 and 3 is 40% of the first and 60% of the second -- the wave
	climbs through the ladder a rung at a time instead of jumping to the top.

	The rest, WaveConfig.Diversity of it, is rolled across every enemy instead,
	weighted towards those priced near this wave's rung. That is what keeps a
	crowd from being one kind of thing while the ladder is between rungs.

	Spending the target as a credit pool and buying greedily was the obvious
	thing and it is wrong: greedy always takes the dearest it can afford, so the
	wave is cheapest and dearest with the middle tiers appearing only as
	rounding. Blending neighbours is what makes the progression actually pass
	through them.

	Enemies of equal cost are one tier, and which of them a slot becomes is a
	weighted roll on Priority. That is what stops a wave of identically priced
	enemies all coming out as whichever one happened to be looked at first.

	Before any of that, each class -- Generalist, Bomber, Venomous, Tank --
	works out how far it has unlocked. Every class climbs one cost scale shared
	by the whole game, from the cheapest enemy to the dearest, at its own pace
	(its ConversionBase / ConversionStep / ConversionJitter / MaxConversionBase
	in WaveConfig.ClassShares). An enemy unlocks when its class reaches its Cost.
	A class with nothing unlocked yet gets no slots; its share goes to the rest.

	Then the wave is split by class by WaveConfig.ClassShares -- between each
	class's Min and Max percent -- and each class fills its slots from what it
	has unlocked, the newest of it fading in until the next one arrives.
]=]

local WaveConfig = shared("WaveConfig")
local EnemyCombatConfig = shared("EnemyCombatConfig")
local weightedChoice = shared("weightedChoice")

local Randomize = Random.new()

--[=[
	How many zombies wave `wave` spawns.

	A flat step per wave, wandered by a share of that step so no two waves are
	the same size. The wander is applied to the wave's own total rather than
	added to a running figure -- a run of low rolls would otherwise drag the
	whole campaign below its line and never recover.
]=]
--[=[
	The size of wave `wave` read off WaveConfig.CountCurve, and the step the
	curve takes per wave at that point (what CountDeviation is a share of).

	Straight lines between the points; before the first point it is the first
	point's count, past the last one the last line carries on.
]=]
local function curveCount(curve, wave: number): (number, number)
	local first, second = curve[1], curve[2]
	local step = (second[2] - first[2]) / (second[1] - first[1])
	if wave <= first[1] then
		return first[2], step
	end

	for index = 1, #curve - 1 do
		local a, b = curve[index], curve[index + 1]
		step = (b[2] - a[2]) / (b[1] - a[1])
		if wave <= b[1] then
			return a[2] + step * (wave - a[1]), step
		end
	end

	local last = curve[#curve]
	return last[2] + step * (wave - last[1]), step
end

local function countForWave(wave: number): number
	local curve = WaveConfig.CountCurve
	if curve and #curve >= 2 then
		local base, step = curveCount(curve, wave)

		local deviation = math.abs(step) * (WaveConfig.CountDeviation or 0)
		if deviation > 0 then
			base += Randomize:NextNumber(-deviation, deviation)
		end

		return math.clamp(math.round(base), 1, WaveConfig.MaxCount)
	end

	local step = WaveConfig.CountPerWave
	local base = WaveConfig.MinCount + step * (wave - 1)

	local deviation = step * (WaveConfig.CountDeviation or 0)
	if deviation > 0 then
		base += Randomize:NextNumber(-deviation, deviation)
	end

	return math.clamp(math.round(base), WaveConfig.MinCount, WaveConfig.MaxCount)
end

--[=[
	How far wave `wave` leans from cheap to expensive, 0 to 1, for `class`.

	Each class can climb its own ladder at its own pace: ConversionBase,
	ConversionStep, ConversionJitter and MaxConversionBase on its ClassShares
	entry override the global ones, field by field. A class that sets none
	follows the global pace. MaxConversionBase is the roof: the class never
	climbs past it, however many waves go by.
]=]
-- The roof: how far up the cost scale `class` may ever climb, 0 to 1. Its own
-- MaxConversionBase, else the global one, else the top.
local function roofFor(class: string?): number
	local share = if class then (WaveConfig.ClassShares or {})[class] or {} else {}
	local roof = share.MaxConversionBase or WaveConfig.MaxConversionBase or 1
	return math.clamp(roof, 0, 1)
end

local function conversionForWave(wave: number, class: string?): number
	-- No class: the global pace, which is also the unlock level's
	local share = if class then (WaveConfig.ClassShares or {})[class] or {} else {}
	local base = share.ConversionBase or WaveConfig.ConversionBase
	local step = share.ConversionStep or WaveConfig.ConversionStep

	local conversion = base + step * (wave - 1)

	-- Wandered a little, so two waves at the same point on the ladder do not
	-- come out the same and the ramp cannot be memorised
	local jitter = share.ConversionJitter or WaveConfig.ConversionJitter or 0
	if jitter > 0 then
		conversion += Randomize:NextNumber(-jitter, jitter)
	end

	return math.clamp(conversion, 0, roofFor(class))
end

--[=[
	The enemies grouped into cost tiers, dearest first.

	Grouping rather than a flat sorted list, because everything at one price is
	interchangeable as far as the spend is concerned -- what separates them is
	Priority, rolled when a slot actually takes that tier.

	Sorted dearest first, which is the order the rung either side of the target
	is found in.
]=]
local function tiersOf(enemies: { [string]: { cost: number, weight: number? } })
	local byCost = {}

	for name, info in enemies do
		local cost = info.cost or WaveConfig.DefaultCost
		local tier = byCost[cost]

		if not tier then
			tier = {}
			byCost[cost] = tier
		end

		tier[name] = info.weight or 1
	end

	local tiers = {}
	for cost, weights in byCost do
		table.insert(tiers, { cost = cost, weights = weights })
	end

	table.sort(tiers, function(a, b)
		return a.cost > b.cost
	end)

	return tiers
end

--[=[
	`count` enemy names for one class, from its unlocked tiers (sorted cheapest
	first) at its unlock level `level` on the shared cost scale. Unshuffled.

	The newest unlocked tier fades in rather than taking over at once: its share
	starts at nothing the wave it unlocks and grows as the class climbs towards
	the next tier's cost, so it is the bulk of the class just as the next one
	arrives. Everything else in the class is the tier before it. With no next
	tier left to climb to, the newest is at full share. WaveConfig.Diversity of
	the slots ignore that and come from any unlocked tier, weighted towards the
	unlock level, so older enemies never vanish outright.

	`fadeTo` is the cost the newest tier finishes fading in at: the next locked
	tier's cost, or -- once every tier is unlocked -- the highest level the
	class can reach, its roof. So the last enemy of a class grows in steadily
	too, instead of taking the class over the wave it arrives.
]=]
local function fillClass(unlocked, count: number, level: number, fadeTo: number): { string }
	local slots = table.create(count)
	if count <= 0 or #unlocked == 0 then
		return slots
	end

	local newest = unlocked[#unlocked]
	local previous = unlocked[#unlocked - 1]

	-- How far the newest has faded in: 0 the wave it unlocks, 1 by the time the
	-- class reaches `fadeTo`. With nothing older to share with it is all of it.
	local newestShare = 1
	if previous and fadeTo > newest.cost then
		newestShare = math.clamp((level - newest.cost) / (fadeTo - newest.cost), 0, 1)
	end

	local diverse = math.floor(count * math.clamp(WaveConfig.Diversity, 0, 1) + 0.5)
	local laddered = count - diverse

	-- Every unlocked enemy, weighted by Priority and by how near its price is
	-- to the class's unlock level
	local spread = {}
	for _, tier in unlocked do
		for name, weight in tier.weights do
			spread[name] = weight / (1 + math.abs(tier.cost - level))
		end
	end

	for slot = 1, laddered do
		local takeNewest = previous == nil or Randomize:NextNumber() < newestShare
		local tier = if takeNewest then newest else previous
		slots[slot] = weightedChoice(tier.weights) or next(tier.weights)
	end

	for slot = laddered + 1, count do
		slots[slot] = weightedChoice(spread) or next(spread)
	end

	return slots
end

-- The class an enemy counts as: its Type when that is one the game knows,
-- Generalist otherwise -- the same rule NPCSystem applies when it spawns one
local function classOf(kind: string?): string
	if kind and EnemyCombatConfig.Types[kind] then
		return kind
	end
	return EnemyCombatConfig.DefaultType
end

--[=[
	How many of `count` slots each class gets, for the classes in `present`.

	Every class takes its Min first, scaled down together if the Mins add up to
	more than the whole wave. What is left goes out one slot at a time, to a
	random class still under its Max, weighted by how much room it has left --
	so each class lands somewhere between its Min and Max, differently from
	wave to wave. Slots no class may take, when the Maxes fall short of 100,
	go to the class with the most room by its Max, so the wave keeps its size.
]=]
local function splitByClass(count: number, present: { [string]: boolean }): { [string]: number }
	local shares = WaveConfig.ClassShares or {}

	local counts, caps = {}, {}
	local minTotal = 0

	for class in present do
		local share = shares[class] or {}
		local minPercent = math.clamp(share.Min or 0, 0, 100)
		local maxPercent = math.clamp(share.Max or 100, minPercent, 100)

		counts[class] = math.floor(count * minPercent / 100)
		caps[class] = math.floor(count * maxPercent / 100 + 0.5)
		minTotal += counts[class]
	end

	if minTotal > count then
		local scale = count / minTotal
		minTotal = 0
		for class, n in counts do
			counts[class] = math.floor(n * scale)
			minTotal += counts[class]
		end
	end

	for _ = 1, count - minTotal do
		local room = {}
		for class, n in counts do
			local headroom = caps[class] - n
			if headroom > 0 then
				room[class] = headroom
			end
		end

		local chosen = weightedChoice(room)
		if not chosen then
			-- Every class is at its Max: the rest goes to the roomiest one
			local bestCap = -1
			for class, cap in caps do
				if cap > bestCap then
					chosen, bestCap = class, cap
				end
			end
		end

		counts[chosen] += 1
	end

	return counts
end

--[=[
	Wave `wave`, as a list of enemy names to spawn, how many slots each class
	got, and the overall unlock level -- the dearest Cost any class has unlocked
	for it, for the log.

	Every class climbs the one cost scale shared by the whole game -- from the
	cheapest enemy there is to the dearest -- at its own ConversionBase /
	ConversionStep / ConversionJitter / MaxConversionBase, falling back to the
	top-level ones for any it leaves out. An enemy unlocks when its class
	reaches its Cost: a fast class brings its dearer enemies in sooner, and a
	class whose cheapest enemy is still above its level stays out of the wave
	entirely until it gets there.

	`enemies` is keyed by name, each holding a `cost`, optionally a `weight`, and
	optionally a `kind` -- its Type. An empty table gives an empty wave rather
	than an error -- a wave with nothing to spawn is a content problem, not a
	crash.
]=]
return function(
	wave: number,
	enemies: { [string]: { cost: number, weight: number?, kind: string? } }
): ({ string }, { [string]: number }, number)
	-- The one cost scale every class climbs
	local cheapestAll, dearestAll = math.huge, -math.huge
	for _, info in enemies do
		local cost = info.cost or WaveConfig.DefaultCost
		cheapestAll = math.min(cheapestAll, cost)
		dearestAll = math.max(dearestAll, cost)
	end

	if cheapestAll == math.huge then
		return {}, {}, 0
	end

	-- Each class's enemies, apart
	local byClass = {}
	for name, info in enemies do
		local class = classOf(info.kind)
		byClass[class] = byClass[class] or {}
		byClass[class][name] = info
	end

	-- Each class's unlock level this wave, on its own pace, and which of its
	-- tiers that lets in. The small slack is so an enemy priced exactly on the
	-- level is not lost to floating point.
	local present = {}
	local unlockedOf, levelOf, nextCostOf = {}, {}, {}
	local overall = cheapestAll

	for class, members in byClass do
		local level = cheapestAll + (dearestAll - cheapestAll) * conversionForWave(wave, class)

		-- tiersOf sorts dearest first; walk it from the cheap end
		local tiers = tiersOf(members)
		local unlocked, nextCost = {}, nil
		for index = #tiers, 1, -1 do
			local tier = tiers[index]
			if tier.cost <= level + 1e-6 then
				table.insert(unlocked, tier)
			else
				nextCost = tier.cost
				break
			end
		end

		if #unlocked > 0 then
			present[class] = true
			unlockedOf[class] = unlocked
			levelOf[class] = level
			nextCostOf[class] = nextCost
			overall = math.max(overall, unlocked[#unlocked].cost)
		end
	end

	if next(present) == nil then
		return {}, {}, overall
	end

	local count = countForWave(wave)
	local classCounts = splitByClass(count, present)

	local names = table.create(count)
	for class, classCount in classCounts do
		-- The newest fades in towards the next tier's cost, or towards the
		-- class's roof once there is no next tier
		local roofLevel = cheapestAll + (dearestAll - cheapestAll) * roofFor(class)
		local fadeTo = nextCostOf[class] or roofLevel
		for _, name in fillClass(unlockedOf[class], classCount, levelOf[class], fadeTo) do
			table.insert(names, name)
		end
	end

	-- Shuffled so each class, and the dearer slots within it, are spread
	-- through the wave. They are filled in blocks, and the spawner walks this
	-- list in order, a share of it a second -- unshuffled, a whole class would
	-- arrive in the same second or two.
	for index = #names, 2, -1 do
		local swap = Randomize:NextInteger(1, index)
		names[index], names[swap] = names[swap], names[index]
	end

	return names, classCounts, overall
end
