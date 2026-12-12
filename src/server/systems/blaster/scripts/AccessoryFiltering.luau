local Players = game:GetService("Players")

local Constants = shared("Constants")
local safePlayerAdded = shared("safePlayerAdded")

local function tagPart(part: BasePart)
	-- Tag all character parts as NON_STATIC, so they can be ignored when casting against static geometry
	part:AddTag(Constants.NON_STATIC_TAG)

	-- Tag parts in accessories and tools with RAY_EXCLUDE_TAG so they can be ignored by raycasts
	local accessory = part:FindFirstAncestorWhichIsA("Accessory")
	local tool = part:FindFirstAncestorWhichIsA("Tool")
	if accessory or tool then
		part:AddTag(Constants.RAY_EXCLUDE_TAG)
	end
end

local function onCharacterAdded(character: Model)
	local player = Players:GetPlayerFromCharacter(character)
	if not player then
		return
	end

	character.DescendantAdded:Connect(function(instance: Instance)
		if instance:IsA("BasePart") then
			tagPart(instance)
		end
	end)

	for _, instance in character:GetDescendants() do
		if instance:IsA("BasePart") then
			tagPart(instance)
		end
	end
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(onCharacterAdded)

	if player.Character then
		onCharacterAdded(player.Character)
	end
end

--[=[
	Starts tagging character parts, once.

	A returned function rather than work done at require time. Everything reached
	through shared() is a module, and a module that does its job on the way in has
	to return something anyway -- so it may as well say what it does and let the
	caller decide when.

	Guarded, because the cost of calling it twice is every character part getting
	a second DescendantAdded listener that tags what the first one already tagged.
]=]
local started = false

return function()
	if started then
		return
	end
	started = true

	safePlayerAdded(onPlayerAdded)
end
