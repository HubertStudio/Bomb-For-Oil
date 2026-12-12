--!nonstrict

--[=[
	Paints each perk button with its category's colour.

	The tree hands an element to the press handler and nowhere else, so the
	buttons cannot be coloured as they are built -- they are found in the
	PlayerGui by their shape instead: an ImageLabel called BackdropIcon inside a
	frame called BackdropFrame, which is the PerkNodeTemplate.

	An owned perk is left alone. Green means bought, and it is set on purchase by
	markPerkOwned, which also marks the button -- repainting it with the family
	colour would erase the one piece of state the colour is carrying.

	Run again whenever nodes appear: the tree is built lazily and a node coloured
	before it exists stays uncoloured.
]=]

local Players = game:GetService("Players")

local perkColors = shared("perkColors")

-- A perk id is a family plus a tier: BarrelSize3, Health7
local PERK_ID = "^%a+%d+$"

--[=[
	Works out which perk a node is for.

	Three ways, in order of how much they can be trusted: an explicit attribute,
	the node's own name, then the label the player reads. The last is a guess,
	but the tree names its buttons after the perk, and a wrong guess colours one
	hexagon oddly rather than breaking anything.
]=]
local function identify(node: Instance): string?
	local attribute = node:GetAttribute("PerkId")
	if type(attribute) == "string" then
		return attribute
	end

	if string.match(node.Name, PERK_ID) then
		return node.Name
	end

	for _, child in node:GetDescendants() do
		if child:IsA("TextLabel") and string.match(child.Text, PERK_ID) then
			return child.Text
		end
	end

	return nil
end

--[=[
	Colours every perk button found under the local player's GUI.

	@return how many were coloured, and how many could not be identified
]=]
return function(): (number, number)
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return 0, 0
	end

	local painted, unknown = 0, 0

	for _, icon in playerGui:GetDescendants() do
		if
			icon:IsA("ImageLabel")
			and icon.Name == "BackdropIcon"
			and icon.Parent
			and icon.Parent.Name == "BackdropFrame"
		then
			local node = icon.Parent.Parent

			if node then
				-- Bought already: green is doing a job here, leave it
				if node:GetAttribute("Owned") then
					continue
				end

				local perkId = identify(node)

				if perkId then
					icon.ImageColor3 = perkColors.forPerk(perkId)
					painted += 1
				else
					unknown += 1
				end
			end
		end
	end

	return painted, unknown
end
