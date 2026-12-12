--!nonstrict

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local Net = shared("Net")
local OnboardingPhase = shared("OnboardingPhase")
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
	waves"), counted from the wave it starts with: the tutorial's first night
	fewer (SetNextNightWaves), and a night picked up again after a Rebuild,
	part way, the rest of that same night -- it ends where it would have. Its
	last can't be skipped, and once it is wiped out nothing follows --
	GameplayService brings Day (IsLastWave). Each wave goes through:

	  Spawning  coming out: an even share of it every second, for
	            WaveConfig.SpawnSeconds, on each ZombiePart as near the oil
	            tank as there is room, a row at a time from its front edge
	            (spawnSpread, WaveConfig.SpawnDensity)
	  Fighting  all of it out; waiting for every zombie to be dead
	  Waiting   wiped out, and the next wave comes WaveConfig.WaveDelay
	            seconds later -- unless it was the night's last: then
	            nothing follows, and GameplayService brings Day

	WaveCleared fires each time a wave is wiped out. The wave number keeps
	counting from one night to the next. WaveSkipped fires for a wave left
	behind for the next by a Skip (SKIP WAVE, AUTO-SKIP), not wiped out.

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
	  NightFirstWave, NightLastWave  the night's first and last waves (the
	               clients' milestones); kept by day, the night before's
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
-- The cutscene's zombies in place of waves (SpawnStart, _startStream): the
-- rush one every STREAM_RUSH_INTERVAL, and never more than STREAM_MAX_ALIVE
-- on the field. See WaveConfig.
local STREAM_RUSH_INTERVAL = math.max(0, WaveConfig.StreamRushInterval or 0.1)
local STREAM_MAX_ALIVE = math.max(1, WaveConfig.StreamMaxAlive or 500)

--[=[
	The cutscene's fight is a goal: RESIST for RESIST_SECONDS (the user, 12-10:
	"show them resist 60 seconds and be a timer"). On the workspace, FightEndsAt
	(server time) for the hud's countdown (DayNightController), and FightWon once
	it is reached -- the win on screen, the screen going black under it
	(CutsceneClient) -- no more zombies coming, and WIN_HOLD later anyone still
	standing goes down under that black: the cutscene's end, on to the wake-up's
	blinking (the user, 12-10: "after you held the line start the blinking").
]=]
local RESIST_SECONDS = 60
local WIN_HOLD = 3.2
-- The field burnt down at the win: the sun's damage, this share of each one's
-- health every WIN_BURN_TICK, all of it once WIN_BURN_LONGEST is gone
local WIN_BURN_TICK = 0.5
local WIN_BURN_MIN, WIN_BURN_MAX = 0.35, 0.7
local WIN_BURN_LONGEST = 2
-- The cutscene's fight by the clock: easy, then built up smoothly to the
-- rush (WaveConfig, streamPace). It ends only when the zombies get them.
local CUTSCENE_EASY_SECONDS = math.max(0, WaveConfig.CutsceneEasySeconds or 10)
local CUTSCENE_EASY_INTERVAL = math.max(0.05, WaveConfig.CutsceneEasyInterval or 2)
local CUTSCENE_RUSH_SECONDS = math.max(CUTSCENE_EASY_SECONDS + 1, WaveConfig.CutsceneRushSeconds or 25)
-- The cutscene's own enemies, in ServerStorage: their costs make its ladder,
-- as they did in the Cutscene place before it had a tutorial. Enemies, the
-- waves' own, when it is not there.
local CUTSCENE_ENEMIES = "CutsceneEnemies"

-- How often a wave is counted for the zombies it has left, in seconds
local CLEAR_CHECK_INTERVAL = 0.25

-- Enemies spawn inside the PrimaryPart of models carrying this tag
local ZOMBIE_SPAWN_TAG = "ZombiePart"

