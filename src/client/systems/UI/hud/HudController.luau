--!nonstrict

local UIController = shared("UIController")
local ReplicatedStorage = shared("ReplicatedStorage")
local ButtonsController = shared("ButtonsController") 
local AnimationBasic = shared("AnimationBasic")
local Observers = shared("Observers")
local Players = shared("Players")
local BlurController = shared("BlurController")
local FOVController = shared("FOVController")
local Meteor = shared("Meteor")
local UserInputService = shared("UserInputService")
local RunService = shared("RunService")
local displayOnly = shared("displayOnly")
local Bombs = shared("Bombs")
local PodiumDust = shared("PodiumDust")
local toolToModel = shared("toolToModel")
local playPlacement = shared("playPlacement")
local upgradeEffects = shared("upgradeEffects")
local Spr = shared("Spr")
local itemViewport = shared("itemViewport")
local isOnThumbstick = shared("isOnThumbstick")
local ClassAura = shared("ClassAura")
local Classes = shared("Classes")

local LocalPlayer = Players.LocalPlayer

-- Seconds the shop's preview waits for the character to be dressed before
-- copying it as it is
local APPEARANCE_WAIT = 10

-- The Settings gear in Roblox's top bar: off for now (the user, 11-22:
-- "disable setting hud button for now"). true puts it back.
local SETTINGS_BUTTON = true

-- The shop's podium turns with some weight to it, like a hero in a character
-- picker. Its angle follows a goal through a spring, so every move is smooth
-- however unevenly the pointer reports it:
--   dragged    the goal follows the pointer, DRAG_DEGREES for every pixel
--              across, and the podium chases it closely (FOLLOW)
--   let go     the goal runs on at the speed it was dragged at (FLING_POWER),
--              slowing under SPIN_FRICTION, and the podium glides after it
--   left alone after RETURN_AFTER seconds it turns back to face the camera,
--              gently (RETURN)
--   opened     a shop opening turns it in from INTRO_DEGREES round to the
--              front, so the figure arrives with a little flourish
local DRAG_DEGREES = 0.45
-- How the podium chases its goal: { speed (radians a second: higher is
-- tighter), damping (1 is no overshoot, lower lets it swing past a touch) }
local FOLLOW = { 16, 0.92 }
local RETURN = { 4.2, 1 }
local INTRO = { 6.5, 0.72 }
-- The speed a fling throws it at: the drag's speed, times FLING_POWER
local FLING_POWER = 1.15
-- The drag's speed is smoothed over about this many seconds, so a pointer held
-- still a moment before letting go lets go of next to nothing
local FLING_SMOOTHING = 0.06
-- How fast a free spin dies away: the share of its speed lost every second
-- (2 leaves about an eighth after a second). Let go at a speed, it runs on
-- for that speed / SPIN_FRICTION degrees in all.
local SPIN_FRICTION = 2
-- Fastest it spins, in degrees a second, however hard it is flung
local MAX_SPIN = 1500
-- Slower than this, in degrees a second, a spin has stopped
local STOP_BELOW = 4
-- Seconds without a touch before it turns back to the front
local RETURN_AFTER = 3
-- Where a shop opening turns it in from, in degrees round from the front
local INTRO_DEGREES = -55
-- One notch of the mouse wheel pushes it this many degrees a second
local SCROLL_PUSH = 160

-- In the shop's preview a bomb is held the way its own script holds it, in
-- play and in the lobby: the first SMALL_BOMBS bombs, by their numbers, with
-- the small bombs' hold (SMALL_HOLD), every other one with the big bombs'
-- (BIG_HOLD) -- the animations in Assets.Anims the two scripts play
local SMALL_BOMBS = 2

-- How tall a totem stands on the shop's podium, in studs: an R6 character's
-- height (legs 2, torso 2, head 1), whatever size its asset was made at
local TOTEM_HEIGHT = 5
-- Degrees a totem is turned about the vertical as it drops onto the podium, so
-- its front faces the camera (-90 turns it the other way)
local TOTEM_TURN = 90
-- The stone every shop's figure stands on: the lobby's own pedestal (the
-- stepped stone under the BOMBS and TOTEMS displays), one template in
-- Assets for all the shops (placePedestal). Scaled the same way on every
-- axis so its top step is PEDESTAL_TOP studs across: room for a character's
-- feet as it turns. Its TopWidth attribute is that step's width as made.
local PEDESTAL = "ShowcasePedestal"
local PEDESTAL_TOP = 3.6
local SMALL_HOLD = "SmallBombHandle"
local BIG_HOLD = "BigBombHandle"
-- A class's aura where its entry in Classes gives it no Color
local CLASS_COLOR = Color3.fromRGB(255, 255, 255)

local HudController = {
	Priority = -100,
	_character = nil,
	_lobbyPoint = nil,
	_gunsPoint = nil,
	_bombsPoint = nil,
	_clone = nil,
	_rotationEnabled = false,
}

