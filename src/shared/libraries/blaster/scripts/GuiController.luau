local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Constants = shared("Constants")
local InputCategorizer = shared("InputCategorizer")
local disconnectAndClear = shared("disconnectAndClear")
local playSoundFromSource = shared("playSoundFromSource")
local reticleShapes = shared("reticleShapes")

local player = Players.LocalPlayer
local playerGui = player.PlayerGui
-- All three were children of this ModuleScript in the library as shipped. Nothing
-- is parented under a module here, so they sit under Ui with the rest of what
-- this controller draws -- the hitmarker included, since it is the reticle's own
-- feedback sound rather than anything the world plays.
local blasterUi = ReplicatedStorage.Assets.Blaster.Ui
local blasterGuiTemplate = blasterUi.BlasterGui
local reticleGuiTemplate = blasterUi.ReticleGui
local hitmarkerSound = blasterUi.Hitmarker
local audioTarget = SoundService.Audio.Busses.UI.AudioCompressor

local AMMO_TEXT_FORMAT_STRING = `<font transparency="0.5">%s</font>%s`

-- Where the HUD wants the ammo box's bottom right corner, its rim included,
-- in screen space (AbsolutePosition's): on the player card's top right corner,
-- a little over it. GameHud sets it on PlayerGui; never on a touch screen.
local AMMO_CORNER = "AmmoBoxCorner"
-- And on a touch screen, where the HUD wants its bottom LEFT corner: on the
-- health and armour bars at the bottom left (the user, 11-23), a little over
-- them. Without it, the box goes to the middle over the hotbar.
local AMMO_CORNER_TOUCH = "AmmoBoxCornerTouch"
-- Tries at moving the box by what it was measured to miss by (settle), each
-- time it is put somewhere: each lands it closer, and within a pixel it stops
local SETTLE_TRIES = 6
-- What boxes were last measured to miss by, in their own (scaled) pixels --
-- the engine's doing, the same for every box this session, so the next gun's
-- box starts out where it should be. Put by its right edge on a computer, and
-- by its left on a touch screen, each misses its own way.
local trim = Vector2.zero
local trimLeft = Vector2.zero

-- The whole box drawn at this share of the template's size (its UIScale)
local AMMO_BOX_SCALE = 0.6

-- The gun on the box's left, in the template's pixels (so at AMMO_BOX_SCALE on
-- screen): its 3D model as the hotbar shows it, in a slot wide for a long gun,
-- and big in it -- its camera narrowed till the gun fills the slot, with
-- GUN_ROOM to spare for its turn as it is drawn
local GUN_VIEW = Vector2.new(130, 64)
local GUN_ROOM = 1.12

-- On a touch screen the box is lower, and of one width whatever the count, with
-- the next-gun card standing on it as wide as it is (GunUnlockController; the
-- user, 12-07: "you can decrease the height of the ammo frame", "also make the
-- same width as the ammo frame for mobile"). In the template's pixels: the
-- gun's slot as tall as the ammo's labels (40), the padding over and under
-- them, and the box's width -- what a two-digit magazine (Tiers I, II and IV)
-- takes with the count's digits in a slot as wide as DIGIT_W each, the widest
-- digit at the count's size (0 and 8 are 21 in BuilderSans ExtraBold). A
-- narrower gun's sits in the middle of it; beside Tier V's three digits the
-- gun's slot is narrower (gunRoom), and no next gun is offered then.
local GUN_VIEW_TOUCH = Vector2.new(130, 40)
local BOX_PAD_TOUCH = 6
local BOX_W_TOUCH = 236
local DIGIT_W = 22
-- That box's size on screen, its rim included, said on PlayerGui for the card
local AMMO_SIZE_TOUCH = "AmmoBoxSizeTouch"
-- How wide the HUD wants it there, its rim included, in screen pixels: as wide
-- as the health bar it stands on, from the heart's left edge to the bar's right
-- end (GameHud; the user, 12-07: "make the same width as hp bar"). The whole box
-- is drawn at the scale that makes it so (its UIScale, updateScale) -- its gun
-- and numbers too, as the bar's words go with the HUD's scale -- kept within
-- FIT_SCALE. Till the HUD says it, the box is drawn at AMMO_BOX_SCALE.
local AMMO_WIDTH_TOUCH = "AmmoBoxWidthTouch"
local FIT_SCALE = NumberRange.new(0.25, 1)
-- The count's "/size" is in this font (dress), measured for gunRoom
local NUMBERS_FONT = Enum.Font.BuilderSansExtraBold

-- How far the box's rim (dress) reaches out past its edge, in screen pixels
local function rimReach(box: GuiObject, scale: number): number
	local rim = box:FindFirstChildOfClass("UIStroke")
	return if rim and rim.Enabled then rim.Thickness * scale else 0
end

-- The hotbar's own 3D views (itemViewport), looked up when first wanted: it
-- lives with the client's systems, and this library is required from shared code
local function itemViewport()
	local ok, module = pcall(shared, "itemViewport")
	return if ok then module else nil
end

--[=[
	The gun on the box's left as the hotbar shows it: its model, in the skin
	the server put on it, framed by a camera of its own (itemViewport), in a
	slot `slot` big (GUN_VIEW, or GUN_VIEW_TOUCH on a touch screen). Over the
	old icon, which stays under it should the gun have no model to show.
]=]
local function showGun(blasterGui: ScreenGui, blaster: Tool, slot: Vector2)
	local box = blasterGui:FindFirstChild("Blaster")
	local icon = box and box:FindFirstChild("IconLabel")
	if not (icon and icon:IsA("ImageLabel")) then
		return
	end
	icon.Size = UDim2.fromOffset(slot.X, slot.Y)
	icon.ScaleType = Enum.ScaleType.Fit

	local views = itemViewport()
	if not views then
		return
	end
	-- Its still picture, cropped to the gun (itemViewport.still), where it has
	-- one: no live view to pay for every frame the gun is out
	if views.still(icon, blaster, true) then
		return
	end
	-- Its own viewport, filling the slot: itemViewport draws into the one it finds
	local view = icon:FindFirstChild("ItemView")
	if not view then
		view = Instance.new("ViewportFrame")
		view.Name = "ItemView"
		view.Size = UDim2.fromScale(1, 1)
		view.BackgroundTransparency = 1
		view.ZIndex = icon.ZIndex + 1
		view.Parent = icon
	end
	views.tool(icon, blaster)
	-- Drawn: the flat icon under it goes; nothing to draw, the icon stays
	icon.ImageTransparency = if #view:GetChildren() > 0 then 1 else 0

	-- Bigger than the hotbar's own fit (a sphere round the gun, sized to the
	-- slot's height): the camera narrowed till the gun's box fills the slot,
	-- across its width or down its height, whichever is reached first
	local camera = view.CurrentCamera
	local model = view:FindFirstChildWhichIsA("Model")
	if not (camera and model) then
		return
	end
	local frame, size = model:GetBoundingBox()
	local aspect = slot.X / slot.Y
	local across, down = 0, 0
	for _, x in { -0.5, 0.5 } do
		for _, y in { -0.5, 0.5 } do
			for _, z in { -0.5, 0.5 } do
				local seen = camera.CFrame:PointToObjectSpace(frame * Vector3.new(size.X * x, size.Y * y, size.Z * z))
				local depth = -seen.Z
				if depth > 1e-3 then
					across = math.max(across, math.abs(seen.X) / depth)
					down = math.max(down, math.abs(seen.Y) / depth)
				end
			end
		end
	end
	local reach = math.max(down, across / aspect) * GUN_ROOM
	if reach > 0 then
		camera.FieldOfView = math.deg(2 * math.atan(reach))
	end
end

-- Critical hits: gold over the hitmarker's own colour, and a bigger burst
-- (BURST_CRITICAL). The number is drawn on the target by RenderDamage; this is
-- the confirmation at the centre of the screen.
local CRITICAL_COLOR = Color3.fromRGB(255, 196, 40)
local CRITICAL_PITCH = 1.4
local NEUTRAL = Color3.new(1, 1, 1)

-- A hit: the red X's arms start closed together in the middle and fly apart
-- as the X slowly fades (burst). Closed is BURST_CLOSED pixels in from where
-- they rest -- the place's X rests with their inner ends 10 px off the middle,
-- so 1 px off it then -- and they fly out to BURST pixels past where they rest
-- (BURST_CRITICAL for a critical hit), fast at first and slowing: 1 - 1/e of
-- the way in BURST_TIME seconds. The X fades out evenly over HITMARKER_FADE
-- seconds. Every hit closes it again, so a stream of hits beats.
local BURST_CLOSED = 9
local BURST = 6
local BURST_CRITICAL = 12
local BURST_TIME = 0.12
local HITMARKER_FADE = 0.5

-- With every shot the reticle's arms jump out from the middle and ease back
-- (kick): KICK_PER_RECOIL pixels times the square root of how far the gun
-- climbs (its recoilMax.Y), kept within KICK_LEAST..KICK_MOST -- about 3 for
-- the T4/T5 guns (7), 6 for T1/T2 (20), 12 for T3 (200) and 2 for the tesla
-- gun (none). Shots faster than it settles push it further out, never past
-- SPREAD_MOST. It comes back to 1/e of the way out every SPREAD_RETURN
-- seconds: home in about a sixth of a second after a T1/T2 shot.
local KICK_PER_RECOIL = 1.25
local KICK_LEAST = 2
local KICK_MOST = 12
local SPREAD_MOST = 16
local SPREAD_RETURN = 0.07

-- A cross's arms (the reticle's, the hitmarker's): each with where it rests and
-- the way out from the middle it is set off to, so any shape of either moves;
-- a piece in the middle stays put. Set off by scale (the template's arms, on
-- the cross's edges) or by pixels (reticleShapes', round its middle) -- the
-- cross is sized in pixels, so both come to pixels.
local function armsOf(cross: Instance?): { any }
	local arms = {}
	if cross and cross:IsA("GuiObject") then
		local across = cross.Size
		for _, arm in cross:GetChildren() do
			if arm:IsA("GuiObject") then
				local at = arm.Position
				local away = Vector2.new(
					(at.X.Scale - 0.5) * across.X.Offset + at.X.Offset,
					(at.Y.Scale - 0.5) * across.Y.Offset + at.Y.Offset
				)
				if away.Magnitude > 0.5 then
					table.insert(arms, { arm = arm, home = at, out = away.Unit })
				end
			end
		end
	end
	return arms
end

-- `arms` (armsOf) pushed out `by` pixels from where they rest, to the whole
-- pixel so their thin lines are not blended across two
local function pushArms(arms: { any }, by: number)
	for _, entry in arms do
		local position = entry.home + UDim2.fromOffset(math.round(entry.out.X * by), math.round(entry.out.Y * by))
		if entry.arm.Position ~= position then
			entry.arm.Position = position
		end
	end
end

local GuiController = {}
GuiController.__index = GuiController

-- The game HUD's look (the lobby's, ReplicatedStorage.Shared.ui): dark wood
-- with a thin gold rim, cream numbers outlined in ink
local WOOD = Color3.fromRGB(30, 18, 11)
local RIM = Color3.fromRGB(200, 160, 92)
local CREAM = Color3.fromRGB(250, 222, 176)
local MUTED = Color3.fromRGB(190, 142, 108)
local INK = Color3.fromRGB(14, 8, 4)
local NUMBERS = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)

