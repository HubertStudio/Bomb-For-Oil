--!nonstrict

--[=[
	Whether the camera is zoomed out behind the character rather than looking
	from its head. Out there Roblox lets the mouse go free: it is shown, the
	aiming dot is not, and what is looked at is what is under the mouse rather
	than the middle of the screen.

	Read off the camera itself -- how far it stands from what it looks at --
	since nothing stores the current zoom as a property. A blaster out does not
	change it: zoomed out, a blaster aims at the mouse (ThirdPersonAimController),
	and aiming down its sights starts from first person only
	(BlasterController's AIM_FROM_THIRD_PERSON) -- but for a touch screen's
	aim button, which takes the camera in to aim from either view.
]=]

-- Further out than this, in studs, is third person. Roblox's own first person
-- sits at about half a stud.
local THIRD_PERSON_FROM = 1.5

local function isThirdPerson(): boolean
	local camera = workspace.CurrentCamera
	if not camera then
		return false
	end
	return (camera.CFrame.Position - camera.Focus.Position).Magnitude > THIRD_PERSON_FROM
end

return isThirdPerson
