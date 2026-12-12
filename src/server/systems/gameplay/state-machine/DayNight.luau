--!nonstrict

local DayNightConfig = shared("DayNightConfig")
local DayNightLighting = shared("DayNightLighting")

-- ── config ───────────────────────────────────────────────────────────
local STATES = {
	Day   = DayNightConfig.Day,
	Night = DayNightConfig.Night
}
local TRANSITION_TIME = DayNightConfig.transitionTime  -- seconds to tween lighting between states

--[=[
	Day and Night, with no clock of their own: each lasts until switchTo()
	moves on to the other -- the players' Day/Night button, by way of
	GameplayService, which also decides when a switch is allowed.

	A switch fades the lighting over TRANSITION_TIME as the state
	"Transitioning", announced with the state it is heading for, and only
	then settles into that state. The lighting is the state's setup in
	Lighting -- Day_LightingSetup, Night_LightingSetup -- faded into by
	DayNightLighting.
]=]

-- ── module ───────────────────────────────────────────────────────────
local DayNight = {}
DayNight.__index = DayNight

function DayNight.new()
	return setmetatable({
		_state     = "Day",
		-- The state settled in, or being faded toward during a transition.
		-- Kept after stop(), so resume() can pick up there.
		_phase     = "Day",
		_listeners = {},
		_running   = false,
		_started   = false,
		-- Bumped by every fade and by stop(), so a fade left over from before
		-- knows not to announce the state it was heading for
		_gen       = 0,
	}, DayNight)
end

-- Returns current state name: Day, Night or Transitioning
function DayNight:getState(): string
	return self._state
end

-- The state the cycle is in or heading into: during a transition, the one it
-- is fading toward
function DayNight:getPhase(): string
	return self._phase
end

-- Subscribe to state transitions. Fires immediately with the current state,
-- but only once the machine has actually started (before that, "Day" is just
-- the default and hasn't really begun yet, so there's nothing to announce).
-- Returns a disconnect function.
function DayNight:onChange(fn: (state: string, nextState: string?) -> ())
	table.insert(self._listeners, fn)
	if self._started then
		task.spawn(fn, self._state)
	end
	return function()
		local i = table.find(self._listeners, fn)
		if i then table.remove(self._listeners, i) end
	end
end

local function setState(self, newState: string, nextState: string?)
	if self._state == newState then return end
	self._state = newState
	for _, fn in self._listeners do
		task.spawn(fn, newState, nextState)
	end
end

--[=[
	Announces the fade into `state`, plays it, and settles into `state` once
	it is over -- unless stop() or another fade came in the meantime.
]=]
function DayNight:_fadeTo(state: string)
	self._gen += 1
	local gen = self._gen
	self._phase = state

	-- Announced before the tween runs, so listeners can tell "settling into
	-- Day/Night" from the lighting fade leading up to it
	setState(self, "Transitioning", state)

	-- The lighting, its sky, air and effects into the state's (DayNightLighting)
	DayNightLighting.fade(state, TRANSITION_TIME)
	task.spawn(function()
		task.wait(TRANSITION_TIME)
		if self._running and self._gen == gen then
			setState(self, state)
		end
	end)
end

-- Starts the cycle, fading into `fromState` (Day by default) -- or, `instant`, there at once with
-- no fade: the cutscene's night, lit as night already, the fight and its clock straight after the
-- cinematic (the user, 12-10: "it should be there from the beggining ... and start instantly the
-- timer")
function DayNight:start(fromState: string?, instant: boolean?)
	if self._running then return end
	self._running = true
	self._started = true
	local state = if fromState and STATES[fromState] then fromState else "Day"
	if instant then
		self._gen += 1
		self._phase = state
		DayNightLighting.set(state)
		setState(self, state)
		return
	end
	self:_fadeTo(state)
end

--[=[
	Fades into `state`, Day or Night. Refused -- false -- while the cycle is
	stopped, while a fade is already playing, and when it is already there.
]=]
function DayNight:switchTo(state: string): boolean
	if not self._running or not STATES[state] then
		return false
	end
	if self._state == "Transitioning" or self._state == state then
		return false
	end
	self:_fadeTo(state)
	return true
end

-- Freezes the cycle: no switches, and a fade still playing does not settle
function DayNight:stop()
	self._running = false
	self._gen += 1
end

-- Picks the cycle back up after stop(), where it was: a fade that stop() cut
-- off is played to the end
function DayNight:resume()
	if self._running or not self._started then return end
	self._running = true
	if self._state == "Transitioning" then
		self:_fadeTo(self._phase)
	end
end

return DayNight
