--!nonstrict

--[=[
	The light yellow alerts (notifyAlert): things worth knowing that nobody asked
	about.

	  Upgrade    a perk in the upgrade tree has just become affordable -- the
	             bones went up past the price of a family's next level
	  Tank full  the oil tank has just filled up: the drills stop pumping
	  Train      the train has pulled in: oil can be sold while it waits
	  Day/Night  who started the night, called Day, took the call back,
	             skipped a wave or put AUTO-SKIP on or off (one switch for
	             everyone);
	             each wave coming and each wave wiped out, with the wait for
	             the next; and morning, with the bones picked up over the
	             night
	  Tank hit   the tank is taking damage (now and then, not every hit), and
	             once when it gets low
	  Teammates  another player going down, and coming back

	Also says back, in grey (notifyInfo), each perk bought and each totem
	this player puts down, with what it gives; and, as the boss comes out,
	that it is a boss night.

	A few more are said where they happen: a pocket running dry
	(MiningController) and a tycoon button becoming affordable
	(TycoonController).

	Each says so as it happens, never for something already true on joining:
	the first look at everything is taken quietly, and only what changes after
	it is announced.
]=]

local Players = game:GetService("Players")

local InstantSound = shared("InstantSound")
local Meteor = shared("Meteor")
local Observers = shared("Observers")
local isTankFull = shared("isTankFull")
local TotemConfig = shared("TotemConfig")
local notifyAlert = shared("notifyAlert")
local notifyInfo = shared("notifyInfo")
local passHiddenPerks = shared("passHiddenPerks")
local UiDraw = shared("UiDraw")
local Net = shared("Net")

-- The Day/Night button pressed, by anyone: (userId, name, action)
local dayNightPressed = Net.Client("Gameplay"):Event("DayNightPressed")

local LocalPlayer = Players.LocalPlayer

--[=[
	Every family of perks in the tree, and where its current value is to be
	read: the server publishes each as an attribute (UpgradeTreeService and
	the rest), from which the level is found by matching it to the config.
	Every one is published on the Player today; a family published nowhere
	would have its level kept here from this player's own purchases
	(purchasePerk's PerkBought).
]=]
local FAMILIES = {
	{ label = "BulletPower", name = "Bullet Power", config = shared("BulletPowerConfig"), attribute = "BulletPower" },
	{ label = "GunTier", name = "Gun Tier", config = shared("GunTierConfig"), attribute = "GunTier" },
	{ label = "Armour", name = "Armour", config = shared("ArmourConfig"), attribute = "Armour" },
	{ label = "TothemBoost", name = "Totem Boost", config = shared("TothemBoostConfig"), attribute = "TothemBoost" },
	{ label = "ClassBoost", name = "Class Boost", config = shared("ClassBoostConfig"), attribute = "ClassBoost" },
	{ label = "Speed", name = "Speed", config = shared("SpeedConfig"), attribute = "Speed" },
	{ label = "Health", name = "Health", config = shared("HealthConfig"), attribute = "Health" },
	{ label = "Jump", name = "Jump", config = shared("JumpConfig"), attribute = "Jump" },
	{ label = "BombTier", name = "Bomb Tier", config = shared("BombTierConfig"), attribute = "BombTier" },
	{ label = "BombReload", name = "Bomb Reload", config = shared("BombReloadConfig"), attribute = "BombReload" },
	{ label = "BarrelReload", name = "Barrel Reload", config = shared("BarrelReloadConfig"), attribute = "BarrelReload" },
	{ label = "BarrelSize", name = "Barrel Size", config = shared("BarrelConfig"), attribute = "BarrelSize" },
}

-- Families of tiers: each perk named by the tier it gives, as the tree names
-- it (treeSkin) -- the first bomb upgrade is Bomb Tier 2, tier 1 being the one
-- a player starts at -- where every other is named by its level
local TIER_FAMILIES = { GunTier = true, BombTier = true }

-- The tank under attack is said at most this often, in seconds
local TANK_HIT_EVERY = 20
-- Low: below this share of its hitpoints. Said again only once it has been
-- back above TANK_LOW_RESET.
local TANK_LOW = 0.3
local TANK_LOW_RESET = 0.5

-- The night's first wave: the nuclear siren, louder than the catalog plays it
local NIGHT_SIREN = "WaveStart"
local NIGHT_SIREN_VOLUME = 1.8

-- The oil price in its message, in the colours money goes up and down in
-- (UiFadeUp): green above the price before it, red below (the user, 11-21)
local PRICE_UP = UiDraw.Colors.Green
local PRICE_DOWN = UiDraw.Colors.Red

-- `text` in `color`, as a message's rich text (GameHud's toasts)
local function colored(text: string, color: Color3): string
	return ('<font color="#%s">%s</font>'):format(color:ToHex(), text)
