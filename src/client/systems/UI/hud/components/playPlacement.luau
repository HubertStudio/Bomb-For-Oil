--!nonstrict

--[=[
	A totem being put down on the shop's podium: the gameplay place's placement
	animation (its playPlacement), the one where it falls from above.

	  1. Drop     it falls from above its spot, gathering speed
	  2. Landing  a white flash, a squash and a bounce back up to size, a ring
	              thrown out across the podium and debris kicked up

	A totem lands gold and sparkling; anything else lands in dust.

	Unlike the gameplay place's, its spot is asked for afresh every frame
	(`home`), since the podium it lands on may be turning. And its camera
	shake is the shop's: the camera there is fixed in place by script, which a
	character's camera offset -- what the gameplay place shakes -- never
	reaches, so the landing shakes the camera itself.
]=]

local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local ContentProvider = game:GetService("ContentProvider")

local Spr = shared("Spr")
local upgradeEffects = shared("upgradeEffects")

-- How far above its spot it starts, as a share of its own height, and never
-- less than DROP_MIN studs so a flat model still visibly falls
local DROP_HEIGHT = 3
local DROP_MIN = 6
local DROP_TIME = 0.37

-- The landing squash: how small it goes on impact, and the spring that bounces
-- it back. Underdamped, so it overshoots its size and settles.
local SQUASH = 0.85
local BOUNCE_DAMPING = 0.35
local BOUNCE_FREQUENCY = 4

local DUST_COLOR = Color3.fromRGB(225, 205, 170)
local TOTEM_COLOR = Color3.fromRGB(255, 205, 80)

-- The gameplay place's "DefenceLand" (its SoundCatalog), played as it is: the
-- lobby's SoundController has no catalog to find it by
local LAND_SOUND = "rbxassetid://133478608941563"
local LAND_VOLUME = 0.33
-- Seconds before it touches down that the bang is started, so that what the
-- speakers put out lands on the frame it hits rather than a beat after:
-- playing a sound takes a moment to come out of them
local SOUND_LEAD = 0.06

-- The landing's camera shake, the same feel as the boss's footsteps in the
-- gameplay place (stompShake) up close: a dip down that rings out at
-- SHAKE_RATE a second over SHAKE_TIME, fading as its square, at most
-- SHAKE_BOUNCE studs and SHAKE_PITCH degrees
local SHAKE_TIME = 0.4
local SHAKE_RATE = 10
local SHAKE_BOUNCE = 0.27
local SHAKE_PITCH = 0.7
local SHAKE_PRIORITY = Enum.RenderPriority.Camera.Value + 3
local shakes = 0

-- Set on the model from the moment it starts falling until it has settled:
-- whatever else moves the model leaves it alone meanwhile
local PLACING_ATTRIBUTE = "Placing"

export type Options = {
	-- Land in gold sparkle rather than dust
	totem: boolean?,
	-- Shake the camera as it lands
	shake: boolean?,
	-- Told the moment it hits the ground
	landed: (() -> ())?,
}

local playPlacement = {}

-- The bang, made once and loaded ahead: a sound made on the spot is fetched
-- only when it is first played, and the first landing was heard late for it
local landSound = Instance.new("Sound")
landSound.Name = "PodiumLand"
landSound.SoundId = LAND_SOUND
landSound.Volume = LAND_VOLUME
landSound.Parent = SoundService
task.spawn(function()
	ContentProvider:PreloadAsync({ landSound })
end)

local function playLandSound()
	SoundService:PlayLocalSound(landSound)
end

--[=[
	Shakes the camera for the landing. Only a camera held in place by script
	(Scriptable): laid on by what changed since the frame before, it is taken
	off again every frame, which a camera Roblox moves itself would not
	survive -- so if the camera goes back to the player meanwhile, the shake
	simply stops there.
]=]
local function shakeCamera()
	local camera = workspace.CurrentCamera
	if not camera or camera.CameraType ~= Enum.CameraType.Scriptable then
		return
	end

	shakes += 1
	local bind = "PodiumLandShake" .. shakes
	local started = os.clock()
	local applied = CFrame.identity

	RunService:BindToRenderStep(bind, SHAKE_PRIORITY, function()
		local s = os.clock() - started
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			RunService:UnbindFromRenderStep(bind)
			return
		end
		-- Last frame's shake off again
		camera.CFrame = camera.CFrame * applied:Inverse()
		applied = CFrame.identity
		if s >= SHAKE_TIME then
			RunService:UnbindFromRenderStep(bind)
			return
		end

		-- Down with the slam first, ringing out
		local fade = 1 - s / SHAKE_TIME
		local wave = -math.sin(2 * math.pi * SHAKE_RATE * s) * fade * fade
		applied = CFrame.new(0, SHAKE_BOUNCE * wave, 0) * CFrame.Angles(math.rad(SHAKE_PITCH) * wave, 0, 0)
		camera.CFrame = camera.CFrame * applied
	end)
end

--[=[
	Drops `model` onto `home()`, where it is to stand, and settles it there.
	The model is placed at its spot already, at its full size.
]=]
function playPlacement.play(model: Model, home: () -> CFrame, given: Options?)
	local options: Options = given or {}

	local _, size = model:GetBoundingBox()
	local fullScale = model:GetScale()
	local height = math.max(size.Y * DROP_HEIGHT, DROP_MIN)
	model:SetAttribute(PLACING_ATTRIBUTE, true)

	-- The point on the podium under the middle of the model, wherever it has
	-- turned to
	local function floor(): Vector3
		local boxCFrame, box = model:GetBoundingBox()
		return boxCFrame.Position - Vector3.new(0, box.Y / 2, 0)
	end

	model:PivotTo(home() + Vector3.new(0, height, 0))

	local started = os.clock()
	local landed = false
	local banged = false
	local connection
	connection = RunService.RenderStepped:Connect(function()
		if not model.Parent then
			connection:Disconnect()
			return
		end

		-- The bang, started just ahead of the touch-down (SOUND_LEAD)
		if not banged and os.clock() - started >= DROP_TIME - SOUND_LEAD then
			banged = true
			playLandSound()
		end

		local alpha = math.clamp((os.clock() - started) / DROP_TIME, 0, 1)
		if alpha < 1 then
			-- Eased in: slow off the top, fastest as it hits
			model:PivotTo(home() + Vector3.new(0, height * (1 - alpha * alpha), 0))
			return
		end

		-- On its spot, bouncing back up to size, following the podium round
		model:PivotTo(home())
		if landed then
			return
		end
		landed = true

		model:ScaleTo(fullScale * SQUASH)
		Spr.target(model, BOUNCE_DAMPING, BOUNCE_FREQUENCY, { Scale = fullScale })

		-- Settled: exactly its own size, where it was put
		Spr.completed(model, function()
			connection:Disconnect()
			if model.Parent then
				model:ScaleTo(fullScale)
				model:PivotTo(home())
			end
			model:SetAttribute(PLACING_ATTRIBUTE, nil)
		end)

		local unglow = upgradeEffects.glow(model)
		task.delay(0.15, unglow)

		upgradeEffects.impact(floor(), size, if options.totem then TOTEM_COLOR else DUST_COLOR)

		if options.shake then
			shakeCamera()
		end
		if options.landed then
			task.spawn(options.landed)
		end
	end)
end

-- Whether `model` is still falling or bouncing: moved by play, not by anyone else
function playPlacement.isPlacing(model: Model): boolean
	return model:GetAttribute(PLACING_ATTRIBUTE) == true
end

return playPlacement
