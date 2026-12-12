--!nonstrict

--[=[
	An enemy going off: everything it hurts inside a radius, all at once.

	One implementation for every enemy that explodes. A Bomber goes off when it
	lands its attack; a Venomous goes off when it is killed. Both hurt the same
	things the same way -- every player, every standing defence and the oil tank
	in range -- so the rule lives here once rather than in each state.

	Also where the single-hit helpers live, since a blast is just those helpers
	applied to everything in a circle: Attack uses them for ordinary hits too.
]=]

local Players = game:GetService("Players")

local ArmourService = shared("ArmourService")
local damageDefence = shared("damageDefence")
local PetrolService = shared("PetrolService")

local enemyBlast = {}

--[=[
	Whether a building is still standing and still worth hitting.

	Two kinds go through here and they keep their health in different places: a
	defence carries its own Hitpoints attribute, while the tank's belongs to
	PetrolService and the attribute on workspace is only a mirror of it for the
	clients.

	A part can also leave the world without its tag being cleared, and a defence
	sits at zero hitpoints for however long it takes BarracksService to notice on
	its next Heartbeat -- so nothing here assumes the registry is current.
]=]
function enemyBlast.IsBreakable(npcSystem, part: BasePart): boolean
	if part.Parent == nil then
		return false
	end

	if npcSystem:IsTank(part) then
		return PetrolService:GetTankHP() > 0
	end

	return (part:GetAttribute("Hitpoints") or 0) > 0
end

--[=[
	Takes a bite out of whichever kind of building this is.
]=]
function enemyBlast.DamageStructure(npcSystem, part: BasePart, damage: number)
	if npcSystem:IsTank(part) then
		PetrolService:DamageTank(damage)
	else
		damageDefence(part, damage)
	end
end

--[=[
	A hit on a player: armour soaks it first, and only the remainder reaches
	health. Everything that damages a player goes through here, which is what
	lets armour be counted rather than inferred from health dropping.
]=]
function enemyBlast.DamagePlayer(character: Model, damage: number)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local player = Players:GetPlayerFromCharacter(character)
	local dealt = if player then ArmourService:Absorb(player, damage) else damage

	if dealt > 0 then
		humanoid:TakeDamage(dealt)
	end
end

--[=[
	How far an enemy's blast reaches. Its BlastRadius when the Configuration
	sets one; otherwise the larger of PlayerMinDistance and Range. Never less
	than `minimum`, so a blast set off by something in reach always covers it.
]=]
function enemyBlast.Radius(npcData, minimum: number?): number
	local radius = npcData.blastRadius

	if not (type(radius) == "number" and radius > 0) then
		radius = npcData.range
		if type(npcData.playerMinDistance) == "number" then
			radius = math.max(npcData.playerMinDistance, radius)
		end
	end

	return math.max(radius, minimum or 0)
end

--[=[
	Every player, every standing defence and the oil tank within `radius` of
	`position` take `damage` -- the players `playerDamage` instead, where the
	blast says (a Bomber's: EnemyCombatConfig.BomberPlayerDamageShare).
	Distances are flat on the ground, the way the zombies measure everything
	else.
]=]
function enemyBlast.Apply(npcSystem, position: Vector3, radius: number, damage: number, playerDamage: number?)
	for _, character in npcSystem:GetCharactersInRadius(position, radius) do
		enemyBlast.DamagePlayer(character, playerDamage or damage)
	end

	for _, part in npcSystem:GetDefencesInRadius(position, radius) do
		if enemyBlast.IsBreakable(npcSystem, part) then
			enemyBlast.DamageStructure(npcSystem, part, damage)
		end
	end

	local tank = npcSystem:GetTank()
	if tank and enemyBlast.IsBreakable(npcSystem, tank) and npcSystem:GetPartDistance(position, tank) <= radius then
		enemyBlast.DamageStructure(npcSystem, tank, damage)
	end
end

return enemyBlast