-- Dresses a fresh copy of the ammo box (Ui.BlasterGui) in that look. Only
-- colours, fonts and outlines: its layout and labels stay as the template has them.
local function dress(blasterGui: ScreenGui)
	local box = blasterGui:FindFirstChild("Blaster")
	if not (box and box:IsA("GuiObject")) then
		return
	end
	box.BackgroundColor3 = WOOD
	box.BackgroundTransparency = 0.12
	local corner = box:FindFirstChildOfClass("UICorner")
	if corner then
		corner.CornerRadius = UDim.new(0, 12)
	end
	local rim = box:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Color = RIM
	rim.Thickness = 2
	rim.Transparency = 0.15
	rim.Parent = box

	local ammo = box:FindFirstChild("Ammo")
	for _, name in { "AmmoLabel", "MagazineLabel" } do
		local label = ammo and ammo:FindFirstChild(name)
		if label and label:IsA("TextLabel") then
			label.FontFace = NUMBERS
			label.TextColor3 = if name == "AmmoLabel" then CREAM else MUTED
			label.TextStrokeColor3 = INK
			label.TextStrokeTransparency = 0.35
		end
	end
end

function GuiController.new(blaster: Tool)
	local magazineSize = blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)
	local leadingZeros = #tostring(magazineSize)

	local blasterGui = blasterGuiTemplate:Clone()
	dress(blasterGui)
	blasterGui.Blaster.IconLabel.Image = blaster.TextureId
	-- The gun itself on the left, as in the hotbar: drawn once the box is
	-- shaped for the screen (shapeBox, from initialize)
	-- A magazine of 0 is a gun that never runs out (the Tesla gun): nothing to
	-- count against, so no "/size" after the ammo
	local magazineLabel = blasterGui.Blaster.Ammo.MagazineLabel
	if type(magazineSize) == "number" and magazineSize > 0 then
		magazineLabel.Text = `/{magazineSize}`
	else
		magazineLabel.Text = ""
		magazineLabel.Visible = false
	end
	-- Shown only while the blaster is drawn, so UIController leaves it alone
	blasterGui:SetAttribute("ManualEnable", true)
	blasterGui.Enabled = false
	blasterGui.Parent = playerGui

	local reticleGui = reticleGuiTemplate:Clone()
	reticleGui:SetAttribute("ManualEnable", true)
	reticleGui.Enabled = false
	reticleGui.Parent = playerGui
	-- Shaped for the gun's tier (reticleShapes); the Tesla gun keeps the cross
	reticleShapes.build(reticleGui:FindFirstChild("Reticle"), reticleShapes.tierOf(blaster))

	-- The X fades out evenly as its arms fly apart (burst). It is no longer
	-- shrunk in from twice its size, the way it came in while its arms stood still.
	local transparencyTweenInfo = TweenInfo.new(HITMARKER_FADE, Enum.EasingStyle.Linear)
	local hitmarkerTransparencyTween =
		TweenService:Create(reticleGui.Hitmarker, transparencyTweenInfo, { GroupTransparency = 1 })

	local self = {
		blaster = blaster,
		blasterGui = blasterGui,
		reticleGui = reticleGui,
		-- Where each of the reticle's frames sits when aimed through the middle,
		-- so setPointer can move them off it and back
		reticleHomes = {},
		onUi = false,
		hitmarkerTransparencyTween = hitmarkerTransparencyTween,
		-- The reticle's arms, how far out they are kicked in pixels, and what
		-- eases them back while they are out (kick)
		arms = armsOf(reticleGui:FindFirstChild("Reticle")),
		spread = 0,
		spreading = nil :: RBXScriptConnection?,
		-- The hitmarker's arms, how far the last hit bursts them and when it
		-- landed, and what moves them while it shows (burst)
		hitArms = armsOf(reticleGui:FindFirstChild("Hitmarker")),
		burstSize = 0,
		burstAt = 0,
		bursting = nil :: RBXScriptConnection?,
		enabled = false,
		leadingZeros = leadingZeros,
		ammo = 0,
		reloading = false,
		-- The slot the gun was last drawn in (showGun), nil till it is
		slot = nil :: Vector2?,
		-- How wide the box is drawn, rim and all, in screen pixels, while it
		-- stands on the HUD's health bar on a touch screen (shapeBox)
		fitWidth = nil :: number?,
		-- Moves made by settle since the box was last put anywhere, and
		-- whether a measuring is already waiting for the next frame
		settling = 0,
		settleQueued = false,
		connections = {},
	}
	setmetatable(self, GuiController)
	self:initialize()
	return self
