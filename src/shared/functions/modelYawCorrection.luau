--!nonstrict

--[=[
	How far a model is turned inside its own file, as a CFrame to compose on.

	Read from an Orientation attribute on the model. It says nothing about where
	the thing should face in the world -- that is the marker's job on the map and
	the surface's on the grid -- only how this particular asset was built, so one
	number corrects it everywhere it is used.

	Yaw only, in degrees. These stand on the ground and are turned about the
	vertical; pitching one lifts it off its own base. A Vector3 is accepted since
	that is what Studio's Orientation box hands you, and only its Y is read.

	Missing means zero, so an asset built the right way round needs no attribute.
]=]
return function(model: Model): CFrame
	local offset = model:GetAttribute("Orientation")
	local yaw = 0

	if typeof(offset) == "number" then
		yaw = offset
	elseif typeof(offset) == "Vector3" then
		yaw = offset.Y
	elseif offset ~= nil then
		warn(("modelYawCorrection: '%s' has an Orientation attribute of type %s -- "
			.. "expected a number of degrees, ignoring it")
			:format(model.Name, typeof(offset)))
	end

	if yaw == 0 then
		return CFrame.identity
	end

	return CFrame.Angles(0, math.rad(yaw), 0)
end