-- The Cutscene place's cutscene's zombies come out on these instead
-- (entry.cutscene): an invisible strip where that place's own map had its
-- ZombiePart, nearer the base than the tutorial's -- the cutscene's horde and
-- its fences were set out for there. Taken away with the cutscene
-- (CutsceneService); with none, they come out on a ZombiePart.
local CUTSCENE_SPAWN_TAG = "CutsceneZombieSpawn"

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
	-- The cutscene: zombies spawned so far, the start's among them -- what
	-- unlocks the cost ladder's rungs (_costLadder)
	_spawned = 0,
	_bossPads = {}, -- set of instances tagged BOSS_SPAWN_TAG, kept live the same way
	_cutscenePads = {}, -- set of instances tagged CUTSCENE_SPAWN_TAG, the same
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
	-- The night's first and last waves, set as a night starts (StartNight): 0
	-- before any, and through the cutscene's stream, which has no waves
	_nightFirst = 0,
	_nightLast = 0,
	-- How many waves the next night to start anew is, the once, in place of
	-- WAVES_PER_NIGHT (SetNextNightWaves: the tutorial's)
	_nextNightWaves = nil,
	-- The wave on the field is the night's last: once it is wiped out, no
	-- other follows, and it can't be skipped (_startWave)
	_finalWave = false,
	-- The server time the wave on the field can be skipped from
	_skipAt = math.huge,
	-- The wave on the field may be skipped now, still coming out or not
	-- (OpenSkip): till the next wave starts
	_skipOpen = false,

	-- Set from outside to plan the waves instead (SetWavePlanner): the tutorial's
	_wavePlanner = nil,
	-- A wiped-out wave is not followed by the next on its own: only a Skip
	-- brings it (SetHoldWaves)
	_holdWaves = false,

	-- Nobody alive to fight: the zombies only wander (SetRoaming)
	_roaming = false,
	-- How much of their Configuration's health and damage the zombies come
	-- out with, by the game's difficulty (SetDifficulty)
	_healthScale = 1,
	_damageScale = 1,

	-- Fired (wave) each time a wave is wiped out: every zombie in it out and
	-- dead. GameplayService brings Day on it for the night's last (IsLastWave).
	WaveCleared = Signal.new(),
	-- Fired (wave) for a wave skipped past -- the next one started on top of
	-- it (SkipWave) before it was wiped out. Got through all the same: the
	-- waves streak counts it (WavesService)
	WaveSkipped = Signal.new(),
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

	Observers.observeTag(CUTSCENE_SPAWN_TAG, function(pad)
		self._cutscenePads[pad] = true
		return function()
			self._cutscenePads[pad] = nil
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
	-- The cutscene's night is a stream of zombies, not waves (_startStream)
	if OnboardingPhase.isCutscene() then
		self:_startStream()
		return
	end
	-- The night's waves: WAVES_PER_NIGHT from the one it starts with -- or as
	-- many as SetNextNightWaves asked for -- and a night picked up again after
	-- a Rebuild, part way, the rest of that same night: from wave 4, waves 4
	-- to 8; picked up again at wave 6, still to 8
	local first = self:_nextNightWave()
	if first > self._nightLast then
		local count = math.max(1, math.floor(self._nextNightWaves or WAVES_PER_NIGHT))
		self._nextNightWaves = nil
		self._nightFirst = first
		self._nightLast = first + count - 1
	end
	workspace:SetAttribute("NightFirstWave", self._nightFirst)
	workspace:SetAttribute("NightLastWave", self._nightLast)
	self:_startWave(first)
end

-- Whether `wave` is the night's last: once it is wiped out Day comes
-- (GameplayService). Never in the cutscene's stream, which has no waves.
function NPCService:IsLastWave(wave: number): boolean
	return self._nightActive and self._nightLast > 0 and wave >= self._nightLast
end

--[=[
	The next night to start anew -- not one picked up again after a Rebuild --
	is `count` waves rather than WAVES_PER_NIGHT, the once: for the tutorial,
	whose first night ends with its wave 3. Nil takes it back.
]=]
function NPCService:SetNextNightWaves(count: number?)
	self._nextNightWaves = count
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
	self._skipOpen = false
	workspace:SetAttribute("SkipOpen", nil)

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
	Plans the waves with `planner(wave, enemyConfig)` rather than WaveConfig,
	for as long as it hands a list back -- the same entries _planSpawns makes,
	each one free to carry `pads`, a set of its own spawn pads. Nil, or a
	planner returning nil, is the ordinary waves again. For the tutorial.
]=]
function NPCService:SetWavePlanner(planner: ((number, { [string]: any }) -> { any }?)?)
	self._wavePlanner = planner