end

function GuiController:initialize()
	table.insert(
		self.connections,
		self.blasterGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
			self:updateScale()
			-- Where it goes is said in screen pixels: with a new scale, again
			self:updateAlignment()
		end)
	)

	table.insert(
		self.connections,
		InputCategorizer.lastInputCategoryChanged:Connect(function()
			self:updateAlignment()
		end)
	)

	-- The HUD's player card in the corner growing or going: the box stands on it
	-- -- or on a touch screen, its health and armour bars at the bottom left,
	-- as wide as the health bar
	for _, attribute in { AMMO_CORNER, AMMO_CORNER_TOUCH, AMMO_WIDTH_TOUCH } do
		table.insert(
			self.connections,
			playerGui:GetAttributeChangedSignal(attribute):Connect(function()
				self:updateAlignment()
			end)
		)
	end
	-- Drawn where it was put, moved or resized: where it really is, checked
	for _, property in { "AbsolutePosition", "AbsoluteSize" } do
		table.insert(
			self.connections,
			self.blasterGui.Blaster:GetPropertyChangedSignal(property):Connect(function()
				self:settle()
			end)
		)
	end

	-- A new skin put on the gun (the shop): the model on the box wears it too
	table.insert(
		self.connections,
		self.blaster:GetAttributeChangedSignal("SkinTexture"):Connect(function()
			showGun(self.blasterGui, self.blaster, self.slot or GUN_VIEW)
		end)
	)

	-- The reticle steps aside while the hitmarker is up, so the two never stack
	-- in the middle of the screen. Hidden by showHitmarker / showCritical, and
	-- brought back only when the hitmarker's fade-out tween runs to completion:
	-- a fade cut short by the next hit is Cancelled, not Completed, so under
	-- sustained fire the reticle stays away until the last hitmarker has gone.
	local reticle = self.reticleGui:FindFirstChild("Reticle")
	if reticle and reticle:IsA("GuiObject") then
		self.reticle = reticle
		table.insert(
			self.connections,
			self.hitmarkerTransparencyTween.Completed:Connect(function(playbackState)
				-- Not while aiming down the sights, which keeps it away too (setAiming)
				if playbackState == Enum.PlaybackState.Completed then
					reticle.Visible = not self.aiming
				end
			end)
		)
	else
		warn("GuiController: ReticleGui has no Reticle to hide while the hitmarker shows")
	end

	for _, child in self.reticleGui:GetChildren() do
		if child:IsA("GuiObject") then
			self.reticleHomes[child] = child.Position
		end
	end

	self:updateScale()
	self:updateAlignment()
