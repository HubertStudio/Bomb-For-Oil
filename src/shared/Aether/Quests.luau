--[[
	Aether.Quests  (server-only)  — declarative quests / challenges

	Quests advance from per-system signals (the modular-signals pattern) and store
	progress in the player's data. Access with shared("Quests").

	  Quests.define({
	      killTen = {
	          trigger = { system = "CombatService", signal = "EnemyKilled", filter = fn? },
	          count   = fn?,        -- how much each fire adds (default 1); fn(info) -> n
	          goal    = 10,
	          reset   = "daily",    -- "daily" | "weekly" | nil (one-off)
	          reward  = function(user) user:add("coins", 100) end,
	      },
	  })
	  Quests.getProgress(user, id)  → { progress, goal, completed, claimed }
	  Quests.claim(user, id)        → (ok, reason?)   grants the reward once
	  Quests.onCompleted(fn)        → fn(user, id)
]]

local RunService = game:GetService("RunService")

assert(RunService:IsServer(), "Aether.Quests can only be used on the server")

local QUESTS_KEY = "__quests"

local _quests: { [string]: any } = {}
local _completedObs: { (user: any, id: string) -> () } = {}
local _Data: any = nil
local _Chrono: any = nil

local function now(): number
	return if _Chrono then _Chrono.now() else os.time()
end

local function periodOf(reset: string?): number
	if reset == "daily" then
		return math.floor(now() / 86400)
	elseif reset == "weekly" then
		return math.floor(now() / 604800)
	end
	return 0
end

local function resolveUser(actor: any): any?
	if type(actor) == "table" and type(actor.get) == "function" then
		return actor -- already a wrapped user
	elseif typeof(actor) == "Instance" and actor:IsA("Player") then
		return _Data and _Data:fromPlayer(actor)
	elseif type(actor) == "number" then
		return _Data and _Data:get(actor)
	end
	return nil
end

local Quests = {}

local function entryFor(user: any, id: string, def: any): any
	local all = user:get(QUESTS_KEY)
	local entry = if type(all) == "table" then all[id] else nil
	local period = periodOf(def.reset)
	if type(entry) ~= "table" or entry.period ~= period then
		-- new period (or first time): fresh progress
		entry = { progress = 0, completed = false, claimed = false, period = period }
	end
	return entry
end

local function writeEntry(user: any, id: string, entry: any)
	local all = user:get(QUESTS_KEY)
	local copy = if type(all) == "table" then table.clone(all) else {}
	copy[id] = entry
	user:set(QUESTS_KEY, copy)
end

local function advance(user: any, id: string, amount: number)
	local def = _quests[id]
	if not def then
		return
	end
	local entry = entryFor(user, id, def)
	if entry.completed then
		return
	end
	entry.progress += amount
	if entry.progress >= def.goal then
		entry.progress = def.goal
		entry.completed = true
	end
	writeEntry(user, id, entry)
	if entry.completed then
		for _, fn in _completedObs do
			task.spawn(fn, user, id)
		end
	end
end

function Quests.define(defs: { [string]: any })
	for id, def in defs do
		_quests[id] = def
	end
	-- Connect triggers after the current load settles (systems that own the signals
	-- may still be initializing).
	task.defer(function()
		for id, def in defs do
			local trigger = def.trigger
			if type(trigger) == "table" and trigger.system and trigger.signal then
				local system = shared(trigger.system)
				local signal = system and (system :: any)[trigger.signal]
				if signal and type(signal.Connect) == "function" then
					signal:Connect(function(actor: any, info: any)
						if trigger.filter and not trigger.filter(info) then
							return
						end
						local user = resolveUser(actor)
						if not user then
							return
						end
						local amount = if type(def.count) == "function" then def.count(info) else 1
						advance(user, id, amount)
					end)
				else
					warn(("Aether.Quests: '%s' — signal %s.%s not found"):format(id, trigger.system, trigger.signal))
				end
			end
		end
	end)
end

function Quests.getProgress(user: any, id: string): any
	local def = _quests[id]
	if not def then
		return nil
	end
	local entry = entryFor(user, id, def)
	return {
		progress = entry.progress,
		goal = def.goal,
		completed = entry.completed,
		claimed = entry.claimed,
	}
end

function Quests.claim(user: any, id: string): (boolean, string?)
	local def = _quests[id]
	if not def then
		return false, "no such quest"
	end
	local entry = entryFor(user, id, def)
	if not entry.completed then
		return false, "not completed"
	end
	if entry.claimed then
		return false, "already claimed"
	end
	if def.reward then
		local ok, err = pcall(def.reward, user)
		if not ok then
			warn(("Aether.Quests: reward for '%s' failed — %s"):format(id, tostring(err)))
			return false, "reward failed"
		end
	end
	entry.claimed = true
	writeEntry(user, id, entry)
	user:save()
	return true
end

function Quests.onCompleted(fn: (user: any, id: string) -> ())
	table.insert(_completedObs, fn)
end

function Quests._setup(Data: any, Chrono: any)
	_Data = Data
	_Chrono = Chrono
end

return Quests
