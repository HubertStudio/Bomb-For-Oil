--!nonstrict

--[=[
	Aiming a blaster from over the shoulder.

	In first person a shot goes where the camera looks, from the camera. Zoomed
	out, it goes where the mouse points -- or the middle of the screen, with no
	mouse -- and leaves from the character's head, not the camera: the server
	only takes shots from within a few studs of the character (validateShot),
	and a camera pulled back behind it is further than that. The world point
	under the mouse is found first, then the shot is aimed at it from the head,
	so it still lands on what the reticle is over.

	While zoomed out, every frame:
	- the reticle follows the mouse, and gives way to the aiming dot while the
	  mouse is on a button (GuiController, DotController)
	- the character turns to face what is aimed at, so it is not shooting over
	  its own shoulder or out of the back of its head
	- the arms point the gun in hand at it too, rather than along the camera's
	  look (getAimDirection, RealismController)
	- with no mouse (phones, tablets), the camera stands over the right
	  shoulder (SHOULDER_RIGHT): the reticle is in the middle of the screen,
	  and without the shift it sat on the character. Ported from the gameplay
	  place's copy (2026-12-05); desktop, aiming with the mouse, is left as it was.
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Constants = shared("Constants")
local Profiler = shared("Profiler")
local castRays = shared("castRays")
local isThirdPerson = shared("isThirdPerson")
local isPointerOverButton = shared("isPointerOverButton")

local UserGameSettings = UserSettings():GetService("UserGameSettings")

local player = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local BIND_NAME = "BlasterThirdPersonAim"

-- Radius of the cast that finds what the mouse is over, in studs. Thin: this
-- is a pointer, not the shot -- the shot's own magnetism is the gun's rayRadius.
local AIM_RADIUS = 0.05

-- How hard the character turns to face the aim. Higher is snappier; at 20 it is
-- most of the way round in a tenth of a second.
local TURN_SPEED = 20

-- How far the aim is looked for when turning the character, without a gun's
-- range to hand
local FACE_RANGE = 500

-- Over the shoulder, with a gun out zoomed out and no mouse: how many studs
-- the camera stands to its own right of where it would, and up, and how fast
-- it eases there and back (higher is quicker). Same numbers as gameplay.
-- Written as Humanoid.CameraOffset, which the default camera follows and
-- keeps out of walls. Nothing else in the lobby writes that offset.
local SHOULDER_RIGHT = 2
local SHOULDER_UP = 0.5
local SHOULDER_EASE = 12
local SHOULDER_BIND = "BlasterShoulder"

-- How far over the shoulder the camera is now (0 not at all, 1 all the way),
-- where it is going, and whether it is being eased every frame
local shoulderBlend = 0
local shoulderWanted = 0
local shoulderBound = false

local function setCameraOffset(offset: Vector3)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.CameraOffset ~= offset then
		humanoid.CameraOffset = offset
	end
end

-- The shoulder's shift, every frame while it is wanted or easing back: along
-- the camera's own right, written in the root's space the offset is given in.
-- None in first person: the camera is the eyes there.
local function stepShoulder(deltaTime: number)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not isThirdPerson() then
		shoulderBlend = 0
	else
		shoulderBlend += (shoulderWanted - shoulderBlend) * (1 - math.exp(-SHOULDER_EASE * deltaTime))
		if shoulderWanted == 0 and shoulderBlend < 0.01 then
			shoulderBlend = 0
		end
	end

	if shoulderBlend <= 0 or not root then
		setCameraOffset(Vector3.zero)
		if shoulderWanted == 0 then
			RunService:UnbindFromRenderStep(SHOULDER_BIND)
			shoulderBound = false
		end
		return
	end
	local shift = camera.CFrame.RightVector * SHOULDER_RIGHT + Vector3.yAxis * SHOULDER_UP
	setCameraOffset((root :: BasePart).CFrame:VectorToObjectSpace(shift) * shoulderBlend)
end

-- Over the shoulder from now on (only with no mouse), or back off it, eased
local function wantShoulder(on: boolean)
	shoulderWanted = if on and not UserInputService.MouseEnabled then 1 else 0
	if shoulderWanted == 1 and not shoulderBound then
		shoulderBound = true
		-- Just before the camera scripts move the camera, so this frame's
		-- picture is drawn from the shift
		RunService:BindToRenderStep(SHOULDER_BIND, Enum.RenderPriority.Camera.Value - 1, stepShoulder)
	end
end

local ThirdPersonAimController = {}
ThirdPersonAimController.__index = ThirdPersonAimController

-- The controller aiming from over the shoulder right now, if any. One blaster
-- is out at a time, so one slot is enough.
local aiming = nil

--[=[
	Which way the blaster out is aimed from over the shoulder this frame: a unit
	vector from the gun arm's shoulder to what the mouse is over. Nil in first
	person, or with no blaster out.

	RealismController turns the arms along it, in place of the camera's look,
	so the gun in hand points where the shots go.
]=]
function ThirdPersonAimController.getAimDirection(): Vector3?
	return aiming and aiming.aimDirection
end

function ThirdPersonAimController.new(blaster: Tool, guiController)
	local self = {
		blaster = blaster,
		guiController = guiController,
		enabled = false,
		-- The humanoid whose AutoRotate this has turned off, to give back
		heldAutoRotate = nil :: Humanoid?,
	}
	setmetatable(self, ThirdPersonAimController)
	return self
end

-- Where on the screen is aimed at: the mouse, or the middle with no mouse. In
-- viewport pixels, top bar included, as ViewportPointToRay takes them.
local function screenPoint(): Vector2
	if UserInputService.MouseEnabled then
		return UserInputService:GetMouseLocation()
	end
	return camera.ViewportSize / 2
end

-- Where a third-person shot leaves from: the head, or the root without one
local function shotStart(): Vector3?
	local character = player.Character
	local part = character and (character:FindFirstChild("Head") or character.PrimaryPart)
	return part and part.Position
end

-- Where the gun arm swings from: the right shoulder joint (R6), the point
-- RealismController turns the arm about. Its C0 is only ever turned about its
-- own position there, so this stays on the shoulder whatever the arm is doing.
local function armPivot(character: Model): Vector3?
	local torso = character:FindFirstChild("Torso")
	local shoulder = torso and torso:FindFirstChild("Right Shoulder")
	if shoulder and shoulder:IsA("Motor6D") then
		return (torso.CFrame * shoulder.C0).Position
	end
	return nil
end

-- The world point the screen point is over, up to `range` away. Looked for
-- only from level with the character onward, so nothing between the camera
-- and the character -- a wall it backed into, a defence -- is aimed at.
function ThirdPersonAimController:getAimTarget(range: number): Vector3
	local point = screenPoint()
	local ray = camera:ViewportPointToRay(point.X, point.Y)

	local start = shotStart() or ray.Origin
	local along = math.max((start - ray.Origin):Dot(ray.Direction), 0)
	local from = ray.Origin + ray.Direction * along

	return castRays(player, from, { ray.Direction * range }, AIM_RADIUS)[1].position
end

--[=[
	Where a shot leaves from and which way it goes: the camera in first person,
	the head towards what the mouse is over in third.
]=]
function ThirdPersonAimController:getOrigin(range: number): CFrame
	if not isThirdPerson() then
		return camera.CFrame
	end

	local start = shotStart()
	if not start then
		return camera.CFrame
	end

	local target = self:getAimTarget(range)
	if (target - start).Magnitude < 0.1 then
		return CFrame.lookAt(start, start + camera.CFrame.LookVector)
	end
	return CFrame.lookAt(start, target)
end

-- Turns the character, round the vertical only, to face `target`
function ThirdPersonAimController:face(humanoid: Humanoid, target: Vector3, deltaTime: number)
	local root = humanoid.RootPart
	if not root or humanoid.Health <= 0 or humanoid.Sit then
		return
	end

	local flat = (target - root.Position) * Vector3.new(1, 0, 1)
	if flat.Magnitude < 0.1 then
		return
	end

	local position = root.Position
	local wanted = CFrame.lookAt(position, position + flat)
	root.CFrame = root.CFrame:Lerp(wanted, 1 - math.exp(-TURN_SPEED * deltaTime))
end

-- AutoRotate back to what the camera scripts would have it at: off when the
-- camera turns the character (first person, shift lock), on otherwise
function ThirdPersonAimController:releaseAutoRotate()
	local humanoid = self.heldAutoRotate
	self.heldAutoRotate = nil
	if humanoid and humanoid.Parent then
		humanoid.AutoRotate = UserGameSettings.RotationType ~= Enum.RotationType.CameraRelative
	end
end

function ThirdPersonAimController:update(deltaTime: number)
	local character = self.blaster.Parent
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")

	if not isThirdPerson() then
		-- First person: the camera scripts own AutoRotate there (FpsCamera turns
		-- it off and the character with the camera), so it is let go of without
		-- being written, and the reticle goes back to the middle
		self.heldAutoRotate = nil
		self.aimDirection = nil
		self.guiController:setPointer(nil, false)
		return
	end

	local mouse = if UserInputService.MouseEnabled then UserInputService:GetMouseLocation() else nil
	self.guiController:setPointer(mouse, isPointerOverButton())

	if humanoid then
		-- Off for as long as this is turning the character, or walking would
		-- turn it back to face the way it walks. Checked every frame: the camera
		-- scripts turn it back on whenever the rotation type changes.
		if humanoid.AutoRotate then
			humanoid.AutoRotate = false
		end
		self.heldAutoRotate = humanoid

		local range = self.blaster:GetAttribute(Constants.RANGE_ATTRIBUTE) or FACE_RANGE
		local target = self:getAimTarget(range)
		self:face(humanoid, target, deltaTime)

		-- Measured from the shoulder the arm swings about, so the gun lines up
		-- with what is aimed at even close up
		local from = armPivot(character) or shotStart()
		local toTarget = from and target - from
		self.aimDirection = if toTarget and toTarget.Magnitude > 0.1 then toTarget.Unit else nil
		aiming = self
	end
end

function ThirdPersonAimController:enable()
	if self.enabled then
		return
	end
	self.enabled = true
	wantShoulder(true)

	-- After the camera has moved this frame, so the mouse's ray is cast from
	-- where the picture is drawn from; alongside the view model
	RunService:BindToRenderStep(
		BIND_NAME,
		Enum.RenderPriority.Camera.Value + 2,
		Profiler.wrap("Blaster.ThirdPersonAim", function(deltaTime: number)
			self:update(deltaTime)
		end)
	)
end

function ThirdPersonAimController:disable()
	if not self.enabled then
		return
	end
	self.enabled = false
	-- Eased back off the shoulder (stepShoulder), unless another gun comes out
	wantShoulder(false)

	RunService:UnbindFromRenderStep(BIND_NAME)
	self:releaseAutoRotate()
	self.guiController:setPointer(nil, false)

	self.aimDirection = nil
	if aiming == self then
		aiming = nil
	end
end

function ThirdPersonAimController:destroy()
	self:disable()
end

return ThirdPersonAimController