end

--[=[
	Aiming down the sights: the reticle steps aside, as the top of the gun is
	what is aimed with now. Hitmarkers still show. Back when aiming stops --
	unless a hitmarker is still fading, which brings it back itself.
]=]
function GuiController:setAiming(aiming: boolean)
	self.aiming = aiming
	if not self.reticle then
		return
	end
	if aiming then
		self.reticle.Visible = false
	elseif self.hitmarkerTransparencyTween.PlaybackState ~= Enum.PlaybackState.Playing then
		self.reticle.Visible = true
	end
end

--[=[
	Where the reticle is drawn: on `point`, in viewport pixels with the top bar
	included (as the mouse is measured), or back in the middle with none. Hit
	markers go with it, so a hit is confirmed where it was aimed.

	`onUi` puts it away while the mouse is on a button, where the aiming dot is
	the pointer instead (DotController).

	Called every frame in third person by ThirdPersonAimController.
]=]
function GuiController:setPointer(point: Vector2?, onUi: boolean)
	self.onUi = onUi
	local shown = self.enabled and not onUi
	if self.reticleGui.Enabled ~= shown then
		self.reticleGui.Enabled = shown
	end

	local offset = Vector2.zero
	if point then
		local inset = if self.reticleGui.IgnoreGuiInset then Vector2.zero else GuiService:GetGuiInset()
		offset = point - inset - self.reticleGui.AbsoluteSize / 2
		-- Whole pixels, so its thin lines are not blended across two
		offset = Vector2.new(math.floor(offset.X), math.floor(offset.Y))
	end

	for child, home in self.reticleHomes do
		local position = home + UDim2.fromOffset(offset.X, offset.Y)
		if child.Position ~= position then
			child.Position = position
		end
	end
