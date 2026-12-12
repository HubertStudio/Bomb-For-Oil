local DataStoreService = game:GetService("DataStoreService")

return function()
	return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.SetIncrementSortedAsync) > 10
end
