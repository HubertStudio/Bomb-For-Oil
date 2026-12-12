--!nonstrict

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")
local UIController = shared("UIController")
local Net = shared("Net")
local Observers = shared("Observers")
local QuickZone = shared("QuickZone")
local Trove = shared("Trove")
local Spr = shared("Spr")
local callHandle = shared("callHandle")
local applyPerkColors = shared("applyPerkColors")
local SoundController = shared("SoundController")
local UIHoverSounds = shared("UIHoverSounds")
local treeSkin = shared("treeSkin")
local treeStats = shared("treeStats")
local perkInfoCard = shared("perkInfoCard")
local passHiddenPerks = shared("passHiddenPerks")
local BombTierConfig = shared("BombTierConfig")

-- The tree in the lobby's look (treeSkin): the perk template is dressed before
-- the service loads, because the service clones every perk from it as it
-- loads; the perks it built, and the screen round them, right after. A failure
-- leaves the tree as the package builds it, working.
local function dress(step: string, ...)
	local ok, err = pcall((treeSkin :: any)[step], ...)
	if not ok then
		warn(("[Tree] could not dress the upgrade tree (%s): %s"):format(step, tostring(err)))
	end
end

-- Perks that show only once the perk they grow from is bought, not alongside
-- it, whatever the place's PerkList says (it lives in Studio, not in this
-- repo): Bullet Power waits for Gun Tier II (the user, 11-11). Set before the
-- service loads and first lays the tree out.
local AFTER_PARENT_BOUGHT = { "BulletPower1" }

-- Health's line, top to bottom, hung straight down from the middle of the tree
-- -- its close button -- not off Speed I, where the place's PerkList hangs it
-- (the user, 11-18). Each tier off the one before it: the list hangs V, VI and
-- VII all off IV, which stacks the three in one cell.
local HEALTH_LINE = { "Health1", "Health2", "Health3", "Health4", "Health5", "Health6", "Health7" }
local DOWN = Vector2.new(0, 2) -- the PerkList's Direction.down

