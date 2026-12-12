--!nonstrict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiler = shared("Profiler")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local isLocalPlayerDead = shared("isLocalPlayerDead")
local GameHud = shared("GameHud")
local Observers = shared("Observers")
local PromptSetup = shared("PromptSetup")
local Spr = shared("Spr")
local UpgradeLock = shared("UpgradeLock")
local playUpgradeSwap = shared("playUpgradeSwap")
local Net = shared("Net")
local Meteor = shared("Meteor")
local Trove = shared("Trove")
local ignorePlayerCollisions = shared("ignorePlayerCollisions")
local BarrelFill = shared("BarrelFill")
local BarrelSell = shared("BarrelSell")
local TankLiquid = shared("TankLiquid")
local propLift = shared("propLift")
local tankHealthBar = shared("tankHealthBar")
local tankOilLabel = shared("tankOilLabel")
local BarrelReloadConfig = shared("BarrelReloadConfig")
local NoBarrelFillPassConfig = shared("NoBarrelFillPassConfig")
local BarrelConfig = shared("BarrelConfig")
local Classes = shared("Classes")
local notifyError = shared("notifyError")
local notifyInfo = shared("notifyInfo")

local LocalPlayer = Players.LocalPlayer
local ns = Net.Client("Barrel")
local pickupBarrel = ns:Rpc("PickupBarrel")
local putdownBarrel = ns:Rpc("PutdownBarrel")
local sellBarrel = ns:Rpc("SellBarrel")
local stackBarrel = ns:Rpc("StackBarrel")
local sellStack = ns:Rpc("SellStack")

local nsTankStorage = Net.Client("TankStorageIncrease")
local increaseTankStorage = nsTankStorage:Event("IncreaseTankStorage")

local barrel = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Barrel"):WaitForChild("Barrel")

-- Spring settings for the Glass fill level
local GLASS_DAMPING = 1 -- critically damped: no overshoot past the target level
local GLASS_FREQUENCY = 2

