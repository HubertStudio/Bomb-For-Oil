--!nonstrict

--[=[
	What buying the next level of a tycoon upgrade gives, for its panel
	(UpgradePanel): the thing's name, whether it is being unlocked or
	upgraded, the level it is at and the one it goes to, and a row a stat --
	what it is now and what it becomes, or, for an unlock, what it comes with.

	Read off the same configs the server levels by (DictionaryTycoon), at the
	level the building stands at, so the panel says what the purchase does.
	An upgrade lists only what changes; an unlock lists everything it comes
	with. A defence's placing price goes up with its level, so it is listed
	too, as a cost rather than a gain.

	  upgradeBenefits.describe(name, config, level)  -> Info, or nil past the
	                                                    last level

	  Info = {
	    title: string,         "ARCHER TOWER"
	    unlock: boolean,       buying level 1 of something bought out of nothing
	    from: number,          the level it is at
	    to: number,            the level it goes to
	    rows: { Row },
	    boost: { id, level, userId }?
	                           a defence's barracks boost in this round and
	                           whose it is (barracksBoost), nil for none;
	                           its DAMAGE and HEALTH rows have it in them
	  }
	  Row = {
	    name: string,          "RANGE"
	    before: string?,       what it is now; nil on an unlock's row
	    after: string,         what it becomes (or comes with)
	    kind: "better" | "cost" | "plain",
	  }
]=]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UiDraw = shared("UiDraw")
local DrillConfig = shared("DrillConfig")
local PipesConfig = shared("PipesConfig")
local barracksBoost = shared("barracksBoost")

