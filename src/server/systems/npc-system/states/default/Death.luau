--!nonstrict

local EnemyCombatConfig = shared("EnemyCombatConfig")
local enemyBlast = shared("enemyBlast")

local State = {}
State.__index = State

function State.new(context)
	local self = setmetatable({} :: any, State)
	self.context = context
	return self
end

--[=[
	Entered once, when the NPC dies, whatever killed it.

	A Venomous goes off here: everything in its blast radius takes its
	ExplodeDamage (see enemyBlast). Every other type just dies.

	Only the damage is dealt here. The explosion itself is played by the
	model's renderer on the clients (Bulibasha's), at the height the model
	actually stands, which the server does not know.
]=]
function State:enter(...)
	local context = self.context
	local npcData = context.npcData

	if not npcData or npcData.kind ~= EnemyCombatConfig.Types.Venomous then
		return
	end

	local npcSystem = context.npcSystem
	local comps = npcSystem:GetComponents()
	local transform = context.world:get(context.entity, comps.Transform)
	if typeof(transform) ~= "CFrame" then
		return
	end

	-- ExplodeDamage is the blast's own number; Damage is what each melee hit
	-- deals. Without ExplodeDamage the blast falls back to Damage.
	local damage = npcData.explodeDamage
	if type(damage) ~= "number" then
		damage = npcData.damage
	end

	local position = transform.Position
	enemyBlast.Apply(npcSystem, position, enemyBlast.Radius(npcData), damage)
end

function State:update(dt: number) end

function State:exit() end

return State
