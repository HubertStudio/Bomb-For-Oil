--!nonstrict

--[=[
	Puts a defence straight onto level 1 when the barracks unlocks it.

	There is no level 0 any more. A barrack level unlocks a defence *and* grants
	it: reaching barrack 1 gives level 1 fences, barrack 2 gives level 1 traps,
	and so on down BarrackConfig.Capacity. The Upgrade button that appears at the
	same moment now takes that defence from 1 to 2 rather than from nothing to
	something.

	Everything a defence needs to come into existence is here rather than spread
	across six near-identical increase* functions: the field the server keeps its
	level in, the workspace attribute the clients read on join, and the event the
	client controllers listen to in order to build the model.
]=]

local Net = shared("Net")

local DEFENCES = {
	Fence = {
		levelField = "_fenceLevel",
		attribute = "FenceLevel",
		event = Net.Server("FencesIncrease"):Event("IncreaseFenceModel"),
	},
	Trap = {
		levelField = "_trapLevel",
		attribute = "TrapLevel",
		event = Net.Server("TrapsIncrease"):Event("IncreaseTrapModel"),
	},
	ArcherTower = {
		levelField = "_archerTowerLevel",
		attribute = "ArcherTowerLevel",
		event = Net.Server("ArchersIncrease"):Event("IncreaseArcherModel"),
	},
	Canon = {
		levelField = "_canonLevel",
		attribute = "CanonLevel",
		event = Net.Server("CanonsIncrease"):Event("IncreaseCanonModel"),
	},
	Mortar = {
		levelField = "_mortarLevel",
		attribute = "MortarLevel",
		event = Net.Server("MortarsIncrease"):Event("IncreaseMortarModel"),
	},
	MachineGun = {
		levelField = "_machineGunLevel",
		attribute = "MachineGunLevel",
		event = Net.Server("MachineGunsIncrease"):Event("IncreaseMachineGunModel"),
	},
}

return function(self, name: string?): boolean
	if not name then
		return false
	end

	local defence = DEFENCES[name]
	if not defence then
		warn(("grantDefenceLevel: barrack unlock '%s' is not a defence this can grant")
			:format(tostring(name)))
		return false
	end

	-- Only ever the step out of nothing. A defence already standing at 2 must not
	-- be knocked back to 1 by anything that runs this twice.
	if (self[defence.levelField] or 0) >= 1 then
		return false
	end

	self[defence.levelField] = 1
	workspace:SetAttribute(defence.attribute, 1)
	defence.event:FireAll(1)

	return true
end
