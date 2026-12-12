--!nonstrict
--[=[
	What the zombies sound like, for every kind at once rather than in each
	renderer. NPCSystem calls in with what the server says about each one:

	  spawned   the ground breaking as each one climbs out of it (one sound
	            for a crowd, not one each), and KingHajdhal's groan as it comes
	  hurt      a snarl as a hit lands, short of killing it
	  died      the death, as the Death state comes in
	  tick      every frame: the strike of each zombie attacking, timed the
	            way the renderers swing -- the wind-up share of its fire rate
	            (EnemyCombatConfig.WindupShare), then once a fire rate -- now
	            and then a groan from one in earshot, KingHajdhal's own
	            groans, and the lit fuse on the Bombermen closing in
	  falls     KingHajdhal's body hitting the ground at the end of its death
	            (RenderDestroy, through its renderer)
	  stomp     KingHajdhal's footfalls, a moment ahead of their camera shake
	            (its renderer)

	Each kind of zombie has a voice of its own (VOICES): which SoundCatalog key
	it groans, strikes, is hurt and dies with. A kind with no attack strikes some
	other way that makes its own sound -- Bomberman blows up, Zumba shoots.

	A wave is hundreds of zombies, all hit and all dying together, so each
	thing they do has a cap (CAPS): the camera close enough to hear it, a gap
	since the last one, and only so many of one kind's at once. The gap holds
	across every kind, so a mixed wave is no louder than a wave of one kind.
	The boss has caps of its own: there is one of it, heard over the rest.

	SoundController is fetched at the first sound, not at load: it waits on the
	sound assets as it loads, and NPCSystem would be held up behind it.
]=]

local ContentProvider = game:GetService("ContentProvider")

local EnemyCombatConfig = shared("EnemyCombatConfig")
local SoundCatalog = shared("SoundCatalog")
-- The strikes keep the swing's time, which slows in slow motion
local worldClock = shared("worldClock")

local WINDUP_SHARE = EnemyCombatConfig.WindupShare
local DEFAULT_FIRE_RATE = EnemyCombatConfig.DefaultFireRate

local BOSS = "KingHajdhal"

-- Every sound a zombie makes, VOLUME times as loud as the catalog plays it --
-- here, and its own sounds in the renderers (Zumba's spit, Bulibasha's acid).
-- Not the bomb's explosion a Bomberman or a Bulibasha goes up with: that is
-- the bomb's, and stays as loud as a bomb.
local VOLUME = 2.25
-- The boss's, this many times louder again -- its footsteps this share of that
local BOSS_VOLUME = 3
local BOSS_STOMP_VOLUME = 0.72

-- [kind] = its SoundCatalog key for each thing it does
local VOICES = {
	Blime = { groan = "BlimeGroan", attack = "BlimeAttack", hurt = "BlimeHurt", death = "BlimeDeath" },
	Bloom = { groan = "BloomGroan", attack = "BloomAttack", hurt = "BloomHurt", death = "BloomDeath" },
	Mirojane = { groan = "MirojaneGroan", attack = "MirojaneAttack", hurt = "MirojaneHurt", death = "MirojaneDeath" },
	Zumba = { groan = "ZumbaGroan", hurt = "ZumbaHurt", death = "ZumbaDeath" },
	Bomberman = { groan = "BombermanGroan", hurt = "BombermanHurt", death = "BombermanDeath" },
	Bulibasha = { groan = "BulibashaGroan", attack = "BulibashaAttack", hurt = "BulibashaHurt", death = "BulibashaDeath" },
	Tankosty = { groan = "TankostyGroan", attack = "TankostyAttack", hurt = "TankostyHurt", death = "TankostyDeath" },
	Bambalau = { groan = "BambalauGroan", attack = "BambalauAttack", hurt = "BambalauHurt", death = "BambalauDeath" },
	-- No hurt: hits do not make it cry out. Its fall is its body hitting the
	-- ground at the end of its death (zombieSounds.falls), its stomp each
	-- footfall (zombieSounds.stomp).
	KingHajdhal = {
		spawn = "BossSpawn",
		groan = "BossGroan",
		attack = "BossAttack",
		death = "BossDeath",
		fall = "BossGroundFall",
		stomp = "BossStomp",
	},
}
-- A kind not listed sounds like the plainest one
local DEFAULT_VOICE = VOICES.Blime

