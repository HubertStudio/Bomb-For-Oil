local HttpService = shared("HttpService")

return function(obj: Instance)
	obj.Name = HttpService:GenerateGUID(true)
	return obj.Name
end
