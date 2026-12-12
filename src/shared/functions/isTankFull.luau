--!nonstrict

--[=[
	Whether the oil tank is full, as the server publishes it: TankPetrol up to
	TankCapacity. While it is, the drills pump nothing (PetrolService only adds
	petrol while there is room), so nothing should look as if it does.
]=]

local function isTankFull(): boolean
	local petrol = tonumber(workspace:GetAttribute("TankPetrol"))
	local capacity = tonumber(workspace:GetAttribute("TankCapacity"))
	return petrol ~= nil and capacity ~= nil and capacity > 0 and petrol >= capacity
end

return isTankFull