-- Per thing a zombie does: seconds since the last one, of any kind, before
-- another (gap), how many of one kind's may play at once (max), and how far
-- each play's pitch may wander (pitch)
local CAPS = {
	-- How many at once: ATTACK_EACH and ATTACK_TOTAL, not one kind's max
	attack = { gap = 0.08, pitch = 0.08 },
	hurt = { gap = 0.12, max = 2, pitch = 0.1 },
	death = { gap = 0.06, max = 3, pitch = 0.1 },
	groan = { max = 1, pitch = 0.1 },
}
local BOSS_CAPS = {
	spawn = { gap = 5, max = 1 },
	-- Its two groans and three blows each played in turn, not at random
	groan = { max = 1, inTurn = true },
	attack = { gap = 0.2, max = 2, pitch = 0.05, inTurn = true },
	death = { max = 1 },
	fall = { max = 1 },
	-- Its four steps in turn too
	stomp = { gap = 0.2, max = 2, pitch = 0.05, inTurn = true },
}

-- Attacks sounding at once: no more than ATTACK_EACH from any one zombie, and
-- ATTACK_TOTAL from all of them together, whatever their kind -- Zumba's shots
-- and the boss's blows with the rest (zombieSounds.attack). Not a Bomberman's
-- blast: that is the bomb's explosion, not an attack sound.
local ATTACK_EACH = 3
local ATTACK_TOTAL = 15
-- [kind] = seconds its attack sound starts ahead of the strike it is for --
-- Bulibasha's a snarl that builds through the wind-up rather than coming on
-- the blow. The first of a run is never ahead of the attack itself starting.
local ATTACK_LEAD = {
	-- Set by ear: every zombie's strike heard 0.01 s ahead of its blow...
	Blime = 0.01,
	Bloom = 0.01,
	Mirojane = 0.01,
	Tankosty = 0.01,
	-- ...and these that much further ahead again
	Bulibasha = 0.51,
	-- Into the blow: a roar just after a hit reads as pain, one leading into
	-- it as effort
	Bambalau = 0.11,
	-- Set by ear: its blows 0.4 s ahead of the pound
	KingHajdhal = 0.4,
}
-- [kind] = { [thing] = how its own plays differ from CAPS }. Bambalau's attack
-- never plays slower than recorded (1.00 to 1.06): it is 1.12 s long, and
-- slowed as the rest are, it would run on into his next strike (1.2 s).
local PLAYS = {
	Bambalau = { attack = { speed = 1.03, pitch = 0.03 } },
}
-- The kinds not heard hurt while their own attack is sounding. Bambalau is
-- shot all the time, and a pain sound landing on his attack makes it sound
-- like him dying.
local HURT_UNDER_ATTACK = {
	Bambalau = true,
}

-- Climbing out of the ground: every kind but the boss, which only groans as it
-- comes. A wave comes out together, so a few of them carry the whole crowd.
local EMERGE_KEY = "ZombieEmerge"
local EMERGE_CAPS = { gap = 0.15, max = 3, pitch = 0.1 }

--[=[
	Sounds heard the instant their cue comes: from Sounds made ahead and played
	again, not a new copy each -- a new copy is a moment loading, up to half a
	second behind (InstantSound). As many kept as may sound at once (the
	thing's caps' max), each on an attachment of its own moved to where it
	sounds, at the thing's own volume and pitch spread. Made the first frame
	any zombie is out, long before one dies. [kind] = the things it plays this
	way:
]=]
local READY = {
	Bulibasha = { death = true },
	-- Its death, and its body hitting the ground the moment it lands
	KingHajdhal = { death = true, fall = true },
}

-- The caps are what every play here is made with: each at VOLUME, the boss's
-- at BOSS_VOLUME on top
for _, caps in CAPS do
	caps.volume = VOLUME
end
for _, caps in BOSS_CAPS do
	caps.volume = VOLUME * BOSS_VOLUME
end
BOSS_CAPS.stomp.volume *= BOSS_STOMP_VOLUME
EMERGE_CAPS.volume = VOLUME
-- Each kind's own plays, made once: its CAPS with PLAYS' changes over them
for kind, things in PLAYS do
	for thing, changes in things do
		local play = table.clone((if kind == BOSS then BOSS_CAPS else CAPS)[thing])
		for name, value in changes do
			play[name] = value
		end
		things[thing] = play
	end
