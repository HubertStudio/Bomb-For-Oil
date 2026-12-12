--!nonstrict

--[=[
	The WEAPONS board in the lobby (the white pegboard under the WEAPONS sign, its Part tagged WeaponsBoard): the
	local player's own guns hung on it, one row a tier, Tier 1 at the top -- the gun equipped for each tier, as the
	hotbar and the Weapons screen's tier slots show it (GunsController), wearing the player's skin for it
	(equippedSkin, gunSkin). Built on this client alone, so each player sees their own guns and nobody else's.

	A tier with no gun equipped, or still locked (Tier 5 without the Tier V Pass, GunTierPassConfig), leaves its row
	empty. Redrawn, row by row, when the player equips a gun or a skin, or the pass becomes theirs.

	Each gun is laid flat on the board's face, barrel to the right as the room sees it, and scaled to fill its row:
	the guns are built for a hand, a pistol a stud long, far too small to read on a board this size.
]=]

local Players = game:GetService("Players")

local Me = shared("Data")
local Observers = shared("Observers")
local ReplicatedStorage = shared("ReplicatedStorage")
local toolToModel = shared("toolToModel")
local gunSkin = shared("gunSkin")
local equippedSkin = shared("equippedSkin")
local GunTierPassConfig = shared("GunTierPassConfig")

local BOARD_TAG = "WeaponsBoard"

-- The board's rows, top to bottom (the shop's tiers, GunsController)
local TIERS = { "T1", "T2", "T3", "T4", "T5" }

-- Room left on the board's face, in studs: under its top edge, and over its bottom edge (the base in front of the
-- board hides its lowest 2 studs)
local TOP_MARGIN, BOTTOM_MARGIN = 1.5, 3.5
-- Each gun fills its row up to this long and this share of the row's height, and stands this far off the face
local MAX_LENGTH, ROW_FILL, GAP = 12, 0.75, 0.25

local WeaponsBoardController = {
	_boards = {}, -- board Part -> { folder, rows = { [tier index] = { shown, model } } }
}

local function tierList(key: string, data: string)
	local all = Me:get(data)
	return if type(all) == "table" then all[key] else nil
end

-- Whether tier `index` is the pass's, and the player hasn't the pass (as GunsController has it)
local function tierLocked(index: number): boolean
	return TIERS[index] == GunTierPassConfig.Tier
		and Players.LocalPlayer:GetAttribute(GunTierPassConfig.Attribute) ~= true
end

-- The middle of row `index` on `board`'s front face (its -Z side, the one facing the room), and the row's height
local function rowOf(board: BasePart, index: number): (CFrame, number)
	local size = board.Size
	local pitch = (size.Y - TOP_MARGIN - BOTTOM_MARGIN) / #TIERS
	local y = size.Y / 2 - TOP_MARGIN - pitch * (index - 0.5)
	return board.CFrame * CFrame.new(0, y, -size.Z / 2), pitch
end

-- A copy of the gun `gunId` to hang, wearing the skin `skinId` (none: as it comes), or nil when it isn't in
-- Assets.Guns
local function build(gunId: string, skinId: string?): Model?
	local guns = ReplicatedStorage.Assets:FindFirstChild("Guns")
	local tier = guns and guns:FindFirstChild(string.sub(gunId, -2))
	local tool = tier and tier:FindFirstChild(gunId)
	if not (tool and tool:IsA("Tool")) then
		return nil
	end
	local model = toolToModel(tool)
	if not model.PrimaryPart then
		model:Destroy()
		return nil
	end
	local texture = skinId and gunSkin.texture(gunId, skinId)
	if texture then
		gunSkin.apply(model, texture)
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

-- `model` hung in the row at `row` (rowOf), `height` studs high: its barrel (the Handle's front) to the right as the
-- room sees it, its top up, its side to the room, scaled to fill the row
local function hang(model: Model, row: CFrame, height: number)
	-- In the Handle's own space a gun lies along Z (barrel to -Z), Y up and X across
	local _, size = model:GetBoundingBox()
	local scale = math.min(MAX_LENGTH / size.Z, height * ROW_FILL / size.Y)
	model:ScaleTo(model:GetScale() * scale)

	local turn = CFrame.lookAt(Vector3.zero, -row.RightVector, row.UpVector)
	model:PivotTo(turn)
	local box, boxSize = model:GetBoundingBox()
	local fromBox = box:ToObjectSpace(model:GetPivot())
	local middle = row * CFrame.new(0, 0, -(boxSize.X / 2 + GAP))
	model:PivotTo(CFrame.new(middle.Position) * box.Rotation * fromBox)
end

-- Each row of `entry`'s board: the gun equipped for its tier as the player has it, redrawn only where that changed
local function draw(board: BasePart, entry)
	for index, key in TIERS do
		local gunId = tierList(key, "EquippedGuns")
		local skinId = equippedSkin(gunId)
		local shown = if type(gunId) == "string" and gunId ~= "" and not tierLocked(index)
			then gunId .. "|" .. (skinId or "")
			else ""
		local row = entry.rows[index]
		if row and row.shown == shown then
			continue
		end
		if row and row.model then
			row.model:Destroy()
		end
		local model = if shown ~= "" then build(gunId, skinId) else nil
		if model then
			local at, height = rowOf(board, index)
			hang(model, at, height)
			model.Parent = entry.folder
		end
		entry.rows[index] = { shown = shown, model = model }
	end
end

function WeaponsBoardController:redraw()
	for board, entry in self._boards do
		draw(board, entry)
	end
end

function WeaponsBoardController:onStart()
	Observers.observeTag(BOARD_TAG, function(board: Instance)
		if not board:IsA("BasePart") then
			return nil
		end
		-- This client's own: never seen by anyone else
		local folder = Instance.new("Folder")
		folder.Name = "WeaponsBoardGuns"
		folder.Parent = workspace
		local entry = { folder = folder, rows = {} }
		self._boards[board] = entry
		draw(board, entry)
		return function()
			self._boards[board] = nil
			folder:Destroy()
		end
	end, { workspace })

	for _, key in { "EquippedGuns", "OwnedSkins", "EquippedSkins" } do
		Me:observe(key, function()
			self:redraw()
		end)
	end
	-- The Tier V Pass known to be theirs: Tier 5's gun goes up
	Players.LocalPlayer:GetAttributeChangedSignal(GunTierPassConfig.Attribute):Connect(function()
		self:redraw()
	end)
end

return WeaponsBoardController