end

local AlertsController = {
	-- [label] = level bought on this client, for a family published nowhere
	_bought = {},
	-- [label] = true while that family's next level is affordable
	_affordable = {},
}

-- The level `family` is at: the tier whose value is the one published, or
-- what this client has seen bought where nothing is published
function AlertsController:_levelOf(family): number
	if not family.attribute then
		return self._bought[family.label] or 0
	end

	local holder = if family.onWorkspace then workspace else LocalPlayer
	local value = holder:GetAttribute(family.attribute)
	if type(value) ~= "number" then
		return 0
	end

	local level = 0
	for tier, capacity in family.config.Capacity do
		if capacity.amount == value and tier > level then
			level = tier
		end
	end
	return level
end

-- What `family`'s next perk is called by in the tree: its level, or the tier
-- it gives (TIER_FAMILIES)
function AlertsController:_nextNumber(family): number
	local level = self:_levelOf(family) + 1
	local tier = TIER_FAMILIES[family.label] and family.config.Capacity[level]
	return if tier and type(tier.amount) == "number" then tier.amount else level
end

-- The price of `family`'s next level, or nil when it is maxed out
function AlertsController:_nextPrice(family): number?
	local level = self:_levelOf(family)
	if level >= family.config.MaxLevel then
		return nil
	end
	local tier = family.config.Capacity[level + 1]
	return tier and tier.price
end

--[=[
	Looks again at what can be bought, and says so for any family whose next
	level has just come within reach. `quiet` takes the look without saying
	anything: the first one, on joining.
]=]
function AlertsController:_checkUpgrades(quiet: boolean?)
	local bones = tonumber(LocalPlayer:GetAttribute("Bones")) or 0
	-- The perks just come within reach, by name and number as the tree has
	-- them: "Speed 2", "Bomb Tier 3" (_nextNumber)
	local newlyAffordable = {}

	for _, family in FAMILIES do
		-- Never one a pass of this player's takes out of their tree: Barrel
		-- Reload, with the No Barrel Fill pass (passHiddenPerks)
		local price = if passHiddenPerks.isHidden(family.label) then nil else self:_nextPrice(family)
		local affordable = price ~= nil and bones >= price
		if affordable and not self._affordable[family.label] then
			table.insert(newlyAffordable, ("%s %d"):format(family.name, self:_nextNumber(family)))
		end
		self._affordable[family.label] = affordable or nil
	end

	-- One or two by name; more than that, in a word
	local count = #newlyAffordable
	if quiet or count == 0 then
		return
	elseif count >= 3 then
		notifyAlert("New upgrades are available in the upgrade tree!")
	elseif count == 2 then
		notifyAlert(("You can buy %s and %s in the upgrade tree!"):format(newlyAffordable[1], newlyAffordable[2]))
	else
		notifyAlert(("You can buy %s in the upgrade tree!"):format(newlyAffordable[1]))
	end
end

function AlertsController:onInit() end

function AlertsController:onStart()
	-- The alerts' chime (notifyAlert), fetched ahead so even the first is heard
	-- as its message comes up
	InstantSound.preload({ "UIAlert" })

	-- Upgrades: the bones, and anything that moves a family's level
	self:_checkUpgrades(true)

	LocalPlayer:GetAttributeChangedSignal("Bones"):Connect(function()
		self:_checkUpgrades()
	end)
	for _, family in FAMILIES do
		if family.attribute then
			local holder = if family.onWorkspace then workspace else LocalPlayer
			holder:GetAttributeChangedSignal(family.attribute):Connect(function()
				self:_checkUpgrades()
			end)
		end
	end
	Meteor:Subscribe("PerkBought", function(label, level)
		if type(level) == "number" then
			self._bought[label] = math.max(self._bought[label] or 0, level)
		end

		-- What was bought, said back in grey
		local name = label
		local maxLevel = nil
		for _, family in FAMILIES do
			if family.label == label then
				name, maxLevel = family.name, family.config.MaxLevel
				break
			end
		end
		if type(level) ~= "number" then
			notifyInfo(("%s upgraded!"):format(name))
		elseif level == maxLevel then
			notifyInfo(("%s upgraded to max level!"):format(name))
		else
			notifyInfo(("%s upgraded to level %d!"):format(name, level))
		end

		self:_checkUpgrades()
	end)

	-- The tank: only the moment it fills, not for as long as it stays full
	local wasFull = isTankFull()
	local function checkTank()
		local full = isTankFull()
		if full and not wasFull then
			notifyAlert("The oil tank is full! Fill barrels or sell it at the train.")
		end
		wasFull = full
	end
	workspace:GetAttributeChangedSignal("TankPetrol"):Connect(checkTank)
	workspace:GetAttributeChangedSignal("TankCapacity"):Connect(checkTank)

	self:_watchTrain()
	self:_watchDayNight()
	self:_watchWaves()
	self:_watchBoss()
	self:_watchTankHealth()
	self:_watchTeammates()
	self:_watchTotems()