-- The name over each panel
local TITLES = {
	UpgradeStorage = "OIL TANK",
	-- (the user's picture of its panel on the new model, 11-27)
	UpgradeDrill1 = "OIL PUMP",
	UpgradePipes1 = "HOSES",
	UpgradeTrain = "TRAIN",
	UpgradeGrindingMachine = "GRINDER",
	UpgradeBarracks = "BARRACKS",
	UpgradeFence = "FENCE",
	UpgradeTrap = "TRAP",
	UpgradeArcherTower = "ARCHER TOWER",
	UpgradeCanon = "CANNON",
	UpgradeMortar = "MORTAR",
	UpgradeMachineGun = "MACHINE GUN",
	-- Sold for Robux on a sign of its own (TeslaTowerController)
	UpgradeTeslaTower = "TESLA TOWER",
}

-- The ones bought out of nothing: level 1 is their unlock
local UNLOCKED = {
	UpgradeGrindingMachine = true,
	UpgradeFence = true,
	UpgradeTrap = true,
	UpgradeArcherTower = true,
	UpgradeCanon = true,
	UpgradeMortar = true,
	UpgradeMachineGun = true,
	UpgradeTeslaTower = true,
}

-- The drill and the hoses it pumps through (DictionaryTycoon's one set)
local DRILL_LEVEL = "DrillLevel1"
local HOSES = "NumberOfPipes1"

-- How many lines the defence grid has now, along the way the barracks grow it
-- (BarracksService)
local GRID_LINES = "GridLines"

-- The platform bones are sold at, on the train model that has it (the last
-- one): its tag
local BONES_TAG = "BonesSell"

-- ---------------------------------------------------------------------------- numbers

-- Long numbers shortened (15.3K), the rest with commas and at most two places
local function number(n: number): string
	if math.abs(n) >= 10000 then
		return UiDraw.short(n)
	end
	return UiDraw.amount(math.floor(n * 100 + 0.5) / 100)
end

local function money(n: number): string
	return UiDraw.Currency .. number(n)
end

local function perSecond(n: number): string
	return number(n) .. "/s"
end

local function perMinute(n: number): string
	return number(n) .. "/min"
end

-- The train's prices, to the cent as its station board writes them
local function cents(n: number): string
	return ("%s%.2f"):format(UiDraw.Currency, n)
end

-- ---------------------------------------------------------------------------- rows

local Rows = {}
Rows.__index = Rows

local function newRows(unlock: boolean)
	return setmetatable({ unlock = unlock, list = {} }, Rows)
end

--[=[
	A stat: on an unlock, what it comes with; on an upgrade, what it is now
	and what it becomes -- left out when the level does not change it.
	Nothing for a stat the level does not have.
]=]
function Rows:add(name: string, before: number?, after: number?, format: (number) -> string, kind: string?)
	if type(after) ~= "number" then
		return
	end
	if self.unlock then
		table.insert(self.list, { name = name, after = format(after), kind = "plain" })
		return
	end
	if type(before) ~= "number" or before == after then
		return
	end
	table.insert(self.list, { name = name, before = format(before), after = format(after), kind = kind or "better" })
end

-- ---------------------------------------------------------------------------- each upgrade

local function tankAt(config, level: number)
	if level <= 0 then
		return config.Init, config.InitHP, config.InitRegen
	end
	local tier = config.Capacity[level] or {}
	return tier.amount, tier.hp, tier.regen
end

-- Oil a second through one connected hose, at a drill level
local function drillRate(level: number): number
	local tier = DrillConfig.Capacity[level]
	return (DrillConfig.Init or 0) + (if tier then tier.amount or 0 else 0)
end

local function hosesAt(level: number): number
	if level <= 0 then
		return PipesConfig.Init
	end
	local tier = PipesConfig.Capacity[level]
	return if tier then tier.amount else PipesConfig.Init
end

local function hosesOut(): number
	return tonumber(workspace:GetAttribute(HOSES)) or PipesConfig.Init
end

local function drillLevel(): number
	return tonumber(workspace:GetAttribute(DRILL_LEVEL)) or 1
end

local DESCRIBE = {}

DESCRIBE.UpgradeStorage = function(rows, config, from: number, to: number)
	local amount, hp, regen = tankAt(config, from)
	local nextAmount, nextHp, nextRegen = tankAt(config, to)
	rows:add("STORAGE", amount, nextAmount, number)
	rows:add("HEALTH", hp, nextHp, number)
	rows:add("REPAIR", regen, nextRegen, perMinute)
end

DESCRIBE.UpgradeDrill1 = function(rows, _config, from: number, to: number)
	rows:add("OIL PER HOSE", drillRate(from), drillRate(to), perSecond)
	-- With every hose out pumping: only worth a row once there are a few
	local hoses = hosesOut()
	if hoses > 1 then
		rows:add("MAX PUMPING", drillRate(from) * hoses, drillRate(to) * hoses, perSecond)
	end
end

DESCRIBE.UpgradePipes1 = function(rows, _config, from: number, to: number)
	rows:add("HOSES", hosesAt(from), hosesAt(to), number)
	local rate = drillRate(drillLevel())
	rows:add("MAX PUMPING", hosesAt(from) * rate, hosesAt(to) * rate, perSecond)
end

--[=[
	Whether the train at `level` has the platform bones are sold at: the model
	drawn for that level -- the highest of Assets.Train's at or under it, as
	TrainController draws it and TrainService checks it -- carrying BONES_TAG.
]=]
local function sellsBones(level: number): boolean
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local models = assets and assets:FindFirstChild("Train")
	if not models then
		return false
	end
	for at = level, 0, -1 do
		local holder = models:FindFirstChild(tostring(at))
		if holder then
			for _, platform in CollectionService:GetTagged(BONES_TAG) do
				if platform:IsDescendantOf(holder) then
					return true
				end
			end
			return false
		end
	end
	return false
end

DESCRIBE.UpgradeTrain = function(rows, config, from: number, to: number)
	local function range(level: number): NumberRange?
		if level <= 0 then
			return config.Init
		end
		local tier = config.Capacity[level]
		return tier and tier.amount
	end
	local now, after = range(from), range(to)
	if typeof(after) ~= "NumberRange" then
		return
	end
	local nowMin = if typeof(now) == "NumberRange" then now.Min else nil
	local nowMax = if typeof(now) == "NumberRange" then now.Max else nil
	rows:add("LOWEST OIL PRICE", nowMin, after.Min, cents)
	rows:add("BEST OIL PRICE", nowMax, after.Max, cents)

	-- The train that brings the bones' platform -- the last one -- says so,
	-- with what a bone pays there (the user, 12-02: "write on the info panel
	-- of the upgrade button on the last level train the fact that you can sell
	-- bones")
	if sellsBones(to) and not sellsBones(from) then
		local price = tonumber(config.bonePrice)
		table.insert(rows.list, {
			name = "SELL BONES",
			after = if price then money(price) .. "/BONE" else "YES",
			kind = "better",
		})
	end
end

-- exchange is bones per $1: a bone ground pays 1 / exchange
DESCRIBE.UpgradeGrindingMachine = function(rows, config, from: number, to: number)
	local function perBone(level: number): number?
		local tier = config.Capacity[level]
		local exchange = tier and tier.exchange
		if type(exchange) ~= "number" or exchange <= 0 then
			return nil
		end
		return math.floor(100 / exchange + 0.5) / 100
	end
	rows:add("CASH PER BONE", perBone(from), perBone(to), money)
end

--[=[
	The barracks: a level is more lines on the defence grid (the user, 11-16:
	"gives you 3 more lines on the grid"). It reads the grid as it stands
	(GridLines) plus what the level adds. Before the server has said how many
	there are, it shows just the lines added.
]=]
DESCRIBE.UpgradeBarracks = function(rows, config, _from: number, to: number)
	local tier = config.Capacity[to]
	local cells = tier and tonumber(tier.cells)
	if not cells or cells <= 0 then
		return
	end
	local lines = tonumber(workspace:GetAttribute(GRID_LINES))
	if lines then
		rows:add("GRID LINES", lines, lines + cells, number)
	else
		table.insert(rows.list, { name = "GRID LINES", after = "+" .. number(cells), kind = "better" })
	end
end

--[=[
	A defence: Capacity[level] holds its stats. A turret's damage is per second
	(it has a firerate: shots a second -- Turret), a trap's is the one blast.
	`kind` is its id in BarracksBoostConfig ("Canon"): its damage and health
	with the barracks boost the kind gets in this round, as one placed now
	has them (barracksBoost; BarracksService).
]=]
local function describeDefence(rows, config, from: number, to: number, kind: string?)
	local now = config.Capacity[from] or {}
	local after = config.Capacity[to]
	if not after then
		return
	end
	local turret = type(after.firerate) == "number" and after.firerate > 0
	local function positive(value)
		return if type(value) == "number" and value > 0 then value else nil
	end

	local damageBy = if kind then barracksBoost.multiplier(kind, "damage") else 1
	local healthBy = if kind then barracksBoost.multiplier(kind, "hitpoints") else 1
	local function times(value: number?, by: number): number?
		return if value then value * by else nil
	end

	rows:add(
		"DAMAGE",
		times(positive(now.damage), damageBy),
		times(positive(after.damage), damageBy),
		if turret then perSecond else number
	)
	rows:add("FIRE RATE", positive(now.firerate), positive(after.firerate), perSecond)
	rows:add("BLAST", positive(now.blast), positive(after.blast), number)
	rows:add(if turret then "RANGE" else "RADIUS", positive(now.radius), positive(after.radius), number)
	rows:add("HEALTH", times(positive(now.hitpoints), healthBy), times(positive(after.hitpoints), healthBy), number)
	-- What placing one costs goes up with the level: a cost, not a gain
	rows:add("PLACE COST", now.price, after.price, money, "cost")
end

for name in UNLOCKED do
	if name ~= "UpgradeGrindingMachine" then
		-- "UpgradeCanon": the Canon, its kind
		local kind = string.match(name, "^Upgrade(.+)$")
		DESCRIBE[name] = function(rows, config, from: number, to: number)
			describeDefence(rows, config, from, to, kind)
		end
	end
end

-- The tesla tower: bought with Robux and placed for nothing (its price in
-- TeslaTowerConfig is 0), so no placing cost is listed
DESCRIBE.UpgradeTeslaTower = function(rows, config, from: number, to: number)
	describeDefence(rows, config, from, to)
	for index = #rows.list, 1, -1 do
		if rows.list[index].name == "PLACE COST" then
			table.remove(rows.list, index)
		end
	end
end

-- ---------------------------------------------------------------------------- the module

local upgradeBenefits = {}

function upgradeBenefits.title(name: string, config): string
	local title = TITLES[name]
	if title then
		return title
	end
	local fromConfig = config and config.Title or name
	fromConfig = string.gsub(string.gsub(fromConfig, "^Update%s+", ""), "%s+$", "")
	return string.upper(fromConfig)
end

function upgradeBenefits.describe(name: string, config, level: number)
	if not config then
		return nil
	end
	local from = math.max(0, math.floor(tonumber(level) or 0))
	local to = from + 1
	local maxLevel = tonumber(config.MaxLevel)
	if (maxLevel and to > maxLevel) or not (config.Capacity and config.Capacity[to]) then
		return nil
	end

	local unlock = UNLOCKED[name] == true and from < 1
	local rows = newRows(unlock)
	local describe = DESCRIBE[name]
	if describe then
		describe(rows, config, from, to)
	end
	-- Something to read on every panel, whatever its config holds
	if #rows.list == 0 and not unlock then
		table.insert(rows.list, { name = "LEVEL", before = tostring(from), after = tostring(to), kind = "better" })
	end

	-- A defence boosted in this round: whose boost it is, for its card to
	-- show (barracksBoost.strip)
	local kind = if describe then string.match(name, "^Upgrade(.+)$") else nil
	local boostLevel, boostBy = 0, nil
	if kind then
		boostLevel, boostBy = barracksBoost.of(kind)
	end

	return {
		title = upgradeBenefits.title(name, config),
		unlock = unlock,
		from = from,
		to = to,
		rows = rows.list,
		boost = if boostBy then { id = kind, level = boostLevel, userId = boostBy } else nil,
	}
end

return upgradeBenefits