-- The Bomb Tier perks' ids (BombPower1, ...). Those BombTierConfig does not
-- sell are tiers past the mine's last layer: the place's list runs to
-- BombPower5, but the config's four upgrades already take a bomb from the
-- first layer, where it starts, to the fifth and last (the user, 11-21: "there
-- is one more bomb tier than the mine layers").
local BOMB_TIER_PERK = "^BombPower%d+$"
do
	local ok, perks = pcall(function()
		return require(ReplicatedStorage.PerkTree.Data.PerkList)
	end)
	for _, perkId in AFTER_PARENT_BOUGHT do
		local info = ok and type(perks) == "table" and perks[perkId]
		if info then
			info.inheritVisibility = false
		else
			warn(("[Tree] no %s in the PerkList to hold back"):format(perkId))
		end
	end

	-- Nor the Close perk under the middle of the tree: the middle is the way
	-- out itself now (the user, 11-18: the bones it showed were no use there --
	-- treeSkin dresses it as the close button, the bones are in the bottom
	-- left). Struck out before the service builds a perk from the list, so it
	-- is never built, pressed or coloured.
	if ok and type(perks) == "table" then
		perks.Close = nil

		-- Nor a Bomb Tier past the mine's last layer (BOMB_TIER_PERK) -- unless
		-- another perk grows from it, which would be left with nothing to hang
		-- off
		local pastTheMine = {}
		for perkId in perks do
			if string.match(perkId, BOMB_TIER_PERK) and not BombTierConfig.Dictionary[perkId] then
				table.insert(pastTheMine, perkId)
			end
		end
		for _, perkId in pastTheMine do
			local holdsAnother = false
			for _, info in perks do
				if info.parentPerkId == perkId then
					holdsAnother = true
					break
				end
			end
			if holdsAnother then
				warn(("[Tree] %s is past the mine's last layer, but another perk grows from it"):format(perkId))
			else
				perks[perkId] = nil
			end
		end

		-- And Health in its place, under the middle. The first of it shows with
		-- the tree, as every arm off the middle does: the middle is never
		-- bought, so an arm off it that waited for that would never show.
		local above = "root"
		for _, perkId in HEALTH_LINE do
			local info = perks[perkId]
			if not info then
				warn(("[Tree] no %s in the PerkList to hang under the middle"):format(perkId))
				continue
			end
			info.parentPerkId = above
			info.direction = DOWN
			if above == "root" then
				info.inheritVisibility = true
			end
			above = perkId
		end
	end
end

dress("dressTemplate", ReplicatedStorage.PerkTree)
local PerkTreeService = require(ReplicatedStorage.PerkTree.PerkTreeService)
dress("dressTree", PerkTreeService)
dress("dressScreen", PerkTreeService)

-- Perks a pass of this player's makes pointless stay out of their tree while
-- they own it (passHiddenPerks): Barrel Reload, with the No Barrel Fill pass.
-- The pass is known only once the server has looked it up, after the tree is
-- built, so the perks are built as usual and kept from showing: the package
-- shows and hides each perk as the tree opens and as anything in it is bought
-- (setIsVisible), and such a perk's every show is turned into a hide on its
-- way in. treeSkin's pipe to it goes with it. The pass bought with the tree
-- up, they go at once; a pass gone (never, today) has them back as the tree
-- next opens.
do
	local hideable = {}
	for perkId in PerkTreeService.getPerks() do
		-- Its family: the perk's name without its tier, as treeSkin reads it
		local family = string.match(perkId, "^(%a+)%d+$")
		local element = family and passHiddenPerks.mayHide(family) and PerkTreeService.returnElement(perkId)
		if not element then
			continue
		end
		local setIsVisible = element.setIsVisible
		element.setIsVisible = function(self, visible: boolean, delay: number?)
			if visible and passHiddenPerks.isHidden(family) then
				if not self._visible then
					return -- out already
				end
				visible = false
			end
			return setIsVisible(self, visible, delay)
		end
		table.insert(hideable, { element = element, family = family })
	end
	passHiddenPerks.watch(function()
		for _, perk in hideable do
			if perk.element:isVisible() and passHiddenPerks.isHidden(perk.family) then
				perk.element:setIsVisible(false)
			end
		end
	end)
end

-- Down the left, every stat the tree upgrades and its value now (treeStats);
-- and the card beside the perk under the mouse (perkInfoCard), but not for a
-- perk under the stats or the screen's header and hint
do
	local ok, stats = pcall(treeStats.attach, PerkTreeService)
	if not ok then
		warn(("[Tree] no stats panel: %s"):format(tostring(stats)))
		stats = nil
	end
	local blockers = {}
	if stats then
		table.insert(blockers, stats)
	end
	local screen = treeSkin.screen()
	local chrome = screen and screen:FindFirstChild("TreeChrome")
	if chrome then
		for _, group in chrome:GetChildren() do
			if group:IsA("GuiObject") then
				table.insert(blockers, group)
			end
		end
	end
	local attached, err = pcall(perkInfoCard.attach, PerkTreeService, blockers)
	if not attached then
		warn(("[Tree] no perk info cards: %s"):format(tostring(err)))
	end
end

--[=[
	The calculator opens the tree when it is stood on (the user, 12-02: "all i
	want is that the player goes above this model, it should open the
	upgradetree, do it using the quickzone package"): a QuickZone over the
	model tagged Calculator in the map -- the map's own model, nothing cloned
	onto it any more (ReplicatedStorage's CalculatorModel), and no prompt --
	from its foot to CALCULATOR_HEADROOM studs over its top, where a
	character standing on it has its root. Walked off it, the tree closes.
]=]
local CALCULATOR_HEADROOM = 8
-- On the calculator, on this client: the box its zone fills, for the
-- tutorial to show it by (tutorialZone, TutorialController)
local ZONE_CFRAME_ATTRIBUTE = "TreeZoneCFrame"
local ZONE_SIZE_ATTRIBUTE = "TreeZoneSize"

-- The tree opening, and how soon it may sound again. Closing it is silent, and
-- so is hovering its buttons: no select in the tree.
local OPEN_SOUND = "MenuOpen"
local MENU_SOUND_GAP = 0.1

-- Who has the HUD hidden while the tree is up, to UIController (HideScreens)
local SCREENS_OWNER = "UpgradeTree"

-- Screens on show with the HUD that UIController does not run, hidden with it
-- while the tree is up: Satchel's hotbar, and the look-at message under the
-- aiming dot (PromptHighlightController)
local ALSO_HIDDEN = { "BackpackGui", "PromptMessage" }

-- RotationTree spin, in degrees per second about the model's own Z axis
local IDLE_SPIN = 12
local FLICK_SPIN = 900
-- Spring bringing the flick back down to IDLE_SPIN: overdamped so it eases in
-- without bouncing below idle, low frequency so it winds down over a few seconds
local FLICK_DAMPING = 1
local FLICK_FREQUENCY = 0.35

--[=[
	The box of the zone over the calculator `model` (CALCULATOR_HEADROOM):
	the box its parts fill -- level, turned as the model is about the
	vertical, so a model whose pivot leans still gets an upright zone -- from
	its foot up to that far over its top. Nil while none of its parts is
	here: the place streams them in after the model itself (StreamingEnabled).
]=]
local function calculatorBox(model: Instance): (CFrame?, Vector3?)
	local parts = {}
	if model:IsA("BasePart") then
		table.insert(parts, model)
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
		end
	end
	if #parts == 0 then
		return nil
	end

	local pivot = if model:IsA("PVInstance") then model:GetPivot() else parts[1].CFrame
	local look = Vector3.new(pivot.LookVector.X, 0, pivot.LookVector.Z)
	if look.Magnitude < 1e-3 then
		look = Vector3.new(pivot.RightVector.X, 0, pivot.RightVector.Z)
	end
	local level = CFrame.lookAt(pivot.Position, pivot.Position + look.Unit)

	local lowX, lowY, lowZ = math.huge, math.huge, math.huge
	local highX, highY, highZ = -math.huge, -math.huge, -math.huge
	for _, part in parts do
		local half = part.Size * 0.5
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local corner = part.CFrame:PointToWorldSpace(Vector3.new(half.X * sx, half.Y * sy, half.Z * sz))
					local at = level:PointToObjectSpace(corner)
					lowX, lowY, lowZ = math.min(lowX, at.X), math.min(lowY, at.Y), math.min(lowZ, at.Z)
					highX, highY, highZ = math.max(highX, at.X), math.max(highY, at.Y), math.max(highZ, at.Z)
				end
			end
		end
	end

	local middle = Vector3.new((lowX + highX) / 2, (lowY + highY) / 2 + CALCULATOR_HEADROOM / 2, (lowZ + highZ) / 2)
	return level * CFrame.new(middle), Vector3.new(highX - lowX, highY - lowY + CALCULATOR_HEADROOM, highZ - lowZ)
end

local UpgradeTreeController = {
	_trove = nil,
	-- One NumberValue per spinning RotationTree model, holding its speed so Spr
	-- can spring it
	_spinSpeeds = {},
}

-- The tree opened: heard only when it was shut, and its perks painted
function UpgradeTreeController:_openTree()
	if not PerkTreeService.isTreeVisible() then
		SoundController:Play(OPEN_SOUND, nil, { gap = MENU_SOUND_GAP })
	end
	PerkTreeService.setTreeVisible(true)

	-- Painted on open rather than once at startup: the tree builds its buttons
	-- lazily, so anything coloured before they exist is coloured into thin air.
	-- Owned perks are skipped, so reopening does not undo a purchase's green.
	local painted, unknown = applyPerkColors()

	if painted == 0 then
		warn("[Tree] no perk buttons found to colour -- expected an ImageLabel 'BackdropIcon' inside a 'BackdropFrame'")
	elseif unknown > 0 then
		warn(("[Tree] %d perk buttons could not be identified, so they keep their default colour"):format(unknown))
	end
end

-- The roulette flick: kick every RotationTree up to FLICK_SPIN and let the
-- spring wind it back down to the idle drift
function UpgradeTreeController:_flickTrees()
	for speed in self._spinSpeeds do
		Spr.stop(speed, "Value")
		speed.Value = FLICK_SPIN
		Spr.target(speed, FLICK_DAMPING, FLICK_FREQUENCY, { Value = IDLE_SPIN })
	end
end

function UpgradeTreeController:onInit()
	-- Hidden before anything else, and unconditionally. This used to sit inside the
	-- Calculator observer, so a map with nothing carrying that tag never ran it --
	-- leaving the tree up from the moment the game started, with no prompt built to
	-- toggle it either.
	PerkTreeService.setTreeVisible(false)

	Observers.observeTag("Calculator", function(model)
		local trove = Trove.new()
		self._trove = trove

		for perkId, _perkInfo in PerkTreeService.getPerks() do
			-- The middle of the tree is its close button (treeSkin): the package
			-- does nothing of its own for the root but call this
			if perkId == "root" then
				PerkTreeService.onPerkPressed(perkId, function()
					PerkTreeService.setTreeVisible(false)
				end)
				continue
			end
			PerkTreeService.onPerkPressed(perkId, function()
				PerkTreeService.setPerkOwned(perkId, not PerkTreeService.isPerkOwned(perkId))
			end)
		end

		--[=[
			Stood on, it opens the tree; walked off, the tree shuts
			(CALCULATOR_HEADROOM). Measured again as its parts come and go --
			at most once a frame: the place streams them in after the model
			itself (StreamingEnabled, the default model streaming), and measured
			on none at all, the first zone was nothing, never stood in (the
			user, 12-02: "it doesnt work!").
		]=]
		local alive = true
		local observer = QuickZone.Observer.new({
			groups = { QuickZone.Group.localPlayer() },
			zones = {},
		})
		observer:onLocalPlayerEnter(function()
			self:_openTree()
		end)
		observer:onLocalPlayerExit(function()
			if PerkTreeService.isTreeVisible() then
				PerkTreeService.setTreeVisible(false)
			end
		end)

		local zone = nil
		local function measure()
			if zone then
				observer:detach(zone)
				zone:destroy()
				zone = nil
			end
			local cframe, size = calculatorBox(model)
			-- Where it is, for the tutorial to show it by (nil with none)
			model:SetAttribute(ZONE_CFRAME_ATTRIBUTE, cframe)
			model:SetAttribute(ZONE_SIZE_ATTRIBUTE, size)
			if cframe and size then
				zone = QuickZone.Zone.new({ cframe = cframe, size = size, shape = "Block" })
				observer:attach(zone)
			end
		end
		local queued = false
		local function remeasure(descendant: Instance)
			if queued or not descendant:IsA("BasePart") then
				return
			end
			queued = true
			task.defer(function()
				queued = false
				if alive then
					measure()
				end
			end)
		end
		trove:Connect(model.DescendantAdded, remeasure)
		trove:Connect(model.DescendantRemoving, remeasure)
		measure()
		trove:Add(function()
			alive = false
			observer:destroy()
			if zone then
				zone:destroy()
				zone = nil
			end
			model:SetAttribute(ZONE_CFRAME_ATTRIBUTE, nil)
			model:SetAttribute(ZONE_SIZE_ATTRIBUTE, nil)
		end)

		return function()
			trove:Destroy()
			if self._trove == trove then
				self._trove = nil
			end
		end
	end, { workspace })

	-- Workspace only: the same tag on the template in ReplicatedStorage must not spin
	Observers.observeTag("RotationTree", function(tree)
		if not tree:IsA("PVInstance") then
			return
		end

		local basePivot = tree:GetPivot()
		local angle = 0
		local speed = Instance.new("NumberValue")
		speed.Value = IDLE_SPIN
		self._spinSpeeds[speed] = true

		local connection = RunService.Heartbeat:Connect(Profiler.wrap("UI.UpgradeTree", function(dt)
			angle = (angle + math.rad(speed.Value) * dt) % (2 * math.pi)
			tree:PivotTo(basePivot * CFrame.Angles(0, 0, angle))
		end))

		return function()
			connection:Disconnect()
			self._spinSpeeds[speed] = nil
			Spr.stop(speed)
			speed:Destroy()
		end
	end, { workspace })
end

-- The tree is the PerkTreeUI ScreenGui; closing it turns Enabled off. Watched on
-- every copy that lands in PlayerGui, in case it is rebuilt on respawn. While
-- it is up, the HUD is hidden -- all but the messages, drawn over the tree for
-- what is bought in it (NotificationController).
function UpgradeTreeController:_watchTreeClose()
	local playerGui = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")

	-- [screen] = { was = shown before the tree hid it, connection } (ALSO_HIDDEN)
	local alsoHidden = {}

	local function hideAlso()
		for _, name in ALSO_HIDDEN do
			local screen = playerGui:FindFirstChild(name)
			if not screen or not screen:IsA("ScreenGui") or alsoHidden[screen] then
				continue
			end
			local entry = { was = screen.Enabled }
			screen.Enabled = false
			-- Kept hidden: Satchel shows its hotbar again as the Roblox menu
			-- closes. Wanted back on meanwhile, it is on once the tree closes.
			entry.connection = screen:GetPropertyChangedSignal("Enabled"):Connect(function()
				if screen.Enabled then
					entry.was = true
					screen.Enabled = false
				end
			end)
			alsoHidden[screen] = entry
		end
	end

	local function showAlso()
		for screen, entry in alsoHidden do
			entry.connection:Disconnect()
			if screen.Parent then
				screen.Enabled = entry.was
			end
		end
		table.clear(alsoHidden)
	end

	-- Roblox's touch controls -- the thumbstick, the jump -- off while the tree
	-- is up, as the HUD is, and back as they were
	local touchControlsWere: boolean? = nil

	local function hud(shown: boolean, tree: Instance)
		if shown then
			showAlso()
			UIController:ShowScreens(SCREENS_OWNER)
			if touchControlsWere ~= nil then
				GuiService.TouchControlsEnabled = touchControlsWere
				touchControlsWere = nil
			end
			return
		end
		hideAlso()
		if touchControlsWere == nil then
			touchControlsWere = GuiService.TouchControlsEnabled
			GuiService.TouchControlsEnabled = false
		end
		local keep = { [tree] = true }
		local messages = UIController:GetUI("NotificationFrame")
		local screen = messages and messages:FindFirstAncestorWhichIsA("ScreenGui")
		if screen then
			keep[screen] = true
		end
		-- And the tutorial's panel, on a screen of its own over the tree
		-- (TutorialPanel, DisplayOrder 1000): the step still said while the
		-- tree is up -- buying Gun Tier 2 there (the user, 11-22)
		local tutorial = UIController:GetUI("Tutorial")
		local tutorialScreen = tutorial and tutorial:FindFirstAncestorWhichIsA("ScreenGui")
		if tutorialScreen then
			keep[tutorialScreen] = true
		end
		UIController:HideScreens(SCREENS_OWNER, keep)
	end

	local function watch(gui: Instance)
		if gui.Name ~= "PerkTreeUI" or not gui:IsA("LayerCollector") then
			return
		end

		-- Only an open-then-closed tree flicks, not the hide at startup
		local wasOpen = gui.Enabled
		if wasOpen then
			hud(false, gui)
		end
		gui:GetPropertyChangedSignal("Enabled"):Connect(function()
			if gui.Enabled then
				wasOpen = true
				hud(false, gui)
			elseif wasOpen then
				wasOpen = false
				hud(true, gui)
				self:_flickTrees()
			end
		end)
		-- Gone while up -- rebuilt on respawn -- and the HUD with it otherwise
		gui.AncestryChanged:Connect(function()
			if wasOpen and not gui:IsDescendantOf(game) then
				wasOpen = false
				hud(true, gui)
			end
		end)
	end

	for _, child in playerGui:GetChildren() do
		watch(child)
	end
	playerGui.ChildAdded:Connect(watch)
end

function UpgradeTreeController:onStart()
	-- For the HUD's and the menus' buttons (UIButtonBinder): the tree's own are
	-- hovered in silence
	UIHoverSounds.preload()

	task.spawn(function()
		self:_watchTreeClose()
	end)

    -- The HUD's oil tank card, where the bomb tier is shown (GameHud)
    callHandle(shared("GameHud").get().Base)

    -- Another player bought this upgrade (shared server-side stats) --
    -- reflect it as owned in our own perk tree too

 end

return UpgradeTreeController
