--!nonstrict

--[=[
	Whether a touch lands on the ground of Roblox's thumbstick (its touch
	controls' DynamicThumbstickFrame, or the plain thumbstick's frame): every
	touch there is the walk, which the thumbstick takes without marking it
	processed -- so it is no press on the world (a prompt held, a defence
	placed). The same test as Roblox's own camera script's.

	  isOnThumbstick(position)   `position` an InputObject's
]=]

local Players = game:GetService("Players")

return function(position: Vector3): boolean
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local touchGui = playerGui and playerGui:FindFirstChild("TouchGui")
	local controls = touchGui and touchGui:FindFirstChild("TouchControlFrame")
	if not (controls and touchGui:IsA("ScreenGui") and touchGui.Enabled) then
		return false
	end
	for _, name in { "DynamicThumbstickFrame", "ThumbstickFrame" } do
		local frame = controls:FindFirstChild(name)
		if frame and frame:IsA("GuiObject") and frame.Visible then
			local low, size = frame.AbsolutePosition, frame.AbsoluteSize
			if
				position.X >= low.X
				and position.Y >= low.Y
				and position.X <= low.X + size.X
				and position.Y <= low.Y + size.Y
			then
				return true
			end
		end
	end
	return false
end