-- Where a held tool goes: the hand on R15, the whole arm on R6
local function rightHandOf(model: Model): BasePart?
	local hand = model:FindFirstChild("RightHand") or model:FindFirstChild("Right Arm")
	return if hand and hand:IsA("BasePart") then hand else nil
end

-- Where Roblox grips a tool on R6: the end of the arm, turned so the tool's
-- Grip faces along the arm's front -- its own RightGrip weld's C0. Not the
-- arm's RightGripAttachment, which on R6 is not turned that way: held by
-- that, every tool came out tipped over a quarter turn, a bomb's top toward
-- the face.
local R6_GRIP = CFrame.new(0, -1, 0) * CFrame.Angles(-math.pi / 2, 0, 0)

-- The Tool behind an item id: a bomb from Assets.Bombs, a gun from its tier's
-- folder in Assets.Guns. Not simply the first thing anywhere in Assets with
-- that name, which is the wrong thing wherever the name is used twice.
local function findToolTemplate(toolName: string): Instance?
	local assets = ReplicatedStorage.Assets
	local bombs = assets:FindFirstChild("Bombs")
	local found = bombs and bombs:FindFirstChild(toolName)
	if not found then
		local guns = assets:FindFirstChild("Guns")
		local tier = guns and guns:FindFirstChild(string.sub(toolName, -2))
		found = tier and tier:FindFirstChild(toolName)
	end
	return found or assets:FindFirstChild(toolName, true)
end

--[=[
	The tool in the preview's hand, held the way Roblox holds it once it is
	really equipped -- Roblox's own grip on the hand against the tool's Grip:
	R6_GRIP on R6, the hand's RightGripAttachment on R15 -- so the shop shows
	it as it will look in play. With `skinId`, a gun wearing that skin: a copy
	with the skin's palette on (itemViewport.skinnedGun).
]=]
function HudController:equipToolOnClone(toolName, skinId)
	if not self._clone or not toolName then return end

	local toolTemplate = if skinId then itemViewport.skinnedGun(toolName, skinId) else findToolTemplate(toolName)
	if not toolTemplate then return end
	-- Shown, not used: its gameplay scripts stay off in the preview too
	local tool = displayOnly(toolTemplate:Clone())

	local handle = tool:FindFirstChild("Handle")
	local rightHand = rightHandOf(self._clone)
	if not handle or not rightHand then return end

	tool.Parent = self._clone

	local gripAttachment = rightHand:FindFirstChild("RightGripAttachment")
	local motor = Instance.new("Motor6D")
	motor.Name = "RightGrip"
	motor.Part0 = rightHand
	motor.Part1 = handle
	local onR15 = rightHand.Name == "RightHand" and gripAttachment and gripAttachment:IsA("Attachment")
	motor.C0 = if onR15 then gripAttachment.CFrame else R6_GRIP
	motor.C1 = if tool:IsA("Tool") then tool.Grip else CFrame.identity
	motor.Parent = rightHand

	-- A bomb's Handle is never seen in play: the bomb's own script keeps it
	-- see-through and shows the bomb by its other parts. Not here either.
	if Bombs[toolName] then
		handle.LocalTransparencyModifier = 1
	end

	self:_playHold(toolName)
end

-- Whether bomb `id` is one of the first SMALL_BOMBS, by their numbers
local function isSmallBomb(id: string): boolean
	local bomb = Bombs[id]
	if not bomb then
		return false
	end
	local before = 0
	for _, other in Bombs do
		if other.Order < bomb.Order then
			before += 1
		end
	end
	return before < SMALL_BOMBS
end

-- The Animation called `name` in the copy's own Animate script ("idle",
-- "toolnone"): what the character itself plays, whatever its animations are
local function animateAnimation(clone: Model, name: string): Animation?
	local animate = clone:FindFirstChild("Animate")
	local value = animate and animate:FindFirstChild(name)
	return value and value:FindFirstChildOfClass("Animation")
end

