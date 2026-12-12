--!nonstrict

--[=[
	What selling `petrol` at the train pays this player right now: at the
	train's current price (TrainPrice), with their class's bonus and every
	placed totem's on top -- the same sum TrainService makes, rounded down to
	the cent as it does. Nil while there is nothing to price.

	The train's Sell prompt shows it for the barrels in hand
	(TrainController), the stacker's SELL board for the barrels on it
	(StackerController).

	  trainPayout(petrol) -> number?
]=]

local Players = game:GetService("Players")

local Classes = shared("Classes")

local LocalPlayer = Players.LocalPlayer

-- The entrepreneur's multiplier if this player is one, 1 otherwise
local function dollarsMultiplier(): number
	if LocalPlayer:GetAttribute("ClassEffect") ~= "Dollars" then
		return 1
	end
	local class = Classes[LocalPlayer:GetAttribute("Class")]
	local multiplier = class and class.Multiplicator
	return if type(multiplier) == "number" and multiplier > 0 then multiplier else 1
end

return function(petrol: number?): number?
	local price = workspace:GetAttribute("TrainPrice")
	if type(petrol) ~= "number" or petrol <= 0 or type(price) ~= "number" then
		return nil
	end
	local totems = workspace:GetAttribute("TotemDollars")
	local totemMultiplier = if type(totems) == "number" then 1 + totems / 100 else 1
	return math.floor(petrol * price * dollarsMultiplier() * totemMultiplier * 100) / 100
end
