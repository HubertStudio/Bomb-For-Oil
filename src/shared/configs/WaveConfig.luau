--!nonstrict

--[=[
	How each wave is sized, what it is made of, and how it is let out.

	The night is made of waves now, one after another for as long as it lasts:
	each wave comes out over SpawnSeconds, and once every zombie in it is dead
	the next one follows WaveDelay seconds later. The wave number keeps counting
	from one night to the next, so the second night picks up where the first
	left off.

	Two numbers per wave decide what is in it, and nothing else:

	  count      -- how many zombies spawn, growing MinCount to MaxCount
	  conversion -- 0 to 1, how far the wave leans from cheap to expensive

	Conversion is the whole difficulty dial. At 0 every slot is filled with the
	cheapest enemy there is; at 1 every slot is the dearest; in between the wave
	is a mix that averages out somewhere along that line. It rises by a fixed
	step each wave, so the waves slowly turn over from fodder to elites while
	the count grows underneath them.

	Costs are per enemy, read from a Cost attribute on its Configuration in
	ServerStorage.Enemies -- the same place Health, Damage and Speed come from.
	Only the spread between them matters, not the absolute numbers: costs of
	1/3/6 and 10/30/60 give exactly the same waves.
]=]

return {
	-- The wave starts here and stops growing here
	MinCount = 10,
	MaxCount = 800,

	-- How many more zombies each wave brings. A flat step rather than a ratio,
	-- so the ramp is a straight line: at 20 a wave it takes twenty waves to
	-- reach four hundred.
	CountPerWave = 2,

	-- THE WAVE SIZE CURVE: when set, it replaces MinCount and CountPerWave
	-- (MaxCount still caps it). Each point is { wave, zombies }; the waves in
	-- between are on a straight line, and past the last point the last line
	-- carries on, for ever.
	--
	-- Three phases, tuned with balance/run_sim.py for solo play:
	--   waves 1-10   gentle: a careless beginner can reach the first boss
	--   waves 10-30  steep: a careful beginner tops out around wave 30
	--   wave 30+     slow (+1.25 a wave): an expert's extra damage carries
	--                them past the hour mark
	--
	-- Waves 4-10 cut down here, the tutorial's place (the user, 12-10: "nerf
	-- the numbers of zombies in each wave 4-10, to progress smoother"): 9 up
	-- to 14 of the full ones a wave, and 18 on wave 10 (were 13-18, and 40);
	-- the totals are FodderCurve's, below. Waves 1-3 as they were, for PLAY
	-- AGAIN, where the tutorial's do not come.
	CountCurve = {
		{ 1, 10 },
		{ 3, 12 },
		{ 4, 9 },
		{ 9, 14 },
		{ 10, 18 },
		{ 11, 20 },
		{ 19, 28 },
		{ 20, 60 },
		{ 21, 42 },
		{ 29, 60 },
		{ 30, 120 },
		{ 31, 69 },
		{ 39, 130 },
		{ 40, 200 },
		{ 80, 400 },
	},

	-- How far a wave's size may wander, as a share of that step. At 0.1 a
	-- twenty-a-wave ramp lands within two either way, so no two waves are quite
	-- the same size without the ramp itself losing its shape.
	--
	-- Applied to the wave's own total rather than carried forward, so a run of
	-- low rolls cannot drift the whole campaign off its line.
	CountDeviation = 0.1,

	-- FALLBACK PACE: each class in ClassShares below climbs the cost scale at
	-- its own ConversionBase, ConversionStep, ConversionJitter and
	-- MaxConversionBase. These top-level ones are used only by a class that
	-- leaves one of them out.
	--
	-- Where the conversion starts and what each wave adds to it. Clamped to 1,
	-- so a step of 0.05 arrives at an all-elite wave on wave 21 and stays there
	-- while the count keeps climbing.
	--
	-- Raising the base makes the first waves harder; raising the step makes
	-- the whole game turn over faster.
	ConversionBase = 0.0,
	ConversionStep = 0.1,

	-- How far the rung may wander on any given wave, either way. Two waves at
	-- the same point on the ladder should not come out the same, and a run of
	-- identical waves reads as scripted -- this is what stops the curve being a
	-- straight line you can memorise.
	ConversionJitter = 0.03,

	-- The roof on the conversion: it climbs wave after wave but never past
	-- this. Fallback for a class that does not set its own MaxConversionBase.
	-- 1 means no roof.
	MaxConversionBase = 1,

	-- Share of the wave that ignores the ladder entirely.
	--
	-- The ladder decides what the wave is mostly made of, and on its own that
	-- is all the wave is -- one enemy, or two while it changes over. This is the
	-- slice that comes from anywhere on the ladder instead, so there is always
	-- something else in the crowd.
	--
	-- Those slots are rolled across every enemy, weighted by Priority and by
	-- how near their price is to this wave's rung: mostly neighbours,
	-- occasionally something well above or below. At 0 the wave is the pure
	-- ladder.
	Diversity = 0.25,

	-- What an enemy costs when its Configuration does not say
	DefaultCost = 1,

	-- PACING: how a wave is let out, rather than what is in it.

	-- Seconds a wave takes to come out: an even share of it every second, from
	-- the moment it starts -- 120 zombies over 10 seconds is 12 a second.
	SpawnSeconds = 10,

	-- WHERE ON A ZOMBIEPART THEY COME OUT: as near the oil tank as there is
	-- room for (spawnSpread). The pad is cut into rows across it from its
	-- edge nearest the tank to its back one, each as deep as the zombies
	-- stand apart; a zombie comes out in the front row while it holds fewer
	-- than this many zombies to a 10 by 10 stud patch, else in the first row
	-- behind it with room -- and anywhere on the pad once every row is full.
	-- 2 is about 7 studs between them (and rows about 7 studs deep). 0 spreads
	-- them evenly over the whole pad. The boss is not affected.
	SpawnDensity = 2,

	-- Seconds between a wave being wiped out and the next one starting, while
	-- it is still night. Calling Day in that gap brings it straight away.
	WaveDelay = 5,

	-- THE CUTSCENE (the Cutscene place, before its tutorial: OnboardingPhase)
	-- has no waves: its zombies come out one after another for as long as
	-- anyone is alive, never the Boss -- from the cutscene's own enemies
	-- (ServerStorage.CutsceneEnemies), whose costs make its ladder.
	--
	-- The zombie costs are unlocked one by one, cheapest first: every distinct
	-- Cost among them is a rung, unlocked along the fight's clock below. Each
	-- zombie is one of those unlocked so far: split by class by ClassShares
	-- below (each class's Max), and each class's among its unlocked enemies by
	-- Priority.
	--
	-- As the cutscene ends, CutsceneStart of the cheapest are standing at the
	-- spawn already, with no rise out of the ground. Then the stream, one at a
	-- time, up to the rush: one every StreamRushInterval seconds -- 0.1 is ten
	-- a second.
	CutsceneStart = 10,
	StreamRushInterval = 0.1,

	-- The cutscene's fight by the clock instead (the user, 12-10: "shorten the
	-- time till big rush and smoothen it, i dont want to suddenly have a big
	-- rush, for first 20 seconds should be really easy"; then: "give them easy
	-- first 10 seconds, instead of 20", "buildup should be 15 seconds"), from
	-- the stream's start (NPCService:_startStream):
	--   0 to CutsceneEasySeconds: the cheapest only, one every
	--     CutsceneEasyInterval -- easy;
	--   then to CutsceneRushSeconds: built up smoothly, the dearer costs
	--     coming in along the way and the pace quickening from the easy one to
	--     the rush's (StreamRushInterval), the dearest last;
	--   then the rush till the zombies get them -- no forced end (the user).
	CutsceneEasySeconds = 10,
	CutsceneEasyInterval = 2,
	CutsceneRushSeconds = 25,
	-- The most on the field at once: at it, the stream waits for kills, at
	-- its own pace still
	StreamMaxAlive = 500,

	-- Seconds after a wave starts before it can be skipped (the SkipWave
	-- button): the next wave comes then and there, on top of whatever is still
	-- alive of this one. Never while a wave is still coming out.
	SkipCooldown = 5,

	-- The ceiling on zombies alive on the map for a skip: at this many or more
	-- the wave cannot be skipped, until enough of them are killed to bring it
	-- back under.
	MaxAliveForSkip = 1000,

	-- Extra enemies spawned on top of the planned wave, picked purely at random
	-- by Priority -- outside the class shares and the cost ladder. 0 for none.
	ExtraRandomCount = 0,

	-- THE BOSS: the enemy -- its Configuration in ServerStorage.Enemies -- that
	-- is never part of the planned waves above. It comes on its own instead,
	-- one of it, first out of every BossEvery'th wave (1 for every wave, 10 for
	-- waves 10, 20, 30...), from a BossPart rather than a ZombiePart. While it
	-- is alive the waves after it can still be skipped, all but the one that
	-- brings the next boss -- BossEvery - 1 of them -- so two are never on the
	-- field at once. Nil Boss for none.
	Boss = "KingHajdhal",
	BossEvery = 10,

	-- How much of its base Health each boss after the first adds. At 2 (12-06,
	-- the user: "10k, then plus 20k: the second boss has 30k, the third 50k")
	-- the boss has 10k on wave 10, 30k on wave 20, 50k on wave 30, 590k on
	-- wave 300. Was 1 (10k, 20k, 30k). 0 for the same boss every time.
	BossHealthGrowth = 2,

	-- And it grows in size with it: each boss after the first is this much
	-- bigger than the base model (+5% a boss), up to BossScaleMax times. The
	-- base boss is ~25 studs tall and the hall door ~36, so past ~1.4 its head
	-- goes through the hall roof once it walks in to the tank.
	BossScaleGrowth = 0.05,
	BossScaleMax = 2,

	-- ZOMBIES TOUGHEN UP (12-06, the user: "increase the HP of the zombies by
	-- 1% every wave from wave 25"): every zombie but the boss has this much
	-- more of its Health per wave past HealthGrowthFrom, on a straight line
	-- (not compounding): +10% on wave 35, +100% on 125, +275% on 300.
	HealthGrowthFrom = 25,
	HealthGrowthPerWave = 0.01,

	-- LEVEL 1 ZOMBIES COME IN FOURS (12-06, the user: more level 1 zombies in
	-- the first waves, more satisfying, not harder): every SplitEnemy the wave
	-- plans spawns as SplitCount of them, each with 1 / SplitCount of its
	-- Health, damage and bones. At 4 a 100 HP Blime is four 25 HP ones: one
	-- T1 shot (35) each, so a wave has twice the zombies of the pairs but the
	-- same shots to clear, total health, damage and bones. Was 2 (pairs, 50 HP
	-- = two shots). Nil SplitEnemy for none.
	SplitEnemy = "Blime",
	SplitCount = 4,

	-- EARLY FODDER (12-06, the user: "wave 5 60, wave 7 65, wave 9 75"): up
	-- to FodderUntil, a wave short of FodderCurve's count ({ wave, zombies },
	-- straight lines between) is topped up to it with split SplitEnemy
	-- (one-shot 25 HP Blimes). The planner swaps Blimes for Blooms and
	-- Mirojanes from wave 5, so the top-up is what keeps the horde growing.
	FodderUntil = 9,
	--
	-- Lower here, the tutorial's place (the user, 12-10: "wave 4 should have
	-- like 25, wave 5 like 35 and smooth it on until 75 zombies on the last
	-- wave"): 25, 35, then 8 more a wave -- 43, 51, 59, 67 -- to the first
	-- boss wave's 75 (FirstBossWaveFloor). Were 55 up to 75, and 90. PLAY
	-- AGAIN's first waves 14, 17, 20 (were 40 to 50).
	FodderCurve = {
		{ 1, 14 },
		{ 3, 20 },
		{ 4, 25 },
		{ 5, 35 },
		{ 9, 67 },
	},

	-- MID-GAME HORDE (12-06, the user: "from wave 11 to 30 there must always
	-- be a good bunch of level 1"): from FodderExtraFrom to FodderExtraUntil
	-- every wave gets FodderExtraCurve's count of split SplitEnemy (one-shot
	-- Blimes) ON TOP of what it plans: 55 on wave 11, 45 on 20, 30 on 30, then
	-- none -- the late waves are left to get hard. Easy kills: on wave 11 they
	-- add ~18% to the wave's health, on wave 30 ~2%.
	FodderExtraFrom = 11,
	FodderExtraUntil = 30,
	FodderExtraCurve = {
		{ 11, 55 },
		{ 20, 45 },
		{ 30, 30 },
	},

	-- BOSS WAVE HORDE (12-06, the user: "for the boss ... 90, no more"): a
	-- boss wave with fewer than BossWaveFloor zombies (the boss not counted)
	-- is topped up to it with fodder: split Blimes, and BossFodderBloomShare
	-- of them Blooms (FodderSecond, 200 HP) -- easy kills that make the boss
	-- arrive with a crowd. Waves already that big get nothing.
	BossWaveFloor = 90,
	-- The first boss wave's own, here (wave 10, the user, 12-10): 75, on from
	-- wave 9's 67, rather than 90. Later boss waves keep BossWaveFloor.
	FirstBossWaveFloor = 75,
	FodderSecond = "Bloom",
	BossFodderBloomShare = 1 / 3,

	-- WHERE THE HORDE GATHERS (12-06, the user: spawn them farther so a horde
	-- forms, and the boss wave's zombies with the boss): zombies come out
	-- around a point SpawnFromFront studs back along the ZombiePart from its
	-- edge nearest the tank (was 0: right at that edge), and on a boss wave
	-- around the BossPart instead (BossWaveAtBoss), so the whole wave walks
	-- the lane together. SpawnDensity still decides how tightly they pack.
	SpawnFromFront = 100,
	BossWaveAtBoss = true,

	-- MINI BOSSES (12-06, the user: "from wave 15 ... take one zombie type,
	-- 2x to 3x his size, 5x more HP ... the higher the waves, the more mini
	-- boss"): from MiniBossFrom, MiniBossFirst of the wave's zombies are
	-- picked at random to come out as mini bosses, and one more every
	-- MiniBossEvery waves after (wave 15: 1, 20: 2, 25: 3 ... 100: 18), never
	-- more than MiniBossMaxShare of the wave. A mini boss is drawn
	-- MiniBossScale times bigger (rolled between the two), with
	-- MiniBossHealth times the health and MiniBossReward times the bones.
	-- Types in MiniBossSkip are never picked (a giant bomber still only
	-- blows up once).
	MiniBossFrom = 15,
	MiniBossFirst = 1,
	MiniBossEvery = 5,
	MiniBossMaxShare = 0.15,
	MiniBossScale = { 2, 3 },
	MiniBossHealth = 5,
	MiniBossReward = 5,
	MiniBossSkip = { Bomber = true },

	-- THE RUN LOST: when the tank is destroyed the zombies still standing burn
	-- down over a few seconds instead of vanishing. Every SunriseTickInterval
	-- seconds each survivor loses a separately rolled share of the health it
	-- spawned with, between these two -- so they die at staggered times rather
	-- than together. At 0.2-0.6 a tick a full-health zombie lasts between 2 and
	-- 5 ticks.
	SunriseTickInterval = 1,
	SunriseMinPercent = 0.2,
	SunriseMaxPercent = 0.6,

	-- How much of each wave each class takes, as percentages of the wave's
	-- count. Keyed by the enemy Type (EnemyCombatConfig.Types); an enemy with no
	-- Type counts as Generalist.
	--
	-- Every class first gets its Min. The slots left over are handed out one at
	-- a time, at random, to classes still under their Max -- so a wave lands
	-- somewhere between the two for each, differently every wave. Within a
	-- class, which enemies fill its slots still follows the cost ladder above.
	--
	-- Keep the Mins adding up to 100 or less, and the Maxes to 100 or more:
	--   * Mins over 100 are scaled down to fit.
	--   * Maxes under 100 leave slots no class may take; those go to whichever
	--     class has the most room by its Max, so the wave keeps its size.
	-- A class with no enemies in ServerStorage simply gets nothing, and its
	-- slots go to the rest.
	--
	-- Each class climbs the game's one cost scale -- from the cheapest enemy
	-- there is (0) to the dearest (1) -- at its own pace: ConversionBase is where
	-- it starts, ConversionStep what each wave adds, ConversionJitter how much a
	-- wave may wander, MaxConversionBase the roof it never climbs past.
	--
	-- An enemy unlocks when its class reaches its Cost, so a class's own step
	-- decides when its dearer enemies arrive: with Generalists at Cost 1 and 2
	-- on a scale running 1 to 5, a step of 0.27 brings the Cost 2 one in on
	-- wave 2. A class whose cheapest enemy is still above its level stays out
	-- of the wave until it gets there, whatever its Min, and its share goes to
	-- the other classes.
	--
	-- Within a class the newest unlocked enemy fades in: none the wave it
	-- unlocks, the bulk of the class by the time the next one arrives.
	--
	-- PLACEHOLDER BALANCE: starting numbers, not tuned -- and tuned per night
	-- when they were, so they climb a good deal faster now that every wave
	-- steps them.
	ClassShares = {
		Generalist = {
			Min = 30,
			Max = 100,
			ConversionBase = 0.0,
			-- Slower than the others: Mirojane from wave 6-7 and Zumba from
			-- wave 10-11, so a beginner still on the T1 gun is not swamped
			ConversionStep = 0.04,
			ConversionJitter = 0.03,
			MaxConversionBase = 0.8,
		},
		GeneralistSpecial = {
			Min = 0,
			Max = 60,
			ConversionBase = 0.0,
			ConversionStep = 0.05,
			ConversionJitter = 0.03,
			MaxConversionBase = 1,
		},
		Bomber = {
			Min = 0,
			Max = 20,
			ConversionBase = 0.0,
			ConversionStep = 0.05,
			ConversionJitter = 0.03,
			MaxConversionBase = 1,
		},
		Venomous = {
			Min = 0,
			Max = 20,
			ConversionBase = 0.0,
			ConversionStep = 0.05,
			ConversionJitter = 0.03,
			MaxConversionBase = 1,
		},
		Tank = {
			Min = 0,
			Max = 20,
			ConversionBase = 0.0,
			ConversionStep = 0.05,
			ConversionJitter = 0.03,
			MaxConversionBase = 1,
		},
	},
}
