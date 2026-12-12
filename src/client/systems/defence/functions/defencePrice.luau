--!nonstrict

--[=[
	What a defence costs this player, by its pickup model's name.

	Worked out the way BarracksService charges it -- the price for the level
	currently unlocked, times the engineer's class multiplier, to the cent -- so
	the price shown is the price that gets taken. The level comes off the
	workspace attribute each upgrade writes.

	The tesla tower isn't here: it's bought with Robux and taken from a stock,
	so there's no dollar price to show.

	One place for it, read by the pickup prompts (pickupDefence) and by a line
	of defences being laid down (placementPreview), which has to know how many
	more of them there is money for.
]=]

local Players = game:GetService("Players")

local Classes = shared("Classes")

local LocalPlayer = Players.LocalPlayer

local PRICED = {
	FenceModel = { config = shared("FenceConfig"), level = "FenceLevel" },
	TrapModel = { config = shared("TrapConfig"), level = "TrapLevel" },
	ArcherModel = { config = shared("ArcherTowerConfig"), level = "ArcherTowerLevel" },
	CanonModel = { config = shared("CanonConfig"), level = "CanonLevel" },
	MortarModel = { config = shared("MortarConfig"), level = "MortarLevel" },
	MachineGunModel = { config = shared("MachineGunConfig"), level = "MachineGunLevel" },
}

-- The engineer's multiplier if this player is one, 1 otherwise. ClassService
-- publishes which effect the class gives, so which class that is isn't decided
-- a second time here.
local function priceMultiplier(): number
	if LocalPlayer:GetAttribute("ClassEffect") ~= "DefencePrice" then
		return 1
	end

	local class = Classes[LocalPlayer:GetAttribute("Class")]
	local multiplier = class and class.Multiplicator

	return if type(multiplier) == "number" and multiplier > 0 then multiplier else 1
end

local defencePrice = {}

-- The workspace attribute holding the unlocked level of the defence picked up
-- as `name` -- what its price changes with -- or nil for one with no dollar
-- price
function defencePrice.levelAttribute(name: string): string?
	local entry = PRICED[name]
	return entry and entry.level
end

-- The full price of the defence picked up as `name` and what this player
-- actually pays for it, or nil while it is still locked at level 0, or has no
-- dollar price at all
function defencePrice.of(name: string): (number?, number?)
	local entry = PRICED[name]
	if not entry then
		return nil
	end

	local level = workspace:GetAttribute(entry.level) or 0
	if level < 1 then
		return nil
	end

	local capacity = entry.config.Capacity[math.min(level, entry.config.MaxLevel)]
	if not capacity or type(capacity.price) ~= "number" then
		return nil
	end

	-- Rounded exactly as the server rounds it, so the two agree to the cent
	return capacity.price, math.floor(capacity.price * priceMultiplier() * 100 + 0.5) / 100
end

return defencePrice
