--!nonstrict

--[=[
	Builds the visual for every placed defence in the world.

	Driven by the part the server stands where a defence was built, not by the
	client that placed it: the part is tagged and replicated, so every client
	sees every defence, and one appearing is the same code path whether you
	placed it or joined after someone else did.

	The part carries the name and level as attributes, and the models live in
	ReplicatedStorage, so nothing here has to be told anything extra.

	Removal comes free. The tag going away -- a trap exploding, the part being
	destroyed -- runs the observer's cleanup, which takes the model with it.
	How it goes depends on why: broken by the wave, it falls apart into rubble
	(playCollapse); sold, or swapped for another, it bursts apart
	(playSwapOut); anything else simply goes.
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiler = shared("Profiler")
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Observers = shared("Observers")
local defenceHealthBar = shared("defenceHealthBar")
local modelYawCorrection = shared("modelYawCorrection")
local playCollapse = shared("playCollapse")
local playPlacement = shared("playPlacement")
local playThrow = shared("playThrow")
local TotemConfig = shared("TotemConfig")

-- A part counts as just placed -- and gets the placement animation -- for this
-- long after the server put it down. Anything older was already standing.
local FRESH_PLACEMENT = 2

-- The tag BarracksService puts on placed defence parts
local PLACED_TAG = "PlacedDefence"

-- The tesla tower hums while it stands, at this share of the hum's volume
local TESLA_TOWER = "TeslaTower"
local TESLA_HUM_VOLUME = 0.48

-- Set on a model for as long as its drop-in animation runs (playPlacement)
local PLACING_ATTRIBUTE = "Placing"

-- Swapped out: a defence replaced by one of the same kind placed over it. The
-- old model flashes white and bursts apart -- every piece of it flung up and
-- out from the middle, spinning, falling and fading -- as the new one slams in
-- with the placement animation.
--
-- The client is never told a defence was replaced rather than lifted or
-- broken, so it looks: a removed defence with a new one of its kind standing
-- where it stood -- now, or arriving within SWAP_WAIT, as the server's two
-- changes can land either way round -- was swapped. Anything else goes as it
-- always did, just that much later at most.
local SWAP_WAIT = 0.15
-- The old one holds until the new one is on top of it: this long after the new
-- one's drop began, it bursts. A new one still being thrown there is waited
-- for, up to SWAP_THROW_WAIT.
local SWAP_HIT_DELAY = 0.31
local SWAP_THROW_WAIT = 2
local SWAP_TIME = 1 -- seconds the pieces fly for
local SWAP_FADE_FROM = 0.45 -- share of it after which they fade out
local SWAP_OUT_SPEED = { 14, 28 } -- studs a second outward, each piece its own
local SWAP_UP_SPEED = { 22, 38 } -- studs a second upward
local SWAP_SPIN = { 6, 16 } -- radians a second
local SWAP_GRAVITY = 110
local SWAP_FLASH_TIME = 0.25 -- the white flash on the hit
local SWAP_FLASH_COLOR = Color3.new(1, 1, 1)
-- What keeps it cheap. Only the biggest pieces fly: they are lifted out into a
-- debris model of their own and the old model goes in one Destroy, so the rest
-- never get a write each. The flying pieces cast no shadow and are left out of
-- collision, touch and queries. The flash lives only as long as it shows, and
-- the fade moves in steps rather than every frame, so a piece's transparency
-- is written a handful of times instead of sixty.
local SWAP_MAX_PIECES = 16
local SWAP_FADE_STEPS = 5
-- Heard as it bursts under the new one, where it stood -- started
-- SWAP_SOUND_LEAD ahead of the burst, as a sound takes a moment to come out
-- of the speakers, and fetched ahead so the first is as quick -- in place of
-- the new one's own landing (dropOptions)
local SWAP_BREAK_SOUND = "DefenceSwapBreak"
local SWAP_SOUND_LEAD = 0.2
-- Louder than the catalog plays it. Flat for whoever placed the new one, as
-- its landing would have been: defences go down from far off, where the
-- break where it stood would be faint, or out of earshot altogether.
local SWAP_BREAK_VOLUME = 2.2
-- Each break heard, however many ring at once -- a line laid over a line
-- breaks them one after another, faster than each rings out -- only never
-- two starting within this many seconds of each other
local SWAP_BREAK_GAP = 0.07

-- Broken by the wave: it falls apart into rubble (playCollapse). The zero
-- its last hit leaves it on seldom reaches a client
-- -- the server takes the part away straight after, the two go across
-- together, and only the part going is seen -- so it is read off what led up
-- to it instead: a hit within BROKEN_HIT_MEMORY seconds, or a zombie fixed on
-- it standing within BROKEN_REACH studs of its edge, which is what says so for
-- one broken by its very first hit (a bomber going off on it). One put down
-- on top of it within BROKEN_SWAP_WAIT still makes it a swap.
local BROKEN_HIT_MEMORY = 3
local BROKEN_REACH = 30
local BROKEN_SWAP_WAIT = 0.06

-- The tag that makes something a pickup. Templates carry it, and a placed
-- defence must not.
local PICKUP_TAG = "Defence"

-- Where the visuals go, so they are not loose children of workspace
local FOLDER_NAME = "PlacedDefences"

--[=[
	Where each defence's level models live under ReplicatedStorage.Assets.

	Neither half is derivable from the name: the folders are pluralised, and the
	archer tower's model is "ArcherModel" rather than "ArcherTowerModel". Same
	paths the level-swap controllers use.
]=]
local DEFENCE_ASSETS = {
	Fence = { folder = "Fences", model = "FenceModel" },
	Trap = { folder = "Traps", model = "TrapModel" },
	ArcherTower = { folder = "ArcherTowers", model = "ArcherModel" },
	Canon = { folder = "Canons", model = "CanonModel" },
	Mortar = { folder = "Mortars", model = "MortarModel" },
	MachineGun = { folder = "MachineGuns", model = "MachineGunModel" },

	-- No level folder: the tesla tower is bought rather than upgraded, so its
	-- model sits straight in the folder with no level between
	TeslaTower = { folder = "TeslaTowers", model = "TeslaTowerModel", levelled = false },
}

local PlacedDefenceController = {}

-- [serverPart] = the visual model standing on it. The part is what the server
-- owns and what everything else is keyed by; this is how anything that needs
-- the appearance -- a canon's muzzle, say -- gets from one to the other.
local models = {}

-- [serverPart] = os.clock() its model began dropping in, while it is placed
local dropStarted = {}

-- [serverPart] = true while its model waits off the map for the throw that is
-- bringing it in (playThrow) to drop it
local dropPending = {}

-- [serverPart] = the options its drop in plays with (playPlacement), for as
-- long as it is placed: told to land quietly once it turns out to be swapping
-- out the one under it, whose break is heard instead
local dropOptions = setmetatable({}, { __mode = "k" })

-- Turns a turret on its way down (SetPlacingPose)
local placingPose = nil

-- [serverPart] = true for the ones this client has just asked to sell. The
-- server marks a sold part too, but this player's own sale bursts on their own
-- word, not on the mark making it across before the part is gone.
local soldHere = setmetatable({}, { __mode = "k" })

-- [serverPart] = true for the ones this client has just asked to lift back
-- into their hands (LiftDefenceController): gone without coming down, however
-- recently the wave was at them
local liftedHere = setmetatable({}, { __mode = "k" })

-- [serverPart] = os.clock() it last lost health, while it is placed (broken)
local hitAt = {}

--[=[
	The visual model built for a placed defence's part, if it has one yet.

	Nil is normal rather than an error: the part is tagged before this has
	built anything for it, and a defence whose asset is missing never gets one.
]=]
function PlacedDefenceController:GetModel(part: BasePart): Model?
	return models[part]
end

local function getFolder(): Folder
	local folder = workspace:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = workspace
	end
	return folder
end

--[=[
	The template for a defence at a level, or nil with a reason.

	FindFirstChild rather than WaitForChild: this runs from a tag callback, and
	blocking there would hold up every other defence behind a missing asset.
]=]
local function findTemplate(name: string, level: number): (Model?, string?)
	local asset = DEFENCE_ASSETS[name]
	if not asset then
		-- A placed totem. Its model is the totem tool itself, regrouped into a
		-- Model -- the same thing the placement preview was built from, so what
		-- stands on the grid matches what was aimed.
		local assetsFolder = ReplicatedStorage:FindFirstChild("Assets")
		local totems = assetsFolder and assetsFolder:FindFirstChild("Totems")
		local totem = totems and totems:FindFirstChild(name)

		if totem and totem:IsA("Tool") then
			return shared("toolToModel")(totem)
		end

		return nil, ("'%s' is not a defence with models"):format(name)
	end

	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild(asset.folder)
	if not folder then
		return nil, ("no Assets.%s folder"):format(asset.folder)
	end

	-- A defence with levels keeps a folder per level; one without has its model
	-- directly in the folder
	local holder = folder
	if asset.levelled ~= false then
		holder = folder:FindFirstChild(tostring(level))
		if not holder then
			return nil, ("no Assets.%s.%d"):format(asset.folder, level)
		end
	end

	local template = holder:FindFirstChild(asset.model)
	if not template then
		return nil, ("no Assets.%s.%s%s"):format(
			asset.folder,
			if asset.levelled ~= false then tostring(level) .. "." else "",
			asset.model
		)
	end

	return template
end

--[=[
	Sits `model` exactly where `part` stands.

	The part is the volume the defence occupies -- the server built it from the
	model's own bounding box -- so the model is placed by matching its bounding
	box to the part rather than by its pivot, which can sit anywhere.
]=]
local function alignToPart(model: Model, part: BasePart)
	-- The same correction the barracks display applies, so an asset built down
	-- the wrong axis is fixed by one attribute rather than once per context
	local correction = modelYawCorrection(model)

	local boundingCFrame = model:GetBoundingBox()
	local relative = model:GetPivot():Inverse() * boundingCFrame

	model:PivotTo(part.CFrame * correction * relative:Inverse())
end

--[=[
	Strips a template down to scenery.

	The server's part owns collision and is what a raycast finds, so this must
	not compete: a solid clone would let a defence be clicked instead of the
	part behind it, and an unanchored one would fall.

	The Defence tag has to go as well, and before this is parented anywhere.
	Clone copies tags, so a placed model still reads as a pickup -- pickupDefence
	watches that tag and puts a prompt on whatever carries it, which would make a
	defence you just paid to place free to pick straight back up.
]=]
-- The placed defence of `name`, other than `old`, standing within `reach` of
-- `position` (across the ground) -- the one that replaced it -- if any. Walks the
-- models table (every placed part this client has drawn) rather than asking
-- CollectionService, which hands back a fresh table on every call.
local function replacedBy(old: BasePart, name: string, position: Vector3, reach: number): BasePart?
	for other in models do
		if other ~= old and other.Parent and other:GetAttribute("Defence") == name then
			local offset = other.Position - position
			if Vector3.new(offset.X, 0, offset.Z).Magnitude <= reach then
				return other
			end
		end
	end
	return nil
end

-- Whether a zombie was at `part` as it went: fixed on it -- the server tells
-- every client which defence each one is after -- and standing within
-- BROKEN_REACH of its edge
local function attackedNow(part: BasePart): boolean
	local system = shared("NPCController"):GetSystem()
	local entities = system and system.entities
	if not entities then
		return false
	end

	local centre = part.Position
	local reach = math.max(part.Size.X, part.Size.Z) * 0.5 + BROKEN_REACH
	for _, entity in entities do
		local position = entity.attackTarget == part and (entity.position or entity.targetPosition)
		if position then
			local offset = position - centre
			if Vector3.new(offset.X, 0, offset.Z).Magnitude <= reach then
				return true
			end
		end
	end
	return false
end

--[=[
	Whether `part` went because the wave broke it (see BROKEN_HIT_MEMORY): it
	had hitpoints to lose -- a trap is placed at none on purpose, and is spent
	by going off -- was not sold, and was seen at zero, hit just now, or had a
	zombie at it.
]=]
local function broken(part: BasePart): boolean
	local maxHitpoints = part:GetAttribute("MaxHitpoints")
	if type(maxHitpoints) ~= "number" or maxHitpoints <= 0 or part:GetAttribute("Sold") then
		return false
	end

	-- Said outright by the server, which marks a broken one before it takes it
	-- away (BarracksService:_updateDefences)
	if part:GetAttribute("Broken") then
		return true
	end

	local hitpoints = part:GetAttribute("Hitpoints")
	if type(hitpoints) == "number" and hitpoints <= 0 then
		return true
	end

	local at = hitAt[part]
	if at and os.clock() - at <= BROKEN_HIT_MEMORY then
		return true
	end

	return attackedNow(part)
end

-- Whether `part` was put down just now: one only now standing in for another,
-- rather than a neighbour of its kind that has stood alongside all along
local function freshlyPlaced(part: BasePart): boolean
	local placedAt = part:GetAttribute("PlacedAt")
	return type(placedAt) == "number" and workspace:GetServerTimeNow() - placedAt < FRESH_PLACEMENT
end

-- A sale (DefenceSell, in SoundCatalog), SELL_VOLUME times as loud as the
-- catalog plays it: flat for whoever sold it -- `own` -- as a defence is sold
-- from as far off as its prompt reaches, where it would be faint; heard where
-- it stood by anyone else. Not a swap: that breaks with a sound of its own
-- (SWAP_BREAK_SOUND).
local SELL_VOLUME = 2.2
-- A sale's sound started on the hold and let go of: faded out this quickly
local SELL_CANCEL_FADE = 0.06
-- [serverPart] = true while this player's sale of it is sounding, started as
-- they began holding its Sell prompt (SellSoundBegin)
local sellSounds = setmetatable({}, { __mode = "k" })

--[=[
	This player's own sales, flat: one Sound, made and fetched ahead and played
	again for every sale, as the equip sounds are -- a new copy each time
	(SoundController) was a quarter of a second loading before it was heard.
	Others' sales go through SoundController, where they stood.
]=]
local ownSellSound: Sound? = nil
local ownSellVolume = 0
local ownSellFade: Tween? = nil

local function getOwnSellSound(): Sound?
	if ownSellSound then
		return ownSellSound
	end
	local entry = shared("SoundCatalog").DefenceSell
	if not entry then
		return nil
	end
	local variant = entry.Variants[1]
	local sound = Instance.new("Sound")
	sound.Name = "DefenceSell"
	sound.SoundId = variant.Id
	ownSellVolume = variant.Volume * SELL_VOLUME
	sound.Volume = ownSellVolume
	sound.SoundGroup = shared("SoundController"):GetGroup(entry.Category)
	sound.Parent = game:GetService("SoundService")
	ownSellSound = sound
	return sound
end

local function playOwnSellSound()
	local sound = getOwnSellSound()
	if not sound then
		return
	end
	if ownSellFade then
		ownSellFade:Cancel()
		ownSellFade = nil
	end
	sound.Volume = ownSellVolume
	sound.TimePosition = 0
	sound:Play()
end

local function playSoldSound(model: Model, own: boolean)
	if own then
		playOwnSellSound()
		return
	end
	shared("SoundController"):Play("DefenceSell", model, { gap = 0.1, max = 2, volume = SELL_VOLUME })
end

-- The old model swapped out: flashed white, then burst into its pieces (see
-- SWAP_TIME), then gone
local function playSwapOut(model: Model)
	local random = Random.new()

	local middle = model:GetBoundingBox().Position

	-- One walk over the model: every piece loose (joints would drag the rest
	-- along with whichever piece moved) and every visible part found
	local all = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("JointInstance") or descendant:IsA("WeldConstraint") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") and descendant.Transparency < 1 then
			table.insert(all, descendant)
		end
	end

	-- Only the biggest pieces fly, lifted out into a debris model; the old
	-- model and everything else in it go at once
	table.sort(all, function(a, b)
		return a.Size.X * a.Size.Y * a.Size.Z > b.Size.X * b.Size.Y * b.Size.Z
	end)
	local debris = Instance.new("Model")
	debris.Name = "SwapDebris"
	for index = 1, math.min(SWAP_MAX_PIECES, #all) do
		local part = all[index]
		part.CastShadow = false
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Parent = debris
	end
	for index = SWAP_MAX_PIECES + 1, #all do
		all[index] = nil
	end
	debris.Parent = workspace
	model:Destroy()

	-- The flash, on the pieces as a whole for the moment they are hit
	local flash = Instance.new("Highlight")
	flash.FillColor = SWAP_FLASH_COLOR
	flash.OutlineColor = SWAP_FLASH_COLOR
	flash.FillTransparency = 0
	flash.OutlineTransparency = 0
	flash.DepthMode = Enum.HighlightDepthMode.Occluded
	flash.Parent = debris

	local pieces = {}
	for _, descendant in all do
		do
			-- Out from the middle across the ground, any way when it is the middle
			local away = descendant.Position - middle
			away = Vector3.new(away.X, 0, away.Z)
			if away.Magnitude < 0.05 then
				local angle = random:NextNumber(0, math.pi * 2)
				away = Vector3.new(math.cos(angle), 0, math.sin(angle))
			end
			table.insert(pieces, {
				part = descendant,
				start = descendant.CFrame,
				transparency = descendant.Transparency,
				velocity = away.Unit * random:NextNumber(SWAP_OUT_SPEED[1], SWAP_OUT_SPEED[2])
					+ Vector3.new(0, random:NextNumber(SWAP_UP_SPEED[1], SWAP_UP_SPEED[2]), 0),
				axis = random:NextUnitVector(),
				spin = random:NextNumber(SWAP_SPIN[1], SWAP_SPIN[2]),
			})
		end
	end

	local partsList, cframes = {}, {}
	local fadeStep = 0
	local began = os.clock()
	local connection
	connection = RunService.Heartbeat:Connect(Profiler.wrap("Defence.Placed", function()
		local t = os.clock() - began
		if t >= SWAP_TIME or not debris.Parent then
			connection:Disconnect()
			debris:Destroy()
			return
		end

		-- Flung, falling and turning over: p0 + v·t + ½·g·t²
		local drop = Vector3.new(0, -0.5 * SWAP_GRAVITY * t * t, 0)
		local count = 0
		for _, piece in pieces do
			count += 1
			partsList[count] = piece.part
			cframes[count] = CFrame.new(piece.start.Position + piece.velocity * t + drop)
				* CFrame.fromAxisAngle(piece.axis, piece.spin * t)
				* piece.start.Rotation
		end
		workspace:BulkMoveTo(partsList, cframes, Enum.BulkMoveMode.FireCFrameChanged)

		-- The flash gone in an instant, and the Highlight with it -- even
		-- fully clear, one still costs a render pass every frame it exists
		if flash then
			if t >= SWAP_FLASH_TIME then
				flash:Destroy()
				flash = nil
			else
				local shown = t / SWAP_FLASH_TIME
				flash.FillTransparency = shown
				flash.OutlineTransparency = shown
			end
		end

		-- The pieces fading out as they fall

		-- In steps, so each piece is written only when the step changes
		local fade = math.clamp((t / SWAP_TIME - SWAP_FADE_FROM) / (1 - SWAP_FADE_FROM), 0, 1)
		local step = math.floor(fade * SWAP_FADE_STEPS)
		if step ~= fadeStep then
			fadeStep = step
			local amount = step / SWAP_FADE_STEPS
			for _, piece in pieces do
				piece.part.Transparency = piece.transparency + (1 - piece.transparency) * amount
			end
		end
	end))
end

local function makeScenery(model: Model)
	if CollectionService:HasTag(model, PICKUP_TAG) then
		CollectionService:RemoveTag(model, PICKUP_TAG)
	end

	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
		elseif descendant:IsA("ProximityPrompt") then
			-- A placed defence is not a pickup
			descendant:Destroy()
		end

		if CollectionService:HasTag(descendant, PICKUP_TAG) then
			CollectionService:RemoveTag(descendant, PICKUP_TAG)
		end
	end
end

--[=[
	Puts a health bar over a placed defence (defenceHealthBar), keeps it filled,
	and brings it up whenever the defence is hit. Returns a function that takes
	it away again, or nil for a defence with no hitpoints to show.

	Parented to the server's part rather than to the visual model: the part is
	what carries the attributes and what exists on every client whether or not
	the model asset resolved, so the bar cannot end up orphaned from the thing it
	is measuring.
]=]
local function attachHealthbar(part: BasePart): (() -> ())?
	-- Nothing to show for a defence that cannot be broken. A trap is placed at
	-- zero hitpoints on purpose -- it is spent by going off -- so a bar over it
	-- would sit permanently empty and say something untrue.
	if part:GetAttribute("MaxHitpoints") == 0 then
		return nil
	end

	local bar = defenceHealthBar.new(part)

	-- What the bar divides by. MaxHitpoints is written at placement, but a part
	-- placed before that attribute existed does not carry one -- and rather than
	-- show nothing, the first reading is latched as the maximum. That is right
	-- for anything seen being placed, and the worst case for a defence already
	-- damaged when it was first seen is a bar that starts full.
	local maxHitpoints = part:GetAttribute("MaxHitpoints")
	if type(maxHitpoints) ~= "number" or maxHitpoints <= 0 then
		maxHitpoints = nil
	end

	-- What it was last seen at, so a drop can be told from the first reading.
	-- Nil until the first, which is what stops every defence in the world
	-- flashing its bar the moment it is built.
	local lastHitpoints = nil

	local stopObserving = Observers.observeAttribute(part, "Hitpoints", function(value)
		local hitpoints = if type(value) == "number" then value else 0

		if not maxHitpoints then
			maxHitpoints = math.max(hitpoints, 1)
			warn(("PlacedDefenceController: '%s' has no MaxHitpoints -- reading its bar "
				.. "as full at %d"):format(part.Name, hitpoints))
		end

		-- The first reading set outright, every one after eased to
		bar.set(math.clamp(hitpoints / maxHitpoints, 0, 1), lastHitpoints == nil)

		-- Only on the way down. An upgrade or a repair raising this should not
		-- put a damage bar on screen.
		if lastHitpoints and hitpoints < lastHitpoints then
			-- Seen, not heard: its hit sound was taken out for good. Broken, it
			-- is the collapse that is heard (playCollapse).
			bar.flash()
		end
		lastHitpoints = hitpoints

		-- observeAttribute spawns whatever this returns when the value next
		-- changes, so it has to be a function rather than nil
		return function() end
	end)

	return function()
		stopObserving()
		bar.destroy()
	end
end

--[=[
	The asset a placed defence is built from: the model for that defence at that
	level, untouched. What a lifted defence is carried as, so it looks exactly
	like the one picked up at the barracks. Nil and a reason when there is none.
]=]
-- This client is selling `part`: its model bursts apart when it goes. False
-- takes the mark back, for a sale the server refused.
function PlacedDefenceController:MarkSold(part: BasePart, sold: boolean?)
	soldHere[part] = if sold == false then nil else true
	if sold == false then
		self:SellSoundCancel(part)
	end
end

--[=[
	The sale's sound, started the moment this player starts holding `part`'s
	Sell prompt rather than once the hold, the server's word and the part going
	have all come and gone -- half a second on -- so it is heard as they sell.
	Only once: it is not played again as the part goes. Cut off quickly should
	they let go before it sells (SellSoundCancel).
]=]
function PlacedDefenceController:SellSoundBegin(part: BasePart)
	if sellSounds[part] then
		return
	end
	sellSounds[part] = true
	playOwnSellSound()
end

-- The hold on `part`'s Sell prompt let go of without selling it: its sound
-- out over SELL_CANCEL_FADE. Nothing once it is sold.
function PlacedDefenceController:SellSoundCancel(part: BasePart)
	if soldHere[part] or not sellSounds[part] then
		return
	end
	sellSounds[part] = nil
	local sound = ownSellSound
	if sound and sound.Playing then
		ownSellFade = TweenService:Create(sound, TweenInfo.new(SELL_CANCEL_FADE), { Volume = 0 })
		ownSellFade:Play()
	end
end

-- This client is lifting `part` back into their hands: it goes without coming
-- down, however recently the wave was at it. False takes the mark back, for a
-- lift the server refused.
function PlacedDefenceController:MarkLifted(part: BasePart, lifted: boolean?)
	liftedHere[part] = if lifted == false then nil else true
end

--[=[
	What lays a turret's parts out as it drops in, given its part and model --
	a pose for playPlacement, or nil for a defence with nothing to turn.
	Handed in by Projectile, which knows the rigs and who is about to be shot
	but cannot be required from here: it requires this.
]=]
function PlacedDefenceController:SetPlacingPose(pose: ((part: BasePart, model: Model) -> ((CFrame, number) -> ())?)?)
	placingPose = pose
end

function PlacedDefenceController:GetTemplate(name: string, level: number): (Model?, string?)
	return findTemplate(name, level)
end

function PlacedDefenceController:onInit() end

function PlacedDefenceController:onStart()
	playCollapse.preload()
	task.spawn(function()
		-- This player's own sale's Sound, made now and loaded
		local sellSound = getOwnSellSound()
		if sellSound then
			game:GetService("ContentProvider"):PreloadAsync({ sellSound })
		end
		-- The break, by its upload (preloadAudio: not from its id alone)
		local entry = shared("SoundCatalog")[SWAP_BREAK_SOUND]
		local ids = {}
		for _, variant in if entry then entry.Variants else {} do
			table.insert(ids, variant.Id)
		end
		shared("preloadAudio")(ids)
	end)

	Observers.observeTag(PLACED_TAG, function(part)
		if not part:IsA("BasePart") then
			return function() end
		end

		local name = part:GetAttribute("Defence")
		local level = part:GetAttribute("Level")

		if type(name) ~= "string" or type(level) ~= "number" then
			warn(("PlacedDefenceController: '%s' has no Defence/Level attributes"):format(part.Name))
			return function() end
		end

		local template, reason = findTemplate(name, level)
		if not template then
			warn(("PlacedDefenceController: %s"):format(reason))
			return function() end
		end

		local model = template:Clone()
		makeScenery(model)
		alignToPart(model, part)

		models[part] = model

		-- When it last lost health, to tell one broken by the wave from one
		-- taken away (broken)
		local lastHitpoints = part:GetAttribute("Hitpoints")
		local hitWatch = part:GetAttributeChangedSignal("Hitpoints"):Connect(function()
			local hitpoints = part:GetAttribute("Hitpoints")
			if type(hitpoints) == "number" and type(lastHitpoints) == "number" and hitpoints < lastHitpoints then
				hitAt[part] = os.clock()
			end
			lastHitpoints = hitpoints
		end)

		-- The tesla tower's hum, from where the placed part stands: only a placed
		-- one has the tag, never one carried or previewed. From the spot rather
		-- than the part, which can go in the same moment it is sold, so it still
		-- dies away (SoundFades) -- the moment it is sold, and with the part
		-- however else it goes.
		local stopHum = nil
		local soldWatch = nil
		if name == TESLA_TOWER then
			stopHum = shared("SoundController"):Loop("TeslaHum", part.Position, { volume = TESLA_HUM_VOLUME })
			soldWatch = part:GetAttributeChangedSignal("Sold"):Connect(function()
				if part:GetAttribute("Sold") then
					stopHum()
				end
			end)
		end

		-- Dropped in with a slam if it was only just put down -- by the throw
		-- bringing it in, if its placer threw it here (playThrow), from where
		-- that leaves it; kept off the map until then. Anything that was
		-- standing before this client saw it simply appears.
		local placedAt = part:GetAttribute("PlacedAt")
		if type(placedAt) == "number" and workspace:GetServerTimeNow() - placedAt < FRESH_PLACEMENT then
			local own = part:GetAttribute("Owner") == Players.LocalPlayer.UserId
			local options = {
				totem = TotemConfig[name] ~= nil,
				shake = own,
				own = own,
			}
			dropOptions[part] = options
			local function drop(height: number?)
				-- Once, and only while it is still placed
				if not dropPending[part] then
					return
				end
				dropPending[part] = nil
				model.Parent = getFolder()
				dropStarted[part] = os.clock()
				options.height = height
				-- A turret turns onto its first zombie on the way down, so it
				-- lands aimed (Projectile)
				if placingPose then
					local ok, pose = pcall(placingPose, part, model)
					options.pose = if ok then pose else nil
				end
				playPlacement.play(model, options)
			end

			dropPending[part] = true
			if not playThrow.landing(part, model, drop) then
				drop(nil)
			end
		else
			model.Parent = getFolder()
		end

		return function()
			hitWatch:Disconnect()
			if stopHum then
				soldWatch:Disconnect()
				stopHum()
			end
			-- How it went, read before anything about it is let go of. Lifted
			-- by this player, it was not broken, whatever was at it.
			local wasBroken = not liftedHere[part] and broken(part)
			liftedHere[part] = nil
			hitAt[part] = nil
			models[part] = nil
			dropStarted[part] = nil
			dropOptions[part] = nil

			-- Gone before its throw brought it in: it was never shown
			if dropPending[part] then
				dropPending[part] = nil
				model:Destroy()
				return
			end

			-- Moved from the barracks' defence map (the server marks it): it comes
			-- down again where it was sent, a new part dropping in there, so this
			-- one simply goes -- no sale's burst, no collapse, and no swap for a
			-- move of a cell or two
			if part:GetAttribute("Moved") then
				soldHere[part] = nil
				sellSounds[part] = nil
				model:Destroy()
				return
			end

			-- Sold by this player: no new one is coming, so straight away
			if soldHere[part] then
				soldHere[part] = nil
				-- Heard already, from the start of the hold that sold it
				if not sellSounds[part] then
					playSoldSound(model, true)
				end
				sellSounds[part] = nil
				playSwapOut(model)
				return
			end

			-- Swapped for a new one of its kind, broken by the wave, or simply
			-- gone (see SWAP_WAIT and BROKEN_SWAP_WAIT)
			local position = part.Position
			local reach = math.max(part.Size.X, part.Size.Z) * 0.5
			-- Broken: its break heard the moment it is gone, not after the wait
			-- for a swap and the collapse's blow (playCollapse) -- unless it
			-- was still dropping in, which goes without one, as it always did
			local heard = wasBroken
				and model.Parent ~= nil
				and not model:GetAttribute(PLACING_ATTRIBUTE)
				and playCollapse.sound(part)
			task.spawn(function()
				local deadline = os.clock() + (if wasBroken then BROKEN_SWAP_WAIT else SWAP_WAIT)
				repeat
					local replacement = replacedBy(part, name, position, reach)
					-- Broken, only one just put down on it makes it a swap, not
					-- a neighbour of its kind standing alongside
					if replacement and (not wasBroken or freshlyPlaced(replacement)) then
						-- Its landing is this one breaking, not a slam of its own
						local landing = dropOptions[replacement]
						if landing then
							landing.quiet = true
						end
						-- Not until the new one comes down on top of it --
						-- once it has been thrown there, if it is being -- its
						-- break heard SWAP_SOUND_LEAD ahead of that
						local thrownBy = os.clock() + SWAP_THROW_WAIT
						while dropPending[replacement] and os.clock() < thrownBy do
							task.wait()
						end
						local started = dropStarted[replacement]
						local function waitUntil(at: number)
							local wait = at - os.clock()
							if wait > 0 then
								task.wait(wait)
							end
						end
						if started then
							waitUntil(started + SWAP_HIT_DELAY - SWAP_SOUND_LEAD)
						end
						if not model.Parent then
							return
						end
						-- Not again for one broken a moment ago and heard then
						local own = landing ~= nil and landing.own
						if not heard then
							shared("SoundController"):Play(
								SWAP_BREAK_SOUND,
								if own then nil else model,
								{ gap = SWAP_BREAK_GAP, volume = SWAP_BREAK_VOLUME }
							)
						end
						if started then
							waitUntil(started + SWAP_HIT_DELAY)
						end
						if model.Parent then
							playSwapOut(model)
						end
						return
					end
					task.wait()
				until os.clock() >= deadline

				-- Broken by the wave: it comes down where it stood -- unless it
				-- was still dropping in, when it goes as it always did
				if wasBroken and model.Parent then
					if model:GetAttribute(PLACING_ATTRIBUTE) then
						model:Destroy()
					else
						playCollapse.play(model, part, heard)
					end
					return
				end

				-- Sold where it stood (the server marks it): burst apart the
				-- same way as one swapped out
				if part:GetAttribute("Sold") and model.Parent then
					playSoldSound(model, false)
					playSwapOut(model)
					return
				end
				model:Destroy()
			end)
		end
	end)

	-- Its own observer rather than part of the model above, so a defence whose
	-- model asset is missing still shows what it has left, and neither concern
	-- can swallow the other's cleanup on an early return.
	Observers.observeTag(PLACED_TAG, function(part)
		if not part:IsA("BasePart") then
			return function() end
		end

		return attachHealthbar(part) or function() end
	end)
end

return PlacedDefenceController