--[=[
	The drills pump oil into the tank a tick at a time, every PUMP_EVERY
	seconds (PetrolService's Clock), each hose adding its share of the tick.
	What they will have pumped in by the end of a fill is foreseen from the
	last PUMP_SAMPLES rises seen in the tank's oil (_pumpedWithin):

	  - rises coming within PUMP_JOIN of each other are the one tick;
	  - the beat is the latest rise a tick or two after one before it, give
	    or take PUMP_JITTER -- a barrel put back adds its oil off the beat,
	    and is passed over;
	  - they have stopped once a tick is overdue by more than PUMP_JITTER;
	  - each tick to come is as big as the middle of those rises, on the
	    beat, up to PUMP_MARGIN before the end: one due right on it could
	    land either side of the server taking the oil.
]=]
local PUMP_EVERY = 1
local PUMP_SAMPLES = 3
local PUMP_JOIN = 0.25
local PUMP_JITTER = 0.2
local PUMP_MARGIN = 0.1

--[=[
	The tank empties into a barrel as the oil pours into it, not when the
	server takes the oil out -- which it only does once the fill is over, as it
	hands the barrel over. So the tank is shown as the server has it, less what
	each fill under way (anyone's) has poured so far: none until the oil starts
	falling out of the pipe, the whole barrel by the time it stops. Oil pumped
	in meanwhile shows on top of that as ever.

	Once the server has taken a fill's oil, what that fill has still to pour is
	added back until it has, so the level never jumps -- and from then on it is
	the exact amount taken (BarrelPetrol) that drains, whatever was guessed.
	A fill that gives no barrel gives its oil back.

	The server takes a fill's oil only once the whole fill is over (it waits
	out BarrelReload, which the upgrade tree shortens), and hands over as many
	barrels as what it finds then fills. So a fill is counted as it starts by
	what the tank will hold by its end: the oil in it now, and what the drills
	pump in meanwhile (PUMP_EVERY) -- the strong man holding as many barrels
	as that fills from the start, and the tank draining by all of it.

	How much a barrel takes, and how long the fill lasts, are the filling
	player's own Barrel Size and Barrel Reload, which the server publishes on
	them (BarrelSize, BarrelReload): every perk in the upgrade tree is per
	player.
]=]


local PetrolController = {
	_tankPetrol = 0,
	_model = nil,
	_tankCapacity = 0,
	_serverModel = nil,
	_level = 0,
	_trove = nil,
	_character = nil,
	_activeBarrel = {},
	-- [player] = the fill playing for them (BarrelFill), while their barrel fills
	_fills = {},
	-- Every fill still pouring out of the tank: { fill, expected, taken }
	_drains = {},
	_drainConnection = nil,
	-- The tank's oil as last seen, and the last few rises in it, the latest
	-- last: { at, amount } -- the drills pumping, mostly (see PUMP_EVERY)
	_pumpLevel = nil,
	_pumpRises = {},
	-- The tank fallen (BreakTank), until it is rebuilt (RestoreTank): none
	-- stands on the marker, and the fill is not offered
	_broken = false,
	-- Takes the standing tank's liquid off it, its plain Petrol part back
	-- (TankLiquid.attach)
	_detachLiquid = nil,
}

-- Fires (tank: Model) whenever a tank model is put on its marker -- the first
-- one, and each upgrade's, at its full size before it grows in -- for the
-- drill's pipe to reach it (DrillController)
PetrolController.onTankBuilt = shared("Signal").new()

-- The tank model standing on its marker on this client, if there is one
function PetrolController:GetTankModel(): Model?
	local model = self._model
	return if model and model.Parent then model else nil
end

-- How many barrels `player` is handed at once: more than one for the strong
-- man, whose class carries Barrels, as the server counts them (ClassService)
local function barrelsFor(player: Player): number
	if player:GetAttribute("ClassEffect") ~= "Barrels" then
		return 1
	end
	local class = Classes[player:GetAttribute("Class")]
	local multiplier = class and tonumber(class.Multiplicator)
	if not multiplier or multiplier <= 0 then
		return 1
	end
	return math.max(1, math.floor(multiplier))
end

-- How far `fill`'s pour has got at `now`: 0 before the oil starts falling out
-- of the pipe, 1 once it has stopped -- or nil for a fill with no pour to it
local function pouredShare(fill, now: number): number?
	local started, from, to = fill.startedAt, fill.s1, fill.p1
	if type(started) ~= "number" or type(from) ~= "number" or type(to) ~= "number" then
		return nil
	end
	local share = (now - started - from) / math.max(to - from, 1e-3)
	return math.clamp(share, 0, 1)
end

--[=[
	The oil the tank is shown holding at `now`: what the server says, less what
	the fills under way have poured out of it and the server has not taken yet,
	plus what the ones it has taken still have to pour.
]=]
function PetrolController:_shownPetrol(now: number): number
	local shown = tonumber(self._tankPetrol) or 0
	for _, drain in self._drains do
		local share = pouredShare(drain.fill, now) or 1
		if drain.taken then
			shown += drain.taken * (1 - share)
		else
			shown -= drain.expected * share
		end
	end
	local capacity = tonumber(self._tankCapacity) or 0
	if capacity > 0 then
		shown = math.min(shown, capacity)
	end
	return math.max(shown, 0)
end

-- The tank's oil seen at `level`: a rise in it is the drills pumping, a
-- tick's worth or another hose's share of the same tick
function PetrolController:_notePump(level: number)
	local was = self._pumpLevel
	self._pumpLevel = level
	if was == nil or level <= was then
		return
	end
	local now = os.clock()
	local rises = self._pumpRises
	local latest = rises[#rises]
	if latest and now - latest.at < PUMP_JOIN then
		latest.amount += level - was
		return
	end
	table.insert(rises, { at = now, amount = level - was })
	if #rises > PUMP_SAMPLES then
		table.remove(rises, 1)
	end
end

--[=[
	The drills' beat: when (os.clock) the latest tick of their pumping came
	into the tank, a tick or two after one before it -- or nil while they are
	not pumping (none seen, or a tick overdue). Ticks come every PUMP_EVERY
	seconds from it: the drill's pipe times its gulps to land on them
	(PipeGulp).
]=]
function PetrolController:PumpBeat(): number?
	local rises = self._pumpRises
	local beat = nil
	for later = #rises, 2, -1 do
		for earlier = later - 1, 1, -1 do
			local ticks = (rises[later].at - rises[earlier].at) / PUMP_EVERY
			if ticks > 0.5 and ticks < 2.5 and math.abs(ticks - math.round(ticks)) * PUMP_EVERY < PUMP_JITTER then
				beat = rises[later].at
				break
			end
		end
		if beat then
			break
		end
	end
	if not beat or os.clock() - beat > PUMP_EVERY + PUMP_JITTER then
		return nil
	end
	return beat
end

-- The oil the drills will pump into the tank over the next `ahead` seconds,
-- going on as they have been (see PUMP_EVERY): none while they are not
function PetrolController:_pumpedWithin(ahead: number): number
	if ahead <= 0 then
		return 0
	end

	local beat = self:PumpBeat()
	if not beat then
		return 0
	end
	local now = os.clock()
	local rises = self._pumpRises

	-- Each tick the middle of the rises seen, the smaller one where there are two
	local amounts = {}
	for _, rise in rises do
		table.insert(amounts, rise.amount)
	end
	table.sort(amounts)
	local each = amounts[math.ceil(#amounts / 2)]

	-- The ticks due on the beat, from one only just overdue -- it may yet
	-- come -- to a little before the end
	local first = math.max(math.floor((now - PUMP_JITTER - beat) / PUMP_EVERY) + 1, 1)
	local last = math.floor((now + ahead - PUMP_MARGIN - beat) / PUMP_EVERY)
	return math.max(last - first + 1, 0) * each
end

--[=[
	What the tank will have for a fill starting now, `ahead` seconds from now
	when the server takes it: what it has, and what the drills pump in by then
	-- never past its capacity -- less what the fills under way take out of
	it first.
]=]
function PetrolController:_petrolLeft(ahead: number): number
	local left = (tonumber(self._tankPetrol) or 0) + self:_pumpedWithin(ahead)
	local capacity = tonumber(self._tankCapacity) or 0
	if capacity > 0 then
		left = math.min(left, capacity)
	end
	for _, drain in self._drains do
		if not drain.taken then
			left -= drain.expected
		end
	end
	return math.max(left, 0)
end

-- What each of `player`'s barrels takes from the tank: their own Barrel Size,
-- as the server publishes it on them (BarrelService); BarrelConfig.Init until
-- it has
local function barrelAmountOf(player: Player): number
	local published = player:GetAttribute("BarrelSize")
	return if type(published) == "number" and published > 0 then published else BarrelConfig.Init
end

--[=[
	What `player`'s fill starting now hands over, counted as BarrelService
	counts it at the end of the fill, `duration` seconds from now: as many
	barrels as they carry, but only as many as the tank will have oil for by
	then -- one, for the strong man, when that is a barrel's worth or less.
	Gives back how many, and the oil the server will take for them.
]=]
function PetrolController:_predictFill(player: Player, duration: number): (number, number)
	local most = barrelsFor(player)
	local barrelAmount = barrelAmountOf(player)
	local left = self:_petrolLeft(duration)
	local count = most
	if most > 1 and barrelAmount > 0 then
		count = math.clamp(math.ceil(left / barrelAmount), 1, most)
	end
	return count, math.min(barrelAmount * most, left)
end

-- The tank's oil on the HUD's oil tank card, as shown: to the hundredth, as
-- the server keeps it, out of what the tank holds
function PetrolController:_refreshPetrolText()
	if not self._tankCard then
		return
	end
	self._tankCard.setOil(self:_shownPetrol(os.clock()), tonumber(self._tankCapacity) or 0)
end

--[=[
	`fill` starting to pour out of the tank: drained from it, as it pours, by
	`expected` -- the oil the server is foreseen to take for it (_predictFill).
	Returns what to call once the fill is over: with the oil the server took,
	or nil if it took none.
]=]
function PetrolController:_startDrain(fill, expected: number): (number?) -> ()
	if pouredShare(fill, os.clock()) == nil then
		return function() end
	end

	local drain = {
		fill = fill,
		expected = expected,
		taken = nil,
	}
	table.insert(self._drains, drain)

	-- Shown every frame while anything pours, and once more when the last of
	-- it is done
	if not self._drainConnection then
		self._drainConnection = RunService.Heartbeat:Connect(Profiler.wrap("Petrol.Drain", function()
			local now = os.clock()
			for index = #self._drains, 1, -1 do
				local each = self._drains[index]
				if each.taken and (pouredShare(each.fill, now) or 1) >= 1 then
					table.remove(self._drains, index)
				end
			end
			self:_updateGlass()
			self:_refreshPetrolText()
			if #self._drains == 0 and self._drainConnection then
				self._drainConnection:Disconnect()
				self._drainConnection = nil
			end
		end))
	end

	return function(taken: number?)
		if taken and taken > 0 then
			drain.taken = taken
			return
		end
		-- Nothing came of it: its oil is back in the tank
		local index = table.find(self._drains, drain)
		if index then
			table.remove(self._drains, index)
		end
	end
end

function PetrolController:PlayerHasbarrel(plr)
	if self._activeBarrel[plr] then
		return true
	end

	return false
end

-- Barrels on the stacker by the train, as the server last said
local function stackedCount(): number
	return tonumber(workspace:GetAttribute("StackedBarrels")) or 0
end

-- Sells `plr`'s barrels in hand, at the train: onto its slots (BarrelService;
-- TrainCargoController). The stacker's are sold by its own button (SellStack).
function PetrolController:SellBarrel(plr)
	local carried = self._activeBarrel[plr]
	if carried == nil then
		return
	end
	local count = #carried

	-- So the barrels going, when the server takes them, are known to be this
	-- sale's and thrown onto the train (BarrelSell), should the server not say
	-- where on it (BarrelSoldTo)
	self._sellingSince = os.clock()

	sellBarrel
		:Request()
		:andThen(function(success)
			if success then
				self._barrelDrop.setVisible(false)
				self._petrolPrompt.Enabled = not self._broken
				-- The server answers with what it paid
				local payout = tonumber(success)
				BarrelSell.setPayout(plr, payout)
				local what = if count > 1 then ("%d barrels"):format(count) else "Barrel"
				if payout then
					local amount = if payout % 1 == 0 then ("%d"):format(payout) else ("%.2f"):format(payout)
					notifyInfo(("%s sold for $%s!"):format(what, amount))
				else
					notifyInfo(("%s sold!"):format(what))
				end
			else
				self._sellingSince = nil
				notifyError("You can't sell the barrel right now!")
			end
		end)
		:catch(function(err)
			warn("Request failed:", err)
		end)
end

--[=[
	Sells the stacker's barrels, at its SELL button (StackerController): the
	server sells them onto the train, and every client sees them sink into
	the ground and rise into its slots (StackerController:_sync,
	TrainCargoController:Rise). `onDone(sold)` when it has answered.
]=]
function PetrolController:SellStack(plr, onDone: ((boolean) -> ())?)
	local count = stackedCount()
	if count <= 0 then
		if onDone then
			onDone(false)
		end
		return
	end

	sellStack
		:Request()
		:andThen(function(success)
			local payout = tonumber(success)
			if success then
				BarrelSell.setPayout(plr, payout)
				local what = if count > 1 then ("%d barrels"):format(count) else "Barrel"
				if payout then
					local amount = if payout % 1 == 0 then ("%d"):format(payout) else ("%.2f"):format(payout)
					notifyInfo(("%s sold for $%s!"):format(what, amount))
				else
					notifyInfo(("%s sold!"):format(what))
				end
			else
				notifyError("You can't sell the barrels right now!")
			end
			if onDone then
				onDone(success ~= nil and success ~= false)
			end
		end)
		:catch(function(err)
			warn("Request failed:", err)
			if onDone then
				onDone(false)
			end
		end)
end

--[=[
	Puts `plr`'s barrels on the stacker by the train: the server takes them --
	every client then sees them thrown onto it (StackerController:Catch). It
	is never full (the user, 12-02: "let the player stack as many barrel on
	it").
]=]
function PetrolController:StackBarrel(plr)
	if self._activeBarrel[plr] == nil then
		return
	end

	stackBarrel
		:Request()
		:andThen(function(result)
			if result == true then
				self._barrelDrop.setVisible(false)
				self._petrolPrompt.Enabled = not self._broken
			else
				notifyError("You can't stack the barrel right now!")
			end
		end)
		:catch(function(err)
			warn("Request failed:", err)
		end)
end

--[=[
	Whether `plr`'s barrels going just now was them being sold. This player's
	own: the sale it asked for, answered in time. Anyone else's: their client
	asked, not this one, so BarrelSell judges it by where they are.
]=]
function PetrolController:_wasSold(plr: Player): boolean
	if plr == LocalPlayer then
		local since = self._sellingSince
		self._sellingSince = nil
		return since ~= nil and os.clock() - since < BarrelSell.CONFIRM_WINDOW
	end
	return BarrelSell.nearSellPoint(plr)
end

function PetrolController:GetTankPetrol()
	return self._tankPetrol
end

function PetrolController:GetTankCapacity()
	return self._tankCapacity
end

-- How long `player`'s fill takes: their own Barrel Reload, as the server
-- publishes it on them. Zero is a real length -- the last upgrade fills
-- instantly -- not a missing one.
local function fillDuration(player: Player): number
	local published = player:GetAttribute("BarrelReload")
	if type(published) == "number" and published >= 0 then
		return published
	end
	return BarrelReloadConfig.Init
end

--[=[
	Plays `player`'s barrel filling at the tank (BarrelFill): the empty barrel
	in their hands, the pipe out of the tank, the pour. Returns the function
	that ends it, which hands the full barrel over to the stack built over their
	head -- or lets it go, when no barrel came of the fill.

	Nothing about it is real. The barrel the server hands over arrives overhead
	when the fill is done, and the one in hand is lifted up onto it and goes.
]=]
function PetrolController:_playFill(player: Player): () -> ()
	-- No tank standing (fallen, TankFallController): nothing to fill from
	if not self:GetTankModel() then
		return function() end
	end
	-- As long as the server makes it, and as many barrels in hand as it hands
	-- over at the end of it: two for the strong man, one when the tank will
	-- hold no more than a barrel's worth by then
	local duration = fillDuration(player)
	local count, expected = self:_predictFill(player, duration)
	local fill = BarrelFill.start(player, self._model, duration, barrel, count)
	self._fills[player] = fill
	-- The tank emptying into it as it pours
	local drained = self:_startDrain(fill, expected)

	return function()
		if self._fills[player] == fill then
			self._fills[player] = nil
		end
		-- Barrel is set just before BarrelFilling clears on a fill that gave
		-- one, and the stack over the head built from it by now -- and the
		-- server has taken its oil out of the tank, BarrelPetrol of it
		local filled = player:GetAttribute("Barrel") == true
		drained(if filled then tonumber(player:GetAttribute("BarrelPetrol")) else nil)
		fill:finish(filled, function()
			return self._activeBarrel[player]
		end)
	end
end

-- `stackIndex` is the barrel's place in the stack: 1 sits on the head, each one
-- after goes a barrel's height higher (the strong man carries more than one)
function PetrolController:PickUpBarrel(player, model, stackIndex)
	stackIndex = stackIndex or 1

	task.spawn(function()
		local character = player.Character or player.CharacterAdded:Wait()
		local head = character:FindFirstChild("Head")
		local root = character.PrimaryPart
		local show = model:FindFirstChild("Show")

		if not show then
			warn("No show part on brainrot model!")
			return
		end

		if head then
			local height = model:GetExtentsSize().Y
			local offset = head.Position.Y - root.Position.Y + 2 + height * (stackIndex - 1)
			show.CFrame = (root.CFrame * CFrame.new(0, offset, 0))
		end

		model.PrimaryPart.CanCollide = false
		model.PrimaryPart.RootPriority = -127

		local weld = Instance.new("WeldConstraint", model.PrimaryPart)
		weld.Part0 = head
		weld.Part1 = model.PrimaryPart
		weld.Name = "Weld"
		model.PrimaryPart.Anchored = false
		task.wait()
	end)
end

-- Grows/shrinks the Petrol part's height to match the fill ratio, keeping its
-- underside fixed so it reads as liquid rising up the tank.
--
-- Y, not X: the petrol used to be a cylinder, which is long along its own X
-- however it stands. A normal part simply fills upward.
function PetrolController:_updateGlass(instant: boolean?)
	if not self._petrol then
		return
	end

	-- As it is shown: less what is pouring out into barrels right now
	local ratio = 0
	if self._tankCapacity > 0 then
		ratio = math.clamp(self:_shownPetrol(os.clock()) / self._tankCapacity, 0, 1)
	end

	-- A part cannot be thinner than this, and asking for less would leave the
	-- liquid standing a hair below its own floor once the engine clamped it
	local length = math.max(self._glassSize.Y * ratio, 0.05)
	local size = Vector3.new(self._petrolBaseSize.X, length, self._petrolBaseSize.Z)

	-- Grown from the bottom face rather than about the centre: the underside is
	-- where the liquid rests, so it is the one thing that must not move. Half the
	-- new height up from that face is where the middle of the part belongs.
	--
	-- Built as a CFrame off the face rather than by writing a world Y, so a tank
	-- standing at any angle still fills along its own up axis instead of the
	-- world's.
	local cframe = self._petrolBottom * CFrame.new(0, length / 2, 0)

	-- A tank just built stands at its level from the first frame: its model's
	-- Petrol is full, and eased down from there it was seen full at the start
	-- (the user, 12-04: "you should update to 0 the oil tank when the game
	-- starts")
	if instant then
		Spr.stop(self._petrol)
		self._petrol.Size = size
		self._petrol.CFrame = cframe
		return
	end

	Spr.target(self._petrol, GLASS_DAMPING, GLASS_FREQUENCY, {
		Size = size,
		CFrame = cframe,
	})
end

function PetrolController:onInit()
	Observers.observeCharacter(function(plr, character)
		if plr == LocalPlayer then
			self._character = character
		end
		return function() end
	end)

	Observers.observePlayer(function(plr)
		-- Filling: an empty barrel held out in front and a pipe built out of
		-- the tank to fill it, until the server hands over the full one,
		-- which then goes overhead as usual
		Observers.observeAttribute(plr, "BarrelFilling", function(value)
			if not value then
				return function() end
			end
			return self:_playFill(plr)
		end)

		-- A fill over before it could be seen to start still gets the pipe,
		-- zapping out to the barrel overhead. The last upgrade makes the fill
		-- instant, and BarrelFilling can then come and go between frames.
		-- Only on a change, never for a barrel a player was already carrying
		-- -- and never with the No Barrel Fill pass, which fills nothing: the
		-- barrel is simply over their head (NoBarrelFillPassConfig).
		plr:GetAttributeChangedSignal("Barrel"):Connect(function()
			if
				plr:GetAttribute("Barrel") == true
				and not self._fills[plr]
				and plr:GetAttribute(NoBarrelFillPassConfig.Attribute) ~= true
				and self:GetTankModel() ~= nil
			then
				BarrelFill.zap(plr, self._model, function()
					return self._activeBarrel[plr]
				end, barrel)
			end
		end)

		Observers.observeAttribute(plr, "Barrel", function(value)
			-- Whatever was being carried goes first, so a stack is never left behind:
			-- thrown onto the stacker when it was put there (the server says where:
			-- BarrelStackedTo), onto its slots on the train when it was sold
			-- (BarrelSoldTo) -- or, with no free slot for it, into the train's
			-- platform -- gone otherwise
			local carried = self._activeBarrel[plr]
			if carried then
				self._activeBarrel[plr] = nil
				local handled = false
				if value ~= true then
					local stackedTo = plr:GetAttribute("BarrelStackedTo")
					local soldTo = plr:GetAttribute("BarrelSoldTo")
					if type(stackedTo) == "number" then
						-- Looked up here, not at load: StackerController needs this
						handled = shared("StackerController"):Catch(plr, carried, stackedTo)
					elseif type(soldTo) == "number" then
						-- (Its own sale's mark, cleared: this barrel is gone)
						self._sellingSince = nil
						handled = shared("TrainCargoController"):Catch(plr, carried, soldTo)
							or BarrelSell.play(plr, carried)
					elseif self:_wasSold(plr) then
						handled = BarrelSell.play(plr, carried)
					end
				end
				if not handled then
					for _, model in carried do
						model:Destroy()
					end
				end
			end

			if value == true then
				-- How many the server handed over: more than one for the strong man
				local count = math.max(1, plr:GetAttribute("BarrelCount") or 1)
				local stack = {}

				for i = 1, count do
					local model = barrel:Clone()
					model.Parent = workspace.Barrels
					stack[i] = model
					self:PickUpBarrel(plr, model, i)
				end

				self._activeBarrel[plr] = stack
			end

			return function() end
		end)

		-- A respawn with the barrels kept: back over the new head
		plr.CharacterAdded:Connect(function(character)
			self:_rebuildBarrels(plr, character)
		end)
		return function() end
	end)
end

--[=[
	`plr`'s barrels put back over `character`'s head, while the server still
	has them in hand (the user, 11-16: "it removes the barrel from my head, but
	the server still considers that i have it on me"): they were welded to the
	head of the character before, and went with it, while the server keeps a
	barrel carried through a respawn.
]=]
function PetrolController:_rebuildBarrels(plr: Player, character: Model)
	task.spawn(function()
		if not (character:WaitForChild("Head", 10) and character:WaitForChild("HumanoidRootPart", 10)) then
			return
		end
		if plr.Character ~= character or plr:GetAttribute("Barrel") ~= true then
			return
		end

		local old = self._activeBarrel[plr]
		if old then
			for _, model in old do
				model:Destroy()
			end
		end

		local count = math.max(1, plr:GetAttribute("BarrelCount") or 1)
		local stack = {}
		for i = 1, count do
			local model = barrel:Clone()
			model.Parent = workspace.Barrels
			stack[i] = model
			self:PickUpBarrel(plr, model, i)
		end
		self._activeBarrel[plr] = stack
	end)
end

--[=[
	The tank's Fill Barrel prompt, as the server's attributes say it should be:
	offered with no barrel in hand and none filling, and not while a fill just
	asked for is still to be answered. Kept to them rather than to the replies
	of selling, stacking and putting down, which do not always arrive -- a sale
	whose reply went missing left the tank shut for good.
]=]
function PetrolController:_refreshFill()
	-- DROP BARREL as the server's Barrel says too: shown whenever a barrel is
	-- in hand, however it got there. A fill whose reply came too late on a
	-- laggy server left the barrel in hand with no DROP -- and a phone has no
	-- X key -- so the tank stayed shut (the user, 12-11: "suddenly i couldnt
	-- fill the barrels anymore (i was on mobile) ... This should never happen
	-- again!")
	local drop = self._barrelDrop
	if drop then
		local carrying = LocalPlayer:GetAttribute("Barrel") == true
		if drop.Button.Visible ~= carrying then
			drop.setVisible(carrying)
		end
	end

	local prompt = self._petrolPrompt
	if not prompt then
		return
	end
	prompt.Enabled = not self._fillAsked
		and not self._broken
		and LocalPlayer:GetAttribute("Barrel") ~= true
		and not LocalPlayer:GetAttribute("BarrelFilling")
end

--[=[
	The tank's fill kept able to come back, whatever went missing on the way
	(the user, 12-11, on a laggy server: "suddenly i couldnt fill the barrels
	anymore ... This should never happen again!"). Every FILL_WATCH seconds:

	- the Fill Barrel prompt made again if it is gone from the tank's marker
	  (the marker streamed out and back, its set-up cut short);
	- a fill asked for and never answered given up on, FILL_GIVE_UP past the
	  fill's own length;
	- the prompt, and DROP BARREL, put as the server's attributes say
	  (_refreshFill), over anything set straight on them.
]=]
local FILL_WATCH = 1
local FILL_GIVE_UP = 20

function PetrolController:_watchFill()
	if self._fillAsked then
		local fillTime = LocalPlayer:GetAttribute("BarrelReload")
		local longest = (if type(fillTime) == "number" then fillTime else 10) + FILL_GIVE_UP
		if os.clock() - (self._fillAskedAt or 0) > longest then
			self._fillAsked = false
			Meteor:Fire("BarrelFillEnded")
		end
	end

	local marker = self._serverModel
	if marker and marker.Parent and marker.PrimaryPart then
		local prompt = self._petrolPrompt
		if not (prompt and prompt.Parent and prompt:IsDescendantOf(marker)) then
			self:_makePrompt()
		end
	end

	self:_refreshFill()
end

-- The tank faces the other way on its marker (the user, 11-27: "place the
-- tank oil rotated 180 degrees on Y"): turned this far about the vertical
-- through the marker's Attachment, so it still stands on the same spot
local TANK_TURN = math.rad(180)

--[=[
	Stands the tank `model` on `marker`: its Glass's Attachment moved onto the
	marker PrimaryPart's Attachment, then turned TANK_TURN about the vertical
	through it. Left where it is, and said, when either is missing.
]=]
local function standTankOn(model: Model, marker: Instance)
	local primary = (marker :: any).PrimaryPart
	local targetAttachment = primary and primary:FindFirstChild("Attachment")
	local glass = model:FindFirstChild("Glass", true)
	local glassAttachment = glass and glass:FindFirstChild("Attachment")
	if not (targetAttachment and glassAttachment) then
		warn("PetrolController: missing Attachment on PetrolTank template or tank marker")
		return
	end
	local at = targetAttachment.WorldPosition
	model:PivotTo(model:GetPivot() + (at - glassAttachment.WorldPosition))
	model:PivotTo(CFrame.new(at) * CFrame.Angles(0, TANK_TURN, 0) * CFrame.new(-at) * model:GetPivot())
end

-- Clones and positions the level's tank model, then wires it up as self._model.
-- Split out of IncreaseStorage so it can run either immediately (first spawn)
-- or after the old model has finished its shrink-away animation.
function PetrolController:_spawnTankModel()
	local marker = self._serverModel

	local template = ReplicatedStorage:WaitForChild("Assets")
		:WaitForChild("Tank")
		:WaitForChild(tostring(self._level))
		:WaitForChild("PetrolTank")
	-- Fallen while the model was on its way (BreakTank): none stands now
	if self._broken then
		return
	end
	local newModel = template:Clone()
	-- Only the appearance: players walk through it, and nothing in it falls
	ignorePlayerCollisions(newModel)

	standTankOn(newModel, marker)
	-- Out of the Cutscene place's cutscene's way while it plays (propLift)
	if propLift.offset ~= Vector3.zero then
		newModel:PivotTo(newModel:GetPivot() + propLift.offset)
	end
	newModel.Parent = marker
	self._model = newModel
	self.onTankBuilt:Fire(newModel)

	local petrol = newModel:FindFirstChild("Petrol")
	local glass = newModel:FindFirstChild("Glass")

	-- Its health bar comes with it (tankHealthBar, from onTankBuilt)

	if not petrol or not glass then
		warn("PetrolController: tank model has no petrol part")
		return
	end

	self._glassSize = glass.Size
	self._petrol = petrol
	self._petrolBaseSize = petrol.Size
	-- The middle of the part's underside, in the part's own frame, taken once
	-- from the model as it was built. Every fill is measured up from here.
	self._petrolBottom = petrol.CFrame * CFrame.new(0, -petrol.Size.Y / 2, 0)
	-- At the tank's level at once, not eased down from the model's full
	self:_updateGlass(true)
	-- Shown as a liquid, following the part's level, as deep as the glass
	self._detachLiquid = TankLiquid.attach(petrol, glass.Size.Y)

	if self._trove then
		self._trove:Add(newModel)
	end
end

--[=[
	The tank fallen (TankFallController): the one standing taken off this
	controller and handed back, for its fall -- nil with none standing. Its
	oil is the plain Petrol part again, at the level it stood at, so it comes
	down with the rest rather than being moved about by the liquid; nothing
	follows the tank's oil, and its health bar is gone. None stands, and the
	fill is not offered, until RestoreTank.
]=]
function PetrolController:BreakTank(): Model?
	self._broken = true
	self:_refreshFill()

	local model = self._model
	self._model = nil
	local petrol = self._petrol
	self._petrol = nil
	if petrol then
		Spr.stop(petrol)
	end
	if self._detachLiquid then
		self._detachLiquid()
		self._detachLiquid = nil
	end
	tankHealthBar.remove()

	return if model and model.Parent then model else nil
end

-- The tank rebuilt: a new one standing on its marker, at its level, and the
-- fill offered again
function PetrolController:RestoreTank()
	if not self._broken then
		return
	end
	self._broken = false
	if self._serverModel and not self:GetTankModel() then
		self:_spawnTankModel()
	end
	self:_refreshFill()
end

--[=[
	The tank at its level at once, no level-up played: one put back down a
	level -- the Cutscene place's top tank, for the tutorial after it, under
	the switch's black (PetrolService:ResetForTutorial). Down (BreakTank):
	rebuilt at the new level (RestoreTank).
]=]
function PetrolController:_rebuildTank()
	if not self._serverModel or self._broken then
		return
	end
	local old = self._model
	self._model = nil
	self._petrol = nil
	if self._detachLiquid then
		self._detachLiquid()
		self._detachLiquid = nil
	end
	if old then
		old:Destroy()
	end
	self:_spawnTankModel()
end

function PetrolController:IncreaseStorage()
	-- Down (BreakTank): rebuilt at the new level (RestoreTank)
	if not self._serverModel or self._broken then
		return
	end

	local oldModel = self._model
	if not oldModel then
		self:_spawnTankModel()
		return
	end

	-- The button stays grey from here until the new model is standing, so
	-- it cannot be pressed again while this level-up is still playing
	local release = UpgradeLock.hold("UpgradeStorage")

	playUpgradeSwap(oldModel, function()
		self:_spawnTankModel()
		return self._model
	end, { level = self._level }, function()
		release()
	end)
end

function PetrolController:onStart()
	local hud = GameHud.get()
	self._tankCard = hud.Base
	local troveButton = Trove.new()

	-- Putting the barrel down: the Drop button, the X key, or an item taken out.
	-- Asked once at a time: two at once (X and an item together) and the
	-- second, finding no barrel, would say it could not be put down
	local dropping = false
	local function dropBarrel()
		if dropping then
			return
		end
		dropping = true
		putdownBarrel
			:Request()
			:andThen(function(success)
				dropping = false
				if success then
					self._barrelDrop.setVisible(false)
					self._petrolPrompt.Enabled = not self._broken
					-- print("barrel putdown")
				else
					self._petrolPrompt.Enabled = not self._broken
					notifyError("You can't put the barrel down!")
				end
			end)
			:catch(function(err)
				dropping = false
				warn("Request failed:", err)
			end)
	end

	-- The Drop button, among the X key's actions under the world bar, with the
	-- key that does the same on it
	self._barrelDrop = hud.World.addAction("DropBarrel", {
		-- red, like the defences' Drop and Sell
		style = "Red",
		text = "DROP BARREL",
		glyph = "g_chevron",
		key = "X",
		onClick = dropBarrel,
	})

	-- No barrel in hand any more (dropped, sold, or gone with a death): no
	-- Drop, and the tank offered again (_refreshFill)
	troveButton:Connect(LocalPlayer:GetAttributeChangedSignal("Barrel"), function()
		if LocalPlayer:GetAttribute("Barrel") ~= true then
			self._barrelDrop.setVisible(false)
		end
		self:_refreshFill()
	end)

	-- The X key is the Drop button, while there is a barrel to drop. Not while
	-- typing in chat or a text box.
	troveButton:Connect(UserInputService.InputBegan, function(input, processed)
		if processed or input.KeyCode ~= Enum.KeyCode.X then
			return
		end
		-- Nothing from the respawn screen
		if isLocalPlayerDead() then
			return
		end
		if self:PlayerHasbarrel(Players.LocalPlayer) then
			if self._barrelDrop.Button.Visible then
				self._barrelDrop.Press()
			end
			dropBarrel()
		end
	end)

	-- Taking an item out -- a gun, a bomb, a totem -- with a barrel over the
	-- head puts the barrel down, as the Drop button does, the button shown
	-- pressed (the user, 12-04: "equiping an item (bomb gun totem etc) while
	-- having a barrel above head, should drop the barrel"): the hands cannot
	-- hold both. The item stays in them. While the barrel is still filling
	-- there is none to drop: an item taken out then calls the fill off, on
	-- the server (BarrelService).
	local function dropOnEquip(character: Model)
		-- Gone with the character, connection and all
		character.ChildAdded:Connect(function(child)
			if not child:IsA("Tool") or isLocalPlayerDead() then
				return
			end
			if self:PlayerHasbarrel(LocalPlayer) then
				if self._barrelDrop.Button.Visible then
					self._barrelDrop.Press()
				end
				dropBarrel()
			end
		end)
	end
	troveButton:Connect(LocalPlayer.CharacterAdded, dropOnEquip)
	if LocalPlayer.Character then
		dropOnEquip(LocalPlayer.Character)
	end

	Observers.observeAttribute(workspace, "TankPetrol", function(value)
		self._tankPetrol = value or 0
		-- The drills' pumping, from how it rises
		self:_notePump(self._tankPetrol)
		self:_refreshPetrolText()
		self:_updateGlass()

		return function() end
	end)

	Observers.observeAttribute(workspace, "TankCapacity", function(value)
		self._tankCapacity = value or 0

		self:_refreshPetrolText()
		self:_updateGlass()

		return function() end
	end)

	-- A health bar over each tank as it is built, whatever its level's height,
	-- and its oil written on its glass
	self.onTankBuilt:Connect(tankHealthBar.attach)
	self.onTankBuilt:Connect(tankOilLabel.attach)

	-- The tank standing moved with the Cutscene place's lift (propLift): up out
	-- of the cutscene's way as it starts, back down where it was built as it
	-- ends -- the bottom its oil is measured up from with it (_updateGlass)
	propLift.changed:Connect(function(delta: Vector3)
		local model = self._model
		if model and model.Parent then
			model:PivotTo(model:GetPivot() + delta)
			if self._petrolBottom then
				self._petrolBottom += delta
			end
		end
	end)

	Observers.observeTag("PetrolTankModel", function(mdl)
		self._serverModel = mdl
		-- At the level it is at: the event only comes with an upgrade, and one
		-- before this client listened -- the Cutscene place's tank, bought to
		-- the top as its server starts (CutsceneService) -- would otherwise be
		-- built at level 0
		local level = workspace:GetAttribute("TankStorageLevel")
		if type(level) == "number" then
			self._level = level
		end
		-- Everything of this marker's goes with it, the tank on it first
		self._trove = Trove.new()
		-- The tank stood on it, as every level's is (_spawnTankModel) -- unless
		-- it is down already (joined into a lost run: TankFallController), when
		-- none stands until it is rebuilt (RestoreTank)
		-- The prompt first: a tank model that fails to stand must never take
		-- the fill with it
		self:_makePrompt()
		if not self._broken then
			self:_spawnTankModel()
		end

		return function()
			self._petrol = nil
			if self._trove then
				self._trove:Destroy()
			end
		end
	end)

	-- The fill kept able to come back (_watchFill)
	task.spawn(function()
		while true do
			task.wait(FILL_WATCH)
			local ok, err = pcall(self._watchFill, self)
			if not ok then
				warn("PetrolController: the fill watch failed:", err)
			end
		end
	end)

	increaseTankStorage:On(function(level)
		local down = level < self._level
		self._level = level
		if down then
			self:_rebuildTank()
		else
			self:IncreaseStorage()
		end
	end)
end

--[=[
	The tank's Fill Barrel prompt, on its marker: made as the marker comes in,
	and again whenever it has gone from it (_watchFill). One at a time.
]=]
function PetrolController:_makePrompt()
	local marker = self._serverModel
	local holder = marker and marker.PrimaryPart
	if not holder then
		return
	end
	local old = self._petrolPrompt
	if old and old.Parent then
		old:Destroy()
	end
	do
		self._petrolPrompt = Instance.new("ProximityPrompt", holder)
		self._petrolPrompt.MaxActivationDistance = shared("PromptConfig").MaxDistance
		self._petrolPrompt.RequiresLineOfSight = false
		self._petrolPrompt.ActionText = "Fill Barrel"
		-- Looked at and away from with a whoosh (PromptHighlightController)
		self._petrolPrompt:SetAttribute("ProximitySounds", true)
		-- Pressed by the click itself, no hold (PromptHighlightController's
		-- PressOnClick; the user, 12-07: "for fill barrel and sell oil
		-- actions remove the 0.7s wait time")
		self._petrolPrompt:SetAttribute("PressOnClick", true)
		-- And by one with the bomb in hand, as a petrol pocket is
		-- (PromptHighlightController's BombTap; the user, 12-10: "having the
		-- bomb equiped on your hand should also be 1 tap to interact with the
		-- petrol tank")
		self._petrolPrompt:SetAttribute("BombTap", true)
		PromptSetup.apply(self._petrolPrompt)
		-- A new tank's prompt starts as the attributes say, barrel in hand or not
		self:_refreshFill()

		self._trove:Connect(self._petrolPrompt.Triggered, function()
			-- The tank fallen: nothing to fill from (the prompt is off anyway)
			if self._broken then
				return
			end
			-- Nothing in the tank: no fill to wait through, so none is started --
			-- no bar, no barrel held out, no request the server would refuse
			local tankPetrol = workspace:GetAttribute("TankPetrol")
			if type(tankPetrol) ~= "number" or tankPetrol <= 0 then
				notifyError("The tank is empty! Wait for the drills to pump oil.")
				return
			end
			-- One barrel at a time: the server refuses a second
			if LocalPlayer:GetAttribute("Barrel") then
				notifyError("You are already carrying a barrel!")
				return
			end

			self._fillAsked = true
			self._fillAskedAt = os.clock()
			self._petrolPrompt.Enabled = false

			-- The server holds the player still and answers only when the fill
			-- is done, so the request itself is the timer: the bar starts here
			-- and ends whichever way it goes
			Meteor:Fire("BarrelFillStarted")

			--[=[
				Settled by whichever comes first: the fill ending on the server
				(BarrelFilling cleared -- Barrel is set just before it on a fill
				that gave one), the reply, or the request failing. The reply alone
				cannot be waited on: it does not always arrive, and when it went
				missing the barrel was in hand on the server while this screen
				showed no barrel and offered the tank again.

				Whether a barrel came of it is read off Barrel, never the reply.
			]=]
			local settled = false
			local fillEnded: RBXScriptConnection? = nil

			local function settle(replied: boolean?)
				if settled then
					return
				end
				settled = true
				self._fillAsked = false
				if fillEnded then
					fillEnded:Disconnect()
					fillEnded = nil
				end

				Meteor:Fire("BarrelFillEnded")

				if replied == true or LocalPlayer:GetAttribute("Barrel") == true then
					self._barrelDrop.setVisible(true)
				else
					-- Dying mid-fill says enough by itself, and so does an item
					-- taken out, which calls the fill off (BarrelService)
					local character = LocalPlayer.Character
					local itemOut = character ~= nil and character:FindFirstChildOfClass("Tool") ~= nil
					if not isLocalPlayerDead() and not itemOut then
						notifyError("You can't fill the barrel!")
					end
					self._petrolPrompt.Enabled = not self._broken
				end
			end

			-- Not in the trove: the tank going mid-fill must not leave the bar up
			fillEnded = LocalPlayer:GetAttributeChangedSignal("BarrelFilling"):Connect(function()
				if not LocalPlayer:GetAttribute("BarrelFilling") then
					settle()
				end
			end)

			pickupBarrel
				:Request()
				:andThen(function(success)
					settle(success == true)
				end)
				:catch(function(err)
					-- Already settled off the fill ending: the reply was only late
					-- or lost, and the barrel is in hand (or not) all the same
					if settled then
						return
					end
					-- Timed out with the server still filling (a laggy server):
					-- the fill's end settles it, barrel and all, rather than a
					-- "can't fill" now and the barrel turning up with no DROP
					if LocalPlayer:GetAttribute("BarrelFilling") then
						return
					end
					warn("Request failed:", err)
					settle()
				end)
		end)
	end
end

return PetrolController
