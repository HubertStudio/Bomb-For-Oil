--!nonstrict

--[=[
	The tycoon's upgrades and unlocks, bought from panels (the user, 11-16:
	"change from the tycoon button system to a GUI Panel system for upgrades
	and for unlocks").

	Every marker the server tags TycoonButton (workspace.Buttons: the drill,
	the hoses, the tank, the train, the grinder, the barracks, each defence)
	gets a panel standing over it, turned the way the marker is
	(UpgradePanel): what buying its next level gives, row by row, what it
	costs, and a button that buys it -- clicked, or tapped. Nothing is stood
	on any more.

	Its button is all there is to press, as on the boards drawn on the
	buildings: no prompt, no outline, no hold on the sign (the user, 11-29:
	"dont activate the highlight/proximity system for upgrade panels, it
	should work exaclty like the ones on drills and hoses"; it was held on,
	the look-and-hold way, since 11-16). No model of the next level stands
	behind it any more (the user, 11-29: "now remove the showcase model");
	TycoonShowcase is still what reads a building's level.

	The rest is as it was with the buttons:
	  - a purchase is the Tycoon.Upgrade request, and its answer the level
	    bought; other players' purchases come as ReplicateUpgrade
	  - the panel's button is dark while the money is short (the price red) or
	    while the last level-up still plays (UpgradeLock); pressed then, it says
	    why
	  - an upgrade coming into reach is said once (updateButton)
	  - at the last level the panel goes
	  - the hoses' panel is out of sight while new hoses arrive
	    (MiningController.onPipesUpgrading)
	  - the hoses' first level is free while the tutorial shows the way to it
	    (FREE_PIPE_ATTRIBUTE): its board says FREE, and it is not announced

	The drill's, the hoses' and the tank's panels are drawn on the building
	itself, on its model's UpgradePanel parts (ModelUpgradePanel, ON_MODEL),
	and while they are, the sign is put away. A model with no such part still
	has the sign.

	In the Cutscene place every upgrade is set up again as its cutscene gives
	way to the tutorial (_rebuild): the cutscene has every building at its
	top, and the tutorial starts them again from their first levels.
]=]

local notifyAlert = shared("notifyAlert")
local notifyInfo = shared("notifyInfo")
local notifyAchievement = shared("notifyAchievement")
local notifyError = shared("notifyError")
local Observers = shared("Observers")
local Trove = shared("Trove")
local Net = shared("Net")

local ns = Net.Client("Tycoon")
local upgrade = ns:Rpc("Upgrade")

local replicateUpgrade = ns:Event("ReplicateUpgrade")
local replicateUnlock = ns:Event("UnlockButton")

local DictionaryTycoon = shared("DictionaryTycoon")
local defenceLevelPrice = shared("defenceLevelPrice")
local UpgradeLock = shared("UpgradeLock")
local TycoonShowcase = shared("TycoonShowcase")
local MiningController = shared("MiningController")
local UpgradePanel = shared("UpgradePanel")
local ModelUpgradePanel = shared("ModelUpgradePanel")
local upgradeBenefits = shared("upgradeBenefits")
local barracksBoost = shared("barracksBoost")
local BarracksBoostConfig = shared("BarracksBoostConfig")
local OnboardingPhase = shared("OnboardingPhase")
local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer

-- How long a press keeps its panel locked after the server says yes. The
-- level-up animation takes the lock over when its event arrives, which is
-- moments behind the reply; this covers the gap so the button does not light
-- up for a frame in between.
local PRESS_LOCK_GRACE = 0.5

