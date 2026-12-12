--!nonstrict

--[=[
	The camera's field of view: FIRST_PERSON looking out from the head,
	THIRD_PERSON zoomed out behind it, eased from one to the other as the view
	goes in or out.

	Set every frame just after the camera scripts, so whatever lays something
	of its own on top of it -- the blaster's recoil punch (CameraRecoiler), a
	throw's kick (playThrow), the grinder's and the barrel sale's views -- lays
	it over this, and the intro's cutscene shots over all of it. The blaster's
	recoil, which writes the field of view every frame itself, builds on this
	one (Get) rather than on a fixed number of its own.

	FOVController's effects -- the blaster's zoom aiming down the sights --
	multiply it rather than a fixed 70, so they work in whichever view the
	camera is in, and come off again without leaving it at 70.
]=]

local RunService = game:GetService("RunService")

local Profiler = shared("Profiler")
local isThirdPerson = shared("isThirdPerson")
local FOVController = shared("FOVController")

-- Degrees, looking out from the head and zoomed out behind it
local FIRST_PERSON = 60
local THIRD_PERSON = 70

-- How quickly it follows the view going in or out, a second
local EASE = 12

local BIND = "CameraFov"
local PRIORITY = Enum.RenderPriority.Camera.Value + 1

local CameraFovController = {
	_fov = FIRST_PERSON,
}

-- The field of view this frame, before anything has laid its own on top --
-- FOVController's effects included
function CameraFovController:Get(): number
	return self._fov * FOVController:GetMultiplier()
end

function CameraFovController:onInit() end

function CameraFovController:onStart()
	self._fov = if isThirdPerson() then THIRD_PERSON else FIRST_PERSON

	RunService:BindToRenderStep(BIND, PRIORITY, Profiler.wrap("Camera.FOV", function(dt: number)
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end

		local target = if isThirdPerson() then THIRD_PERSON else FIRST_PERSON
		self._fov += (target - self._fov) * math.min(dt * EASE, 1)
		FOVController.Base = self._fov
		camera.FieldOfView = self:Get()
	end))
end

return CameraFovController
