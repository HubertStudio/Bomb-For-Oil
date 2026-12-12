--!nonstrict

--[=[
	The bombs the shop sells: every bomb Tool in ReplicatedStorage.Assets.Bombs,
	keyed by its name -- the id OwnedBombs and EquippedBomb hold -- with its
	values read off the Tool itself. Nothing to keep in step with the assets:
	a bomb is added by adding its Tool, and changed by changing its attributes.

	  [id] = {
	    Id          the Tool's name
	    Name        its DisplayName attribute, or else its name
	    Icon        its TextureId
	    Price       its price attribute, in tickets -- not for sale without
	                one; never on a premium bomb, which only its pass sells
	    Premium     true when its IsPremium attribute is: a premium bomb,
	                sold for Robux by a game pass of its own (the user, 11-22)
	    PassId      a premium bomb's game pass: its Id attribute
	    Power       its Damage attribute
	    ReloadTime  its ReloadTime attribute
	    Order       the number in its id, for sorting (B2 before B10)
	    Rarity      its Rarity attribute (Common, Rare, Epic, Legendary, Mythic:
	                configs.RarityConfig), or nil until it has one
	  }

	A premium bomb is the player's while they own its pass (BombsService puts
	it in their OwnedBombs), and its shop row shows the pass's Robux price
	(BombsController); the shop lists premium bombs first (gearShop.sorted).
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- What a bomb with no TextureId shows instead
local PLACEHOLDER_ICON = "rbxasset://textures/ui/GuiImagePlaceholder.png"

local folder = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Bombs")

local Bombs = {}
local unpriced = {}
local passless = {}

for _, tool in folder:GetChildren() do
	if tool:IsA("Tool") then
		local premium = tool:GetAttribute("IsPremium") == true
		-- A game pass's id, whether the attribute holds it as a number or as text
		local passId = if premium then tonumber(tool:GetAttribute("Id")) else nil
		local price = if premium then nil else tool:GetAttribute("price")
		Bombs[tool.Name] = {
			Id = tool.Name,
			Name = tool:GetAttribute("DisplayName") or tool.Name,
			Icon = if tool.TextureId ~= "" then tool.TextureId else PLACEHOLDER_ICON,
			Price = price,
			Premium = premium,
			PassId = if passId and passId > 0 then passId else nil,
			Power = tool:GetAttribute("Damage"),
			ReloadTime = tool:GetAttribute("ReloadTime"),
			Order = tonumber(string.match(tool.Name, "%d+")) or 0,
			Rarity = tool:GetAttribute("Rarity"),
		}
		if premium and not Bombs[tool.Name].PassId then
			table.insert(passless, tool.Name)
		elseif not premium and price == nil then
			table.insert(unpriced, tool.Name)
		end
	end
end

-- Said once, by the server: these are in the shop but cannot be bought
if RunService:IsServer() and #unpriced > 0 then
	table.sort(unpriced)
	warn(("[Bombs] no price attribute on %s in Assets.Bombs -- not for sale until they have one")
		:format(table.concat(unpriced, ", ")))
end
if RunService:IsServer() and #passless > 0 then
	table.sort(passless)
	warn(("[Bombs] %s in Assets.Bombs %s IsPremium but no game pass id in an Id attribute -- not for sale until %s")
		:format(table.concat(passless, ", "), if #passless == 1 then "has" else "have",
			if #passless == 1 then "it has one" else "they have one"))
end

return Bombs