end

-- The lit fuse, looping on the FUSE_COUNT Bombermen nearest the camera within
-- FUSE_RANGE studs: the warning that they are about to go up. Picked again
-- every FUSE_POLL seconds.
local BOMBER = "Bomberman"
local FUSE_KEY = "BombermanFuse"
local FUSE_COUNT = 2
local FUSE_RANGE = 45
local FUSE_POLL = 0.25

-- Seconds between strikes are looked at this often rather than every frame
local STRIKE_POLL = 0.05
--[=[
	Groans, now and then, from a zombie picked at random among those in earshot
	of the camera: as far off as its groan carries (its catalog roll-off), and
	no nearer limit -- one further off would not be heard, so is not picked.
	One alone groans about every GROAN_ALONE
	seconds; with more around, each groans less often -- the crowd as a whole
	more often, but only as the square root of how many there are: four
	groan twice as often as one, each half as often as it would alone. Never
	two within GROAN_MIN_GAP of each other, however big the crowd. Each next
	one GROAN_JITTER either way of that at random; and one come into range is
	not heard at once, but a while after, like any other. Counted every
	GROAN_POLL seconds, so a crowd closing in brings the next one forward.
]=]
-- How far off a voice's groan can be heard at all: its catalog roll-off
local function groanReach(voices): number
	local entry = voices.groan and SoundCatalog[voices.groan]
	return if entry and entry.RollOff then entry.RollOff[2] else math.huge
end
-- [kind] = that, for each
local GROAN_REACH = {}
for kind, voices in VOICES do
	GROAN_REACH[kind] = groanReach(voices)
end
local DEFAULT_GROAN_REACH = groanReach(DEFAULT_VOICE)
-- One alone: every 3 to 7 seconds. The gap comes down to its floor at 25 in
-- range (5 / sqrt 25 = 1), and stays there with more.
local GROAN_ALONE = 5
local GROAN_MIN_GAP = 1
local GROAN_JITTER = 0.4
-- However few there are, no one zombie groans again within this many seconds
-- of its last: it is passed over for another, or the groan waits for it
local GROAN_EACH_MIN = 3
local GROAN_POLL = 0.25
-- The boss's groans are its own, not the crowd's: every BOSS_GROAN_EVERY
-- seconds, at random in the range, wherever it is -- heard as far as its
-- sounds carry (their catalog roll-off) -- but never while it is striking: one
-- due then waits for it to stop. The first comes a while after it is out,
-- clear of the groan it comes up with.
local BOSS_GROAN_EVERY = NumberRange.new(3, 8)
-- How far into its fall (BossGroundFall, as uploaded) the first heavy impact
-- is: started this long before the body lands, so the two meet
local FALL_IMPACT = 0.4

local soundController = nil
-- [caps] = when the last sound under them started (os.clock)
local lastAt = {}
-- [zombie] = how many of its attacks are sounding (ATTACK_EACH), by its entity
-- or, for one its renderer plays, the renderer; and all of them (ATTACK_TOTAL)
local attacksOf = setmetatable({}, { __mode = "k" })
local attacksLive = 0

-- Whether `owner` may start another attack sound now (ATTACK_EACH, ATTACK_TOTAL)
local function attackRoom(owner): boolean
	return attacksLive < ATTACK_TOTAL and (attacksOf[owner] or 0) < ATTACK_EACH
end

-- `sound`, one of `owner`'s attacks, counted until SoundController lets it go
local function countAttack(owner, sound: Sound?)
	if not sound then
		return
	end
	attacksLive += 1
	attacksOf[owner] = (attacksOf[owner] or 0) + 1
	sound.Destroying:Once(function()
		attacksLive -= 1
		local left = (attacksOf[owner] or 1) - 1
		attacksOf[owner] = if left > 0 then left else nil
	end)
end
-- [entity] = the function that stops the fuse looping on it
local fuses = {}
-- [key] = its kept Sounds (READY): { sound, holder, volume, speed }
local readySounds = {}
local readyMade = false