-- Seconds after joining in which affordable upgrades are noted, not announced
local JOIN_QUIET = 5
-- Seconds after starting before an upgrade drawn on its building, with no
-- marker in workspace.Buttons, is set up on its own (_withoutMarker): the
-- markers that are there come in first
local MARKERLESS_AFTER = 2
-- Seconds an upgrade brought by an unlock (the next defence) is kept quiet for
local ARRIVAL_QUIET = 10
-- The hoses' upgrade, and what is on the local player while the tutorial
-- shows them the way to it: its first level theirs for nothing then
-- (TutorialService's _watchPipes, PetrolService's _pipePrice -- the user,
-- 12-09: "you should make the first update of the hoses when showing it to
-- you, free")
local PIPES_UPGRADE = "UpgradePipes1"
local FREE_PIPE_ATTRIBUTE = "TutorialFreePipe"

-- Markers whose sign is not a tycoon upgrade's: sold for Robux by a
-- controller of their own, left alone here even if tagged TycoonButton
local SOLD_ELSEWHERE = {
	-- TeslaTowerController's gold sign
	UpgradeTeslaTower = true,
}

-- The upgrades that take their building out of level 0 -- an unlock -- before
-- they upgrade it: the defences, and the grinding machine
local UNLOCKED_DEFENCES = {
	UpgradeGrindingMachine = true,
	UpgradeFence = true,
	UpgradeTrap = true,
	UpgradeArcherTower = true,
	UpgradeCanon = true,
	UpgradeMortar = true,
	UpgradeMachineGun = true,
}

-- Panels whose rows read another building's level, drawn again when it changes
local READS = {
	-- MAX PUMPING: through every hose that is out
	UpgradeDrill1 = { "NumberOfPipes1" },
	-- MAX PUMPING: at the drill's rate
	UpgradePipes1 = { "DrillLevel1" },
	-- GRID LINES: as many as the grid has now (BarracksService)
	UpgradeBarracks = { "GridLines" },
}
-- A defence's card: the barracks boost its kind gets in this round, and
-- whose it is (barracksBoost) -- drawn again as players come and go
for _, defence in BarracksBoostConfig.Defences do
	local name = "Upgrade" .. defence.Id
	local reads = READS[name] or {}
	for _, attribute in barracksBoost.attributes(defence.Id) do
		table.insert(reads, attribute)
	end
	READS[name] = reads
end

-- Panels drawn on their building itself, on the UpgradePanel parts of its
-- model (ModelUpgradePanel): the marker the model is built in, by its name
-- or its tag. The marker, not the model: it stays while the model is swapped.
local ON_MODEL = {
	-- DrillController builds the drill inside its marker
	UpgradeDrill1 = "DrillModel1",
	-- MiningController builds the hose machine on the marker tagged Hoses
	-- (whose name, "Hoses", is too common to look up by)
	UpgradePipes1 = { tag = "Hoses" },
	-- PetrolController builds the tank on the marker tagged PetrolTankModel
	UpgradeStorage = { tag = "PetrolTankModel" },
}

-- Of those, the ones drawn on the front of each UpgradePanel part only -- the
-- face turned out of the model -- not on its back as well (the user, 12-04:
-- "for drill hoses and oil tank, on the UpgradePanel put the button only at
-- the front side, not also the backside of the upgrade panel"; "and for the
-- drills?"): the hoses' and the tank's. The drill's is drawn on both sides
-- again (12-07: "the drill upgrade panel button should be on both sides of
-- the upgradepanel").
local FRONT_ONLY = {
	UpgradePipes1 = true,
	UpgradeStorage = true,
}

--[=[
	How an unlock is named in its achievement: a defence as the kind of thing
	now on offer ("Fences"), and the grinder as the one machine ("the
	Grinder").
]=]
local function unlockedName(name: string, building: string): string
	building = string.gsub(building, "%s+$", "")
	if name == "UpgradeGrindingMachine" then
		return "the " .. building
	end
	if string.sub(building, -1) == "s" then
		return building
	end
	return building .. "s"
end

-- "$250", or "$12.50" for a price with cents
local function formatPrice(price: number): string
	if price % 1 == 0 then
		return ("$%d"):format(price)
	end
	return ("$%.2f"):format(price)
end

local TycoonController = {
	_models = {},
	_trove = {},
	-- [name] = the markers tagged TycoonButton standing for it, [marker] =
	-- what takes its sign down (_addSign), and what takes the upgrade's
	-- set-up down once the last of them goes; and, for one drawn on its
	-- building with none (_withoutMarker), what takes that set-up down
	_markers = {},
	_markedDown = {},
	_markerless = {},
	_dollars = 11111110,
	_dictionary = {},
}

function TycoonController:updateButton(value)
	-- The upgrades just come within reach, whatever brought them there: the
	-- money going up, a level-up finishing, a new panel appearing. Each
	-- panel's level is said once ([name] = the price already said), and
	-- nothing in the first JOIN_QUIET seconds, while the panels are still
	-- arriving on joining -- only noted, so they are not said later either.
	local dollars = tonumber(value) or 0
	local firstLook = os.clock() < (self._quietUntil or math.huge)
	self._affordableSaid = self._affordableSaid or {}
	local newlyAffordable = {}

	for i, v in self._models do
		local price = tonumber(v._price)
		if v._buying then
			-- Bought and not answered yet: said once the purchase has been,
			-- so its achievement or level-up comes first
			continue
		elseif price and not v._maxed and dollars >= price then
			if self._affordableSaid[i] ~= price then
				self._affordableSaid[i] = price
				-- Noted, not said, for one that appeared because of an unlock
				-- this player just made -- the next defence -- after its
				-- achievement
				local unlockedAt = self._unlockPressedAt
				local cameWithUnlock = unlockedAt ~= nil
					and v._arrivedAt ~= nil
					and v._arrivedAt >= unlockedAt
					and os.clock() < unlockedAt + ARRIVAL_QUIET
				-- Nor one that costs nothing: the tutorial is saying so
				if not cameWithUnlock and not firstLook and price > 0 then
					table.insert(newlyAffordable, i)
				end
			end
		else
			self._affordableSaid[i] = nil
		end
	end

	for i, v in self._models do
		local price = tonumber(v._price)
		local affordable = price ~= nil and dollars >= price
		local locked = UpgradeLock.isLocked(i)
		-- Bought, when pressed: affordable and not mid level-up
		v._active = affordable and not locked and not v._maxed

		for _, panel in v._panels do
			panel:SetPrice(price)
			panel:SetState(affordable, locked)
		end
		if v._mount and not v._maxed then
			v._mount:SetPrice(price)
			v._mount:SetState(affordable, locked)
		end
	end

	-- One or two by name; more than that, in a word
	local count = #newlyAffordable
	if count >= 3 then
		notifyAlert("New tycoon upgrades are available! Check the panels.")
	elseif count == 2 then
		notifyAlert(
			("You can afford %s and %s!"):format(self:_titleFor(newlyAffordable[1]), self:_titleFor(newlyAffordable[2]))
		)
	elseif count == 1 then
		notifyAlert(("You can afford %s!"):format(self:_titleFor(newlyAffordable[1])))
	end
end

--[=[
	What `name`'s upgrade is called: its config's Title, and "Unlock" rather
	than "Update" for a defence still to be unlocked. In the alerts and the
	achievements.
]=]
function TycoonController:_titleFor(name: string): string
	local entry = self._models[name]
	local title = self._dictionary[name] and self._dictionary[name].Title or name
	title = string.gsub(title, "%s+$", "")

	-- "Unlock Fence" rather than "Update Fence"
	if entry and self:_isUnlocking(name) then
		local building = string.gsub(string.gsub(title, "^Update%s+", ""), "%s+$", "")
		title = "Unlock " .. building
	end

	return title
end

--[=[
	Whether buying `name` unlocks its building rather than upgrading it: a
	defence (or the grinder) still at level 0 is being unlocked.
]=]
function TycoonController:_isUnlocking(name: string): boolean
	local entry = self._models[name]
	if not (UNLOCKED_DEFENCES[name] and entry) then
		return false
	end
	-- Whichever is further on: the entry's own count is updated the moment
	-- the purchase is answered, before the building's level replicates
	local level = math.max(TycoonShowcase.CurrentLevel(name) or 0, tonumber(entry._level) or 0)
	return level < 1
end

function TycoonController:onInit()
	self._quietUntil = os.clock() + JOIN_QUIET
	for name, module in DictionaryTycoon do
		self._dictionary[name] = shared(module)
	end

	Observers.observeAttribute(workspace, "Dollars", function(value)
		self._dollars = tonumber(value)
		self:updateButton(value)
	end)
	-- The hoses' first free, or not any more: priced again
	LocalPlayer:GetAttributeChangedSignal(FREE_PIPE_ATTRIBUTE):Connect(function()
		local entry = self._models[PIPES_UPGRADE]
		if entry and not entry._maxed then
			entry._price = self:_priceOf(PIPES_UPGRADE, (tonumber(entry._level) or 0) + 1)
			self:updateButton(workspace:GetAttribute("Dollars"))
		end
	end)
end

--[=[
	Says why `name`'s panel cannot buy right now (its button is dark): still
	levelling up from the last purchase, or not enough money for the next
	level. Both are on show here -- the lock and Dollars -- so no one has to ask.
]=]
function TycoonController:_explainRefusal(name: string)
	local entry = self._models[name]
	if not entry or entry._maxed then
		return
	end
	if UpgradeLock.isLocked(name) then
		notifyError("Wait, it's still upgrading!")
		return
	end
	local price = tonumber(entry._price)
	local dollars = tonumber(workspace:GetAttribute("Dollars")) or 0
	if price and dollars < price then
		notifyError(("Not enough money! It costs %s."):format(formatPrice(price)))
	end
end

--[=[
	The panel's button, pressed: `name` bought for the local player if it can
	be right now, else told why not.
]=]
function TycoonController:_tryUpgrade(name: string)
	local entry = self._models[name]
	if not entry or entry._maxed or entry._hidden then
		return
	end
	if not entry._active then
		self:_explainRefusal(name)
		return
	end
	self:_requestUpgrade(name)
end

--[=[
	The panel `name` ("UpgradeFence") bought from somewhere other than its own
	button -- the barracks' defence map (BarracksViewController) -- exactly as
	its button buys it: the same checks, a refusal said the same way, the same
	answer and the panel kept in step with it. False when there is no such
	panel to buy from yet: not revealed (its unlock order), or not in the place.
]=]
function TycoonController:Buy(name: string): boolean
	local entry = self._models[name]
	if not entry or entry._hidden then
		return false
	end
	self:_tryUpgrade(name)
	return true
end

--[=[
	Asks the server to level `name` up, and keeps its panel in step with the
	answer.
]=]
function TycoonController:_requestUpgrade(name: string)
	local entry = self._models[name]
	if not entry then
		return
	end

	-- Locked from the press, not from when the animation starts: the reply is
	-- on its way back, and the panel must not take a second press meanwhile
	local release = UpgradeLock.hold(name)

	-- Held out of the affordable alert until the answer is in (updateButton)
	entry._buying = true

	-- Named before the purchase: "Unlock Fence" becomes "Update Fence" after it
	local title = self:_titleFor(name)
	local unlocking = string.match(title, "^Unlock%s") ~= nil
	local building = string.gsub(string.gsub(title, "^Update%s+", ""), "^Unlock%s+", "")

	-- An unlock brings the next panel with it (the next defence): whatever
	-- arrives from here is not announced as affordable (updateButton). From the
	-- press, since the new panel can turn up before the answer does.
	local pressedAt = os.clock()
	if unlocking then
		self._unlockPressedAt = pressedAt
	end
	local function unlockRefused()
		if unlocking and self._unlockPressedAt == pressedAt then
			self._unlockPressedAt = nil
		end
	end

	upgrade
		:Request(name)
		:andThen(function(success)
			if success then
				task.delay(PRESS_LOCK_GRACE, release)
			else
				release()
			end

			if success then
				-- The level it is now at comes back as the answer
				local maxLevel = self._dictionary[name].MaxLevel
				local level = tonumber(success)
				if unlocking or level == 0 then
					notifyAchievement(("You have unlocked %s!"):format(unlockedName(name, building)))
				elseif level and level == maxLevel then
					notifyInfo(("%s upgraded to max level!"):format(building))
				elseif level then
					notifyInfo(("%s upgraded to level %d!"):format(building, level))
				else
					notifyInfo(("%s upgraded!"):format(building))
				end

				entry._buying = nil
				if not level then
					self:updateButton(workspace:GetAttribute("Dollars"))
					return
				end
				-- On to the level after this one -- or gone, at the top
				self:_setLevel(name, level)
				if entry._maxed then
					return
				end

				-- Having just bought it, its next level being affordable is not
				-- news: noted as said, whatever was bought -- but only if it is
				-- affordable now. Out of reach, it is said once the money for it
				-- comes in, like any other.
				local nextPrice = tonumber(entry._price)
				local dollars = tonumber(workspace:GetAttribute("Dollars")) or 0
				if self._affordableSaid and nextPrice and dollars >= nextPrice then
					self._affordableSaid[name] = nextPrice
				end

				self:updateButton(workspace:GetAttribute("Dollars"))
			else
				entry._buying = nil
				unlockRefused()
				self:updateButton(workspace:GetAttribute("Dollars"))
				notifyError("You can't buy this upgrade right now!")
			end
		end)
		:catch(function(err)
			entry._buying = nil
			unlockRefused()
			release()
			warn("Request failed:", err)
		end)
end

--[=[
	What buying `name`'s `level` costs: a defence's first level is its unlock,
	priced by the barracks; any other level, and anything that is not a
	defence, by its own config (defenceLevelPrice -- the same sum the server
	charges). Nil past the last level.
]=]
function TycoonController:_priceOf(name: string, level: number): number?
	-- The hoses' first, free while the tutorial shows the way to it
	if name == PIPES_UPGRADE and level == 1 and LocalPlayer:GetAttribute(FREE_PIPE_ATTRIBUTE) == true then
		return 0
	end
	local defence = if string.sub(name, 1, 7) == "Upgrade" then string.sub(name, 8) else nil
	return defenceLevelPrice.of(defence, self._dictionary[name], level)
end

--[=[
	`name` now stands at `level`: its next level's price, and its panel saying
	what that one gives -- or, at the top, the panel gone.
]=]
function TycoonController:_setLevel(name: string, level: number)
	local entry = self._models[name]
	if not entry or entry._maxed then
		return
	end
	local config = self._dictionary[name]
	local maxLevel = config and config.MaxLevel
	local nextPrice = self:_priceOf(name, level + 1)
	-- At the top, or past it where the config has no next level to price
	if (maxLevel and level >= maxLevel) or not nextPrice then
		self:handleMaxLevel(name)
		return
	end
	entry._price = nextPrice
	if entry._level ~= level or not entry._described then
		entry._level = level
		self:_describe(name)
	end
end

--[=[
	What buying the level after the one `name` stands at gives, on its
	panels and their walk-up cards.
]=]
function TycoonController:_describe(name: string)
	local entry = self._models[name]
	-- The signs or the board on the building: one with no marker has only the
	-- board (_withoutMarker)
	if not (entry and (next(entry._panels) ~= nil or entry._mount)) or entry._maxed then
		return
	end
	entry._described = true
	local level = tonumber(entry._level) or 0
	local info = upgradeBenefits.describe(name, self._dictionary[name], level)
	for _, panel in entry._panels do
		panel:SetInfo(info)
	end
	if entry._mount then
		entry._mount:SetInfo(info)
	end
end

--[=[
	`name`'s panel drawn on its building now (ModelUpgradePanel), or no longer:
	its signs put away while it is -- or back for a model with no
	UpgradePanel part.
]=]
function TycoonController:_setMounted(name: string, mounted: boolean)
	local entry = self._models[name]
	if not entry or entry._mounted == mounted then
		return
	end
	entry._mounted = mounted
	if not entry._hidden then
		for _, panel in entry._panels do
			panel:SetShown(not mounted)
		end
	end
	-- Painted again as it stands now
	self:updateButton(workspace:GetAttribute("Dollars") or 0)
end

--[=[
	At the last level there is nothing left to buy, so the panel goes
	altogether. The entry stays, marked, so nothing
	still running for it (the hoses settling) tries to bring the panel back.
]=]
function TycoonController:handleMaxLevel(id)
	local entry = self._models[id]
	if not entry or entry._maxed then
		return
	end
	entry._maxed = true
	entry._active = false

	for _, panel in entry._panels do
		panel:Destroy()
	end
	table.clear(entry._panels)
	-- One drawn on the building stays, saying MAX: the part it is on is part
	-- of the model
	if entry._mount then
		entry._mount:SetMaxed(upgradeBenefits.title(id, self._dictionary[id]))
	end
	if self._trove[id] then
		self._trove[id]:Destroy()
		self._trove[id] = nil
	end
end

--[=[
	`name` drawn on its building (ON_MODEL), set up with no marker of its own
	-- the user, 12-02: "i dont need it for models that have UpgradePanel
	inside it": the board on the building is the whole of it, no sign. Not
	while a marker tagged TycoonButton stands for it: that one's set-up has
	the board as well.
]=]
function TycoonController:_withoutMarker(name: string)
	-- Nothing set up while everything is being taken down (_rebuild)
	if self._rebuilding or not ON_MODEL[name] or self._markers[name] or self._markerless[name] or not self._dictionary[name] then
		return
	end
	self._markerless[name] = self:_addUpgrade(name, nil)
end

--[=[
	`name`'s upgrade set up: its entry and the board on its building
	(ON_MODEL). Its signs, one on each of its markers in workspace.Buttons,
	are added after (_addSign); `model` is the first of them, nil for one
	drawn on its building alone. Hands back what takes it all down.
]=]
function TycoonController:_addUpgrade(name: string, model: Model?): () -> ()
	-- A marker still standing in the map for an upgrade that no longer exists
	-- -- UpgradeTankHP, merged into UpgradeStorage -- is left alone rather than
	-- built from a config that is not there
	if not self._dictionary[name] then
		if model then
			warn(
				("TycoonController: '%s' is not an upgrade any more -- delete its marker from the map"):format(
					model:GetFullName()
				)
			)
		end
		return function() end
	end

	-- Already at its last level, for a player joining after it got there:
	-- no panel, as there was none for everyone who saw it happen
	local startLevel = TycoonShowcase.CurrentLevel(name) or 0
	local maxLevel = self._dictionary[name].MaxLevel
	if maxLevel and startLevel >= maxLevel then
		-- One drawn on its building says MAX there instead
		if not ON_MODEL[name] then
			return function() end
		end
		local maxed = ModelUpgradePanel.new(ON_MODEL[name], function() end, nil, { outwardOnly = FRONT_ONLY[name] })
		maxed:SetMaxed(upgradeBenefits.title(name, self._dictionary[name]))
		return function()
			maxed:Destroy()
		end
	end

	local entry = {
		-- [marker] = its sign (_addSign)
		_panels = {},
		_level = startLevel,
		_price = self:_priceOf(name, startLevel + 1),
		_active = false,
		-- When it came into the world: one brought by an unlock just made is
		-- not announced as affordable (updateButton)
		_arrivedAt = os.clock(),
	}
	self._models[name] = entry
	self._trove[name] = Trove.new()

	-- Drawn on its building, while the model there has UpgradePanel parts:
	-- the sign and the rest put away then (_setMounted)
	if ON_MODEL[name] then
		entry._mount = ModelUpgradePanel.new(ON_MODEL[name], function()
			self:_tryUpgrade(name)
		end, function(has)
			self:_setMounted(name, has)
		end, { outwardOnly = FRONT_ONLY[name] })
	end

	self:_describe(name)

	-- On whenever the building's level changes, however it changed
	local levelAttribute = TycoonShowcase.LevelAttribute(name)
	if levelAttribute then
		self._trove[name]:Connect(workspace:GetAttributeChangedSignal(levelAttribute), function()
			local level = TycoonShowcase.CurrentLevel(name)
			if level then
				self:_setLevel(name, level)
			end
			if not entry._maxed then
				self:updateButton(workspace:GetAttribute("Dollars") or 0)
			end
		end)
	end
	-- And whenever what its rows read off another building does
	for _, attribute in READS[name] or {} do
		self._trove[name]:Connect(workspace:GetAttributeChangedSignal(attribute), function()
			self:_describe(name)
		end)
	end

	-- Painted as it stands right now -- buyable or not -- rather than left
	-- as it was built until the money next changes
	self:updateButton(workspace:GetAttribute("Dollars") or 0)

	return function()
		local current = self._models[name]
		-- The panels go too. The server hides an upgrade by taking its tag
		-- away -- the drill's until it is the next one -- and left behind it
		-- stood there as if it could still be bought. Its signs are gone by
		-- now (each with its marker), but for any left over
		if current then
			for _, panel in current._panels do
				panel:Destroy()
			end
			table.clear(current._panels)
		end
		if current and current._mount then
			current._mount:Destroy()
			current._mount = nil
		end
		if self._models[name] == current then
			self._models[name] = nil
		end
		if self._trove[name] then
			self._trove[name]:Destroy()
			self._trove[name] = nil
		end
	end
end

--[=[
	A sign for `name` on `model`, one of its markers in workspace.Buttons. An
	upgrade may have several markers, each with its own sign, all alike and
	all buying the one upgrade (the user, 12-03: "i have 2 UpgradBarracks
	button, tehy should both work", as the drill's two boards do). None for
	an upgrade with no entry -- gone from the configs, or at its last level.
	Hands back what takes it down.
]=]
function TycoonController:_addSign(name: string, model: Model): () -> ()
	local entry = self._models[name]
	if not entry or entry._maxed then
		return function() end
	end

	-- The marker's see-through pad, when it has one: the button covered it,
	-- the panel stands over it, so it is out of sight on this client
	local markerPart = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
	if markerPart then
		markerPart.LocalTransparencyModifier = 1
	end

	local panel = UpgradePanel.new(model, function()
		self:_tryUpgrade(name)
	end)
	entry._panels[model] = panel
	-- Put away as the others are: while the board on the building is drawn,
	-- or the new hoses settle
	if entry._mounted or entry._hidden then
		panel:SetShown(false)
	end
	self:_describe(name)
	self:updateButton(workspace:GetAttribute("Dollars") or 0)

	return function()
		-- Already gone with the rest at the last level (handleMaxLevel)
		if entry._panels[model] == panel then
			entry._panels[model] = nil
			panel:Destroy()
		end
		if markerPart then
			markerPart.LocalTransparencyModifier = 0
		end
	end
end

--[=[
	Every marker tagged TycoonButton, as it comes and goes: the first of an
	upgrade's markers sets the upgrade up, and each of them has a sign. Hands
	back what stops watching, taking each of them down.
]=]
function TycoonController:_observeMarkers(): () -> ()
	return Observers.observeTag("TycoonButton", function(model)
		local name = model.Name
		if SOLD_ELSEWHERE[name] then
			return function() end
		end

		-- The first of its markers sets the upgrade up; every one has a sign
		local markers = self._markers[name]
		if not markers then
			markers = {}
			self._markers[name] = markers
			-- Shown without a marker till now (_withoutMarker): this one's
			-- set-up has the board on the building as well
			local markerless = self._markerless[name]
			if markerless then
				self._markerless[name] = nil
				markerless()
			end
			self._markedDown[name] = self:_addUpgrade(name, model)
		end
		markers[model] = self:_addSign(name, model)

		return function()
			local removeSign = markers[model]
			markers[model] = nil
			if removeSign then
				removeSign()
			end
			-- The last of its markers gone: the upgrade's set-up with it
			if next(markers) ~= nil or self._markers[name] ~= markers then
				return
			end
			self._markers[name] = nil
			local takeDown = self._markedDown[name]
			self._markedDown[name] = nil
			if takeDown then
				takeDown()
			end
			-- Drawn on its building, it carries on without its marker
			self:_withoutMarker(name)
		end
	end)
end

--[=[
	Every upgrade set up again, from the levels its building stands at now:
	in the Cutscene place, as its cutscene gives way to the tutorial on the
	same server (onStart). The cutscene has every building at its top
	(CutsceneService:_maxOut), and an upgrade set up at its top is done with
	for good (_addUpgrade, handleMaxLevel), so the tutorial's buildings, put
	back to their first levels under the switch's black, kept boards saying
	MAX LEVEL (the user, 12-08: "the tycoon system all have the max level,
	even if they are lvl 1"). Quiet, as on joining: whatever is within reach
	then is noted, not said (updateButton).
]=]
function TycoonController:_rebuild()
	-- Every marker let go of -- its sign, and its upgrade's set-up with the
	-- last of them -- and nothing set up again meanwhile (_withoutMarker)
	self._rebuilding = true
	local stopMarkers = self._stopMarkers
	self._stopMarkers = nil
	if stopMarkers then
		stopMarkers()
	end
	for name, takeDown in self._markedDown do
		self._markedDown[name] = nil
		takeDown()
	end
	-- Those drawn on their building with no marker
	for name, takeDown in self._markerless do
		self._markerless[name] = nil
		takeDown()
	end
	self._rebuilding = nil
	-- Whatever might be left of any of them
	for _, entry in self._models do
		for _, panel in entry._panels do
			panel:Destroy()
		end
		if entry._mount then
			entry._mount:Destroy()
		end
	end
	for _, trove in self._trove do
		trove:Destroy()
	end
	table.clear(self._models)
	table.clear(self._trove)
	table.clear(self._markers)

	self._affordableSaid = {}
	self._unlockPressedAt = nil
	self._quietUntil = os.clock() + JOIN_QUIET

	-- Set up again: the markers there are (their set-ups deferred, as
	-- observeTag's are), and at once those drawn on their building with none
	-- -- a marker turning up for one of them takes its place (_observeMarkers)
	self._stopMarkers = self:_observeMarkers()
	for name in ON_MODEL do
		self:_withoutMarker(name)
	end
end

function TycoonController:onStart()
	self._stopMarkers = self:_observeMarkers()

	-- Those drawn on their building need no marker: set up on their own,
	-- once whatever markers there are have had their moment to arrive
	task.delay(MARKERLESS_AFTER, function()
		for name in ON_MODEL do
			self:_withoutMarker(name)
		end
	end)

	-- The Cutscene place: everything set up again as its cutscene, with every
	-- building at its top, gives way to the tutorial (_rebuild)
	if OnboardingPhase.isCutscene() then
		local rebuilt = false
		OnboardingPhase.changed(function(phase)
			if not rebuilt and phase ~= OnboardingPhase.CUTSCENE then
				rebuilt = true
				self:_rebuild()
			end
		end)
	end

	-- A level-up starting or finishing darkens a panel's button or lights it
	UpgradeLock.Changed:Connect(function()
		self:updateButton(workspace:GetAttribute("Dollars") or 0)
	end)

	-- The hoses' panel goes out of sight as the new hoses start arriving, and
	-- comes back once they have all settled
	MiningController.onPipesUpgrading:Connect(function(drill, playing)
		local name = "UpgradePipes" .. tostring(drill)
		local entry = self._models[name]
		-- Gone for good at the last level: nothing to hide or bring back
		if not entry or entry._maxed then
			return
		end
		if playing then
			entry._hidden = true
			for _, panel in entry._panels do
				panel:SetShown(false)
			end
			return
		end

		entry._hidden = nil
		-- Not the signs while the panel is drawn on the hose machine itself
		for _, panel in entry._panels do
			panel:SetShown(not entry._mounted)
		end
	end)

	replicateUnlock:On(function(buttonName)
		-- The tag replication and this event travel separate network paths, so
		-- observeTag may not have built the entry yet. Wait for it, otherwise
		-- updateButton runs without the new panel and it stays dark until the
		-- next Dollars change.
		task.spawn(function()
			local deadline = os.clock() + 5
			while not self._models[buttonName] and os.clock() < deadline do
				task.wait()
			end
			self:updateButton(workspace:GetAttribute("Dollars"))
		end)
	end)

	-- Another player's purchase: the level they bought
	replicateUpgrade:On(function(lvl, id)
		local level = tonumber(lvl)
		if not level or not self._models[id] then
			return
		end
		self:_setLevel(id, level)
		if not self._models[id]._maxed then
			self:updateButton(workspace:GetAttribute("Dollars"))
		end
	end)
end

return TycoonController
