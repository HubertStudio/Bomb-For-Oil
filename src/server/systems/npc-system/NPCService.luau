--!nonstrict

local ServerStorage = game:GetService("ServerStorage")
local Net = shared("Net")
local NPCSystem = shared("NPCSystem")
local Observers = shared("Observers")
local weightedChoice = shared("weightedChoice")
local planWave = shared("planWave")
local spawnSpread = shared("spawnSpread")
local WaveConfig = shared("WaveConfig")
local DayNightConfig = shared("DayNightConfig")
local RewardConfig = shared("RewardConfig")
local DifficultyConfig = shared("DifficultyConfig")
local Signal = shared("Signal")
local Profiler = shared("Profiler")
local Randomize: Random = Random.new()

-- Same namespace GameplayService opens -- Net caches namespaces by name
local ns = Net.Server("Gameplay")
local npcCaptured = ns:Event("NpcCaptured")

--[=[
	The zombies. A night is a run of waves, one after another -- StartNight to
	StopNight -- WAVES_PER_NIGHT of them (the user, 12-11: "each night is 5
	waves"): night n is waves 5n-4 to 5n, so a night picked up again after a
	Rebuild, part way, ends where it would have. Its last can't be skipped,
	and once it is wiped out nothing follows -- GameplayService brings Day
	(IsLastWave). Each wave goes through:

	  Spawning  coming out: an even share of it every second, for
	            WaveConfig.SpawnSeconds, on each ZombiePart as near the oil
	            tank as there is room, a row at a time from its front edge
	            (spawnSpread, WaveConfig.SpawnDensity)
	  Fighting  all of it out; waiting for every zombie to be dead
	  Waiting   wiped out, and the next wave comes WaveConfig.WaveDelay
	            seconds later -- unless it was the night's last: then
	            nothing follows, and GameplayService brings Day

	WaveCleared fires each time a wave is wiped out. The wave number keeps
	counting from one night to the next.

	What the clients see of it, on the workspace:

	  Wave         the wave on the field -- or, between waves and by day, the
	               last one there was (0 before the first)
	  WaveState    Spawning, Fighting or Waiting; nil by day
	  WaveSize     how many zombies the wave brought
	  ZombiesLeft  how many are still to kill: alive, plus still to come out
	  BossAlive    true while a boss is on the field (WaveConfig.Boss): until it
	               is dead the waves can be skipped only up to the next boss's
	  NextWaveAt   while Waiting, the server time (GetServerTimeNow) the next
	               wave starts at
	  SkipWaveAt   the server time the wave can be skipped from (SkipWave):
	               WaveConfig.SkipCooldown after it started; nil by day, and
	               on the night's last wave, which can't be skipped
	  NightLastWave  the night's last wave (the clients' milestones: the night
	               is the WAVES_PER_NIGHT waves up to it); kept by day, the
	               night before's
]=]

-- Spawn pacing and the burn when the run is lost. All of it is tuned in
-- WaveConfig, next to the wave's size and make-up; see there for what each
-- one does.
local EXTRA_RANDOM_COUNT = WaveConfig.ExtraRandomCount or 0
local SPAWN_SECONDS = math.max(1, math.floor(WaveConfig.SpawnSeconds or 10))
local SPAWN_DENSITY = math.max(0, tonumber(WaveConfig.SpawnDensity) or 0)
local WAVE_DELAY = math.max(0, WaveConfig.WaveDelay or 10)
local SKIP_COOLDOWN = math.max(0, WaveConfig.SkipCooldown or 15)
local MAX_ALIVE_FOR_SKIP = WaveConfig.MaxAliveForSkip or math.huge
local SUNRISE_TICK_INTERVAL = WaveConfig.SunriseTickInterval
local SUNRISE_MIN_PERCENT = WaveConfig.SunriseMinPercent
local SUNRISE_MAX_PERCENT = WaveConfig.SunriseMaxPercent
-- How many waves a night is (DayNightConfig)
local WAVES_PER_NIGHT = math.max(1, math.floor(DayNightConfig.wavesPerNight or 5))

-- How often a wave is counted for the zombies it has left, in seconds
local CLEAR_CHECK_INTERVAL = 0.25

-- Enemies spawn inside the PrimaryPart of models carrying this tag
local ZOMBIE_SPAWN_TAG = "ZombiePart"

-- The boss comes out of one of these instead, never a ZombiePart: a model
-- carrying the tag, spawned in its PrimaryPart the same way, or a part
-- carrying it itself
local BOSS_SPAWN_TAG = "BossPart"

-- Which enemy is the boss, and every how many waves it comes (WaveConfig)
local BOSS_NAME = WaveConfig.Boss
local BOSS_EVERY = math.max(1, math.floor(WaveConfig.BossEvery or 1))

