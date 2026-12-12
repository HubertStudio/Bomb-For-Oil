--!nonstrict

--[=[
	Perk families a pass makes pointless, out of its owner's upgrade tree for
	as long as they own it: the No Barrel Fill pass fills no barrel at all, so
	Barrel Reload has nothing left to make faster (the user, 11-21: "remove for
	that player from the ui of the upgrade tree ... the fill speed"). Its perks
	(UpgradeTreeController), its row of the stats (treeStats) and its "you can
	buy" alerts (AlertsController) all go.

	Read off the pass's Player attribute, which only the server writes
	(publishGamePass): as the player joins, a moment after the tree is built,
	or the moment they buy it.

	  passHiddenPerks.mayHide(family)   whether any pass takes `family` (a
	                                    perk's name without its tier:
	                                    "BarrelReload") out of the tree
	  passHiddenPerks.isHidden(family)  whether this player's passes take it
	                                    out now
	  passHiddenPerks.watch(callback)   called each time that may have changed
]=]

local Players = game:GetService("Players")

local NoBarrelFillPassConfig = shared("NoBarrelFillPassConfig")

local LocalPlayer = Players.LocalPlayer

-- [family] = the pass that makes it pointless
local HIDDEN_BY = {
	BarrelReload = NoBarrelFillPassConfig,
}

local passHiddenPerks = {}

function passHiddenPerks.mayHide(family: string): boolean
	return HIDDEN_BY[family] ~= nil
end

function passHiddenPerks.isHidden(family: string): boolean
	local pass = HIDDEN_BY[family]
	return pass ~= nil and LocalPlayer:GetAttribute(pass.Attribute) == true
end

function passHiddenPerks.watch(callback: () -> ())
	local watched = {}
	for _, pass in HIDDEN_BY do
		if not watched[pass.Attribute] then
			watched[pass.Attribute] = true
			LocalPlayer:GetAttributeChangedSignal(pass.Attribute):Connect(callback)
		end
	end
end

return passHiddenPerks
