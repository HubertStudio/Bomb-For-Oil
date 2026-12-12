--!nonstrict

return function(methods)
	return setmetatable({}, {
		__index = function(_, key)
			if methods[key] then
				return methods[key]
			else
				warn("Attempted to access missing method '" .. key .. "' on fake class.")
				return function() end
			end
		end,
	})
end
