--!nonstrict

--[=[
	The camera's field of view: FIRST_PERSON looking out from the head,
	THIRD_PERSON zoomed out behind it, eased from one to the other as the view
	goes in or out. The gameplay place's, brought to the lobby.

	Set every frame just after the camera scripts, so whatever lays something
	of its own on top of it -- the blaster's recoil punch (CameraRecoiler) --
	lays it over this. The blaster's recoil, which writes the field of view
	every frame itself, builds on this one (Get) rather than on a fixed number
	of its own.

	(Lobby) The shops' FOV effects (FOVController: the punch as a shop opens
	and closes) multiply it rather than a fixed 70, so they play out round
	whichever view the camera is in. And while a shop holds the camera
	(Scriptable) it is the zoomed-out view's, which the shops frame their
	podium for.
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
-- the shops' effects included
function CameraFovController:Get(): number
	return self._fov * FOVController:GetMultiplier()
end

-- The view the camera is in: a shop's own camera is framed for zoomed out
local function target(camera: Camera): number
	if camera.CameraType == Enum.CameraType.Scriptable or isThirdPerson() then
		return THIRD_PERSON
	end
	return FIRST_PERSON
end

function CameraFovController:onInit() end

function CameraFovController:onStart()
	local camera = workspace.CurrentCamera
	self._fov = if camera then target(camera) else FIRST_PERSON

	RunService:BindToRenderStep(BIND, PRIORITY, Profiler.wrap("Camera.FOV", function(dt: number)
		camera = workspace.CurrentCamera
		if not camera then
			return
		end

		self._fov += (target(camera) - self._fov) * math.min(dt * EASE, 1)
		FOVController.Base = self._fov
		camera.FieldOfView = self:Get()
	end))
end

return CameraFovController
