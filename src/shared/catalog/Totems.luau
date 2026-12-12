--!nonstrict

--[=[
	The totems the shop sells: every totem Tool in ReplicatedStorage.Assets.Totems,
	keyed by its name -- the id OwnedTotems and EquippedTotem hold -- with its
	values read off the Tool itself. Nothing to keep in step with the assets:
	a totem is added by adding its Tool, and changed by changing its attributes.

	  [id] = {
	    Id          the Tool's name
	    Name        its DisplayName attribute, or else its name
	    Icon        its TextureId
	    Price       its price attribute, in tickets -- not for sale without
	                one; never on a premium totem, which only its pass sells
	    Premium     true when its IsPremium attribute is: a premium totem,
	                sold for Robux by a game pass of its own (the user, 11-22)
	    PassId      a premium totem's game pass: its Id attribute
	    Power       its Power attribute
	    ReloadTime  its ReloadTime attribute
	    Order       the number in its id, for sorting (Totem2 before Totem10)
	  }

	A premium totem is the player's while they own its pass (TotemsService puts
	it in their OwnedTotems), its shop row shows the pass's Robux price
	(TotemsController), and the shop lists premium totems first
	(gearShop.sorted) -- as the premium bombs and guns are.
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- What a totem with no TextureId shows instead
local PLACEHOLDER_ICON = "rbxasset://textures/ui/GuiImagePlaceholder.png"

local folder = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Totems")

local Totems = {}
local unpriced = {}
local passless = {}

for _, tool in folder:GetChildren() do
	if tool:IsA("Tool") then
		local premium = tool:GetAttribute("IsPremium") == true
		-- A game pass's id, whether the attribute holds it as a number or as text
		local passId = if premium then tonumber(tool:GetAttribute("Id")) else nil
		local price = if premium then nil else tool:GetAttribute("price")
		Totems[tool.Name] = {
			Id = tool.Name,
			Name = tool:GetAttribute("DisplayName") or tool.Name,
			Icon = if tool.TextureId ~= "" then tool.TextureId else PLACEHOLDER_ICON,
			Price = price,
			Premium = premium,
			PassId = if passId and passId > 0 then passId else nil,
			Power = tool:GetAttribute("Power"),
			ReloadTime = tool:GetAttribute("ReloadTime"),
			Order = tonumber(string.match(tool.Name, "%d+")) or 0,
		}
		if premium and not Totems[tool.Name].PassId then
			table.insert(passless, tool.Name)
		elseif not premium and price == nil then
			table.insert(unpriced, tool.Name)
		end
	end
end

-- Said once, by the server: these are in the shop but cannot be bought
if RunService:IsServer() and #unpriced > 0 then
	table.sort(unpriced)
	warn(("[Totems] no price attribute on %s in Assets.Totems -- not for sale until they have one")
		:format(table.concat(unpriced, ", ")))
end
if RunService:IsServer() and #passless > 0 then
	table.sort(passless)
	warn(("[Totems] %s in Assets.Totems %s IsPremium but no game pass id in an Id attribute -- not for sale until %s")
		:format(table.concat(passless, ", "), if #passless == 1 then "has" else "have",
			if #passless == 1 then "it has one" else "they have one"))
end

return Totems
