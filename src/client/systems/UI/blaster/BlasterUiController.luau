--!nonstrict

--[=[
	The gun always ready in the hands (the user, 12-07: "make sure that the gun
	always loads (i had on mobile a bug that the gun havent loaded, i had the
	UI and didt work, i couldnt shoot the zombies)").

	Each gun's controller (BlasterController, TeslaGunController) is made by
	the gun's own script, inside the tool, and draws the gun and puts it away
	as the tool says it was equipped and unequipped. On a slow phone that can
	go unheard or come apart: the tool in the hands before its script listens,
	its script run before the game's client is up, the gun's first-person
	model taken out from under it as the game starts (RealismHelper), its
	screens put back up as the cutscene hands back, whatever the gun was
	doing (CutsceneClient). The gun then shows its screens and does nothing.

	So this, run by the game's own client rather than by any tool, looks at
	every gun as a tool comes into or leaves the hands, and every SWEEP
	seconds besides:

	  - Its tool gone from the game: put away, and cleaned up once it has
	    stayed gone GONE_AFTER.
	  - Not in the hands of a living character, or kept away (setAway): put
	    away as unequipping does, its screens shut whatever that left up.
	  - In the hands but not drawn: drawn, as the tool's own Equipped would
	    have.
	  - Drawn with a part of it missing -- its first-person model, its
	    screens, a touch screen's buttons: drawn again (put away and out),
	    REDRAW_EVERY apart, MAX_REDRAWS times at most.
	  - Its screens as the gun is: up only while it is drawn, a touch screen's
	    buttons only on a touch screen.
	  - A gun in the hands or the Backpack with no controller at all: one made
	    for it ADOPT_AFTER after it is first seen (BlasterController.forTool),
	    its own script having had its chance.

	Every gun to be put away is put away before any is drawn: a gun put away
	after the next was drawn took the new one's aim with it (the user, 12-07;
	BlasterController.draw) -- the blasters' list comes first, so the Tesla
	gun was put away only after the blaster it was swapped for was drawn.

	Held off while the cutscene plays (CutsceneRunning, PAUSE_LIMIT at most):
	the cutscene keeps every screen away meanwhile, the gun's too, and calls
	for a look as it hands back (readyGun, CutsceneClient).

	  BlasterUiController.setAway(owner, true)   -- the gun put away for `owner` (uiCurtain)
	  BlasterUiController.setAway(owner, false)  -- and drawn again once no owner keeps it away
	  BlasterUiController.checkNow(force)        -- a look now; `force`: the cutscene's hold or not
]=]

local Players = game:GetService("Players")

local BlasterController = shared("BlasterController")
local TeslaGunController = shared("TeslaGunController")
local ThirdPersonAimController = shared("ThirdPersonAimController")
local InputCategorizer = shared("InputCategorizer")
local isGunTool = shared("isGunTool")

local LocalPlayer = Players.LocalPlayer

-- Seconds between looks with nothing having come into or left the hands
local SWEEP = 0.5
-- A drawn gun missing a part is drawn again at most this often, and this many
-- times in all: whatever keeps taking the part is warned of after that
local REDRAW_EVERY = 2
local MAX_REDRAWS = 5
-- A gun with no controller gets one this long after it is first seen -- tried
-- this many times at most, should making one throw
local ADOPT_AFTER = 3
local ADOPT_TRIES = 3
-- A controller whose tool has been out of the game this long is cleaned up:
-- the tool destroyed, its own script gone with it
local GONE_AFTER = 2
-- The cutscene playing (CutsceneClient), and the longest it holds the looks off
local RUNNING_ATTRIBUTE = "CutsceneRunning"
local PAUSE_LIMIT = 90
-- A look that throws is warned of at most this often
local WARN_EVERY = 30

local BlasterUiController = {}

