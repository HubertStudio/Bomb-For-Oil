--!nonstrict

--[=[
	How long a player waits before their next bomb.

	The mirror of bombDamage: the bomb's own ReloadTime attribute, with the
	BombReload perk taking a percentage off it. A reduction rather than a fixed
	number of seconds, so one perk reads sensibly on a bomb that reloads in one
	second and on a bomb that takes five.

	Floored, because a percentage can always be stacked toward zero and a reload
	of nothing is a bomb with no cadence at all.
]=]

local BombReloadConfig = shared("BombReloadConfig")
local equippedBomb = shared("equippedBomb")

local ATTRIBUTE = "ReloadTime"
local PERK_ATTRIBUTE = "BombReload"

-- The shortest wait any amount of upgrading can produce
local MINIMUM = 0.1

--[=[
	@param player -- whose perk applies
	@param bomb -- the bomb being reduced; the equipped one if not given
	@param override -- a reduction to use instead of the player's attribute
	@return the wait in seconds
]=]
return function(player: Player?, bomb: Instance?, override: number?): number
	local tool = bomb or equippedBomb(player)
	local base = tool and tool:GetAttribute(ATTRIBUTE)

	if type(base) ~= "number" then
		return 0
	end

	-- The override exists for the moment a tier is bought: the server sets the
	-- attribute and answers the request in the same breath, and the answer beats
	-- the attribute's replication to the client often enough to matter. Passing
	-- the value that came back avoids announcing the old reload as the new one.
	local reduction = override

	if type(reduction) ~= "number" then
		reduction = player and player:GetAttribute(PERK_ATTRIBUTE)
	end

	if type(reduction) ~= "number" then
		reduction = BombReloadConfig.Init
	end

	-- Clamped before it is applied: a config edited past 100 would otherwise
	-- hand back a negative wait
	reduction = math.clamp(reduction, 0, 95)

	return math.max(MINIMUM, base * (1 - reduction / 100))
end
