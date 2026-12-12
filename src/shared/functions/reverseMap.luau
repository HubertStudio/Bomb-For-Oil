local function reverseMap(map)
	local reversed = {}
	for k, v in pairs(map) do
		reversed[v] = k
	end
	return reversed
end

return reverseMap