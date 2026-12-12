--!nonstrict

local Trove = shared("Trove")

local StaticBrainrot = {}

function StaticBrainrot.new(data, model)
	local self = setmetatable({
		_trove = Trove.new(),
		_assigned = false,
		_model = model,
		_data = data,
	}, { __index = StaticBrainrot })
	self._trove:Add(self._model)
	self:Init()
	return self
end

function StaticBrainrot:GetData()
	return self._data
end

function StaticBrainrot:GetCashPerSecond()
	return 100
end

function StaticBrainrot:GetId(): string
	return self._id
end

function StaticBrainrot:Assign(spawnPart: BasePart)
	self._assigned = true

	if not self._model then
		warn("StaticBrainrot model not initialized, cannot spawn")
		return
	end

	if not spawnPart then
		warn("No spawn part provided for StaticBrainrot")
		return
	end

	self._model.Parent = spawnPart.Parent
	self._model:AddTag("StaticBrainrot")
	--InstanceUtils.PlaceModelOnTop(self._model, spawnPart)
end

function StaticBrainrot:Init()
	self._trove:Add(task.delay(5, function()
		if not self._assigned then
			self:Destroy()
		end
	end))

	self._id = nil -- BrainrotEntityUtils.BuildIdentifier(self._data[1], self._data[2])
end

function StaticBrainrot:Destroy()
	self._trove:Destroy()
end

export type StaticBrainrot = typeof(StaticBrainrot.new(...))
return StaticBrainrot
