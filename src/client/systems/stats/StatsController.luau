--!nonstrict

--[=[
	The oil tank card (GameHud.Base): the tank's health, out of its most, and
	the drill's level, as the server keeps them on the workspace; the pipes on
	a pocket, of all those owned ("1/5"). The bomb tier on it is written by
	the upgrade tree as tiers are bought (callHandle, BombTierIncrease).
]=]

local Observers = shared("Observers")
local GameHud = shared("GameHud")
local MiningController = shared("MiningController")

local StatsController = {}

function StatsController:onInit() end

function StatsController:onStart()
	local base = GameHud.get().Base

	local function tank()
		local hp = tonumber(workspace:GetAttribute("CurrentHP")) or 0
		local maximum = tonumber(workspace:GetAttribute("MaxHP"))
		base.setTank(hp, maximum)
	end

	-- The drill's level, as PetrolService publishes it for the one drill
	-- (DrillLevel1) -- not DrillPower, the oil a pocket gives a second, which
	-- starts at 4 and read as a level 4 drill
	Observers.observeAttribute(workspace, "DrillLevel1", function(value)
		base.setDrillLevel(value)
	end)

	-- The pipes: those running to a pocket -- the pipes standing, as the
	-- mining controller builds them for everyone from the pockets' Hose -- of
	-- all those owned (NumberOfPipes, one more each pipes level)
	local connected = {}
	local function pipes()
		local count = 0
		for _ in connected do
			count += 1
		end
		base.setPipes(count, tonumber(workspace:GetAttribute("NumberOfPipes")) or 0)
	end
	MiningController:Observe(function(hose, pipeClone)
		connected[tostring(hose)] = if pipeClone then true else nil
		pipes()
	end)
	Observers.observeAttribute(workspace, "NumberOfPipes", function()
		pipes()
	end)
	pipes()

	Observers.observeAttribute(workspace, "CurrentHP", function()
		tank()
	end)
	workspace:GetAttributeChangedSignal("MaxHP"):Connect(tank)
	tank()
end

return StatsController
