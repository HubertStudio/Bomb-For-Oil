--!strict

--[=[
	The respawn screen's two ways back, each sold as three developer products
	bought in turn (the user, 11-21: "3 revives and 3 rebuilds dev products,
	once one its used, you use the next one"). A game's first revive buys
	Revive 1, the next Revive 2, then Revive 3 -- and that is the last: three
	is all a game gets ("after the 3rd respawn and rebuild i should not be
	able to use it anymore"), and the button is gone. Rebuilds the same.

	A game is a server of its own (PLAY AGAIN goes to a new one), so every game
	starts again from 1. Counted on the server (ShopService) and shown to the
	clients as attributes, which the respawn screen reads to know which one to
	prompt (RespawnController):

	  Revive   each player's own, three each -- on the Player, RevivesUsed
	  Rebuild  the whole server's, since the tank is everyone's -- on
	           workspace, RebuildsUsed

	Each holds the highest one used so far, so two players buying Rebuild 1 at
	the same moment move the next on to Rebuild 2, not past it.
]=]

local RespawnProducts = {
	Revive = { 3716883412, 3734084884, 3734084920 },
	Rebuild = { 3716883924, 3734085054, 3734085087 },

	-- The attributes the counts are shown on
	RevivesUsed = "RevivesUsed",
	RebuildsUsed = "RebuildsUsed",
}

-- The one to buy once the first `used` of `products` have been: the next, or
-- nil once all of them have
local function nextOf(products: { number }, used: any): number?
	local count = if type(used) == "number" then math.floor(used) else 0
	return products[math.max(count, 0) + 1]
end

-- The revive `player` buys next, or nil with all three used
function RespawnProducts.nextRevive(player: Player): number?
	return nextOf(RespawnProducts.Revive, player:GetAttribute(RespawnProducts.RevivesUsed))
end

-- The rebuild whoever buys one next buys, or nil with all three used
function RespawnProducts.nextRebuild(): number?
	return nextOf(RespawnProducts.Rebuild, workspace:GetAttribute(RespawnProducts.RebuildsUsed))
end

return RespawnProducts
