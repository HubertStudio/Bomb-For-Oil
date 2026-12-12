--!nonstrict

--[=[
	The pieces every upgrade animation is made of, so they all look like one
	family: the white glow over something changing, the gold burst -- ring,
	column of light, sparks, flash and a label -- where it happens, and the
	lighter impact of something landing on the ground.

	Built from parts and Roblox's own sparkle texture, so there is no asset
	to upload or share.
]=]

local TweenService = game:GetService("TweenService")

local Spr = shared("Spr")

local upgradeEffects = {}

-- The white glow over a model as it changes
local GLOW_COLOR = Color3.fromRGB(255, 255, 255)
local GLOW_OUTLINE = Color3.fromRGB(255, 220, 120)
local GLOW_IN_TIME = 0.15
local GLOW_OUT_TIME = 0.7

-- The burst
local BURST_COLOR = Color3.fromRGB(255, 205, 80)
local RING_TIME = 0.55
local COLUMN_TIME = 0.45
local SPARKS = 45
local SPARK_TEXTURE = "rbxasset://textures/particles/sparkles_main.dds"
local LABEL_TIME = 1.3

local EFFECTS_FOLDER = "UpgradeEffects"

local function effectsFolder(): Folder
	local folder = workspace:FindFirstChild(EFFECTS_FOLDER)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = EFFECTS_FOLDER
		folder.Parent = workspace
	end
	return folder
end

-- A part that is only ever looked at: nothing collides with it, no ray finds it
local function effectPart(): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = BURST_COLOR
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

