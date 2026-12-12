--!nonstrict

--[=[
	Fades the defences between you and what you are aiming at, while you hold a
	gun -- client side only.

	Shots already pass through defences (the placed-defence folder is excluded
	from the blaster's raycast), but you still could not see the zombies behind
	them. Now every defence along your line of aim turns see-through, and goes
	back to exactly how it was the moment it leaves that line, or the gun is put
	away.

	Done with LocalTransparencyModifier rather than Transparency: it is a layer
	on top of each part's own transparency that only this client sees. The
	parts' real values are never touched, so setting the layer back to 0 is the
	whole of restoring them, whatever they were authored at.
]=]

local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")

local Constants = shared("Constants")
local Spr = shared("Spr")
local PlacedDefenceController = shared("PlacedDefenceController")

local LocalPlayer = Players.LocalPlayer

-- How see-through a defence in your line of aim becomes, 0 to 1. Applied as a
-- layer over each part's own transparency, so an opaque part shows at this.
local SEE_THROUGH = 0.7

-- The fade in and out is sprung rather than snapped. Critically damped, so it
-- eases onto the value without overshooting -- a defence flickering past fully
-- clear and back reads as a glitch.
local FADE_DAMPING = 1
local FADE_FREQUENCY = 4

-- How often the line of aim is re-checked, in seconds. Fast enough that a
-- defence clears the moment you sweep past it; slow enough to cost nothing.
local CHECK_INTERVAL = 0.1

-- How far along the line of aim to look for defences, in studs
local AIM_DISTANCE = 300

-- Most defences one line of aim may pass through. Each is another short cast.
local MAX_DEFENCES = 8

-- Where the server keeps placed defences, and the tag on their parts
local PLACED_FOLDER_NAME = "PlacedDefences"
local PLACED_TAG = "PlacedDefence"

local DefenceSeeThroughController = {
	-- [visual model] = true, for the defences faded right now
	_faded = {},
}

-- Whether the local character is holding a blaster: a tool carrying the
-- blaster's view model attribute
local function holdingGun(): boolean
	local character = LocalPlayer.Character
	if not character then
		return false
	end

	local tool = character:FindFirstChildOfClass("Tool")
	return tool ~= nil and tool:GetAttribute(Constants.VIEW_MODEL_ATTRIBUTE) ~= nil
end

--[=[
	One spring per defence, not one per part. A part each meant as many springs
	as the model had parts, and they did not stay in step -- a part whose spring
	was still settling from an earlier fade set off from somewhere else, so the
	model came back piecemeal. Here a single NumberValue is sprung, and every
	part of the model takes its value each time it moves, so all of them are
	always exactly as see-through as each other.

	[visual model] = { value, parts, target, changed, destroying }
]=]
local faders = {}

local function dropFader(model: Model)
	local fader = faders[model]
	if not fader then
		return
	end
	faders[model] = nil

	Spr.stop(fader.value)
	fader.changed:Disconnect()
	fader.destroying:Disconnect()
	fader.value:Destroy()
end

local function getFader(model: Model)
	local fader = faders[model]
	if fader then
		return fader
	end

	local parts = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
		end
	end

	local value = Instance.new("NumberValue")
	value.Value = 0

	fader = {
		value = value,
		parts = parts,
		target = 0,
	}

	-- Every part follows the one value, together
	fader.changed = value.Changed:Connect(function(amount)
		for _, part in parts do
			part.LocalTransparencyModifier = amount
		end
	end)

	-- A defence removed mid-fade takes its spring with it
	fader.destroying = model.Destroying:Connect(function()
		dropFader(model)
	end)

	faders[model] = fader
	return fader
end

-- Takes `model` to `amount` of see-through, every part as one. Going
-- see-through is sprung; going back to solid (0) is instant -- the defence
-- snaps back the moment it leaves the line of aim, with nothing left
-- animating.
local function setLayer(model: Model, amount: number)
	if amount <= 0 then
		local fader = faders[model]
		local parts = if fader then fader.parts else nil

		dropFader(model)

		if not parts then
			parts = {}
			for _, descendant in model:GetDescendants() do
				if descendant:IsA("BasePart") then
					table.insert(parts, descendant)
				end
			end
		end

		for _, part in parts do
			part.LocalTransparencyModifier = 0
		end
		return
	end

	local fader = getFader(model)
	fader.target = amount
	Spr.target(fader.value, FADE_DAMPING, FADE_FREQUENCY, { Value = amount })
end

--[=[
	Every placed defence along the line of aim, nearest first, as their visual
	models.

	The cast only looks inside the placed-defence folder, where the server's
	parts are the only things a ray can hit -- the visuals there have CanQuery
	off. Each hit starts the next cast just past it, so defences standing one
	behind another are all found, not just the first.
]=]
local function defencesInLineOfAim(folder: Instance): { [Model]: boolean }
	local found = {}

	local camera = workspace.CurrentCamera
	if not camera then
		return found
	end

	-- Along the aim: the mouse, or on a touch screen (no mouse, only where the
	-- last finger was) the middle, where the crosshair stands there
	local mouse = if UserInputService.MouseEnabled then UserInputService:GetMouseLocation() else camera.ViewportSize / 2
	local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
	local direction = ray.Direction.Unit

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { folder }

	-- A ray never hits a part it starts inside, so a defence the camera is
	-- standing in -- inside its bounding box -- is never found by the casts
	-- below. Those are whatever has the camera within its bounds.
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Include
	overlap.FilterDescendantsInstances = { folder }
	for _, part in workspace:GetPartBoundsInRadius(ray.Origin, 0.1, overlap) do
		if CollectionService:HasTag(part, PLACED_TAG) then
			local model = PlacedDefenceController:GetModel(part)
			if model then
				found[model] = true
			end
		end
	end

	local origin = ray.Origin
	local travelled = 0

	for _ = 1, MAX_DEFENCES do
		local hit = workspace:Raycast(origin, direction * (AIM_DISTANCE - travelled), params)
		if not hit then
			break
		end

		-- The hit is the server's part; its visual is what the player sees
		local part = hit.Instance
		if CollectionService:HasTag(part, PLACED_TAG) then
			local model = PlacedDefenceController:GetModel(part)
			if model then
				found[model] = true
			end
		end

		-- On past the far side of this one, for anything standing behind it
		local step = (hit.Position - origin).Magnitude + 0.05
		travelled += step
		if travelled >= AIM_DISTANCE then
			break
		end
		origin = hit.Position + direction * 0.05
	end

	return found
end

function DefenceSeeThroughController:_update()
	local folder = workspace:FindFirstChild(PLACED_FOLDER_NAME)
	local inLine = if folder and holdingGun() then defencesInLineOfAim(folder) else {}

	-- Back to normal: anything faded that has left the line of aim
	for model in self._faded do
		if not inLine[model] then
			if model.Parent then
				setLayer(model, 0)
			end
			self._faded[model] = nil
		end
	end

	-- See-through: anything newly in the line of aim
	for model in inLine do
		if not self._faded[model] then
			setLayer(model, SEE_THROUGH)
			self._faded[model] = true
		end
	end
end

function DefenceSeeThroughController:onInit() end

function DefenceSeeThroughController:onStart()
	local elapsed = 0
	RunService.Heartbeat:Connect(Profiler.wrap("Defence.SeeThrough", function(dt)
		elapsed += dt
		if elapsed < CHECK_INTERVAL then
			return
		end
		elapsed = 0

		self:_update()
	end))
end

return DefenceSeeThroughController
