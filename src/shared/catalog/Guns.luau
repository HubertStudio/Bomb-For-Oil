--!nonstrict

--[=[
	The guns the shop sells: every gun Tool in ReplicatedStorage.Assets.Guns,
	by tier -- a folder per tier (T1, T2, ...), the last two characters of each
	gun's id -- keyed by its name, the id OwnedGuns and EquippedGuns hold. Its
	values are read off the Tool itself, from the attributes the blaster uses:
	a gun is added by adding its Tool, and changed by changing its attributes.

	  [tier] = { [id] = {
	    Id            the Tool's name
	    Name          its DisplayName attribute, or else its name
	    Icon          its TextureId
	    Price         its price attribute, in tickets -- not for sale without
	                  one; never on a premium gun, which only its pass sells
	    Premium       true when its IsPremium attribute is: a premium gun,
	                  sold for Robux by a game pass of its own (the user, 11-22)
	    PassId        a premium gun's game pass: its Id attribute
	    Power         its damage attribute
	    FireRate      its rateOfFire attribute, in shots a minute
	    ReloadTime    its reloadTime attribute
	    MagazineSize  its magazineSize attribute
	    Order         the gun's number in its id, for sorting (G2T1 before G10T1)
	  } }

	A premium gun is the player's while they own its pass (GunsService puts it
	in their OwnedGuns for its tier), its shop row shows the pass's Robux price
	(GunsController), and each tier lists its premium guns first
	(gearShop.sorted) -- as the premium bombs are (Bombs).
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- What a gun with no TextureId shows instead
local PLACEHOLDER_ICON = "rbxasset://textures/ui/GuiImagePlaceholder.png"

local folder = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Guns")

local Guns = {}
local unpriced = {}
local passless = {}

for _, tierFolder in folder:GetChildren() do
	local guns = {}
	for _, tool in tierFolder:GetChildren() do
		if tool:IsA("Tool") then
			local premium = tool:GetAttribute("IsPremium") == true
			-- A game pass's id, whether the attribute holds it as a number or as text
			local passId = if premium then tonumber(tool:GetAttribute("Id")) else nil
			local price = if premium then nil else tool:GetAttribute("price")
			guns[tool.Name] = {
				Id = tool.Name,
				Name = tool:GetAttribute("DisplayName") or tool.Name,
				Icon = if tool.TextureId ~= "" then tool.TextureId else PLACEHOLDER_ICON,
				Price = price,
				Premium = premium,
				PassId = if passId and passId > 0 then passId else nil,
				Power = tool:GetAttribute("damage"),
				FireRate = tool:GetAttribute("rateOfFire"),
				ReloadTime = tool:GetAttribute("reloadTime"),
				MagazineSize = tool:GetAttribute("magazineSize"),
				Order = tonumber(string.match(tool.Name, "%d+")) or 0,
			}
			if premium and not guns[tool.Name].PassId then
				table.insert(passless, tool.Name)
			elseif not premium and price == nil then
				table.insert(unpriced, tool.Name)
			end
		end
	end
	if next(guns) ~= nil then
		Guns[tierFolder.Name] = guns
	end
end

-- Said once, by the server: these are in the shop but cannot be bought
if RunService:IsServer() and #unpriced > 0 then
	table.sort(unpriced)
	warn(("[Guns] no price attribute on %s in Assets.Guns -- not for sale until they have one")
		:format(table.concat(unpriced, ", ")))
end
if RunService:IsServer() and #passless > 0 then
	table.sort(passless)
	warn(("[Guns] %s in Assets.Guns %s IsPremium but no game pass id in an Id attribute -- not for sale until %s")
		:format(table.concat(passless, ", "), if #passless == 1 then "has" else "have",
			if #passless == 1 then "it has one" else "they have one"))
end

return Guns
