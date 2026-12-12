--!nonstrict

--[=[
	Who owns the 2x Speed pass (SpeedPassConfig), published on the Player as
	SpeedPassConfig.Attribute -- true once owned (publishGamePass) -- and what
	it adds to their walk speed (BaseBonus). That is added to the Speed perk's
	amount wherever a walk speed is set from it (UpgradeTreeService,
	BarrelService), before the athletic class multiplies it; UpgradeTreeService
	puts it on the character again the moment the pass is bought.
]=]

local SpeedConfig = shared("SpeedConfig")
local SpeedPassConfig = shared("SpeedPassConfig")
local publishGamePass = shared("publishGamePass")

local SpeedPassService = {}

-- Whether `player` owns the 2x Speed pass, as far as this server knows
function SpeedPassService:Owns(player: Player): boolean
	return player:GetAttribute(SpeedPassConfig.Attribute) == true
end

--[=[
	Studs a second the pass adds to `player`'s walk speed, before their class
	multiplies it: for an owner, the base speed once more (SpeedConfig.Init),
	so the base is doubled and the upgrades stay on top of it; nothing for
	anyone else.
]=]
function SpeedPassService:BaseBonus(player: Player): number
	if not self:Owns(player) then
		return 0
	end
	return SpeedConfig.Init * (SpeedPassConfig.BaseMultiplier - 1)
end

function SpeedPassService:onStart()
	publishGamePass(SpeedPassConfig.PassId, SpeedPassConfig.Attribute, "SpeedPass")
end

return SpeedPassService