-- The kept Sounds made and fetched, in the background, once
local function makeReady()
	if readyMade then
		return
	end
	readyMade = true
	task.spawn(function()
		soundController = soundController or shared("SoundController")
		local fetch = {}
		for kind, things in READY do
			for thing in things do
				local key = VOICES[kind] and VOICES[kind][thing]
				local caps = (if kind == BOSS then BOSS_CAPS else CAPS)[thing]
				if key and caps then
					local kept = {}
					for _ = 1, caps.max or 1 do
						local sound = soundController:GetSound(key).Sound
						local holder = Instance.new("Attachment")
						holder.Name = key
						holder.Parent = workspace.Terrain
						sound.Parent = holder
						table.insert(kept, { sound = sound, holder = holder, volume = sound.Volume, speed = sound.PlaybackSpeed })
						table.insert(fetch, sound)
					end
					readySounds[key] = kept
				end
			end
		end
		ContentProvider:PreloadAsync(fetch)
	end)
end

-- `key` from one of its kept Sounds not already sounding, at `at`, as `caps`
-- would play it. Nil when every one of them is.
local function playReady(key: string, at: Vector3, caps): Sound?
	for _, item in readySounds[key] do
		local sound = item.sound
		if not sound.IsPlaying then
			item.holder.WorldPosition = at
			sound.Volume = item.volume * (caps.volume or 1)
			sound.PlaybackSpeed = item.speed * (caps.speed or 1) * (1 + (math.random() * 2 - 1) * (caps.pitch or 0))
			sound.TimePosition = 0
			sound:Play()
			return sound
		end
	end
	return nil
end

-- Where a zombie is to be heard from: its model, which the renderer keeps on
-- the ground, else the position the server last sent
local function whereOf(entity)
	local model = entity.model
	if model and model.Parent then
		return model
	end
	return entity.position
end

-- The part a looping sound on `model` plays from
local function partOf(model: Model): BasePart?
	return model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
end

-- Whether `entity` is a Bomberman still out there with its fuse burning
local function fuseLit(entity): boolean
	local model = entity.model
	return entity.name == BOMBER
		and model ~= nil
		and model.Parent ~= nil
		and entity.state ~= "Death"
		and not entity.dead
		and not (entity.render and entity.render._exploded)
end

local function stopFuse(entity)
	local stop = fuses[entity]
	if stop then
		fuses[entity] = nil
		stop()
	end
end

-- Plays `thing` -- attack, hurt, death, groan, spawn -- in `entity`'s voice,
-- if it has one for it and its caps allow it now. The Sound, if it did.
local function voice(entity, thing: string, where): Sound?
	local boss = entity.name == BOSS
	local key = (VOICES[entity.name] or DEFAULT_VOICE)[thing]
	local caps = (if boss then BOSS_CAPS else CAPS)[thing]
	if not (key and caps) then
		return nil
	end

	local now = os.clock()
	if caps.gap and lastAt[caps] and now - lastAt[caps] < caps.gap then
		return nil
	end
	local attack = thing == "attack"
	if attack and not attackRoom(entity) then
		return nil
	end

	soundController = soundController or shared("SoundController")
	local at = where or whereOf(entity)
	-- Played its own way if it has one (PLAYS); the gap is still timed on the
	-- shared caps, so it holds across every kind
	local plays = PLAYS[entity.name]
	local play = plays and plays[thing] or caps
	local sound
	local ready = READY[entity.name]
	if ready and ready[thing] and readySounds[key] then
		sound = playReady(key, if typeof(at) == "Instance" then at:GetPivot().Position else at, play)
	else
		sound = soundController:Play(key, at, play)
	end
	if sound then
		lastAt[caps] = now
		if attack then
			countAttack(entity, sound)
			if HURT_UNDER_ATTACK[entity.name] then
				entity.attackSound = sound
			end
		end
	end
	return sound
end

local zombieSounds = {}

-- For the renderers' own sounds, so every zombie sound is as loud as the rest
zombieSounds.VOLUME = VOLUME

--[=[
	An attack sound a zombie's renderer plays itself (Zumba's shot), under the
	same caps as every other attack: ATTACK_EACH of `owner`'s at once -- the
	renderer, standing for its zombie -- and ATTACK_TOTAL of everyone's.
	SoundController:Play otherwise; the Sound, if it played.
]=]
function zombieSounds.attack(owner, soundName: string, where, options): Sound?
	if not attackRoom(owner) then
		return nil
	end
	soundController = soundController or shared("SoundController")
	local sound = soundController:Play(soundName, where, options)
	countAttack(owner, sound)
	return sound
