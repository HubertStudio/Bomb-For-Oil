--!nonstrict

--[=[
	What a player's bomb is worth when it goes off.

	The bomb's own Damage attribute, and nothing else: bomb power is a property of
	the bomb, not an upgrade. What the tree upgrades instead is the bomb tier --
	which layers a bomb can break -- and that is checked where the rock is broken,
	not here.

	Written as one function because more than one place needs the answer: the pit
	uses it to decide how much rock a throw clears, and whatever damages zombies
	in the blast has to agree with it, or the same bomb is two different strengths
	depending on what it lands on.
]=]

local equippedBomb = shared("equippedBomb")

local DAMAGE_ATTRIBUTE = "Damage"

--[=[
	@param player -- whose bomb it is
	@param bomb -- the bomb, if the caller already has it; found otherwise
	@return the damage the blast should do
]=]
return function(player: Player?, bomb: Instance?): number
	if not player then
		return 0
	end

	local tool = bomb or equippedBomb(player)
	local base = tool and tool:GetAttribute(DAMAGE_ATTRIBUTE)

	if type(base) ~= "number" then
		return 0
	end

	return base
end
