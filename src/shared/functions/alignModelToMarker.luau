--!nonstrict

local modelYawCorrection = shared("modelYawCorrection")

--[=[
	Stands a cloned model on a world marker, facing the way the marker faces.

	The marker is the thing tagged in the map -- "MachineGun", "Barrack" and the
	rest. Its pad carries an Attachment marking where the model should meet it,
	and its rotation as well: the part named "Part" when that has the
	Attachment, else its PrimaryPart (the user, 12-04, the defence spots now
	holding BottomLighting and TopLighting parts beside the pad: "take the
	attachment of Part").

	Two steps, and the order is the whole point: the model is turned first and
	translated second, because turning it moves its own attachment. Measuring the
	offset before the turn and applying it after lands the model somewhere else
	entirely, off by however far the attachment swung.

	The ROTATION comes from the marker's PrimaryPart, never from the attachments.
	An attachment faces wherever Studio happened to drop it -- taking its rotation
	means the model inherits an accident. The part is placed deliberately, so it
	is the thing worth following.

	The model may then correct for how it was built, with an Orientation attribute
	on the template. It is composed onto the marker's rotation rather than
	replacing it, so the marker still decides which way the thing faces in the
	world and the attribute only says how this particular asset is turned inside
	its own file. A model built down the wrong axis carries a 90 and is then
	placed like any other.

	Yaw only, in degrees. These models stand on the ground and are turned about
	the vertical -- pitching or rolling one would tip it off its own base. A
	Vector3 is accepted for convenience and only its Y is used.

	The POSITION comes from the two attachments meeting. Only their WorldPositions
	are read, so neither one's orientation matters. `rise`, if given, stands it
	that many studs over that, straight up (a bought defence's stand:
	placeDefenceStand).

	Returns false if either attachment is missing, so the caller can say which
	model it was rather than this guessing at a name for it.
]=]
-- The part `marker` is met on (see the top)
local function padOf(marker: Instance): BasePart?
	if marker:IsA("BasePart") then
		return marker
	end
	local pad = marker:FindFirstChild("Part")
	if pad and pad:IsA("BasePart") and pad:FindFirstChild("Attachment") then
		return pad
	end
	return if marker:IsA("Model") then marker.PrimaryPart else nil
end

return function(model: Model, marker: Instance, rise: number?): boolean
	local markerPart = padOf(marker)

	local targetAttachment = markerPart and markerPart:FindFirstChild("Attachment")
	local modelAttachment = model:FindFirstChild("Attachment", true)

	if not (targetAttachment and modelAttachment) then
		return false
	end

	-- How far this asset is turned inside its own file, if it says
	local correction = modelYawCorrection(model)

	-- Turned in place: the marker's facing, about the model's current position,
	-- with the asset's own correction composed on after it
	local pivot = model:GetPivot()
	model:PivotTo(CFrame.new(pivot.Position) * markerPart.CFrame.Rotation * correction)

	-- Then moved, measured after the turn
	local delta = targetAttachment.WorldPosition - modelAttachment.WorldPosition + Vector3.new(0, rise or 0, 0)
	model:PivotTo(model:GetPivot() + delta)

	return true
end