-- [owner] = true while it keeps the gun out of the hands (setAway)
local awayBy: { [string]: boolean } = {}
-- [controller] = what was done about it: when it was last drawn again and how
-- many times, since when its tool is gone, and what it was warned of
local notes = setmetatable({}, { __mode = "k" })
-- [tool] = a gun seen with no controller: since when, the tries made at one,
-- and whether one is being made now
local orphans: { [Instance]: { since: number, tries: number, busy: boolean } } = {}
-- When the cutscene was first seen playing
local runningSince: number? = nil
-- When a look last failed and was warned of
local failWarnedAt = -math.huge

local function noteFor(controller)
	local note = notes[controller]
	if not note then
		note = { redrawnAt = -math.huge, redraws = 0, goneSince = nil, warned = {} }
		notes[controller] = note
	end
	return note
end

-- `what` about `controller`, warned of once
local function warnOnce(controller, what: string, ...)
	local note = noteFor(controller)
	if note.warned[what] then
		return
	end
	note.warned[what] = true
	warn("[BlasterUi] " .. what, ...)
end

-- Every gun controller alive on this client: the blasters' and the Tesla gun's
local function allControllers(): { any }
	local list = {}
	for _, module in { BlasterController, TeslaGunController } do
		local ok, some = pcall(function()
			return module.all()
		end)
		if ok and type(some) == "table" then
			for _, controller in some do
				table.insert(list, controller)
			end
		end
	end
	return list
end

-- Whether the cutscene holds the looks off: while it plays, PAUSE_LIMIT at most
local function paused(): boolean
	if LocalPlayer:GetAttribute(RUNNING_ATTRIBUTE) ~= true then
		runningSince = nil
		return false
	end
	local now = os.clock()
	if not runningSince then
		runningSince = now
	end
	return now - runningSince < PAUSE_LIMIT
end

-- `character`'s humanoid, if it is alive
local function livingHumanoid(character: Model?): Humanoid?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 then
		return humanoid
	end
	return nil
end

-- `controller`'s screens down, whatever its own code left up: the ammo box,
-- the crosshair, a touch screen's buttons (and the tool's own activation back)
local function shutScreens(controller)
	local gui = controller.guiController
	if gui then
		if gui.enabled then
			gui:disable()
		end
		if gui.blasterGui and gui.blasterGui.Enabled then
			gui.blasterGui.Enabled = false
		end
		if gui.reticleGui and gui.reticleGui.Enabled then
			gui.reticleGui.Enabled = false
		end
	end
	local touch = controller.touchInputController
	if touch then
		if touch.enabled then
			touch:disable()
		end
		if touch.gui and touch.gui.Enabled then
			touch:disableTouchInput()
		end
	end
end

-- `controller`'s gun out of the hands: put away as unequipping does, its
-- screens shut whatever that left of them
local function putAway(controller)
	if controller.equipped then
		local ok, problem = pcall(controller.unequip, controller)
		if not ok then
			warnOnce(controller, "putting a gun away failed:", problem)
		end
	end
	local ok, problem = pcall(shutScreens, controller)
	if not ok then
		warnOnce(controller, "shutting a gun's screens failed:", problem)
	end
end

-- `controller`'s gun in the hands: drawn, as the tool's own Equipped would have
local function drawOut(controller)
	local ok, problem = pcall(controller.equip, controller)
	if not ok then
		warnOnce(controller, "drawing a gun failed:", problem)
	end
end

-- What of `controller`'s drawn gun is missing, if anything
local function missing(controller): string?
	local view = controller.viewModelController
	if view and not (view.enabled and view.model and view.model.Parent == workspace) then
		return "its first-person model"
	end
	local gui = controller.guiController
	if gui and not gui.enabled then
		return "its screens"
	end
	local touch = controller.touchInputController
	if touch and not touch.enabled then
		return "its touch buttons"
	end
	return nil
end

local function gone(screen: Instance?): boolean
	return screen ~= nil and screen.Parent == nil
end

-- Whether a screen of `controller`'s has been taken out of the game: it cannot
-- put that one up again
local function screensGone(controller): boolean
	local gui = controller.guiController
	if gui and (gone(gui.blasterGui) or gone(gui.reticleGui)) then
		return true
	end
	local touch = controller.touchInputController
	return touch ~= nil and gone(touch.gui)
end

