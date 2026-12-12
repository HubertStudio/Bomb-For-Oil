--!nonstrict

--[=[
	The gun on the upgrade tree model (the user's script, 12-03: "use this
	script for placing the gun on the upgrade tree model"): the gun the local
	player has now, laid flat in the model's slot -- the part tagged
	UpgradeGunSlot -- barrel to the right as the room sees it, scaled to fill
	the slot, standing just off its front face (its -Z side, the one facing
	the room).

	The gun is the one GunsService handed out (marked IsEquippedGun), in the
	Backpack or in hand, wearing the skin the server put on it (SkinTexture,
	SkinBase). It is built from ReplicatedStorage.Assets.Guns, a folder per
	tier (G1T3 is in T3), so a gun hidden in first person never shows hidden
	here; the player's own Tool is copied only when the asset is missing.

	Built on this client alone, so each player sees their own gun. Redrawn
	only when the gun or its skin changes (a gun tier bought from the tree);
	a respawn, with no gun for a moment, keeps the last one up. Pinned where
	it is put: a slot on the model's spinning part (RotationTree) would leave
	it behind.
]=]

local Players = game:GetService("Players")

local Observers = shared("Observers")
local ReplicatedStorage = shared("ReplicatedStorage")
local toolToModel = shared("toolToModel")
local gunSkin = shared("gunSkin")

local SLOT_TAG = "UpgradeGunSlot"
-- Marked by GunsService on the gun it hands out
local GUN_MARK = "IsEquippedGun"

-- The gun fills up to this share of the slot's width and height, and stands this far off its face
local WIDTH_FILL, HEIGHT_FILL, GAP = 0.8, 0.7, 0.25

local UpgradeGunSlotController = {
	_slots = {}, -- slot Part -> { folder, shown, model }
	_gun = nil, -- the Tool shown, or nil before the first one
	-- [Tool] = its skin watch, once: a tool goes in and out of the Backpack
	-- with every equip, and each arrival would add another
	_skinWatched = {},
}

-- The gun GunsService gave the local player, held or in the Backpack, or nil
local function currentGun(): Tool?
	local player = Players.LocalPlayer
	for _, holder in { player.Character, player:FindFirstChildOfClass("Backpack") } do
		if holder then
			for _, tool in holder:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute(GUN_MARK) then
					return tool
				end
			end
		end
	end
	return nil
end

-- What identifies the look of `tool`: its gun id and skin
local function keyOf(tool: Tool): string
	return tool.Name .. "|" .. tostring(tool:GetAttribute("SkinTexture") or "")
end

-- A copy of `tool` to look at, in its skin, or nil
local function build(tool: Tool): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local guns = assets and assets:FindFirstChild("Guns")
	local tier = guns and guns:FindFirstChild(string.sub(tool.Name, -2))
	local asset = tier and tier:FindFirstChild(tool.Name)
	local model = toolToModel(if asset and asset:IsA("Tool") then asset else tool)
	if not model.PrimaryPart then
		model:Destroy()
		return nil
	end
	local texture = tool:GetAttribute("SkinTexture")
	if texture then
		gunSkin.apply(model, texture, tool:GetAttribute("SkinBase"))
	end
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			-- Only to look at: pinned to the board, nothing walks into it or clicks it
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.LocalTransparencyModifier = 0
		end
	end
	return model
end

-- `model` laid in `slot`, in front of its face (its -Z side, the one facing the room), scaled to fill it
local function hang(model: Model, slot: BasePart)
	local face = slot.CFrame * CFrame.new(0, 0, -slot.Size.Z / 2)
	-- In the Handle's own space a gun lies along Z (barrel to -Z), Y up and X across
	local _, size = model:GetBoundingBox()
	local scale = math.min(slot.Size.X * WIDTH_FILL / size.Z, slot.Size.Y * HEIGHT_FILL / size.Y)
	model:ScaleTo(model:GetScale() * scale)

	local turn = CFrame.lookAt(Vector3.zero, -face.RightVector, face.UpVector)
	model:PivotTo(turn)
	local box, boxSize = model:GetBoundingBox()
	local fromBox = box:ToObjectSpace(model:GetPivot())
	local middle = face * CFrame.new(0, 0, -(boxSize.X / 2 + GAP))
	model:PivotTo(CFrame.new(middle.Position) * box.Rotation * fromBox)
end

-- `entry`'s slot showing the gun the player has, redrawn only when it changed
local function draw(slot: BasePart, entry)
	local tool = UpgradeGunSlotController._gun
	if not tool then
		return
	end
	local shown = keyOf(tool)
	if entry.shown == shown then
		return
	end
	if entry.model then
		entry.model:Destroy()
	end
	local model = build(tool)
	if model then
		hang(model, slot)
		model.Parent = entry.folder
	end
	entry.shown, entry.model = shown, model
end

function UpgradeGunSlotController:refresh()
	local tool = currentGun()
	if not tool then
		return -- between lives: keep the last gun up
	end
	self._gun = tool
	for slot, entry in self._slots do
		draw(slot, entry)
	end
end

-- The skin is set on the server's gun before it arrives, but watched in case it lands after
function UpgradeGunSlotController:_watchSkin(tool: Tool)
	if self._skinWatched[tool] then
		return
	end
	local skin = tool:GetAttributeChangedSignal("SkinTexture"):Connect(function()
		self:refresh()
	end)
	self._skinWatched[tool] = skin
	tool.Destroying:Connect(function()
		skin:Disconnect()
		self._skinWatched[tool] = nil
	end)
end

-- Refresh whenever a Tool enters or leaves `holder` (equip, unequip, a new gun handed out)
function UpgradeGunSlotController:_watch(holder: Instance)
	holder.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			self:refresh()
			self:_watchSkin(child)
		end
	end)
	self:refresh()
end

function UpgradeGunSlotController:onInit() end

function UpgradeGunSlotController:onStart()
	local player = Players.LocalPlayer

	Observers.observeTag(SLOT_TAG, function(slot: Instance)
		if not slot:IsA("BasePart") then
			return nil
		end
		-- This client's own: never seen by anyone else
		local folder = Instance.new("Folder")
		folder.Name = "UpgradeSlotGun"
		folder.Parent = workspace
		local entry = { folder = folder }
		self._slots[slot] = entry
		draw(slot, entry)
		return function()
			self._slots[slot] = nil
			folder:Destroy()
		end
	end, { workspace })

	player.ChildAdded:Connect(function(child)
		if child:IsA("Backpack") then
			self:_watch(child)
		end
	end)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		self:_watch(backpack)
	end
	player.CharacterAdded:Connect(function(character)
		self:_watch(character)
	end)
	if player.Character then
		self:_watch(player.Character)
	end
end

return UpgradeGunSlotController
