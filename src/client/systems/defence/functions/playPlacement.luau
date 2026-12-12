--!nonstrict

--[=[
	A defence or totem being put down: it drops into place and slams the ground.

	  1. Drop     it falls from above its spot, gathering speed
	  2. Landing  a white flash, a squash and a bounce back up to size, a ring
	              thrown out across the ground, debris kicked up -- and, for
	              whoever placed it, a jolt of the camera and the ground hit
	              (playLandSound)

	A totem lands gold and sparkling; everything else lands in dust.

	It finishes exactly where it was put. The model is only the appearance laid
	over the server's part, which never moves -- so nothing that collides, or
	that zombies aim at, is ever anywhere else.

	Thrown there (playThrow), it drops from where the throw leaves it: the top
	of its own drop, or higher when the throw's arc needs it.
]=]

local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")
local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")

local Spr = shared("Spr")
local isThirdPerson = shared("isThirdPerson")
local stableAim = shared("stableAim")
local upgradeEffects = shared("upgradeEffects")
-- The shake's layer of the camera offset, added to the rest of it
local cameraOffsets = shared("cameraOffsets")
local OFFSET_LAYER = "Placement"

-- How far above its spot it starts, as a share of its own height, and never
-- less than DROP_MIN studs so a flat trap still visibly falls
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

-- The camera jolt, for the player who placed it
local SHAKE_STRENGTH = 0.35
local SHAKE_TIME = 0.25

--[=[
	The landing's sound, a defence's or a totem's alike (the throw that gets it
	there has its swish: playThrow): the lobby's podium drop, one to one -- the same
	ground hit, at the same volume, one Sound made once and fetched ahead,
	played flat on this client (PlayLocalSound) SOUND_LEAD seconds before it
	touches down, so that what the speakers put out lands on the frame it hits
	rather than a beat after: playing a sound takes a moment to come out of
	them. Heard by the player who placed it, as the lobby's only ever plays for
	one's own. In the World group, so the SFX volume reaches it.

	One at a time (LAND_SOUND_GAP): a row put down from the barracks map lands
	all together, and a bang for every one of them at once was a din (the
	user, 12-08: "not allow the usage of multiple sound simultaneously while
	placing defences in the Barracks 2d grid UI ... all the sounds play at
	once almost"). A landing while the last bang still rings out lands
	without one of its own.
]=]
local LAND_SOUND = "rbxassetid://133478608941563"
local LAND_VOLUME = 0.33
local SOUND_LEAD = 0.06
-- The bang's own length, in seconds: no other starts until it has rung out
local LAND_SOUND_GAP = 0.57
-- When the last bang started (os.clock)
local landSoundAt = -math.huge

local landSound = Instance.new("Sound")
landSound.Name = "PlacementLand"
landSound.SoundId = LAND_SOUND
landSound.Volume = LAND_VOLUME
landSound.Parent = SoundService
task.spawn(function()
	ContentProvider:PreloadAsync({ landSound })
end)

local function playLandSound()
	local now = os.clock()
	if now - landSoundAt < LAND_SOUND_GAP then
		return
	end
	landSoundAt = now
	if not landSound.SoundGroup then
		landSound.SoundGroup = shared("SoundController"):GetGroup("World")
	end
	SoundService:PlayLocalSound(landSound)
end

--[=[
	First person, where the camera sits on the head and takes no notice of the
	humanoid's camera offset, the jolt is the view's pitch instead: a bump of
	VIEW_JOLT degrees ringing out at VIEW_JOLT_RATE a second over SHAKE_TIME.
	Laid on by what changed since last frame, after the camera scripts, so the
	mouse turns the view underneath as ever -- and told to the aim (stableAim),
	so the cell aimed at and the dot hold still through it.
]=]
local VIEW_JOLT = 1.2
local VIEW_JOLT_RATE = 9
local VIEW_JOLT_PRIORITY = Enum.RenderPriority.Camera.Value + 3
local joltCount = 0

local LocalPlayer = Players.LocalPlayer

-- Set on the model for as long as it is dropping and bouncing. Anything that
-- records where the model's parts rest -- a turret's rig -- waits for it to go,
-- or it would record a pose from mid-air.
local PLACING_ATTRIBUTE = "Placing"

