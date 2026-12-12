--!nonstrict

--[=[
	Outlines whatever you can interact with when you look at it.

	With nothing equipped, the model under the aiming dot -- the exact middle
	of the screen -- is outlined if one of its ProximityPrompts is showing for
	you right now: Roblox has decided you are close enough to use it. The look
	ray passes through walls and everything else; it can only land on a model
	with a prompt showing -- and on a petrol pocket only where nothing solid
	stands in front of it, the rock it is buried in (pocketInView). The outline fades in as you get closer, through
	HighlightManager. Only what the look settles on: one swept past in a fast
	turn is left alone (TURN_FAST).

	Roblox's own prompt popups are switched off (every prompt is Custom style):
	the model under the dot gets one plain line of text under the dot instead,
	the prompt's action -- "Pick up".

	Interacting is holding the click (or a finger on a touch screen) for
	HOLD_TIME seconds while the dot is on the model; a bar under the text fills
	as it goes. The prompt's own key and hold time are switched off, so this is
	the one way in -- but for a bomb's THROW button on a touch screen, whose
	press is the hold while the dot is on something to use
	(HOLDS_PROMPT_ATTRIBUTE). A prompt marked PressOnClick is pressed by the
	click itself, with no hold: the tank's Fill Barrel, the train's Sell and
	the stacker's Stack barrel, a petrol pocket's Connect (PRESS_ON_CLICK_ATTRIBUTE).

	The same with a tool in hand -- a gun, a bomb, a totem (the user, 12-07:
	"i want to be able to interact with everything that has
	highlight/proximity system even if i have a bomb/gun/totem equipped in
	my hand, (all except already placed defenses on the grid)"): anything
	but a placed defence (allowedPrompts), and the hold going through puts
	the tool away before it presses (_putAwayThenPress). While the dot is on
	something to use, the click is the hold's and not the tool's -- no
	shot, no throw, no totem placed (PROMPT_CLICK_ATTRIBUTE) -- unless a
	zombie stands in front of it: the dot is on the zombie (_zombieInFront).

	One HighlightManager, moved from model to model, rather than one per model:
	Roblox draws only around 31 Highlights at once, and only one model is ever
	under the dot anyway.

	A touch screen in third person is the exception (touchThird; the user,
	11-23): no dot there. Everything in reach is outlined, each by an outline
	of its own (_refreshExtras); the one at the middle of the screen -- the
	look ray going through the character the camera looks over, as it only
	ever tests the things themselves -- also gets its action under it; and a
	finger held HOLD_TIME on one, found by a ray from the finger, is the hold
	on it, the ring grown round the finger and the action over it.

	Coming onto a tycoon button, the calculator, the petrol tank, a petrol
	pocket or the sell stand is heard, and so is leaving it for nothing else
	that is heard (LOOK_SOUNDS) -- see _soundTarget.
]=]

local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local UserInputService = game:GetService("UserInputService")

local HighlightManager = shared("HighlightManager")
local InstantSound = shared("InstantSound")
local Meteor = shared("Meteor")
local PromptSetup = shared("PromptSetup")
local PetrolController = shared("PetrolController")

local isThirdPerson = shared("isThirdPerson")
local isOnThumbstick = shared("isOnThumbstick")
-- The blaster's: what its rays skip (RAY_EXCLUDE_TAG), and a zombie told
-- from whatever else a ray hits (_zombieInFront)
local BlasterConstants = shared("Constants")
local taggedNpcFromRay = shared("taggedNpcFromRay")

local LocalPlayer = Players.LocalPlayer

--[=[
	A touch screen in third person, with no mouse to point with (the user,
	11-23: "on mobile, if you are on 3rd person, remove the little dot ... all
	the closest interactable objects, get the highlight ... pressing on them
	... will interract with that specific object"). No dot there
	(DotController), and things are held by a finger on them.
]=]
local function touchThird(): boolean
	return isThirdPerson() and UserInputService.TouchEnabled and not UserInputService.MouseEnabled
end

-- The finger holding on a thing, in third person on a touch screen
-- (touchThird): where it is, as aimPoint measures. Nil while none is.
local fingerPoint: Vector2? = nil

--[=[
	Where on the screen things are looked at from, wherever the dot is: the
	middle in first person, or the mouse in third person, where the mouse is
	free and the dot follows it as its pointer (DotController). In whole pixels
	of the full viewport (top bar included, as the ray and an inset-ignoring
	ScreenGui both measure). A finger holding on a thing on a touch screen in
	third person is looked from instead, the ring and the action under it.

	Whole pixels because the hold ring is drawn on it: on a screen an odd number
	of pixels across, the true middle falls between two, and the seam where the
	ring's two halves meet is then blended into a visible line.
]=]
local function aimPoint(): Vector2
	if fingerPoint then
		return fingerPoint
	end
	-- No mouse to follow on a touch screen: the middle there, zoomed out or not
	if isThirdPerson() and UserInputService.MouseEnabled then
		local mouse = UserInputService:GetMouseLocation()
		return Vector2.new(math.floor(mouse.X), math.floor(mouse.Y))
	end
	local camera = workspace.CurrentCamera
	local size = if camera then camera.ViewportSize else Vector2.zero
	return Vector2.new(math.floor(size.X / 2), math.floor(size.Y / 2))
end

-- The part a model can carry to say exactly where it can be looked at. Without
-- one, its whole bounding box is its hitbox.
local HITBOX_NAME = "Hitbox"

-- How far the look ray reaches. Past any prompt's activation distance, so
-- what decides is the prompt showing, not this.
local RAY_LENGTH = 200
-- Where the fade starts, as a share of the prompt's activation distance:
-- full outline closer than this
local FULL_AT = 0.35

-- How far under the dot the message sits, in pixels
local MESSAGE_GAP = 22

-- The hold ring round the dot: pixels across, and how see-through the part
-- still to go is. The part already held is not drawn at all.
local RING_SIZE = 48
local RING_TRANSPARENCY = 0.5
-- A finger's hold on a touch screen in third person (touchThird): the ring
-- this many times as big -- the computer's size (the user, 11-23: grown 2x,
-- then 1.4x, then "back to pc size") -- and the action over the finger, this
-- far over the ring's top, rather than under it, where the thumb is
local FINGER_RING_SCALE = 1
local FINGER_MESSAGE_GAP = 8

-- The wobble of a model while its prompt is held: how far it tips and turns
-- at the end of the hold, in degrees, and how fast it rocks. It starts from
-- nothing and builds with the hold, so a quick tap barely stirs it.
local WOBBLE_TILT = 4
local WOBBLE_TWIST = 3
local WOBBLE_SPEED = 26
-- A little hop on top, in studs at full hold
local WOBBLE_HOP = 0.08

-- A model whose parts are posed every frame by its own code (a turret's rig,
-- Projectile) is marked PosedRig, and is not moved here: the two would undo
-- each other every frame. It is handed the wobble on HoldWobble instead, the
-- world transform it is rocked by, to fold into its pose.
local POSED_RIG_ATTRIBUTE = "PosedRig"
local HOLD_WOBBLE_ATTRIBUTE = "HoldWobble"

-- On a touch screen in third person, the most things in reach outlined
-- besides the one looked at (_refreshExtras): Roblox draws only around 31
-- Highlights at once
local MAX_EXTRA_OUTLINES = 10

-- How solid the highlight's fill gets up close: 0 is none, 1 is solid white.
-- 0.15 is a faint tint (85% see-through) that makes the thin outline read bolder.
local FILL_STRENGTH = 0.15

-- Seconds the click is held to interact
local HOLD_TIME = 0.7
-- Marked on a prompt that the click presses at once, with no hold (the
-- user, 12-07: "for fill barrel and sell oil actions remove the 0.7s wait
-- time"): the tank's Fill Barrel (PetrolController), the train's Sell
-- (TrainController) and since 12-08 the stacker's Stack barrel
-- (StackerController). Not with a tool in hand, which still holds HOLD_TIME
-- -- a shot that misses onto the tank fills nothing -- and on a touch
-- screen pressed by a tap, the finger let go where it came down
-- (_tapHold), so a turn of the camera begun on it presses nothing.
local PRESS_ON_CLICK_ATTRIBUTE = "PressOnClick"
-- A prompt pressed by one click or tap with the bomb in hand too, as a petrol
-- pocket's is: the petrol tank's Fill Barrel (PetrolController)
local BOMB_TAP_ATTRIBUTE = "BombTap"
-- One the click has just pressed is not pressed again by another click for
-- this many seconds: a double click sells or fills once, rather than asking
-- the server twice and the second time being told no (_clickedPrompt)
local PRESS_ON_CLICK_GAP = 1
-- The ring filling, heard (InstantSound): a rising charge that cuts off dead
-- DOT_LOAD_CUT seconds in, started so the cut lands as the hold goes through.
-- Let go or looked away from short of that, it dies away over
-- DOT_LOAD_RELEASE.
local DOT_LOAD_SOUND = "DotLoad"
local DOT_LOAD_CUT = 0.686
local DOT_LOAD_RELEASE = 0.06

-- The tag on petrol pocket models: used with a bomb kept in hand, to connect
-- or disconnect a hose (keptWithBomb) -- anything else puts the bomb away
-- first
local POCKET_TAG = "PetrolPocket"

-- The tag on a prompt whose ExtraHitChild (a tycoon button's showcase) is
-- looked for as a target of its own, wherever it stands
local SHOWCASE_PROMPT_TAG = "ShowcasePrompt"
-- Set on a showcase standing over its button (TycoonShowcase): the button and
-- it are looked at as one box (sharedBox), rather than each by its own
local SHARED_LOOK_BOX_ATTRIBUTE = "LookBoxWithButton"
-- Set on a tycoon button whose showcase is an unlock's, out on its own spot
-- (TycoonShowcase): nothing stands over the button, so its own box is
-- UNLOCK_BUTTON_RISE studs taller, easier to land the dot on (stretchedBox)
local UNLOCK_BUTTON_ATTRIBUTE = "UnlockButton"
local UNLOCK_BUTTON_RISE = 2
-- Set on an unlock's showcase (TycoonShowcase): the world height of the ground
-- it hovers over, where its building will stand. Its box reaches down to it
-- (floorBox), so the dot finds it below its hover too.
local LOOK_BOX_FLOOR_ATTRIBUTE = "LookBoxFloor"
-- The box of what the dot is already on, this many times its size to the look
-- ray: resting on its edge, the dot does not flick it off and on as a spinning
-- showcase or the camera's sway moves that edge back and forth
local SELECTED_GROWTH = 1.03
-- Swept past, not looked at: while the look turns faster than TURN_FAST
-- degrees a second, nothing new comes under the dot -- no outline, no select
-- -- and what is already there stays only as long as the dot is still on it.
-- The speed is taken at once as the turn quickens, and dies away over
-- TURN_SETTLE seconds as it eases, so the tail end of a flick is still a
-- sweep.
local TURN_FAST = 100
local TURN_SETTLE = 0.08

-- The attribute every bomb Tool carries
local BOMB_ATTRIBUTE = "IsBomb"

-- The attribute every totem Tool carries (TotemsService). Taken out, a totem
-- is carried over the head for placing, as a defence is
-- (TotemPlacementController) -- but that carry is the tool's, and goes with
-- it (totemCarry)
local TOTEM_ATTRIBUTE = "IsTotem"

-- The tag BarracksService puts on a placed defence's part, where its Sell or
-- Lift prompt sits (LiftDefenceController): for empty hands alone, never
-- reached for with a tool in hand (the user, 12-07: "all except already
-- placed defenses on the grid")
local PLACED_DEFENCE_TAG = "PlacedDefence"

-- Set on the local player, on this client only, while a click with a tool in
-- hand is the hold on what the dot is on rather than the tool's own: no shot
-- from a gun (BlasterController.clickIsPrompts), no totem placed
-- (placementPreview). The bomb hears it as POCKET_TARGETED_EVENT.
local PROMPT_CLICK_ATTRIBUTE = "PromptClick"

-- Longest a hold gone through with a totem in hand waits, the totem put
-- away, for the server to have taken back its carry before it presses
-- (_putAwayThenPress), in seconds
local PUT_AWAY_WAIT = 1.5

-- Set (on this client only) on the model looked at, for as long as it is: for
-- anything that shows being looked at its own way -- a tycoon button's
-- showcase opening up (TycoonShowcase)
local LOOKED_AT_ATTRIBUTE = "LookedAt"

--[=[
	What is looked at coming under the dot (its select) and leaving it (its
	deselect), flat -- what is looked at is this player's alone (LOOK_SOUNDS):

	  Showcase   a tycoon button, an upgrade or an unlock -- its prompt tagged
	             SHOWCASE_PROMPT_TAG
	  Proximity  a prompt marked PROXIMITY_SOUNDS_ATTRIBUTE by whoever made it:
	             the calculator, the petrol tank, a petrol pocket, the train's
	             sell stand, the Tesla tower's stand and a Tesla tower placed
	             out of it (LiftDefenceController)

	Anything else is looked at in silence. Looking from one straight to the
	next is only the select. No deselect until the last select has finished
	and the pair's `deselectAfter` more has gone by -- looked away from
	sooner, it is left in silence -- and none for a model taken away by what
	was done to it
	(picked up, sold, bought) -- gone from the world, or within
	USED_QUIET of a hold going through, where its own sound is the one heard.

	Each at `volume` of its catalog volume, played by InstantSound, so it is
	heard the moment the look lands rather than once a new copy has loaded.
	The Proximity pair is the UI buttons' hover too (UIHoverSounds), at the
	same volume.
]=]
local LOOK_SOUNDS = {
	Showcase = { select = "ShowcaseSelect", deselect = "ShowcaseDeselect", volume = 1, deselectAfter = 0.05 },
	Proximity = { select = "ProximitySelect", deselect = "ProximityDeselect", volume = 0.75, deselectAfter = 0.25 },
}
local PROXIMITY_SOUNDS_ATTRIBUTE = "ProximitySounds"
local SELECT_SOUND_GAP = 0.15
-- Each also follows how strongly the outline shows on what it is for
-- (_outlineAmount): this much of its volume at the faintest, all of it full
local LOOK_VOLUME_MIN = 0.3
local USED_QUIET = 1

-- Set on a prompt that can be used while carrying a barrel -- the train's
-- Sell. Every other prompt is off-limits with a barrel in hand.
local BARREL_PROMPT_ATTRIBUTE = "UsableWithBarrel"

-- Told to the bomb's own script (in the bomb Tool, in Studio) whenever it
-- changes: true while a bomb is in hand and the dot is on something to use
-- -- a petrol pocket or a hose, as it is named for, and since 12-07
-- anything else but a placed defence. The bomb then lets the click through
-- instead of throwing, and the click is that prompt's.
local POCKET_TARGETED_EVENT = "BombPocketTargeted"
-- A button whose press, with a bomb in hand and the dot on a pocket or a
-- hose, is the hold on that prompt rather than the button's own: the bomb's
-- THROW, a phone's one button for it (the bomb scripts mark it)
local HOLDS_PROMPT_ATTRIBUTE = "HoldsPrompt"

-- Told by the bomb's own script when a throw starts its reload: the os.clock()
-- it started and the one it ends, or nil to put the ring away (the bomb
-- unequipped). The same ring as the hold, round the dot, emptying as the
-- reload runs out.
local BOMB_RELOAD_EVENT = "BombReloading"

-- The upgrade tree's ScreenGui, and the barracks' defence map's
-- (BarracksViewController): while either is open, no look ray
local PERK_TREE_NAME = "PerkTreeUI"
local BARRACKS_VIEW_NAME = "BarracksView"
-- Seconds after it closes before a click can interact again: the click that
-- closed it must not count as a hold on the machine still under the dot,
-- reopening the tree it just shut
local AFTER_TREE_LOCKOUT = 0.4

local PromptHighlightController = {
	-- { [ProximityPrompt]: true } the prompts showing for this player now
	_shown = {},
	-- { [ProximityPrompt]: true } prompts Roblox has stopped showing that may
	-- still be in reach: off screen, as a thing's prompt is from inside it
	_near = {},
	_target = nil :: Instance?,
	_targetPrompt = nil :: ProximityPrompt?,
	_highlight = nil,
	_message = nil :: TextLabel?,
	-- The hold ring round the dot: the gradients that empty it
	_ring = nil :: Frame?,
	_ringRight = nil :: UIGradient?,
	_ringLeft = nil :: UIGradient?,

	-- The reload ring after a bomb is thrown: the hold ring's twin, and the
	-- os.clock() span it empties over
	_reloadRing = nil :: Frame?,
	_reloadRight = nil :: UIGradient?,
	_reloadLeft = nil :: UIGradient?,
	_reloadFrom = 0,
	_reloadUntil = 0,

	-- The click being held: on which prompt, since when. `_holdDone` is set
	-- once it has interacted, so a click kept down does not go again.
	_holdPrompt = nil :: ProximityPrompt?,
	_holdStart = 0,
	_holdDone = false,
	-- This hold's length: HOLD_TIME, or none for a prompt the click presses
	-- at once (PRESS_ON_CLICK_ATTRIBUTE). A finger's on one of those is
	-- pressed by a tap instead (_holdTap, _tapHold).
	_holdTime = HOLD_TIME,
	_holdTap = false,
	-- The prompt last pressed by the click itself, and when (PRESS_ON_CLICK_GAP)
	_clickedPrompt = nil :: ProximityPrompt?,
	_clickedAt = -math.huge,
	-- A finger's hold keeps its prompt as what is looked at for as long as it
	-- lasts (_keptHold): whether this one is a finger's, what was looked at as
	-- it began, and what the hands allowed then
	_holdSticky = false,
	_holdModel = nil :: Instance?,
	_holdLookBox = nil,
	_holdLookTarget = nil :: Instance?,
	_holdAllowed = nil :: string?,
	-- What the hands allowed this frame (allowedPrompts)
	_allowed = nil :: string?,
	-- Whether this hold's charge is sounding (_soundHold)
	_holdSounded = false,
	-- os.clock() before which no hold can begin
	_lockedUntil = 0,

	-- Whether the bomb has been told the dot is on a pocket -- or since 12-07
	-- anything else to use (POCKET_TARGETED_EVENT)
	_pocketTargeted = false,
	-- Whether the tool in hand has been told its click is the hold's
	-- (_setPromptClick)
	_promptClick = false,

	-- The model wobbling under a held click: { target, base, applied,
	-- toBottom }. Nil while nothing is held.
	_wobble = nil,

	-- The prompt marked Held: the one a click is being held on right now
	_heldPrompt = nil :: ProximityPrompt?,

	-- os.clock() the last select heard finishes, and of the last hold going
	-- through
	_selectEndsAt = -math.huge,
	_usedAt = -math.huge,
	-- How strongly the outline showed on what is looked at, last frame
	-- (_outlineAmount): what its deselect is heard by
	_targetAmount = 1,
	-- What the look ray last landed on, before any HighlightTarget: its box is
	-- a little bigger to the ray while it stays looked at (SELECTED_GROWTH)
	_lookTarget = nil :: Instance?,
	-- And that box, with how far it is reached from (_findTarget)
	_lookBox = nil,
	-- Every target in reach this frame, looked at or not: { target, prompt,
	-- box } (_findTarget), and the outlines of those but the one looked at,
	-- on a touch screen in third person (_refreshExtras)
	_inReach = {},
	_extras = {},
	-- Which way the look ray went last frame, and how fast it is turning, in
	-- degrees a second (_trackTurn)
	_lookDirection = nil :: Vector3?,
	_turnSpeed = 0,
}

-- Whether this is a touch screen in third person, with no dot (DotController)
PromptHighlightController.touchThird = touchThird

--[=[
	What the look ray has to hit for a prompt: what its HitTarget ObjectValue
	names if it has one, else the Model it is inside, or -- for a prompt on a
	loose part with no Model round it, like a placed defence's footprint --
	that part.
]=]
local function modelOf(prompt: ProximityPrompt): Instance?
	-- Named outright: an ObjectValue called HitTarget, for a prompt whose
	-- Model is bigger than the thing it is about -- one hose of the Hoses
	local named = prompt:FindFirstChild("HitTarget")
	if named and named:IsA("ObjectValue") and named.Value and named.Value.Parent then
		return named.Value
	end

	-- Workspace is itself a Model, so a prompt on a loose part finds it here.
	-- That is no target -- the part is.
	local model = prompt:FindFirstAncestorWhichIsA("Model")
	if model and model ~= workspace then
		return model
	end
	local parent = prompt.Parent
	if parent and parent:IsA("BasePart") then
		return parent
	end
	return nil
end

--[=[
	What gets outlined for a prompt: what the ray hit, unless the prompt names
	something else in an ObjectValue called HighlightTarget. A placed defence
	does: the ray hits its footprint part, but what you see is the model laid
	over it.
]=]
local function outlineOf(prompt: ProximityPrompt, hit: Instance): Instance
	local named = prompt:FindFirstChild("HighlightTarget")
	if named and named:IsA("ObjectValue") and named.Value and named.Value.Parent then
		return named.Value
	end
	return hit
end

--[=[
	Whether a press lands on a UI button -- the upgrade tree's close button
	sitting right where the dot is, for one. Such a press is that button's,
	never a hold on whatever model is behind it.

	Looked up at the press's own position rather than trusted to the
	"processed" flag, which not every button sets.
]=]
local function pressOnButton(input: InputObject): GuiObject?
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return nil
	end
	local position = input.Position
	for _, object in playerGui:GetGuiObjectsAtPosition(position.X, position.Y) do
		if object:IsA("GuiButton") and object.Visible and object.Name ~= "MouseUnlock" then
			return object
		end
	end
	return nil
end

-- How far a held finger may wander, in pixels, and still be a hold rather than
-- the camera being turned
local TOUCH_SLOP = 10

-- Whether what is carried is the totem `tool` in hand: its own carry, the
-- server's Defence named after it (BarracksService's CarryTotem) -- not a
-- defence or a barrel picked up before it was taken out, for which the
-- server refused it one
local function totemCarry(tool: Tool?): boolean
	if not (tool and tool:GetAttribute(TOTEM_ATTRIBUTE)) then
		return false
	end
	return LocalPlayer:GetAttribute("Defence") == tool.Name
end

-- A totem in hand, its placing preview up (placementPreview), which binds
-- every finger on a touch screen
local function totemInHand(): boolean
	local character = LocalPlayer.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	if tool and tool:GetAttribute(TOTEM_ATTRIBUTE) then
		return true
	end
	return false
end

-- The tool in the hands, if any
local function toolInHand(): Tool?
	local character = LocalPlayer.Character
	return if character then character:FindFirstChildOfClass("Tool") else nil
end

--[=[
	Which prompts the hands allow right now, and the tool in them:

	  "all"      empty hands -- anything
	  "bomb"     a bomb -- anything but a placed defence. A petrol pocket and
	             a hose's own Disconnect (UsableWithBomb) are used with the
	             bomb kept in hand (keptWithBomb); anything else puts it away
	             first (_putAwayThenPress)
	  "tool"     any other tool -- a gun, or a totem, carried over the head
	             for placing or about to be -- anything but a placed defence,
	             the tool put away first
	  "barrel"   a barrel carried -- only prompts marked UsableWithBarrel
	  nil        a defence carried, or dead -- none

	A carried defence takes the click for placing it, so it allows nothing --
	but for a totem's carry, which is its tool's and is put away with it.
]=]
local function allowedPrompts(character: Model?): (string?, Tool?)
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil, nil
	end

	local tool = character:FindFirstChildOfClass("Tool")
	if LocalPlayer:GetAttribute("Carry") and not totemCarry(tool) then
		if PetrolController:PlayerHasbarrel(LocalPlayer) then
			return "barrel", nil
		end
		return nil, nil
	end

	if not tool then
		return "all", nil
	end
	if tool:GetAttribute(BOMB_ATTRIBUTE) then
		return "bomb", tool
	end
	return "tool", tool
end

-- Where Roblox measures a prompt's reach from: the attachment, part or model
-- it is in
local function promptPosition(prompt: ProximityPrompt): Vector3?
	local parent = prompt.Parent
	if not parent then
		return nil
	end
	if parent:IsA("Attachment") then
		return parent.WorldPosition
	end
	if parent:IsA("BasePart") then
		return parent.Position
	end
	if parent:IsA("Model") then
		return parent:GetPivot().Position
	end
	return nil
end

-- A petrol pocket's prompt: inside a model tagged PetrolPocket
local function isPocketPrompt(prompt: ProximityPrompt): boolean
	local node = prompt.Parent
	while node and node ~= workspace do
		if CollectionService:HasTag(node, POCKET_TAG) then
			return true
		end
		node = node.Parent
	end
	return false
end

-- A placed defence's own prompt -- its Sell, or a totem's or the tesla
-- tower's Lift (LiftDefenceController) -- on the part BarracksService tags
-- PlacedDefence: for empty hands alone
local function isPlacedDefencePrompt(prompt: ProximityPrompt): boolean
	local node = prompt.Parent
	while node and node ~= workspace do
		if CollectionService:HasTag(node, PLACED_DEFENCE_TAG) then
			return true
		end
		node = node.Parent
	end
	return false
end

-- Used with a bomb kept in hand, as ever: a petrol pocket's prompt, to
-- connect a hose, and a hose's own Disconnect (UsableWithBomb)
local function keptWithBomb(prompt: ProximityPrompt): boolean
	return isPocketPrompt(prompt) or prompt:GetAttribute("UsableWithBomb") == true
end

-- What hides a petrol pocket from the look: anything solid in front of it --
-- the rock it is buried in -- but the player's own character and the pocket
-- itself (pocketInView)
local pocketSightParams = RaycastParams.new()
pocketSightParams.FilterType = Enum.RaycastFilterType.Exclude
pocketSightParams.RespectCanCollide = true
-- Rock this close in front of where the look goes into a pocket's box is
-- taken for the pocket's own face: the two can sit flush
local POCKET_SIGHT_SLACK = 0.5

-- What the look ray skips looking for a zombie in front of what it landed on
-- (_zombieInFront): what the blaster's rays skip (RAY_EXCLUDE_TAG) and
-- every player's character, which a shot goes through (castRays). Gathered
-- again at most every ZOMBIE_SIGHT_REFRESH seconds.
local zombieSightParams = RaycastParams.new()
zombieSightParams.FilterType = Enum.RaycastFilterType.Exclude
zombieSightParams.IgnoreWater = true
local ZOMBIE_SIGHT_REFRESH = 0.5
local zombieSightAt = -math.huge
local function refreshZombieSight()
	local now = os.clock()
	if now - zombieSightAt < ZOMBIE_SIGHT_REFRESH then
		return
	end
	zombieSightAt = now
	local exclude = CollectionService:GetTagged(BlasterConstants.RAY_EXCLUDE_TAG)
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(exclude, player.Character)
		end
	end
	zombieSightParams.FilterDescendantsInstances = exclude
end

--[=[
	Whether a petrol pocket is in view along the look: nothing solid between
	`origin` and `distance` studs along `direction`, where the look goes into
	the pocket's box. Its prompt asks Roblox for no line of sight
	(MiningController) -- that runs to the pocket's middle, buried behind rock
	from most places even where its face is bared, so whether it showed came
	and went with how far off the player stood -- and this stands in for it,
	along the dot.
]=]
local function pocketInView(origin: Vector3, direction: Vector3, distance: number, pocket: Instance): boolean
	local reach = distance - POCKET_SIGHT_SLACK
	if reach <= 0 then
		return true
	end
	local character = LocalPlayer.Character
	pocketSightParams.FilterDescendantsInstances = if character then { character, pocket } else { pocket }
	return workspace:Raycast(origin, direction * reach, pocketSightParams) == nil
end

--[=[
	The model under the dot with a prompt showing, and that prompt.

	The ray is tested against hitboxes, not the models themselves: a part named
	Hitbox where a model has one, or its bounding box. Only the hitboxes of
	models whose prompts are showing -- or hidden only for being off screen --
	are tested, so walls and everything else in the way are passed straight
	through.
]=]
--[=[
	What each target's hitbox was worked out to be, so it is not worked out
	again every frame: searching a big model for a Hitbox part and measuring
	its bounding box are both a walk over every part in it.

	  [target] = { hitbox = a Hitbox part, or nil,
	               offset = the bounding box relative to the target's pivot,
	               size, connections }

	Kept relative to the pivot, so a target that moves -- the train, a model
	wobbling under a held click -- is followed for the price of a GetPivot.
	Dropped and worked out afresh when the target gains or loses a part,
	leaves the world, or is scaled: a model grows in from nothing on an
	upgrade (playUpgradeSwap), and one measured mid-grow -- the new train's
	sell platform, its prompt showing at once with the train in (the user,
	12-02: "when upgrading the train, the TrainSell taged model doesnt do
	anything anymore") -- stayed that small, all but impossible to look at.
]=]
local hitboxCache = {}

local function forgetHitbox(target: Instance)
	local entry = hitboxCache[target]
	if not entry then
		return
	end
	hitboxCache[target] = nil
	for _, connection in entry.connections do
		connection:Disconnect()
	end
end

--[=[
	A target's hitbox: a part named Hitbox inside it if it has one, else the
	box it fills -- its bounding box, or a lone part's own. As a frame and a
	size, nil if it has neither.
]=]
local function hitboxOf(target: Instance): (CFrame?, Vector3?)
	-- A lone part is its own box, and costs nothing to read
	if target:IsA("BasePart") then
		return target.CFrame, target.Size
	end
	if not target:IsA("Model") then
		return nil, nil
	end

	local entry = hitboxCache[target]
	-- Scaled since it was measured: measured again (a Hitbox part is read
	-- live, so it never is)
	if entry and not entry.hitbox and entry.scale ~= (target :: Model):GetScale() then
		forgetHitbox(target)
		entry = nil
	end
	if not entry then
		entry = { connections = {} }

		local hitbox = target:FindFirstChild(HITBOX_NAME, true)
		if hitbox and hitbox:IsA("BasePart") then
			entry.hitbox = hitbox
		else
			local cframe, size = target:GetBoundingBox()
			entry.offset = target:GetPivot():ToObjectSpace(cframe)
			entry.size = size
			entry.scale = (target :: Model):GetScale()
		end

		local function changed()
			forgetHitbox(target)
		end
		table.insert(entry.connections, target.DescendantAdded:Connect(changed))
		table.insert(entry.connections, target.DescendantRemoving:Connect(changed))
		table.insert(entry.connections, target.AncestryChanged:Connect(function()
			if not target:IsDescendantOf(game) then
				forgetHitbox(target)
			end
		end))

		hitboxCache[target] = entry
	end

	if entry.hitbox then
		return entry.hitbox.CFrame, entry.hitbox.Size
	end
	return target:GetPivot() * entry.offset, entry.size
end

--[=[
	How far `from` is from the outside of `target`'s hitbox, in studs: zero
	anywhere inside it. What the outline fades by -- the same cached box the
	look ray uses, rather than HighlightManager measuring the model's bounding
	box afresh every frame.
]=]
-- How far `from` is from the outside of the box `cframe`/`size`: zero inside it
local function boxDistance(cframe: CFrame, size: Vector3, from: Vector3): number
	local offset = cframe:PointToObjectSpace(from)
	local half = size / 2
	return Vector3.new(
		math.max(math.abs(offset.X) - half.X, 0),
		math.max(math.abs(offset.Y) - half.Y, 0),
		math.max(math.abs(offset.Z) - half.Z, 0)
	).Magnitude
end

local function distanceToHitbox(target: Instance, from: Vector3): number?
	local cframe, size = hitboxOf(target)
	if not cframe then
		return nil
	end
	return boxDistance(cframe, size, from)
end

--[=[
	Where along the ray it enters the box, in studs, or nil if it misses (or the
	box is behind it). The ray is taken into the box's own frame, so a turned
	box is met as it stands, and each pair of faces narrows the stretch of ray
	that is inside all three. Starting inside the box reads as 0.
]=]
local function rayHitsBox(origin: Vector3, direction: Vector3, cframe: CFrame, size: Vector3): (number?, number?)
	local localOrigin = cframe:PointToObjectSpace(origin)
	local localDirection = cframe:VectorToObjectSpace(direction)
	local half = size / 2

	local enter, leave = -math.huge, math.huge
	for _, axis in { "X", "Y", "Z" } do
		local o = (localOrigin :: any)[axis]
		local d = (localDirection :: any)[axis]
		local h = (half :: any)[axis]

		if math.abs(d) < 1e-8 then
			-- Running parallel to this pair of faces: inside them or never
			if o < -h or o > h then
				return nil
			end
		else
			local a = (-h - o) / d
			local b = (h - o) / d
			if a > b then
				a, b = b, a
			end
			enter = math.max(enter, a)
			leave = math.min(leave, b)
			if enter > leave then
				return nil
			end
		end
	end

	if leave < 0 then
		return nil
	end
	-- And where it comes out again: what a box the camera stands in hides
	return math.max(enter, 0), leave
end

--[=[
	A tycoon button and the showcase over it as one box, in the frame of the
	button's own (`cframe`/`size`): that box stretched to take in every corner
	of the showcase's bounding box. The dot going from one to the other never
	drops through the gap between them, and the showcase rising and growing as
	it is looked at (TycoonShowcase) stays inside it. Measured fresh, as the
	showcase moves: it pops in, and is held up.
]=]
local function sharedBox(cframe: CFrame, size: Vector3, showcase: Model): (CFrame, Vector3)
	local low, high = -size / 2, size / 2
	local showcaseFrame, showcaseSize = showcase:GetBoundingBox()
	local half = showcaseSize / 2
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				local corner = cframe:PointToObjectSpace(
					showcaseFrame:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz))
				)
				low = low:Min(corner)
				high = high:Max(corner)
			end
		end
	end
	return cframe * CFrame.new((low + high) / 2), high - low
end

-- The box `cframe`/`size` stretched `studs` straight up (down, if less than
-- 0), in its own frame
local function stretchedBox(cframe: CFrame, size: Vector3, studs: number): (CFrame, Vector3)
	local up = cframe:VectorToObjectSpace(Vector3.yAxis * studs)
	local low = -size / 2 + up:Min(Vector3.zero)
	local high = size / 2 + up:Max(Vector3.zero)
	return cframe * CFrame.new((low + high) / 2), high - low
end

-- The box `cframe`/`size` stretched down to the world height `floor`, from
-- its lowest corner, if that is above it
local function floorBox(cframe: CFrame, size: Vector3, floor: number): (CFrame, Vector3)
	local half = size / 2
	local bottom = cframe.Position.Y
		- (
			math.abs(cframe.RightVector.Y) * half.X
			+ math.abs(cframe.UpVector.Y) * half.Y
			+ math.abs(cframe.LookVector.Y) * half.Z
		)
	if bottom <= floor then
		return cframe, size
	end
	return stretchedBox(cframe, size, floor - bottom)
end

function PromptHighlightController:_findTarget(allowed: string): (Instance?, ProximityPrompt?)
	local camera = workspace.CurrentCamera
	if not camera then
		return nil, nil
	end

	-- The models with a prompt showing, each with the prompt that is -- those
	-- the hands allow (usable)
	local showing = {}
	local candidates = {}
	-- Extra targets are measured fresh, not cached: a showcase grows in from
	-- nothing as it pops, and a box cached mid-pop would stay that small
	local fresh = {}
	-- [button target] = the showcase over it, the two one box (sharedBox)
	local shared = {}
	-- Every target in reach, looked at or not (_refreshExtras)
	local inReach = {}
	self._inReach = inReach

	-- Whether the hands allow `prompt` at all
	local function usable(prompt: ProximityPrompt): boolean
		-- A placed defence's Sell or Lift is for empty hands alone
		if (allowed == "bomb" or allowed == "tool") and isPlacedDefencePrompt(prompt) then
			return false
		end
		if allowed == "barrel" and not prompt:GetAttribute(BARREL_PROMPT_ATTRIBUTE) then
			return false
		end
		return true
	end

	for prompt in self._shown do
		if not prompt.Parent then
			self._shown[prompt] = nil
			continue
		end
		if not usable(prompt) then
			continue
		end
		local model = prompt.Parent and modelOf(prompt)
		if model and not showing[model] then
			showing[model] = prompt
			table.insert(candidates, model)
		end
	end

	-- Where the player is standing: what each target's own reach is measured
	-- from. Only the target looked at decides -- a prompt that covers both a
	-- button and a showcase standing far from it is in reach of whichever of the
	-- two is close, not of wherever the prompt itself happens to sit.
	local character = LocalPlayer.Character
	local root = character and character.PrimaryPart

	-- And the prompts Roblox has hidden all the same: off screen -- standing
	-- inside the thing, its prompt behind the camera or off to the side -- or
	-- one too many to show. Still tried, while the player is no further from
	-- one than Roblox shows it from; let go once they are.
	for prompt in self._near do
		local at = promptPosition(prompt)
		if not (root and at) or (root.Position - at).Magnitude > prompt.MaxActivationDistance then
			self._near[prompt] = nil
			continue
		end
		if not (prompt.Enabled and usable(prompt)) then
			continue
		end
		local model = modelOf(prompt)
		if model and not showing[model] then
			showing[model] = prompt
			table.insert(candidates, model)
		end
	end

	-- And the one being held, all the same. Roblox hides a prompt that needs a
	-- line of sight the moment anything crosses it, and a hold let go for that
	-- would be lost half way. Still only while the dot is on it (below) and the
	-- player is within its reach.
	local held = self._holdPrompt
	if held and not self._holdDone and held.Parent and held.Enabled and usable(held) then
		local at = promptPosition(held)
		if root and at and (root.Position - at).Magnitude <= held.MaxActivationDistance then
			local model = modelOf(held)
			if model and not showing[model] then
				showing[model] = held
				table.insert(candidates, model)
			end
		end
	end

	-- The showcases, each a target of its own: a child of its prompt's target
	-- named by the prompt's ExtraHitChild attribute -- a tycoon button's
	-- showcase, which may stand somewhere else entirely, a locked drill's dozens
	-- of studs from its button. Tried whether or not the button's own prompt is
	-- in reach: only the showcase itself decides, by its own box and how far the
	-- player is from it (below). Hitting it is hitting the prompt.
	for _, prompt in CollectionService:GetTagged(SHOWCASE_PROMPT_TAG) do
		if not (prompt:IsA("ProximityPrompt") and prompt.Parent and prompt.Enabled and usable(prompt)) then
			continue
		end
		local model = modelOf(prompt)
		local extraName = prompt:GetAttribute("ExtraHitChild")
		local extra = if model and type(extraName) == "string" then model:FindFirstChild(extraName) else nil
		if model and extra and extra:IsA("Model") and extra:GetAttribute(SHARED_LOOK_BOX_ATTRIBUTE) then
			-- Over its button: the button is the target, the two one box --
			-- tried, like any showcase, whether or not the prompt is in reach
			shared[model] = extra
			if not showing[model] then
				showing[model] = prompt
				table.insert(candidates, model)
			end
		elseif extra and not showing[extra] and extra:IsA("Model") then
			showing[extra] = prompt
			fresh[extra] = true
			table.insert(candidates, extra)
		end
	end
	if #candidates == 0 then
		return nil, nil
	end

	local point = aimPoint()
	local ray = camera:ViewportPointToRay(point.X, point.Y)
	local direction = ray.Direction.Unit

	-- The nearest hitbox the ray goes into. Only these boxes are tested, so
	-- walls and everything else are passed straight through. A box the camera
	-- is already inside wins over anything the ray only reaches past its far
	-- side (see below).
	local best, bestDistance = nil, math.huge
	-- The box the camera stands in, and how far along the ray it comes out of
	-- it -- the nearest exit, if it stands in more than one
	local inside, insideLeave = nil, math.huge
	-- Each target's box as measured this frame, so the one picked can be handed
	-- to the outline's fade
	local boxes = {}
	for _, target in candidates do
		local cframe, size
		local showcase = shared[target]
		if fresh[target] then
			cframe, size = (target :: Model):GetBoundingBox()
			local floor = target:GetAttribute(LOOK_BOX_FLOOR_ATTRIBUTE)
			if type(floor) == "number" then
				cframe, size = floorBox(cframe, size, floor)
			end
		else
			cframe, size = hitboxOf(target)
			if cframe and size and showcase then
				cframe, size = sharedBox(cframe, size, showcase)
			elseif cframe and size and target:GetAttribute(UNLOCK_BUTTON_ATTRIBUTE) then
				cframe, size = stretchedBox(cframe, size, UNLOCK_BUTTON_RISE)
			end
		end
		if cframe and size then
			boxes[target] = { cframe = cframe, size = size }
			local raySize = if target == self._lookTarget then size * SELECTED_GROWTH else size
			local distance, leave = rayHitsBox(ray.Origin, direction, cframe, raySize)
			-- Where the ray comes out of it again: a zombie nearer than that
			-- stands in front of it (_zombieInFront)
			boxes[target].leave = leave

			-- Out of reach of this target, however close its prompt is. A
			-- button sharing its box with its showcase goes by the further of
			-- the two reaches, as each did on its own.
			local away = if root then boxDistance(cframe, size, root.Position) else 0
			local prompt = showing[target]
			local extraName = prompt:GetAttribute("ExtraHitChild")
			local adder = PromptSetup.targetAdder(target, if type(extraName) == "string" then extraName else nil)
			if showcase then
				adder = math.max(adder, PromptSetup.targetAdder(showcase))
			end
			local reach = PromptSetup.lookReach(prompt) + adder
			boxes[target].reach = reach
			if away > reach then
				distance = nil
			else
				table.insert(inReach, { target = target, prompt = prompt, box = boxes[target] })
			end

			-- A pocket only where nothing solid stands in front of it: not
			-- through the rock it is buried in, as everything else is looked at
			if
				distance
				and distance > 0
				and isPocketPrompt(prompt)
				and not pocketInView(ray.Origin, direction, distance, target)
			then
				distance = nil
			end

			if distance and distance <= RAY_LENGTH then
				if distance <= 0 then
					if leave and leave < insideLeave then
						inside, insideLeave = target, leave
					end
				elseif distance < bestDistance then
					best, bestDistance = target, distance
				end
			end
		end
	end

	-- A box the camera stands in hides whatever the ray only reaches once it has
	-- come out the far side of it: standing in a big showcase and looking
	-- through it, a button far behind it is not what is being looked at. Only a
	-- box the ray goes into before leaving -- one inside it -- still wins.
	local hit = if best and bestDistance < insideLeave then best else inside or best

	-- What the outline fades by: how far the player is from the thing looked
	-- at. The outlined model can be bigger than that -- a tycoon button with its
	-- showcase standing far off on the building's own spot -- and measured to
	-- the button, walking up to the showcase faded its outline away.
	self._lookBox = if hit then boxes[hit] else nil
	self._lookTarget = hit

	if not hit then
		return nil, nil
	end
	local prompt = showing[hit]
	return outlineOf(prompt, hit), prompt
end

--[=[
	Makes `target`'s parts solid while it is outlined, and puts back the last
	one's see-through. Nil just puts back. See _setTarget.
]=]
function PromptHighlightController:_solidify(target: Instance?)
	local solid = self._solid
	if solid and solid.target == target then
		return
	end

	if solid then
		for part, transparency in solid.parts do
			if part.Parent then
				part.Transparency = transparency
			end
		end
		self._solid = nil
	end

	if not target then
		return
	end

	local parts = {}
	for _, descendant in target:GetDescendants() do
		-- Only the see-through ones; hidden parts stay hidden
		if descendant:IsA("BasePart") and descendant.Transparency > 0 and descendant.Transparency < 1 then
			parts[descendant] = descendant.Transparency
			descendant.Transparency = 0
		end
	end
	self._solid = { target = target, parts = parts }
end

--[=[
	How fast the look ray is turning (TURN_FAST): with the camera, or in third
	person with the mouse too. Taken every frame before anything can return
	early, so it is never measured across a gap.
]=]
function PromptHighlightController:_trackTurn(deltaTime: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local point = aimPoint()
	local direction = camera:ViewportPointToRay(point.X, point.Y).Direction.Unit
	local last = self._lookDirection
	self._lookDirection = direction
	if not last or deltaTime <= 0 then
		return
	end
	local turned = math.deg(math.acos(math.clamp(last:Dot(direction), -1, 1)))
	local settling = self._turnSpeed * math.exp(-deltaTime / TURN_SETTLE)
	self._turnSpeed = math.max(turned / deltaTime, settling)
end

-- A look sound's volume for an outline showing `amount` (0 faint to 1 full):
-- LOOK_VOLUME_MIN of its own up to all of it, in step
local function lookVolume(amount: number): number
	return LOOK_VOLUME_MIN + (1 - LOOK_VOLUME_MIN) * math.clamp(amount, 0, 1)
end

-- How looking at what `prompt` is on is heard (LOOK_SOUNDS), nil for silence
local function lookSoundsOf(prompt: ProximityPrompt?)
	if not prompt then
		return nil
	end
	if prompt:HasTag(SHOWCASE_PROMPT_TAG) then
		return LOOK_SOUNDS.Showcase
	end
	if prompt:GetAttribute(PROXIMITY_SOUNDS_ATTRIBUTE) then
		return LOOK_SOUNDS.Proximity
	end
	return nil
end

-- The dot moving from `old` (by `oldPrompt`) to `new` (by `newPrompt`), either
-- of them nothing: heard as a select or a deselect (LOOK_SOUNDS)
function PromptHighlightController:_soundTarget(
	old: Instance?,
	oldPrompt: ProximityPrompt?,
	new: Instance?,
	newPrompt: ProximityPrompt?
)
	local now = os.clock()
	local newSounds = if new then lookSoundsOf(newPrompt) else nil
	local oldSounds = if old then lookSoundsOf(oldPrompt) else nil
	if newSounds then
		-- As strong as the outline it comes onto, now: its box and reach are
		-- the new target's already (_findTarget, _setTarget)
		local volume = newSounds.volume * lookVolume(self:_outlineAmount())
		if InstantSound.play(newSounds.select, { volume = volume, gap = SELECT_SOUND_GAP }) then
			self._selectEndsAt = now + InstantSound.length(newSounds.select)
		end
	elseif
		old
		and oldSounds
		and old:IsDescendantOf(workspace)
		and now >= self._selectEndsAt + oldSounds.deselectAfter
		and now - self._usedAt > USED_QUIET
	then
		-- As strong as the outline it leaves was, the last frame it was on
		local volume = oldSounds.volume * lookVolume(self._targetAmount)
		InstantSound.play(oldSounds.deselect, { volume = volume, gap = SELECT_SOUND_GAP })
	end
end

--[=[
	How strongly the outline shows on what is looked at, 0 to 1: the
	HighlightManager's own fade by distance (full within MinDistance, gone at
	MaxDistance), measured to the same box the look ray hit -- without the
	pulse it dims far ones by, which would make it a coin toss. 1 with no box
	or no character to measure by.
]=]
function PromptHighlightController:_outlineAmount(): number
	local highlight = self._highlight
	local box = self._lookBox
	local from = highlight and highlight:_getCharacterPosition()
	if not (box and from) then
		return 1
	end
	return highlight:_calculateBaseAlpha(boxDistance(box.cframe, box.size, from))
end

-- Whether `model`, or what holds it, is lit by the tutorial (TutorialController's _lightPocket)
local TUTORIAL_LIT_ATTRIBUTE = "TutorialLit"
local function tutorialLit(model: Instance): boolean
	local at: Instance? = model
	while at and at ~= workspace do
		if at:GetAttribute(TUTORIAL_LIT_ATTRIBUTE) then
			return true
		end
		at = at.Parent
	end
	return false
end

function PromptHighlightController:_setTarget(model: Instance?, prompt: ProximityPrompt?)
	local highlight = self._highlight
	if not model then
		self._lookBox = nil
		self._lookTarget = nil
	end

	if prompt then
		-- Full outline up close, gone at the edge of the reach -- measured to
		-- what is looked at, the same as which target is picked, its
		-- ProximityAdder and all
		local box = self._lookBox
		local reach = if box and box.reach then box.reach else PromptSetup.lookReach(prompt)
		highlight.MaxDistance = reach
		highlight.MinDistance = reach * FULL_AT
		highlight.FlashStartDistance = reach
	end

	if model ~= self._target then
		self:_soundTarget(self._target, self._targetPrompt, model, prompt)
		if self._target then
			self._target:SetAttribute(LOOKED_AT_ATTRIBUTE, nil)
		end
		self._target = model
		if model then
			model:SetAttribute(LOOKED_AT_ATTRIBUTE, true)
		end
		-- Not on what the tutorial lights itself (TutorialController's TutorialLit: the pocket, in
		-- gold, through the rock): Roblox draws one Highlight on a thing, and this one, hidden
		-- behind walls, took the pocket's place, leaving the buried pocket unlit as it was aimed
		-- at (the user, 12-10)
		self._outlineSkipped = model ~= nil and tutorialLit(model)
		highlight:SetObject(if self._outlineSkipped then nil else model)

		-- Drawn through whatever stands in front for a prompt with a second
		-- target (a tycoon button's showcase). The showcase is see-through and
		-- usually stands exactly where the level 0 building already is, so an
		-- outline that only draws where nothing is in front of it never showed
		-- on it. And for a prompt marked OutlineOnTop: an upgrade panel's sign,
		-- whose own GUI, drawn a hair in front of its board, counts as standing
		-- in front of it -- the outline came out in broken white lines along
		-- the GUI's edges, inside the frame. Everything else keeps the usual
		-- one, hidden behind walls.
		local throughWalls = prompt ~= nil
			and (prompt:GetAttribute("ExtraHitChild") ~= nil or prompt:GetAttribute("OutlineOnTop") == true)
		highlight:_set(
			"DepthMode",
			if throughWalls then Enum.HighlightDepthMode.AlwaysOnTop else Enum.HighlightDepthMode.Occluded
		)

		-- Roblox draws no Highlight on see-through parts, and a showcase is
		-- see-through: outlined as it is, it never lit up. So while it is the
		-- one looked at, it is made solid -- and outlined -- and goes back to
		-- see-through the moment it is not.
		local extraName = prompt and prompt:GetAttribute("ExtraHitChild")
		local extra = if model and type(extraName) == "string" then model:FindFirstChild(extraName, true) else nil
		self:_solidify(extra)

	end

	-- The tutorial starting to light it, or done with it, while it is looked at
	if model and model == self._target then
		local skip = tutorialLit(model)
		if skip ~= (self._outlineSkipped == true) then
			self._outlineSkipped = skip
			highlight:SetObject(if skip then nil else model)
		end
	end

	self._targetPrompt = prompt
	-- Kept every frame, for the deselect once it is no longer looked at
	self._targetAmount = if model then self:_outlineAmount() else self._targetAmount
	self:_stepHold()
	self:_soundHold()
	self:_refreshMessage()
end

-- Presses `prompt`: its own hold is zero, so this is the press. Roblox fires
-- nothing for one it has hidden (off screen): a prompt made here is then
-- pressed by PromptSetup instead (onPress).
local function press(prompt: ProximityPrompt)
	local pressedAt = os.clock()
	prompt:InputHoldBegin()
	prompt:InputHoldEnd()
	PromptSetup.pressed(prompt, pressedAt)
end

--[=[
	Moves a held click along: interacts once it has been held its time
	(_holdTime) on the same prompt. Looking away from it, or it going, lets
	go.
]=]
function PromptHighlightController:_stepHold()
	local prompt = self._holdPrompt
	if not prompt or self._holdDone then
		return
	end

	if prompt ~= self._targetPrompt then
		self._holdPrompt = nil
		return
	end

	if os.clock() - self._holdStart >= self._holdTime then
		self._holdDone = true
		self._usedAt = os.clock()
		if self._holdTime <= 0 then
			-- Pressed by the click itself (PRESS_ON_CLICK_GAP)
			self._clickedPrompt = prompt
			self._clickedAt = self._usedAt
		end
		-- A tool in hand is put away first, and the press waits for it -- but
		-- for a bomb on a pocket or a hose, used with it in hand
		local character = LocalPlayer.Character
		local tool = character and character:FindFirstChildOfClass("Tool")
		if tool and not (tool:GetAttribute(BOMB_ATTRIBUTE) and keptWithBomb(prompt)) then
			self:_putAwayThenPress(prompt, tool)
			return
		end
		press(prompt)
	end
end

--[=[
	`tool` put away, then `prompt` pressed: a hold on it gone through with the
	tool in hand. Pressed once the hands are empty here and on the server --
	which refuses a barrel with an item in hand (BarrelService), and any
	pickup while a totem is still carried over the head, its carry given back
	as it is put away (TotemPlacementController): a frame later at least, the
	tool's own Unequipped run by then, and for a totem's carry up to
	PUT_AWAY_WAIT for the server to have taken it back -- pressed then
	whatever, a refusal saying why. Not pressed if the prompt has gone or
	been switched off meanwhile, or the player has died or respawned.
]=]
function PromptHighlightController:_putAwayThenPress(prompt: ProximityPrompt, tool: Tool)
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	local carried = totemCarry(tool)
	humanoid:UnequipTools()
	task.spawn(function()
		local deadline = os.clock() + PUT_AWAY_WAIT
		repeat
			task.wait()
		until not (carried and LocalPlayer:GetAttribute("Carry")) or os.clock() >= deadline
		if LocalPlayer.Character ~= character or humanoid.Health <= 0 then
			return
		end
		if not (prompt.Parent and prompt.Enabled) then
			return
		end
		press(prompt)
	end)
end

--[=[
	The ring filling, heard (DOT_LOAD_SOUND): started DOT_LOAD_CUT short of
	the hold going through -- and as far into itself as this frame came late
	-- so its cut lands on the press. A quick click is over before it starts.
	Let go of or looked away from sooner, it dies away; gone through, it has
	cut off on its own.
]=]
function PromptHighlightController:_soundHold()
	local charging = self._holdPrompt ~= nil and self._holdPrompt == self._targetPrompt and not self._holdDone
	if charging then
		local into = os.clock() - self._holdStart - (self._holdTime - DOT_LOAD_CUT)
		if not self._holdSounded and into >= 0 then
			self._holdSounded = InstantSound.play(DOT_LOAD_SOUND, { from = into })
		end
	elseif self._holdSounded then
		self._holdSounded = false
		if not self._holdDone then
			InstantSound.stop(DOT_LOAD_SOUND, DOT_LOAD_RELEASE)
		end
	end
end

-- What the dot is on: the thing outlined for its prompt, or nil
function PromptHighlightController:GetLookTarget(): Instance?
	return self._lookTarget
end

-- Whether the hold ring is up: a click being held on a prompt. The dot
-- hides for as long as it is.
function PromptHighlightController:IsInteracting(): boolean
	return self._ring ~= nil and self._ring.Visible
end

-- Whether the bomb's reload ring is up. The dot hides for this too.
function PromptHighlightController:IsReloading(): boolean
	return self._reloadRing ~= nil and self._reloadRing.Visible
end

--[=[
	While things are held by a finger on them (touchThird): the box of
	`object` -- { cframe, size } -- while it is in reach and outlined, there
	to be held; nil otherwise, or anywhere else. `object` is what was hit for
	its prompt, what is outlined for it, or a model either is in or holds.
	For the tutorial's frame round what a step is about (TutorialController).
]=]
function PromptHighlightController:GetReachBox(object: Instance): { cframe: CFrame, size: Vector3 }?
	if not (touchThird() and self._allowed) then
		return nil
	end
	for _, entry in self._inReach do
		for _, thing in { entry.target, outlineOf(entry.prompt, entry.target) } do
			if thing == object or thing:IsDescendantOf(object) or object:IsDescendantOf(thing) then
				return entry.box
			end
		end
	end
	return nil
end

--[=[
	Tells the bomb whether the click is a prompt's: true while a bomb is in
	hand and the dot is on something to use -- a pocket or a hose, and since
	12-07 anything else but a placed defence. Only on a change, so the bomb
	hears each flip once.
]=]
function PromptHighlightController:_setPocketTargeted(on: boolean)
	if on == self._pocketTargeted then
		return
	end
	self._pocketTargeted = on
	Meteor:Fire(POCKET_TARGETED_EVENT, on)
end

--[=[
	Tells the tool in hand whether its click is the hold's
	(PROMPT_CLICK_ATTRIBUTE): true while a tool is in hand and the dot is on
	something to use. Not on a touch screen in third person, with no dot: a
	finger there is the hold on whatever it lands on (TakesTouch). Only on
	a change.
]=]
function PromptHighlightController:_setPromptClick(on: boolean)
	if on == self._promptClick then
		return
	end
	self._promptClick = on
	LocalPlayer:SetAttribute(PROMPT_CLICK_ATTRIBUTE, if on then true else nil)
end

--[=[
	Whether a finger landing at `input` is the hold on something to use with
	a tool in hand -- asked by a totem's placing preview (placementPreview),
	which otherwise takes every finger landing on its grid, and by the press
	here, which that preview's binding marks processed. With the dot on
	something (PromptClick), any finger; on a touch screen in third person,
	with no dot, one landing on something itself -- looked for as a hold
	is (InputBegan), what is looked at left as it was.
]=]
function PromptHighlightController:TakesTouch(input: InputObject): boolean
	if self._promptClick then
		return true
	end
	local allowed = self._allowed
	if not ((allowed == "bomb" or allowed == "tool") and touchThird()) then
		return false
	end
	local inset = GuiService:GetGuiInset()
	local before = fingerPoint
	local lookBox, lookTarget, inReach = self._lookBox, self._lookTarget, self._inReach
	fingerPoint = Vector2.new(math.floor(input.Position.X + inset.X), math.floor(input.Position.Y + inset.Y))
	local _, prompt = self:_findTarget(allowed)
	fingerPoint = before
	self._lookBox, self._lookTarget, self._inReach = lookBox, lookTarget, inReach
	return prompt ~= nil
end

--[=[
	Whether a zombie is the first thing under the dot, nearer than where the
	look comes out of the box it landed on (_findTarget): the dot is on the
	zombie then, not on what it stands in front of. The look goes through
	everything else to find a prompt, so with a gun in hand a zombie at the
	tank would have had the click taken for the tank's hold, not its shot.
]=]
function PromptHighlightController:_zombieInFront(): boolean
	local camera = workspace.CurrentCamera
	if not camera then
		return false
	end
	local box = self._lookBox
	local reach = math.min(if box and box.leave then box.leave else RAY_LENGTH, RAY_LENGTH)
	if reach <= 0 then
		return false
	end
	refreshZombieSight()
	local point = aimPoint()
	local ray = camera:ViewportPointToRay(point.X, point.Y)
	local hit = workspace:Raycast(ray.Origin, ray.Direction.Unit * reach, zombieSightParams)
	return hit ~= nil and taggedNpcFromRay(hit.Instance) ~= nil
end

-- Near enough the same pose: what this frame's wobble left it at
local function samePose(a: CFrame, b: CFrame): boolean
	return (a.Position - b.Position).Magnitude < 1e-3
		and a.LookVector:Dot(b.LookVector) > 0.99999
		and a.UpVector:Dot(b.UpVector) > 0.99999
end

-- The middle of the target's underside: what it rocks about, so it tips on
-- its feet rather than spinning about its middle
local function bottomOf(target: PVInstance): CFrame
	local cframe, size
	if target:IsA("BasePart") then
		cframe, size = target.CFrame, target.Size
	else
		cframe, size = (target :: Model):GetBoundingBox()
	end
	return CFrame.new((cframe * CFrame.new(0, -size.Y / 2, 0)).Position)
end

--[=[
	A cute wobble on the model whose prompt is being held: it tips side to
	side, twists a little and hops, gently at first and more as the ring
	empties. Let go, looked away from, or fired, it is put back exactly where
	it stood.

	Something else may be moving it too -- the train rolling in, the drill's
	hammer -- so its own pose is read back every frame. Anything other than
	what the wobble left it at last frame is that something else's doing,
	and becomes where the wobble rocks from, rather than the wobble pinning
	a moving model to where it was when the hold began.
]=]
function PromptHighlightController:_updateWobble()
	local holding = self._holdPrompt ~= nil and self._holdPrompt == self._targetPrompt and not self._holdDone

	-- Whoever made the prompt can show the hold their own way: the prompt is
	-- marked Held for as long as the click is held on it, and one marked
	-- CustomHoldAnimation is left to them instead of wobbled -- a tycoon
	-- button pushes its top down
	local held = if holding then self._holdPrompt else nil
	if held ~= self._heldPrompt then
		if self._heldPrompt and self._heldPrompt.Parent then
			self._heldPrompt:SetAttribute("Held", nil)
		end
		self._heldPrompt = held
		if held then
			held:SetAttribute("Held", true)
		end
	end

	local target = if holding and not (held and held:GetAttribute("CustomHoldAnimation")) then self._target else nil
	if target and not target:IsA("PVInstance") then
		target = nil
	end

	local wobble = self._wobble
	if wobble and (wobble.target ~= target or not wobble.target.Parent) then
		if wobble.posed then
			-- Its own code puts it back, once told the wobble is over
			if wobble.target.Parent then
				wobble.target:SetAttribute(HOLD_WOBBLE_ATTRIBUTE, nil)
			end
		else
			-- Put back -- unless something else has moved it since, in which case
			-- where it is now is where it belongs
			local current = wobble.target.Parent and wobble.target:GetPivot()
			if current and wobble.applied and samePose(current, wobble.applied) then
				wobble.target:PivotTo(wobble.base)
			end
		end
		self._wobble = nil
		wobble = nil
	end

	if not target or not target.Parent then
		return
	end

	if not wobble then
		local base = target:GetPivot()
		wobble = {
			target = target,
			base = base,
			applied = nil,
			-- Where its underside is, in its own frame, so it can be found
			-- again from wherever it has been moved to
			toBottom = base:ToObjectSpace(bottomOf(target)),
			-- Posed by its own code: handed the wobble rather than moved
			posed = target:GetAttribute(POSED_RIG_ATTRIBUTE) == true,
		}
		self._wobble = wobble
	end

	-- Moved by something else since last frame: rock from there instead. Not
	-- one posed by its own code, which is never moved here, and rocks about
	-- where it stood when the hold began.
	if not wobble.posed then
		local current = target:GetPivot()
		if wobble.applied and not samePose(current, wobble.applied) then
			wobble.base = current
		end
	end

	local held = self:_heldShare()
	local strength = held * held
	local t = os.clock() * WOBBLE_SPEED

	local tilt = math.rad(WOBBLE_TILT) * strength
	local rock = CFrame.Angles(
		math.sin(t) * tilt * 0.5,
		math.sin(t * 0.5) * math.rad(WOBBLE_TWIST) * strength,
		math.sin(t * 1.3) * tilt
	)
	local hop = math.abs(math.sin(t)) * WOBBLE_HOP * strength

	local pivotPoint = (wobble.base * wobble.toBottom).Position
	local around = CFrame.new(pivotPoint)
	local rocked = CFrame.new(0, hop, 0) * around * rock * around:Inverse()

	if wobble.posed then
		target:SetAttribute(HOLD_WOBBLE_ATTRIBUTE, rocked)
		return
	end

	local posed = rocked * wobble.base
	target:PivotTo(posed)
	wobble.applied = posed
end

-- `sticky`: a finger's hold, kept on what it began on (_keptHold)
function PromptHighlightController:_beginHold(sticky: boolean?)
	local prompt = self._targetPrompt
	if not prompt or os.clock() < self._lockedUntil then
		return
	end
	-- Just pressed by a click: a second click right after presses nothing
	-- (PRESS_ON_CLICK_GAP)
	if prompt == self._clickedPrompt and os.clock() - self._clickedAt < PRESS_ON_CLICK_GAP then
		return
	end
	self._holdPrompt = prompt
	self._holdStart = os.clock()
	self._holdDone = false
	self._holdSticky = sticky == true
	self._holdModel = self._target
	self._holdLookBox = self._lookBox
	self._holdLookTarget = self._lookTarget
	self._holdAllowed = self._allowed

	-- One the click presses at once (PRESS_ON_CLICK_ATTRIBUTE), with no tool
	-- in hand -- or a petrol pocket, with the bomb in hand (the user, 12-10:
	-- "having a bomb in your hand lets you 1 tap connect the petrol
	-- pockets"): the mouse's click presses it now, a finger's as it is let
	-- go (_tapHold)
	local tool = toolInHand()
	local quick = (prompt:GetAttribute(PRESS_ON_CLICK_ATTRIBUTE) == true and tool == nil)
		or (
			tool ~= nil
			and tool:GetAttribute(BOMB_ATTRIBUTE) == true
			and (isPocketPrompt(prompt) or prompt:GetAttribute(BOMB_TAP_ATTRIBUTE) == true)
		)
	self._holdTap = quick and self._holdSticky
	self._holdTime = if quick and not self._holdSticky then 0 else HOLD_TIME
	if self._holdTime <= 0 then
		self:_stepHold()
	end
end

function PromptHighlightController:_endHold()
	-- A finger's hold on a touch screen in third person: looked at from the
	-- middle again
	fingerPoint = nil
	self._holdPrompt = nil
	self._holdDone = false
	self._holdSticky = false
	self._holdModel = nil
	self._holdLookBox = nil
	self._holdLookTarget = nil
	self._holdTime = HOLD_TIME
	self._holdTap = false
end

-- How far the hold has gone, 0 to 1: all of it once it has gone through,
-- or at once for one the click presses at once
function PromptHighlightController:_heldShare(): number
	if self._holdDone or self._holdTime <= 0 then
		return 1
	end
	return math.clamp((os.clock() - self._holdStart) / self._holdTime, 0, 1)
end

--[=[
	A finger let go where it came down, on a prompt the click presses at
	once (_holdTap): a tap, which presses it. A finger that wandered was
	turning the camera, and let go of it already (TOUCH_SLOP).
]=]
function PromptHighlightController:_tapHold()
	if not (self._holdTap and self._holdPrompt) or self._holdDone then
		return
	end
	self._holdTime = 0
	self:_stepHold()
end

--[=[
	The prompt a finger is holding, kept as what is looked at until the hold
	goes through or is let go -- while it can still be used: there, switched
	on, still within Roblox's reach (shown, or hidden only for being off
	screen), and under the same hands.

	A touch screen's camera turns with every wander of a held finger, a few
	degrees for a few pixels, well inside the slop that tells a hold from a
	turn (TOUCH_SLOP). That was enough to slide the dot off a pocket's bared
	face onto the rock round it, letting go of the hold a moment in (the
	user, 11-21: "he was holding, the petrol pocket animation started and then
	after like 0.2-0.3s, it just stopped"). A finger that wanders further is
	turning the camera, and lets go as ever. The mouse holds still: its hold
	keeps to the dot.
]=]
function PromptHighlightController:_keptHold(): ProximityPrompt?
	local prompt = self._holdPrompt
	local model = self._holdModel
	if not (self._holdSticky and prompt and model) or self._holdDone then
		return nil
	end
	if not (prompt.Parent and prompt.Enabled and model.Parent) then
		return nil
	end
	if not (self._shown[prompt] or self._near[prompt]) or self._allowed ~= self._holdAllowed then
		return nil
	end
	return prompt
end

--[=[
	The one line under the dot: the prompt's action, "Pick up", and the hold
	ring round the dot. Rewritten every frame, so a prompt whose text changes
	(the train's price) stays current.
]=]
function PromptHighlightController:_refreshMessage()
	local message = self._message
	if not message then
		return
	end

	local prompt = self._targetPrompt
	if not prompt then
		message.Visible = false
		self._ring.Visible = false
		return
	end

	message.Text = prompt.ActionText
	message.Visible = true

	-- The ring only while the click is being held on this prompt
	if self._holdPrompt ~= prompt then
		self._ring.Visible = false
		return
	end
	self:_setRing(self:_heldShare())
end

--[=[
	Empties the ring by `held` (0..1), like a pie: clockwise from 12 o'clock,
	the part held so far gone, the rest still showing.

	Two halves, each clipped to its side of the circle. A hard-edged gradient
	on each hides everything on one side of a line through the centre; turning
	the gradient turns that line. The right half empties over the first half
	of the hold, the left half over the second.
]=]
local function setPie(ring: Frame, right: UIGradient, left: UIGradient, held: number)
	ring.Visible = held < 1
	local angle = held * 360
	right.Rotation = math.min(angle, 180)
	left.Rotation = math.max(angle - 180, 0)
end

function PromptHighlightController:_setRing(held: number)
	setPie(self._ring, self._ringRight, self._ringLeft, held)
end

--[=[
	The bomb's reload, on the reload ring: full as the bomb leaves the hand,
	emptying the same way the hold ring does until the next one is ready.
	Out of the way while the hold ring is up, which sits in the same spot.
]=]
function PromptHighlightController:_updateReloadRing()
	local ring = self._reloadRing
	if not ring then
		return
	end

	local now = os.clock()
	local span = self._reloadUntil - self._reloadFrom
	if now >= self._reloadUntil or span <= 0 or (self._ring and self._ring.Visible) then
		ring.Visible = false
		return
	end

	setPie(ring, self._reloadRight, self._reloadLeft, math.clamp((now - self._reloadFrom) / span, 0, 1))
end

--[=[
	A pie ring round the dot, in `gui`: the ring frame, and the gradients on
	its right and left halves that empty it (see setPie). Starts hidden.
]=]
local function makeRing(gui: ScreenGui, name: string): (Frame, UIGradient, UIGradient)
	local ring = Instance.new("Frame")
	ring.Name = name
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Size = UDim2.fromOffset(RING_SIZE, RING_SIZE)
	ring.BackgroundTransparency = 1
	ring.Visible = false
	ring.Parent = gui

	-- On the aim point -- the middle of the screen, or the mouse in third
	-- person -- every frame, rounded to a whole pixel (see aimPoint). Round a
	-- holding finger, grown to show past it (FINGER_RING_SCALE).
	local scale = Instance.new("UIScale")
	scale.Parent = ring
	RunService.RenderStepped:Connect(Profiler.wrap("Highlight.Ring", function()
		local point = aimPoint()
		ring.Position = UDim2.fromOffset(point.X, point.Y)
		local wanted = if fingerPoint then FINGER_RING_SCALE else 1
		if scale.Scale ~= wanted then
			scale.Scale = wanted
		end
	end))

	-- Hidden on the side the sequence starts (`hiddenFirst`) or ends, with a
	-- hard edge down the middle
	local function halfGradient(hiddenFirst: boolean): NumberSequence
		local first, last = if hiddenFirst then 1 else 0, if hiddenFirst then 0 else 1
		return NumberSequence.new({
			NumberSequenceKeypoint.new(0, first),
			NumberSequenceKeypoint.new(0.5, first),
			NumberSequenceKeypoint.new(0.501, last),
			NumberSequenceKeypoint.new(1, last),
		})
	end

	-- One side of the circle: a clip the width of half the ring, with the
	-- whole circle inside it, shifted so only its own half shows
	local function half(side: string, offset: number, hiddenFirst: boolean): UIGradient
		local clip = Instance.new("Frame")
		clip.Name = side
		clip.Position = UDim2.fromOffset(offset, 0)
		clip.Size = UDim2.fromOffset(RING_SIZE / 2, RING_SIZE)
		clip.BackgroundTransparency = 1
		clip.ClipsDescendants = true
		clip.Parent = ring

		local circle = Instance.new("Frame")
		circle.Position = UDim2.fromOffset(-offset, 0)
		circle.Size = UDim2.fromOffset(RING_SIZE, RING_SIZE)
		-- Lamp-lit cream, the HUD's own white
		circle.BackgroundColor3 = Color3.fromRGB(255, 246, 228)
		circle.BackgroundTransparency = RING_TRANSPARENCY
		circle.BorderSizePixel = 0
		circle.Parent = clip

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = circle

		local gradient = Instance.new("UIGradient")
		gradient.Transparency = halfGradient(hiddenFirst)
		gradient.Parent = circle
		return gradient
	end

	-- Right: the hidden side starts on the left, out of its clip, and turns
	-- in over the first half of the hold. Left: the hidden side starts on
	-- the right, likewise out of view, and turns in over the second half.
	local right = half("Right", RING_SIZE / 2, true)
	local left = half("Left", 0, false)
	return ring, right, left
end

function PromptHighlightController:_makeMessage()
	local gui = Instance.new("ScreenGui")
	gui.Name = "PromptMessage"
	gui.ResetOnSpawn = false
	-- Measured from the true middle of the screen, as the dot is
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 5
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")

	local message = Instance.new("TextLabel")
	message.Name = "Message"
	message.AnchorPoint = Vector2.new(0.5, 0)
	message.Position = UDim2.new(0.5, 0, 0.5, MESSAGE_GAP)
	message.AutomaticSize = Enum.AutomaticSize.XY
	message.Size = UDim2.fromOffset(0, 0)
	-- The lobby's look (UiDraw): dark wood, a thin gold rim, cream words
	message.BackgroundColor3 = Color3.fromRGB(30, 18, 11)
	message.BackgroundTransparency = 0.18
	message.BorderSizePixel = 0
	message.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
	message.TextColor3 = Color3.fromRGB(250, 222, 176)
	message.TextStrokeColor3 = Color3.fromRGB(14, 8, 4)
	message.TextStrokeTransparency = 0.55
	message.Text = ""
	message.Visible = false
	message.Parent = gui

	local rim = Instance.new("UIStroke")
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Color = Color3.fromRGB(200, 160, 92)
	rim.Transparency = 0.25
	rim.Thickness = 1.5
	rim.Parent = message

	-- Sized for the screen, as the HUD is: 18 on a 900 pixel tall screen
	local function fit()
		local camera = workspace.CurrentCamera
		local height = if camera then camera.ViewportSize.Y else 900
		message.TextSize = math.clamp(math.round(18 * height / 900), 15, 26)
	end
	fit()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end

	-- Under the aim point, wherever that is this frame -- over a holding
	-- finger, clear of its ring
	RunService.RenderStepped:Connect(Profiler.wrap("Highlight.Message", function()
		local point = aimPoint()
		if fingerPoint then
			message.AnchorPoint = Vector2.new(0.5, 1)
			local above = RING_SIZE * FINGER_RING_SCALE / 2 + FINGER_MESSAGE_GAP
			message.Position = UDim2.fromOffset(point.X, point.Y - above)
		else
			message.AnchorPoint = Vector2.new(0.5, 0)
			message.Position = UDim2.fromOffset(point.X, point.Y + MESSAGE_GAP)
		end
	end))

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = message

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 12)
	padding.PaddingRight = UDim.new(0, 12)
	padding.PaddingTop = UDim.new(0, 5)
	padding.PaddingBottom = UDim.new(0, 6)
	padding.Parent = message

	-- The hold ring, and the bomb's reload ring, both centred on the dot
	self._ring, self._ringRight, self._ringLeft = makeRing(gui, "HoldRing")
	self._reloadRing, self._reloadRight, self._reloadLeft = makeRing(gui, "ReloadRing")

	self._message = message
end

-- One outline, set up the way every outline here is. `boxOf(manager)` the
-- box its fade is measured to, for one of the extra outlines; the one looked
-- at goes by the look ray's box.
local function makeHighlight(boxOf: ((any) -> any)?)
	local highlight = HighlightManager.new({
		Object = nil,
		FillColor = Color3.new(1, 1, 1),
		OutlineColor = Color3.new(1, 1, 1),
	})

	-- The outline, and a faint fill to make it read bolder -- Roblox draws the
	-- outline at one fixed thickness. HighlightManager fills to 0.25
	-- transparency at full strength; this keeps its fade with distance but
	-- tops the fill out at FILL_STRENGTH.
	local baseSet = highlight._set
	highlight._set = function(manager, prop, value)
		if prop == "FillTransparency" and type(value) == "number" then
			local strength = math.clamp((1 - value) / 0.75, 0, 1)
			value = 1 - strength * FILL_STRENGTH
		end
		return baseSet(manager, prop, value)
	end

	-- The fade is measured to the same box the look ray hit, else the outlined
	-- object's cached hitbox
	local baseDistance = highlight._surfaceDistance
	highlight._surfaceDistance = function(manager, from)
		local box = if boxOf then boxOf(manager) else PromptHighlightController._lookBox
		if box then
			return boxDistance(box.cframe, box.size, from)
		end

		local object = manager.Object
		if object then
			local distance = distanceToHitbox(object, from)
			if distance then
				return distance
			end
		end
		return baseDistance(manager, from)
	end

	highlight:Start()
	return highlight
end

--[=[
	On a touch screen in third person (touchThird), everything else in reach
	outlined too, besides the one looked at: each by an outline of its own,
	fading with its own distance as that one's does -- up to
	MAX_EXTRA_OUTLINES of them. Anywhere else, or with hands that allow
	nothing, none.
]=]
function PromptHighlightController:_refreshExtras()
	local list = {}
	if touchThird() and self._allowed then
		for _, entry in self._inReach do
			local outline = outlineOf(entry.prompt, entry.target)
			-- Not what the tutorial lights itself, in gold (tutorialLit): this outline, hidden behind
			-- walls, took the buried pocket's place on a touch screen (the user, 12-10)
			if outline ~= self._target and not (outline and tutorialLit(outline)) and #list < MAX_EXTRA_OUTLINES then
				table.insert(list, { outline = outline, prompt = entry.prompt, box = entry.box })
			end
		end
	end

	local extras = self._extras
	for index, item in list do
		local highlight = extras[index]
		if not highlight then
			highlight = makeHighlight(function(manager)
				return manager._box
			end)
			extras[index] = highlight
		end
		highlight._box = item.box
		local reach = item.box.reach or PromptSetup.lookReach(item.prompt)
		highlight.MaxDistance = reach
		highlight.MinDistance = reach * FULL_AT
		highlight.FlashStartDistance = reach
		if highlight.Object ~= item.outline then
			highlight:SetObject(item.outline)
			-- Through walls for the same prompts the one looked at is (_setTarget)
			local prompt = item.prompt
			local throughWalls = prompt:GetAttribute("ExtraHitChild") ~= nil
				or prompt:GetAttribute("OutlineOnTop") == true
			highlight:_set(
				"DepthMode",
				if throughWalls then Enum.HighlightDepthMode.AlwaysOnTop else Enum.HighlightDepthMode.Occluded
			)
		end
	end
	for index = #list + 1, #extras do
		local highlight = extras[index]
		if highlight.Object ~= nil then
			highlight._box = nil
			highlight:SetObject(nil)
		end
	end
end

function PromptHighlightController:onStart()
	self._highlight = makeHighlight()

	-- Made and fetched ahead, so even the first look and hold are heard at once
	local keys = { DOT_LOAD_SOUND }
	for _, pair in LOOK_SOUNDS do
		table.insert(keys, pair.select)
		table.insert(keys, pair.deselect)
	end
	InstantSound.preload(keys)

	self:_makeMessage()

	-- The click, or a finger on a touch screen. Not one landing on a button.
	local function isPress(input: InputObject): boolean
		return input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
	end
	-- What is holding now -- the mouse's button, or the one finger on a touch
	-- screen -- and where that finger came down
	local holding: InputObject? = nil
	local holdFrom: Vector3? = nil
	UserInputService.InputBegan:Connect(function(input, processed)
		if not isPress(input) then
			return
		end
		local touch = input.UserInputType == Enum.UserInputType.Touch

		local button = pressOnButton(input)
		-- The THROW button with the dot on a pocket or a hose: its press is the
		-- hold on that prompt, its throw standing aside as the click's does --
		-- on a phone, the one button there is to press for it (the user,
		-- 11-21, of connecting a pocket: "especially on phones")
		local onHoldButton = button ~= nil
			and self._pocketTargeted
			and button:GetAttribute(HOLDS_PROMPT_ATTRIBUTE) == true
		if onHoldButton then
			button = nil
		end
		-- The bomb binds the click through ContextActionService, which marks
		-- it processed even when it lets it through for a pocket -- that one
		-- is still the hose's, and since 12-07 so is one on anything else to
		-- use. A totem's placing preview binds every finger on a touch screen
		-- the same way, letting through one that is a hold here (TakesTouch).
		if self._pocketTargeted and not button then
			processed = false
		end
		if touch and not button and totemInHand() and self:TakesTouch(input) then
			processed = false
		end
		if processed or button then
			-- A UI click: nothing behind it is held, now or for a moment after
			-- -- the button may close its screen and leave the dot on a model.
			-- A finger on a button (the jump, the shoot) leaves the hold another
			-- finger has going alone, though.
			if not touch then
				self:_endHold()
			end
			self._lockedUntil = os.clock() + AFTER_TREE_LOCKOUT
			return
		end

		-- On a touch screen, only a finger that comes down on open screen: the
		-- thumbstick's ground takes every touch on its side without marking it
		-- processed, and walking up to something is no hold on it
		if touch and not onHoldButton and isOnThumbstick(input.Position) then
			return
		end

		-- No dot on a touch screen in third person (touchThird): the hold is
		-- on whatever in reach is under the finger itself, found by a ray from
		-- it that tests only the things themselves -- never the character in
		-- front of the camera. A finger on nothing turns the camera, as ever.
		if touch and not onHoldButton and touchThird() then
			local allowed = self._allowed
			if not allowed or os.clock() < self._lockedUntil then
				return
			end
			local inset = GuiService:GetGuiInset()
			local before = fingerPoint
			fingerPoint = Vector2.new(math.floor(input.Position.X + inset.X), math.floor(input.Position.Y + inset.Y))
			local model, prompt = self:_findTarget(allowed)
			if not prompt then
				-- Another finger's hold, if one is going, is left as it was
				fingerPoint = before
				return
			end
			self:_setTarget(model, prompt)
			holding = input
			holdFrom = input.Position
			self:_beginHold(true)
			return
		end

		holding = input
		-- Where the finger came down, to tell a hold from a turn of the camera
		-- (TOUCH_SLOP) -- but for one on the THROW button, which turns nothing
		-- however it rolls about on it
		holdFrom = if touch and not onHoldButton then input.Position else nil
		self:_beginHold(touch)
	end)
	-- A held finger that wanders is the camera being turned, not a hold
	UserInputService.InputChanged:Connect(function(input)
		if input == holding and holdFrom and (input.Position - holdFrom).Magnitude > TOUCH_SLOP then
			holding = nil
			self:_endHold()
		elseif input == holding and fingerPoint then
			-- The ring and the action kept under the finger as it rolls about
			local inset = GuiService:GetGuiInset()
			fingerPoint = Vector2.new(math.floor(input.Position.X + inset.X), math.floor(input.Position.Y + inset.Y))
		end
	end)
	-- Let go: the click, or that finger -- another finger lifted (off the
	-- thumbstick, the jump) leaves it held
	UserInputService.InputEnded:Connect(function(input)
		if input == holding or input.UserInputType == Enum.UserInputType.MouseButton1 then
			-- A finger let go where it came down: a tap, which presses one the
			-- click presses at once (_tapHold)
			if input == holding and input.UserInputType == Enum.UserInputType.Touch then
				self:_tapHold()
			end
			holding = nil
			self:_endHold()
		end
	end)

	-- Roblox's own word on which prompts this player can use right now. Every
	-- prompt is set up by whatever made it (PromptSetup); one that was missed is
	-- set up here, the first time it shows.
	ProximityPromptService.PromptShown:Connect(function(prompt)
		PromptSetup.apply(prompt)
		self._shown[prompt] = true
		self._near[prompt] = nil
	end)
	-- Hidden is not always out of reach: one that needs no line of sight is
	-- also hidden for being off screen, and is kept trying (_findTarget). One
	-- that does need it goes by Roblox's word. A pocket needs none of Roblox's:
	-- the rock in front of it is looked for along the dot (pocketInView).
	ProximityPromptService.PromptHidden:Connect(function(prompt)
		self._shown[prompt] = nil
		if not prompt.RequiresLineOfSight then
			self._near[prompt] = true
		end
	end)

	local playerGui = LocalPlayer:WaitForChild("PlayerGui")

	-- The upgrade tree open, or the barracks' defence map: the mouse is on its
	-- buttons, not looking at the world, so nothing is cast for
	local function screenUp(name: string): boolean
		local screen = playerGui:FindFirstChild(name)
		return screen ~= nil and screen:IsA("ScreenGui") and screen.Enabled
	end
	local function treeOpen(): boolean
		return screenUp(PERK_TREE_NAME) or screenUp(BARRACKS_VIEW_NAME)
	end

	RunService.RenderStepped:Connect(Profiler.wrap("Highlight.Targeting", function(deltaTime: number)
		self:_trackTurn(deltaTime)
		local character = LocalPlayer.Character
		if treeOpen() then
			-- Whatever was being held is let go, and stays let go a moment
			-- past the tree closing
			self:_endHold()
			self._lockedUntil = os.clock() + AFTER_TREE_LOCKOUT
			self:_setTarget(nil, nil)
			self:_setPromptClick(false)
			table.clear(self._inReach)
			self:_refreshExtras()
			return
		end
		local allowed, tool = allowedPrompts(character)
		self._allowed = allowed
		if not allowed then
			self:_setPocketTargeted(false)
			self:_setPromptClick(false)
			self:_setTarget(nil, nil)
			table.clear(self._inReach)
			self:_refreshExtras()
			return
		end
		local model, prompt = self:_findTarget(allowed)
		-- A zombie in front of it, a tool in hand: the dot is on the zombie,
		-- and the click is the tool's (_zombieInFront)
		if prompt and tool and self:_zombieInFront() then
			model, prompt = nil, nil
		end
		-- Swept past rather than looked at: nothing new taken (TURN_FAST)
		if model ~= self._target and self._turnSpeed > TURN_FAST then
			model, prompt = nil, nil
		end
		-- A finger's hold keeps to what it began on (_keptHold)
		local kept = self:_keptHold()
		if kept then
			model, prompt = self._holdModel, kept
			self._lookBox, self._lookTarget = self._holdLookBox, self._holdLookTarget
		end
		self:_setTarget(model, prompt)
		-- Everything else in reach outlined too, on a touch screen in third
		-- person
		self:_refreshExtras()

		-- A tool in hand with the dot on something to use: the click is the
		-- hold on that -- the bomb does not go off with it, the gun fires
		-- nothing and the totem is not placed
		local onPrompt = tool ~= nil and self._targetPrompt ~= nil
		self:_setPocketTargeted(allowed == "bomb" and onPrompt)
		self:_setPromptClick(onPrompt and not touchThird())
	end))

	-- Its own connection, so it also runs on the frames the targeting above
	-- returns early from -- which is exactly when a wobble has to be put back
	RunService.RenderStepped:Connect(Profiler.wrap("Highlight.Wobble", function()
		self:_updateWobble()
		self:_updateReloadRing()
	end))

	Meteor:Subscribe(BOMB_RELOAD_EVENT, function(from, untilTime)
		if type(from) == "number" and type(untilTime) == "number" then
			self._reloadFrom, self._reloadUntil = from, untilTime
		else
			self._reloadFrom, self._reloadUntil = 0, 0
		end
	end)
end

return PromptHighlightController