function upgradeEffects.tween(instance: Instance, time: number, properties, style: Enum.EasingStyle?, direction: Enum.EasingDirection?)
	local info = TweenInfo.new(time, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
	local t = TweenService:Create(instance, info, properties)
	t:Play()
	return t
end

--[=[
	A white glow over `model`, faded in. Returns a function that fades it out
	and removes it.

	`throughWalls` draws it over everything in front, so it can be seen from
	anywhere; otherwise only the parts of it in plain view glow.
]=]
function upgradeEffects.glow(model: Instance, throughWalls: boolean?): () -> ()
	local highlight = Instance.new("Highlight")
	highlight.Name = "UpgradeGlow"
	highlight.FillColor = GLOW_COLOR
	highlight.OutlineColor = GLOW_OUTLINE
	highlight.FillTransparency = 1
	highlight.OutlineTransparency = 1
	highlight.DepthMode = if throughWalls
		then Enum.HighlightDepthMode.AlwaysOnTop
		else Enum.HighlightDepthMode.Occluded
	highlight.Adornee = model
	highlight.Parent = model

	upgradeEffects.tween(highlight, GLOW_IN_TIME, { FillTransparency = 0.25, OutlineTransparency = 0 })

	return function()
		if not highlight.Parent then
			return
		end
		upgradeEffects.tween(highlight, GLOW_OUT_TIME, { FillTransparency = 1, OutlineTransparency = 1 }).Completed:Connect(function()
			highlight:Destroy()
		end)
	end
end

--[=[
	The burst: ring, column, sparks, flash, and `text` rising off it.
	`center` is the middle of what it bursts from, `size` its extents.
]=]
function upgradeEffects.burst(center: Vector3, size: Vector3, text: string)
	local folder = effectsFolder()
	local footprint = math.max(size.X, size.Z)
	local floor = center - Vector3.new(0, size.Y / 2, 0)

	-- Shockwave: a flat ring across the ground, thrown out past the model's
	-- footprint as it fades
	local ring = effectPart()
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.15, footprint * 0.4, footprint * 0.4)
	ring.CFrame = CFrame.new(floor + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Transparency = 0.1
	ring.Parent = folder
	upgradeEffects.tween(ring, RING_TIME, {
		Size = Vector3.new(0.15, footprint * 2.4, footprint * 2.4),
		Transparency = 1,
	}, Enum.EasingStyle.Quint)

	-- Column of light up through where it stood, thinning to nothing
	local column = effectPart()
	column.Shape = Enum.PartType.Cylinder
	local height = size.Y * 2.5
	column.Size = Vector3.new(height, footprint * 0.7, footprint * 0.7)
	column.CFrame = CFrame.new(floor + Vector3.new(0, height / 2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	column.Transparency = 0.35
	column.Parent = folder
	upgradeEffects.tween(column, COLUMN_TIME, {
		Size = Vector3.new(height * 1.2, 0.05, 0.05),
		Transparency = 1,
	}, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

	-- Sparks and the flash, from an invisible part in the middle
	local emitterPart = effectPart()
	emitterPart.Size = Vector3.new(0.1, 0.1, 0.1)
	emitterPart.Transparency = 1
	emitterPart.Position = center
	emitterPart.Parent = folder

	local sparks = Instance.new("ParticleEmitter")
	sparks.Texture = SPARK_TEXTURE
	sparks.Color = ColorSequence.new(Color3.fromRGB(255, 245, 200), BURST_COLOR)
	sparks.LightEmission = 1
	sparks.LightInfluence = 0
	sparks.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, footprint * 0.12),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparks.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.7, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	sparks.Lifetime = NumberRange.new(0.6, 1.1)
	sparks.Speed = NumberRange.new(footprint * 2.5, footprint * 5)
	sparks.SpreadAngle = Vector2.new(180, 180)
	sparks.Acceleration = Vector3.new(0, -footprint * 6, 0)
	sparks.Drag = 3
	sparks.RotSpeed = NumberRange.new(-180, 180)
	sparks.Enabled = false
	sparks.Parent = emitterPart
	sparks:Emit(SPARKS)

	local light = Instance.new("PointLight")
	light.Color = BURST_COLOR
	light.Range = footprint * 3
	light.Brightness = 6
	light.Parent = emitterPart
	upgradeEffects.tween(light, 0.6, { Brightness = 0 })

	-- The label, popping in over where it stood and floating away
	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromScale(footprint * 1.6, footprint * 0.55)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, size.Y / 2 + footprint * 0.3, 0)
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.Adornee = emitterPart
	billboard.Parent = emitterPart

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	-- The lobby's numbers: Builder Sans ExtraBold
	label.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 225, 110)
	label.TextStrokeTransparency = 0
	label.TextStrokeColor3 = Color3.fromRGB(90, 50, 0)
	label.Text = text
	label.Parent = billboard

	local pop = Instance.new("UIScale")
	pop.Scale = 0.2
	pop.Parent = label
	Spr.target(pop, 0.45, 3.5, { Scale = 1 })

	upgradeEffects.tween(billboard, LABEL_TIME, {
		StudsOffsetWorldSpace = billboard.StudsOffsetWorldSpace + Vector3.new(0, footprint * 0.8, 0),
	}, Enum.EasingStyle.Sine)
	task.delay(LABEL_TIME * 0.55, function()
		upgradeEffects.tween(label, LABEL_TIME * 0.45, { TextTransparency = 1, TextStrokeTransparency = 1 })
	end)

	task.delay(math.max(RING_TIME, LABEL_TIME, 1.2) + 0.1, function()
		ring:Destroy()
		column:Destroy()
		emitterPart:Destroy()
	end)
end

--[=[
	Something landing: a ring thrown out across the ground, debris kicked up
	from under it, and a flash. The burst's quieter cousin -- no column, no
	label -- for a thing arriving rather than levelling up.

	`floor` is the point on the ground under the middle of it, `size` its
	extents, `color` the ring and the debris.
]=]
function upgradeEffects.impact(floor: Vector3, size: Vector3, color: Color3)
	local folder = effectsFolder()
	local footprint = math.max(size.X, size.Z, 1)

	local ring = effectPart()
	ring.Shape = Enum.PartType.Cylinder
	ring.Color = color
	ring.Size = Vector3.new(0.12, footprint * 0.8, footprint * 0.8)
	ring.CFrame = CFrame.new(floor + Vector3.new(0, 0.1, 0)) * CFrame.Angles(0, 0, math.rad(90))
	ring.Transparency = 0.25
	ring.Parent = folder
	upgradeEffects.tween(ring, 0.45, {
		Size = Vector3.new(0.12, footprint * 2.2, footprint * 2.2),
		Transparency = 1,
	}, Enum.EasingStyle.Quint)

	local emitterPart = effectPart()
	emitterPart.Size = Vector3.new(0.1, 0.1, 0.1)
	emitterPart.Transparency = 1
	emitterPart.Position = floor + Vector3.new(0, 0.3, 0)
	emitterPart.Parent = folder

	-- Kicked out low and sideways, then falling: dust and grit, not fireworks
	local debris = Instance.new("ParticleEmitter")
	debris.Texture = SPARK_TEXTURE
	debris.Color = ColorSequence.new(color)
	debris.LightEmission = 0.4
	debris.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, footprint * 0.1),
		NumberSequenceKeypoint.new(1, 0),
	})
	debris.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	debris.Lifetime = NumberRange.new(0.4, 0.8)
	debris.Speed = NumberRange.new(footprint * 2, footprint * 4)
	debris.SpreadAngle = Vector2.new(80, 80)
	debris.EmissionDirection = Enum.NormalId.Top
	debris.Acceleration = Vector3.new(0, -footprint * 8, 0)
	debris.Drag = 2
	debris.Enabled = false
	debris.Parent = emitterPart
	debris:Emit(30)

	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = footprint * 2.5
	light.Brightness = 3
	light.Parent = emitterPart
	upgradeEffects.tween(light, 0.4, { Brightness = 0 })

	task.delay(1, function()
		ring:Destroy()
		emitterPart:Destroy()
	end)
end

return upgradeEffects