end

local strikeClock = 0
local fuseClock = 0
-- When the next groan is due, or nil while no zombie is in range
local nextGroanAt: number? = nil
local groanCountAt = 0

-- Seconds between groans with `count` zombies in range (GROAN_ALONE), before
-- the jitter
local function groanGap(count: number): number
	return math.max(GROAN_MIN_GAP, GROAN_ALONE / math.sqrt(count))
end

-- `seconds` GROAN_JITTER either way at random, never under GROAN_MIN_GAP
local function jittered(seconds: number): number
	return math.max(GROAN_MIN_GAP, seconds * (1 + (math.random() * 2 - 1) * GROAN_JITTER))
end

-- The boss's own groans (BOSS_GROAN_EVERY): the next one put off till it is
-- due, then played, unless it is striking
local function bossGroans(entity, now: number)
	local due = entity.groanDue
	if due and (now < due or entity.state == "Attack") then
		return
	end
	entity.groanDue = now + BOSS_GROAN_EVERY.Min + math.random() * (BOSS_GROAN_EVERY.Max - BOSS_GROAN_EVERY.Min)
	if due then
		voice(entity, "groan", entity.model)
	end
end

-- Spawned now, not one a late joiner is told about (NPCSystem). Its model may
-- not be built yet; it is heard from where the server put it.
function zombieSounds.spawned(entity)
	if entity.name ~= BOSS then
		soundController = soundController or shared("SoundController")
		soundController:Play(EMERGE_KEY, whereOf(entity), EMERGE_CAPS)
	end
	voice(entity, "spawn")
end

-- The state the server moved a zombie to. Attack starts its strikes, timed as
-- the renderer's swing, on the world's clock -- each kind's ATTACK_LEAD ahead
-- of it, heard time, so less of the world's while it is slowed; anything else
-- stops them.
function zombieSounds.stateChanged(entity, state: string)
	if state == "Attack" then
		local fireRate = entity.fireRate or DEFAULT_FIRE_RATE
		entity.strikeAt = worldClock.now()
			+ fireRate * WINDUP_SHARE
			- (ATTACK_LEAD[entity.name] or 0) * worldClock.scale()
	else
		entity.strikeAt = nil
	end

	-- Dead, or its model gone: its fuse goes out at once, not at the next pick
	if not fuseLit(entity) then
		stopFuse(entity)
	end

	-- Not a bomber that has just gone up: its explosion was its death
	if state == "Death" and not (entity.render and entity.render._exploded) then
		voice(entity, "death")
	end
end

-- The fuses: each let go of the frame it goes out, and the nearest Bombermen
-- in range picked again every FUSE_POLL seconds
local function tickFuses(entities, dt: number)
	if next(entities) == nil then
		for entity in fuses do
			stopFuse(entity)
		end
		return
	end
	for entity in fuses do
		if not fuseLit(entity) then
			stopFuse(entity)
		end
	end

	fuseClock += dt
	if fuseClock < FUSE_POLL then
		return
	end
	fuseClock = 0

	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	-- The nearest FUSE_COUNT in range, nearest first, in a single pass
	local cameraPos = camera.CFrame.Position
	local nearest, distances = {}, {}
	for _, entity in entities do
		if fuseLit(entity) then
			local distance = (entity.position - cameraPos).Magnitude
			if distance <= FUSE_RANGE then
				local index = #nearest + 1
				while index > 1 and distances[index - 1] > distance do
					index -= 1
				end
				if index <= FUSE_COUNT then
					table.insert(nearest, index, entity)
					table.insert(distances, index, distance)
					nearest[FUSE_COUNT + 1] = nil
					distances[FUSE_COUNT + 1] = nil
				end
			end
		end
	end

	local picked = {}
	for _, entity in nearest do
		picked[entity] = true
	end
	for entity in fuses do
		if not picked[entity] then
			stopFuse(entity)
		end
	end
	for entity in picked do
		if not fuses[entity] then
			local part = partOf(entity.model)
			if part then
				soundController = soundController or shared("SoundController")
				fuses[entity] = soundController:Loop(FUSE_KEY, part, { volume = VOLUME })
			end
		end
	end