end

--[=[
	Held, a wiped-out wave waits on the field for a Skip rather than bringing
	the next one WAVE_DELAY seconds later. For the tutorial, whose steps say
	when the next wave comes.
]=]
function NPCService:SetHoldWaves(hold: boolean)
	self._holdWaves = hold
end

--[=[
	The wave on the field skippable from now on, however new it is and however
	much of it is still to come out -- for the tutorial, the moment it says to
	skip. SkipOpen on the workspace says so to the clients' Skip button. Over
	once the next wave starts. Never the night's last, which has no next.
]=]
function NPCService:OpenSkip()
	if not self._nightActive or self._finalWave then
		return
	end
	self._skipOpen = true
	self._skipAt = workspace:GetServerTimeNow()
	workspace:SetAttribute("SkipWaveAt", self._skipAt)
	workspace:SetAttribute("SkipOpen", true)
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
	if self._waveState ~= "Fighting" and self._waveState ~= "Waiting" and not self._skipOpen then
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
	local skipped, clearedAlready = self._wave, self._waveCleared
	self:_startWave(self._wave + 1)
	-- Left behind, not wiped out: no WaveCleared for it, but got through (the
	-- waves streak; the user, 12-10: skipping, nothing counted till the day)
	if not clearedAlready then
		self.WaveSkipped:Fire(skipped)
	end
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

	-- Planned from outside instead (SetWavePlanner), while it has a plan
	if self._wavePlanner then
		local planned = self._wavePlanner(wave, enemyConfig)
		if planned then
			return planned
		end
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
	-- The first boss wave's own floor, where WaveConfig has one
	local bossFloor = if wave == BOSS_EVERY and WaveConfig.FirstBossWaveFloor
		then WaveConfig.FirstBossWaveFloor
		else WaveConfig.BossWaveFloor or 0
	if isBossWave(wave) and bossFloor > floor then
		floor = bossFloor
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

-- Puts one zombie on a spawn pad -- the boss on a random BossPart, one of the
-- entry's own pads at random when it brings them (the tutorial's), the
-- cutscene's on its own strip (CUTSCENE_SPAWN_TAG; a ZombiePart without
-- one), everything else on the ZombiePart with room nearest the base
-- (_nearestPad), or a random one once all are full. False when there is no
-- pad to put it on.
function NPCService:_spawn(entry): boolean
	local spawnPart = if entry.pads
		then self:_pickSpawnPart(entry.pads)
		elseif entry.boss then self:_pickSpawnPart(self._bossPads)
		elseif entry.cutscene then self:_pickSpawnPart(
			if next(self._cutscenePads) ~= nil then self._cutscenePads else self._spawnModels
		)
		else self:_nearestPad() or self:_pickSpawnPart(self._spawnModels)
	if not spawnPart then
		return false
	end

	local config = entry.config
	-- The tutorial's own pads (entry.pads) are set where its steps want them,
	-- and take a zombie anywhere on them, as the boss's does -- and so do the
	-- cutscene's zombies (entry.cutscene), anywhere on a pad picked at random,
	-- as they always came out there
	local spawnPosition = if entry.boss or entry.pads or entry.cutscene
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
			-- The cutscene's drop nothing: the run is put back as it started
			-- for the tutorial after it
			reward = if entry.cutscene
				then 0
				else math.round(rollReward(config.Reward, config.ChanceReward) * (entry.rewardMult or 1)),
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
			-- The cutscene's: after the player only, whatever its type (Chase,
			-- Attack)
			cutscene = entry.cutscene,
			-- Already out of the ground: no rise, no emerge (the clients'
			-- NPCSystem). The cutscene's start (SpawnStart).
			standing = entry.standing,
			-- And held where it stands until let go (ReleaseStart): the start,
			-- out a few seconds before the cutscene ends
			held = entry.held,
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
	self._finalWave = self._nightLast > 0 and wave >= self._nightLast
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
	self._skipOpen = false
	workspace:SetAttribute("SkipOpen", nil)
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

		-- Held (SetHoldWaves): no countdown, and the next wave only by a Skip,
		-- which abandons this wait for a wave of its own
		self:_setWaveState("Waiting", if self._holdWaves then nil else workspace:GetServerTimeNow() + WAVE_DELAY)
		local elapsed = 0
		while elapsed < WAVE_DELAY or self._holdWaves do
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

