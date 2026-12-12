--!nonstrict

--[=[
	The ground jolting under something heavy coming down -- the boss's
	footfalls: a short shake of the local player's view that rings out, harder
	the nearer it lands.

	  stompShake.play(position, strength)

	Felt in full within NEAR studs, not at all past FAR, and building up in
	between -- squared, so most of it comes over the last stretch as it closes
	in. `strength`, 0 to 1, scales it on top.

	Third person it is the humanoid's camera offset, which the default camera
	follows: a bounce, mostly up and down. First person, where the camera sits
	on the head and takes no notice of the offset, it is the view's pitch
	instead -- laid on after the camera scripts by what changed since last
	frame, so the mouse turns the view underneath as ever, and told to the aim
	(stableAim) so the dot holds still through it. The same two ways as
	playPlacement's jolt.

	Shakes that overlap add up, never past what one at point blank would be.
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Profiler = shared("Profiler")
local isThirdPerson = shared("isThirdPerson")
local stableAim = shared("stableAim")
-- Its layer of the camera offset, added to the rest of it -- a gun's
-- over-the-shoulder shift kept through the shake
local cameraOffsets = shared("cameraOffsets")
local OFFSET_LAYER = "Stomp"

-- How far off it is felt, in studs from the camera's focus: in full within
-- NEAR, not at all past FAR
local NEAR = 25
local FAR = 150

-- One shake: how long it takes to ring out, and how many times a second
local DURATION = 0.4
local RATE = 10

-- At full strength, point blank: studs the third-person camera bounces up and
-- down and sways to the side, and degrees the first-person view dips
local BOUNCE = 0.3
local SWAY = 0.1
local VIEW_DIP = 0.8

-- Weaker than this once the distance is taken off, and it is not worth a frame
local MIN_AMOUNT = 0.02

local BIND = "StompShake"
local PRIORITY = Enum.RenderPriority.Camera.Value + 3

local LocalPlayer = Players.LocalPlayer

-- The shakes running: { started, amount, phase }
local shakes = {}
local bound = false

-- Radians of pitch laid on the view last frame, to be taken off again
local applied = 0
-- The humanoid whose camera offset it has set, to put back to zero after
local offsetOn: Humanoid? = nil
-- Its key with stableAim
local aimKey = {}

local function step()
	local now = os.clock()

	-- Every running shake summed: up and down, and to the side, as shares of
	-- one at point blank
	local bounce, sway = 0, 0
	for index = #shakes, 1, -1 do
		local shake = shakes[index]
		local s = now - shake.started
		if s >= DURATION then
			table.remove(shakes, index)
			continue
		end

		local fade = 1 - s / DURATION
		fade *= fade
		bounce += shake.amount * fade * math.sin(2 * math.pi * RATE * s)
		sway += shake.amount * fade * math.sin(2 * math.pi * RATE * 0.6 * s + shake.phase)
	end
	bounce = math.clamp(bounce, -1, 1)
	sway = math.clamp(sway, -1, 1)

	local camera = workspace.CurrentCamera
	local thirdPerson = isThirdPerson()

	-- Third person: the camera offset, down with the footfall first
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if offsetOn and offsetOn ~= humanoid then
		cameraOffsets.set(OFFSET_LAYER, nil)
		offsetOn = nil
	end
	if humanoid and thirdPerson and #shakes > 0 then
		cameraOffsets.set(OFFSET_LAYER, Vector3.new(SWAY * sway, -BOUNCE * bounce, 0))
		offsetOn = humanoid
	elseif offsetOn then
		cameraOffsets.set(OFFSET_LAYER, nil)
		offsetOn = nil
	end

	-- First person: the pitch, dipping with the footfall first. Nothing on a
	-- scripted camera, which sets its own every frame.
	if not camera or camera.CameraType == Enum.CameraType.Scriptable then
		applied = 0
	else
		local wanted = if thirdPerson then 0 else -math.rad(VIEW_DIP) * bounce
		if wanted ~= 0 or applied ~= 0 then
			-- What it really lays on, after the clamp, so it can be taken off again
			local pitch, yaw, roll = camera.CFrame:ToOrientation()
			local looked = pitch - applied
			local dipped = math.clamp(looked + wanted, -1.4, 1.4)
			applied = dipped - looked
			camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.fromOrientation(dipped, yaw, roll)
		end
	end

	-- All rung out: nothing left on the view, and off until the next
	if #shakes == 0 then
		applied = 0
		bound = false
		RunService:UnbindFromRenderStep(BIND)
	end
	stableAim.tilt(aimKey, applied)
end

local stepProfiled = Profiler.wrap("NPC.Stomp shake", step)

local stompShake = {}

--[=[
	Something heavy came down at `position`: the view shakes as hard as it is
	felt from where the player is, times `strength` (0 to 1, 1 when nil).
]=]
function stompShake.play(position: Vector3, strength: number?)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	local distance = (camera.Focus.Position - position).Magnitude
	local near = math.clamp((FAR - distance) / (FAR - NEAR), 0, 1)
	local amount = near * near * math.clamp(strength or 1, 0, 1)
	if amount < MIN_AMOUNT then
		return
	end

	table.insert(shakes, {
		started = os.clock(),
		amount = amount,
		-- Each sways its own way
		phase = math.random() * 2 * math.pi,
	})

	if not bound then
		bound = true
		RunService:BindToRenderStep(BIND, PRIORITY, stepProfiled)
	end
end

return stompShake
