--[[
	Aether.DailyRewards  (server-only)  — login streak rewards

	Chrono-gated daily rewards with streak tracking, stored in the player's data.
	Access with shared("DailyRewards").

	  DailyRewards.setRewards({ fn, fn, ... })  — fn(user, streak) per streak day (cycles)
	  DailyRewards.canClaim(user)               → boolean
	  DailyRewards.getStreak(user)              → number
	  DailyRewards.claim(user)                  → (ok, streakOrReason)
]]

local RunService = game:GetService("RunService")

assert(RunService:IsServer(), "Aether.DailyRewards can only be used on the server")

local DAILY_KEY = "__daily"

local _rewards: { (user: any, streak: number) -> () } = {}
local _Chrono: any = nil

local function today(): number
	local seconds = if _Chrono then _Chrono.now() else os.time()
	return math.floor(seconds / 86400)
end

local DailyRewards = {}

function DailyRewards.setRewards(rewards: { (user: any, streak: number) -> () })
	_rewards = rewards
end

function DailyRewards.canClaim(user: any): boolean
	local data = user:get(DAILY_KEY)
	local lastDay = if type(data) == "table" then data.lastDay else nil
	return type(lastDay) ~= "number" or today() > lastDay
end

function DailyRewards.getStreak(user: any): number
	local data = user:get(DAILY_KEY)
	return if type(data) == "table" and type(data.streak) == "number" then data.streak else 0
end

function DailyRewards.claim(user: any): (boolean, any)
	if not DailyRewards.canClaim(user) then
		return false, "already claimed today"
	end

	local data = user:get(DAILY_KEY)
	local lastDay = if type(data) == "table" then data.lastDay else nil
	local prevStreak = if type(data) == "table" and type(data.streak) == "number" then data.streak else 0
	local currentDay = today()

	-- consecutive day → extend streak, otherwise reset
	local streak = if lastDay == currentDay - 1 then prevStreak + 1 else 1

	if #_rewards > 0 then
		local reward = _rewards[((streak - 1) % #_rewards) + 1]
		if reward then
			pcall(reward, user, streak)
		end
	end

	user:set(DAILY_KEY, { lastDay = currentDay, streak = streak })
	user:save()
	return true, streak
end

function DailyRewards._setup(Chrono: any)
	_Chrono = Chrono
end

return DailyRewards