-- Whether wave `wave` brings the boss
local function isBossWave(wave: number): boolean
	return BOSS_NAME ~= nil and wave % BOSS_EVERY == 0
end

-- The count a { { wave, count }, ... } curve gives on `wave`: straight lines
-- between its points, flat before the first and after the last
local function curveAt(curve, wave: number): number
	if not curve or #curve == 0 then
		return 0
	end
	if wave <= curve[1][1] then
		return curve[1][2]
	end
	for index = 2, #curve do
		local a, b = curve[index - 1], curve[index]
		if wave <= b[1] then
			return math.round(a[2] + (b[2] - a[2]) * (wave - a[1]) / (b[1] - a[1]))
		end
	end
	return curve[#curve][2]
end

-- A boss with no Configuration to spawn from, said once rather than every wave
local warnedNoBoss = false

-- A random point across the spawn pad's top face, for the boss: the zombies
-- come out as near the oil tank as there is room instead (spawnSpread). Only
-- the footprint is randomised -- randomising the height too would drop
-- enemies at arbitrary depths inside the pad, and the renderer's ground
-- raycast starts from whatever Y it is handed.
local function randomPointInPart(part: BasePart): Vector3
	local half = part.Size / 2
	local offset = Vector3.new(
		Randomize:NextNumber(-half.X, half.X),
		half.Y  + 2,
		Randomize:NextNumber(-half.Z, half.Z)
	)
	return (part.CFrame * CFrame.new(offset)).Position
end

local NPCService = {
	_activeSystem = {},
	_spawnModels = {}, -- set of models tagged ZOMBIE_SPAWN_TAG, kept live by observeTag
	_bossPads = {}, -- set of instances tagged BOSS_SPAWN_TAG, kept live the same way
	-- [pad] = how it lets zombies out this second (spawnSpread), cleared every
	-- second of a wave coming out (_spreadOf)
	_spreads = {},
	_nightActive = false,
	-- Bumped to abandon a wave's thread -- its spawning, its wait for the
	-- clear, its wait for the next wave -- when the night ends or the wave is
	-- sent again
	_waveToken = 0,
	_sunriseToken = 0, -- same idea for the burn when the run is lost

	-- The wave on the field, or the last one there was. Drives the wave curves
	-- in WaveConfig: how many zombies come, and how far up the cost ladder.
	_wave = 0,
	-- Whether wave _wave has been wiped out
	_waveCleared = false,
	-- Spawning, Fighting or Waiting; nil when no night is on
	_waveState = nil,
	-- The night's last wave (WAVES_PER_NIGHT), set as the night starts
	_nightLast = 0,
	-- The wave on the field is the night's last: once it is wiped out, no
	-- other follows, and it can't be skipped (_startWave)
	_finalWave = false,
	-- The server time the wave on the field can be skipped from
	_skipAt = math.huge,
	-- Nobody alive to fight: the zombies only wander (SetRoaming)
	_roaming = false,
	-- How much of their Configuration's health and damage the zombies come
	-- out with, by the game's difficulty (SetDifficulty)
	_healthScale = 1,
	_damageScale = 1,

	-- Fired (wave) each time a wave is wiped out: every zombie in it out and
	-- dead. GameplayService brings Day on it once Day has been called.
	WaveCleared = Signal.new(),
}

-- The live NPC system, for anything that needs to query or damage the wave --
-- the defences, most obviously. Nil until onStart has run.
function NPCService:GetSystem()
	return self._activeSystem
end

-- Picks a random spawn pad out of `pads` -- a tagged model's PrimaryPart, or a
-- tagged part itself -- or nil if there is none to pick.
function NPCService:_pickSpawnPart(pads): BasePart?
	local parts = {}
	for pad in pads do
		local primary = if pad:IsA("BasePart")
			then pad
			elseif pad:IsA("Model") then pad.PrimaryPart
			else nil
		if primary then
			table.insert(parts, primary)
		end
	end

	if #parts == 0 then
		return nil
	end

	return parts[Randomize:NextInteger(1, #parts)]
end

local function _compileEnemies(enemies: Folder)
	local enemyWeights = {}
	local enemyConfig = {}

	for _, enemy in enemies:GetChildren() do
		if not enemy:IsA("Configuration") then
			continue
		end

		local enemyType = enemy.Name
		local weight = enemy:GetAttribute("Priority") or 1

		if enemyType then
			enemyWeights[enemyType] = weight

			-- Read off the Configuration, the same way Priority is. The numbers
			-- below are only what an enemy falls back to when it does not say --
			-- they used to be written here for every type regardless, so a
			-- Configuration could set whatever it liked and every zombie still
			-- spawned with a hundred health.
			enemyConfig[enemyType] = {
				Health = enemy:GetAttribute("Health") or 100,
				Damage = enemy:GetAttribute("Damage") or 10,
				Speed = enemy:GetAttribute("Speed") or 6,

				-- How far off this enemy can attack from, and how many seconds
				-- pass between its attacks. Both left nil when the Configuration
				-- does not say, so the defaults live in one place -- CreateNPC --
				-- rather than being restated here.
				Range = enemy:GetAttribute("Range"),
				FireRate = enemy:GetAttribute("FireRate"),

				-- What this enemy goes after. See EnemyCombatConfig.Types.
				Type = enemy:GetAttribute("Type"),

				-- A bomber's distance bands to the nearest player: inside Min it
				-- blows up on them, between Min and Max it follows them, past Max
				-- it goes for the nearest defence or the tank. Nil when not set,
				-- which leaves the bomber ignoring players as before.
				PlayerMinDistance = enemy:GetAttribute("PlayerMinDistance"),
				PlayerMaxDistance = enemy:GetAttribute("PlayerMaxDistance"),

				-- How far a bomber's blast reaches: every player, defence and the
				-- tank inside it takes its Damage. Nil when not set; Attack then
				-- falls back to PlayerMinDistance, then Range.
				BlastRadius = enemy:GetAttribute("BlastRadius"),

				-- What a Venomous's death blast deals, apart from the Damage
				-- of its melee hits. Nil when not set; it then blasts for its
				-- Damage.
				ExplodeDamage = enemy:GetAttribute("ExplodeDamage"),

				-- Bones dropped when it dies, as a NumberRange. Rolled per
				-- enemy at spawn rather than per kill, so a wave is worth what
				-- it is worth before anyone starts shooting it.
				Reward = enemy:GetAttribute("Reward"),

				-- The odds that it drops those bones at all, as a percentage --
				-- 20 is a fifth of kills. Not every zombie leaves something
				-- behind.
				ChanceReward = enemy:GetAttribute("ChanceReward"),

				-- What a slot in the wave pays to be this enemy rather than the
				-- cheapest one. Only the wave planner reads it.
				Cost = enemy:GetAttribute("Cost") or WaveConfig.DefaultCost,
			}
		end
	end

	return enemyConfig, enemyWeights
end

--[=[
	A number of bones from a Reward range, or zero.

	Zero covers both an enemy that was never worth anything and one that lost
	the ChanceReward roll -- nothing downstream distinguishes them, because a
	drop of nothing is not a drop.

	Rolled at spawn rather than on death so the drop is decided with the enemy
	rather than with whoever happened to land the last hit.
]=]
local function rollReward(range: NumberRange?, chancePercent: number?): number
	if typeof(range) ~= "NumberRange" then
		return 0
	end

	-- A percentage, out of a hundred: 20 is a fifth of kills, 100 is all of
	-- them. Read as written rather than guessed at, so 1 is one percent and
	-- not a certainty.
	local percent = if typeof(chancePercent) == "number"
		then chancePercent
		else RewardConfig.DefaultChancePercent

	if percent <= 0 then
		return 0
	end

	if percent < 100 and Randomize:NextNumber() * 100 >= percent then
		return 0
	end

	return math.floor(Randomize:NextNumber(range.Min, range.Max) + 0.5)
end

function NPCService:onStart()
	self._activeSystem = NPCSystem.new()
	-- Set before there was a system to set it on
	self._activeSystem:SetRoaming(self._roaming)
	task.wait(1)
	self._activeSystem:Init()

	Observers.observeTag(ZOMBIE_SPAWN_TAG, function(model)
		self._spawnModels[model] = true
		return function()
			self._spawnModels[model] = nil
		end
	end)

	Observers.observeTag(BOSS_SPAWN_TAG, function(pad)
		self._bossPads[pad] = true
		return function()
			self._bossPads[pad] = nil
		end
	end)
end

-- The wave as the clients see it: Wave, WaveState and NextWaveAt (see the top
-- of this file). The state last, so whatever reacts to it finds the other two
-- already written.
function NPCService:_setWaveState(state: string?, nextWaveAt: number?)
	self._waveState = state
	workspace:SetAttribute("NextWaveAt", nextWaveAt)
	workspace:SetAttribute("Wave", self._wave)
	workspace:SetAttribute("WaveState", state)
end

-- ZombiesLeft, written only when it changes: it is counted four times a second
function NPCService:_setZombiesLeft(left: number?)
	if workspace:GetAttribute("ZombiesLeft") ~= left then
		workspace:SetAttribute("ZombiesLeft", left)
	end
end

-- BossAlive, the same way: true while one is on the field, gone otherwise
function NPCService:_setBossAlive(alive: boolean)
	local value = if alive then true else nil
	if workspace:GetAttribute("BossAlive") ~= value then
		workspace:SetAttribute("BossAlive", value)
	end
end

--[=[
	Called by GameplayService when the day/night machine settles into Night:
	the waves start, with the one after the last there was -- or that one
	again, when it was never wiped out. A night only ends with its wave still
	standing when the tank fell to it, and a Rebuild brought the day: then the
	next night starts from the wave it fell to (the user, 11-21: "rebuild
	should start from the same last wave"). Wave 1 for the first night.
]=]
function NPCService:StartNight()
	if self._nightActive then
		return
	end
	self._nightActive = true

	-- Cancel a burn still working through the last of a lost run
	self._sunriseToken += 1
	-- The night ends with the last wave of its block of WAVES_PER_NIGHT: from
	-- wave 1, wave 5; picked up again at wave 8 after a Rebuild, wave 10
	local first = self:_nextNightWave()
	self._nightLast = math.ceil(first / WAVES_PER_NIGHT) * WAVES_PER_NIGHT
	workspace:SetAttribute("NightLastWave", self._nightLast)
	self:_startWave(first)
end

-- Whether `wave` is the night's last: once it is wiped out Day comes
-- (GameplayService)
function NPCService:IsLastWave(wave: number): boolean
	return self._nightActive and wave >= self._nightLast
end

-- The wave the next night starts with (StartNight)
function NPCService:_nextNightWave(): number
	return if self._waveCleared then self._wave + 1 else math.max(self._wave, 1)
end

-- NextWave on the workspace: the day's "Next Wave" line (DayNightController),
-- which cannot tell the last wave beaten from the last wave lost to
function NPCService:_publishNextWave()
	workspace:SetAttribute("NextWave", self:_nextNightWave())
end

--[=[
	Ends the night: no more waves, and whatever is still standing is burnt
	down over a few seconds -- killed rather than deleted, so it dies through
	the usual death path, and clients get the defeat effects instead of the
	NPCs blinking out. Day only comes once the wave is wiped out, so there is
	only ever anything left to burn when the run has been lost.

	`lost`: the tank fell to the wave on the field, so the next night -- after
	a Rebuild -- starts with it again (StartNight), even when its last zombie
	went down in the same moment as the tank and it counted as wiped out.
]=]
function NPCService:StopNight(lost: boolean?)
	if not self._nightActive then
		return
	end
	self._nightActive = false
	-- Abandon the wave's thread, whatever it was doing
	self._waveToken += 1
	if lost then
		self._waveCleared = false
		self:_publishNextWave()
	end
	self:_setWaveState(nil)
	self:_setZombiesLeft(nil)
	self:_setBossAlive(false)
	self._skipAt = math.huge
	workspace:SetAttribute("SkipWaveAt", nil)

	-- Each burn gets its own token, so one still running is abandoned if the
	-- night is picked back up before the wave has finished dying.
	self._sunriseToken += 1
	local token = self._sunriseToken

	task.spawn(function()
		while self._sunriseToken == token and not self._nightActive do
			local damaged =
				self._activeSystem:DamageAllPercent(SUNRISE_MIN_PERCENT, SUNRISE_MAX_PERCENT)

			-- Wave is gone; nothing left to burn
			if damaged == 0 then
				break
			end

			task.wait(SUNRISE_TICK_INTERVAL)
		end
	end)
end

--[=[
	Whether the zombies only wander: while nobody in the server is alive to
	fight (GameplayService), nothing attacks -- not the tank, not a defence --
	and they walk about where they are instead (Chase), until someone is back.
	The night goes on: a wave still comes out, and wanders with the rest.
]=]
--[=[
	The game's difficulty, a DifficultyConfig name (GameplayService): every
	zombie spawned from now on has its health, its hits and its blast that
	many times what its Configuration says -- Medium 1.5, Hard 2.
]=]
function NPCService:SetDifficulty(name: string)
	local zombies = DifficultyConfig.Zombies[name] or DifficultyConfig.Zombies[DifficultyConfig.Default]
	self._healthScale = zombies.Health
	self._damageScale = zombies.Damage
end

function NPCService:SetRoaming(roaming: boolean)
	self._roaming = roaming
	local system = self._activeSystem
	if system.SetRoaming then
		system:SetRoaming(roaming)
	end
end

-- Whether the night is between waves: the last one wiped out, nothing left on
-- the field to wait for
function NPCService:IsBetweenWaves(): boolean
	return self._nightActive and self._waveCleared
end

--[=[
	Skips ahead: the next wave comes now, on top of whatever is still alive of
	this one -- and from then on it is all one wave, wiped out when every
	zombie on the field is dead. Never on the night's last wave, which has no
	next (the user, 12-11: "you can still skip wave, but not the last one").
	Only once the wave is all out,
	SKIP_COOLDOWN seconds after it started, and with fewer than
	MAX_ALIVE_FOR_SKIP zombies alive on the map. A boss still alive lets the
	waves after it be skipped, all but the one that brings the next boss: two
	are never on the field at once. False when refused.
]=]
function NPCService:SkipWave(): boolean
	if not self._nightActive then
		return false
	end
	if self._waveState ~= "Fighting" and self._waveState ~= "Waiting" then
		return false
	end
	if self._finalWave then
		return false
	end
	if workspace:GetServerTimeNow() < self._skipAt then
		return false
	end
	local alive, bosses = self._activeSystem:CountAlive()
	if alive >= MAX_ALIVE_FOR_SKIP then
		return false
	end
	if bosses > 0 and isBossWave(self._wave + 1) then
		return false
	end

	-- print(("[NPC][S] wave %d: skipped"):format(self._wave))
	self:_startWave(self._wave + 1)
	return true
end

--[=[
	Wave `wave`'s zombies, in the order they come out: one entry per zombie --
	{ name, config, canDoTasks } -- the planned wave first, already shuffled,
	then WaveConfig.ExtraRandomCount picked at random by Priority. Empty when
	there is nothing to spawn from.
]=]
function NPCService:_planSpawns(wave: number)
	local spawns = {}

	local enemies: Folder? = ServerStorage:FindFirstChild("Enemies") :: Folder?
	if not enemies then
		warn("[NPC][S] no Enemies folder in ServerStorage -- nothing to spawn")
		return spawns
	end

	local enemyConfig, enemyWeights = _compileEnemies(enemies)
	if next(enemyWeights) == nil then
		warn("[NPC][S] Enemies has no Configuration children -- nothing to spawn")
		return spawns
	end

	-- The boss is taken out of the ordinary waves -- the planner and the extras
	-- never pick it -- and comes on its own instead (below)
	local bossConfig = BOSS_NAME and enemyConfig[BOSS_NAME]
	if BOSS_NAME then
		enemyConfig[BOSS_NAME] = nil
		enemyWeights[BOSS_NAME] = nil
	end

	-- How big the wave is and what is in it is WaveConfig's business; this only
	-- turns the names it hands back into spawns
	local costs = {}
	for name, config in enemyConfig do
		-- Priority rides along as the weight, deciding which of several
		-- equally priced enemies a slot becomes; the Type decides which class's
		-- share of the wave it is drawn from
		costs[name] = { cost = config.Cost, weight = enemyWeights[name], kind = config.Type }
	end

	local names, classCounts, unlockCost = planWave(wave, costs)

	if #names == 0 then
		warn("[NPC][S] the wave planner returned nothing -- nothing to spawn")
	end

	-- What this wave actually came out as. The curves are easy to reason about
	-- in the abstract and hard to picture, and an enemy that never shows up
	-- looks the same as one that is not wired in at all.
	local tally = {}
	for _, name in names do
		tally[name] = (tally[name] or 0) + 1
	end

	local summary = {}
	for name, howMany in tally do
		table.insert(summary, ("%s x%d"):format(name, howMany))
	end
	table.sort(summary)

	-- print(("[NPC][S] wave %d: %d zombies -- %s")
		-- :format(wave, #names, table.concat(summary, ", ")))

	-- And how that split by class, against WaveConfig.ClassShares
	local classSummary = {}
	for class, howMany in classCounts or {} do
		table.insert(classSummary, ("%s %d (%d%%)"):format(
			class, howMany, math.round(howMany / math.max(#names, 1) * 100)))
	end
	table.sort(classSummary)
	-- print(("[NPC][S] wave %d by class: %s -- highest cost unlocked: %.2f")
		-- :format(wave, table.concat(classSummary, ", "), unlockCost or 0))

	-- Level 1 zombies in pairs, the late-wave toughening and the mini bosses
	-- (WaveConfig, 12-06). Each spawn carries a healthMult and rewardMult, and
	-- a mini boss a scale, that _spawn applies.
	local splitCount = math.max(1, math.floor(WaveConfig.SplitCount or 1))
	local healthGrowth = 1 + (WaveConfig.HealthGrowthPerWave or 0)
		* math.max(0, wave - (WaveConfig.HealthGrowthFrom or math.huge))
	for _, name in names do
		local config = enemyConfig[name]
		if config then
			local copies = if name == WaveConfig.SplitEnemy then splitCount else 1
			for _ = 1, copies do
				table.insert(spawns, {
					name = name,
					config = config,
					canDoTasks = true,
					healthMult = healthGrowth / copies,
					rewardMult = 1 / copies,
					damageMult = 1 / copies,
					split = copies > 1,
				})
			end
		else
			warn(("[NPC][S] no config for '%s' -- skipping"):format(tostring(name)))
		end
	end

	-- Fodder: the first waves and the boss waves topped up with easy kills
	-- (WaveConfig.FodderUntil / FodderCurve, BossWaveFloor)
	local fodderConfig = WaveConfig.SplitEnemy and enemyConfig[WaveConfig.SplitEnemy]
	local secondConfig = WaveConfig.FodderSecond and enemyConfig[WaveConfig.FodderSecond]
	local floor, secondShare = 0, 0
	if wave <= (WaveConfig.FodderUntil or 0) then
		floor = curveAt(WaveConfig.FodderCurve, wave)
	end
	if isBossWave(wave) and (WaveConfig.BossWaveFloor or 0) > floor then
		floor = WaveConfig.BossWaveFloor
		secondShare = WaveConfig.BossFodderBloomShare or 0
	end
	-- And from wave 11 to 30, a horde of them on top (FodderExtraCurve)
	local onTop = 0
	if wave >= (WaveConfig.FodderExtraFrom or math.huge) and wave <= (WaveConfig.FodderExtraUntil or 0) then
		onTop = curveAt(WaveConfig.FodderExtraCurve, wave)
	end
	if fodderConfig and (floor > #spawns or onTop > 0) then
		-- The bigger of the two, never both stacked (a boss wave in 11-30)
		local topUp = math.max(0, floor - #spawns)
		local extra = math.max(topUp, onTop)
		-- Blooms only as a boss wave's share of its top-up
		local seconds = if secondConfig then math.round(topUp * secondShare) else 0
		for index = 1, extra do
			if index <= seconds then
				table.insert(spawns, {
					name = WaveConfig.FodderSecond,
					config = secondConfig,
					canDoTasks = true,
					healthMult = healthGrowth,
					rewardMult = 1,
					fodder = true,
				})
			else
				table.insert(spawns, {
					name = WaveConfig.SplitEnemy,
					config = fodderConfig,
					canDoTasks = true,
					healthMult = healthGrowth / splitCount,
					rewardMult = 1 / splitCount,
					damageMult = 1 / splitCount,
					split = true,
				})
			end
		end
	end

	-- The mini bosses: a few of the wave's own zombies, picked at random, come
	-- out bigger, tougher and richer. More of them the later the wave.
	local miniFrom = WaveConfig.MiniBossFrom
	if miniFrom and wave >= miniFrom and #spawns > 0 then
		local wanted = (WaveConfig.MiniBossFirst or 1)
			+ (wave - miniFrom) // math.max(1, WaveConfig.MiniBossEvery or 5)
		wanted = math.min(wanted, math.max(1, math.floor(#spawns * (WaveConfig.MiniBossMaxShare or 0.15))))
		local skip = WaveConfig.MiniBossSkip or {}
		local pool = {}
		for index, entry in spawns do
			if not entry.split and not entry.fodder and not skip[entry.config.Type or "Generalist"] then
				table.insert(pool, index)
			end
		end
		local scale = WaveConfig.MiniBossScale or { 2, 3 }
		for _ = 1, math.min(wanted, #pool) do
			local entry = spawns[table.remove(pool, Randomize:NextInteger(1, #pool))]
			entry.miniBoss = true
			entry.healthMult *= WaveConfig.MiniBossHealth or 5
			entry.rewardMult *= WaveConfig.MiniBossReward or 5
			entry.scale = Randomize:NextNumber(scale[1], scale[2])
		end
	end

	for _ = 1, EXTRA_RANDOM_COUNT do
		local name = weightedChoice(enemyWeights)
		local config = name and enemyConfig[name]
		if config then
			table.insert(spawns, { name = name, config = config, canDoTasks = false })
		end
	end

	-- The boss, every BOSS_EVERY'th wave: one of it, first out, from a BossPart
	if isBossWave(wave) then
		if bossConfig then
			-- Each boss after the first comes with WaveConfig.BossHealthGrowth
			-- more of its base health: at 1, the second has twice, the third
			-- three times, so it keeps up with a player who has maxed out
			local nth = wave // BOSS_EVERY
			local growth = WaveConfig.BossHealthGrowth or 0
			if growth > 0 and nth > 1 then
				bossConfig = table.clone(bossConfig)
				bossConfig.Health *= 1 + growth * (nth - 1)
			end
			-- And bigger with it (WaveConfig.BossScaleGrowth, capped at BossScaleMax)
			local bossScale = math.min(
				1 + (WaveConfig.BossScaleGrowth or 0) * (nth - 1),
				WaveConfig.BossScaleMax or 1
			)
			table.insert(spawns, 1, { name = BOSS_NAME, config = bossConfig, canDoTasks = true, boss = true, scale = bossScale })
			-- print(("[NPC][S] wave %d: the boss, %s"):format(wave, BOSS_NAME))
		elseif not warnedNoBoss then
			warnedNoBoss = true
			warn(("[NPC][S] no Configuration called '%s' in ServerStorage.Enemies -- no boss"):format(BOSS_NAME))
		end
	end

	return spawns
end

--[=[
	How `pad` lets zombies out this second (spawnSpread): measured the first
	time it is asked for in the second, against the zombies standing on it
	then, and each one let out counted on top until the second is over.
]=]
function NPCService:_spreadOf(pad: BasePart)
	local spread = self._spreads[pad]
	if spread then
		return spread
	end

	local tank = self._activeSystem:GetTank()
	local positions = {}
	if tank and SPAWN_DENSITY > 0 then
		local half = pad.Size / 2
		local reach = math.sqrt(half.X * half.X + half.Z * half.Z)
		for _, found in self._activeSystem:QueryInRangeDetailed(pad.Position, reach) do
			table.insert(positions, found.position)
		end
	end
	spread = spawnSpread.measure(pad, if tank then self:_spawnAnchor(pad, tank.Position) else nil, SPAWN_DENSITY, positions)
	self._spreads[pad] = spread
	return spread
end

--[=[
	The point on `pad` the wave gathers around (WaveConfig, 12-06): the middle
	of a BossPart on a boss wave (BossWaveAtBoss), else SpawnFromFront studs
	back along the pad from its edge nearest the tank.
]=]
function NPCService:_spawnAnchor(pad: BasePart, tankPosition: Vector3): Vector3
	if WaveConfig.BossWaveAtBoss and isBossWave(self._wave) then
		local bossPad = self:_pickSpawnPart(self._bossPads)
		if bossPad then
			return bossPad.Position
		end
	end
	local fromFront = tonumber(WaveConfig.SpawnFromFront) or 0
	if fromFront <= 0 then
		return tankPosition
	end
	-- The pad's edge nearest the tank and the way back from it (no spots: cheap)
	local edge = spawnSpread.measure(pad, tankPosition, 0)
	return edge.front + edge.back * math.min(fromFront, edge.length)
end

--[=[
	The ZombiePart with a free spot nearest the oil tank (spawnSpread), so the
	zombies come out as near the base as there is room for on any pad -- nil
	when every pad is full, or none is measured by the tank.
]=]
function NPCService:_nearestPad(): BasePart?
	local best, bestDistance = nil, math.huge
	for model in self._spawnModels do
		local pad = if model:IsA("BasePart") then model elseif model:IsA("Model") then model.PrimaryPart else nil
		if pad then
			local _, distance = spawnSpread.nearestFree(self:_spreadOf(pad))
			if distance < bestDistance then
				best, bestDistance = pad, distance
			end
		end
	end
	return best
end

-- Puts one zombie on a spawn pad -- the boss on a random BossPart, everything
-- else on the ZombiePart with room nearest the base (_nearestPad), or a
-- random one once all are full. False when there is no pad to put it on.
function NPCService:_spawn(entry): boolean
	local spawnPart = if entry.boss
		then self:_pickSpawnPart(self._bossPads)
		else self:_nearestPad() or self:_pickSpawnPart(self._spawnModels)
	if not spawnPart then
		return false
	end

	local config = entry.config
	local spawnPosition = if entry.boss
		then randomPointInPart(spawnPart)
		else spawnSpread.point(self:_spreadOf(spawnPart))
	local id = self._activeSystem:CreateNPC("default", entry.name, spawnPosition, {
		speed = config.Speed,

		customData = {
			spawnPosition = spawnPosition,
			-- Tougher by the game's difficulty (SetDifficulty): its blast too
			-- ...and by its wave (_planSpawns: pairs, late-wave growth, mini boss)
			health = config.Health * self._healthScale * (entry.healthMult or 1),
			-- A split zombie hits for its share (never under 1)
			damage = math.max(1, math.round(config.Damage * self._damageScale * (entry.damageMult or 1))),
			range = config.Range,
			fireRate = config.FireRate,
			kind = config.Type,
			reward = math.round(rollReward(config.Reward, config.ChanceReward) * (entry.rewardMult or 1)),
			playerMinDistance = config.PlayerMinDistance,
			playerMaxDistance = config.PlayerMaxDistance,
			blastRadius = config.BlastRadius,
			explodeDamage = if type(config.ExplodeDamage) == "number"
				then config.ExplodeDamage * self._damageScale
				else config.ExplodeDamage,
			boss = entry.boss,
			-- Drawn this many times bigger on every client (NetworkSync spawn)
			miniBoss = entry.miniBoss,
			scale = entry.scale,
		},
	}, {
		AgentRadius = 3,
		AgentHeight = 4,
		AgentCanJump = false,
		WaypointSpacing = 4,
	}, spawnPart, nil, entry.canDoTasks)
	if not id then
		warn("[NPC][S] CreateNPC returned nil -- no network id or no state module")
	elseif entry.boss then
		self:_setBossAlive(true)
	end
	return true
end

--[=[
	Sends wave `wave`: plans it, lets it out over SPAWN_SECONDS, waits for it
	to be wiped out, and then -- unless it was the night's last -- sends the
	next one WAVE_DELAY seconds later. Runs on its own thread, so this returns
	at once; StopNight or SkipWave abandons it.
]=]
function NPCService:_startWave(wave: number)
	self._waveToken += 1
	local token = self._waveToken
	self._wave = wave
	self._waveCleared = false
	-- The night's last: nothing follows it, and it can't be skipped
	self._finalWave = wave >= self._nightLast
	self:_publishNextWave()

	-- Still the wave the night is on: not abandoned for a new one, and the
	-- night not over
	local function current(): boolean
		return self._nightActive and self._waveToken == token
	end

	local spawns = self:_planSpawns(wave)
	local total = #spawns
	-- Still alive from the wave before, when this one was skipped to: they
	-- count towards this one, which is not wiped out until they are dead too
	local carried, carriedBosses = self._activeSystem:CountAlive()

	workspace:SetAttribute("WaveSize", total + carried)
	self:_setZombiesLeft(total + carried)
	self:_setBossAlive(carriedBosses > 0)
	self._skipAt = if self._finalWave then math.huge else workspace:GetServerTimeNow() + SKIP_COOLDOWN
	workspace:SetAttribute("SkipWaveAt", if self._finalWave then nil else self._skipAt)
	self:_setWaveState("Spawning")

	task.spawn(function()
		-- Holds `duration` seconds, keeping ZombiesLeft up to date as the wave
		-- dies: those alive, plus the `toCome` still to spawn -- and BossAlive
		-- with it. False if the wave was abandoned meanwhile.
		local function hold(duration: number, toCome: number): boolean
			local elapsed = 0
			while elapsed < duration do
				if not current() then
					return false
				end
				local alive, bosses = self._activeSystem:CountAlive()
				self:_setZombiesLeft(alive + toCome)
				self:_setBossAlive(bosses > 0)
				elapsed += task.wait(CLEAR_CHECK_INTERVAL)
			end
			return current()
		end

		-- An even share every second, from the moment the wave starts: by the
		-- end of second s, s / SPAWN_SECONDS of the wave is out. Rounded at the
		-- running total, so the shares add up to the wave exactly -- 125 over 10
		-- seconds is 13, 12, 13, 12...
		local spawned = 0
		local warnedNoPad = false
		for second = 1, SPAWN_SECONDS do
			if not current() then
				return
			end

			-- Each second's share crowds the pads as they stand now
			table.clear(self._spreads)
			local upTo = math.round(total * second / SPAWN_SECONDS)
			for index = spawned + 1, upTo do
				local entry = spawns[index]
				if not self:_spawn(entry) then
					if entry.boss then
						warn("NPCService: nothing tagged " .. BOSS_SPAWN_TAG .. " to spawn the boss on")
					elseif not warnedNoPad then
						warnedNoPad = true
						warn("NPCService: no " .. ZOMBIE_SPAWN_TAG .. " model with a PrimaryPart to spawn on")
					end
				end
			end
			spawned = upTo

			if second < SPAWN_SECONDS and not hold(1, total - spawned) then
				return
			end
		end

		-- All of it out: it only has to be wiped out now
		self:_setWaveState("Fighting")
		while true do
			if not current() then
				return
			end
			local alive, bosses = self._activeSystem:CountAlive()
			self:_setZombiesLeft(alive)
			self:_setBossAlive(bosses > 0)
			if alive == 0 then
				break
			end
			task.wait(CLEAR_CHECK_INTERVAL)
		end

		self._waveCleared = true
		self:_publishNextWave()
		-- print(("[NPC][S] wave %d: wiped out"):format(wave))
		self.WaveCleared:Fire(wave)

		-- The night's last: nothing follows, and Day is on its way
		if not current() or self._finalWave then
			return
		end

		self:_setWaveState("Waiting", workspace:GetServerTimeNow() + WAVE_DELAY)
		local elapsed = 0
		while elapsed < WAVE_DELAY do
			if not current() then
				return
			end
			elapsed += task.wait(CLEAR_CHECK_INTERVAL)
		end

		if current() then
			self:_startWave(wave + 1)
		end
	end)
end

function NPCService:onInit()
	-- Nothing on the field yet; the first wave is wave 1
	workspace:SetAttribute("Wave", self._wave)
	self:_publishNextWave()

	npcCaptured:On(function(user, id)
		if not self._activeSystem:IsAlive(tonumber(id)) then
			return
		end

		-- print("intra aici ")
		self._activeSystem:RegisterDamage(tonumber(id), 9999)
	end)
end

-- For the debug profiler: putting a zombie on the map, and planning a wave
NPCService._spawn = Profiler.wrap("Waves.Spawn", NPCService._spawn)
NPCService._planSpawns = Profiler.wrap("Waves.Plan", NPCService._planSpawns)

return NPCService
