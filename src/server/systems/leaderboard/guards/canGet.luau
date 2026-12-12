local DataStoreService = game:GetService("DataStoreService")

-- Whether a board may be read again now: a few sorted reads left in the budget.
-- (The budget is 5 + 2 per player a minute: a floor of 10 was more than a server
-- with one or two players ever has, so their boards were never read.)
local KEEP = 2

return function()
	return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.GetSortedAsync) > KEEP
end