-- `controller`'s screens as its gun is: the ammo box and the crosshair up only
-- while it is drawn (the crosshair not over a menu: GuiController:setPointer),
-- a touch screen's buttons only while it is drawn on a touch screen
local function matchScreens(controller)
	local gui = controller.guiController
	if gui then
		local drawn = gui.enabled == true
		if gui.blasterGui and gui.blasterGui.Enabled ~= drawn then
			gui.blasterGui.Enabled = drawn
		end
		local aiming = drawn and not gui.onUi
		if gui.reticleGui and gui.reticleGui.Enabled ~= aiming then
			gui.reticleGui.Enabled = aiming
		end
	end
	local touch = controller.touchInputController
	if touch and touch.gui then
		if touch.enabled then
			local category = InputCategorizer.getLastInputCategory()
			if touch.gui.Enabled ~= (category == InputCategorizer.InputCategory.Touch) then
				touch:onLastInputCategoryChanged(category)
			end
		elseif touch.gui.Enabled then
			touch:disableTouchInput()
		end
	end
end

--[=[
	One gun's controller looked at (_check), for what goes away: its tool gone
	from the game, its screens gone, or not in the hands of the living
	character (or kept away) -- each put away. Whether it is in the hands
	instead, to be drawn once every other is away (lookIn).
]=]
local function lookAway(controller, character: Model?, humanoid: Humanoid?, away: boolean, now: number): boolean
	local tool = controller.blaster
	local note = noteFor(controller)

	-- Its tool gone from the game: put away now, cleaned up once it has stayed gone
	if not (tool and tool:IsDescendantOf(game)) then
		putAway(controller)
		note.goneSince = note.goneSince or now
		if now - note.goneSince >= GONE_AFTER then
			pcall(controller.destroy, controller)
		end
		return false
	end
	note.goneSince = nil

	-- A screen of its taken out of the game: it goes, and the gun is given a
	-- new controller, with screens of its own, straight away (_adoptOrphans)
	if screensGone(controller) then
		warnOnce(controller, "a gun's screens were taken away: it is given new ones")
		pcall(controller.destroy, controller)
		orphans[tool] = { since = -math.huge, tries = 0, busy = false }
		return false
	end

	if not humanoid or away or tool.Parent ~= character then
		putAway(controller)
		matchScreens(controller)
		return false
	end
	return true
end

-- One gun's controller in the hands of the living character, looked at
-- (_check) once every other gun is away: drawn, drawn again should a part of
-- it be missing, its screens as it is
local function lookIn(controller, humanoid: Humanoid, now: number)
	local note = noteFor(controller)
	if not controller.equipped then
		drawOut(controller)
	end
	if controller.equipped then
		-- Shooting needs the humanoid whose hands it is in (canShoot)
		if controller.humanoid ~= humanoid then
			controller.humanoid = humanoid
		end
		local part = missing(controller)
		if part then
			if note.redraws < MAX_REDRAWS and now - note.redrawnAt >= REDRAW_EVERY then
				note.redraws += 1
				note.redrawnAt = now
				warnOnce(controller, "a drawn gun was missing " .. part .. ": drawn again")
				pcall(controller.unequip, controller)
				drawOut(controller)
			elseif note.redraws >= MAX_REDRAWS then
				warnOnce(controller, "a drawn gun keeps losing " .. part)
			end
		end
	end
	matchScreens(controller)
end

function BlasterUiController:onInit() end

function BlasterUiController:_check(force: boolean?)
	if paused() and not force then
		return
	end
	local character = LocalPlayer.Character
	local humanoid = livingHumanoid(character)
	local away = next(awayBy) ~= nil
	local now = os.clock()
	-- Every gun to go put away first, then the ones in the hands drawn
	local inHands = {}
	for _, controller in allControllers() do
		local ok, held = pcall(lookAway, controller, character, humanoid, away, now)
		if not ok then
			warnOnce(controller, "looking at a gun failed:", held)
		elseif held then
			table.insert(inHands, controller)
		end
	end
	for _, controller in inHands do
		local ok, problem = pcall(lookIn, controller, humanoid, now)
		if not ok then
			warnOnce(controller, "looking at a gun failed:", problem)
		end
	end
	self:_adoptOrphans(character, now)
