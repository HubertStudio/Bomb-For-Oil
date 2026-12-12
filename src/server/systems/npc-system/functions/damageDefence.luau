--!nonstrict

--[=[
	Takes a bite out of a placed defence.

	The hitpoints attribute is the whole of it: this deliberately does NOT
	destroy the part at zero. A placed defence holds grid cells that
	BarracksService is keeping track of, and destroying the part from the NPC
	side would leak them -- the ground would stay occupied by something that no
	longer exists, and nothing could ever be built there again.
	BarracksService:_updateDefences watches for zero and takes it down through
	ReleasePlacement, which gives the cells back first.

	Its own function rather than a line inside Attack because the rule above is
	the kind that gets broken by whoever adds the second caller -- destroying the
	part is the obvious thing to do at zero, and it is wrong.
]=]
return function(part: BasePart, damage: number)
	local hitpoints = part:GetAttribute("Hitpoints") or 0
	part:SetAttribute("Hitpoints", math.max(hitpoints - damage, 0))
end
