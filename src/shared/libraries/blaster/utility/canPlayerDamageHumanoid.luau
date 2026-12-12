local Players = game:GetService("Players")

local function canPlayerDamageHumanoid(player: Player, taggedHumanoid: Humanoid): boolean
	-- If the humanoid is already dead, no need to apply more damage
	if taggedHumanoid.Health <= 0 then
		return false
	end

	local taggedCharacter = taggedHumanoid.Parent
	local taggedPlayer = Players:GetPlayerFromCharacter(taggedCharacter)
	-- If the player tagged a non-player humanoid then allow damage
	if not taggedPlayer then
		return true
	end

	-- Every player is on the same side against the zombies: no friendly fire,
	-- whatever teams are or are not set up
	return false
end

return canPlayerDamageHumanoid