end

--[=[
	Gun tools in the hands or the Backpack that no controller is for: each
	given one ADOPT_AFTER after it is first seen, its own script having had
	its chance -- the same one that script gets should it come after all
	(BlasterController.forTool).
]=]
function BlasterUiController:_adoptOrphans(character: Model?, now: number)
	local owned = {}
	for _, controller in allControllers() do
		if controller.blaster then
			owned[controller.blaster] = true
		end
	end
	local holders = {}
	if character then
		table.insert(holders, character)
	end
	local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
	if backpack then
		table.insert(holders, backpack)
	end

	local seen = {}
	for _, holder in holders do
		for _, tool in holder:GetChildren() do
			if tool:IsA("Tool") and not owned[tool] and isGunTool(tool) then
				seen[tool] = true
				local orphan = orphans[tool]
				if not orphan then
					orphans[tool] = { since = now, tries = 0, busy = false }
				elseif not orphan.busy and orphan.tries < ADOPT_TRIES and now - orphan.since >= ADOPT_AFTER then
					orphan.busy = true
					orphan.tries += 1
					task.spawn(function()
						local ok, problem = pcall(BlasterController.forTool, tool)
						orphan.busy = false
						orphan.since = os.clock()
						if ok then
							warn(("[BlasterUi] %s had no controller: one was made for it"):format(tool.Name))
							BlasterUiController.checkNow(true)
						else
							warn(
								("[BlasterUi] making a controller for %s failed (try %d of %d):"):format(
									tool.Name,
									orphan.tries,
									ADOPT_TRIES
								),
								problem
							)
						end
					end)
				end
			end
		end
	end
	for tool, orphan in orphans do
		if not seen[tool] and not orphan.busy then
			orphans[tool] = nil
		end
	end
end

function BlasterUiController:onStart()
	-- The gun camera's over-the-shoulder step kept from here, a script that
	-- stays: bound from a gun's own, it went with that gun when it was
	-- destroyed, leaving the camera over the shoulder (ThirdPersonAimController)
	ThirdPersonAimController.start()

	-- Once whatever moved has finished moving, its own Equipped or Unequipped
	-- heard first
	local function soon()
		task.defer(BlasterUiController.checkNow, false)
	end
	local function watch(character: Model)
		character.ChildAdded:Connect(function(child)
			if child:IsA("Tool") then
				soon()
			end
		end)
		character.ChildRemoved:Connect(function(child)
			if child:IsA("Tool") then
				soon()
			end
		end)
	end
	LocalPlayer.CharacterAdded:Connect(watch)
	if LocalPlayer.Character then
		watch(LocalPlayer.Character)
	end
	-- The cutscene starting or over: a look straight away
	LocalPlayer:GetAttributeChangedSignal(RUNNING_ATTRIBUTE):Connect(soon)

	task.spawn(function()
		while true do
			task.wait(SWEEP)
			BlasterUiController.checkNow(false)
		end
	end)
end

--[=[
	The gun kept out of the hands for `owner`, or let back: put away while any
	owner keeps it, drawn again once none does. The tool stays where it is, in
	the hands, so nothing that puts it there is fought over it (uiCurtain).
]=]
function BlasterUiController.setAway(owner: string, isAway: boolean)
	if isAway then
		awayBy[owner] = true
	else
		awayBy[owner] = nil
	end
	BlasterUiController.checkNow(true)
end

-- Whether any owner keeps the gun out of the hands (setAway)
function BlasterUiController.isAway(): boolean
	return next(awayBy) ~= nil
end

-- A look now -- `force`: even while the cutscene holds them off
function BlasterUiController.checkNow(force: boolean?)
	local ok, problem = pcall(BlasterUiController._check, BlasterUiController, force)
	if not ok then
		local now = os.clock()
		if now - failWarnedAt >= WARN_EVERY then
			failWarnedAt = now
			warn("[BlasterUi] a look at the guns failed:", problem)
		end
	end
end

return BlasterUiController