end

function GuiController:updateScale()
	-- Update UI size. This is the same logic used by the default touch controls
	local minScreenSize = math.min(self.blasterGui.AbsoluteSize.X, self.blasterGui.AbsoluteSize.Y)
	local isSmallScreen = minScreenSize < Constants.UI_SMALL_SCREEN_THRESHOLD
	-- AMMO_BOX_SCALE everywhere, and no bigger on a small screen
	local scale = if isSmallScreen then math.min(Constants.UI_SMALL_SCREEN_SCALE, AMMO_BOX_SCALE) else AMMO_BOX_SCALE
	-- Standing on the HUD's health bar on a touch screen: whatever scale draws
	-- its one width (BOX_W_TOUCH) and its rim as wide as that bar (shapeBox)
	if self.fitWidth then
		local rim = self.blasterGui.Blaster:FindFirstChildOfClass("UIStroke")
		local thickness = if rim and rim.Enabled then rim.Thickness else 0
		scale = math.clamp(self.fitWidth / (BOX_W_TOUCH + 2 * thickness), FIT_SCALE.Min, FIT_SCALE.Max)
	end
	if self.blasterGui.UIScale.Scale ~= scale then
		self.blasterGui.UIScale.Scale = scale
	end
end

--[=[
	What the box's one width on a touch screen (BOX_W_TOUCH) leaves the gun
	beside the count, in the template's pixels: less the box's padding at
	either side and the gap between the two, the count's slot (DIGIT_W a
	digit) and the "/size" after it, as wide as its words are at its size --
	whether or not that shows (an endless gun's does not), so the gun is the
	same size either way.
]=]
function GuiController:gunRoom(): number
	local box = self.blasterGui.Blaster
	local room = BOX_W_TOUCH - self.leadingZeros * DIGIT_W
	local padding = box:FindFirstChildOfClass("UIPadding")
	if padding then
		room -= padding.PaddingLeft.Offset + padding.PaddingRight.Offset
	end
	local list = box:FindFirstChildOfClass("UIListLayout")
	if list then
		room -= list.Padding.Offset
	end
	local magazine = box.Ammo.MagazineLabel
	if magazine.Text ~= "" then
		room -= TextService:GetTextSize(magazine.Text, magazine.TextSize, NUMBERS_FONT, Vector2.new(1e4, 1e4)).X
	end
	return room
end

--[=[
	The box shaped for where it stands: on the HUD's health and armour bars on
	a touch screen, lower and of one width (GUN_VIEW_TOUCH, BOX_PAD_TOUCH,
	BOX_W_TOUCH), drawn as wide as the health bar (AmmoBoxWidthTouch), its
	size said on PlayerGui (AmmoBoxSizeTouch) for the next-gun card standing
	on it; anywhere else as the template has it. The gun drawn again when
	its slot changes.
]=]
function GuiController:shapeBox(touch: boolean)
	local box = self.blasterGui.Blaster
	local shape = blasterGuiTemplate.Blaster
	local padding = box:FindFirstChildOfClass("UIPadding")
	local templatePadding = shape:FindFirstChildOfClass("UIPadding")
	if padding and templatePadding then
		padding.PaddingTop = if touch then UDim.new(0, BOX_PAD_TOUCH) else templatePadding.PaddingTop
		padding.PaddingBottom = if touch then UDim.new(0, BOX_PAD_TOUCH) else templatePadding.PaddingBottom
	end
	-- On a touch screen as wide as the health bar it stands on, at whatever
	-- scale that takes (updateScale): BOX_W_TOUCH across whatever is in it,
	-- the gun's slot made to fit beside the count (gunRoom). Till the HUD
	-- says how wide, that width is its least, AutomaticSize widening it for more.
	local width = playerGui:GetAttribute(AMMO_WIDTH_TOUCH)
	local fitted = touch and type(width) == "number" and width > 0
	self.fitWidth = if fitted then width else nil
	self:updateScale()
	box.Size = if touch then UDim2.fromOffset(BOX_W_TOUCH, 0) else shape.Size
	box.AutomaticSize = if fitted then Enum.AutomaticSize.Y else shape.AutomaticSize
	-- The count's digits in a slot as wide as the most of them take, so the
	-- box keeps its width as the count runs down
	local count = box.Ammo.AmmoLabel
	local countSize = shape.Ammo.AmmoLabel.Size
	count.Size = if touch
		then UDim2.new(countSize.X.Scale, self.leadingZeros * DIGIT_W, countSize.Y.Scale, countSize.Y.Offset)
		else countSize

	local slot = if touch then GUN_VIEW_TOUCH else GUN_VIEW
	if fitted then
		local across = math.clamp(math.floor(self:gunRoom()), GUN_VIEW_TOUCH.Y, GUN_VIEW_TOUCH.X)
		slot = Vector2.new(across, GUN_VIEW_TOUCH.Y)
	end
	-- Should the count still take more than reckoned, the gun's slot gives
	-- way, rather than the box reaching past the bar
	local icon = box:FindFirstChild("IconLabel")
	if icon then
		local flex = icon:FindFirstChildOfClass("UIFlexItem")
		if fitted and not flex then
			flex = Instance.new("UIFlexItem")
			flex.Parent = icon
		end
		if flex then
			flex.FlexMode = if fitted then Enum.UIFlexMode.Shrink else Enum.UIFlexMode.None
		end
	end
	if self.slot ~= slot then
		self.slot = slot
		showGun(self.blasterGui, self.blaster, slot)
	end

	if touch then
		local scale = math.max(self.blasterGui.UIScale.Scale, 0.1)
		local reach = rimReach(box, scale)
		local size = Vector2.new(BOX_W_TOUCH, GUN_VIEW_TOUCH.Y + 2 * BOX_PAD_TOUCH) * scale
			+ Vector2.new(2 * reach, 2 * reach)
		if playerGui:GetAttribute(AMMO_SIZE_TOUCH) ~= size then
			playerGui:SetAttribute(AMMO_SIZE_TOUCH, size)
		end
	end
