--!nonstrict

local Trove = shared("Trove")

local PetrolMine = {}

function PetrolMine.new(data, model)
	local self = setmetatable({
		_trove = Trove.new(),
		_assigned = false,
		_model = model,
		_data = data,
        _id = nil,
	}, { __index = PetrolMine })
	self._trove:Add(self._model)
	self:Init()
	return self
end

function PetrolMine:Assign(CFrame: CFrame, rarity)
	self._assigned = true

	if not self._model then
		warn("MinePretol model not initialized, cannot spawn")
		return
	end

	if not CFrame then
		warn("No cframe provided for MinePretol")
		return
	end

	self._model.Parent = workspace
	self._model:AddTag("MinePretol")
	self._model:AddTag(rarity)
	--self._model:SetAttribute("DestroyTimestamp", TimeSyncService:getTime() + 60)

	self._model:PivotTo(CFrame)
end

function PetrolMine:Init()
	self._id = nil--BrainrotEntityUtils.BuildIdentifier(self._data[1], self._data[2])
end

function PetrolMine:Destroy()
	self._trove:Destroy()
end

export type MineBrainrot = typeof(PetrolMine.new(...))
return PetrolMine