-- Whether anyone is alive for the zombies to come for
local function anyoneAlive(): boolean
	for _, player in Players:GetPlayers() do
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			return true
		end
	end
	return false
end

--[=[
	The cutscene's zombie costs, cheapest first: each distinct Cost among its
	enemies' (ServerStorage.CutsceneEnemies, else Enemies) -- the boss left
	out -- as a rung, with the enemies at it: { { cost, enemies = { { name,
	config, weight } } } }, the weight being the enemy's Priority. Empty, and
	said, with no enemies.
]=]
function NPCService:_costLadder()
	local enemies: Folder? = (ServerStorage:FindFirstChild(CUTSCENE_ENEMIES) or ServerStorage:FindFirstChild("Enemies")) :: Folder?
	if not enemies then
		warn("[NPC][S] no CutsceneEnemies or Enemies folder in ServerStorage -- nothing to spawn")
		return {}
	end

	local enemyConfig, enemyWeights = _compileEnemies(enemies)
	local byCost = {}
	for name, config in enemyConfig do
		if name ~= BOSS_NAME then
			local rung = byCost[config.Cost]
			if not rung then
				rung = { cost = config.Cost, enemies = {} }
				byCost[config.Cost] = rung
			end
			table.insert(rung.enemies, { name = name, config = config, weight = enemyWeights[name] or 1 })
		end
	end

	local ladder = {}
	for _, rung in byCost do
		table.insert(ladder, rung)
	end
	table.sort(ladder, function(a, b)
		return a.cost < b.cost
	end)
	if #ladder == 0 then
		warn("[NPC][S] " .. enemies.Name .. " has no Configuration but the boss -- nothing to spawn")
	end
	return ladder
end

