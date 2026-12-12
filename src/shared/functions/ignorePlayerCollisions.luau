--[=[
	Lets players walk through `instance` and everything in it, without anything
	in it falling.

	Puts every BasePart into the TycoonVisuals collision group, which
	CollisionGroupsService makes pass through the Players group and nothing
	else. Switching CanCollide off instead would let anything unanchored in the
	model drop through the floor -- the defences on display did exactly that.

	For the tycoon's level models: what stands on each marker is only the
	appearance, and should not catch players.
]=]

local GROUP = "TycoonVisuals"

return function(instance: Instance)
	if instance:IsA("BasePart") then
		instance.CollisionGroup = GROUP
	end

	for _, descendant in instance:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.CollisionGroup = GROUP
		end
	end
end
