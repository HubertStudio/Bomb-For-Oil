--!nonstrict

--[=[
	The bomb a player is carrying.

	Hand first, then backpack: a throw can take the tool out of the character for
	a moment, and the one waiting in the backpack is the same bomb with the same
	attributes. Both bombDamage and bombReload need this, and a bomb found by two
	different rules would be two different bombs.
]=]

return function(player: Player?): Tool?
	if not player then
		return nil
	end

	local character = player.Character

	if character then
		for _, tool in character:GetChildren() do
			if tool:IsA("Tool") and tool:GetAttribute("IsBomb") then
				return tool
			end
		end
	end

	local backpack = player:FindFirstChildOfClass("Backpack")

	if backpack then
		for _, tool in backpack:GetChildren() do
			if tool:IsA("Tool") and tool:GetAttribute("IsBomb") then
				return tool
			end
		end
	end

	return nil
end