end

function GuiController:updateAlignment()
	local lastInputCategory = InputCategorizer.getLastInputCategory()
	if lastInputCategory == InputCategorizer.InputCategory.Touch then
		-- At the bottom left, standing on the HUD's health and armour bars there
		-- (AmmoBoxCornerTouch), checked once drawn (settle)
		local corner = playerGui:GetAttribute(AMMO_CORNER_TOUCH)
		if typeof(corner) == "Vector2" then
			self:shapeBox(true)
			self.settling = 0
			self:placeBoxLeft(corner)
			return
		end
		self:shapeBox(false)
		-- Align the blaster UI to the center of the screen, since the touch controls cover the bottom right corner
		self.blasterGui.Blaster.AnchorPoint = Vector2.new(0.5, 1)
		-- Slight vertical offset to account for the backpack UI
		self.blasterGui.Blaster.Position = UDim2.new(0.5, 0, 1, -65)
	else
		-- In the bottom right corner, standing on the HUD's player card there:
		-- its corner on the spot GameHud names (AmmoBoxCorner), checked once
		-- drawn (settle)
		self:shapeBox(false)
		self.settling = 0
		local corner = playerGui:GetAttribute(AMMO_CORNER)
		if typeof(corner) == "Vector2" then
			self:placeBox(corner)
		else
			self.blasterGui.Blaster.AnchorPoint = Vector2.new(1, 1)
			self.blasterGui.Blaster.Position = UDim2.fromScale(1, 1)
		end
	end
end