--[=[
	The cutscene's fight `elapsed` seconds in: how many of `ladder`'s rungs
	are unlocked, and the seconds to the next zombie. The cheapest alone at
	the easy pace till CUTSCENE_EASY_SECONDS; then built up to
	CUTSCENE_RUSH_SECONDS on a smooth curve -- each dearer cost coming in
	along it, the dearest only at its top, and the pace growing by the same
	share each second from the easy one to the rush's, so it quickens
	throughout and never jumps -- and the rush from there on.
]=]
local function streamPace(ladder, elapsed: number): (number, number)
	if elapsed < CUTSCENE_EASY_SECONDS then
		return 1, CUTSCENE_EASY_INTERVAL
	end
	local build = math.clamp((elapsed - CUTSCENE_EASY_SECONDS) / (CUTSCENE_RUSH_SECONDS - CUTSCENE_EASY_SECONDS), 0, 1)
	local eased = build * build * (3 - 2 * build)
	local rungs = math.min(#ladder, 1 + math.floor(eased * (#ladder - 1) + 1e-6))
	local slow = 1 / CUTSCENE_EASY_INTERVAL
	local fast = 1 / math.max(STREAM_RUSH_INTERVAL, 0.02)
	local rate = slow * (fast / slow) ^ eased
	return rungs, 1 / rate
end

--[=[
	One zombie for the field, of those on the first `rungs` rungs of `ladder`
	(_costLadder): each class gets its share of the pick as
	WaveConfig.ClassShares gives it at its strongest (its Max), split among the
	class's enemies unlocked so far by their Priority. As a spawn entry
	(_spawn), a cutscene one.
]=]
local function pickFromLadder(ladder, rungs: number)
	local classes = {}
	for index = 1, rungs do
		for _, enemy in ladder[index].enemies do
			local class = enemy.config.Type or "?"
			local group = classes[class]
			if not group then
				group = { weight = 0, enemies = {} }
				classes[class] = group
			end
			group.weight += enemy.weight
			table.insert(group.enemies, enemy)
		end
	end

	local pool, total = {}, 0
	for class, group in classes do
		local shares = WaveConfig.ClassShares and WaveConfig.ClassShares[class]
		local share = if shares and type(shares.Max) == "number" then shares.Max else 1
		for _, enemy in group.enemies do
			local weight = if group.weight > 0 then share * enemy.weight / group.weight else 0
			total += weight
			table.insert(pool, { enemy = enemy, weight = weight })
		end
	end

	local chosen = pool[1] and pool[1].enemy
	if total > 0 then
		local roll = Randomize:NextNumber(0, total)
		for _, option in pool do
			roll -= option.weight
			if roll <= 0 then
				chosen = option.enemy
				break
			end
		end
	elseif #pool > 0 then
		chosen = pool[Randomize:NextInteger(1, #pool)].enemy
	end
	return chosen and { name = chosen.name, config = chosen.config, canDoTasks = true, cutscene = true }
end

--[=[
	The cutscene's first zombies, as it ends: `count` of the cheapest there is
	(the cost ladder's first rung), standing at the spawn already, with no
	rise out of the ground, counted (_spawned) as any other.

	`held`: out a few seconds before the end, and held where they stand -- not
	walking, and nothing shooting at them (NPCSystem) -- until ReleaseStart.
]=]
function NPCService:SpawnStart(count: number, held: boolean?)
	local ladder = self:_costLadder()
	if #ladder == 0 then
		return
	end

	local warnedNoPad = false
	for _ = 1, count do
		local entry = pickFromLadder(ladder, 1)
		if not entry then
			return
		end
		entry.standing = true
		entry.held = held
		if self:_spawn(entry) then
			self._spawned += 1
		elseif not warnedNoPad then
			warnedNoPad = true
			warn("NPCService: no " .. ZOMBIE_SPAWN_TAG .. " model with a PrimaryPart to spawn on")
		end
	end
	self:_setZombiesLeft((self._activeSystem:CountAlive()))
end

-- The start's zombies let go, if they came out held (SpawnStart): they walk
-- from where they stand
function NPCService:ReleaseStart()
	local system = self._activeSystem
	if system and system.ReleaseHeld then
		system:ReleaseHeld()
	end
end

--[=[
	The cutscene's night: no waves, but zombies coming out one at a time for
	as long as anyone is alive to come for -- the start's already out
	(SpawnStart) -- never the boss.

	Each is one of the zombie costs unlocked so far (pickFromLadder), at the
	pace the fight's clock gives (streamPace): easy at first, built up
	smoothly to the rush, the dearest cost last. Never more than
	STREAM_MAX_ALIVE on the field: at it, the stream waits for kills.

	On the workspace: WaveState Streaming, ZombiesLeft those alive and
	WaveSize the most there can be, for the hud. Runs on its own thread, so
	this returns at once; StopNight, or the tutorial's start
	(ResetForTutorial), abandons it.
]=]
function NPCService:_startStream()
	self._waveToken += 1
	local token = self._waveToken

	local function current(): boolean
		return self._nightActive and self._waveToken == token
	end

	workspace:SetAttribute("SkipWaveAt", nil)
	workspace:SetAttribute("WaveSize", STREAM_MAX_ALIVE)
	self:_setZombiesLeft((self._activeSystem:CountAlive()))
	self:_setWaveState("Streaming")

	local ladder = self:_costLadder()
	if #ladder == 0 then
		return
	end
	-- The fight's clock (streamPace)
	local began = os.clock()
	-- And its goal (RESIST_SECONDS): the countdown, then the win and the black
	local won = false
	workspace:SetAttribute("FightWon", nil)
	workspace:SetAttribute("FightEndsAt", workspace:GetServerTimeNow() + RESIST_SECONDS)
	task.delay(RESIST_SECONDS, function()
		if not current() or not anyoneAlive() then
			return
		end
		won = true
		workspace:SetAttribute("FightWon", true)
		-- Every zombie on the field falls, as the win comes up (the user, 12-10:
		-- "zombies should die when you have held the line screen", "use the sun
		-- die animation"): burnt down as sunrise burns them (StopNight) -- the
		-- sun's damage, its tired death -- only quicker, WIN_BURN_TICK apart,
		-- and whatever still stands WIN_BURN_LONGEST in finished off. Nobody's
		-- kill.
		local system = self._activeSystem
		if system and system.DamageAllPercent then
			task.spawn(function()
				local since = os.clock()
				while current() do
					local last = os.clock() - since >= WIN_BURN_LONGEST
					local damaged = if last
						then system:DamageAllPercent(1, 1)
						else system:DamageAllPercent(WIN_BURN_MIN, WIN_BURN_MAX)
					if damaged == 0 or last then
						break
					end
					task.wait(WIN_BURN_TICK)
				end
			end)
		end
		task.delay(WIN_HOLD, function()
			if not current() then
				return
			end
			for _, player in Players:GetPlayers() do
				local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if humanoid and humanoid.Health > 0 then
					humanoid.Health = 0
				end
			end
		end)
	end)

	task.spawn(function()
		local warnedNoPad = false
		while current() do
			-- Held while the field is full, or nobody is left alive
			while true do
				if not current() then
					return
				end
				local alive, bosses = self._activeSystem:CountAlive()
				self:_setZombiesLeft(alive)
				self:_setBossAlive(bosses > 0)
				if alive < STREAM_MAX_ALIVE and anyoneAlive() then
					break
				end
				task.wait(CLEAR_CHECK_INTERVAL)
			end

			-- Won: no more of them
			if won then
				return
			end
			local rungs, interval = streamPace(ladder, os.clock() - began)
			local entry = pickFromLadder(ladder, rungs)
			if entry and self:_spawn(entry) then
				self._spawned += 1
			elseif entry and not warnedNoPad then
				warnedNoPad = true
				warn("NPCService: no " .. ZOMBIE_SPAWN_TAG .. " model with a PrimaryPart to spawn on")
			end

			task.wait(interval)
		end
	end)
end

--[=[
	The field put back as a new run's, for the tutorial that follows the
	cutscene on this server (CutsceneService, under the black): the night
	over without a burn, every zombie taken off at once with nothing dropped,
	and the waves back to none yet -- the next night's is wave 1. Whatever
	the tutorial plans its waves with comes after (TutorialService).
]=]
function NPCService:ResetForTutorial()
	self._nightActive = false
	-- Abandon the stream's thread, and any burn
	self._waveToken += 1
	self._sunriseToken += 1

	local system = self._activeSystem
	if system and system.DestroyAll then
		system:DestroyAll()
	end

	self._spawned = 0
	self._wave = 0
	self._waveCleared = false
	self._finalWave = false
	self._nightFirst = 0
	self._nightLast = 0
	self._nextNightWaves = nil
	self._skipAt = math.huge
	self._skipOpen = false
	table.clear(self._spreads)

	workspace:SetAttribute("Wave", self._wave)
	self:_setWaveState(nil)
	self:_setZombiesLeft(nil)
	self:_setBossAlive(false)
	workspace:SetAttribute("WaveSize", nil)
	workspace:SetAttribute("SkipWaveAt", nil)
	workspace:SetAttribute("SkipOpen", nil)
	workspace:SetAttribute("NightFirstWave", nil)
	workspace:SetAttribute("NightLastWave", nil)
	-- The cutscene fight's goal, over
	workspace:SetAttribute("FightEndsAt", nil)
	workspace:SetAttribute("FightWon", nil)
	self:_publishNextWave()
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
