--!nonstrict

--[=[
	What a level of a defence costs from its tycoon button: its first level is
	its unlock, priced by the barracks -- BarrackConfig.Unlocks, the order
	defences are unlocked in (the user, 11-14: "the unlock price for defences
	should be the one from barrack config") -- and every level after it by the
	defence's own config: the upgradeCost of the level below it, what levelling
	up from there costs. A level's own `price` is what placing one at it costs
	(defencePrice), and only stands in for a config with no upgradeCost.
	The same answer for the button's sign (TycoonController) and the purchase
	(increase<Defence>), so what is shown is what is charged.

	  defenceLevelPrice.of(defence, config, level)  the price of buying `level`,
	                                                nil past the last
	  defenceLevelPrice.unlock(defence)             the unlock alone, or nil for
	                                                anything the barracks do not
	                                                unlock (the tesla tower, a
	                                                drill)
]=]

local BarrackConfig = shared("BarrackConfig")

-- [defence] = what unlocking it costs
local UNLOCK_PRICES: { [string]: number } = {}
for _, entry in BarrackConfig.Unlocks do
	if type(entry.unclock) == "string" and type(entry.price) == "number" then
		UNLOCK_PRICES[entry.unclock] = entry.price
	end
end

local defenceLevelPrice = {}

function defenceLevelPrice.unlock(defence: string?): number?
	return if defence then UNLOCK_PRICES[defence] else nil
end

function defenceLevelPrice.of(defence: string?, config, level: number): number?
	if level == 1 then
		local unlock = defenceLevelPrice.unlock(defence)
		if unlock then
			return unlock
		end
	end
	local capacity = config and config.Capacity
	if not capacity then
		return nil
	end
	-- Past the last level there is nothing to buy
	local tier = capacity[level]
	if not tier then
		return nil
	end
	-- Levelling up from the level below
	local below = capacity[level - 1]
	if below and type(below.upgradeCost) == "number" then
		return below.upgradeCost
	end
	return tier.price
end

return defenceLevelPrice
