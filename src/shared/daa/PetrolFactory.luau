--!nonstrict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PetrolFactory = {}

function PetrolFactory.new()
	local self = setmetatable({
		_store = {},
	}, { __index = PetrolFactory })
	self:Init()
	return self
end

function PetrolFactory:MakePetrolByType(characterType: number): Model?
    -- here you have to scale it accordingly mf
	return self._model:Clone() :: Model
end

function PetrolFactory:Init()
	local petrolDir = ReplicatedStorage.Assets.Petrol
	

		self._model = petrolDir.Petrol
	
end

return PetrolFactory