end

-- A hit landed: `health` is what it has left. One hurt at a time from each
-- zombie: none from it while its last is still sounding, however fast it is
-- hit (SoundController lets a sound go once it has played out), nor, for some,
-- while its attack is sounding (HURT_UNDER_ATTACK).
function zombieSounds.hurt(entity, health: number)
	if health <= 0 then
		return
	end
	local attacking = entity.attackSound
	if attacking and attacking.Parent and attacking.Playing then
		return
	end
	local last = entity.hurtSound
	if last and last.Parent and last.Playing then
		return
	end
	entity.hurtSound = voice(entity, "hurt")
end

-- A boss's foot coming down at `position` (its renderer)
function zombieSounds.stomp(position: Vector3)
	soundController = soundController or shared("SoundController")
	soundController:Play(VOICES[BOSS].stomp, position, BOSS_CAPS.stomp)
end

--[=[
	`kind` going down, its body hitting the ground at `position` `landsIn`
	seconds from now (RenderDestroy, through its renderer's DeathFalls): its
	fall, started FALL_IMPACT ahead of that so the impact in it lands with the
	body.
]=]
function zombieSounds.falls(kind: string, position: Vector3, landsIn: number)
	local key = VOICES[kind] and VOICES[kind].fall
	local caps = (if kind == BOSS then BOSS_CAPS else CAPS).fall
	if not (key and caps) then
		return
	end
	-- The fall is on the world's clock (RenderDestroy), the lead is heard time
	worldClock.delay(math.max(landsIn - FALL_IMPACT * worldClock.scale(), 0), function()
		if readySounds[key] then
			playReady(key, position, caps)
		else
			soundController = soundController or shared("SoundController")
			soundController:Play(key, position, caps)
		end
	end)
end

function zombieSounds.tick(entities, dt: number)
	if not readyMade and next(entities) ~= nil then
		makeReady()
	end
	tickFuses(entities, dt)

	strikeClock += dt
	if strikeClock >= STRIKE_POLL then
		strikeClock = 0
		local now = worldClock.now()
		for _, entity in entities do
			local strikeAt = entity.strikeAt
			if strikeAt and now >= strikeAt then
				local fireRate = entity.fireRate or DEFAULT_FIRE_RATE
				-- Far behind (it was not polled for a while): back in step
				-- rather than a burst of strikes to catch up
				entity.strikeAt = if now - strikeAt > fireRate then now + fireRate else strikeAt + fireRate
				if entity.model then
					voice(entity, "attack", entity.model)
				end
			end
		end
	end

	local now = os.clock()
	if now < groanCountAt then
		return
	end
	groanCountAt = now + GROAN_POLL

	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	-- How many are in range, and one of them at random -- of those that have
	-- not groaned in GROAN_EACH_MIN -- in a single pass. Not the boss: its
	-- groans are its own.
	local cameraPos = camera.CFrame.Position
	local picked, seen, ready = nil, 0, 0
	for _, entity in entities do
		if entity.name == BOSS then
			if entity.model and entity.state ~= "Death" and not entity.dead then
				bossGroans(entity, now)
			end
		elseif entity.model and entity.state ~= "Death" and not entity.dead
			and (entity.position - cameraPos).Magnitude <= (GROAN_REACH[entity.name] or DEFAULT_GROAN_REACH)
		then
			seen += 1
			if not (entity.groanedAt and now - entity.groanedAt < GROAN_EACH_MIN) then
				ready += 1
				if math.random(ready) == 1 then
					picked = entity
				end
			end
		end
	end
	if seen == 0 then
		nextGroanAt = nil
		return
	end

	local gap = groanGap(seen)
	if not nextGroanAt then
		-- Come into range: heard a while from now, not at once
		nextGroanAt = now + jittered(gap)
		return
	end
	-- More of them since it was set: no further off than their own gap
	nextGroanAt = math.min(nextGroanAt :: number, now + gap * (1 + GROAN_JITTER))
	-- Due, and someone free to: otherwise it waits for one
	if now < nextGroanAt or not picked then
		return
	end
	nextGroanAt = now + jittered(gap)
	picked.groanedAt = now
	voice(picked, "groan", picked.model)
end

return zombieSounds
