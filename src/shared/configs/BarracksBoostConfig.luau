--!strict
--[[
	Barracks boosts (the user, 12-06): in the Lobby's Barracks (Workspace.BarrackModel) a player boosts each of
	their defences, one level at a time, up to MaxBoost, for Tickets. Each defence's boost level is saved in the
	player's data (BarracksBoost/<Id>, Schema.luau): 0, none, up to MaxBoost. A boost raises the defence's stats
	above the base values in its own config (configs/barracks/<Id>Config, the gameplay place's numbers), at every
	level the defence is built at in a run. The Tesla Tower has no boost (the user, 12-06: "tesla tower doesnt need
	boost"), so it isn't listed here.

	  BarracksBoostConfig.MaxBoost                  the most boost levels a defence can have
	  BarracksBoostConfig.DataKey                   the saved field: BarracksBoost/<Id> is that defence's level
	  BarracksBoostConfig.Defences                  the defences, in the Barracks' order: { Id, Name, Model, Prices }
	  BarracksBoostConfig.Stats                     the stats the Barracks shows, in order: { Key, Name, Unit? }
	  BarracksBoostConfig.get(id)                   one defence by its id ("Canon"), or nil
	  BarracksBoostConfig.price(id, boost)          the Tickets to go up to boost level `boost` (1..MaxBoost), or nil
	  BarracksBoostConfig.multiplier(stat, boost)   what `stat` is multiplied by at that boost (1 for a stat no
	                                                boost changes)
	  BarracksBoostConfig.stats(id, boost, level?)  the defence's stats at that boost: { [stat key] = value }, from
	                                                its config's Capacity[level] (1, its base, when left out)
]]

local barracks = script.Parent:WaitForChild("barracks")

local BarracksBoostConfig = {}

BarracksBoostConfig.MaxBoost = 7
BarracksBoostConfig.DataKey = "BarracksBoost"

-- What each boost level adds to a stat, as a share of its base value (the user, 12-07: "+50% from the base boost, so
-- level 1 has +50% form base, lvl2 has +100%, lvl3 has +150 and so on"): 0.5 is +50% a level, so +350% (x4.5) at
-- boost 7, on the config's own numbers (those were halved the same day). It was 0.1, +10% a level (12-06). A stat
-- not listed here stays as its config has it.
local GAIN: { [string]: number } = {
	damage = 0.5,
	hitpoints = 0.5,
}

-- Id: the defence's name in the configs (configs/barracks/<Id>Config) and in the saved data
-- Name: what the Barracks calls it
-- Model: the model the Barracks shows, its path under ReplicatedStorage.Assets
-- Prices: the Tickets for each boost level, 1 to MaxBoost (the user, 12-07: 100, 200, 300, 400, 500, 750, 1000 for
-- every defence; before, each defence had its own, from the Fence's 100..1800 to the Mortar's 400..7200)
BarracksBoostConfig.Defences = {
	{
		Id = "Fence",
		Name = "Fence",
		Model = "Fences/1/FenceModel",
		Prices = { 100, 200, 300, 400, 500, 750, 1000 },
	},
	{
		Id = "Trap",
		Name = "Trap",
		Model = "Traps/1/TrapModel",
		Prices = { 100, 200, 300, 400, 500, 750, 1000 },
	},
	{
		Id = "MachineGun",
		Name = "Machine Gun",
		Model = "MachineGuns/1/MachineGunModel",
		Prices = { 100, 200, 300, 400, 500, 750, 1000 },
	},
	{
		Id = "ArcherTower",
		Name = "Archer Tower",
		Model = "ArcherTowers/1/ArcherModel",
		Prices = { 100, 200, 300, 400, 500, 750, 1000 },
	},
	{
		Id = "Canon",
		Name = "Cannon",
		Model = "Canons/1/CanonModel",
		Prices = { 100, 200, 300, 400, 500, 750, 1000 },
	},
	{
		Id = "Mortar",
		Name = "Mortar",
		Model = "Mortars/1/MortarModel",
		Prices = { 100, 200, 300, 400, 500, 750, 1000 },
	},
}

-- Key: the stat's name in the configs' Capacity levels. A defence shows the ones it has above 0.
BarracksBoostConfig.Stats = {
	{ Key = "damage", Name = "Damage" },
	{ Key = "hitpoints", Name = "Health" },
	{ Key = "firerate", Name = "Fire rate", Unit = "/s" },
	{ Key = "radius", Name = "Range" },
	{ Key = "blast", Name = "Blast" },
}

local byId = {}
for _, defence in BarracksBoostConfig.Defences do
	byId[defence.Id] = defence
end

function BarracksBoostConfig.get(id: string)
	return byId[id]
end

function BarracksBoostConfig.price(id: string, boost: number): number?
	local defence = byId[id]
	return defence and defence.Prices[boost]
end

function BarracksBoostConfig.multiplier(stat: string, boost: number): number
	local gain = GAIN[stat]
	if not gain then
		return 1
	end
	return 1 + gain * math.clamp(boost, 0, BarracksBoostConfig.MaxBoost)
end

-- The defence's own config (configs/barracks/<Id>Config), required once
local configs = {}
local function configOf(id: string)
	if configs[id] == nil then
		local module = barracks:FindFirstChild(id .. "Config")
		configs[id] = if module then require(module) :: any else false
	end
	return configs[id] or nil
end

function BarracksBoostConfig.stats(id: string, boost: number, level: number?): { [string]: number }
	local config = configOf(id)
	local base = config and config.Capacity and config.Capacity[level or 1]
	local result = {}
	if not base then
		return result
	end
	for _, stat in BarracksBoostConfig.Stats do
		local value = base[stat.Key]
		if type(value) == "number" then
			result[stat.Key] = value * BarracksBoostConfig.multiplier(stat.Key, boost)
		end
	end
	return result
end

return BarracksBoostConfig
