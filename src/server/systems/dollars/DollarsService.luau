--!nonstrict

local Signal = shared("Signal")

local DollarsService = {
	_dollars = 0, -- money made from selling petrol this session
}

-- Fires (newValue: number) every time the dollar total changes
DollarsService.onDollarsChanged = Signal.new()

function DollarsService:GetDollars()
	return self._dollars
end

-- Calls `callback(dollars)` immediately with the current value, then again on
-- every future change. Returns a disconnect function.
function DollarsService:Observe(callback: (number) -> ())
	callback(self._dollars)
	local connection = self.onDollarsChanged:Connect(callback)
	return function()
		connection:Disconnect()
	end
end

function DollarsService:_setDollars(value)
	self._dollars = math.floor(value * 100) / 100
	workspace:SetAttribute("Dollars", self._dollars)
	self.onDollarsChanged:Fire(self._dollars)
end

function DollarsService:AddDollars(amount)
	if amount <= 0 then
		return
	end
	self:_setDollars(self._dollars + amount)
end

function DollarsService:SpendDollars(amount)
	if amount <= 0 or amount > self._dollars then
		return false
	end
	self:_setDollars(self._dollars - amount)
	return true
end

function DollarsService:onInit()
	workspace:SetAttribute("Dollars", self._dollars)
end

return DollarsService