-- What plays the copy's animations: its Humanoid's Animator, made if missing
local function animatorOf(clone: Model): Animator?
	local humanoid = clone:FindFirstChildOfClass("Humanoid")
	return humanoid and (humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", humanoid))
end

--[=[
	The copy's own idle, from its Animate script, as the character idles in
	play: playing for as long as the copy stands on the podium, holding
	something or not, at the bottom of whatever else it plays (_playHold).
	Its Animate script cannot play it -- no LocalScript runs in a model in the
	workspace that is not the player's character.
]=]
function HudController:_playIdle()
	local idle = self._clone and animateAnimation(self._clone, "idle")
	local animator = idle and animatorOf(self._clone)
	if not animator then
		return
	end
	local track = animator:LoadAnimation(idle)
	track.Looped = true
	track.Priority = Enum.AnimationPriority.Core
	track:Play(0)
end

--[=[
	The copy holds the tool the way the character does once it is really
	equipped, with the same animations, layered the same way: over its own
	idle (always playing: _playIdle), Roblox's hold-a-tool pose (toolnone),
	which is what raises the arm holding the tool -- all a gun gets, its
	script being off in the lobby -- and, for a bomb, the hold its own script
	plays on top (the small bombs' or the big bombs'), with every joint as it
	animates them, as the bomb is held in play.
]=]
function HudController:_playHold(toolName)
	self:_stopHold()
	local animator = self._clone and animatorOf(self._clone)
	if not animator then
		return
	end

	local layers = {
		{ animateAnimation(self._clone, "toolnone"), Enum.AnimationPriority.Idle },
	}
	if Bombs[toolName] then
		local anims = ReplicatedStorage.Assets:FindFirstChild("Anims")
		local name = if isSmallBomb(toolName) then SMALL_HOLD else BIG_HOLD
		local hold = anims and anims:FindFirstChild(name)
		if hold and hold:IsA("Animation") then
			table.insert(layers, { hold, Enum.AnimationPriority.Action })
		elseif not self._warnedNoHold then
			self._warnedNoHold = true
			warn(("[Hud] no Assets.Anims.%s to hold the bomb with in the shop's preview"):format(name))
		end
	end

	self._holdTracks = {}
	for _, layer in layers do
		local animation, priority = layer[1], layer[2]
		if animation then
			local track = animator:LoadAnimation(animation)
			track.Looped = true
			track.Priority = priority
			track:Play(0)
			table.insert(self._holdTracks, track)
		end
	end
end

function HudController:_stopHold()
	for _, track in self._holdTracks or {} do
		track:Stop(0)
		track:Destroy()
	end
	self._holdTracks = nil
end

function HudController:unequipToolOnClone()

	if not self._clone then return  end
	self:_stopHold()

	local rightHand = rightHandOf(self._clone)
	if rightHand then
		local motor = rightHand:FindFirstChild("RightGrip")
		if motor then
			motor.Part1.Parent:Destroy()
			motor:Destroy()
		end
	end
end

-- How far a part's top is above its middle, whichever way it is turned: the
-- podium is a Cylinder, which runs along its own X, stood on end
local function halfHeight(part: BasePart): number
	local cframe, size = part.CFrame, part.Size
	return (math.abs(cframe.RightVector.Y) * size.X
		+ math.abs(cframe.UpVector.Y) * size.Y
		+ math.abs(cframe.LookVector.Y) * size.Z) / 2
end

--[=[
	The lobby's pedestal (Assets.ShowcasePedestal) put where the shop's
	podium is, its top step's middle where the podium's top was, so the
	figure, the camera and the lights all stay where they were. The podium
	itself is hidden but kept: everything still measures from it.
]=]
local function placePedestal(shopModel: Model, podium: BasePart)
	local template = ReplicatedStorage.Assets:FindFirstChild(PEDESTAL)
	if not (template and template.PrimaryPart) then
		warn("[Hud] no Assets." .. PEDESTAL .. " for the shop's podium")
		return
	end
	local pedestal = template:Clone()
	local topWidth = template:GetAttribute("TopWidth")
	if topWidth and topWidth > 0 then
		pedestal:ScaleTo(pedestal:GetScale() * PEDESTAL_TOP / topWidth)
	end
	local stone = pedestal.PrimaryPart
	local goal = podium.Position + Vector3.new(0, halfHeight(podium), 0)
	local top = stone.Position + Vector3.new(0, halfHeight(stone), 0)
	pedestal:PivotTo(pedestal:GetPivot() + (goal - top))
	for _, part in pedestal:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
		end
	end
	pedestal.Parent = shopModel
	podium.Transparency = 1
	podium.CastShadow = false
end

--[=[
	The shop's preview: a copy of the character standing on the podium
	(Assets.Shop.ForUi), welded to it so it turns with it.

	The copy keeps its Humanoid -- on R6 a Shirt and Pants only draw on a model
	that has one -- stilled instead: no name or health bar over it, and no
	state machine to pull against the weld. Rebuilt for each new character;
	the podium is taken out of Assets the first time and kept after.
]=]
function HudController:loadWall()
	if not self._shopModel then
		self._shopModel = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Shop"):WaitForChild("ForUi")
		self._shopModel.Parent = workspace
		-- What turns: an invisible turntable in the middle of the podium's top, holding the character's copy (or a
		-- totem) and the dust round its feet. The podium itself stays still.
		local podium = self._shopModel.PrimaryPart
		if podium then
			placePedestal(self._shopModel, podium)
		end
		local turntable = Instance.new("Part")
		turntable.Name = "Turntable"
		turntable.Size = Vector3.new(1, 0.2, 1)
		turntable.Transparency = 1
		turntable.Anchored = true
		turntable.CanCollide = false
		turntable.CanQuery = false
		turntable.CanTouch = false
		turntable.CastShadow = false
		if podium then
			turntable.CFrame = CFrame.new(podium.Position.X, podium.Position.Y + halfHeight(podium), podium.Position.Z)
		end
		turntable.Parent = self._shopModel
		self._turntable = turntable
		-- Facing the shop's camera: the turntable's angle is always set from here
		self._podiumHome = turntable.CFrame
	end
	-- The last character's copy goes, rather than staying beside the new one
	if self._clone then
		self:_stopHold()
		-- Its aura with it: the new copy gets one of its own, below
		if self._aura then
			self._aura:Destroy()
			self._aura = nil
		end
		self._clone:Destroy()
		self._clone = nil
	end

    if not self._character then return end

	-- Copied once Roblox has dressed it -- clothes, accessories, body colours,
	-- face: copied the moment it spawned, it came out as the bare grey body.
	-- Waited for APPEARANCE_WAIT at most, and dropped if a new character comes
	-- meanwhile, whose own call makes the copy.
	local character = self._character
	if not LocalPlayer:HasAppearanceLoaded() then
		local loaded = false
		local connection = LocalPlayer.CharacterAppearanceLoaded:Once(function()
			loaded = true
		end)
		local deadline = os.clock() + APPEARANCE_WAIT
		while not loaded and os.clock() < deadline and self._character == character do
			task.wait(0.1)
		end
		connection:Disconnect()
		if self._character ~= character or not character.Parent then
			return
		end
	end

    self._character.Archivable = true
    self._clone = self._character:Clone()
    self._character.Archivable = false
    local humanoid = self._clone:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		humanoid.EvaluateStateMachine = false
		-- Never "dies": a dead Humanoid breaks its joints, the weld to the
		-- podium among them, and the copy falls
		humanoid.BreakJointsOnDeath = false
		humanoid.RequiresNeck = false
	end
    self._clone.Parent = workspace
	-- Standing there idling, rather than stiff
	self:_playIdle()
	-- A totem on the podium meanwhile: the new copy stays out of sight too
	if self._cloneHidden then
		self:_setCloneShown(false)
	end

    local primary = self._shopModel.PrimaryPart
    if primary then
		-- Feet on the podium's top, not its middle
		local pivot = self._clone:GetPivot()
		local boxCFrame, boxSize = self._clone:GetBoundingBox()
		local aboveFeet = pivot.Position.Y - (boxCFrame.Position.Y - boxSize.Y / 2)
		local top = primary.Position.Y + halfHeight(primary)
        self._clone:PivotTo(CFrame.new(primary.Position.X, top + aboveFeet, primary.Position.Z))

		-- The dust and smoke round the feet: made once, with the podium, and
		-- kept for every copy that stands on it after
		if not self._podiumDust then
			-- The fireflies come from the Licurici effect: in Assets.Effects, or
			-- already out in the world once EffectsController has put it there
			local effects = ReplicatedStorage.Assets:FindFirstChild("Effects")
			local licurici = (effects and effects:FindFirstChild("Licurici")) or workspace:FindFirstChild("Licurici")
			if not licurici then
				warn("[Hud] no Licurici effect for the fireflies round the shop's podium")
			end
			self._podiumDust = PodiumDust.new(self._turntable, Vector3.new(primary.Position.X, top, primary.Position.Z), licurici)
		end
    end
	-- Held by its HumanoidRootPart, the part a character stands on in play,
	-- with the animations moving the rest of the body about it. Not the
	-- model's PrimaryPart, which on this R6 rig sits at the head: held by
	-- that, a hold that leans the body back could not, and swung the legs
	-- out off the podium instead.
	local weld = Instance.new("WeldConstraint", self._clone)
	weld.Part0 = self._clone:FindFirstChild("HumanoidRootPart") or self._clone.PrimaryPart
	weld.Part1 = self._turntable
	-- The podium is what holds the copy up: anchored, with the copy welded to
	-- it and left unanchored, so turning the podium carries the copy round.
	-- (Anchoring the copy instead stopped it turning with the podium.)
	if primary then
		primary.Anchored = true
	end

	-- A class's aura round the last copy: round this one too
	if self._auraClass then
		self:_makeAura(false)
	end
end

-- Shows or hides the character's copy on the podium -- its body, the clothes
-- and face drawn on it, whatever it holds -- while leaving it welded where it is
function HudController:_setCloneShown(shown: boolean)
	self._cloneHidden = not shown
	if not self._clone then
		return
	end
	for _, descendant in self._clone:GetDescendants() do
		if descendant:IsA("BasePart") or descendant:IsA("Decal") then
			descendant.LocalTransparencyModifier = if shown then 0 else 1
		end
	end
end

--[=[
	The totem `totemId` on the podium in place of the character's copy,
	dropped onto it the way a totem is put down in play (playPlacement): from
	above, landing in gold. Built from its asset in Assets.Totems, as the
	gameplay place builds a placed totem. One at a time: a totem already there
	goes.
]=]
function HudController:showTotemOnPodium(totemId: string)
	local totems = ReplicatedStorage.Assets:FindFirstChild("Totems")
	local asset = totems and totems:FindFirstChild(tostring(totemId))
	if not asset then
		self:hideTotemOnPodium(true)
		warn(("[Hud] no Assets.Totems.%s to stand on the shop's podium"):format(tostring(totemId)))
		return
	end
	-- As tall as an R6 character, whatever size the asset was made at, and
	-- turned about its own middle to face the shop's camera: the asset faces a
	-- quarter turn away from it
	self:showModelOnPodium(asset, { height = TOTEM_HEIGHT, turn = TOTEM_TURN, totem = true })
end

--[=[
	`asset` -- a Model, or a Tool (a totem) -- on the podium in place of the
	character's copy, dropped onto it the way a totem is put down in play
	(playPlacement). One at a time: whatever stands there already goes. The
	totems' shop puts its totems here (showTotemOnPodium), the Barracks its
	defences (BarracksController, through Meteor's ShowModelOnPodium).
	`options`:
	  height  how tall it stands, in studs, whatever size the asset was made at
	  reach   how far from the podium's middle it may reach out as it turns, in
	          studs: a model too wide to be `height` tall is made smaller to fit
	  face    turned first so its own front (its pivot's) faces the camera
	  turn    then turned this many degrees about its own middle
	  totem   it lands in gold sparkle, as a totem does, rather than dust
]=]
function HudController:showModelOnPodium(asset: Instance, options)
	options = options or {}
	self:hideTotemOnPodium(true)

	local primary = self._shopModel and self._shopModel.PrimaryPart
	local turntable = self._turntable
	if not (primary and turntable and asset) then
		warn(("[Hud] no podium to stand %s on"):format(if asset then asset:GetFullName() else "anything"))
		return
	end
	self:_setCloneShown(false)

	local model
	if asset:IsA("Tool") then
		model = toolToModel(asset)
	else
		model = asset:Clone()
		for _, descendant in model:GetDescendants() do
			if descendant:IsA("BaseScript") or descendant:IsA("ModuleScript") or descendant:IsA("ProximityPrompt") then
				descendant:Destroy()
			end
		end
	end
	-- Only looked at: held in place by the podium's turn, not by physics. Its own lights (a totem's PointLights in
	-- its "lolo" attachments, for when it's placed in play) are off here: the shop's lights light it (Axel, 12-04).
	for _, part in model:GetDescendants() do
		if part:IsA("Light") then
			part.Enabled = false
		elseif part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
		end
	end
	model.Parent = workspace

	-- Its size: `height` tall, made smaller where that would have it reach
	-- further out than `reach` as the podium turns (half its footprint's
	-- diagonal is as far out as it goes)
	local _, assetSize = model:GetBoundingBox()
	local scale = 1
	if options.height and assetSize.Y > 0 then
		scale = options.height / assetSize.Y
	end
	local across = math.sqrt(assetSize.X ^ 2 + assetSize.Z ^ 2) / 2
	if options.reach and across > 0 and across * scale > options.reach then
		scale = options.reach / across
	end
	if scale ~= 1 then
		model:ScaleTo(model:GetScale() * scale)
	end

	-- Turned about its own middle: first, with `face`, so its front faces the
	-- camera (which looks at the podium from its -Z side, gearShop), then by
	-- `turn`
	local degrees = options.turn or 0
	if options.face then
		local look = model:GetPivot().LookVector
		if Vector3.new(look.X, 0, look.Z).Magnitude > 1e-3 then
			degrees -= math.deg(math.atan2(-look.X, -look.Z))
		end
	end
	if degrees ~= 0 then
		local middle = CFrame.new((model:GetBoundingBox()).Position)
		model:PivotTo(middle * CFrame.Angles(0, math.rad(degrees), 0) * middle:Inverse() * model:GetPivot())
	end

	-- Standing in the middle of the podium's top, and from now on turning with
	-- the podium: placed as it stands with the podium at its front, facing the
	-- camera, so it faces it there however far round the podium is meanwhile
	local pivot = model:GetPivot()
	local boxCFrame, boxSize = model:GetBoundingBox()
	local below = boxCFrame.Position - Vector3.new(0, boxSize.Y / 2, 0)
	local top = primary.Position.Y + halfHeight(primary)
	local stand = pivot + (Vector3.new(primary.Position.X, top, primary.Position.Z) - below)
	local onPodium = (self._podiumHome or turntable.CFrame):ToObjectSpace(stand)

	self._totem = model
	self._totemHome = function(): CFrame
		return turntable.CFrame * onPodium
	end
	-- The smoke round the podium's top fades away while there is nothing
	-- standing on it, and comes back as the model lands
	local dust = self._podiumDust
	if dust then
		dust:SetHidden(true)
	end
	playPlacement.play(model, self._totemHome, {
		totem = options.totem == true,
		shake = true,
		landed = function()
			if dust and self._totem == model then
				dust:SetHidden(false)
			end
		end,
	})
end

-- Something bought for what stands on the podium (a Barracks boost): it
-- glows, and the upgrade burst rises off it with `text`, as an upgrade does in
-- play (upgradeEffects)
function HudController:celebrateOnPodium(text: string?)
	local model = self._totem
	if not (model and model.Parent) then
		return
	end
	local unglow = upgradeEffects.glow(model)
	task.delay(0.25, unglow)
	local boxCFrame, boxSize = model:GetBoundingBox()
	upgradeEffects.burst(boxCFrame.Position, boxSize, text or "")
end

-- Takes the totem (or whatever showModelOnPodium stood there) off the podium,
-- and puts the character's copy back on it unless another is `replacing` it
function HudController:hideTotemOnPodium(replacing: boolean?)
	if self._totem then
		-- Its landing bounce let go of first: Spr would go on scaling it
		Spr.stop(self._totem)
		self._totem:Destroy()
		self._totem = nil
		self._totemHome = nil
	end
	if not replacing then
		self:_setCloneShown(true)
		-- Someone stands on the podium again
		if self._podiumDust then
			self._podiumDust:SetHidden(false)
		end
	end
end

-- How far the podium's top reaches out from its middle: half the narrower of
-- its two widths across, whichever of its own axes it was stood on end along
local function topRadius(part: BasePart): number
	local cframe, size = part.CFrame, part.Size
	local upright = { math.abs(cframe.RightVector.Y), math.abs(cframe.UpVector.Y), math.abs(cframe.LookVector.Y) }
	local widths = { size.X, size.Y, size.Z }
	local along = 1
	for axis = 2, 3 do
		if upright[axis] > upright[along] then
			along = axis
		end
	end
	table.remove(widths, along)
	return math.min(widths[1], widths[2]) / 2
end

--[=[
	The class `classId`'s aura round the character's copy, in its colour
	(ClassAura): the class picked to look at, or equipped, in the classes'
	shop. Picked again, the same aura bursts again; another class's aura takes
	over from it.
]=]
function HudController:showClassAura(classId: string)
	if not classId then
		return
	end
	if self._aura and self._auraClass == classId then
		self._aura:Burst()
		return
	end
	self:hideClassAura()
	self._auraClass = classId
	self:_makeAura(true)
end

-- The aura of the class being shown, round the copy as it is now -- with its
-- burst, unless it is only being made again for a new copy
function HudController:_makeAura(burst: boolean)
	if not (self._clone and self._auraClass) then
		return
	end
	local class = Classes[self._auraClass]
	local color = if class and typeof(class.Color) == "Color3" then class.Color else CLASS_COLOR
	local primary = self._shopModel and self._shopModel.PrimaryPart
	self._aura = ClassAura.new(
		self._clone,
		color,
		self._shopModel and self._shopModel:GetAttribute("TopRadius") or (primary and topRadius(primary)),
		class and class.Aura
	)
	if self._aura and burst then
		self._aura:Burst()
	end
end

-- The aura off the copy, dying away
function HudController:hideClassAura()
	if self._aura then
		self._aura:Destroy(true)
		self._aura = nil
	end
	self._auraClass = nil
end

function HudController:loadAssetsPoints()
	local pointsFolder = workspace:WaitForChild("Points", 5)

	if pointsFolder then
		self._lobbyPoint = pointsFolder:WaitForChild("Lobby", 5)
		self._bombsPoint = pointsFolder:WaitForChild("Bombs", 5)
		self._gunsPoint = pointsFolder:WaitForChild("Guns", 5)
	end
end

function HudController:enableRotation()
	self._rotationEnabled = true
	-- Turned in from INTRO_DEGREES to the front it was nearest, behind the
	-- camera's cut into the shop (shopCamera)
	if self._spin then
		self._spin.intro()
	end
	-- A shop is open: the character's own tool is put away meanwhile. A bomb's
	-- script throws on every click in the world, and dragging the podium round
	-- is one.
	local humanoid = self._character and self._character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid:UnequipTools()
	end
end

function HudController:disableRotation()
	self._rotationEnabled = false
end

-- One step of a spring: `x` moving at `v` toward `goal`, at `speed` (radians a
-- second) and `damping` (1 for no overshoot), over `dt` -- in small steps, so
-- a long frame doesn't throw it
local function springStep(x: number, v: number, goal: number, speed: number, damping: number, dt: number)
	local steps = math.max(1, math.ceil(dt * 240))
	local h = dt / steps
	for _ = 1, steps do
		v += (speed * speed * (goal - x) - 2 * damping * speed * v) * h
		x += v * h
	end
	return x, v
end

function HudController:setupModelRotation()
	-- Degrees round from the podium's home (facing the camera): where it is,
	-- how fast it turns, and where it is headed
	local angle, velocity, goal = 0, 0, 0
	-- A free spin's speed, in degrees a second: the goal runs on at it
	local spin = 0
	local dragging = false
	local lastX = 0
	local dragged = 0 -- degrees dragged since the last frame
	local dragSpeed = 0 -- the drag's speed, smoothed (FLING_SMOOTHING)
	local idle = 0 -- seconds since the player last touched it
	local spring = FOLLOW

	-- The front nearest an angle: whole turns from home
	local function front(degrees: number): number
		return math.round(degrees / 360) * 360
	end

	self._spin = {
		-- A shop opening: in from INTRO_DEGREES to the front, a touch springy
		intro = function()
			goal = front(goal)
			angle = goal + INTRO_DEGREES
			velocity, spin, dragSpeed, idle = 0, 0, 0, 0
			dragging = false
			spring = INTRO
		end,
	}

	local function isPointerDown(input)
		return input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
	end

	local function isPointerMove(input)
		return input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch
	end

	local function place()
		local turntable = self._turntable
		local home = self._podiumHome
		if turntable and home then
			turntable.CFrame = home * CFrame.Angles(0, math.rad(angle), 0)
		end
	end

	-- Grabbed: a spin stops in the hand, and the podium follows the pointer.
	-- Not by a touch on Roblox's thumbstick, which is walking, not a grab (the
	-- thumbstick does not mark its touches processed)
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if not self._rotationEnabled or gameProcessed then return end
		if input.UserInputType == Enum.UserInputType.Touch and isOnThumbstick(input.Position) then return end
		if isPointerDown(input) then
			dragging = true
			lastX = input.Position.X
			dragged, dragSpeed, spin, idle = 0, 0, 0, 0
			goal = angle -- caught where it is, not where it was headed
			spring = FOLLOW
		end
	end)

	-- Let go: it runs on at the speed it was being dragged at
	UserInputService.InputEnded:Connect(function(input)
		if isPointerDown(input) and dragging then
			dragging = false
			spin = math.clamp(dragSpeed * FLING_POWER, -MAX_SPIN, MAX_SPIN)
			idle = 0
		end
	end)

	UserInputService.InputChanged:Connect(function(input, gameProcessed)
		if not self._rotationEnabled then return end
		if dragging and isPointerMove(input) then
			dragged -= (input.Position.X - lastX) * DRAG_DEGREES
			lastX = input.Position.X
		elseif input.UserInputType == Enum.UserInputType.MouseWheel and not gameProcessed and not dragging then
			-- The wheel pushes it, not while it scrolls the shop's list instead
			spin = math.clamp(spin + input.Position.Z * SCROLL_PUSH, -MAX_SPIN, MAX_SPIN)
			spring = FOLLOW
			idle = 0
		end
	end)

	RunService.RenderStepped:Connect(function(dt)
		-- A class's aura round the copy lets go of its streaks and sparkles
		if self._aura then
			self._aura:Update(dt)
		end

		-- The dust round the feet: only while a shop is open to see it
		local dust = self._podiumDust
		if dust then
			dust:SetActive(self._rotationEnabled)
		end

		-- The shop closed: it stops where it is
		if not self._rotationEnabled then
			dragging = false
			dragged, spin = 0, 0
			return
		end

		if dragging then
			goal += dragged
			dragSpeed += (dragged / dt - dragSpeed) * (1 - math.exp(-dt / FLING_SMOOTHING))
			dragged = 0
		elseif spin ~= 0 then
			goal += spin * dt
			spin *= math.exp(-SPIN_FRICTION * dt)
			if math.abs(spin) < STOP_BELOW then
				spin = 0
			end
		else
			idle += dt
			-- Left alone a while: back round to the front, unhurried
			if idle >= RETURN_AFTER and goal ~= front(goal) then
				goal = front(goal)
				spring = RETURN
			end
		end

		angle, velocity = springStep(angle, velocity, goal, spring[1], spring[2], dt)
		place()

		-- Kicked up as fast as it turns (the turntable turns about the vertical)
		if dust then
			dust:Update(velocity, dt)
		end

		-- A totem on the podium turns round with it -- once it has landed;
		-- until then its drop moves it (playPlacement)
		local totem = self._totem
		if totem and self._totemHome and not playPlacement.isPlacing(totem) then
			totem:PivotTo(self._totemHome())
		end
	end)
end

function HudController:setupCameraBehindCharacter()
	if not self._character then
		return
	end

	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local root = self._character:FindFirstChild("HumanoidRootPart")
	if root then
		camera.CFrame = root.CFrame * CFrame.new(0, 6, 12)
	end
	camera.CameraType = Enum.CameraType.Custom
end

function HudController:onInit()
	
	

	
end

function HudController:onStart()


	UIController:Preload()
	UIController:Init()
	BlurController:Init()
    FOVController:Init()

	UIController:Start()

	self:loadAssetsPoints()

	Observers.observeCharacter(function(player, character)
		if player == LocalPlayer then
			self._character = character
			self:loadWall()
		end
	end)

	-- The new UI's HUD (ReplicatedStorage.UI.Screens.HUD) in place of the old Hud buttons: its play bar's WEAPONS
	-- and BOMBS open those shops, and PLAY takes the player to the lobby's rooms (the old Lobby button). Its Shop
	-- and Invite buttons open the store and Roblox's invite prompt themselves. Its menu's own Bombs button is taken
	-- off (below), the play bar having BOMBS; the classes are bought at their stand.
	local UI = ReplicatedStorage:WaitForChild("UI")
	local HUD = require(UI:WaitForChild("Screens"):WaitForChild("HUD"))
	local Sound = require(UI:WaitForChild("Sound"))
	local function goTo(point)
		if self._character and point then
			Sound.play("teleport")
			self._character:PivotTo(point:GetPivot())
			self:setupCameraBehindCharacter()
		end
	end
	-- The shops open straight onto the podium from the HUD (gearShop), as their prompts do; PLAY takes the
	-- player to the rooms.
	local function openShop(screen: string)
		shared("gearShop").open(screen)
	end
	HUD.onAction("Weapons", function()
		openShop("Weapons")
	end)
	HUD.onAction("Bombs", function()
		openShop("Bombs")
	end)
	-- The HUD's menu column (the user, 11-22): no Bombs button, and the two left a slot lower each -- Invite where
	-- Bombs was, Shop where Invite was. Same on touch screens since 2026-12-05: the wallet stays bottom-left there
	-- too (UI.Screens.HUD), so the column no longer hangs under it.
	task.spawn(function()
		local manager = require(UI:WaitForChild("App")).await()
		local hud = manager:Get("HUD")
		local menu = hud and hud:FindFirstChild("Fade")
		menu = menu and menu:FindFirstChild("Root")
		menu = menu and menu:FindFirstChild("Menu")
		if not menu then
			return
		end
		local shop, invite, bombs = menu:FindFirstChild("Shop"), menu:FindFirstChild("Invite"), menu:FindFirstChild("Bombs")
		-- The column's three slots, top to bottom, as the screen has them: Shop's, Invite's and Bombs'
		local slots = if shop and invite and bombs then { shop.Position, invite.Position, bombs.Position } else nil
		if bombs then
			bombs:Destroy()
		end
		if not slots then
			return
		end
		shop.Position = slots[2]
		invite.Position = slots[3]
	end)
	HUD.onAction("Classes", function()
		openShop("Classes")
	end)
	HUD.onAction("Play", function()
		goTo(self._lobbyPoint)
	end)
	HUD.onAction("StartNight", function()
		goTo(self._lobbyPoint)
	end)
	-- Settings up in Roblox's top bar: a TopbarPlus icon (the copy Satchel ships, so it lines up with Satchel's
	-- inventory icon in the same bar), a gear that opens the Settings screen -- while SETTINGS_BUTTON is on
	task.spawn(function()
		if not SETTINGS_BUTTON then
			return
		end
		local scripts = LocalPlayer:WaitForChild("PlayerScripts")
		local satchel = scripts:WaitForChild("Satchel", 10)
		local packages = satchel and satchel:WaitForChild("Satchel", 10)
		packages = packages and packages:WaitForChild("Packages", 10)
		local module = packages and packages:WaitForChild("topbarplus", 10)
		if not module then
			warn("[Hud] no TopbarPlus (Satchel's) to put Settings in the top bar")
			return
		end
		local Icon = require(module)
		local Assets = require(UI:WaitForChild("Assets"))
		local manager = require(UI:WaitForChild("App")).await()
		local icon = Icon.new()
		icon:setName("Settings")
		icon:setImage(Assets.g_gear.Id)
		icon:setCaption("Settings")
		icon:setOrder(2)
		icon:oneClick()
		icon.selected:Connect(function()
			manager:Show("Settings")
		end)
	end)
	self:setupModelRotation()

	Meteor:Subscribe("EquipToolOnClone", function(tool, skinId)
		self:unequipToolOnClone()
		self:equipToolOnClone(tool, skinId)
	end)
	Meteor:Subscribe("UnequipToolOnClone", function(tool) 
		self:unequipToolOnClone()
	end)
	Meteor:Subscribe("ShowTotemOnPodium", function(totemId)
		self:showTotemOnPodium(totemId)
	end)
	Meteor:Subscribe("HideTotemOnPodium", function()
		self:hideTotemOnPodium()
	end)
	-- Any model on the podium in the copy's place (the Barracks' defences):
	-- showModelOnPodium's asset and options; off again; a boost bought for it
	Meteor:Subscribe("ShowModelOnPodium", function(asset, options)
		self:showModelOnPodium(asset, options)
	end)
	Meteor:Subscribe("HideModelOnPodium", function()
		self:hideTotemOnPodium()
	end)
	Meteor:Subscribe("CelebrateOnPodium", function(text)
		self:celebrateOnPodium(text)
	end)
	Meteor:Subscribe("ShowClassAura", function(classId)
		self:showClassAura(classId)
	end)
	Meteor:Subscribe("HideClassAura", function()
		self:hideClassAura()
	end)
	Meteor:Subscribe("EnableRotation", function(flag)
		if flag then 
			self:enableRotation()
		else
			self:disableRotation()
		end
	end)
end

return HudController
