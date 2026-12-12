--!nonstrict

local toPlayer = shared("toPlayer")
-- The Cutscene place's analytics: defences upgraded on the grid
local Funnels = shared("Funnels")
local Profiler = shared("Profiler")
local Signal = shared("Signal")
local increaseArcherTower = shared("increaseArcherTower")
local increaseCanon = shared("increaseCanon")
local increaseFence = shared("increaseFence")
local increaseTrap = shared("increaseTrap")
local increaseMortar = shared("increaseMortar")
local increaseMachineGun = shared("increaseMachineGun")

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Net = shared("Net")
local DollarsService = shared("DollarsService")
local Trap = shared("Trap")
local Turret = shared("Turret")
local NPCService = shared("NPCService")
local ClassService = shared("ClassService")

local PlacementGrid = shared("PlacementGrid")
local BarrackConfig = shared("BarrackConfig")
local growBarracksGround = shared("growBarracksGround")
-- The Lobby's barracks boosts: bought there for each kind of defence, they
-- count here on every one placed (BOOST_ATTRIBUTE)
local Data = shared("Data")
local BarracksBoostConfig = shared("BarracksBoostConfig")

-- The barracks model levelling up, on every client (BarracksController)
local increaseBarrackModel = Net.Server("BarracksIncrease"):Event("IncreaseBarrackModel")
-- A tycoon button revealed at runtime (TycoonController); same namespace
-- TycoonService opens
local replicateUnlock = Net.Server("Tycoon"):Event("UnlockButton")

-- Tagging a button model with this is what makes TycoonController build it
local BUTTON_TAG = "TycoonButton"

-- The barracks' own marker in workspace.Buttons: their panel stands on it
local BARRACKS_BUTTON = "UpgradeBarracks"

-- How many lines the defence grid has along the way the barracks grow it, on
-- workspace for the barracks' panel to read (upgradeBenefits)
local GRID_LINES_ATTRIBUTE = "GridLines"

--[=[
	The order defences are unlocked in, from BarrackConfig.Unlocks: [1] is the
	fence, [2] the trap, and so on. The barracks' level has nothing to do with
	it any more.
]=]
local UNLOCK_ORDER: { string } = {}
local UNLOCK_INDEX: { [string]: number } = {}
for index, entry in BarrackConfig.Unlocks do
	UNLOCK_ORDER[index] = entry.unclock
	UNLOCK_INDEX[entry.unclock] = index
end

local ns = Net.Server("Defence")
local pickupDefence = ns:Rpc("PickupDefence")
local dropDefence = ns:Rpc("DropDefence")
local placeDefence = ns:Rpc("PlaceDefence")
local liftDefence = ns:Rpc("LiftDefence")
local sellDefence = ns:Rpc("SellDefence")
-- From the barracks' defence map (BarracksViewController): a placed defence a
-- level up where it stands, or taken off the grid -- by whoever is at the
-- barracks, wherever on the grid the defence is
local upgradePlacedDefence = ns:Rpc("UpgradePlacedDefence")
local removePlacedDefence = ns:Rpc("RemovePlacedDefence")
-- ...and new ones bought and put down on it, a row at a time, or one moved to
-- other cells (the user, 11-20)
local placeFromMap = ns:Rpc("PlaceFromMap")
local movePlacedDefence = ns:Rpc("MovePlacedDefence")

