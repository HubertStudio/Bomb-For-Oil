--!nonstrict

--[=[
	The world while the barracks' defence map is up (BarracksViewController):
	everything but the grid and the defences on it goes see-through (GHOST);
	players, zombies and anything else with a Humanoid go out of sight
	altogether, names and all; the first-person view models with them. Under
	it all, the upgrade tree's dark backdrop: a plane in its colour below the
	map, so what shows through the see-through map is the tree's background.
	The haze (Atmosphere) and the depth of field, which would blur a camera
	that far up, are turned down while it is up.

	All on this client only -- LocalTransparencyModifier, a layer over each
	part's own transparency -- and put back exactly as it was.

	  local world = BarracksViewWorld.new(keep, under)
	  world:enter()            faded in over the camera's flight up
	  world:leave(onDone?)     back as it was, over the flight down
	  world:destroy()          back at once

	`keep`: instances left as they are, everything in them included (the
	placed defences, the map's own parts). `under`: the point the backdrop
	is centred under, the board's middle.
]=]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local BarracksViewWorld = {}
BarracksViewWorld.__index = BarracksViewWorld

-- How see-through the rest of the map goes (the user, 11-18: "some high
-- transparency"), and what is hidden altogether
local GHOST = 0.88
local HIDDEN = 1

-- Folders whose contents are never shown on the map: the zombies the client
-- draws (NPCSystem), and the first-person view models
local HIDDEN_FOLDERS = { "Zombies", "ViewModels" }
-- Folders whose contents are always left as they are: the placed defences'
-- parts and the models drawn over them (BarracksService, PlacedDefenceController),
-- even if the folder only arrives while the map is up
local KEPT_FOLDERS = { "PlacedDefences" }

-- Faded in a few steps rather than every part every frame: a share of the way
-- each step, a step every STEP_GAP seconds
local STEPS_IN = { 0.3, 0.6, 0.85, 1 }
local STEPS_OUT = { 0.7, 0.4, 0.15, 0 }
local STEP_GAP = 0.16

-- The plane under the map, in the upgrade tree's backdrop colour (treeSkin)
local BACKDROP = Color3.fromRGB(20, 11, 6)
local BACKDROP_SIZE = 6000
local BACKDROP_DROP = 40 -- studs under the board
local BACKDROP_FADE = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- The haze, thinned to this while the map is up
local HAZE_DENSITY = 0
local HAZE_FADE = TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)

local function hasHumanoid(model: Instance): boolean
	return model:FindFirstChildOfClass("Humanoid") ~= nil
end

-- The layer over a part's, a decal's or a texture's own transparency
local function setModifier(instance: Instance, value: number)
	local item: any = instance
	item.LocalTransparencyModifier = value
end

function BarracksViewWorld.new(keep: { Instance }, under: Vector3)
	local self = setmetatable({
		_keep = {}, -- [instance] = true
		_original = {}, -- [part or decal] = LocalTransparencyModifier before
		_target = {}, -- [part or decal] = what it goes to
		_guis = {}, -- [BillboardGui or SurfaceGui] = Enabled before
		_humanoids = {}, -- [Humanoid] = DisplayDistanceType before
		_share = 0,
		_connections = {},
		_lighting = {},
		_under = under,
		_backdrop = nil,
		_token = 0,
	}, BarracksViewWorld)
	for _, instance in keep do
		self._keep[instance] = true
	end
	return self
end

-- "keep", "hide" or "ghost", by what `instance` sits in
function BarracksViewWorld:_classify(instance: Instance): string
	local camera = workspace.CurrentCamera
	local hidden = false
	local node = instance
	while node and node ~= workspace do
		if self._keep[node] or (node.Parent == workspace and table.find(KEPT_FOLDERS, node.Name)) then
			return "keep"
		end
		-- Out of sight: a player or anything else with a Humanoid; whatever
		-- rides on the camera (a view model), which would hang in front of a
		-- camera this far up; the zombies' and the view models' folders
		hidden = hidden
			or (node:IsA("Model") and (hasHumanoid(node) or Players:GetPlayerFromCharacter(node) ~= nil))
			or node == camera
			or (node.Parent == workspace and table.find(HIDDEN_FOLDERS, node.Name) ~= nil)
		node = node.Parent
	end
	if node ~= workspace then
		return "keep" -- not in the world
	end
	return if hidden then "hide" else "ghost"
end

-- Takes `instance` in: what it goes to, and what it was
function BarracksViewWorld:_track(instance: Instance)
	if not (instance:IsA("BasePart") or instance:IsA("Decal") or instance:IsA("Texture")) then
		if instance:IsA("BillboardGui") or instance:IsA("SurfaceGui") then
			-- Either kind: both have Enabled, which the checker can't see on the union
			local gui: any = instance
			if self._guis[gui] == nil and self:_classify(gui) ~= "keep" then
				self._guis[gui] = gui.Enabled
				gui.Enabled = false
			end
		elseif instance:IsA("Humanoid") then
			if self._humanoids[instance] == nil and self:_classify(instance) ~= "keep" then
				self._humanoids[instance] = instance.DisplayDistanceType
				instance.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
			end
		end
		return
	end
	if self._original[instance] ~= nil then
		return
	end
	local kind = self:_classify(instance)
	if kind == "keep" then
		return
	end
	local original = (instance :: any).LocalTransparencyModifier
	self._original[instance] = original
	self._target[instance] = if kind == "hide" then HIDDEN else math.max(original, GHOST)
end

-- Every tracked part a share of the way from how it was to its target
function BarracksViewWorld:_apply(share: number)
	self._share = share
	for instance, original in self._original do
		if instance.Parent then
			local target = self._target[instance]
			setModifier(instance, original + (target - original) * share)
		end
	end
end

-- Steps `shares` out, one every STEP_GAP; `onDone` after the last
function BarracksViewWorld:_run(shares: { number }, onDone: (() -> ())?)
	self._token += 1
	local token = self._token
	task.spawn(function()
		for i, share in shares do
			if token ~= self._token then
				return
			end
			self:_apply(share)
			if i < #shares then
				task.wait(STEP_GAP)
			end
		end
		if onDone and token == self._token then
			onDone()
		end
	end)
end

function BarracksViewWorld:_backdropIn()
	local part = Instance.new("Part")
	part.Name = "BarracksViewBackdrop"
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(BACKDROP_SIZE, 1, BACKDROP_SIZE)
	part.CFrame = CFrame.new(self._under - Vector3.new(0, BACKDROP_DROP, 0))
	-- Its colour drawn rather than lit, so it is the tree's exactly at any time of day
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(64, 64)
	gui.LightInfluence = 0
	gui.Parent = part
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BorderSizePixel = 0
	fill.BackgroundColor3 = BACKDROP
	fill.BackgroundTransparency = 1
	fill.Parent = gui
	part.Parent = self._keepFolder or workspace
	self._backdrop = part
	TweenService:Create(fill, BACKDROP_FADE, { BackgroundTransparency = 0 }):Play()
end

-- The haze and the depth of field, out of the way of a camera so far up
function BarracksViewWorld:_lightingIn()
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then
		self._lighting.atmosphere = { instance = atmosphere, density = atmosphere.Density }
		TweenService:Create(atmosphere, HAZE_FADE, { Density = HAZE_DENSITY }):Play()
	end
	local depth = Lighting:FindFirstChildOfClass("DepthOfFieldEffect")
	if depth then
		self._lighting.depth = { instance = depth, enabled = depth.Enabled }
		depth.Enabled = false
	end
end

function BarracksViewWorld:_lightingOut(instant: boolean?)
	local atmosphere = self._lighting.atmosphere
	if atmosphere and atmosphere.instance.Parent then
		if instant then
			atmosphere.instance.Density = atmosphere.density
		else
			TweenService:Create(atmosphere.instance, HAZE_FADE, { Density = atmosphere.density }):Play()
		end
	end
	local depth = self._lighting.depth
	if depth and depth.instance.Parent then
		depth.instance.Enabled = depth.enabled
	end
	self._lighting = {}
end

--[=[
	Into the map's look: everything in the world taken in, then faded over the
	camera's flight up. What arrives while it is up -- a zombie, a player
	respawning, a shot -- goes straight to its look.
]=]
function BarracksViewWorld:enter(folder: Instance?)
	self._keepFolder = folder
	if folder then
		self._keep[folder] = true
	end
	for _, instance in workspace:GetDescendants() do
		self:_track(instance)
	end
	table.insert(
		self._connections,
		workspace.DescendantAdded:Connect(function(instance)
			self:_track(instance)
			local target = self._target[instance]
			if target ~= nil then
				local original = self._original[instance]
				setModifier(instance, original + (target - original) * self._share)
			end
		end)
	)
	self:_backdropIn()
	self:_lightingIn()
	self:_run(STEPS_IN)
end

-- Everything put back as it was
function BarracksViewWorld:_restore()
	for instance, original in self._original do
		if instance.Parent then
			setModifier(instance, original)
		end
	end
	for gui, enabled in self._guis do
		if gui.Parent then
			gui.Enabled = enabled
		end
	end
	for humanoid, display in self._humanoids do
		if humanoid.Parent then
			humanoid.DisplayDistanceType = display
		end
	end
	table.clear(self._original)
	table.clear(self._target)
	table.clear(self._guis)
	table.clear(self._humanoids)
end

function BarracksViewWorld:_stopWatching()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
end

function BarracksViewWorld:leave(onDone: (() -> ())?)
	self:_stopWatching()
	local backdrop = self._backdrop
	local fill = backdrop
		and backdrop:FindFirstChildOfClass("SurfaceGui")
		and backdrop:FindFirstChildOfClass("SurfaceGui"):FindFirstChild("Fill")
	if fill then
		TweenService:Create(fill, BACKDROP_FADE, { BackgroundTransparency = 1 }):Play()
	end
	self:_lightingOut(false)
	self:_run(STEPS_OUT, function()
		self:destroy()
		if onDone then
			onDone()
		end
	end)
end

function BarracksViewWorld:destroy()
	self._token += 1
	self:_stopWatching()
	self:_restore()
	self:_lightingOut(true)
	if self._backdrop then
		self._backdrop:Destroy()
		self._backdrop = nil
	end
end

return BarracksViewWorld
