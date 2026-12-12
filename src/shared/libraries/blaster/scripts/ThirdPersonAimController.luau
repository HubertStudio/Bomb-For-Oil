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
	- the camera stands over the right shoulder (SHOULDER_RIGHT): zoomed out,
	  the camera looks at the character, so the reticle in the middle of a
	  touch screen sat on its head (the user, 11-23: "cant we move the camera,
	  to the right or something, when i equip a gun?")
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
local cameraOffsets = shared("cameraOffsets")
local zoomCameraTo = shared("zoomCameraTo")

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

-- Over the shoulder, with a gun out zoomed out: how many studs the camera
-- stands to its own right of where it would, and up -- the character off the
-- middle of the screen, where the reticle is -- and how fast it eases there
-- and back (higher is quicker: at 12, most of the way in a fifth of a
-- second). Through the camera offset, which the camera scripts keep out of
-- walls, as its layer (cameraOffsets).
local SHOULDER_RIGHT = 2
local SHOULDER_UP = 0.5
local SHOULDER_EASE = 12
local SHOULDER_LAYER = "Shoulder"
local SHOULDER_BIND = "BlasterShoulder"

--[=[
	The camera in close with a gun in the hands (the user, 12-11: "zoom in the
	camera this close on third person when the player equips a gun, and unzoom
	when he equips other thing, or when he unequips the gun"): in to GUN_ZOOM
	studs as a gun comes into the hands in third person, and back out to the
	zoom it had as the gun leaves them -- put away, or another tool taken out.
	Not from first person, nor further in than the player already was: only
	ever closer. Through zoomCameraTo, which holds the zoom limits shut for
	ZOOM_HOLD seconds while the camera gets there. (Ported from the gameplay
	place, 12-11.)
]=]
local GUN_ZOOM = 5
local ZOOM_HOLD = 0.1
-- Taken out again this soon after going back out, the camera is still on its
-- way: the zoom to go back to is where that was headed, not where it has got to
local REDRAW_TIME = 0.5

-- The zoom to go back out to and the character it was taken in on, while a
-- gun took the camera in; whether a gun was in the hands last frame; and
-- where the camera last went back out to, and when
local gunZoom: { back: number, character: Model? }? = nil
local gunWasInHands = false
local zoomedOut: { distance: number, at: number }? = nil

-- A gun just came into the hands (true) or left them (false)
local function gunInHandsChanged(inHands: boolean)
	if inHands then
		gunZoom = nil
		if player.CameraMode == Enum.CameraMode.LockFirstPerson or not isThirdPerson() then
			return
		end
		local distance = (camera.CFrame.Position - camera.Focus.Position).Magnitude
		if zoomedOut and os.clock() - zoomedOut.at < REDRAW_TIME then
			distance = zoomedOut.distance
		end
		if distance <= GUN_ZOOM + 0.5 then
			return
		end
		gunZoom = { back = distance, character = player.Character }
		zoomCameraTo(GUN_ZOOM, ZOOM_HOLD)
		return
	end

	local zoom = gunZoom
	gunZoom = nil
	-- Not into a new life (it starts at its own zoom: RealismHelper), nor out
	-- of a first person the player scrolled into with the gun out -- but out
	-- of an aim down the sights let go as the gun went: on its way back out
	-- already, the zoom limits held shut past first person (zoomCameraTo)
	local goingOut = isThirdPerson() or player.CameraMinZoomDistance > 1.5
	if not zoom or zoom.character ~= player.Character or not goingOut then
		return
	end
	zoomedOut = { distance = zoomCameraTo(zoom.back, ZOOM_HOLD), at = os.clock() }
end

-- How far over the shoulder the camera is now (0 not at all, 1 all the way),
-- and whether it is being eased every frame
local shoulderBlend = 0
local shoulderBound = false
-- Whether the "Shoulder" layer is on the camera offset now
local shoulderOn = false

--[=[
	The step is bound from whichever script draws the gun -- each gun's own
	LocalScript -- and Roblox takes a script's render-step bindings with it
	when that script is destroyed: a gun destroyed while drawn (a new tier, the
	gun given anew) took the step at the shoulder's full shift and left
	`shoulderBound` up, so nothing bound it again and the camera stayed over
	the shoulder with no gun out (the user, 12-09, after the first fix: "the
	camera right shift third person is not yet solved"). So it is bound for good
	from a script that stays all session (start, from BlasterUiController), and
	till then one that has stopped running is taken for gone and bound anew.
]=]
local shoulderKept = false
-- When the step last ran (os.clock), and how long without a run before its
-- binding is taken for gone
local shoulderLastStep = -math.huge
local SHOULDER_GONE = 0.5

--[=[
	The aims drawn now, from enable to disable. The camera goes over the
	shoulder while the gun of one of them is in the local character's hands,
	looked at every frame rather than taken on the guns' word: a gun whose
	putting away broke off before its aim was let go of -- its unequip
	throwing on the way -- or that left the hands with nothing putting it
	away kept the camera over the shoulder with no gun out (the user, 12-09:
	"sometimes the 3rd person camera bugs it stays at the right shift as if
	i have the gun equipped, but i do not have the gun equiped anymore").
]=]
local drawnAims: { [any]: boolean } = {}

-- Whether `aim` is drawn with its gun in the local character's hands
local function inHands(aim: any): boolean
	local character = player.Character
	return aim.enabled == true and character ~= nil and aim.blaster.Parent == character
end

-- 1 while a drawn aim's gun is in the hands, 0 with none
local function shoulderWanted(): number
	for aim in drawnAims do
		if inHands(aim) then
			return 1
		end
	end
	return 0
end

--[=[
	The shoulder's shift, every frame while a gun in the hands wants it or it
	is easing back: along the camera's own right, whichever way the character
	faces -- turned to the mouse, it would swing the camera about with it --
	written as the offset in the root's space it is given in. None at all in
	first person, at once: the camera is the eyes there.
]=]
local function stepShoulder(deltaTime: number)
	shoulderLastStep = os.clock()
	-- A drawn aim whose gun was destroyed: its script went with it, so
	-- nothing of its own will ever let it go
	for aim in drawnAims do
		if aim.blaster.Parent == nil then
			aim:letGo()
		end
	end

	local wanted = shoulderWanted()
	-- In close while a gun is in the hands, back out as it leaves them
	if (wanted == 1) ~= gunWasInHands then
		gunWasInHands = wanted == 1
		gunInHandsChanged(gunWasInHands)
	end
	-- Nothing to ease: off the shoulder, with no gun in the hands wanting it
	if wanted == 0 and shoulderBlend <= 0 and not shoulderOn then
		if not shoulderKept then
			RunService:UnbindFromRenderStep(SHOULDER_BIND)
			shoulderBound = false
		end
		return
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not isThirdPerson() then
		shoulderBlend = 0
	else
		shoulderBlend += (wanted - shoulderBlend) * (1 - math.exp(-SHOULDER_EASE * deltaTime))
		if wanted == 0 and shoulderBlend < 0.01 then
			shoulderBlend = 0
		end
	end

	if shoulderBlend <= 0 or not root then
		cameraOffsets.set(SHOULDER_LAYER, nil)
		shoulderOn = false
		if wanted == 0 and not shoulderKept then
			RunService:UnbindFromRenderStep(SHOULDER_BIND)
			shoulderBound = false
		end
		return
	end
	local shift = camera.CFrame.RightVector * SHOULDER_RIGHT + Vector3.yAxis * SHOULDER_UP
	cameraOffsets.set(SHOULDER_LAYER, (root :: BasePart).CFrame:VectorToObjectSpace(shift) * shoulderBlend)
	shoulderOn = true
end

-- The shoulder eased every frame from now on (stepShoulder), till no gun in
-- the hands wants it and it is all the way back
local function bindShoulder()
	if shoulderKept then
		return
	end
	-- Gone with the script of a gun destroyed since (shoulderKept)
	if shoulderBound and os.clock() - shoulderLastStep > SHOULDER_GONE then
		RunService:UnbindFromRenderStep(SHOULDER_BIND)
		shoulderBound = false
	end
	if not shoulderBound then
		shoulderBound = true
		shoulderLastStep = os.clock()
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
	-- Only while its gun is in the hands: an aim never let go of went on
	-- turning the arms after a gun no longer there (drawnAims)
	if aiming and inHands(aiming) then
		return aiming.aimDirection
	end
	return nil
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
	-- Its gun out of the hands with the aim never let go of (drawnAims): what
	-- it holds let go of -- the walk's turning, the arms' aim -- rather than
	-- steering a character it is not in the hands of
	if not inHands(self) then
		self:releaseAutoRotate()
		self.aimDirection = nil
		if aiming == self then
			aiming = nil
		end
		return
	end
	-- In the hands: over the shoulder, whatever let that go
	bindShoulder()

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
	-- Still drawn from a putting away that broke off before letting it go
	-- (drawnAims): let go of first, then set up whole -- its every-frame step
	-- bound anew, which a gun put away since may have taken with its own, as
	-- every gun's goes by one name
	if self.enabled then
		self:disable()
	end
	-- Any other aim still drawn for a gun out of the hands let go of too: its
	-- step goes by this one's name, so putting this gun away would take both
	for aim in drawnAims do
		if not inHands(aim) then
			aim:disable()
		end
	end
	self.enabled = true
	drawnAims[self] = true
	bindShoulder()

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
	-- Eased back off the shoulder (stepShoulder), unless another gun in the
	-- hands still wants it
	drawnAims[self] = nil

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

--[=[
	Let go of an aim whose gun was destroyed while drawn: what it held given
	back, its every-frame step left alone -- gone with the gun's script -- unless
	no other gun is drawn, as every gun's goes by one name.
]=]
function ThirdPersonAimController:letGo()
	self.enabled = false
	drawnAims[self] = nil
	if next(drawnAims) == nil then
		RunService:UnbindFromRenderStep(BIND_NAME)
	end
	self:releaseAutoRotate()
	pcall(self.guiController.setPointer, self.guiController, nil, false)
	self.aimDirection = nil
	if aiming == self then
		aiming = nil
	end
end

--[=[
	The shoulder's step bound for good, from a script that stays all session
	(BlasterUiController's start), so no gun destroyed takes it (shoulderKept).
	Cheap while no gun is out: a look at the drawn aims, then back.
]=]
function ThirdPersonAimController.start()
	if shoulderKept then
		return
	end
	shoulderKept = true
	RunService:UnbindFromRenderStep(SHOULDER_BIND)
	shoulderBound = true
	shoulderLastStep = os.clock()
	RunService:BindToRenderStep(SHOULDER_BIND, Enum.RenderPriority.Camera.Value - 1, stepShoulder)
end

-- Its part in taking the gun out, for the debug profiler
ThirdPersonAimController.enable = Profiler.wrapInner("Blaster.Equip > third-person aim", ThirdPersonAimController.enable)

return ThirdPersonAimController
