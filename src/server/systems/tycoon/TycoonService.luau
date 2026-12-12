--!nonstrict
local ServerScriptService = game:GetService("ServerScriptService")
local BarracksService = shared("BarracksService")

local Observers = shared("Observers")
local Net = shared("Net")
local DollarsService = shared("DollarsService")
local TrainService = shared("TrainService")
local PetrolService  = shared("PetrolService")
local GrindingMachineService = shared("GrindingMachineService")


local ns = Net.Server("Tycoon")
local upgrade = ns:Rpc("Upgrade")
local replicateUpgrade = ns:Event("ReplicateUpgrade")

local SwitchConfig = shared("SwitchConfig")


local DictionaryConfigTycoon = shared("DictionaryConfigTycoon")
-- The Cutscene place's analytics: every upgrade bought
local Funnels = shared("Funnels")

local TycoonService = {
	_buttons = {},
	_dollars = 0,
    _dictionay = {},
}

function TycoonService:canUpgrade(id)

end

function TycoonService:handleUpgrade(user, id)
    local result
    if SwitchConfig[id] == 2 then
        result = TrainService[id](TrainService, user)
    elseif SwitchConfig[id] == 3 then 
         result = BarracksService[id](BarracksService, user)
    elseif SwitchConfig[id] == 1 then
        result = PetrolService[id](PetrolService, user)
    elseif SwitchConfig[id] == 4 then
        result = GrindingMachineService[id](GrindingMachineService, user)
    else
        warn("No such SwitchConfig")
    end

    if result then
        replicateUpgrade:FireExcept(user, result, id)
        Funnels.tycoonUpgrade(user, id)
    end

    return result
end

function TycoonService:getTitle(id)

end

function TycoonService:getPrice(id)

end

function TycoonService:onInit()
    for name, module in DictionaryConfigTycoon do 
        self._dictionay[name] = shared(module)
    end
end

function TycoonService:onStart()
	DollarsService:Observe(function(dollars)
		self._dollars = dollars
	end)

	Observers.observeTag("TycoonButton", function(model)
		self._buttons[model.Name] = {
			_model = model,
			_title = self:getTitle(model.Name),
			_level = 0,
			_price = self:getPrice(model.Name),
		}

		return function()
			self._buttons[model.Name] = nil
		end
	end)

    upgrade:OnRequest(function(user, id)
        return self:handleUpgrade(user,id)
    end)
end

return TycoonService
