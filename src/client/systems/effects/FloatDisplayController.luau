--!nonstrict

--[=[
	Makes the lobby's showcase items float: every model tagged FloatDisplay (the
	bomb over the BOMBS stand, the totem over the TOTEMS stand) bobs gently up
	and down above its pedestal. A model with a SpinSpeed attribute (degrees a
	second; the bomb has one) also turns slowly round its upright centre line.

	Cheap on purpose:
	  - played on each client, so it costs the server and the network nothing;
	  - one Heartbeat loop for all of them, running only while one is loaded;
	  - each model's parts moved in one workspace:BulkMoveTo call, the fastest
	    way to move anchored parts;
	  - a model further than MAX_DISTANCE from the camera is left where it is.

	Where each part rests is read once, as the model streams in; the float is
	an offset from that, so it never drifts. Unanchored parts welded to the
	model (the totem's flame) follow along on their own.

	To float another item: tag its model FloatDisplay, and set its
	ModelStreamingMode to Atomic so it streams in whole.
]=]

local Observers = shared("Observers")
local RunService = shared("RunService")

local TAG = "FloatDisplay"

-- How far up and down it goes from where it was placed, in studs
local HEIGHT = 0.6
-- Seconds for one full trip up and back down
local PERIOD = 3
-- Further than this from the camera, in studs, it stops moving
local MAX_DISTANCE = 200

local FloatDisplayController = {}

-- Every floating model loaded right now, by model: its anchored parts, where
-- each rests (seen from the model's centre), the CFrames to move them to
-- (reused every frame), its centre, how fast it spins (radians a second, 0 for
-- none), and where it starts in the float, so two items never bob in step
local floating = {}
local connection = nil

local function moveAll(item, height: number, angle: number)
	local place = CFrame.new(item.center + Vector3.new(0, height, 0)) * CFrame.Angles(0, angle, 0)
	for i, rest in item.rests do
		item.targets[i] = place * rest
	end
	workspace:BulkMoveTo(item.parts, item.targets, Enum.BulkMoveMode.FireCFrameChanged)
end

local function step()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local cameraPosition = camera.CFrame.Position
	local now = os.clock()
	local turn = now / PERIOD

	for _, item in floating do
		if (item.center - cameraPosition).Magnitude <= MAX_DISTANCE then
			moveAll(item, HEIGHT * math.sin((turn + item.phase) * 2 * math.pi), (now * item.spin) % (2 * math.pi))
		end
	end
end

function FloatDisplayController:onInit() end

function FloatDisplayController:onStart()
	Observers.observeTag(TAG, function(model)
		if not model:IsA("Model") then
			return
		end

		-- The middle of its parts, not its pivot: these models have no
		-- PrimaryPart, so the pivot can sit anywhere
		local box = model:GetBoundingBox()
		local item = {
			parts = {},
			rests = {},
			targets = {},
			center = box.Position,
			spin = math.rad(model:GetAttribute("SpinSpeed") or 0),
			phase = math.random(),
		}
		local fromCenter = CFrame.new(item.center):Inverse()
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") and part.Anchored then
				table.insert(item.parts, part)
				table.insert(item.rests, fromCenter * part.CFrame)
			end
		end
		if #item.parts == 0 then
			return
		end

		floating[model] = item
		if not connection then
			connection = RunService.Heartbeat:Connect(step)
		end

		return function()
			floating[model] = nil
			-- Still in the world (only its tag was taken off): put it back down
			if model.Parent then
				moveAll(item, 0, 0)
			end
			if not next(floating) and connection then
				connection:Disconnect()
				connection = nil
			end
		end
	end, { workspace })
end

return FloatDisplayController