--[=[
	The box's bottom right corner, rim and all, on `corner` (screen space),
	worked out by the template's own rules: its screen's UIScale shrinks the
	box's offsets and the screen's padding with it, from that screen's own
	bottom right corner -- its safe area, which can stop short of the window's
	(the HUD's screen goes to the edge). Plus what boxes were last measured to
	miss by (trim).
]=]
function GuiController:placeBox(corner: Vector2)
	local gui = self.blasterGui
	local box = gui.Blaster
	local scale = math.max(gui.UIScale.Scale, 0.1)
	local padding = gui:FindFirstChildOfClass("UIPadding")
	local pad = if padding then Vector2.new(padding.PaddingRight.Offset, padding.PaddingBottom.Offset) else Vector2.zero
	local reach = rimReach(box, scale)
	-- How far in from the screen's corner the box's own corner goes, in screen pixels
	local away = gui.AbsolutePosition + gui.AbsoluteSize - corner + Vector2.new(reach, reach)
	local offset = pad - away / scale + trim
	box.AnchorPoint = Vector2.new(1, 1)
	box.Position = UDim2.new(1, math.round(offset.X), 1, math.round(offset.Y))
end

--[=[
	The box's bottom LEFT corner, rim and all, on `corner` (screen space): on
	a touch screen, standing on the HUD's health and armour bars. As placeBox,
	from its screen's bottom left corner, the padding on that side, and its own
	trim (trimLeft).
]=]
function GuiController:placeBoxLeft(corner: Vector2)
	local gui = self.blasterGui
	local box = gui.Blaster
	local scale = math.max(gui.UIScale.Scale, 0.1)
	local padding = gui:FindFirstChildOfClass("UIPadding")
	local pad = if padding then Vector2.new(padding.PaddingLeft.Offset, padding.PaddingBottom.Offset) else Vector2.zero
	local reach = rimReach(box, scale)
	-- How far in from the screen's left edge, and up from its bottom, the box's
	-- own bottom left corner goes, in screen pixels
	local inward = corner.X + reach - gui.AbsolutePosition.X
	local up = gui.AbsolutePosition.Y + gui.AbsoluteSize.Y - corner.Y + reach
	local offset = Vector2.new(inward / scale - pad.X, pad.Y - up / scale) + trimLeft
	box.AnchorPoint = Vector2.new(0, 1)
	box.Position = UDim2.new(0, math.round(offset.X), 1, math.round(offset.Y))
end

--[=[
	Where the box really drew, against the HUD's spot for it (AmmoBoxCorner):
	moved by what it missed by, until within a pixel -- SETTLE_TRIES moves at
	most each time it is put anywhere. What the engine makes of a UIScale and
	a padding on a whole screen, and of that screen's insets, is measured here
	rather than assumed. Only while drawn: a hidden screen is not laid out.

	Measured on the next frame, once whatever moved it has been laid out --
	once however many changes asked, so one miss is never taken off twice.
]=]
function GuiController:settle()
	if self.settleQueued then
		return
	end
	self.settleQueued = true
	task.delay(0, function()
		self.settleQueued = false
		self:settleNow()
	end)
end

function GuiController:settleNow()
	if not self.enabled or self.settling >= SETTLE_TRIES then
		return
	end
	local box = self.blasterGui.Blaster
	local scale = math.max(self.blasterGui.UIScale.Scale, 0.1)
	local reach = rimReach(box, scale)
	if InputCategorizer.getLastInputCategory() == InputCategorizer.InputCategory.Touch then
		-- On a touch screen, by its bottom left corner (placeBoxLeft)
		local corner = playerGui:GetAttribute(AMMO_CORNER_TOUCH)
		if typeof(corner) ~= "Vector2" or box.AbsoluteSize.X <= 0 then
			return
		end
		local drawn = box.AbsolutePosition
		local miss = corner - Vector2.new(drawn.X - reach, drawn.Y + box.AbsoluteSize.Y + reach)
		if math.abs(miss.X) < 1 and math.abs(miss.Y) < 1 then
			return
		end
		self.settling += 1
		trimLeft += miss / scale
		self:placeBoxLeft(corner)
		return
	end
	local corner = playerGui:GetAttribute(AMMO_CORNER)
	if typeof(corner) ~= "Vector2" or box.AbsoluteSize.X <= 0 then
		return
	end
	local miss = corner - (box.AbsolutePosition + box.AbsoluteSize + Vector2.new(reach, reach))
	if math.abs(miss.X) < 1 and math.abs(miss.Y) < 1 then
		return
	end
	self.settling += 1
	trim += miss / scale
	self:placeBox(corner)
end

function GuiController:updateAmmoText()
	local zeroText = ""
	local ammoText = ""

	if self.reloading then
		zeroText = string.rep("-", self.leadingZeros)
	else
		ammoText = tostring(self.ammo)
		local numZeros = self.leadingZeros - #ammoText
		if numZeros > 0 then
			-- Add leading zeros to the ammo text, using rich text to give them a higher transparency
			zeroText = string.rep("0", numZeros)
		end
	end

	self.blasterGui.Blaster.Ammo.AmmoLabel.Text = string.format(AMMO_TEXT_FORMAT_STRING, zeroText, ammoText)
end

function GuiController:setAmmo(ammo: number)
	self.ammo = ammo
	self:updateAmmoText()
end

function GuiController:setReloading(reloading: boolean)
	self.reloading = reloading
	self:updateAmmoText()
end

--[=[
	A gun that never runs out (the Infinite Ammo pass): no "/size" after the
	ammo, which reads "inf", the way the Tesla gun's does. Without it, the
	"/size" is back for a gun that has a magazine.
]=]
function GuiController:setEndless(endless: boolean)
	local magazineSize = self.blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)
	self.blasterGui.Blaster.Ammo.MagazineLabel.Visible = not endless
		and type(magazineSize) == "number"
		and magazineSize > 0
end

--[=[
	A shot: the reticle's arms jump out from the middle and ease back home, by
	more the harder the gun climbs -- the quick, light guns a pulse a shot, the
	heavy ones a punch (KICK_PER_RECOIL). Hidden behind a hitmarker or while
	aiming down the sights it kicks all the same, so it is where it should be
	when it shows again.
]=]
function GuiController:kick()
	if #self.arms == 0 then
		return
	end
	local recoil = self.blaster:GetAttribute(Constants.RECOIL_MAX_ATTRIBUTE)
	local climb = if typeof(recoil) == "Vector2" then math.abs(recoil.Y) else 0
	local kick = math.clamp(KICK_PER_RECOIL * math.sqrt(climb), KICK_LEAST, KICK_MOST)
	self.spread = math.min(self.spread + kick, SPREAD_MOST)
	self:placeArms()

	if not self.spreading then
		self.spreading = RunService.RenderStepped:Connect(function(deltaTime: number)
			self.spread *= math.exp(-deltaTime / SPREAD_RETURN)
			if self.spread < 0.5 then
				self:settleArms()
			else
				self:placeArms()
			end
		end)
	end
