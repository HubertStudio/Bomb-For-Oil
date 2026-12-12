--!nonstrict

--[=[
	The local player's camera offset (Humanoid.CameraOffset, which the default
	camera follows in third person), made of layers that add up rather than
	each writing it whole -- so a shake settling back to nothing no longer takes
	a gun's over-the-shoulder shift with it, nor the shift a shake.

	Each layer is in the offset's own space: the HumanoidRootPart's.

	  cameraOffsets.set(name, offset?)   `name`'s layer, nil to take it off;
	                                     the sum written to the humanoid at once

	Layers: "Shoulder" (ThirdPersonAimController), "Stomp" (stompShake),
	"Placement" (playPlacement).
]=]

local Players = game:GetService("Players")

local LocalPlayer = Players.LocalPlayer

-- [name] = that layer's offset
local layers: { [string]: Vector3 } = {}

local cameraOffsets = {}

function cameraOffsets.set(name: string, offset: Vector3?)
	layers[name] = offset

	local total = Vector3.zero
	for _, layer in layers do
		total += layer
	end

	local character = LocalPlayer and LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.CameraOffset ~= total then
		humanoid.CameraOffset = total
	end
end

return cameraOffsets
