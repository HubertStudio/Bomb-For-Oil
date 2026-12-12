--!nonstrict

-- Bomb tier upgrades from the tree: each one opens the next layer of the mine.
-- The flow is shared -- see purchasePerk -- with one extra: the server answers
-- with the new tier, which goes on the base card (`onTier`, GameHud.Base).

local Net = shared("Net")
local purchasePerk = shared("purchasePerk")
local BombTierConfig = shared("BombTierConfig")

local ns = Net.Client("BombsIncrease")

local spec = {
	config = BombTierConfig,
	request = ns:Rpc("IncreaseBombTier"),
	label = "BombTier",
}

return function(id, element, onTier: ((tier: number) -> ())?)
	purchasePerk(spec, id, element, function(tier)
		if onTier then
			onTier(tier)
		end
	end)
end
