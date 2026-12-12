--!nonstrict

--[=[
	What can be done with a placed defence from the barracks' defence map
	(BarracksViewController), worked out the way BarracksService works it out,
	so what the card says is what the server takes.

	  placedUpgrade.read(part)      what there is to know about a placed
	                                defence's part, or nil for one that is not
	                                a defence
	  placedUpgrade.readKind(key)   what there is to know about a kind of
	                                defence, for its card (see readKind)
	  placedUpgrade.rows(info)      its stats as the card lists them, now and
	                                after an upgrade

	read's answer:
	  key, title         its kind as the code names it ("Canon"), and as the
	                     game's panels name it to players ("CANNON")
	  level, maxLevel    the level it stands at, and the most its kind goes to
	  unlocked           the level unlocked for its kind (its tycoon button)
	  target             the level an upgrade takes it to: straight to what is
	                     unlocked for its kind (the user, 11-20), else the next
	  stats, nextStats   its config's Capacity entries, now and at `target`
	  hitpoints, maxHitpoints, healthShare
	  refund             what taking it off pays: its price times the health it
	                     has left, to the cent (BarracksService's sellValue)
	  price              what one at `target` costs to put down, priced for
	                     this player's class
	  cost               price less refund: what the upgrade takes
	  upgrade            "ok", "max", "locked", "money", or "fixed" for what is
	                     never upgraded (a totem, the tesla tower)
	  removable          whether it can be taken off from the barracks
	  totem              a placed totem's boosts, as the card's rows
	                     (totemBoost.gives); nil for anything else
]=]

local Players = game:GetService("Players")

local BarrackConfig = shared("BarrackConfig")
local Classes = shared("Classes")
local defenceLevelPrice = shared("defenceLevelPrice")
local totemBoost = shared("totemBoost")
local barracksBoost = shared("barracksBoost")

local LocalPlayer = Players.LocalPlayer

-- The defences the barracks unlock: their config, the workspace attribute
-- holding the level unlocked for them (grantDefenceLevel, increase<Defence>),
-- and the name the game's panels give them (upgradeBenefits)
local KINDS = {
	Fence = { config = shared("FenceConfig"), unlocked = "FenceLevel", title = "FENCE" },
	Trap = { config = shared("TrapConfig"), unlocked = "TrapLevel", title = "TRAP" },
	ArcherTower = { config = shared("ArcherTowerConfig"), unlocked = "ArcherTowerLevel", title = "ARCHER TOWER" },
	Canon = { config = shared("CanonConfig"), unlocked = "CanonLevel", title = "CANNON" },
	Mortar = { config = shared("MortarConfig"), unlocked = "MortarLevel", title = "MORTAR" },
	MachineGun = { config = shared("MachineGunConfig"), unlocked = "MachineGunLevel", title = "MACHINE GUN" },
}

-- Bought with Robux and never upgraded or sold (BarracksService)
local FIXED_TITLES = {
	TeslaTower = "TESLA TOWER",
}

-- The order the barracks unlock the kinds in (BarrackConfig.Unlocks): one is
-- only for sale once the one before it is unlocked
local ORDER: { string } = {}
for index, entry in BarrackConfig.Unlocks do
	ORDER[index] = entry.unclock
end

local placedUpgrade = {}

placedUpgrade.Kinds = KINDS
placedUpgrade.Order = ORDER

-- The engineer's price multiplier if this player is one, 1 otherwise -- as
-- picking a defence up is priced (defencePrice)
local function priceMultiplier(): number
	if LocalPlayer:GetAttribute("ClassEffect") ~= "DefencePrice" then
		return 1
	end
	local class = Classes[LocalPlayer:GetAttribute("Class")]
	local multiplier = class and class.Multiplicator
	return if type(multiplier) == "number" and multiplier > 0 then multiplier else 1
end

local function cents(n: number): number
	return math.floor(n * 100 + 0.5) / 100
end

function placedUpgrade.read(part: Instance?)
	if not (part and part:IsA("BasePart")) then
		return nil
	end
	local key = part:GetAttribute("Defence")
	local level = part:GetAttribute("Level")
	if type(key) ~= "string" or type(level) ~= "number" then
		return nil
	end

	local maxHitpoints = tonumber(part:GetAttribute("MaxHitpoints")) or 0
	local hitpoints = tonumber(part:GetAttribute("Hitpoints")) or 0
	local info = {
		key = key,
		title = FIXED_TITLES[key] or string.upper(key),
		level = level,
		maxLevel = level,
		unlocked = level,
		hitpoints = hitpoints,
		maxHitpoints = maxHitpoints,
		healthShare = if maxHitpoints > 0 then math.clamp(hitpoints / maxHitpoints, 0, 1) else 1,
		refund = 0,
		price = 0,
		cost = 0,
		upgrade = "fixed",
		removable = false,
	}

	local kind = KINDS[key]
	if not kind then
		-- A totem or the tesla tower: shown, not worked on. A totem's card
		-- lists what it gives, for as long as it stands (totemBoost)
		local gives = totemBoost.gives(key)
		if gives then
			info.title = "TOTEM"
			info.totem = gives
		end
		return info
	end
	local config = kind.config
	info.title = kind.title
	info.config = config
	info.maxLevel = config.MaxLevel
	info.unlocked = tonumber(workspace:GetAttribute(kind.unlocked)) or 0
	info.stats = config.Capacity[level]
	info.removable = true

	-- Its price times the health it has left, to the cent, nothing for nothing
	local sellPrice = tonumber(part:GetAttribute("SellPrice")) or 0
	local refund = math.floor(sellPrice * info.healthShare * 100) / 100
	info.refund = if refund > 0 then refund else 0

	if level >= config.MaxLevel or not config.Capacity[level + 1] then
		info.upgrade = "max"
		return info
	end
	-- Straight to what is unlocked for its kind (BarracksService's
	-- UpgradePlacement); only the next level, to show, while that is locked
	local target = math.min(info.unlocked, config.MaxLevel)
	if target <= level then
		info.target = level + 1
		info.nextStats = config.Capacity[level + 1]
		info.upgrade = "locked"
		return info
	end
	info.target = target
	info.nextStats = config.Capacity[target]
	info.price = cents(info.nextStats.price * priceMultiplier())
	info.cost = math.max(0, cents(info.price - info.refund))
	if info.cost > (tonumber(workspace:GetAttribute("Dollars")) or 0) then
		info.upgrade = "money"
	else
		info.upgrade = "ok"
	end
	return info
end

-- The kind unlocked just before `key` (BarrackConfig.Unlocks), if any
local function kindBefore(key: string): string?
	local index = table.find(ORDER, key)
	return if index and index > 1 then ORDER[index - 1] else nil
end

--[=[
	What there is to know about a kind of defence, for its card on the map
	(the user, 11-20: its level upgraded from there, as its panel upgrades it,
	and new ones put down on the grid). Nil for anything that is not one of
	KINDS.

	  key, title, config, maxLevel
	  kindCard           true: a kind, not a placed defence
	  level, unlocked    the level unlocked for it (0: not yet)
	  stats              what one put down now is: the unlocked level's, or the
	                     first's while it is not unlocked
	  nextStats          the next level's, nil at the top or while not unlocked
	  hitpoints, maxHitpoints, healthShare   a new one's: whole
	  placePrice         what one costs to put down, priced for this player's
	                     class (pickupDefence)
	  place              "ok", "money", or "locked" while not unlocked
	  levelPrice         what its next level costs, as its panel sells it
	                     (defenceLevelPrice); nil at the top
	  upgrade            "ok", "money", "max", or "order" while the kind before
	                     it is not unlocked yet -- `before` its title
]=]
function placedUpgrade.readKind(key: string?)
	local kind = key and KINDS[key]
	if not kind then
		return nil
	end
	local config = kind.config
	local unlocked = math.min(tonumber(workspace:GetAttribute(kind.unlocked)) or 0, config.MaxLevel)
	local stats = config.Capacity[math.max(unlocked, 1)]
	-- With the barracks boost its kind gets in this round (barracksBoost)
	local hitpoints = if stats then (tonumber(stats.hitpoints) or 0) * barracksBoost.multiplier(key, "hitpoints") else 0
	local dollars = tonumber(workspace:GetAttribute("Dollars")) or 0
	local info = {
		key = key,
		title = kind.title,
		config = config,
		kindCard = true,
		level = unlocked,
		unlocked = unlocked,
		maxLevel = config.MaxLevel,
		stats = stats,
		nextStats = if unlocked >= 1 then config.Capacity[unlocked + 1] else nil,
		hitpoints = hitpoints,
		maxHitpoints = hitpoints,
		healthShare = 1,
		refund = 0,
	}

	info.placePrice = if stats then cents(stats.price * priceMultiplier()) else 0
	info.place = if unlocked < 1 then "locked" elseif info.placePrice > dollars then "money" else "ok"

	if unlocked >= config.MaxLevel then
		info.upgrade = "max"
		return info
	end
	info.levelPrice = defenceLevelPrice.of(key, config, unlocked + 1)
	local before = kindBefore(key :: string)
	local beforeKind = before and KINDS[before]
	if unlocked < 1 and beforeKind and (tonumber(workspace:GetAttribute(beforeKind.unlocked)) or 0) < 1 then
		info.upgrade = "order"
		info.before = beforeKind.title
	elseif not info.levelPrice then
		info.upgrade = "max"
	elseif info.levelPrice > dollars then
		info.upgrade = "money"
	else
		info.upgrade = "ok"
	end
	return info
end

-- ---------------------------------------------------------------------------- the card's rows

local function number(n: number): string
	local UiDraw = shared("UiDraw")
	if math.abs(n) >= 10000 then
		return UiDraw.short(n)
	end
	return UiDraw.amount(cents(n))
end

local function perSecond(n: number): string
	return number(n) .. "/s"
end

local function positive(value: any): number?
	return if type(value) == "number" and value > 0 then value else nil
end

--[=[
	Its stats as the game's upgrade panels list a defence's (upgradeBenefits):
	DAMAGE -- a second, for a turret, which has a fire rate -- FIRE RATE,
	BLAST, RANGE (a trap's RADIUS) and HEALTH; each { name, art, now, after },
	`after` nil where the next level does not change it or there is none.
	HEALTH's `now` is what it has left of what it was built with. A totem's:
	what it gives everyone while it stands (totemBoost.gives).
]=]
function placedUpgrade.rows(info): { { name: string, art: string, now: string, after: string? } }
	if info.totem then
		return info.totem
	end
	local list = {}
	local now = info.stats or {}
	local nextStats = info.nextStats
	local turret = positive(now.firerate) ~= nil
	local function add(name: string, art: string, value: number?, after: number?, format: (number) -> string)
		if not value then
			return
		end
		local later = if after and after ~= value then format(after) else nil
		table.insert(list, { name = name, art = art, now = format(value), after = later })
	end
	local function upTo(field: string): number?
		return nextStats and positive(nextStats[field]) or nil
	end
	-- Damage and health with the barracks boost its kind gets in this round
	-- (barracksBoost), as the server gives them to the ones standing
	local damageBy = if info.key then barracksBoost.multiplier(info.key, "damage") else 1
	local healthBy = if info.key then barracksBoost.multiplier(info.key, "hitpoints") else 1
	local function boosted(value: number?, by: number): number?
		return if value then value * by else nil
	end
	add(
		"DAMAGE",
		"g_fire",
		boosted(positive(now.damage), damageBy),
		boosted(upTo("damage"), damageBy),
		if turret then perSecond else number
	)
	add("FIRE RATE", "g_clock", positive(now.firerate), upTo("firerate"), perSecond)
	add("BLAST", "bomb", positive(now.blast), upTo("blast"), number)
	add(if turret then "RANGE" else "RADIUS", "g_pin", positive(now.radius), upTo("radius"), number)
	if info.maxHitpoints > 0 then
		local nextHealth = boosted(upTo("hitpoints"), healthBy)
		table.insert(list, {
			name = "HEALTH",
			-- A glyph like the rows over it, not the HUD's red heart (the user,
			-- 11-20: "health icon should be the same style as the other icons")
			art = "g_heart",
			-- A kind's card: a new one's, whole; a placed one: what it has left
			now = if info.kindCard
				then number(info.maxHitpoints)
				else ("%s / %s"):format(number(math.max(info.hitpoints, 0)), number(info.maxHitpoints)),
			after = if nextHealth and cents(nextHealth) ~= cents(info.maxHitpoints)
				then number(nextHealth)
				else nil,
		})
	end
	return list
end

return placedUpgrade