end

-- The reticle's arms where the spread puts them
function GuiController:placeArms()
	pushArms(self.arms, self.spread)
end

-- The reticle's arms home, with nothing left to ease
function GuiController:settleArms()
	self.spread = 0
	if self.spreading then
		self.spreading:Disconnect()
		self.spreading = nil
	end
	self:placeArms()
end

--[=[
	A hit: the red X's arms closed together in the middle, then flying apart
	to `size` pixels past where they rest -- fast at first and slowing -- as
	the X fades (BURST). Every hit closes it again.
]=]
function GuiController:burst(size: number)
	if #self.hitArms == 0 then
		return
	end
	self.burstSize = size
	self.burstAt = os.clock()
	pushArms(self.hitArms, -BURST_CLOSED)

	if not self.bursting then
		self.bursting = RunService.RenderStepped:Connect(function()
			local age = os.clock() - self.burstAt
			if age >= HITMARKER_FADE then
				self:endBurst()
			else
				local flown = 1 - math.exp(-age / BURST_TIME)
				pushArms(self.hitArms, -BURST_CLOSED + (self.burstSize + BURST_CLOSED) * flown)
			end
		end)
	end
end

-- The X's arms home (it has faded), with nothing left to move
function GuiController:endBurst()
	if self.bursting then
		self.bursting:Disconnect()
		self.bursting = nil
	end
	pushArms(self.hitArms, 0)
end

function GuiController:showHitmarker()
	-- Slightly delay the hitmarker sound so it doesn't overlap the shooting sound
	task.delay(Constants.HITMARKER_SOUND_DELAY, function()
		playSoundFromSource(hitmarkerSound, audioTarget)
	end)

	if self.hitmarkerTransparencyTween.PlaybackState == Enum.PlaybackState.Playing then
		self.hitmarkerTransparencyTween:Cancel()
	end

	-- Back to its own colour: a crit tints the hitmarker, and without this
	-- every hit after one would keep wearing its colour
	self.reticleGui.Hitmarker.GroupColor3 = NEUTRAL
	self.reticleGui.Hitmarker.GroupTransparency = 0

	-- Out of the way until this hitmarker has fully faded
	if self.reticle then
		self.reticle.Visible = false
	end

	self:burst(BURST)
	self.hitmarkerTransparencyTween:Play()
end

--[=[
	Says that the last shot was a critical hit.

	The hitmarker goes gold and bursts further (BURST_CRITICAL), with the hit
	sound pitched up. The number itself is drawn on the target by RenderDamage, where
	the player is already looking for damage -- this is the confirmation at the
	centre of the screen, and the only feedback left if the target died on the
	shot and took its number with it.

	Arrives a round trip after the ordinary hitmarker, since the roll happens on
	the server, so it reads as the hit landing and then being confirmed as a
	crit rather than as a separate event.
]=]
function GuiController:showCritical(damage: number?)
	local hitmarker = self.reticleGui.Hitmarker

	if self.hitmarkerTransparencyTween.PlaybackState == Enum.PlaybackState.Playing then
		self.hitmarkerTransparencyTween:Cancel()
	end

	hitmarker.GroupColor3 = CRITICAL_COLOR
	hitmarker.GroupTransparency = 0

	if self.reticle then
		self.reticle.Visible = false
	end

	self:burst(BURST_CRITICAL)
	self.hitmarkerTransparencyTween:Play()

	task.delay(Constants.HITMARKER_SOUND_DELAY, function()
		-- Same sound, pitched up: a crit should sound like the hit it is, only
		-- sharper
		local sound = hitmarkerSound:Clone()
		sound.PlaybackSpeed = CRITICAL_PITCH
		playSoundFromSource(sound, audioTarget)
		task.delay(sound.TimeLength + 1, function()
			sound:Destroy()
		end)
	end)
end

function GuiController:enable()
	if self.enabled then
		return
	end
	self.enabled = true
	self.blasterGui.Enabled = true
	self.reticleGui.Enabled = not self.onUi
	-- Laid out on the next frame: where it really drew is checked then
	self.settling = 0
	self:settle()
	-- The gun on the box gives a quick turn as it is drawn, as in the hotbar
	local views = itemViewport()
	local icon = self.blasterGui.Blaster:FindFirstChild("IconLabel")
	if views and icon then
		views.flourish(icon)
	end

	UserInputService.MouseIconEnabled = false
end

function GuiController:disable()
	if not self.enabled then
		return
	end
	self.enabled = false
	self.blasterGui.Enabled = false
	self.reticleGui.Enabled = false
	-- Put away mid-kick or mid-burst: drawn again at rest
	self:settleArms()
	self:endBurst()

	UserInputService.MouseIconEnabled = true
end

function GuiController:destroy()
	self:disable()
	-- Disabled already, it may still be easing a kick back or bursting
	self:settleArms()
	self:endBurst()
	disconnectAndClear(self.connections)
	self.blasterGui:Destroy()
	self.reticleGui:Destroy()
end

return GuiController
