--!nonstrict

--[=[
	The gun's tiers, picked from the hotbar (the user, 12-07): a little wooden
	tab with an arrow pointing up stands on the gun's slot, under half as tall
	as the slot. Pressed, a column of the player's guns rises over it, one per
	tier, in order -- Tier I against the bar, the highest at the top -- each
	as itself: the gun the server hands out at that tier (equippedItems), in
	its skin. Tier V only with the Tier V Pass (GunTierPassConfig).

	  bought     a tier reached with bones in the upgrade tree (GunTier):
	             picked, its gun takes the place of the one carried
	             (GunsService's PickTier) -- into the hand, if the old one was
	             in it -- and stays through every respawn, till another is
	             picked or the next tier bought
	  locked     not bought yet: a padlock on it, its gun dimmed; picked, the
	             error says to upgrade it first
	  carried    the tier of the gun carried now, lit as the hotbar lights the
	             tool in hand, in a gold rim

	Any pick shuts the column, and so does a click or a tap anywhere else: a
	clear sheet over the screen takes it, so it never fires the gun or presses
	what was under it. It also shuts as the hotbar goes (the upgrade tree, the
	barracks map, the respawn screen, the Roblox menu) and as the player dies.

	Satchel is not ours to change (HotbarViewportController), so the tab is laid
	into the gun's slot from outside -- the slot whose ToolName is the gun's --
	and so moves with the slot, and to whichever slot has the gun next. The
	column is a screen of its own over Satchel's, on only while open (the
	mouse shows for it: MouseController), drawn at the hotbar's scale.

	The HUD's messages and barrel bar stand on the hotbar (GameHud): how far the
	tab stands over the bar is published on Satchel's Hotbar frame as
	RoomAbove, in pixels, so they stand on the tab instead.
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Net = shared("Net")
local UiAssets = shared("UiAssets")
local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local itemViewport = shared("itemViewport")
local notifyError = shared("notifyError")
local GunTierConfig = shared("GunTierConfig")
local GunTierPassConfig = shared("GunTierPassConfig")

local LocalPlayer = Players.LocalPlayer
local C = UiDraw.Colors
local F = UiDraw.Fonts

-- Asks the server for the gun of a tier (GunsService)
local pickRequest = Net.Client("Guns"):Rpc("PickTier")

-- Satchel's screen, and how long to wait for it before going without
local SATCHEL_GUI = "BackpackGui"
local WAIT = 30

-- The column's own screen: over Satchel's (120), under the messages (1001),
-- so the error about a locked tier shows over it
local SCREEN = "GunTierPicker"
local SCREEN_ORDER = 121

-- What the server marks the gun it hands out with, and the tier a player has
-- reached, as the upgrade tree publishes it (GunsService)
local GUN_MARK = "IsEquippedGun"
local TIER_ATTRIBUTE = "GunTier"
local TIER_COUNT = 5
local ROMAN = { "I", "II", "III", "IV", "V" }

-- Satchel's slot, and the room between its slots, in its own pixels
-- (ICON_SIZE_PIXELS, ICON_BUFFER_PIXELS): the HUD scales them all alike
-- (GameHud's HudScale), and the column is drawn the same
local SLOT, PAD = 60, 5
-- The tab: under half the slot's height (the user: "max 50%"), standing this
-- far over the slot -- clear of Satchel's ring round the tool in hand, which
-- stands 5 pixels out from the slot
local TAB_W, TAB_H, TAB_GAP = 44, 26, 8
local CHEVRON = 18
-- The column stands this far over the tab
local COLUMN_GAP = 6
-- A tile's gun, this far in from its edges (Satchel's own inset)
local ICON_INSET = 5
-- A locked tier's padlock: its dark disc, and the lock on it
local LOCK_DISC, LOCK_GLYPH = 30, 20
-- The tier's numeral, in the tile's top left corner
local NUMERAL_SIZE = 15

-- Published on Satchel's Hotbar frame: how far the tab stands over the bar,
-- in pixels (GameHud)
local ROOM_ATTRIBUTE = "RoomAbove"

-- The hotbar's look (HotbarSkinController): wood, lighter at the top, with a
-- dark rim. Warmer for the gun carried, darker for a tier not bought yet.
local WOOD = Color3.fromRGB(84, 54, 32)
local WOOD_HELD = Color3.fromRGB(132, 84, 40)
local WOOD_LOCKED = Color3.fromRGB(42, 29, 20)
local SHADE = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(140, 132, 126))
local RIM = Color3.fromRGB(20, 11, 6)
local RIM_THICKNESS = 2
local CORNER = UDim.new(0, 8)
-- The gun carried: its tile's rim gold, and this thick
local HELD_RIM = 3
-- A locked tier's gun, dimmed
local LOCKED_GUN = Color3.fromRGB(96, 90, 84)

-- g_chevron points down as drawn: turned half round, it points up (as the
-- upgrade tree's Jump turns it)
local POINT_UP, POINT_DOWN = 180, 0
local TURN = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local GunTierPickerController = {
	-- Satchel's Hotbar frame
	_hotbar = nil :: Frame?,
	-- The gun's slot, and the tab on it
	_slot = nil :: GuiObject?,
	_tab = nil :: TextButton?,
	_slotWatch = {} :: { RBXScriptConnection },
	-- The column's screen, the column, and the scale it is drawn at
	_gui = nil :: ScreenGui?,
	_column = nil :: Frame?,
	_scale = nil :: UIScale?,
	_isOpen = false,
	_openWatch = nil :: RBXScriptConnection?,
	-- A look at the bar is waiting for the end of the frame
	_queued = false,
	-- A pick is with the server
	_pending = false,
}

-- The tier the player has reached: the highest bought (GunsService)
local function reached(): number
	local tier = LocalPlayer:GetAttribute(TIER_ATTRIBUTE)
	if type(tier) ~= "number" then
		tier = GunTierConfig.Init
	end
	return math.clamp(math.floor(tier), 1, TIER_COUNT)
end

-- How many tiers the column shows: Tier V only with its pass
local function shownTiers(): number
	if LocalPlayer:GetAttribute(GunTierPassConfig.Attribute) == true then
		return TIER_COUNT
	end
	return TIER_COUNT - 1
end

-- The gun the server handed out, in hand or in the Backpack, or nil
local function gunTool(): Tool?
	for _, holder in { LocalPlayer.Character, LocalPlayer:FindFirstChildOfClass("Backpack") } do
		for _, child in holder:GetChildren() do
			if child:IsA("Tool") and child:GetAttribute(GUN_MARK) then
				return child
			end
		end
	end
	return nil
end

-- The tier of the gun carried, by its name (G1T3 is Tier III), or nil
local function carriedTier(): number?
	local gun = gunTool()
	return if gun then tonumber(string.match(gun.Name, "T(%d+)$")) else nil
end

-- Whether `object` is on screen: it and every frame it is in visible, in a
-- screen that is on
local function shown(object: Instance?): boolean
	local node = object
	while node do
		if node:IsA("GuiObject") then
			if not node.Visible then
				return false
			end
		elseif node:IsA("LayerCollector") then
			return node.Enabled and node.Parent ~= nil
		end
		node = node.Parent
	end
	return false
end

-- What the error says of a tier not bought yet
local function lockedMessage(tier: number): string
	return ("Gun Tier %s is locked! Upgrade it in the upgrade tree first."):format(ROMAN[tier] or tostring(tier))
end

-- `object` in the hotbar's wood: its colour, shade, round corners and dark
-- rim. Returns the rim.
local function wood(object: GuiObject, colour: Color3, transparency: number): UIStroke
	object.BackgroundColor3 = colour
	object.BackgroundTransparency = transparency
	object.BorderSizePixel = 0

	local corner = Instance.new("UICorner")
	corner.CornerRadius = CORNER
	corner.Parent = object

	local shade = Instance.new("UIGradient")
	shade.Name = "Shade"
	shade.Color = SHADE
	shade.Rotation = 90
	shade.Parent = object

	local rim = Instance.new("UIStroke")
	rim.Name = "Rim"
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Color = RIM
	rim.Thickness = RIM_THICKNESS
	rim.Transparency = 0.15
	-- (kept as it is on phones, as the hotbar's own rim is: UIController thins
	-- every other outline there)
	rim:SetAttribute("PxThickness", RIM_THICKNESS)
	rim.Parent = object
	return rim
end

-- A glyph (the g_ icons), `size` across, in the middle of whatever it goes in
local function glyph(name: string, art: string, size: number, colour: Color3): ImageLabel
	local image = Instance.new("ImageLabel")
	image.Name = name
	image.BackgroundTransparency = 1
	image.Image = UiAssets[art].Id
	image.ImageColor3 = colour
	image.ScaleType = Enum.ScaleType.Fit
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.Position = UDim2.fromScale(0.5, 0.5)
	image.Size = UDim2.fromOffset(size, size)
	return image
end

--------------------------------------------------------------------------------
-- The tab
--------------------------------------------------------------------------------

-- The tab: the hotbar's wood, a gold arrow on it. Pressed, the column opens.
function GunTierPickerController:_makeTab(): TextButton
	local tab = Instance.new("TextButton")
	tab.Name = "GunTierTab"
	tab.Text = ""
	tab.AutoButtonColor = false
	tab.AnchorPoint = Vector2.new(0.5, 1)
	tab.Position = UDim2.new(0.5, 0, 0, -TAB_GAP)
	tab.Size = UDim2.fromOffset(TAB_W, TAB_H)
	tab.ZIndex = 2
	wood(tab, WOOD, 0.1)

	local chevron = glyph("Chevron", "g_chevron", CHEVRON, C.Gold)
	chevron.Rotation = POINT_UP
	chevron.ZIndex = 3
	chevron.Parent = tab

	-- (while open, the sheet over the screen takes the press, and shuts it)
	UiDraw.hoverable(tab, function()
		self:_open()
	end)
	return tab
end

-- The tab's arrow turned to `rotation`: up while shut, down while open
function GunTierPickerController:_point(rotation: number)
	local chevron = self._tab and self._tab:FindFirstChild("Chevron")
	if chevron then
		TweenService:Create(chevron, TURN, { Rotation = rotation }):Play()
	end
end

-- How far the tab stands over Satchel's bar, published for the HUD's messages
-- to stand on it (GameHud): none while there is no tab
function GunTierPickerController:_room()
	local hotbar, slot = self._hotbar, self._slot
	if not hotbar then
		return
	end
	local room = 0
	if slot then
		local k = slot.AbsoluteSize.Y / SLOT
		local tabTop = slot.AbsolutePosition.Y - (TAB_GAP + TAB_H) * k
		room = math.max(0, math.ceil(hotbar.AbsolutePosition.Y - tabTop))
	end
	if hotbar:GetAttribute(ROOM_ATTRIBUTE) ~= room then
		hotbar:SetAttribute(ROOM_ATTRIBUTE, room)
	end
end

-- The tab onto the gun's slot -- the one Satchel has written the gun's name
-- in -- or off the bar while there is no gun
function GunTierPickerController:_refresh()
	self._queued = false
	local hotbar = self._hotbar
	if not hotbar then
		return
	end

	local gun = gunTool()
	local slot = nil
	if gun then
		for _, child in hotbar:GetChildren() do
			local label = child:IsA("GuiButton") and child:FindFirstChild("ToolName")
			if label and label:IsA("TextLabel") and label.Text == gun.Name then
				slot = child
				break
			end
		end
	end

	if slot ~= self._slot then
		self:_close()
		for _, connection in self._slotWatch do
			connection:Disconnect()
		end
		table.clear(self._slotWatch)
		self._slot = slot
		if slot then
			local function room()
				self:_room()
			end
			table.insert(self._slotWatch, slot:GetPropertyChangedSignal("AbsolutePosition"):Connect(room))
			table.insert(self._slotWatch, slot:GetPropertyChangedSignal("AbsoluteSize"):Connect(room))
		end
	end

	if slot then
		local tab = self._tab
		if tab and tab.Parent ~= slot and not pcall(function()
			tab.Parent = slot
		end) then
			-- Gone with a slot Satchel threw away: a new one
			tab = nil
		end
		if not tab then
			tab = self:_makeTab()
			self._tab = tab
			tab.Parent = slot
		end
	elseif self._tab then
		self._tab.Parent = nil
	end
	self:_room()
end

-- A look at the bar once this frame's changes are in: several at once (a gun
-- swapped is one gone and one come) look once
function GunTierPickerController:_queue()
	if self._queued then
		return
	end
	self._queued = true
	task.defer(function()
		self:_refresh()
	end)
end

--------------------------------------------------------------------------------
-- The column
--------------------------------------------------------------------------------

-- The column's screen, made the first time it opens
function GunTierPickerController:_screen(): ScreenGui
	local gui = self._gui
	if gui and gui.Parent then
		return gui
	end
	gui = UiBuild.screen(SCREEN, SCREEN_ORDER, true)
	gui.Enabled = false
	-- Its own to show: UIController:Start switches on every screen in
	-- PlayerGui that does not say so, and this one, on with the column shut,
	-- would be a clear sheet over the whole screen taking every click
	gui:SetAttribute("ManualEnable", true)
	-- In the very space Satchel's screen lays its slots out in
	local satchel = self._hotbar and self._hotbar:FindFirstAncestorOfClass("ScreenGui")
	if satchel then
		gui.ScreenInsets = satchel.ScreenInsets
	end

	-- Anywhere off the column: a click or a tap shuts it, and goes no further
	local sheet = Instance.new("TextButton")
	sheet.Name = "Sheet"
	sheet.Text = ""
	sheet.AutoButtonColor = false
	sheet.BackgroundTransparency = 1
	sheet.Selectable = false
	sheet.Size = UDim2.fromScale(1, 1)
	sheet.ZIndex = 1
	sheet.Activated:Connect(function()
		self:_close()
	end)
	sheet.MouseButton2Click:Connect(function()
		self:_close()
	end)
	sheet.Parent = gui

	local column = Instance.new("Frame")
	column.Name = "Column"
	column.BackgroundTransparency = 1
	column.ZIndex = 2
	column.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = column

	self._gui, self._column, self._scale = gui, column, scale
	return gui
end

--[=[
	The tile for `tier`, of `count` stacked from the bottom: the gun the server
	hands out at that tier, on the hotbar's wood, its numeral in the corner.
	`top` is the tier reached, `held` the tier of the gun carried now.
]=]
function GunTierPickerController:_makeTile(tier: number, count: number, top: number, held: number?): TextButton
	local unlocked = tier <= top
	local carried = tier == held

	local tile = Instance.new("TextButton")
	tile.Name = "Tier" .. tier
	tile.Text = ""
	tile.AutoButtonColor = false
	tile.Size = UDim2.fromOffset(SLOT, SLOT)
	tile.Position = UDim2.fromOffset(0, (count - tier) * (SLOT + PAD))
	tile.ZIndex = 2
	local rim = wood(tile, if carried then WOOD_HELD elseif unlocked then WOOD else WOOD_LOCKED, 0.1)
	if carried then
		rim.Color = C.Gold
		rim.Transparency = 0
		rim.Thickness = HELD_RIM
		rim:SetAttribute("PxThickness", HELD_RIM)
	end

	-- The gun, drawn in here by itemViewport (it draws into a card's Icon)
	local icon = Instance.new("ImageLabel")
	icon.Name = "Icon"
	icon.BackgroundTransparency = 1
	icon.Image = ""
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.Size = UDim2.new(1, -2 * ICON_INSET, 1, -2 * ICON_INSET)
	icon.ZIndex = 3
	icon.Parent = tile
	itemViewport.equipped(tile, "Gun", tier)
	local view = icon:FindFirstChildWhichIsA("ViewportFrame")
	if view then
		view.ZIndex = 3
		if not unlocked then
			view.ImageColor3 = LOCKED_GUN
		end
	end

	local numeral = Instance.new("TextLabel")
	numeral.Name = "Numeral"
	numeral.BackgroundTransparency = 1
	numeral.Text = ROMAN[tier] or tostring(tier)
	numeral.FontFace = F.Title
	numeral.TextSize = NUMERAL_SIZE
	numeral.TextColor3 = if unlocked then C.Title else C.Muted
	numeral.TextXAlignment = Enum.TextXAlignment.Left
	numeral.TextYAlignment = Enum.TextYAlignment.Top
	numeral.Position = UDim2.fromOffset(6, 3)
	numeral.Size = UDim2.fromOffset(SLOT - 12, NUMERAL_SIZE + 2)
	numeral.ZIndex = 5
	local outline = Instance.new("UIStroke")
	outline.Color = C.Ink
	outline.Thickness = 1.5
	outline:SetAttribute("PxThickness", 1.5)
	outline.Parent = numeral
	numeral.Parent = tile

	if not unlocked then
		-- The padlock, on a dark disc so it reads over any gun
		local disc = Instance.new("Frame")
		disc.Name = "Lock"
		disc.AnchorPoint = Vector2.new(0.5, 0.5)
		disc.Position = UDim2.fromScale(0.5, 0.5)
		disc.Size = UDim2.fromOffset(LOCK_DISC, LOCK_DISC)
		disc.BackgroundColor3 = C.Ink
		disc.BackgroundTransparency = 0.25
		disc.BorderSizePixel = 0
		disc.ZIndex = 6
		local round = Instance.new("UICorner")
		round.CornerRadius = UDim.new(1, 0)
		round.Parent = disc
		local lock = glyph("Padlock", "g_lock", LOCK_GLYPH, C.Gold)
		lock.ZIndex = 7
		lock.Parent = disc
		disc.Parent = tile
	end

	UiDraw.hoverable(tile, function()
		self:_pick(tier)
	end)
	return tile
end

-- The column's tiles taken down
function GunTierPickerController:_clearTiles()
	local column = self._column
	if not column then
		return
	end
	for _, child in column:GetChildren() do
		if child:IsA("GuiObject") then
			itemViewport.clear(child)
			child:Destroy()
		end
	end
end

-- The column over the tab, `count` tiles tall, at the hotbar's scale. False
-- while the slot is not laid out.
function GunTierPickerController:_place(count: number): boolean
	local slot, column, scale = self._slot, self._column, self._scale
	if not (slot and column and scale) then
		return false
	end
	local size = slot.AbsoluteSize
	local k = size.Y / SLOT
	if k <= 0 then
		return false
	end
	local height = count * SLOT + (count - 1) * PAD
	local x = slot.AbsolutePosition.X + size.X / 2 - SLOT * k / 2
	local y = slot.AbsolutePosition.Y - (TAB_GAP + TAB_H + COLUMN_GAP + height) * k
	-- Measured from the corner of the space the screen lays out in: Satchel's,
	-- whose insets it has -- in from the screen's edge on a phone with a notch
	local satchel = self._hotbar and self._hotbar:FindFirstAncestorOfClass("ScreenGui")
	local origin = if satchel then satchel.AbsolutePosition else Vector2.zero
	scale.Scale = k
	column.Size = UDim2.fromOffset(SLOT, height)
	column.Position = UDim2.fromOffset(math.round(x - origin.X), math.round(y - origin.Y))
	return true
end

-- Whether the tab is on the gun's slot, and on screen
function GunTierPickerController:_tabShown(): boolean
	local tab, slot = self._tab, self._slot
	return tab ~= nil and slot ~= nil and tab.Parent == slot and shown(tab)
end

function GunTierPickerController:_open()
	if self._isOpen or not self:_tabShown() then
		return
	end
	local gui = self:_screen()

	-- Built afresh each time: the tiers bought, the pass, the gun carried and
	-- the skins on the guns may all have changed since the last
	self:_clearTiles()
	local count = shownTiers()
	local top = reached()
	local held = carriedTier()
	for tier = 1, count do
		self:_makeTile(tier, count, top, held).Parent = self._column
	end
	if not self:_place(count) then
		self:_clearTiles()
		return
	end

	self._isOpen = true
	gui.Enabled = true
	self:_point(POINT_DOWN)
	-- Shut as the hotbar goes; kept on the tab while it moves
	self._openWatch = RunService.Heartbeat:Connect(function()
		if self:_tabShown() then
			self:_place(count)
		else
			self:_close()
		end
	end)
end

function GunTierPickerController:_close()
	if not self._isOpen then
		return
	end
	self._isOpen = false
	if self._openWatch then
		self._openWatch:Disconnect()
		self._openWatch = nil
	end
	if self._gui then
		self._gui.Enabled = false
	end
	self:_clearTiles()
	self:_point(POINT_UP)
end

--[=[
	A tile pressed: the column shuts, and a tier bought is asked of the server
	(GunsService), which swaps the gun. A tier not bought yet is refused here,
	with the error, and the one carried already asks nothing.
]=]
function GunTierPickerController:_pick(tier: number)
	self:_close()
	if tier > reached() then
		notifyError(lockedMessage(tier))
		return
	end
	if tier == carriedTier() or self._pending then
		return
	end
	self._pending = true
	pickRequest
		:Request(tier)
		:andThen(function(ok, why)
			self._pending = false
			if ok then
				return
			end
			if why == "locked" then
				notifyError(lockedMessage(tier))
			elseif why == "wait" then
				notifyError("Wait a moment before switching guns again.")
			else
				notifyError(("Can't switch to Gun Tier %s right now."):format(ROMAN[tier] or tostring(tier)))
			end
		end)
		:catch(function(err)
			self._pending = false
			warn("[GunTierPicker] the pick failed:", err)
		end)
end

function GunTierPickerController:onInit() end

function GunTierPickerController:onStart()
	task.spawn(function()
		local playerGui = LocalPlayer:WaitForChild("PlayerGui")
		local gui = playerGui:WaitForChild(SATCHEL_GUI, WAIT)
		local frame = gui and gui:WaitForChild("Backpack", 10)
		local hotbar = frame and frame:WaitForChild("Hotbar", 10)
		if not hotbar then
			warn(("[GunTierPicker] no %s (Satchel) hotbar in PlayerGui: no gun tier tab"):format(SATCHEL_GUI))
			return
		end
		self._hotbar = hotbar

		local function queue()
			self:_queue()
		end

		-- Satchel writes a tool's name in its slot as it fills or empties it
		local function watchLabel(label: Instance)
			if label.Name == "ToolName" and label:IsA("TextLabel") then
				label:GetPropertyChangedSignal("Text"):Connect(queue)
				queue()
			end
		end
		for _, descendant in hotbar:GetDescendants() do
			watchLabel(descendant)
		end
		hotbar.DescendantAdded:Connect(watchLabel)

		-- The gun given, taken, swapped, drawn or put away
		local function watchHolder(holder: Instance)
			holder.ChildAdded:Connect(function(child)
				if child:IsA("Tool") then
					queue()
				end
			end)
			holder.ChildRemoved:Connect(function(child)
				if child:IsA("Tool") then
					queue()
				end
			end)
			queue()
		end
		LocalPlayer.ChildAdded:Connect(function(child)
			if child:IsA("Backpack") then
				watchHolder(child)
			end
		end)
		local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
		if backpack then
			watchHolder(backpack)
		end
		LocalPlayer.CharacterAdded:Connect(watchHolder)
		if LocalPlayer.Character then
			watchHolder(LocalPlayer.Character)
		end
		LocalPlayer.CharacterRemoving:Connect(function()
			self:_close()
		end)

		-- A tier bought, or the pass, while open: shut, to open on what is now
		local function shut()
			self:_close()
		end
		LocalPlayer:GetAttributeChangedSignal(TIER_ATTRIBUTE):Connect(shut)
		LocalPlayer:GetAttributeChangedSignal(GunTierPassConfig.Attribute):Connect(shut)

		queue()
	end)
end

return GunTierPickerController
