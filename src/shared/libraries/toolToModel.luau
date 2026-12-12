--!nonstrict

--[=[
	A Tool's parts, regrouped into a Model.

	A Tool can be held but not placed: it has no bounding box and no pivot, so
	nothing that sizes, snaps or stands a model on the grid can work with one.
	Placement needs a Model, so the tool's contents are moved into one.

	Cloned whole first and then emptied into the Model, rather than copying parts
	one at a time, so the welds inside the tool still point at the parts they
	joined -- a part-by-part copy would leave each weld holding the original.

	Scripts are removed. Whatever drives the tool in a player's hand has no
	business running in a preview or in a totem standing on the map.
]=]

return function(tool: Tool): Model
	local copy = tool:Clone()

	local model = Instance.new("Model")
	model.Name = tool.Name

	for _, child in copy:GetChildren() do
		child.Parent = model
	end
	copy:Destroy()

	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BaseScript") or descendant:IsA("ModuleScript") then
			descendant:Destroy()
		end
	end

	-- The Handle is the part a tool is held by, so it's the natural centre; any
	-- part will do for a tool without one
	model.PrimaryPart = model:FindFirstChild("Handle") or model:FindFirstChildWhichIsA("BasePart", true)

	return model
end
