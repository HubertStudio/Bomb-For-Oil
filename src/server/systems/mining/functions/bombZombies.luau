--!nonstrict

--[=[
	A player's bomb going off among zombies: every zombie within RADIUS studs
	of where it went off takes the bomb's power times DAMAGE_PER_POWER, and the
	kill is the thrower's (KillsService), as a gun's is.

	The power is the thrown bomb's own Damage (bombDamage, MiningService:
	GetBombPower) -- the same number that decides how much rock it clears, so
	one bomb is one strength whatever it lands on: B1's 6 is 30 damage, B8's
	12 is 60.

	Measured flat on the ground, as everything round a zombie is: a server
	zombie keeps the height of the pad it spawned on (NPCSystem:
	QueryInRangeFlat). A bomb gone off down in the mine is kept from the
	zombies on the surface above it by MiningService, which knows where the
	mine is.

	Returns how many zombies it hit.
]=]

local NPCService = shared("NPCService")

local RADIUS = 7
local DAMAGE_PER_POWER = 5

return function(player: Player, position: Vector3, power: number): number
	if type(power) ~= "number" or power <= 0 then
		return 0
	end
	local system = NPCService:GetSystem()
	if not system then
		return 0
	end

	local damage = power * DAMAGE_PER_POWER
	local hit = system:QueryInRangeFlat(position, RADIUS)
	for _, netId in hit do
		system:RegisterDamage(netId, damage, nil, player.UserId)
	end
	return #hit
end
