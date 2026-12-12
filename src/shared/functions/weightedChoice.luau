-- Picks a random key from a { [key]: weight } map, each key's chance being its
-- share of the total weight. Returns nil if the map is empty or nothing in it
-- carries a positive weight.
local function weightedChoice(weights)
	local total = 0
	for _, weight in pairs(weights) do
		if weight > 0 then
			total += weight
		end
	end

	if total <= 0 then
		return nil
	end

	local roll = math.random() * total
	for key, weight in pairs(weights) do
		if weight > 0 then
			roll -= weight
			if roll <= 0 then
				return key
			end
		end
	end

	return nil
end

return weightedChoice
