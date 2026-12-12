--!nonstrict

local SpawnConfig = shared("SpawnConfig")

-- Idle is only the pause after spawning, while the client plays the enemy
-- rising out of the ground: it stands still -- no move, no turn -- until the
-- slowest rise is over. Then it leaves for Chase and never comes back here --
-- Chase, Attack and Death are the only states from then on.
--
-- Or, for one already out of the ground (standing) and held -- the cutscene's
-- first zombies, out a few seconds before it ends -- until it is let go
-- (NPCSystem:ReleaseHeld), and then at once.
local IDLE_DURATION = SpawnConfig.MaxDuration

local State = {}
State.__index = State

function State.new(context)
	local self = setmetatable(
		{
			_timer = 0,
		} :: any,
		State
	)
	self.context = context
	return self
end

function State:enter(...)
	self._timer = 0
end

function State:update(_, _, _, dt: number)
	local npcData = self.context.npcData

	-- Held where it stands until let go
	if npcData.held then
		return
	end

	self._timer += dt

	-- One already out of the ground has no rise to wait out
	if self._timer < IDLE_DURATION and not npcData.standing then
		return
	end

	local context = self.context
	context.npcSystem:RequestStateChange(context.entity, "Chase")
end

function State:exit() end

return State