-- The most put down in one row from the map: as many as the world lays in one
-- drag (placementPreview's LINE_MAX)
local MAP_ROW_MAX = 16

-- How close a player has to stand to lift a placed defence back up, in studs,
-- measured to the defence's nearest face. The prompt is what normally decides
-- this; the server checks too, so a client cannot lift one across the map.
-- The prompt's reach, plus a little for the player moving while the request
-- is on its way.
local LIFT_RANGE = shared("PromptConfig").MaxDistance + 3

-- A pickup only counts within this far of the model, so a client cannot claim
-- one from across the map
local PICKUP_RANGE = 40

-- Where the server's placed-defence parts live. The client parents its visual
-- clones into a folder of the same name, so a placement is one thing in the
-- explorer rather than two.
local PLACED_FOLDER_NAME = "PlacedDefences"

-- On the placed parts, so anything that needs to find defences in the world --
-- the NPCs, most obviously -- can ask for them by tag
local PLACED_TAG = "PlacedDefence"

-- Invisible: the defence's own model, drawn over it on each client, is all
-- that shows (the user, 12-04: "make it 1"; it was a faint 0.9 box)
local PLACED_TRANSPARENCY = 1

-- On a placed part broken by the wave, and how long it stays after, so every
-- client knows it was broken before it goes (_updateDefences)
local BROKEN_ATTRIBUTE = "Broken"
local BROKEN_RELEASE_DELAY = 0.2
-- On a placed part taken away without a sale or a break -- moved on the map,
-- or cleared for the tutorial after the cutscene: every client lets its
-- model go as it is (PlacedDefenceController)
local MOVED_ATTRIBUTE = "Moved"

--[=[
	The Lobby's barracks boosts (BarracksBoostConfig; the user, 12-06): a
	defence of a kind the config lists gets, in this round, the highest
	boost any player in the server has bought for that kind ("for multiplier
	take the biggest boost between of all players in the server for that
	specific defence") -- its damage and its health up by the config's share
	a level. Not the Tesla Tower, a totem or a Robux defence.

	On the workspace, for every client's panels (barracksBoost):
	BOOST_ATTRIBUTE .. id the level the kind gets now, 0 for none, and
	BOOST_BY_ATTRIBUTE .. id the UserId of the player it comes from, 0 for
	nobody. On each placed part, BOOST_ATTRIBUTE the level it has.

	The records keep the stats as bought, unboosted: the boost goes onto the
	part as it is built (buildPlacedPart), and onto the ones standing
	whenever a kind's level changes -- a player joining or leaving
	(_refreshBoosts, _applyBoost).
]=]
local BOOST_ATTRIBUTE = "BarracksBoost"
local BOOST_BY_ATTRIBUTE = "BarracksBoostBy"

-- [kind] = the boost level the defences of that kind get now
local boostLevels: { [string]: number } = {}

-- The boost level a defence bought as `record` gets now: 0 for none
local function boostFor(record): number
	if record.totem or record.stock or not BarracksBoostConfig.get(record.name) then
		return 0
	end
	return boostLevels[record.name] or 0
end

-- `value` with what boost level `level` adds to `stat` ("damage",
-- "hitpoints"), to the hundredth
local function boosted(value: number?, stat: string, level: number): number
	local base = tonumber(value) or 0
	if level <= 0 or base == 0 then
		return base
	end
	return math.floor(base * BarracksBoostConfig.multiplier(stat, level) * 100 + 0.5) / 100
end

local ArcherTowerConfig = shared("ArcherTowerConfig")
local CanonConfig = shared("CanonConfig")
local FenceConfig = shared("FenceConfig")
local TrapConfig = shared("TrapConfig")
local MortarConfig = shared("MortarConfig")
local MachineGunConfig = shared("MachineGunConfig")
local TeslaTowerConfig = shared("TeslaTowerConfig")

-- Maps a defence to its config and to the field holding the level currently
-- unlocked for it. Picking one up costs that level's price.
--
-- Keyed by the bare name; the models in the world follow the project's
-- "<Thing>Model" convention (FenceModel, ArcherTowerModel), so the suffix is
-- stripped before looking up.
-- `key` repeats the table key so a resolved entry can name itself. What arrives
-- from a client is a model name -- "TrapModel", "ArcherModel" -- and the placed
-- part is labelled with the canonical name instead, so every client can find
-- the asset for it without repeating the alias rules.
local DEFENCE_CONFIGS = {
	Fence = { key = "Fence", config = FenceConfig, levelField = "_fenceLevel" },
	Trap = { key = "Trap", config = TrapConfig, levelField = "_trapLevel" },
	ArcherTower = { key = "ArcherTower", config = ArcherTowerConfig, levelField = "_archerTowerLevel" },
	Canon = { key = "Canon", config = CanonConfig, levelField = "_canonLevel" },
	Mortar = { key = "Mortar", config = MortarConfig, levelField = "_mortarLevel" },
	MachineGun = { key = "MachineGun", config = MachineGunConfig, levelField = "_machineGunLevel" },

	-- Bought with Robux, not unlocked. `stock` names the workspace attribute
	-- holding how many have been paid for and not yet placed; it takes the place
	-- of a barrack level, and its own level is pinned at 1 so the config lookups
	-- work unchanged.
	TeslaTower = {
		key = "TeslaTower",
		config = TeslaTowerConfig,
		levelField = "_teslaTowerLevel",
		stock = "TeslaTowers",
	},
}

--[=[
	The dollars dropping this carry pays out, or nil when dropping pays nothing:
	a Robux defence goes back to its stock instead, and a totem is free.

	A fresh pickup refunds what was paid. One lifted back off the grid sells for
	that times the share of health it has left, rounded down to the cent like
	every other payout.

	One function for both the payout and the DefenceSellValue attribute the Drop
	button shows, so the label can never promise a different amount.
]=]
local function sellValue(record): number?
	if not record or record.stock or record.totem then
		return nil
	end

	local value = record.price or 0
	if record.lifted then
		value = math.floor(value * (record.healthShare or 1) * 100) / 100
	end

	return if value > 0 then value else nil
end

local BarracksService = {
    -- Fired (player, name) when a player puts a defence down on the grid
    Placed = Signal.new(),
    -- Fired (player) when a player drops what they carry -- the Drop button,
    -- the mouse wheel, a tool taken out -- and it is sold back
    Dropped = Signal.new(),

    -- Which cells are already built on: [surfaceInstance] = { ["x,z"] = true }
    _occupiedCells = {},

    -- What each player is carrying and what they paid for it, so dropping can
    -- refund exactly that rather than re-deriving a price the levels may have
    -- moved on from.
    _carriedDefence = {},

    -- [defence key] = how many of it are still to be had for nothing (GiveFree)
    _free = {},

    -- A say over where defences may go, beyond the grid's own rules, or nil
    -- (SetPlacementGate)
    _placementGate = nil,

    -- [stock attribute] = { hitpoints | false, ... }: one entry per Robux
    -- defence put onto its stock, in the order they went on -- the health a
    -- damaged one went in with, false for a whole one. Taken last in, first
    -- out, so the one dropped most recently is the one picked up next, damage
    -- and all. Anything on the stock with no entry (counted before this kept
    -- track) is whole and sits underneath.
    _stockHealth = {},

    -- [part] = the placement record it belongs to, so a defence being removed
    -- can free its cells without walking every surface looking for it
    _placementByPart = {},

    -- [part] = the component running it, for placed defences that do something.
    -- A fence has no entry: it is a wall, and there is nothing to tick.
    _defences = {},

	-- [UserId] = { boosts = their saved BarracksBoost, order = how many came
	-- before them }: everyone here whose data is in (_refreshBoosts)
	_boostsOf = {},
	_boostJoins = 0,
	-- [kind] = the UserId whose boost the kind gets now
	_boostBy = {},

    _items = {},
    _barrackLevel = 0,

    _archerTower = {},
    _mortar = {},
    _fence = {},
    _trap = {},
    _canon = {},
	_machineGun = {},

    _archerTowerLevel = 0,
    _mortarLevel = 0,
    _fenceLevel = 0,
    _trapLevel = 0,
    _canonLevel = 0,
	_machineGunLevel = 0,

	-- Never upgraded, so it simply sits at its only level. What decides whether
	-- one can be taken is the stock count, not this.
	_teslaTowerLevel = 1,
}

function BarracksService:Initialize()
    -- .Init is the level-0 stat block, so it belongs in the stat field.
    -- The _...Level counters stay at 0 and are what the upgrade functions
    -- do arithmetic on.
    self._archerTower = ArcherTowerConfig.Init
    self._mortar = MortarConfig.Init
    self._fence = FenceConfig.Init
    self._trap = TrapConfig.Init
    self._canon = CanonConfig.Init
    self._machineGun = MachineGunConfig.Init
end

--[=[
	The ground the barracks stand at. The grid and the base's sand are grown,
	the Transition strip moved along with the sand's edge, and the zombies'
	pad cut back, by every level bought so far (growBarracksGround). The grid's
	lines are then published for the barracks' panel (GridLines). Call it
	before the level is written, so whatever reacts to the level finds the
	lines already there.
]=]
-- Every cell the barracks' first `level` levels give the grid, all told
local function cellsUpTo(level: number): number
	local cells = 0
	for at = 1, level do
		local tier = BarrackConfig.Capacity[at]
		cells += tier and tonumber(tier.cells) or 0
	end
	return cells
end

function BarracksService:_applyBarracksGround()
	workspace:SetAttribute(GRID_LINES_ATTRIBUTE, growBarracksGround(cellsUpTo(self._barrackLevel)))
end

--[=[
	The barracks' own upgrade, bought from their panel (the user, 11-16: "i
	want to be able to upgrade it independently of defences"). Each level gives
	the grid its `cells` more lines, taken off the zombies' ground, and builds
	the barracks model up a level (BarracksController). Answers the level
	bought, or false.
]=]
function BarracksService:UpgradeBarracks(_user)
	local nextLevel = self._barrackLevel + 1
	local tier = BarrackConfig.Capacity[nextLevel]
	if nextLevel > BarrackConfig.MaxLevel or not tier then
		return false
	end

	local price = tonumber(tier.price) or 0
	if price > 0 and not DollarsService:SpendDollars(price) then
		return false
	end

	self._barrackLevel = nextLevel
	self:_applyBarracksGround()
	workspace:SetAttribute("BarrackLevel", nextLevel)
	increaseBarrackModel:FireAll(nextLevel)
	return nextLevel
end

--[=[
	Tags every marker named `name` in workspace.Buttons as a tycoon button, at
	any depth -- an upgrade may have more than one, each with its own panel
	(the user, 12-03: two UpgradeBarracks, "they should both work"). A piece
	inside a marker that happens to share its name is not one. Hands back how
	many there are.
]=]
local function tagButtons(name: string): number
	local buttons = workspace:FindFirstChild("Buttons")
	if not buttons then
		return 0
	end
	local count = 0
	for _, descendant in buttons:GetDescendants() do
		local outer = descendant:FindFirstAncestor(name)
		if descendant.Name == name and not (outer and outer:IsDescendantOf(buttons)) then
			count += 1
			if not CollectionService:HasTag(descendant, BUTTON_TAG) then
				CollectionService:AddTag(descendant, BUTTON_TAG)
			end
		end
	end
	return count
end

-- Reveals the tycoon button for `defence` ("Trap" -> UpgradeTrap): the button
-- model sits in the world untagged until it may be bought
local function unlockButton(defence: string?)
	if not defence then
		return
	end

	local buttonName = "Upgrade" .. defence
	if tagButtons(buttonName) == 0 then
		warn("BarracksService: no button named " .. buttonName .. " in workspace.Buttons")
		return
	end
	replicateUnlock:FireAll(buttonName)
end

-- The level field each defence keeps
local function levelOf(self, defence: string): number
	local entry = DEFENCE_CONFIGS[defence]
	return entry and self[entry.levelField] or 0
end

--[=[
	Whether `defence` may be bought now: the first one always, any other only
	once the one before it in UNLOCK_ORDER is unlocked (at least level 1). The
	button only shows from then too; this is the server holding the same line.
]=]
function BarracksService:_previousUnlocked(defence: string): boolean
	local index = UNLOCK_INDEX[defence]
	if not index or index <= 1 then
		return true
	end
	return levelOf(self, UNLOCK_ORDER[index - 1]) >= 1
end

--[=[
	`defence` has just gone from level 0 to 1, so the next defence's button is
	revealed. The barracks stay as they are: they are bought on their own now
	(UpgradeBarracks).
]=]
function BarracksService:_defenceUnlocked(defence: string)
	local index = UNLOCK_INDEX[defence]
	if not index then
		return
	end

	unlockButton(UNLOCK_ORDER[index + 1])
end

-- One defence's tycoon upgrade, held to the unlock order, and reporting its
-- unlock to the barracks
local function upgradeDefence(self, defence: string, increase, ...)
	if not self:_previousUnlocked(defence) then
		return false
	end

	local result = increase(self, ...)
	if result == 1 then
		self:_defenceUnlocked(defence)
	end
	return result
end

function BarracksService:UpgradeFence(...)
    return upgradeDefence(self, "Fence", increaseFence, ...)
end
function BarracksService:UpgradeTrap(...)
    return upgradeDefence(self, "Trap", increaseTrap, ...)
end
function BarracksService:UpgradeArcherTower(...)
    return upgradeDefence(self, "ArcherTower", increaseArcherTower, ...)
end
function BarracksService:UpgradeCanon(...)
    return upgradeDefence(self, "Canon", increaseCanon, ...)
end
function BarracksService:UpgradeMortar(...)
    return upgradeDefence(self, "Mortar", increaseMortar, ...)
end
function BarracksService:UpgradeMachineGun(...)
    return upgradeDefence(self, "MachineGun", increaseMachineGun, ...)
end

function BarracksService:onInit()
    self:Initialize()
end

--[=[
	Config entry for a pickup model, matching the bare defence name, the
	"<Thing>Model" form the world models use, or an alias.

	Stripping the suffix is enough for most of them -- FenceModel is the Fence.
	The archer tower is the exception: its model is ArcherModel, so the stripped
	name is "Archer" and does not match the "ArcherTower" the config and the
	level field are keyed by.
]=]
local DEFENCE_ALIASES = {
	Archer = "ArcherTower",
}

local function getDefenceEntry(name: string)
	local entry = DEFENCE_CONFIGS[name]
	if entry then
		return entry
	end

	local bare = name:match("^(.*)Model$") or name
	return DEFENCE_CONFIGS[bare] or DEFENCE_CONFIGS[DEFENCE_ALIASES[bare]]
end

--[=[
	Whether `name` is a defence this player can pick up, and why not when it is
	not.

	Only the name is checked, because the pickup models live on the client -- the
	server has no instance to range-check against. Proximity is enforced by the
	prompt, which is a client concern by construction here.

	Resolved through getDefenceEntry rather than by pattern, so this agrees with
	the pricing that follows it: anything ending in "Model" used to pass here and
	then fail to price, which read as a pricing bug rather than an unknown name.
]=]
local function isValidPickup(name: unknown): (boolean, string?)
	if type(name) ~= "string" then
		return false, ("sent a %s, not a name"):format(typeof(name))
	end

	if not getDefenceEntry(name) then
		return false, ("'%s' is not a known defence"):format(name)
	end

	return true
end

-- The blaster's exclude tag (Constants.RAY_EXCLUDE_TAG). Its raycasts skip
-- anything carrying it, and everything inside it.
local RAY_EXCLUDE_TAG = "RayExclude"

local function getPlacedFolder(): Folder
	local folder = workspace:FindFirstChild(PLACED_FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = PLACED_FOLDER_NAME
		folder.Parent = workspace
	end

	-- Shots pass through defences to the zombies behind them. Tagged on the
	-- folder rather than on each defence: the blaster puts every tagged instance
	-- in its raycast's exclude list on every shot, and one folder covers every
	-- defence, however many are placed, in a single entry. The tag replicates,
	-- so the server's own shot check agrees. NPC obstacle checks do not use this
	-- tag, so zombies still see defences as in the way.
	if not CollectionService:HasTag(folder, RAY_EXCLUDE_TAG) then
		CollectionService:AddTag(folder, RAY_EXCLUDE_TAG)
	end

	return folder
end

--[=[
	Stands a part where a defence was placed, filling the volume the model
	occupies.

	The server never sees the defence models -- they exist only on the client --
	so this part is the whole of what it owns in the world: what collides, what
	a raycast finds, and what the NPCs can be pointed at. The client's clone is
	the appearance laid over it.
]=]
local function buildPlacedPart(record, cframe: CFrame, size: Vector3, owner: Player?): BasePart
	local part = Instance.new("Part")
	part.Name = record.name
	part.Size = size
	part.CFrame = cframe
	part.Anchored = true
	part.CanCollide = true
	-- Solid to everything but players, who walk through their own defences
	-- (see CollisionGroupsService)
	part.CollisionGroup = "PlacedDefences"
	part.Transparency = PLACED_TRANSPARENCY
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth

	part:SetAttribute("Defence", record.name)
	-- None for one the game put down itself (PlaceDefence): nobody's own
	part:SetAttribute("Owner", if owner then owner.UserId else nil)

	-- When it was put down, on the clock every client shares. A client seeing
	-- this part arrive plays the placement animation only if it is fresh --
	-- not for every defence already standing when it joined.
	part:SetAttribute("PlacedAt", workspace:GetServerTimeNow())

	-- Attributes replicate, so this is all a client needs to draw the range: no
	-- config lookup on the client, and no second copy of the level rules that
	-- could drift from these.
	part:SetAttribute("Level", record.level)
	part:SetAttribute("Range", record.range)
	-- Nearer than this it cannot shoot at all (a mortar's deadrange); 0 for
	-- everything that can
	part:SetAttribute("DeadRange", record.deadRange or 0)

	-- What it was bought for, so the Sell prompt can show what selling it pays:
	-- this times the share of health it has left (sellValue). None for a
	-- Robux defence, which goes back to its stock instead, or a totem.
	part:SetAttribute("SellPrice", if record.stock or record.totem then nil else record.price)

	-- The stat block, frozen at what was paid for. Attack is how many zombies it
	-- engages at once -- 0 none, 1 one at a time, 2 everything in range -- so a
	-- fence is Attack 0 and is only ever a wall with hitpoints.
	part:SetAttribute("Attack", record.attack)
	-- With the barracks boost its kind gets now on top (boostFor), taken up
	-- again on the ones standing whenever that changes (_applyBoost)
	local boost = boostFor(record)
	part:SetAttribute(BOOST_ATTRIBUTE, boost)
	part:SetAttribute("Damage", boosted(record.damage, "damage", boost))
	local maxHitpoints = boosted(record.hitpoints, "hitpoints", boost)
	-- What the wave has to chew through. Zombies take this down and nothing else
	-- -- _updateDefences is what actually removes the part once it reaches zero,
	-- because only this service knows which grid cells to give back.
	--
	-- Zero is a real setting, not a missing one: a trap has no hitpoints at any
	-- level because it is not something you break. It goes off and takes itself
	-- with it. Anything at zero is simply never damaged and never swept.
	-- A defence placed again after being lifted keeps the damage it had taken:
	-- lifting and putting back down must not be a free repair. Its maximum stays
	-- what was paid for, so its health bar still reads against the full amount.
	-- (No more than its boosted maximum: a boost gone while it was carried)
	part:SetAttribute(
		"Hitpoints",
		if record.currentHitpoints then math.min(record.currentHitpoints, maxHitpoints) else maxHitpoints
	)

	-- What it started with, so a health bar has something to divide by. Needed as
	-- its own attribute rather than read once at placement: a client joining
	-- mid-night finds a defence already half broken and has no other way to know
	-- how much of the bar that is.
	part:SetAttribute("MaxHitpoints", maxHitpoints)
	part:SetAttribute("FireRate", record.fireRate)
	part:SetAttribute("Blast", record.blast)

	-- Flattened onto the part: attributes hold plain values, so a chain arrives
	-- as four of them rather than a table
	local chain = record.chain
	part:SetAttribute("ChainBranches", chain and chain.branches or 0)
	part:SetAttribute("ChainDepth", chain and chain.depth or 1)
	part:SetAttribute("ChainFalloff", chain and chain.falloff or 1)
	part:SetAttribute("ChainRange", chain and chain.range or 0)

	CollectionService:AddTag(part, PLACED_TAG)
	part.Parent = getPlacedFolder()

	return part
end

--[=[
	The stat block for the named defence at the level currently unlocked, and
	that level.

	Returns nil and a reason rather than just nil, so the caller can say which of
	the two very different failures happened: a model that is not a defence at
	all, versus one that simply has not been unlocked yet. Level 0 means the
	barrack has not unlocked it, so there is no Capacity entry to read. The level
	is clamped to MaxLevel so a config that runs shorter than the level counter
	cannot index off the end.
]=]
function BarracksService:_getDefenceStats(name: string): ({ [string]: any }?, number?, { [string]: any }?, string?)
	local entry = getDefenceEntry(name)
	if not entry then
		return nil, nil, nil, "not a known defence"
	end

	local level = self[entry.levelField] or 0
	if level < 1 then
		return nil, nil, nil, "not unlocked yet (level 0)"
	end

	local capacity = entry.config.Capacity[math.min(level, entry.config.MaxLevel)]
	if not capacity then
		return nil, nil, nil, ("no Capacity entry for level %d"):format(level)
	end

	-- The entry comes back too, so the caller can reach the config-wide fields
	-- -- Attack, and the canonical key -- without resolving the name twice
	return capacity, level, entry
end


--[=[
	Gives a defence's cells back and removes it from the world.

	The one path out for a placed defence, whether it was spent -- a trap going
	off -- or removed some other way later. Frees the cells first, so nothing can
	observe a destroyed part still holding ground.
]=]
--[=[
	Sells a placed defence where it stands, the way lifting it and dropping it
	would: its price times the share of health it has left -- or, bought with
	Robux, back onto its stock. Then its cells are given back and its part goes.

	The part is marked Sold first, so every client can tell a sale from the
	defence simply being broken, and bursts it apart instead.
]=]
function BarracksService:SellPlacement(placement)
	local part = placement.part
	local record = placement.record
	if record.stock then
		local maxHitpoints = part:GetAttribute("MaxHitpoints") or 0
		local hitpoints = part:GetAttribute("Hitpoints") or 0
		self:AddStock(record.stock, if hitpoints < maxHitpoints then hitpoints else nil)
	elseif record.free then
		-- One of the free ones: to be had again, rather than paid out
		self:_setFree(record.name, self:GetFree(record.name) + 1)
	else
		local maxHitpoints = part:GetAttribute("MaxHitpoints") or 0
		local hitpoints = part:GetAttribute("Hitpoints") or 0
		local sold = table.clone(record)
		sold.lifted = true
		sold.healthShare = if maxHitpoints > 0 then math.clamp(hitpoints / maxHitpoints, 0, 1) else 1
		local payout = sellValue(sold)
		if payout then
			DollarsService:AddDollars(payout)
		end
	end
	part:SetAttribute("Sold", true)
	self:ReleasePlacement(part)
end

--[=[
	`count` more of `defence` (its key: "Fence") to be had for nothing. A pickup
	takes one of them while any are left, before any money -- and so does one
	put down from the defence map (PlaceFromMap); dropping it, or
	selling it back off the grid, puts it back rather than paying out. On the
	workspace as Free<key>, for the pickup prompts and the placement preview
	to price by (defencePrice). For the tutorial's fences.
]=]
function BarracksService:GiveFree(defence: string, count: number)
	self:_setFree(defence, self:GetFree(defence) + count)
end

-- How many of `defence` are still to be had for nothing (GiveFree)
function BarracksService:GetFree(defence: string): number
	return self._free[defence] or 0
end

--[=[
	A say over where defences go, beyond the grid's own rules: `gate` is asked
	(player, surface, cellX, cellZ) about every placement -- in the world,
	from the defence map (PlaceFromMap), or a placed one moved there
	(MovePlacement) -- the cell the footprint starts from, and one it says no
	to is refused. Nil for none, as it is outside the tutorial -- whose gate
	keeps the first fences to its line (TutorialService).
]=]
function BarracksService:SetPlacementGate(gate: ((Player, Instance, number, number) -> boolean)?)
	self._placementGate = gate
end

-- Whether cell (cellX, cellZ) of `surface` has something standing on it
function BarracksService:IsBuiltOn(surface: Instance, cellX: number, cellZ: number): boolean
	local cells = self._occupiedCells[surface]
	return cells ~= nil and cells[PlacementGrid.cellKey(cellX, cellZ)] ~= nil
end

function BarracksService:_setFree(defence: string, count: number)
	self._free[defence] = if count > 0 then count else nil
	workspace:SetAttribute("Free" .. defence, if count > 0 then count else nil)
end

--[=[
	Puts one Robux defence onto `stock` (a workspace attribute, TeslaTowers):
	bought, or dropped back. `hitpoints` is the health a damaged one goes on
	with; nil for a whole one. It goes on top -- see _stockHealth.
]=]
function BarracksService:AddStock(stock: string, hitpoints: number?)
	workspace:SetAttribute(stock, (workspace:GetAttribute(stock) or 0) + 1)

	local stored = self._stockHealth[stock]
	if not stored then
		stored = {}
		self._stockHealth[stock] = stored
	end
	table.insert(stored, if hitpoints then hitpoints else false)
end

--[=[
	The health of the one coming off the top of `stock`: the last one put on.
	Nil for a whole one, or one from underneath with no entry.
]=]
function BarracksService:_takeStockHealth(stock: string): number?
	local stored = self._stockHealth[stock]
	local hitpoints = if stored then table.remove(stored) else nil
	return if hitpoints then hitpoints else nil
end

--[=[
	A placed totem back into its owner's hand: the part goes (and its buffs with
	it), and a fresh copy of the totem's tool is made from Assets.Totems --
	the one placed was used up -- and equipped. Marked IsTotem the way
	TotemsService marks the ones it hands out, so carrying it to place it again
	works exactly as before.
]=]
function BarracksService:_liftTotem(player: Player, character: Model, placement): boolean
	local assets = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
	local totems = assets and assets:FindFirstChild("Totems")
	local template = totems and totems:FindFirstChild(placement.name)
	if not template then
		warn(("[Defence] no totem tool named '%s' in Assets.Totems to lift into"):format(placement.name))
		return false
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false
	end

	self:ReleasePlacement(placement.part)

	local tool = template:Clone()
	tool:SetAttribute("IsTotem", true)
	tool.Parent = player:FindFirstChildOfClass("Backpack") or character
	humanoid:EquipTool(tool)
	return true
end

function BarracksService:ReleasePlacement(part: BasePart): boolean
	local placement = self._placementByPart[part]
	if not placement then
		return false
	end

	local cells = self._occupiedCells[placement.surface]
	if cells then
		for _, cellKey in placement.cells do
			-- Only if it is still this placement's: a cell that somehow belongs
			-- to something else is not ours to clear
			if cells[cellKey] == placement then
				cells[cellKey] = nil
			end
		end
	end

	self._placementByPart[part] = nil
	self._defences[part] = nil

	part:Destroy()
	return true
end

--[=[
	Which component runs a given defence, by config.

	A fence has no behaviour -- it is a wall with hitpoints -- and the canon and
	mortar have none yet, so they simply stand there.
]=]
local DEFENCE_COMPONENTS = {
	[TrapConfig] = Trap,
	[ArcherTowerConfig] = Turret,
	[CanonConfig] = Turret,
	[MortarConfig] = Turret,
	[MachineGunConfig] = Turret,
	[TeslaTowerConfig] = Turret,
}

--[=[
	Starts whatever behaviour a freshly placed defence has.
]=]
function BarracksService:_trackDefence(part: BasePart)
	local name = part:GetAttribute("Defence")
	if type(name) ~= "string" then
		name = part.Name
	end

	local entry = getDefenceEntry(name)
	local component = entry and DEFENCE_COMPONENTS[entry.config]
	if not component then
		return
	end

	self._defences[part] = component.new(part, NPCService:GetSystem())
end

--[=[
	Ticks every placed defence, and clears out the ones that are finished.

	Finished means different things per kind: a trap is spent by going off, a
	tower only ever by its part being taken away. Either way it stops here.

	Collected into a list before removing, rather than released mid-iteration:
	ReleasePlacement writes to the same table this is walking.
]=]
function BarracksService:_updateDefences(dt: number)
	local finished = nil

	for part, defence in self._defences do
		if defence:Update(dt) then
			finished = finished or {}
			table.insert(finished, part)
		end
	end

	-- Broken by the wave. Walked over every placement rather than over the
	-- components above, because the thing most likely to be chewed through is a
	-- fence -- and a fence has no component at all, so it does not appear there.
	--
	-- Zombies only ever take the hitpoints down; taking the part away is this
	-- service's job, since it is the only thing that knows which grid cells the
	-- part is holding. Destroying it from the NPC side would leave the ground
	-- occupied by something that no longer exists.
	for part in self._placementByPart do
		-- Only things that had hitpoints to lose. A trap is placed at zero and
		-- stays there -- it is spent by going off, not by being broken -- so
		-- sweeping on zero alone would delete every trap on the Heartbeat after
		-- it was put down.
		local maxHitpoints = part:GetAttribute("MaxHitpoints") or 0

		-- Marked Broken, and taken away a moment later rather than there and
		-- then: so every client has heard it was broken before its part goes,
		-- and brings it down (playCollapse) rather than letting it vanish. Its
		-- last blow and its going could otherwise land on a client together, a
		-- defence broken in one blow looking like one simply removed. It does
		-- nothing more meanwhile -- a tower stops firing -- and it is only
		-- marked the once. (From the cutscene, 12-07.)
		if maxHitpoints > 0 and (part:GetAttribute("Hitpoints") or 0) <= 0 and not part:GetAttribute(BROKEN_ATTRIBUTE) then
			part:SetAttribute(BROKEN_ATTRIBUTE, true)
			self._defences[part] = nil
			task.delay(BROKEN_RELEASE_DELAY, function()
				self:ReleasePlacement(part)
			end)
		end
	end

	if not finished then
		return
	end

	for _, part in finished do
		-- Destroying the part takes the placing client's visual with it: that
		-- client watches this part leave the DataModel and removes its model.
		self:ReleasePlacement(part)
	end
end

--[=[
	One placed defence upgraded where it stands, from the barracks' defence
	map: straight to the highest level unlocked for its kind -- the most it
	can be (the user, 11-20: "upgrade a defence to the max general level for
	that defence") -- never past it (11-18: "for upgrade, i have to have it
	unlocked that level for that defence"), and never a totem or a Robux
	defence. The same as carrying one of that level there and putting it down
	over it (placeDefence), which sells the old one -- its price times the
	health it has left -- and pays the new one's price: so it costs the
	difference, and stands there whole again.

	`size` is that level's model as the client measured it: the part takes its
	height, so a taller model still stands on the ground; the footprint stays
	the defence's own. Answers the new part, or nil and why ("gone", "kind",
	"max", "locked", "money").
]=]
function BarracksService:UpgradePlacement(player: Player, part: BasePart, size: Vector3?): (BasePart?, string?)
	local placement = self._placementByPart[part]
	if not placement or not placement.record then
		return nil, "gone"
	end
	local record = placement.record
	if record.totem or record.stock then
		return nil, "kind"
	end
	local entry = getDefenceEntry(placement.name)
	if not entry then
		return nil, "kind"
	end

	if (record.level or 0) >= entry.config.MaxLevel then
		return nil, "max"
	end
	local nextLevel = math.min(self[entry.levelField] or 0, entry.config.MaxLevel)
	if nextLevel <= (record.level or 0) then
		return nil, "locked"
	end
	local capacity = entry.config.Capacity[nextLevel]
	if not capacity then
		return nil, "max"
	end

	-- Priced as picking one up is (pickupDefence), less what the one standing
	-- there sells for, as SellPlacement pays it
	local price = math.floor(capacity.price * ClassService:GetMultiplier(player, "DefencePrice") * 100 + 0.5) / 100
	local maxHitpoints = part:GetAttribute("MaxHitpoints") or 0
	local hitpoints = part:GetAttribute("Hitpoints") or 0
	local old = table.clone(record)
	old.lifted = true
	old.healthShare = if maxHitpoints > 0 then math.clamp(hitpoints / maxHitpoints, 0, 1) else 1
	local refund = sellValue(old) or 0
	local cost = math.max(0, math.floor((price - refund) * 100 + 0.5) / 100)
	if cost > 0 and not DollarsService:SpendDollars(cost) then
		return nil, "money"
	end

	-- What it is bought as from here: the next level's stats, as a pickup
	-- records them
	local upgraded = {
		name = entry.key,
		price = price,
		level = nextLevel,
		range = capacity.radius or 0,
		deadRange = capacity.deadrange or 0,
		attack = entry.config.Attack or 0,
		damage = capacity.damage or 0,
		hitpoints = capacity.hitpoints or 0,
		fireRate = capacity.firerate or 0,
		blast = capacity.blast or 0,
		chain = entry.config.Chain,
	}

	-- Its own footprint, the new model's height, still resting on the ground
	local height = part.Size.Y
	local measured = PlacementGrid.sanitizeSize(size)
	if measured then
		height = measured.Y
	end
	local volume = Vector3.new(part.Size.X, height, part.Size.Z)
	local cframe = part.CFrame * CFrame.new(0, (height - part.Size.Y) / 2, 0)

	-- Out with the old -- its cells freed -- and the new one onto the same
	-- cells in the same step, so every client sees one go as the other arrives
	-- where it stood and plays it as a swap (PlacedDefenceController)
	local surface = placement.surface
	local cells = placement.cells
	self:ReleasePlacement(part)

	local newPart = buildPlacedPart(upgraded, cframe, volume, player)
	local occupied = self._occupiedCells[surface]
	if not occupied then
		occupied = {}
		self._occupiedCells[surface] = occupied
	end
	local newPlacement = {
		name = entry.key,
		owner = player,
		part = newPart,
		surface = surface,
		cells = {},
		record = upgraded,
	}
	for _, cellKey in cells do
		occupied[cellKey] = newPlacement
		table.insert(newPlacement.cells, cellKey)
	end
	self._placementByPart[newPart] = newPlacement
	self:_trackDefence(newPart)
	return newPart
end

--[=[
	Whether every cell of a `footX` by `footZ` footprint from `cellX`, `cellZ`
	on `surface` is free -- or held by `except`, a defence moving off them.
	Nothing replaced here: a defence moved on the map only goes onto empty
	cells (a new one put down there may replace: _mapCells).
]=]
function BarracksService:_cellsFree(
	surface: Instance,
	cellX: number,
	cellZ: number,
	footX: number,
	footZ: number,
	except: any?
): boolean
	local cells = self._occupiedCells[surface]
	if not cells then
		return true
	end
	for ix = cellX, cellX + footX - 1 do
		for iz = cellZ, cellZ + footZ - 1 do
			local held = cells[PlacementGrid.cellKey(ix, iz)]
			if held and held ~= except then
				return false
			end
		end
	end
	return true
end

--[=[
	What a new defence of kind `name` put down from the map on a `footX` by
	`footZ` footprint from `cellX`, `cellZ` would stand over: true and nothing,
	every cell free; true and the placement there, every cell held by one of
	its own kind covering exactly these cells -- that one is replaced, sold,
	as placing over it in the world does (placeDefence; the user, 11-21: "if
	they are same defence type it should go over another like on the 3d grid
	placement") -- never a totem, nor a Robux defence; false otherwise.
]=]
function BarracksService:_mapCells(
	surface: Instance,
	cellX: number,
	cellZ: number,
	footX: number,
	footZ: number,
	name: string
): (boolean, any?)
	local cells = self._occupiedCells[surface]
	if not cells then
		return true, nil
	end
	local alike, held = nil, 0
	for ix = cellX, cellX + footX - 1 do
		for iz = cellZ, cellZ + footZ - 1 do
			local placement = cells[PlacementGrid.cellKey(ix, iz)]
			if placement then
				local same = placement.name == name
					and placement.record ~= nil
					and not placement.record.totem
					and not placement.record.stock
				if not same or (alike ~= nil and alike ~= placement) then
					return false, nil
				end
				alike = placement
				held += 1
			end
		end
	end
	if not alike then
		return true, nil
	end
	-- Dead on: every cell of it, and no other
	if held ~= footX * footZ or #alike.cells ~= footX * footZ then
		return false, nil
	end
	return true, alike
end

-- `placement` booked onto its cells, and known by its part
function BarracksService:_book(placement, cellX: number, cellZ: number, footX: number, footZ: number)
	local cells = self._occupiedCells[placement.surface]
	if not cells then
		cells = {}
		self._occupiedCells[placement.surface] = cells
	end
	for ix = cellX, cellX + footX - 1 do
		for iz = cellZ, cellZ + footZ - 1 do
			local cellKey = PlacementGrid.cellKey(ix, iz)
			cells[cellKey] = placement
			table.insert(placement.cells, cellKey)
		end
	end
	self._placementByPart[placement.part] = placement
	self:_trackDefence(placement.part)
end

--[=[
	A defence the game puts down itself, with no player carrying it: `name`
	(its canonical name -- "Fence") at `level` of its config, whatever level is
	unlocked, on `surface` with its footprint's low corner at `cellX`, `cellZ`,
	turned `turns` quarter turns, `height` tall (its model's, as a client would
	measure it). Free, and nobody's (no Owner). Stands exactly as one a player
	placed would: the same part, the same booked cells, broken and swept the
	same way (_updateDefences). The cutscene's defence line (CutsceneService).

	Nil, and why, when it cannot: not a defence, no such level, not a Placeble
	surface, off the grid, or a cell already built on.
]=]
function BarracksService:PlaceDefence(
	name: string,
	level: number,
	surface: Instance,
	cellX: number,
	cellZ: number,
	turns: number,
	height: number
): (BasePart?, string?)
	local entry = getDefenceEntry(name)
	if not entry then
		return nil, ("'%s' is not a defence"):format(tostring(name))
	end
	local capacity = entry.config.Capacity[level]
	if not capacity then
		return nil, ("%s has no level %s"):format(entry.key, tostring(level))
	end
	if not CollectionService:HasTag(surface, PlacementGrid.TAG) then
		return nil, ("%s is not a %s surface"):format(surface:GetFullName(), PlacementGrid.TAG)
	end
	local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(surface)
	if not surfaceCFrame then
		return nil, ("%s has no grid"):format(surface:GetFullName())
	end

	local volume = PlacementGrid.occupiedSize(entry.key, height)
	local footX, footZ = PlacementGrid.footprintCells(volume, turns)
	local cframe = PlacementGrid.toWorld(surfaceCFrame, surfaceSize, cellX, cellZ, footX, footZ)
	if not cframe then
		return nil, ("a %dx%d footprint at %d,%d does not fit on %s"):format(footX, footZ, cellX, cellZ, surface.Name)
	end
	if not self:_cellsFree(surface, cellX, cellZ, footX, footZ) then
		return nil, ("cell %d,%d on %s is already built on"):format(cellX, cellZ, surface.Name)
	end

	-- What picking it up at that level would have carried (pickupDefence)
	local record = {
		name = entry.key,
		price = capacity.price or 0,
		level = level,
		range = capacity.radius or 0,
		deadRange = capacity.deadrange or 0,
		attack = entry.config.Attack or 0,
		damage = capacity.damage or 0,
		hitpoints = capacity.hitpoints or 0,
		fireRate = capacity.firerate or 0,
		blast = capacity.blast or 0,
		chain = entry.config.Chain,
	}
	local part = buildPlacedPart(record, PlacementGrid.volumeCFrame(cframe, turns, volume), volume, nil)
	self:_book({
		name = entry.key,
		owner = nil,
		part = part,
		surface = surface,
		cells = {},
		record = record,
	}, cellX, cellZ, footX, footZ)
	return part
end

--[=[
	The barracks model shown at `level` -- every client building it there
	(BarracksController), joining later too (BarrackLevel) -- and nothing else
	of that level's. The ground stays as the barracks' own level has it: the
	Cutscene place's cutscene was made over the map's own three rows, its
	horde stopping just short of the fences on their edge. Nothing is bought
	either: the barracks' own level stays where it is, and with it what their
	panel sells next. The cutscene's, at the top (CutsceneService); back to
	the barracks' own with ResetForTutorial.
]=]
function BarracksService:ShowLevel(level: number)
	workspace:SetAttribute("BarrackLevel", level)
	increaseBarrackModel:FireAll(level)
end

--[=[
	The grid put back as a new run's, for the tutorial after the cutscene
	(CutsceneService, under the black): every defence standing on it taken
	away -- marked Moved first, so no client plays a sale or a collapse for
	it -- nothing free left over, and the ground (_applyBarracksGround) and
	the barracks model (ShowLevel) at the barracks' own level again.
]=]
function BarracksService:ResetForTutorial()
	local parts = {}
	for part in self._placementByPart do
		table.insert(parts, part)
	end
	for _, part in parts do
		part:SetAttribute(MOVED_ATTRIBUTE, true)
		self:ReleasePlacement(part)
	end
	for defence in table.clone(self._free) do
		self:_setFree(defence, 0)
	end
	self:_applyBarracksGround()
	self:ShowLevel(self._barrackLevel)
end

--[=[
	New defences of `kind` bought and put down from the barracks' defence map
	(the user, 11-20), one on each of `cells` -- { { x, z }, ... }, a row of
	them at most MAP_ROW_MAX long -- turned `turns` quarter turns, `size` being
	the model as the client measured it (only its height is taken).

	Each is what picking one up at its stand and putting it down would be: the
	level unlocked for its kind, at its price for this player's class
	(pickupDefence), on cells of the grid that are free -- or over one of its
	own kind standing on exactly those cells, which is sold for it, as in the
	world (_mapCells); one built on otherwise, or off the grid, is passed
	over. They go down in order until the money runs out. Answers how many
	went down, or nil and why none did ("kind", "locked", "blocked", "money").
]=]
function BarracksService:PlaceFromMap(
	player: Player,
	kind: unknown,
	surface: unknown,
	cells: unknown,
	turns: unknown,
	size: unknown
): (number?, string?)
	if type(kind) ~= "string" then
		return nil, "kind"
	end
	local entry = getDefenceEntry(kind)
	if not entry or entry.stock then
		return nil, "kind"
	end
	local capacity, level, _, _ = self:_getDefenceStats(entry.key)
	if not capacity then
		return nil, "locked"
	end
	if typeof(surface) ~= "Instance" or not CollectionService:HasTag(surface, PlacementGrid.TAG) then
		return nil, "blocked"
	end
	if type(cells) ~= "table" or type(turns) ~= "number" then
		return nil, "blocked"
	end
	turns = math.floor(turns) % PlacementGrid.TURNS
	local measured = PlacementGrid.sanitizeSize(size)
	if not measured then
		return nil, "blocked"
	end
	local volume = PlacementGrid.occupiedSize(entry.key, measured.Y)
	local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(surface)
	if not surfaceCFrame then
		return nil, "blocked"
	end
	local footX, footZ = PlacementGrid.footprintCells(volume, turns)

	local price = math.floor(capacity.price * ClassService:GetMultiplier(player, "DefencePrice") * 100 + 0.5) / 100
	local placed, why = 0, "blocked"
	for index, cell in cells do
		if index > MAP_ROW_MAX then
			break
		end
		local cellX = type(cell) == "table" and tonumber(cell[1]) or nil
		local cellZ = type(cell) == "table" and tonumber(cell[2]) or nil
		if cellX and cellZ then
			cellX, cellZ = math.floor(cellX), math.floor(cellZ)
			local cframe = PlacementGrid.toWorld(surfaceCFrame, surfaceSize, cellX, cellZ, footX, footZ)
			local free, alike = false, nil
			-- Only where whatever has a say says it may go (SetPlacementGate),
			-- as in the world: the tutorial's fences one after another along
			-- its line
			local gate = self._placementGate
			if cframe and not (gate and not gate(player, surface, cellX, cellZ)) then
				free, alike = self:_mapCells(surface, cellX, cellZ, footX, footZ, entry.key)
			end
			if free then
				-- One of the free ones while any are left (GiveFree), as a pickup
				-- takes it: nothing paid, and put back rather than paid out once
				-- sold
				local gift = self:GetFree(entry.key) > 0
				if not gift and price > 0 and not DollarsService:SpendDollars(price) then
					why = "money"
					break
				end
				if gift then
					self:_setFree(entry.key, self:GetFree(entry.key) - 1)
				end
				-- Over one of its own kind: that one sold first and its cells
				-- given back, for this one to stand in (placeDefence)
				if alike then
					self:SellPlacement(alike)
				end
				-- Recorded as a pickup records it (pickupDefence), so lifting,
				-- selling and upgrading it later all work from the same fields
				local record = {
					name = entry.key,
					price = if gift then 0 else price,
					level = level,
					range = capacity.radius or 0,
					deadRange = capacity.deadrange or 0,
					attack = entry.config.Attack or 0,
					damage = capacity.damage or 0,
					hitpoints = capacity.hitpoints or 0,
					fireRate = capacity.firerate or 0,
					blast = capacity.blast or 0,
					chain = entry.config.Chain,
					free = if gift then true else nil,
				}
				local part = buildPlacedPart(record, PlacementGrid.volumeCFrame(cframe, turns, volume), volume, player)
				self:_book({
					name = entry.key,
					owner = player,
					part = part,
					surface = surface,
					cells = {},
					record = record,
				}, cellX, cellZ, footX, footZ)
				placed += 1
				-- Down on the grid, as one carried there is (the tutorial's steps)
				self.Placed:Fire(player, entry.key)
			end
		end
	end
	if placed == 0 then
		return nil, why
	end
	return placed
end

--[=[
	A placed defence moved to other cells from the barracks' defence map (the
	user, 11-20): free, and exactly as it was -- its level, its health, its
	owner -- only standing somewhere else, turned `turns` quarter turns. A
	totem only by whoever placed it, as lifting one goes (liftDefence).

	A new part where it goes and the old one gone, as a lift and a placement
	would leave it; the old one marked Moved first, so every client lets its
	model go without a sale's burst or a collapse (PlacedDefenceController).
	Answers the new part, or nil and why ("gone", "kind", "blocked").
]=]
function BarracksService:MovePlacement(
	player: Player,
	part: unknown,
	surface: unknown,
	cellX: unknown,
	cellZ: unknown,
	turns: unknown
): (BasePart?, string?)
	if typeof(part) ~= "Instance" or not part:IsA("BasePart") then
		return nil, "gone"
	end
	local placement = self._placementByPart[part]
	if not placement or not placement.record then
		return nil, "gone"
	end
	local record = placement.record
	if record.totem and placement.owner ~= player then
		return nil, "kind"
	end
	if typeof(surface) ~= "Instance" or not CollectionService:HasTag(surface, PlacementGrid.TAG) then
		return nil, "blocked"
	end
	if type(cellX) ~= "number" or type(cellZ) ~= "number" or type(turns) ~= "number" then
		return nil, "blocked"
	end
	cellX, cellZ = math.floor(cellX), math.floor(cellZ)
	turns = math.floor(turns) % PlacementGrid.TURNS
	-- Only where whatever has a say says it may go (SetPlacementGate)
	local gate = self._placementGate
	if gate and not gate(player, surface, cellX, cellZ) then
		return nil, "blocked"
	end

	-- The volume it already fills: its footprint is its kind's, square, so
	-- turning it books the same cells
	local volume = part.Size
	local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(surface)
	if not surfaceCFrame then
		return nil, "blocked"
	end
	local footX, footZ = PlacementGrid.footprintCells(volume, turns)
	local cframe = PlacementGrid.toWorld(surfaceCFrame, surfaceSize, cellX, cellZ, footX, footZ)
	if not cframe or not self:_cellsFree(surface, cellX, cellZ, footX, footZ, placement) then
		return nil, "blocked"
	end

	-- Its health goes with it, as a lift keeps it (liftDefence): moving is not
	-- a repair
	local moved = table.clone(record)
	local maxHitpoints = part:GetAttribute("MaxHitpoints") or 0
	if maxHitpoints > 0 then
		moved.currentHitpoints = math.max(part:GetAttribute("Hitpoints") or 0, 0)
	end
	local owner = placement.owner
	if not (owner and owner.Parent) then
		owner = player
	end

	part:SetAttribute("Moved", true)
	self:ReleasePlacement(part)
	local newPart = buildPlacedPart(moved, PlacementGrid.volumeCFrame(cframe, turns, volume), volume, owner)
	self:_book({
		name = placement.name,
		owner = owner,
		part = newPart,
		surface = surface,
		cells = {},
		record = moved,
	}, cellX, cellZ, footX, footZ)
	return newPart
end

--[=[
	The barracks boost every kind of defence gets now: the highest any
	player here has for it (BarracksBoost/<id> in their data). On a tie it
	stays whose it was, or goes to whoever came first. Put on the workspace,
	and onto the defences standing whenever a kind's level changes.
]=]
function BarracksService:_refreshBoosts()
	for _, defence in BarracksBoostConfig.Defences do
		local kind = defence.Id
		local current = self._boostBy[kind]
		local best, by, order = 0, nil, math.huge
		for userId, entry in self._boostsOf do
			local level = math.clamp(math.floor(tonumber(entry.boosts[kind]) or 0), 0, BarracksBoostConfig.MaxBoost)
			if level <= 0 then
				continue
			end
			if level > best or (level == best and by ~= current and (userId == current or entry.order < order)) then
				best, by, order = level, userId, entry.order
			end
		end
		self._boostBy[kind] = by
		-- Whose first, so a panel drawn again on the level names the right one
		workspace:SetAttribute(BOOST_BY_ATTRIBUTE .. kind, by or 0)
		if (boostLevels[kind] or 0) ~= best then
			boostLevels[kind] = best
			self:_applyBoost(kind)
		end
		workspace:SetAttribute(BOOST_ATTRIBUTE .. kind, best)
	end
end

--[=[
	The defences of `kind` standing now, given the boost it gets now: their
	damage, and their health as a share of their maximum -- a boost coming
	or going is neither a repair nor a wound -- read again by whatever runs
	them (Turret, Trap: Retune).
]=]
function BarracksService:_applyBoost(kind: string)
	for part, placement in self._placementByPart do
		local record = placement.record
		if placement.name ~= kind or not record then
			continue
		end
		local boost = boostFor(record)
		part:SetAttribute(BOOST_ATTRIBUTE, boost)
		part:SetAttribute("Damage", boosted(record.damage, "damage", boost))
		local maxHitpoints = boosted(record.hitpoints, "hitpoints", boost)
		local oldMax = part:GetAttribute("MaxHitpoints") or 0
		if maxHitpoints > 0 and oldMax > 0 and maxHitpoints ~= oldMax then
			local share = math.clamp((part:GetAttribute("Hitpoints") or 0) / oldMax, 0, 1)
			part:SetAttribute("MaxHitpoints", maxHitpoints)
			part:SetAttribute("Hitpoints", math.floor(share * maxHitpoints * 100 + 0.5) / 100)
		end
		local component = self._defences[part]
		if component and component.Retune then
			component:Retune()
		end
	end
end

--[=[
	Everyone's barracks boosts, from their data as it comes in, kept while
	they are here and let go as they leave (_refreshBoosts)
]=]
function BarracksService:_watchBoosts()
	for _, defence in BarracksBoostConfig.Defences do
		workspace:SetAttribute(BOOST_ATTRIBUTE .. defence.Id, 0)
		workspace:SetAttribute(BOOST_BY_ATTRIBUTE .. defence.Id, 0)
	end
	Data:onReady(function(user)
		local player = user:getInstance()
		local userId = user.UserId
		self._boostJoins += 1
		local order = self._boostJoins
		user:observe(BarracksBoostConfig.DataKey, function(saved)
			if not (player and player.Parent) then
				return
			end
			-- Copied a kind at a time: what comes may be a read-only view
			local boosts = {}
			if type(saved) == "table" then
				for _, defence in BarracksBoostConfig.Defences do
					boosts[defence.Id] = saved[defence.Id]
				end
			end
			self._boostsOf[userId] = { boosts = boosts, order = order }
			self:_refreshBoosts()
		end)
	end)
	Data:onLeaving(function(user)
		self:_forgetBoosts(user.UserId)
	end)
end

function BarracksService:_forgetBoosts(userId: number)
	if self._boostsOf[userId] then
		self._boostsOf[userId] = nil
		self:_refreshBoosts()
	end
end

function BarracksService:onStart()
	RunService.Heartbeat:Connect(Profiler.wrap("Defences.Server", function(dt)
		self:_updateDefences(dt)
	end))

	-- The barracks start at level 0, on the ground the map gives them. Taken
	-- now, before any level is bought, so every level is measured from the map
	-- as it was built.
	self:_applyBarracksGround()
	workspace:SetAttribute("BarrackLevel", self._barrackLevel)

	-- With nothing unlocked, the first defence's button is the only one out.
	-- The rest follow one by one as each defence before them is unlocked
	-- (_defenceUnlocked).
	unlockButton(UNLOCK_ORDER[1])

	-- The barracks' own panels, out from the start: they are bought on their
	-- own. One on every UpgradeBarracks marker (tagButtons)
	if tagButtons(BARRACKS_BUTTON) == 0 then
		warn(
			("BarracksService: no %s marker in workspace.Buttons, so the barracks have no panel"):format(
				BARRACKS_BUTTON
			)
		)
	end

	-- The prompt lives on the client, same as the barrel's; this is the authority
	-- behind it. Only the server can set an attribute on a Player and have it
	-- replicate, and every client's DefenceController watches for it to build the
	-- carried visual -- so no further networking is needed.
	pickupDefence:OnRequest(function(user, name)
		local player = toPlayer(user)

		-- One thing at a time. Carry covers both a barrel and a defence, so this
		-- is the single check rather than one per carryable thing.
		if player:GetAttribute("Carry") then
			return false
		end

		local valid = isValidPickup(name)
		if not valid then
			return false
		end

		local capacity, level, entry = self:_getDefenceStats(name)
		if not capacity then
			return false
		end

		-- The engineer buys defences at the class multiple of the price. Rounded
		-- to cents; the refund on drop uses this same price from the record.
		local price = math.floor(capacity.price * ClassService:GetMultiplier(player, "DefencePrice") * 100 + 0.5) / 100

		-- One of the free ones while any are left (GiveFree): nothing to pay,
		-- and put back rather than refunded once dropped
		local free = not entry.stock and self:GetFree(entry.key) > 0
		if free then
			price = 0
		end

		-- Paid for in Robux rather than unlocked, so what gates it is how many
		-- have been bought and not yet put down. Taken here, before the
		-- attributes are set, so a refused pickup cannot spend one.
		if entry.stock then
			local available = workspace:GetAttribute(entry.stock) or 0
			if available < 1 then
				return false
			end

			workspace:SetAttribute(entry.stock, available - 1)
		end

		-- Charged before the attribute is set, so a failed payment cannot leave
		-- the player holding something they did not buy. SpendDollars rejects a
		-- non-positive amount, so a free defence skips the charge entirely.
		if price > 0 and not DollarsService:SpendDollars(price) then
			return false
		end
		if free then
			self:_setFree(entry.key, self:GetFree(entry.key) - 1)
		end

		-- No model reference: the pickup models exist only on the client, so all
		-- the server carries is what it was bought as and what it cost.
		--
		-- The level and range are recorded here rather than looked up at
		-- placement, so upgrading a defence mid-carry places the one that was
		-- actually paid for -- the same reason the refund uses the price from
		-- here rather than re-pricing.
		-- Name stored canonically -- "Trap", not "TrapModel" -- so what ends up on
		-- the placed part is a name every client can look an asset up by
		self._carriedDefence[player] = {
			name = entry.key,
			price = price,
			level = level,
			range = capacity.radius or 0,
			-- How near is too near to shoot at: a mortar lobs over anything
			-- closer. Zero for everything that can hit what is right beside it.
			deadRange = capacity.deadrange or 0,
			attack = entry.config.Attack or 0,
			damage = capacity.damage or 0,
			hitpoints = capacity.hitpoints or 0,

			-- Shots per second. Zero means it does not fire on a cadence at all
			-- -- a trap goes off once, a fence never does.
			fireRate = capacity.firerate or 0,

			-- How wide the splash is where a shell lands, for defences that
			-- throw one. Zero means it has no separate blast and simply hits
			-- what is in its range.
			blast = capacity.blast or 0,

			-- Set only for a defence that came out of a bought stock, so
			-- dropping knows to put it back rather than refund money
			stock = entry.stock,

			-- Set only for one of the free ones (GiveFree): dropping it puts
			-- it back to be had again, the same way
			free = if free then true else nil,

			-- A damaged one dropped back onto the stock comes out first, with
			-- the health it went in with; nil is a whole one
			currentHitpoints = if entry.stock then self:_takeStockHealth(entry.stock) else nil,

			-- Chain lightning, for the defences that fork. Nil for everything
			-- else, which simply hits what it aimed at.
			chain = entry.config.Chain,
		}
		-- The level, so every other client can build the same model over this
		-- player's head. Set before Defence, which is what they react to.
		player:SetAttribute("DefenceLevel", level)
		-- The canonical name, as on the record, not the model name the client asked
		-- for: other clients look the carried model up by it, and "TeslaTowerModel"
		-- is not a defence they know
		player:SetAttribute("Defence", entry.key)
		-- Its reach, so the placement preview can draw it without a config of
		-- its own -- this is the level that was actually paid for
		player:SetAttribute("DefenceRange", self._carriedDefence[player].range)
		-- And how near is too near, which the preview cuts out of the middle
		player:SetAttribute("DefenceDeadRange", self._carriedDefence[player].deadRange)
		-- What dropping it would pay, for the Drop button's label
		player:SetAttribute("DefenceSellValue", sellValue(self._carriedDefence[player]))
		player:SetAttribute("Carry", true)
		return true
	end)

	-- Dropping discards what is being carried. The source stays taken, so the
	-- pickup is spent rather than returned.
	dropDefence:OnRequest(function(user)
		local player = toPlayer(user)

		if not player:GetAttribute("Defence") then
			return false
		end

		-- Refund what was actually paid, from the record made at pickup. Pricing
		-- off the config again would pay out the wrong amount if the defence has
		-- been upgraded since.
		local record = self._carriedDefence[player]

		if record and record.stock then
			-- Bought with Robux: it goes back on the shelf rather than paying
			-- out money that was never spent -- with the damage it had, if any
			local hitpoints = record.currentHitpoints
			local damaged = type(hitpoints) == "number" and hitpoints < (record.hitpoints or 0)
			self:AddStock(record.stock, if damaged then hitpoints else nil)
		elseif record and record.free then
			-- One of the free ones: to be had again, rather than paid out
			self:_setFree(record.name, self:GetFree(record.name) + 1)
		else
			-- A fresh pickup refunds what was paid; one lifted back off the grid
			-- sells for that times the share of its health it has left, so a
			-- defence chewed down to a quarter sells for a quarter of its price
			local payout = sellValue(record)
			if payout then
				DollarsService:AddDollars(payout)
			end
		end

		self._carriedDefence[player] = nil

		-- Clearing the attribute is what destroys the carried model: every
		-- client's DefenceController is watching it.
		player:SetAttribute("Defence", nil)
		player:SetAttribute("DefenceLevel", nil)
		player:SetAttribute("DefenceRange", nil)
		player:SetAttribute("DefenceDeadRange", nil)
		player:SetAttribute("DefenceSellValue", nil)
		player:SetAttribute("DefenceNoDrop", nil)
		player:SetAttribute("Carry", nil)
		self.Dropped:Fire(player)
		return true
	end)

	--[=[
		Places what the player is carrying onto a cell of a Placeble surface.

		The client sends the surface and the cell rather than a position, so the
		world CFrame is recomputed here from the same shared grid maths -- a
		client cannot nudge a placement off-grid or through a wall by sending a
		position of its own choosing.
	]=]
	placeDefence:OnRequest(function(user, surface, cellX, cellZ, turns, size)
		local player = toPlayer(user)

		local record = self._carriedDefence[player]
		if not record or not player:GetAttribute("Defence") then
			return false
		end

		if typeof(surface) ~= "Instance" or not CollectionService:HasTag(surface, PlacementGrid.TAG) then
			return false
		end

		if type(cellX) ~= "number" or type(cellZ) ~= "number" or type(turns) ~= "number" then
			return false
		end
		cellX, cellZ = math.floor(cellX), math.floor(cellZ)

		-- Only where whatever has a say says it may go (SetPlacementGate)
		local gate = self._placementGate
		if gate and not gate(player, surface, cellX, cellZ) then
			return false
		end

		-- Measured on the client, so bounded rather than believed
		local volume = PlacementGrid.sanitizeSize(size)
		if not volume then
			return false
		end
		-- The footprint comes from which defence this is, not from the client:
		-- only the height is taken from what was sent
		volume = PlacementGrid.occupiedSize(record.name, volume.Y)

		local surfaceCFrame, surfaceSize = PlacementGrid.getSurfaceFrame(surface)
		if not surfaceCFrame then
			return false
		end

		-- How many cells the defence covers as turned. Derived here from the size
		-- rather than sent, so a client cannot claim a large defence occupies one
		-- cell and stack a stack of them in the same spot.
		local footX, footZ = PlacementGrid.footprintCells(volume, turns)

		-- Nil when the footprint hangs off the edge of the surface
		local cframe = PlacementGrid.toWorld(surfaceCFrame, surfaceSize, cellX, cellZ, footX, footZ)
		if not cframe then
			return false
		end

		local character = player.Character
		local root = character and character.PrimaryPart
		if not root then
			return false
		end

		local distance = (cframe.Position - root.Position).Magnitude
		if distance > PlacementGrid.PLACE_RANGE then
			return false
		end

		local cells = self._occupiedCells[surface]
		if not cells then
			cells = {}
			self._occupiedCells[surface] = cells
		end

		-- Every cell the footprint covers has to be free, not just its corner --
		-- otherwise a wide defence could be dropped straight through one that is
		-- already standing there.
		--
		-- Or held by a defence of the same kind as the one being carried, at any
		-- level: that one is sold and this one put down in its place. Never a
		-- totem, either way round -- placing one used its tool up. Only dead on:
		-- the footprint has to cover exactly the cells the old one covers, no
		-- more and no fewer -- an archer tower over the very same 4x4.
		local replacing = {}
		local replacingCount = 0
		for ix = cellX, cellX + footX - 1 do
			for iz = cellZ, cellZ + footZ - 1 do
				local held = cells[PlacementGrid.cellKey(ix, iz)]
				if held then
					-- Nor a Robux defence (the tesla tower): it is never sold
					local sameKind = held.record ~= nil
						and held.name == record.name
						and not held.record.totem
						and not record.totem
						and not held.record.stock
						and not record.stock
					if not sameKind then
						return false
					end
					if not replacing[held] then
						replacing[held] = true
						replacingCount += 1
					end
				end
			end
		end

		if replacingCount > 0 then
			local held = next(replacing)
			local exact = replacingCount == 1
				and #held.cells == footX * footZ
			-- Every footprint cell is held (or the loop above refused), and all by
			-- this one; with the counts equal, the two cover the same cells
			if not exact then
				return false
			end
			for ix = cellX, cellX + footX - 1 do
				for iz = cellZ, cellZ + footZ - 1 do
					if cells[PlacementGrid.cellKey(ix, iz)] ~= held then
						return false
					end
				end
			end
		end

		-- Sold, the way lifting it and dropping it would sell it: its price times
		-- the share of health it has left -- or, bought with Robux, back onto its
		-- stock. Then its cells are given back and it is gone, for this one to
		-- stand in.
		for held in replacing do
			self:SellPlacement(held)
		end

		-- The volume the defence fills: centred on the cell, resting on its top
		-- face, turned the way the player turned it. Same maths the preview drew
		-- with, so the part lands exactly where they were shown it would.
		local part = buildPlacedPart(
			record,
			PlacementGrid.volumeCFrame(cframe, turns, volume),
			volume,
			player
		)

		-- The server owns what is built where, not how it looks: the defence
		-- models live on the client, so it owns this part and the clients lay
		-- their visual over it. Every covered cell points at the same record, so
		-- whichever one a later placement collides with names the thing in the
		-- way.
		local placement = {
			name = record.name,
			owner = player,
			part = part,
			surface = surface,
			-- Which keys this took, so releasing it does not have to search
			cells = {},
			-- What it was bought as -- level, stats and price -- so lifting it
			-- back up carries exactly this defence, and selling it pays out
			-- against what was actually paid
			record = record,
		}

		for ix = cellX, cellX + footX - 1 do
			for iz = cellZ, cellZ + footZ - 1 do
				local cellKey = PlacementGrid.cellKey(ix, iz)
				cells[cellKey] = placement
				table.insert(placement.cells, cellKey)
			end
		end

		self._placementByPart[part] = placement
		self:_trackDefence(part)

		-- Placed, so it is no longer carried and the money stays spent
		self._carriedDefence[player] = nil
		player:SetAttribute("Defence", nil)
		player:SetAttribute("DefenceLevel", nil)
		player:SetAttribute("DefenceRange", nil)
		player:SetAttribute("DefenceDeadRange", nil)
		player:SetAttribute("DefenceSellValue", nil)
		player:SetAttribute("DefenceNoDrop", nil)
		player:SetAttribute("Carry", nil)

		-- A totem is used up by placing it: its tool goes, since the one the
		-- player was holding is now standing on the grid
		if record.totem and record.totem.Parent then
			record.totem:Destroy()
		end

		-- And whether it was only moved: lifted, and put down again
		self.Placed:Fire(player, record.name, record.lifted == true)

		-- The part goes back rather than a bare true, so the client can parent
		-- its visual to it. That makes the model a child of the thing the server
		-- owns: destroying the part -- a trap going off -- takes the visual with
		-- it, with no second message to keep in sync.
		return part
	end)

	--[=[
		Lifts a placed defence back off the grid and into the player's hands.

		Only with empty hands: Carry covers a carried defence, a barrel and a
		totem alike. Its cells are freed and its part removed, and the player
		carries it exactly as it was bought -- same level, same stats -- with the
		health it had left remembered. From there it is an ordinary carry:
		placing it puts it back down still damaged, and dropping it sells it for
		its price times that share of health (see dropDefence).

		A placed totem is lifted differently: only by whoever placed it, and
		back into their hand as its tool, equipped -- the totem they own, ready
		to be placed again. Its buffs stop the moment its part goes
		(TotemsService counts only totems standing on the ground).
	]=]
	liftDefence:OnRequest(function(user, part)
		local player = toPlayer(user)
		if not player then
			return false
		end

		if player:GetAttribute("Carry") then
			return false
		end

		if typeof(part) ~= "Instance" then
			return false
		end

		local placement = self._placementByPart[part]
		if not placement or not placement.record then
			return false
		end

		local record = placement.record

		-- Someone else's totem is theirs: not for anyone else to take
		if record.totem and placement.owner ~= player then
			return false
		end

		local character = player.Character
		local root = character and character.PrimaryPart
		if not root then
			return false
		end

		-- Measured to the part's nearest face, so a big tower can be lifted from
		-- its edge rather than only from its middle
		local nearest = part.CFrame:PointToWorldSpace(
			part.CFrame:PointToObjectSpace(root.Position):Max(-part.Size / 2):Min(part.Size / 2)
		)
		if (nearest - root.Position).Magnitude > LIFT_RANGE then
			return false
		end

		if record.totem then
			return self:_liftTotem(player, character, placement)
		end

		-- The health it has left, as a share of what it was built with. A trap
		-- has no hitpoints to lose, so it counts as whole.
		local maxHitpoints = part:GetAttribute("MaxHitpoints") or 0
		local hitpoints = part:GetAttribute("Hitpoints") or 0
		local healthShare = if maxHitpoints > 0 then math.clamp(hitpoints / maxHitpoints, 0, 1) else 1

		-- Carried as a copy of what was bought, marked lifted and with its health
		-- remembered. A copy, so the placement's own record is never edited.
		local carried = table.clone(record)
		carried.lifted = true
		carried.healthShare = healthShare
		carried.currentHitpoints = if maxHitpoints > 0 then math.max(hitpoints, 0) else nil

		self:ReleasePlacement(part)

		self._carriedDefence[player] = carried
		player:SetAttribute("DefenceLevel", carried.level)
		player:SetAttribute("Defence", carried.name)
		player:SetAttribute("DefenceRange", carried.range)
		player:SetAttribute("DefenceDeadRange", carried.deadRange)
		player:SetAttribute("DefenceSellValue", sellValue(carried))
		-- A lifted Robux defence (the tesla tower) drops like a fresh one: back
		-- onto its stock rather than sold
		player:SetAttribute("DefenceNoDrop", nil)
		player:SetAttribute("Carry", true)
		return true
	end)

	--[=[
		Sells a placed defence where it stands, from its prompt -- with or
		without anything in hand. Same reach as lifting; never a totem, which
		placing used up.
	]=]
	sellDefence:OnRequest(function(user, part)
		local player = toPlayer(user)
		if not player or typeof(part) ~= "Instance" then
			return false
		end

		-- Never a totem, which placing used up, nor a Robux defence (the tesla
		-- tower), which is not for sale
		local placement = self._placementByPart[part]
		if not placement or not placement.record or placement.record.totem or placement.record.stock then
			return false
		end

		local character = player.Character
		local root = character and character.PrimaryPart
		if not root then
			return false
		end

		local nearest = part.CFrame:PointToWorldSpace(
			part.CFrame:PointToObjectSpace(root.Position):Max(-part.Size / 2):Min(part.Size / 2)
		)
		if (nearest - root.Position).Magnitude > LIFT_RANGE then
			return false
		end

		self:SellPlacement(placement)
		return true
	end)

	--[=[
		From the barracks' defence map, wherever its player is -- it is opened
		from the HUD's barracks button as well as at the barracks (the user,
		12-02: "it just opens the UI barrack", and the map to work from
		anywhere; it asked for standing at the barracks before): a placed
		defence a level up where it stands (UpgradePlacement), or taken off the
		grid -- sold as its own Sell prompt sells it. Both answer false and why
		when refused.
	]=]
	upgradePlacedDefence:OnRequest(function(user, part, size)
		local player = toPlayer(user)
		if not player or typeof(part) ~= "Instance" or not part:IsA("BasePart") then
			return false, "gone"
		end
		local newPart, why = self:UpgradePlacement(player, part, size)
		if not newPart then
			return false, why
		end
		-- The Cutscene place's analytics: its kind and its new level
		local upgraded = self._placementByPart[newPart]
		local record = upgraded and upgraded.record
		if record then
			Funnels.defenceUpgrade(player, record.name, record.level)
		end
		return newPart
	end)

	removePlacedDefence:OnRequest(function(user, part)
		local player = toPlayer(user)
		if not player or typeof(part) ~= "Instance" then
			return false, "gone"
		end
		-- Never a totem, which placing used up, nor a Robux defence, which is
		-- not for sale -- as from its own prompt
		local placement = self._placementByPart[part]
		if not placement or not placement.record then
			return false, "gone"
		end
		if placement.record.totem or placement.record.stock then
			return false, "kind"
		end
		self:SellPlacement(placement)
		return true
	end)

	--[=[
		From the barracks' defence map too, wherever its player is, like
		everything else the map does: new defences bought and put down on it, a
		row at a time (PlaceFromMap), and a placed one moved (MovePlacement).
		Both answer false and why when refused.
	]=]
	placeFromMap:OnRequest(function(user, kind, surface, cells, turns, size)
		local player = toPlayer(user)
		if not player then
			return false, "gone"
		end
		-- Its own error caught and written to the server's log, and answered
		-- as a refusal the map says on screen (BarracksViewController)
		local ok, placed, why = pcall(self.PlaceFromMap, self, player, kind, surface, cells, turns, size)
		if not ok then
			warn("[Barracks] placing from the map failed:", placed)
			return false, "error"
		end
		if not placed then
			return false, why
		end
		return placed
	end)

	movePlacedDefence:OnRequest(function(user, part, surface, cellX, cellZ, turns)
		local player = toPlayer(user)
		if not player then
			return false, "gone"
		end
		local newPart, why = self:MovePlacement(player, part, surface, cellX, cellZ, turns)
		if not newPart then
			return false, why
		end
		return newPart
	end)

	--[=[
		Starts carrying the totem the player has equipped, the way picking up a
		defence does -- but free, since the totem is already owned.

		From here a totem is a carry like any other: placeDefence stands it on
		the grid and dropDefence gives it back, both unchanged. The record keeps
		the tool, so a successful placement can use it up.

		Checked on the server rather than trusted: the tool has to be in the
		player's hands, marked IsTotem (which only TotemsService sets), and named
		after a totem that actually exists.
	]=]
	local carryTotem = ns:Rpc("CarryTotem")

	carryTotem:OnRequest(function(user)
		local player = toPlayer(user)

		if player:GetAttribute("Carry") then
			return false
		end

		local character = player.Character
		local tool = character and character:FindFirstChildWhichIsA("Tool")

		if not tool or not tool:GetAttribute("IsTotem") then
			return false
		end

		local assets = game:GetService("ReplicatedStorage"):FindFirstChild("Assets")
		local totems = assets and assets:FindFirstChild("Totems")

		if not totems or not totems:FindFirstChild(tool.Name) then
			warn(("[Defence] '%s' is not a totem in Assets.Totems"):format(tool.Name))
			return false
		end

		-- No hitpoints and no range: a totem is placed like a defence but is not
		-- one zombies break or are provoked by
		self._carriedDefence[player] = {
			name = tool.Name,
			price = 0,
			level = 1,
			range = 0,
			attack = 0,
			damage = 0,
			hitpoints = 0,
			fireRate = 0,
			blast = 0,
			totem = tool,
		}

		player:SetAttribute("DefenceLevel", 1)
		player:SetAttribute("Defence", tool.Name)
		player:SetAttribute("Carry", true)
		return true
	end)

	-- The barracks boosts everyone here brings from the Lobby
	self:_watchBoosts()

	-- No stale records for players who left mid-carry, nor boosts
	Players.PlayerRemoving:Connect(function(player)
		self._carriedDefence[player] = nil
		self:_forgetBoosts(player.UserId)
	end)
end

return BarracksService
