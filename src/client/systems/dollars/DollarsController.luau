--!nonstrict
local GameHud = shared("GameHud")
local Observers = shared("Observers")

local DollarsController = {
	_dollars = 0,
}

function DollarsController:GetDollars()
	return self._dollars
end

-- The wallet's money: "$120", and "+4%" beside it while placed totems buff
-- dollars. TotemsService publishes the total of every placed totem on
-- workspace.
function DollarsController:_refresh()
	local bonus = workspace:GetAttribute("TotemDollars")
	self._wallet.setCash(tonumber(self._dollars) or 0, if type(bonus) == "number" then bonus else nil)
end

function DollarsController:onStart()
	self._wallet = GameHud.get().Wallet
	self:_refresh()

	Observers.observeAttribute(workspace, "Dollars", function(total)
		self._dollars = total or 0
		self:_refresh()

		return function() end
	end)

	-- A totem placed or removed changes the buff without touching the balance
	Observers.observeAttribute(workspace, "TotemDollars", function()
		self:_refresh()

		return function() end
	end)
end

return DollarsController