-- A short shake of the local player's view, through their humanoid's camera
-- offset, which the default camera already follows
local function shakeCamera()
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local started = os.clock()
	local connection
	connection = RunService.RenderStepped:Connect(Profiler.wrap("Anim.Placement shake", function()
		local alpha = (os.clock() - started) / SHAKE_TIME
		if alpha >= 1 or not humanoid.Parent then
			cameraOffsets.set(OFFSET_LAYER, nil)
			connection:Disconnect()
			return
		end

		local strength = SHAKE_STRENGTH * (1 - alpha)
		local shake = Vector3.new(
			(math.random() * 2 - 1) * strength,
			(math.random() * 2 - 1) * strength,
			(math.random() * 2 - 1) * strength
		)
		cameraOffsets.set(OFFSET_LAYER, shake)
	end))

	-- And the first-person jolt, which the offset above never reaches
	joltCount += 1
	local bind = "PlacementJolt" .. joltCount
	local key = {}
	local applied = 0

	local function finish()
		RunService:UnbindFromRenderStep(bind)
		stableAim.tilt(key, nil)
		local camera = workspace.CurrentCamera
		if camera and applied ~= 0 then
			local pitch, yaw, roll = camera.CFrame:ToOrientation()
			camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.fromOrientation(math.clamp(pitch - applied, -1.4, 1.4), yaw, roll)
		end
		applied = 0
	end

	RunService:BindToRenderStep(bind, VIEW_JOLT_PRIORITY, Profiler.wrap("Anim.Placement jolt", function()
		local camera = workspace.CurrentCamera
		local s = os.clock() - started
		if not camera or s >= SHAKE_TIME then
			finish()
			return
		end

		-- Down with the slam, ringing out; nothing at all zoomed out
		local wanted = 0
		if not isThirdPerson() and camera.CameraType ~= Enum.CameraType.Scriptable then
			local fade = 1 - s / SHAKE_TIME
			wanted = -math.rad(VIEW_JOLT) * math.sin(2 * math.pi * VIEW_JOLT_RATE * s) * fade * fade
		end

		-- What it really lays on, after the clamp, so it can be taken off again
		local pitch, yaw, roll = camera.CFrame:ToOrientation()
		local looked = pitch - applied
		local now = math.clamp(looked + wanted, -1.4, 1.4)
		applied = now - looked
		camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.fromOrientation(now, yaw, roll)
		stableAim.tilt(key, applied)
	end))
end

export type Options = {
	-- Land in gold sparkle rather than dust
	totem: boolean?,
	-- Shake the camera: true for the player who placed it
	shake: boolean?,
	-- Placed by the local player: its landing is heard only then
	own: boolean?,
	-- Its landing not heard after all: set on the way down, once it turns out
	-- to be swapping out one of its kind, whose break is heard in its place
	-- (PlacedDefenceController)
	quiet: boolean?,
	-- How far above its spot it starts, in studs, when not its own height
	-- (dropHeight): where a throw left it
	height: number?,
	-- Told every time the model is moved, with where its pivot was put and
	-- how far through the fall it is (1 once landed), to lay any of its parts
	-- out again from there: a turret turning its barrel onto its first zombie
	-- on the way down (Projectile)
	pose: ((frame: CFrame, alpha: number) -> ())?,
}

local playPlacement = {}

-- How far above its spot a model `size` big starts its drop
function playPlacement.dropHeight(size: Vector3): number
	return math.max(size.Y * DROP_HEIGHT, DROP_MIN)
end

function playPlacement.play(model: Model, given: Options?)
	local options: Options = given or {}

	local home = model:GetPivot()
	local boxCFrame, size = model:GetBoundingBox()
	local floor = boxCFrame.Position - Vector3.new(0, size.Y / 2, 0)
	local fullScale = model:GetScale()

	local height = options.height or playPlacement.dropHeight(size)
	model:SetAttribute(PLACING_ATTRIBUTE, true)

	-- Moved, and its parts laid out again by whatever asked to (`pose`)
	local function moveTo(frame: CFrame, alpha: number)
		model:PivotTo(frame)
		if options.pose then
			local ok, problem = pcall(options.pose, frame, alpha)
			if not ok then
				warn("[playPlacement] pose:", problem)
			end
		end
	end

	moveTo(home + Vector3.new(0, height, 0), 0)

	local started = os.clock()
	local banged = false
	local connection
	connection = RunService.RenderStepped:Connect(Profiler.wrap("Anim.Placement drop", function()
		if not model.Parent then
			connection:Disconnect()
			model:SetAttribute(PLACING_ATTRIBUTE, nil)
			return
		end

		-- The bang (playLandSound), started just ahead of the touch-down
		-- (SOUND_LEAD) -- or on the landing frame itself, should one long frame
		-- step right over that -- for whoever placed it
		local elapsed = os.clock() - started
		if not banged and elapsed >= DROP_TIME - SOUND_LEAD then
			banged = true
			if options.own and not options.quiet then
				playLandSound()
			end
		end

		local alpha = math.clamp(elapsed / DROP_TIME, 0, 1)

		if alpha < 1 then
			-- Eased in: slow off the top, fastest as it hits
			moveTo(home + Vector3.new(0, height * (1 - alpha * alpha), 0), alpha)
			return
		end
		connection:Disconnect()

		-- Landed
		moveTo(home, 1)

		model:ScaleTo(fullScale * SQUASH)
		Spr.target(model, BOUNCE_DAMPING, BOUNCE_FREQUENCY, { Scale = fullScale })

		-- Settled: exactly its own size, where it was put, and free to be read
		Spr.completed(model, function()
			if model.Parent then
				model:ScaleTo(fullScale)
				moveTo(home, 1)
			end
			model:SetAttribute(PLACING_ATTRIBUTE, nil)
		end)

		local unglow = upgradeEffects.glow(model)
		task.delay(0.15, unglow)

		upgradeEffects.impact(floor, size, if options.totem then TOTEM_COLOR else DUST_COLOR)

		if options.shake then
			shakeCamera()
		end
	end))
end

return playPlacement
