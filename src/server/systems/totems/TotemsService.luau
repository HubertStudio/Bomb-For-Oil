--!nonstrict
local Net = shared("Net")
local Totems = shared("Totems")
local onPassOwned = shared("onPassOwned")

local ns = Net.Server("Totems")
local buyTotemRpc = ns:Rpc("BuyTotem")
local equipTotemRpc = ns:Rpc("EquipTotem")

local TotemsService = {}

--[=[
	The premium totems (IsPremium on their Tool), as the premium bombs and guns
	are (BombsService, GunsService): each sold for Robux by a game pass of its
	own (its Id attribute, the catalog's PassId), never for tickets -- BuyTotem
	turns them down, having no price. Owning the pass -- bought just now from
	the shop, or found owned as the player joins -- puts the totem in their
	OwnedTotems, as buying one with tickets does, so it is equipped the same
	way here and handed out by EquippedTotem in the gameplay place. Asked again
	on every join (onPassOwned), so a pass bought anywhere else still counts.

	Registered in onInit, before any player's data is ready: the Store looks at
	the passes it knows of as each player's data comes in.
]=]
local function sellPremiumTotems()
	for totemId, totem in Totems do
		if totem.Premium and totem.PassId then
			onPassOwned(totem.PassId, function(user)
				local owned = user:get("OwnedTotems")
				if type(owned) == "table" and not table.find(owned, totemId) then
					user:push("OwnedTotems", totemId)
				end
			end)
		end
	end
end

function TotemsService:onInit()
	sellPremiumTotems()
end

function TotemsService:onStart()
	buyTotemRpc:OnRequest(function(player, totemId)
		local user = player
		if not user then return false end

		local owned = user:get("OwnedTotems")
		if table.find(owned, totemId) then
			return false
		end

		-- Not in Assets.Totems, or no price attribute on its Tool: not for sale. A premium totem has none either:
		-- only its game pass sells it (sellPremiumTotems)
		local totemData = Totems[totemId]
		if not totemData or not totemData.Price then return false end

		local tickets = user:get("Tickets")
		if tickets < totemData.Price then return false end

		user:take("Tickets", totemData.Price)
		user:push("OwnedTotems", totemId)
		return true
	end)

	equipTotemRpc:OnRequest(function(player, totemId)
		-- player is the Aether wrapped user (Net resolves it via _userResolver)
		local user = player
		if not user then return false end

		local owned = user:get("OwnedTotems")
		if not table.find(owned, totemId) then
			return false
		end

		user:set("EquippedTotem", totemId)

		return true
	end)

end

return TotemsService
