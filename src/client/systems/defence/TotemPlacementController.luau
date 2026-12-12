--!nonstrict

--[=[
	Placing totems on the map, the way a defence is placed.

	Equipping a totem tool is the pickup: it asks the server to start carrying
	the totem, and on approval runs the same snapped placement preview a carried
	defence gets. Clicking places it through the defence placement, which
	stands the part, reserves the cells and uses the tool up. Putting the tool
	away gives the carry back.

	Watches for tools rather than living inside one. TotemsService hands out
	clones marked IsTotem, so any totem tool in the local player's hands or
	backpack is picked up here with nothing to add to the tool in Studio.
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Players = shared("Players")
local notifyError = shared("notifyError")
local Observers = shared("Observers")
local Net = shared("Net")
local placementPreview = shared("placementPreview")
local toolToModel = shared("toolToModel")
local DefenceController = shared("DefenceController")

-- Same folder the carried defences go in
local CARRY_FOLDER_NAME = "CarriedDefences"

-- Everything on a model that shows without being a part: particles, lights,
-- beams, trails and the old Fire/Smoke/Sparkles, all switched by Enabled
local function isEffect(instance: Instance): boolean
	return instance:IsA("ParticleEmitter")
		or instance:IsA("Light")
		or instance:IsA("Beam")
		or instance:IsA("Trail")
		or instance:IsA("Fire")
		or instance:IsA("Smoke")
		or instance:IsA("Sparkles")
end

--[=[
	Whether `track` is the arm-raised "holding a tool" pose.

	That pose is the Animate script's toolnone animation, which it plays for any
	held tool with a Handle. Matched by the id Animate itself uses where it can
	be read, and by the default animation's name otherwise.
]=]
local function isToolHoldTrack(track: AnimationTrack, character: Model): boolean
	local animation = track.Animation
	if not animation then
		return false
	end

	local animate = character:FindFirstChild("Animate")
	local toolnone = animate and animate:FindFirstChild("toolnone")
	if toolnone then
		for _, candidate in toolnone:GetChildren() do
			if candidate:IsA("Animation") and candidate.AnimationId == animation.AnimationId then
				return true
			end
		end
	end

	return animation.Name == "ToolNoneAnim"
end

local function getCarryFolder(): Folder
	local folder = workspace:FindFirstChild(CARRY_FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = CARRY_FOLDER_NAME
		folder.Parent = workspace
	end
	return folder
end

local ns = Net.Client("Defence")
local carryTotem = ns:Rpc("CarryTotem")
local dropDefence = ns:Rpc("DropDefence")

local LocalPlayer = Players.LocalPlayer

local TotemPlacementController = {
	-- Tools already connected, so a tool moving between the backpack and the
	-- character is not hooked twice. Weak, so a placed and destroyed tool goes.
	_hooked = setmetatable({}, { __mode = "k" }),

	_stopPreview = nil,

	-- The model the preview is built from, owned here and destroyed with it
	_source = nil,

	-- The copy held above the head while carrying, like a defence or a barrel
	_carried = nil,

	-- [part] = its Transparency, for the tool's own parts hidden while the copy
	-- above the head stands in for it
	_hiddenParts = {},

	-- [effect] = its Enabled, for the tool's particles and lights switched off
	-- along with its parts
	_disabledEffects = {},

	-- The tool in hand right now, to tell a stale approval from a current one
	_equippedTool = nil,

	-- Stops the raised-arm pose from playing while a totem is held
	_armPoseConnection = nil,

	-- The tool whose carry the server approved. Only that carry is ever dropped
	-- from here: the Defence attribute is also set by picking up a real defence,
	-- and putting a totem away must never throw one of those away.
	_carryingTool = nil,
}

function TotemPlacementController:_stopPreviewing()
	if self._stopPreview then
		self._stopPreview()
		self._stopPreview = nil
	end

	if self._source then
		self._source:Destroy()
		self._source = nil
	end

	if self._carried then
		self._carried:Destroy()
		self._carried = nil
	end

	-- The tool shows in the hand again; one already destroyed by being placed
	-- is simply skipped
	for part, transparency in self._hiddenParts do
		if part.Parent then
			part.Transparency = transparency
		end
	end
	table.clear(self._hiddenParts)

	for effect, enabled in self._disabledEffects do
		if effect.Parent then
			effect.Enabled = enabled
		end
	end
	table.clear(self._disabledEffects)
end

--[=[
	Holds a copy of the totem above the head, the way a carried defence is held,
	and hides the tool in the hand so there is only the one.
]=]
function TotemPlacementController:_carryAboveHead(tool: Tool)
	local model = self._source:Clone()

	-- Frozen until the carry has positioned and welded it, as with a defence
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
		end
	end

	-- Squared to the character, since the carry only slides a model into place
	-- without turning it: its Handle's up is straight up, facing where they face
	local character = LocalPlayer.Character
	local root = character and character.PrimaryPart
	if root then
		model:PivotTo(root.CFrame.Rotation + model:GetPivot().Position)
	end

	model.Parent = getCarryFolder()
	self._carried = model
	DefenceController:_carry(LocalPlayer, model)

	for _, descendant in tool:GetDescendants() do
		if descendant:IsA("BasePart") or descendant:IsA("Decal") then
			self._hiddenParts[descendant] = descendant.Transparency
			descendant.Transparency = 1
		elseif isEffect(descendant) then
			-- Particles and lights ignore transparency, so a hidden totem still
			-- burned and glowed in the hand. Switched off instead.
			self._disabledEffects[descendant] = descendant.Enabled
			descendant.Enabled = false
		end
	end
end

--[=[
	Keeps the arm down while a totem is held: the totem rides above the head, so
	the arm raised to hold it in the hand is holding nothing.

	Stopped as it starts rather than every frame. Animate only replays the pose
	when it switches to a different tool animation, so once stopped it stays
	stopped until the next equip.
]=]
function TotemPlacementController:_suppressArmPose()
	self:_releaseArmPose()

	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end

	for _, track in animator:GetPlayingAnimationTracks() do
		if isToolHoldTrack(track, character) then
			track:Stop(0)
		end
	end

	self._armPoseConnection = animator.AnimationPlayed:Connect(function(track)
		if isToolHoldTrack(track, character) then
			track:Stop(0)
		end
	end)
end

function TotemPlacementController:_releaseArmPose()
	if self._armPoseConnection then
		self._armPoseConnection:Disconnect()
		self._armPoseConnection = nil
	end
end

function TotemPlacementController:_onEquipped(tool: Tool)
	self._equippedTool = tool
	self:_suppressArmPose()

	carryTotem
		:Request()
		:andThen(function(success)
			if not success then
				-- Still in hand: equipping it was the try
				if self._equippedTool == tool then
					notifyError(if LocalPlayer:GetAttribute("Carry")
						then "Your hands are full! Put down what you're carrying first."
						else "You can't use this totem right now!")
				end
				return
			end

			-- Put away again while the request was out: the carry started for a
			-- tool no longer in hand, so hand it straight back
			if self._equippedTool ~= tool then
				dropDefence:Request():catch(function() end)
				return
			end

			self._carryingTool = tool

			self:_stopPreviewing()
			-- Built from the asset, not the tool in hand. The held tool is turned
			-- however the arm and grip hold it, and a tilted copy measures the
			-- wrong height to its underside, so the preview floated studs above
			-- the grid. The asset is what the placed totem is built from, so the
			-- preview and the result now start from the same upright model.
			local assets = ReplicatedStorage:FindFirstChild("Assets")
			local totems = assets and assets:FindFirstChild("Totems")
			local asset = totems and totems:FindFirstChild(tool.Name)
			self._source = toolToModel(if asset and asset:IsA("Tool") then asset else tool)
			self._stopPreview = placementPreview(self._source)
			self:_carryAboveHead(tool)
		end)
		:catch(function(err)
			warn("Request failed:", err)
		end)
end

function TotemPlacementController:_onUnequipped(tool: Tool)
	if self._equippedTool == tool then
		self._equippedTool = nil
		self:_releaseArmPose()
	end

	self:_stopPreviewing()

	if self._carryingTool ~= tool then
		return
	end
	self._carryingTool = nil

	-- Still carrying means it was put away rather than placed. A placed totem
	-- has already had its carry cleared by the server, and its tool is gone.
	if LocalPlayer:GetAttribute("Defence") then
		dropDefence:Request():catch(function() end)
	end
end

function TotemPlacementController:_hook(tool: Instance)
	if not tool:IsA("Tool") or not tool:GetAttribute("IsTotem") or self._hooked[tool] then
		return
	end
	self._hooked[tool] = true

	tool.Equipped:Connect(function()
		self:_onEquipped(tool)
	end)

	tool.Unequipped:Connect(function()
		self:_onUnequipped(tool)
	end)
end

function TotemPlacementController:onInit() end

function TotemPlacementController:onStart()
	Observers.observeCharacter(function(player, character)
		if player ~= LocalPlayer then
			return function() end
		end

		local connections = {}

		-- A tool sits in the backpack until it is equipped and moves into the
		-- character when it is, so both are watched
		local function watch(container: Instance)
			for _, child in container:GetChildren() do
				self:_hook(child)
			end

			table.insert(connections, container.ChildAdded:Connect(function(child)
				self:_hook(child)
			end))
		end

		watch(character)

		local backpack = LocalPlayer:FindFirstChildOfClass("Backpack") or LocalPlayer:WaitForChild("Backpack", 10)
		if backpack then
			watch(backpack)
		end

		return function()
			for _, connection in connections do
				connection:Disconnect()
			end

			self:_stopPreviewing()
			self:_releaseArmPose()
			self._equippedTool = nil
			self._carryingTool = nil
		end
	end)
end

return TotemPlacementController
