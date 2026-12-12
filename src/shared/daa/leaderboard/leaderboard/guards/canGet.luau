local DataStoreService = game:GetService("DataStoreService")

return function()
	return DataStoreService:GetRequestBudgetForRequestType(Enum.DataStoreRequestType.GetSortedAsync) > 10
end