end

-- What each totem buff is called when its perks are read out
local TOTEM_BUFF_NAMES = {
	Dollars = "money",
	Bones = "bones",
	Petrol = "oil",
	CriticalChance = "crit chance",
}
-- The order they are read out in
local TOTEM_BUFF_ORDER = { "Dollars", "Bones", "Petrol", "CriticalChance" }
-- A placed totem this new is one just put down rather than one already there
local TOTEM_FRESH = 3

-- One of this player's own totems put down: what it gives, in grey
function AlertsController:_watchTotems()
	Observers.observeTag("PlacedDefence", function(part)
		local buffs = TotemConfig[part:GetAttribute("Defence")]
		local placedAt = part:GetAttribute("PlacedAt")
		local fresh = type(placedAt) == "number" and workspace:GetServerTimeNow() - placedAt < TOTEM_FRESH
		if not buffs or part:GetAttribute("Owner") ~= LocalPlayer.UserId or not fresh then
			return function() end
		end

		local perks = {}
		for _, key in TOTEM_BUFF_ORDER do
			local amount = buffs[key]
			if type(amount) == "number" and amount ~= 0 then
				table.insert(perks, ("+%s%% %s"):format(tostring(amount), TOTEM_BUFF_NAMES[key] or key))
			end
		end

		if #perks > 0 then
			notifyInfo(("Totem placed! %s"):format(table.concat(perks, ", ")))
		else
			notifyInfo("Totem placed!")
		end
		return function() end
	end)
end

--[=[
	The train pulling in: the time to sell. And, while it waits, the oil price
	it pays changing -- TrainPrice, rolled again every priceRefreshInterval
	(TrainService) -- up or down, per unit as the station board says it, the
	new price green if it is higher than the one before and red if lower. Not
	the price it pulls in with: that is no change, only the first of this
	visit, and the arrival is said already.
]=]
function AlertsController:_watchTrain()
	local lastPrice = workspace:GetAttribute("TrainPrice")

	workspace:GetAttributeChangedSignal("TrainState"):Connect(function()
		if workspace:GetAttribute("TrainState") == "AtStation" then
			-- The price runs on through the night (TrainService): the train pulls
			-- in at the one there is, and the visit's first change is from it
			lastPrice = workspace:GetAttribute("TrainPrice")
			notifyAlert("The train is at the station! Sell your oil.")
		end
	end)

	workspace:GetAttributeChangedSignal("TrainPrice"):Connect(function()
		local price = workspace:GetAttribute("TrainPrice")
		local before = lastPrice
		lastPrice = price
		if type(price) ~= "number" or type(before) ~= "number" or price == before then
			return
		end
		if workspace:GetAttribute("TrainState") ~= "AtStation" then
			return
		end
		local shown = tostring(price) .. " $"
		if price > before then
			notifyAlert(("The oil price went up! %s per unit."):format(colored(shown, PRICE_UP)))
		else
			notifyAlert(("The oil price dropped. %s per unit."):format(colored(shown, PRICE_DOWN)))
		end
	end)
end

--[=[
	START NIGHT -- who started the night, or that the day's clock ran out and
	it came by itself -- SKIP WAVE and AUTO-SKIP, and morning. The bones
	picked up over the night are counted from its start, so morning can say
	what it brought.
]=]
function AlertsController:_watchDayNight()
	local bonesAtNightfall = nil

	dayNightPressed:On(function(userId, name, action)
		local who = if userId == LocalPlayer.UserId then "You" else tostring(name)
		if action == "Night" then
			notifyAlert(("%s started the night! Zombies attack soon."):format(who), "UIAlert")
		elseif action == "NightAuto" then
			notifyAlert("Night has fallen! Zombies attack soon.", "UIAlert")
		elseif action == "Skip" then
			notifyAlert(("%s skipped ahead! The next wave joins this one."):format(who), "UIAlert")
		elseif action == "AutoSkipOn" then
			notifyAlert(("%s turned auto-skip on for everyone."):format(who), "UIAlert")
		elseif action == "AutoSkipOff" then
			notifyAlert(("%s turned auto-skip off for everyone."):format(who), "UIAlert")
		end
	end)

	Meteor:Subscribe("DayNightChanged", function(state, nextState)
		local bones = tonumber(LocalPlayer:GetAttribute("Bones")) or 0

		if state == "Night" then
			bonesAtNightfall = bones
		elseif state == "Day" and bonesAtNightfall then
			local gained = bones - bonesAtNightfall
			bonesAtNightfall = nil
			if gained > 0 then
				notifyAlert(("You survived the night! +%d bones."):format(gained), "DayStart")
			else
				notifyAlert("You survived the night!", "DayStart")
			end
		end
	end)
