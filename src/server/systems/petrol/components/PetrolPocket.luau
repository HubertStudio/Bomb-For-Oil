--!nonstrict

local Trove = shared("Trove")
local PetrolConfig = shared("PetrolConfig")

local PetrolPocket = {}
PetrolPocket.__index = PetrolPocket

function PetrolPocket.new(id: string, model: Model, volume: number)
	local self = setmetatable({
		_id = id,
		_model = model,
		_volume = volume,
		_maxVolume = volume,
		_baseScale = model:GetScale(),
		_depleted = false,
		_isDraining = false,
		_trove = Trove.new(),
	}, PetrolPocket)

	self._trove:Add(model)

	return self
end

function PetrolPocket:GetId(): string
	return self._id
end

function PetrolPocket:GetVolume(): number
	return self._volume
end

function PetrolPocket:OnDeplete()
	
end

function PetrolPocket:StartDrain()
	
end

function PetrolPocket:Drain(amount: number)
	self._volume = math.floor(math.max(0, self._volume - amount) * 100) / 100
	-- What is left, for the clients to write on it (PocketLabelController)
	self._model:SetAttribute("Petrol", self._volume)

	if self._volume == 0 then return true end
	-- Keep a minimum scale so ScaleTo never gets 0 (flooring the ratio to
	-- 2 decimals can hit 0 while there is still volume left)
	local ratio = math.max(0.05, math.floor((self._volume / self._maxVolume) * 100) / 100)
	self._model:ScaleTo(self._baseScale * ratio)

	return false
end

function PetrolPocket:StopDrain(player: Player)
	
end

function PetrolPocket:Deplete()
	self._trove:Destroy()
end

return PetrolPocket
