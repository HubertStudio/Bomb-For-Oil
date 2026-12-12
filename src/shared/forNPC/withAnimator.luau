--!nonstrict

return function(character: Model, callback)
	local animator = character:FindFirstChild("Animator", true)
	if not animator then
		warn("no animator found")
		return {}
	end

	callback(animator)
end
