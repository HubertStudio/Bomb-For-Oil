--!nonstrict
local ServerStorage = game:GetService("ServerStorage")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local toPlayer = shared("toPlayer")
local PetrolPocket = shared("PetrolPocket")
local PipesConfig = shared("PipesConfig")
local DrillConfig = shared("DrillConfig")
local TankStorageConfig = shared("TankStorageConfig")
local TotemsService = shared("TotemsService")

local Net = shared("Net")
local Clock = shared("Clock")

local ns = Net.Server("Petrol")
local connectPipe = ns:Rpc("ConnectPipe")
local disconnectPipe = ns:Rpc("DisconnectPipe")
local depleted = ns:Rpc("Depleted")
local replicatedConnectPipe = ns:Event("ReplicatedConnectPipe")
local replicatedDisconnectPipe = ns:Event("ReplicatedDisconnectPipe")

local increaseTankStorage = shared("increaseTankStorage")
local canUpgradeTree = shared("canUpgradeTree")
local DollarsService = shared("DollarsService")
local CollectionService = game:GetService("CollectionService")

-- The drill and the levels it is upgraded through, on every client
-- (DrillController, MiningController): (drill, level)
local increaseDrillModel = Net.Server("DrillsIncrease"):Event("IncreaseDrillModel")
local increasePipeLevel = Net.Server("PipesIncrease"):Event("IncreasePipeLevel")
-- On a player while the tutorial shows them the way to one more pipe, the
-- first (TutorialService's _watchPipes): that one costs them nothing
local FREE_PIPE_ATTRIBUTE = "TutorialFreePipe"
-- The tank's level, on every client (PetrolController); the same event
-- increaseTankStorage fires on an upgrade
local increaseTankStorageModel = Net.Server("TankStorageIncrease"):Event("IncreaseTankStorage")
-- A tycoon button revealed at runtime (TycoonController); the same namespace
-- TycoonService opens
local replicateUnlock = Net.Server("Tycoon"):Event("UnlockButton")

--[=[
	One set of hoses (workspace.Base.Hoses1) and one drill (DrillModel1).

	The hoses start at PipesConfig.Init and each pipes level bought from the one
	Pipes button (UpgradePipes1) puts one more out, up to 16.

	The drill is on the map from the start, at level 1 -- never unlocked -- and
	its button (UpgradeDrill1) upgrades it 1 -> 2 and on. Every connected
	pocket is drained at DrillConfig.Init plus the drill's level's amount.

	A hose is still named "set:hose" -- "1:3" is the third hose -- and that is
	what a pocket's Hose attribute carries to the clients.
]=]
-- The one drill: its marker is DrillModel1, its button UpgradeDrill1
local DRILL = 1
-- The level it stands at from the start
local DRILL_START_LEVEL = 1
-- The one set of hoses every pocket connects through
local HOSE_SET = 1
-- The map still has the buttons of the drills and hose sets there used to be,
-- numbered up to this (UpgradeDrill2..4, UpgradePipes2..4): never out
local OLD_BUTTONS = 4
local BUTTON_TAG = "TycoonButton"

local RNG = Random.new()
local _counter = 0

local Signal = shared("Signal")

local PetrolService = {
	-- Fired once, the moment the tank's hitpoints reach zero. The run is over at
	-- that point; what happens next is not this service's business.
	TankDestroyed = nil,
	-- Fired (player, pocketId) when a player puts a hose on a pocket
	PocketConnected = Signal.new(),
	-- Fired (player, pocketId) when a player holds on a pocket with every hose
	-- on one already, and none goes on it (TutorialService's pipes steps)
	ConnectRefused = Signal.new(),

	_pockets = {},
	_activePockets = {},
	_hoseByPocket = {}, -- { [pocketId]: "set:hose" } which hose each connected pocket uses
	_drillLevel = DRILL_START_LEVEL,
	-- Levels bought from the Pipes button: one more hose each
	_pipeLevel = 0,
	_tankCapacity = TankStorageConfig.Init,
	-- Raised by the storage upgrade, which is also the tank's hitpoints upgrade
	_tankCurrentHP = TankStorageConfig.InitHP,
	_tankHP = TankStorageConfig.InitHP,
	-- Hitpoints the tank mends per minute, raised by the same upgrade
	_tankRegen = TankStorageConfig.InitRegen or 0,
	-- How far toward the next whole hitpoint it has mended
	_regenProgress = 0,
	-- os.clock() until which hits take nothing off, after a rebuild
	_tankImmuneUntil = 0,
	_tankPetrol = 0,
	_session = {}, -- { [Player]: number } petrol earned this session, flushed on leave

	_tankStorageLevel = 0,
}

function PetrolService:UpgradeStorage(...)
	return increaseTankStorage(self, ...)
end

-- What every connected pocket gives a second: Init, plus the drill's level's
function PetrolService:_totalPower(): number
	local tier = DrillConfig.Capacity[self._drillLevel]
	return DrillConfig.Init + (if tier then tier.amount else 0)
end

-- How many hoses are out: Init, plus one per pipes level
function PetrolService:_hoses(): number
	local tier = PipesConfig.Capacity[self._pipeLevel]
	return if tier then tier.amount else PipesConfig.Init
end

--[=[
	Writes the drill's level where the clients read it -- DrillLevel1, what
	DrillController builds it at and its button sells on from -- and what every
	pocket is drained at as DrillPower, which the stats panel and the hoses'
	labels show.
]=]
function PetrolService:_publishDrill()
	workspace:SetAttribute("DrillLevel" .. DRILL, self._drillLevel)
	workspace:SetAttribute("DrillPower", self:_totalPower())
end

-- How many hoses are out, as NumberOfPipes1 (the set's, which the hoses and
-- the Pipes button read) and NumberOfPipes (the stats panel's)
function PetrolService:_publishHoses()
	local hoses = self:_hoses()
	workspace:SetAttribute("NumberOfPipes" .. HOSE_SET, hoses)
	workspace:SetAttribute("NumberOfPipes", hoses)
end

-- Shows or hides a tycoon button, from workspace.Buttons, by its tag:
-- TycoonController builds what is tagged
local function showButton(name: string, shown: boolean)
	local buttons = workspace:FindFirstChild("Buttons")
	local button = buttons and buttons:FindFirstChild(name, true)
	if not button then
		return
	end
	if shown and not CollectionService:HasTag(button, BUTTON_TAG) then
		CollectionService:AddTag(button, BUTTON_TAG)
		replicateUnlock:FireAll(name)
	elseif not shown and CollectionService:HasTag(button, BUTTON_TAG) then
		CollectionService:RemoveTag(button, BUTTON_TAG)
	end
end

--[=[
	Which drill and pipes buttons are out: the drill's and the one Pipes
	button, always; those the map still has from before, never.
]=]
function PetrolService:_showDrillButtons()
	for index = 1, OLD_BUTTONS do
		showButton("UpgradeDrill" .. index, index == DRILL)
		showButton("UpgradePipes" .. index, index == HOSE_SET)
	end
end

-- The drill's button: the drill up a level. The level it is at after.
function PetrolService:_upgradeDrill(): number | false
	if not canUpgradeTree(self._drillLevel, self._drillLevel + 1, DrillConfig.MaxLevel) then
		return false
	end
	local price = DrillConfig.Capacity[self._drillLevel + 1].price
	if price > DollarsService:GetDollars() then
		return false
	end

	self._drillLevel += 1
	DollarsService:SpendDollars(price)
	self:_publishDrill()
	increaseDrillModel:FireAll(DRILL, self._drillLevel)
	return self._drillLevel
end

--[=[
	What the hoses' next level costs `user`: its price (PipesConfig) -- or
	nothing for the first, to one the tutorial is showing the way to it (the
	user, 12-09: "you should make the first update of the hoses when showing
	it to you, free"; FREE_PIPE_ATTRIBUTE).
]=]
function PetrolService:_pipePrice(user): number
	local price = PipesConfig.Capacity[self._pipeLevel + 1].price
	local player = if user then toPlayer(user) else nil
	if
		self._pipeLevel == 0
		and typeof(player) == "Instance"
		and player:GetAttribute(FREE_PIPE_ATTRIBUTE) == true
	then
		return 0
	end
	return price
end

-- The hoses up a level -- one more out -- bought from the Pipes button by `user`
function PetrolService:_upgradePipes(user): number | false
	if not canUpgradeTree(self._pipeLevel, self._pipeLevel + 1, PipesConfig.MaxLevel) then
		return false
	end
	local price = self:_pipePrice(user)
	if price > DollarsService:GetDollars() then
		return false
	end

	self._pipeLevel += 1
	if price > 0 then
		DollarsService:SpendDollars(price)
	end
	self:_publishHoses()
	increasePipeLevel:FireAll(HOSE_SET, self._pipeLevel)
	return self._pipeLevel
end

-- The tycoon's upgrade ids: the drill's UpgradeDrill1, and the one UpgradePipes1
PetrolService["UpgradeDrill" .. DRILL] = function(self)
	return self:_upgradeDrill()
end
PetrolService["UpgradePipes" .. HOSE_SET] = function(self, user)
	return self:_upgradePipes(user)
end

local function GetPocketsFolder()
	local folder = workspace:FindFirstChild("PetrolPockets")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "PetrolPockets"
		folder.Parent = workspace
	end
	return folder
end

function PetrolService:IncreaseTankCapacity(amount)
	self._tankCapacity = math.floor((self._tankCapacity + amount) * 100) / 100 
	workspace:SetAttribute("TankCapacity", self._tankCapacity)
end

-- Every hose out
function PetrolService:GetNumberOfHoses()
	return self:_hoses()
end

-- How many of them are on a pocket
function PetrolService:HosesInUse(): number
	local count = 0
	for _ in self._hoseByPocket do
		count += 1
	end
	return count
end

-- Where a pocket model is, and how far it reaches from there: the middle of
-- its box and half its longest side -- a round pocket's radius
local function reachOf(model: Model): (Vector3, number)
	local box, size = model:GetBoundingBox()
	return box.Position, math.max(size.X, size.Y, size.Z) / 2
end

--[=[
	The pocket already in the mine that `model` -- one about to go in -- would
	overlap, or nil when it is clear of them all. Two pockets overlap when the
	middles are nearer than their two reaches together: one inside the other,
	or partly.
]=]
function PetrolService:_overlappedPocket(model: Model): string?
	local at, reach = reachOf(model)
	for id, pocket in self._pockets do
		local other = pocket._model
		if other and other.Parent then
			local otherAt, otherReach = reachOf(other)
			if (otherAt - at).Magnitude < reach + otherReach then
				return id
			end
		end
	end
	return nil
end

--[=[
	A pocket of `volumepockett` petrol at `position`, `sizepocket` times the
	template's size -- or nil, nothing made, when it would overlap a pocket
	already in the mine: never two one inside the other.

	With `keep`, the one that must be there whatever (the tutorial's own,
	TutorialService): the pockets it would overlap go instead. The mine's are
	rolled as it starts, and may well be in before it.
]=]
function PetrolService:SpawnPocket(position: Vector3, sizepocket, volumepockett, keep: boolean?)
	local size = sizepocket
	local volume = volumepockett

	local template = ReplicatedStorage.Assets.Petrol.Petrol
	local model = template:Clone()
	model:ScaleTo(size)
	model:PivotTo(CFrame.new(position))

	if keep then
		local overlapped = self:_overlappedPocket(model)
		while overlapped do
			self:DepleteAPocket(overlapped)
			overlapped = self:_overlappedPocket(model)
		end
	elseif self:_overlappedPocket(model) then
		model:Destroy()
		return nil
	end

	-- Held where it is put. The rock it sits in is only on the clients now, so
	-- on the server there is nothing under a pocket to stop it falling.
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
		end
	end
	-- What it holds, for every client to write on it (PocketLabelController):
	-- what is left, kept up to date as it drains (PetrolPocket:Drain), and
	-- what it started with. Set before it goes in, so it arrives with it.
	model:SetAttribute("Petrol", volume)
	model:SetAttribute("PetrolMax", volume)
	model.Parent = GetPocketsFolder()

	_counter += 1
	local id = tostring(_counter)
	model.Name = id
	local pocket = PetrolPocket.new(id, model, volume)

	self._pockets[id] = pocket
	return pocket
end

--[=[
	Whether a blast at `position`, `radius` across, reaches any pocket: within
	that of its middle, out to its widest side. For the tutorial, which takes
	a blast reaching one for the oil found.
]=]
function PetrolService:IsPocketNear(position: Vector3, radius: number): boolean
	for _, pocket in self._pockets do
		local model = pocket._model
		if model and model.Parent then
			local extents = model:GetExtentsSize()
			local reach = radius + math.max(extents.X, extents.Y, extents.Z) / 2
			if (model:GetPivot().Position - position).Magnitude <= reach then
				return true
			end
		end
	end
	return false
end

function PetrolService:ConnectPocket(id)
	if self._hoseByPocket[id] then
		return self._hoseByPocket[id] -- already connected to a hose
	end

	local taken = {}
	for _, hose in self._hoseByPocket do
		taken[hose] = true
	end

	-- The first free hose
	local freeHose = nil
	for hoseNumber = 1, self:_hoses() do
		local key = HOSE_SET .. ":" .. hoseNumber
		if not taken[key] then
			freeHose = key
			break
		end
	end
	if not freeHose then
		return
	end

	self._hoseByPocket[id] = freeHose
	table.insert(self._activePockets, id)
	self:_publishHose(id)
	return freeHose
end

--[=[
	Writes which hose is on pocket `id` onto its model, as the Hose attribute
	(nil when none). Every client draws the pipes from this -- the players
	already here and the ones who join later -- so a hose is the same for
	everyone, whoever connected it.
]=]
function PetrolService:_publishHose(id)
	local pocket = self._pockets[id]
	local model = pocket and pocket._model
	if model and model.Parent then
		model:SetAttribute("Hose", self._hoseByPocket[id])
	end
end

function PetrolService:DisconnectPocket(id)
	if not self._hoseByPocket[id] then
		return
	end
	self._hoseByPocket[id] = nil
	self:_publishHose(id)

	local t = table.find(self._activePockets, id)
	if t then
		table.remove(self._activePockets, t)
	end

	return true
end

function PetrolService:DepleteAPocket(id)
	if self._pockets[id] == nil then
		return
	end

	self:DisconnectPocket(id)
	self._pockets[id]:Deplete()
	self._pockets[id] = nil
	--depleted:FireAll()
end

function PetrolService:CanAddPetrol(amount)
	if self._tankPetrol == self._tankCapacity then
		return false
	end

	return true
end

function PetrolService:_setTankPetrol(value)
	self._tankPetrol = math.floor(value * 100) / 100
	workspace:SetAttribute("TankPetrol", self._tankPetrol)
end

-- Takes everything out of the tank (the train hauls it away) and returns the amount
function PetrolService:EmptyTank()
	local amount = self._tankPetrol
	self:_setTankPetrol(0)
	return amount
end

function PetrolService:AddPetrol(amount)
	self:_setTankPetrol(math.min(self._tankCapacity, self._tankPetrol + amount))
end

function PetrolService:RemovePetrol(amount)
	if self._tankPetrol == 0 then
		return nil
	end

	local removed = math.min(amount, self._tankPetrol)
	self:_setTankPetrol(self._tankPetrol - removed)

	return removed
end

function PetrolService:onStart()
	RunService.Heartbeat:Connect(Profiler.wrap("Petrol.Regen", function(dt)
		self:_regenerate(dt)
	end))

	Clock(1, function()
		if next(self._hoseByPocket) == nil then
			return
		end

		if self:CanAddPetrol(0) == false then
			return
		end

		-- Every pocket at the same power: Init plus the drill's
		local power = self:_totalPower()
		for i = #self._activePockets, 1, -1 do
			local pocketId = self._activePockets[i]

			if power > 0 then
				if self._pockets[pocketId]:Drain(power) then --returns true if its drained
					self:DepleteAPocket(pocketId)
				elseif self:CanAddPetrol(power) then
					-- Placed totems add their Petrol percent to what each pocket
					-- gives, without draining the pocket any faster
					self:AddPetrol(TotemsService:Apply("Petrol", power))
				end
			end
		end
	end)

	-- Which drill and pipes buttons are out
	self:_showDrillButtons()

	connectPipe:OnRequest(function(user, id)
		local player = toPlayer(user)
		local hose = self:ConnectPocket(id)
		if hose then
			replicatedConnectPipe:FireExcept(player, hose, id)
			self.PocketConnected:Fire(player, id)
		else
			self.ConnectRefused:Fire(player, id)
		end
		return hose
	end)
	disconnectPipe:OnRequest(function(user, id)
		local player = toPlayer(user)
		-- Held on through the tutorial (TutorialService), its oil the barrel's
		-- that pays for the fences
		if workspace:GetAttribute("TutorialLockHose") == true then
			return nil
		end
		local hose = self:DisconnectPocket(id)
		if hose then
			replicatedDisconnectPipe:FireExcept(player, id)
		end
		return hose
	end)
end

--[=[
	Takes hitpoints off the tank, and reports whether it is still standing.

	Routed through here rather than written straight onto the workspace attribute
	the clients read, because the attribute is a mirror: _tankCurrentHP is the
	real figure, and an upgrade writing both from a field the wave had silently
	been editing round would undo every hit the night landed.
]=]
function PetrolService:DamageTank(damage: number): boolean
	if self._tankCurrentHP <= 0 then
		return false
	end

	-- Freshly rebuilt: hits land, but take nothing off
	if os.clock() < self._tankImmuneUntil then
		return true
	end

	self._tankCurrentHP = math.max(self._tankCurrentHP - damage, 0)
	workspace:SetAttribute("CurrentHP", self._tankCurrentHP)

	if self._tankCurrentHP > 0 then
		return true
	end

	-- Announced from inside the guard above, so it can only ever fire once
	-- however many zombies are swinging at the tank on the tick it falls
	self.TankDestroyed:Fire()

	return false
end

--[=[
	Mends the tank, one hitpoint at a time.

	Regen is per minute but given back a point at a time, evenly spaced, rather
	than in one lump each minute -- so the bar creeps up steadily. A part-point
	is carried over between frames until it makes a whole one.

	Nothing while the tank is full, and nothing once it has been destroyed:
	TankDestroyed has fired and the run is over.
]=]
function PetrolService:_regenerate(dt: number)
	if self._tankRegen <= 0 or self._tankCurrentHP <= 0 or self._tankCurrentHP >= self._tankHP then
		self._regenProgress = 0
		return
	end

	self._regenProgress += dt * self._tankRegen / 60
	if self._regenProgress < 1 then
		return
	end

	local whole = math.floor(self._regenProgress)
	self._regenProgress -= whole

	self._tankCurrentHP = math.min(self._tankCurrentHP + whole, self._tankHP)
	workspace:SetAttribute("CurrentHP", self._tankCurrentHP)
end

--[=[
	The Rebuild product: the tank back to full hitpoints, and untouchable for
	`immunity` seconds so whatever is still standing round it cannot knock it
	straight back down. Works on a destroyed tank as well as a damaged one --
	with hitpoints again, it can be destroyed (and TankDestroyed fire) again.

	TankImmuneUntil, in server time, lets clients show the immunity.
]=]
function PetrolService:RebuildTank(immunity: number)
	self._tankCurrentHP = self._tankHP
	self._regenProgress = 0
	self._tankImmuneUntil = os.clock() + immunity
	workspace:SetAttribute("CurrentHP", self._tankCurrentHP)
	workspace:SetAttribute("TankImmuneUntil", workspace:GetServerTimeNow() + immunity)
end

--[=[
	The drill, the hoses and the tank as they are when a server starts, for
	the tutorial that follows the cutscene on the same server
	(CutsceneService): the drill at its starting level, the hoses at none
	bought, the tank at level 0 -- its capacity, hitpoints and mending --
	empty, whole and not immune. Every hose taken off its pocket first (none
	are on in the cutscene). Every client rebuilds each at its level
	(IncreaseDrillModel, IncreasePipeLevel, IncreaseTankStorage, and the level
	attributes, written first).
]=]
function PetrolService:ResetForTutorial()
	local connected = {}
	for id in self._hoseByPocket do
		table.insert(connected, id)
	end
	for _, id in connected do
		if self:DisconnectPocket(id) then
			replicatedDisconnectPipe:FireAll(id)
		end
	end

	self._drillLevel = DRILL_START_LEVEL
	self._pipeLevel = 0
	self:_publishDrill()
	self:_publishHoses()

	self._tankStorageLevel = 0
	self._tankCapacity = TankStorageConfig.Init
	self._tankHP = TankStorageConfig.InitHP
	self._tankCurrentHP = TankStorageConfig.InitHP
	self._tankRegen = TankStorageConfig.InitRegen or 0
	self._regenProgress = 0
	self._tankImmuneUntil = 0
	workspace:SetAttribute("TankCapacity", self._tankCapacity)
	workspace:SetAttribute("TankStorageLevel", self._tankStorageLevel)
	workspace:SetAttribute("CurrentHP", self._tankCurrentHP)
	workspace:SetAttribute("MaxHP", self._tankHP)
	workspace:SetAttribute("TankRegen", self._tankRegen)
	workspace:SetAttribute("TankImmuneUntil", nil)
	self:_setTankPetrol(0)

	increaseDrillModel:FireAll(DRILL, self._drillLevel)
	increasePipeLevel:FireAll(HOSE_SET, self._pipeLevel)
	increaseTankStorageModel:FireAll(self._tankStorageLevel)
end

function PetrolService:GetTankHP(): number
	return self._tankCurrentHP
end

function PetrolService:onInit()
	self.TankDestroyed = Signal.new()

	GetPocketsFolder()
	workspace:SetAttribute("TankPetrol", self._tankPetrol)
	workspace:SetAttribute("TankCapacity", self._tankCapacity)
	workspace:SetAttribute("CurrentHP", self._tankCurrentHP)
	workspace:SetAttribute("MaxHP", self._tankHP)
	workspace:SetAttribute("TankRegen", self._tankRegen)
	workspace:SetAttribute("TankStorageLevel", self._tankStorageLevel)
	-- The drill, there from the start
	self:_publishDrill()
	self:_publishHoses()
end

return PetrolService