end

--[=[
	Each wave coming -- how many it brings -- and each wave wiped out, with
	how long until the next. Not the night's last: Day comes after that one,
	and morning says so.

	The horn (WaveStart) only for the night's first wave, the one coming out
	of no wave state at all (NPCService clears it as the night ends); the rest
	get the usual chime.
]=]
function AlertsController:_watchWaves()
	local lastState = workspace:GetAttribute("WaveState")

	workspace:GetAttributeChangedSignal("WaveState"):Connect(function()
		local state = workspace:GetAttribute("WaveState")
		local wave = tonumber(workspace:GetAttribute("Wave")) or 0
		local nightStarts = lastState == nil
		lastState = state

		if state == "Spawning" then
			local size = tonumber(workspace:GetAttribute("WaveSize")) or 0
			local message = ("Wave %d is coming! %d zombies."):format(wave, size)
			-- The night's last (NightLastWave: written before the wave): Day after it
			local last = tonumber(workspace:GetAttribute("NightLastWave"))
			if last and wave >= last then
				message ..= " Last wave of the night!"
			end
			if nightStarts then
				notifyAlert(message, NIGHT_SIREN, NIGHT_SIREN_VOLUME)
			else
				notifyAlert(message)
			end
		elseif state == "Waiting" then
			-- Written before the state, so it is here already
			local at = tonumber(workspace:GetAttribute("NextWaveAt"))
			local seconds = if at then math.max(math.round(at - workspace:GetServerTimeNow()), 0) else nil
			-- Silent: its jingle is MusicController's, once the music has faded
			-- out of its way
			if seconds then
				notifyAlert(("Wave %d wiped out! Wave %d in %ds."):format(wave, wave + 1, seconds), false)
			else
				notifyAlert(("Wave %d wiped out!"):format(wave), false)
			end
		end
	end)
end

-- The boss coming out (BossAlive, NPCService), first of the wave it brings
function AlertsController:_watchBoss()
	local wasAlive = workspace:GetAttribute("BossAlive") == true

	workspace:GetAttributeChangedSignal("BossAlive"):Connect(function()
		local alive = workspace:GetAttribute("BossAlive") == true
		if alive and not wasAlive then
			-- Its own message: red, with the skull (NotificationController)
			shared("NotificationController"):notify("Boss Night", nil, "boss")
		end
		wasAlive = alive
	end)
end

-- The tank losing hitpoints: under attack, now and then, and once low
function AlertsController:_watchTankHealth()
	local lastHP = tonumber(workspace:GetAttribute("CurrentHP"))
	local lastHitAlert = -math.huge
	local lowSaid = false

	workspace:GetAttributeChangedSignal("CurrentHP"):Connect(function()
		local hp = tonumber(workspace:GetAttribute("CurrentHP"))
		local maxHP = tonumber(workspace:GetAttribute("MaxHP"))
		local before = lastHP
		lastHP = hp
		if not hp or not before then
			return
		end

		local share = if maxHP and maxHP > 0 then hp / maxHP else 1
		if share > TANK_LOW_RESET then
			lowSaid = false
		end

		-- Only a loss: a rebuild or a heal is not an attack
		if hp >= before or hp <= 0 then
			return
		end

		if share < TANK_LOW and not lowSaid then
			lowSaid = true
			notifyAlert("The tank is almost destroyed! Protect it!", "UIWarning")
		elseif os.clock() - lastHitAlert >= TANK_HIT_EVERY then
			lastHitAlert = os.clock()
			notifyAlert("The tank is under attack!", "UIWarning")
		end
	end)
end

-- The other players going down, and coming back
function AlertsController:_watchTeammates()
	-- [player] = true from their death until their next character
	local down = {}

	Observers.observeCharacter(function(player, character)
		if player == LocalPlayer then
			return function() end
		end

		if down[player] then
			down[player] = nil
			notifyAlert(("%s is back!"):format(player.DisplayName))
		end

		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid then
			return function() end
		end
		local died = humanoid.Died:Connect(function()
			down[player] = true
			notifyAlert(("%s died!"):format(player.DisplayName), "UIWarning")
		end)

		return function()
			died:Disconnect()
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		down[player] = nil
	end)
end

return AlertsController
