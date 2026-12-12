--!nonstrict

local Trove = shared("Trove")
local EquippedPetrol = {}

function EquippedPetrol.new(player: Player, model: Model)
	local self = setmetatable({
		_trove = Trove.new(),
		_player = player,
		_model = model,
	}, { __index = EquippedPetrol })
	self:Init()
	return self
end

function EquippedPetrol:Init()
	self._trove:Add(self._model)
	self._trove:Connect(self._player.CharacterAdded, function()
		self:Destroy()
	end)

	self._model.Parent = workspace

	-- here you have to connect it to the petrol tank
    

	task.spawn(function()

		self._model:SetAttribute("State", "Taken")
	end)
end

function EquippedPetrol:Destroy()
	self._trove:Destroy()
end

return EquippedPetrol
