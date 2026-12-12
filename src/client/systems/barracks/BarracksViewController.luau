--!nonstrict

--[=[
	The barracks' defence map (the user, 11-18: "when interacting with the
	barracks ... open like a frame that has the same background as the upgrade
	tree ... the camera is above the grid map, and other elements of the map
	have some high transparency ... not showing the players and the npcs ...
	from there i can delete or upgrade a defence ... (for upgrade, i have to
	have it unlocked that level for that defence)").

	And from 11-20 ("i also would like to be able to place defences from that
	ui grid and move the position from that, and also be able to upgrade level
	of a defence"): a kind's own card, from the list -- its level upgraded as
	its panel in the world upgrades it, and new ones put down on the map, a
	row at a time; a placed one dragged to free cells to move it ("i want to
	just drag it and put it in a free space"); and a placed one upgraded
	straight to the highest level unlocked for its kind.

	Opened from the barracks' prompt (BarracksController). While it is up:
	  the camera    high over the grid, looking straight down (BarracksViewCamera)
	  the world     the rest of the map see-through over the tree's dark
	                backdrop, players and zombies out of sight (BarracksViewWorld)
	  the grid      its cells as tiles on a board (BarracksViewGrid)
	  the defences  each with its level; the one picked outlined, its reach
	                round it (BarracksViewMarkers)
	  placing       what is being put down or moved, on the cells under the
	                pointer (BarracksViewPlacer)
	  the screen    the tree's title plate and hint, the money, and the card
	                (BarracksViewScreen)
	The HUD, the hotbar and the touch controls are put away as the upgrade
	tree puts them away (UpgradeTreeController); the character stands still,
	empty-handed. The server does the placing, moving, upgrading and removing,
	only for someone standing at the barracks (BarracksService); a kind's level
	is bought through its panel (TycoonController), as if pressed there.

	Picking, a click picks the defence under it, and a click on nothing leaves
	the card as it is: only BACK goes back to the list (the user, 11-20).
	Pressed and dragged, a defence is moved -- let go on free cells, it goes
	there; off the grid, it is sold (the board red meanwhile); anywhere else,
	back where it stood; a right-click drops the drag. On a kind's card,
	placing it: a click (or a drag, for a row) puts new ones down, wherever it
	lands. R turns either. The wheel zooms the map, about the pointer; zoomed
	in, it is dragged about on nothing, or with the right or middle button
	held anywhere, placing or not.

	On a touch screen (the user, 11-20: "make the mobile integration"): on a
	kind's card a finger lays them as the mouse does -- a tap puts one down, a
	drag a row, each as it is let go -- or, held still MOVE_HOLD on a placed
	defence, picks that up to be moved, the card staying up (_holdToMove); off
	a card, a tap on a defence picks it, a drag on one moves it, and a drag on
	nothing moves the map. Two fingers pinch the map closer or back out and
	drag it about, dropping whatever one was doing -- on a card, the only way
	to move the map.
	No turning on touch, as in the world. The board is framed in what the
	screen leaves free of the card (bandFor), so a tablet's narrower screen or
	a phone's grown card never covers it.
	Closed with the close button or B, or on its own when the character is
	hurt or dies.

	  BarracksViewController:Open()
	  BarracksViewController:Close()
	  BarracksViewController:IsOpen()
]=]

local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Net = shared("Net")
local UIController = shared("UIController")
local SoundController = shared("SoundController")
local PlacementGrid = shared("PlacementGrid")
local PlacedDefenceController = shared("PlacedDefenceController")
local TycoonController = shared("TycoonController")
local TotemConfig = shared("TotemConfig")
local notifyError = shared("notifyError")
local BarracksViewCamera = shared("BarracksViewCamera")
local BarracksViewWorld = shared("BarracksViewWorld")
local BarracksViewGrid = shared("BarracksViewGrid")
local BarracksViewMarkers = shared("BarracksViewMarkers")
local BarracksViewPlacer = shared("BarracksViewPlacer")
local BarracksViewScreen = shared("BarracksViewScreen")
local placedUpgrade = shared("placedUpgrade")

local LocalPlayer = Players.LocalPlayer

local ns = Net.Client("Defence")
local upgradePlacedDefence = ns:Rpc("UpgradePlacedDefence")
local removePlacedDefence = ns:Rpc("RemovePlacedDefence")
local placeFromMap = ns:Rpc("PlaceFromMap")
local movePlacedDefence = ns:Rpc("MovePlacedDefence")

-- Who has the HUD hidden while the map is up, to UIController (HideScreens)
local SCREENS_OWNER = "BarracksView"
-- Screens on show with the HUD that UIController does not run, put away with
-- it, as the upgrade tree puts them away: Satchel's hotbar, the look-at line
local ALSO_HIDDEN = { "BackpackGui", "PromptMessage" }

-- Where the placed defences' parts live (BarracksService)
local PLACED_FOLDER = "PlacedDefences"
local PLACED_TAG = "PlacedDefence"

-- The key that closes it, the one that turns what is being put down, and the
-- actions' names
local LEAVE_KEY = Enum.KeyCode.B
local LEAVE_ACTION = "BarracksViewLeave"
local TURN_KEY = Enum.KeyCode.R
local TURN_ACTION = "BarracksViewTurn"
-- The wheel, zooming the map (BarracksViewCamera:zoomAt)
local ZOOM_ACTION = "BarracksViewZoom"

-- A press on a defence is a drag once the pointer has gone this far from where
-- it pressed, in pixels -- a finger further, which never holds quite still --
-- and short of it, only a click that picked it. Dragged, it fades this much
-- where it stands.
local DRAG_START_MOUSE = 8
local DRAG_START_TOUCH = 16
local DRAG_FADE = 0.6

-- A touch screen's finger on the map. On a kind's card it lays them as the
-- mouse does: down on the grid, a row starts there and then -- let go where it
-- came down, one goes down; dragged, the whole row, as it is let go (the
-- user, 11-21: "you shouldnt wait 0.3 seconds to start draging defences") --
-- and two fingers move the map. Held still MOVE_HOLD on a placed defence
-- there, that one is picked up to be moved instead; dragged first, past
-- TAP_SLOP pixels, a row starts from it. Off a card, let go within TAP_SLOP
-- of where it came down, a tap; dragged further first, it moves the map.
local TAP_SLOP = 10
local MOVE_HOLD = 0.35

-- How far left of the card the board's band ends, in design pixels, on a
-- screen whose card reaches into it (bandFor): as far as on the 16:9 design;
-- and the least the band is across or down, whatever the screen
local BAND_CARD_GAP = 22
local BAND_MIN = 200

-- The board and the defences come in a moment into the camera's flight up
local GRID_AT = 0.45
local MARKERS_AT = 0.8

-- The barracks' own panel in the world: what the map's barracks upgrade buys
-- through (TycoonController), and what the server says once the grid has grown
local BARRACKS_PANEL = "UpgradeBarracks"
local GRID_LINES_ATTRIBUTE = "GridLines"

local OPEN_SOUND = "MenuOpen"
local CLOSE_SOUND = "MenuClose"
local WHOOSH_SOUND = "IntroWhoosh"
local PICK_SOUND = "ShowcaseSelect"
local UNPICK_SOUND = "ShowcaseDeselect"
local UPGRADE_SOUND = "TycoonUpgrade"

-- What the server's refusals mean to the player
local REFUSALS = {
	locked = "Upgrade it in the defences list first!",
	money = "Not enough money!",
	max = "It's as strong as it gets!",
	far = "Stand at the barracks to manage your defences!",
	gone = "That defence isn't there any more.",
	kind = "That one can't be changed from here.",
	blocked = "It can't go there!",
}

--[=[
	A request the server never answered, or turned away without a reason --
	its own error, the network's timeout or its rate limit: said on screen,
	not only written to the log, so the map never just looks dead (the user,
	12-10, a phone video: a row let go on free cells, green, and nothing put
	down and nothing said).
]=]
local FAILED = "Couldn't reach the server. Try again!"
-- How long the map waits on one answer before it lets go of it and takes
-- input again: past the network's own timeout (10 s)
local BUSY_LIMIT = 12
-- A row whose request failed is asked for once more, this long after: a rate
-- limit or a lost answer is gone by then, and the server refuses the cells a
-- first one did fill, so nothing goes down twice
local RETRY_AFTER = 0.5

-- The map waiting on an answer or not, its card told -- the flag set first,
-- and the card's redraw never able to leave it set with nothing sent
local function setBusy(view, on: boolean)
	view.busy = on
	view.busyAt = if on then os.clock() else nil
	local ok, err = pcall(view.screen.busy, view.screen, on)
	if not ok then
		warn("[Barracks] the card's busy look failed:", err)
	end
end

-- Whether the map is waiting on an answer. One gone unanswered past
-- BUSY_LIMIT is let go of, so placing never stays dead till the map is shut.
local function waiting(view): boolean
	if view.busy and view.busyAt and os.clock() - view.busyAt > BUSY_LIMIT then
		warn("[Barracks] an answer never came: the map takes input again")
		view.moving = nil
		view.upgrading = nil
		setBusy(view, false)
	end
	return view.busy == true
end

local BarracksViewController = {
	_view = nil,
	_closing = false,
}

-- The defence grid's surface: what PlacementGrid places on
local function gridSurface(): Instance?
	for _, surface in CollectionService:GetTagged(PlacementGrid.TAG) do
		if surface:IsDescendantOf(workspace) then
			return surface
		end
	end
	return nil
end

-- The player's movement controls (the PlayerModule's), or nil
local function controls()
	local playerScripts = LocalPlayer:FindFirstChildOfClass("PlayerScripts")
	local module = playerScripts and playerScripts:FindFirstChild("PlayerModule")
	if not module then
		return nil
	end
	local ok, playerModule = pcall(require, module)
	return if ok and playerModule and playerModule.GetControls then playerModule:GetControls() else nil
end

-- The placed defence a hit belongs to: the part the server stands for it
local function placedOf(instance: Instance?): BasePart?
	local node = instance
	while node and node ~= workspace do
		if node:IsA("BasePart") and CollectionService:HasTag(node, PLACED_TAG) then
			return node
		end
		node = node.Parent
	end
	return nil
end

-- The part a grid surface is measured by: itself, or its model's PrimaryPart
local function padOf(surface: Instance): BasePart?
	if surface:IsA("BasePart") then
		return surface
	end
	return if surface:IsA("Model") then surface.PrimaryPart else nil
end

--[=[
	Where a point in the world shows on the screen, in viewport pixels, with the
	camera at `cframe` and a vertical field of view of `fov` degrees: where it
	will show once the camera has got there, wherever it is now.
]=]
local function projected(cframe: CFrame, fov: number, viewport: Vector2, point: Vector3): Vector2
	local relative = cframe:PointToObjectSpace(point)
	local depth = math.max(-relative.Z, 1e-3)
	local half = math.tan(math.rad(fov) / 2)
	local x = relative.X / (depth * half * viewport.X / math.max(viewport.Y, 1))
	local y = relative.Y / (depth * half)
	return Vector2.new((1 + x) / 2 * viewport.X, (1 - y) / 2 * viewport.Y)
end

-- Where an input is on the screen, in viewport pixels: the mouse's, or a
-- touch's (measured under the top bar; the map's panels from the top)
local function pointOf(input: InputObject): Vector2
	if input.UserInputType == Enum.UserInputType.Touch then
		return Vector2.new(input.Position.X, input.Position.Y) + GuiService:GetGuiInset()
	end
	return UserInputService:GetMouseLocation()
end

function BarracksViewController:IsOpen(): boolean
	return self._view ~= nil
end

-- ---------------------------------------------------------------------------- the HUD away and back

function BarracksViewController:_hideHud(view)
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	view.alsoHidden = {}
	if playerGui then
		for _, name in ALSO_HIDDEN do
			local screen = playerGui:FindFirstChild(name)
			if screen and screen:IsA("ScreenGui") then
				local entry = { screen = screen, was = screen.Enabled }
				screen.Enabled = false
				-- Kept hidden: Satchel shows its hotbar again as the Roblox menu closes
				entry.connection = screen:GetPropertyChangedSignal("Enabled"):Connect(function()
					if screen.Enabled then
						entry.was = true
						screen.Enabled = false
					end
				end)
				table.insert(view.alsoHidden, entry)
			end
		end
	end
	view.touchControlsWere = GuiService.TouchControlsEnabled
	GuiService.TouchControlsEnabled = false

	local keep = {}
	local gui = playerGui and playerGui:FindFirstChild(BarracksViewScreen.Name)
	if gui then
		keep[gui] = true
	end
	local messages = UIController:GetUI("NotificationFrame")
	local screen = messages and messages:FindFirstAncestorWhichIsA("ScreenGui")
	if screen then
		keep[screen] = true
	end
	UIController:HideScreens(SCREENS_OWNER, keep)
end

function BarracksViewController:_showHud(view)
	for _, entry in view.alsoHidden or {} do
		entry.connection:Disconnect()
		if entry.screen.Parent then
			entry.screen.Enabled = entry.was
		end
	end
	view.alsoHidden = {}
	if view.touchControlsWere ~= nil then
		GuiService.TouchControlsEnabled = view.touchControlsWere
		view.touchControlsWere = nil
	end
	UIController:ShowScreens(SCREENS_OWNER)
end

-- ---------------------------------------------------------------------------- picking

-- The defence under a point on the screen (viewport pixels), or nil. Cast at
-- the placed parts alone -- each fills the room its model takes -- not at
-- the models drawn over them, which share their folder (PlacedDefenceController)
function BarracksViewController:_under(point: Vector2): BasePart?
	local view = self._view
	local camera = workspace.CurrentCamera
	if not view or not camera or view.screen:covers(point) then
		return nil
	end
	local placed = CollectionService:GetTagged(PLACED_TAG)
	if #placed == 0 then
		return nil
	end
	local ray = camera:ViewportPointToRay(point.X, point.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = placed
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 5000, params)
	return hit and placedOf(hit.Instance)
end

function BarracksViewController:_pick(part: BasePart?)
	local view = self._view
	if not view then
		return
	end
	if part and not part.Parent then
		part = nil
	end
	local was = view.picked
	view.picked = part
	-- Off any kind's card: the card for this defence, or the list
	view.kindCard = nil
	view.markers:select(part)
	view.screen:show(part)
	if part ~= was then
		SoundController:Play(if part then PICK_SOUND else UNPICK_SOUND, nil, { gap = 0.05 })
	end
	-- Its health on the card as it moves
	if view.pickedWatch then
		view.pickedWatch:Disconnect()
		view.pickedWatch = nil
	end
	if part then
		view.pickedWatch = part:GetAttributeChangedSignal("Hitpoints"):Connect(function()
			if self._view == view and view.picked == part then
				view.screen:refresh()
			end
		end)
	end
end

--[=[
	A kind's own card, from the list -- nothing picked on the map meanwhile --
	and, unlocked, placing it at once: being on its card is placing it (the
	user, 11-20: "dont make the place button, being in the frame of the
	defence will allow the player to place defences"). Not unlocked yet,
	placing starts the moment it is (_listen).
]=]
function BarracksViewController:_pickKind(key: string)
	local view = self._view
	if not view then
		return
	end
	self:_stopMode()
	if view.picked then
		self:_pick(nil)
	end
	view.kindCard = key
	-- On a card again: nothing to go back to placing (_touchEnded)
	view.lastKind = nil
	view.screen:showKind(key)
	local info = placedUpgrade.readKind(key)
	if info and info.level >= 1 then
		self:_startPlacing(key, info)
	end
end

-- Off a kind's card -- or a defence's, BACK pressed: placing stops, and the
-- list is back, with no kind left to go back to placing (_touchEnded)
function BarracksViewController:_leaveKind()
	local view = self._view
	if not view then
		return
	end
	view.lastKind = nil
	self:_stopMode()
	self:_pick(nil)
end

-- A defence gone: sold, broken, moved, or swapped for its next level
function BarracksViewController:_gone(part: BasePart)
	local view = self._view
	if not view then
		return
	end
	-- Its upgrade's or its move's reply picks the new one
	if view.upgrading == part or view.moving == part then
		return
	end
	-- Being dragged, and gone some other way: nothing left to move
	if view.drag and view.drag.part == part then
		self:_endDrag()
	end
	if view.picked == part then
		self:_pick(nil)
	end
end

-- ---------------------------------------------------------------------------- placing and moving

--[=[
	Into placing new ones of `key` on the map: at the level unlocked for it,
	for its price -- what `info` (placedUpgrade.readKind) says -- until Stop.
]=]
function BarracksViewController:_startPlacing(key: string, info)
	local view = self._view
	if not view or not view.placer or not info or info.level < 1 then
		return
	end
	local stats = info.stats or {}
	if not view.placer:place(key, info.level, info.placePrice, stats.radius, stats.deadrange) then
		notifyError("That one can't be placed from here.")
		return
	end
	view.mode = "place"
	view.placing = key
	view.placingLevel = info.level
	view.markers:hover(nil)
	view.screen:setMode("place")
	self:_bindTurn(view)
	view.placer:point(self:_pointer(view))
end

--[=[
	A press on the map with a kind's card up: one of it put down there, or a
	row started from there. Not placing yet -- unlocked since, or placing never
	got going -- it starts now; not unlocked, the player is told so and the
	card stays up.
]=]
function BarracksViewController:_pressPlacing(point: Vector2)
	local view = self._view
	local key = view and view.kindCard
	if not key then
		return
	end
	if view.mode ~= "place" then
		local info = placedUpgrade.readKind(key)
		if not info or info.level < 1 then
			local before = info and info.upgrade == "order" and info.before
			local say = if before then ("Unlock the %s first!"):format(string.lower(before)) else nil
			notifyError(say or "Unlock it first to place it!")
			return
		end
		-- (Its own error said, if it can't be placed after all)
		self:_startPlacing(key, info)
		if view.mode ~= "place" then
			return
		end
	end
	view.pressed = true
	view.placer:press(point)
end

-- Whether `part` can be dragged from here: anything placed but someone else's
-- totem, which only its owner lifts (BarracksService's MovePlacement)
local function draggable(part: BasePart): boolean
	local name = part:GetAttribute("Defence")
	if type(name) == "string" and TotemConfig[name] ~= nil then
		return part:GetAttribute("Owner") == LocalPlayer.UserId
	end
	return true
end

--[=[
	A placed defence dragged off where it stands (the user, 11-20: "for move a
	placed defence i want to just drag it and put it in a free space"): it
	stays faded where it is while a see-through one follows the pointer on the
	cells under it (BarracksViewPlacer) -- R turns it -- and let go on free
	cells, it moves there (_drop).
]=]
function BarracksViewController:_beginDrag(part: BasePart, point: Vector2)
	local view = self._view
	if not view or not view.placer or waiting(view) or view.mode or not part.Parent or not draggable(part) then
		return
	end
	if not view.placer:move(part) then
		return
	end
	-- Faded where it stands, put back as it was if it stays (_endDrag)
	local faded = {}
	local model = PlacedDefenceController:GetModel(part)
	if model then
		for _, item in model:GetDescendants() do
			if item:IsA("BasePart") or item:IsA("Decal") or item:IsA("Texture") then
				local look: any = item
				faded[item] = look.LocalTransparencyModifier
				look.LocalTransparencyModifier = math.max(look.LocalTransparencyModifier, DRAG_FADE)
			end
		end
	end
	-- What selling it pays, if it can be sold: dragged off the grid, it is
	-- (_setSelling). Nil for what is never sold -- a totem, the tesla tower.
	local info = placedUpgrade.read(part)
	local refund = if info and info.removable then info.refund else nil
	view.drag = { part = part, faded = faded, dropped = false, refund = refund, selling = false }
	view.markers:hover(nil)
	view.screen:setHint("drag")
	self:_bindTurn(view)
	self:_dragTo(point)
end

--[=[
	The pointer, dragging: over the grid, where it would go follows it; off the
	grid -- past its edge, or over the panels -- it would be sold if let go
	there (the user, 11-20: "if i drag a defence outside the grid, it means i
	want to sell that defence"), and the board goes red to say so.
]=]
function BarracksViewController:_dragTo(point: Vector2?)
	local view = self._view
	local drag = view and view.drag
	if not drag or drag.dropped then
		return
	end
	local onGrid = point ~= nil and view.placer:onGrid(point)
	self:_setSelling(not onGrid)
	view.placer:point(if onGrid then point else nil)
end

-- Off the grid with one that can be sold: the board red and the hint saying
-- what it pays; anything else is only let go of there
function BarracksViewController:_setSelling(on: boolean)
	local view = self._view
	local drag = view and view.drag
	if not drag then
		return
	end
	on = on and drag.refund ~= nil
	if drag.selling == on then
		return
	end
	drag.selling = on
	view.grid:redden(on)
	if on then
		view.screen:setHint("sell", drag.refund)
	else
		view.screen:setHint("drag")
	end
end

-- The drag over: the defence back as it was where it stands -- gone already,
-- if it moved -- the board as it was, and nothing following the pointer
function BarracksViewController:_endDrag()
	local view = self._view
	local drag = view and view.drag
	if not drag then
		return
	end
	view.drag = nil
	for item, was in drag.faded do
		if item.Parent then
			local look: any = item
			look.LocalTransparencyModifier = was
		end
	end
	view.placer:stop()
	view.grid:redden(false)
	view.screen:setHint(nil)
	if view.boundTurn and not view.mode then
		ContextActionService:UnbindAction(TURN_ACTION)
		view.boundTurn = false
	end
	-- Picked up off a kind's card (_holdToMove): placing it again -- once
	-- whatever let go of it is under way, a sale asked for first (_drop)
	if drag.resume then
		task.defer(function()
			self:_resumePlacing(view, drag.resume)
		end)
	end
end

-- Let go: off the grid, sold; on free cells, moved there; anywhere else, back
-- where it stood
function BarracksViewController:_drop(point: Vector2?)
	local view = self._view
	local drag = view and view.drag
	if not drag or drag.dropped then
		return
	end
	if drag.selling then
		local part = drag.part
		self:_endDrag()
		self:_remove(part, nil)
		return
	end
	local action = view.placer:release(point)
	if action and action.kind == "move" and not waiting(view) then
		-- Held where it was let go, till the server answers (_moveTo)
		drag.dropped = true
		self:_moveTo(action)
		return
	end
	if action and action.kind == "none" and action.why == "blocked" then
		notifyError(REFUSALS.blocked)
	end
	self:_endDrag()
end

-- Back to picking
function BarracksViewController:_stopMode()
	local view = self._view
	if not view or not view.mode then
		return
	end
	view.mode = nil
	view.placing = nil
	view.placingLevel = nil
	view.placer:stop()
	view.screen:setMode(nil)
	if view.boundTurn then
		ContextActionService:UnbindAction(TURN_ACTION)
		view.boundTurn = false
	end
end

function BarracksViewController:_bindTurn(view)
	if view.boundTurn then
		return
	end
	ContextActionService:BindActionAtPriority(TURN_ACTION, function(_, state)
		if state == Enum.UserInputState.Begin and self._view == view then
			view.placer:turn()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value, TURN_KEY)
	view.boundTurn = true
end

-- The pointer on the map now, nil over the panels or with no mouse to ask
function BarracksViewController:_pointer(view): Vector2?
	if not UserInputService.MouseEnabled then
		return nil
	end
	local point = UserInputService:GetMouseLocation()
	if view.screen:covers(point) then
		return nil
	end
	return point
end

-- What placing was let go with: asked of the server
function BarracksViewController:_act(action)
	local view = self._view
	if not view or not action then
		return
	end
	if action.kind == "none" then
		notifyError(if action.why == "money" then REFUSALS.money else REFUSALS.blocked)
		return
	end
	if waiting(view) then
		-- Let go while the last one is still being asked about: asked for next,
		-- once that is answered, rather than dropped without a word
		if action.kind == "place" then
			view.queued = action
		end
		return
	end
	if action.kind == "place" then
		self:_placeRow(action)
	end
end

function BarracksViewController:_placeRow(action, retried: boolean?)
	local view = self._view
	setBusy(view, true)
	-- The answer in: the map takes input again, if it is still up
	local function settle(): boolean
		if self._view ~= view then
			return false
		end
		setBusy(view, false)
		return true
	end
	-- What was let go while this was being asked about, asked for now
	local function nextQueued()
		local queued = view.queued
		view.queued = nil
		if queued and self._view == view and not waiting(view) then
			self:_placeRow(queued)
		end
	end
	placeFromMap
		:Request(action.key, view.surface, action.cells, action.turns, action.size)
		:andThen(function(placed, why)
			if not settle() then
				return
			end
			if type(placed) ~= "number" or placed < 1 then
				notifyError(REFUSALS[why] or "Couldn't place it right now!")
			end
			nextQueued()
		end)
		:catch(function(err)
			warn("[Barracks] place request failed:", err)
			if not settle() then
				return
			end
			-- Asked for once more a moment on, unseen; failing again, said
			if not retried then
				setBusy(view, true)
				task.delay(RETRY_AFTER, function()
					if self._view == view then
						setBusy(view, false)
						self:_placeRow(action, true)
					end
				end)
				return
			end
			notifyError(FAILED)
			nextQueued()
		end)
end

function BarracksViewController:_moveTo(action)
	local view = self._view
	local part = action.part
	if not part or not part.Parent then
		self:_endDrag()
		return
	end
	local wasPicked = view.picked == part
	view.busy = true
	view.moving = part
	setBusy(view, true)
	movePlacedDefence
		:Request(part, view.surface, action.cellX, action.cellZ, action.turns)
		:andThen(function(newPart, why)
			if self._view ~= view then
				return
			end
			view.busy = false
			view.moving = nil
			setBusy(view, false)
			self:_endDrag()
			if typeof(newPart) == "Instance" and newPart:IsA("BasePart") then
				-- The card follows it, if it was up
				if wasPicked or view.picked == part then
					self:_pick(newPart)
				end
				return
			end
			notifyError(REFUSALS[why] or "Couldn't move it right now!")
			if not part.Parent and view.picked == part then
				self:_pick(nil)
			end
		end)
		:catch(function(err)
			if self._view == view then
				view.busy = false
				view.moving = nil
				setBusy(view, false)
				self:_endDrag()
			end
			warn("[Barracks] move request failed:", err)
			notifyError(FAILED)
		end)
end

-- ---------------------------------------------------------------------------- upgrading and removing

function BarracksViewController:_upgrade(part: BasePart, info)
	local view = self._view
	if not view or waiting(view) or view.mode or not part or not part.Parent then
		return
	end
	-- The model of the level it goes to, measured here as placing one
	-- measures it: the server stands the new part to its height
	local template = PlacedDefenceController:GetTemplate(info.key, info.target or info.level + 1)
	local size = if template and template:IsA("Model") then template:GetExtentsSize() else nil

	view.busy = true
	view.upgrading = part
	setBusy(view, true)
	upgradePlacedDefence
		:Request(part, size)
		:andThen(function(newPart, why)
			if self._view ~= view then
				return
			end
			view.busy = false
			view.upgrading = nil
			setBusy(view, false)
			if typeof(newPart) == "Instance" and newPart:IsA("BasePart") then
				SoundController:Play(UPGRADE_SOUND)
				self:_pick(newPart)
				return
			end
			notifyError(REFUSALS[why] or "Couldn't upgrade it right now!")
			-- The one it was is gone after all: nothing left to show
			if not part.Parent then
				self:_pick(nil)
			end
		end)
		:catch(function(err)
			if self._view == view then
				view.busy = false
				view.upgrading = nil
				setBusy(view, false)
			end
			warn("[Barracks] upgrade request failed:", err)
			notifyError(FAILED)
		end)
end

-- A kind's next level, bought through its panel as if pressed there: its
-- checks, its refusals and its answer (TycoonController)
function BarracksViewController:_upgradeKind(key: string)
	if not TycoonController:Buy("Upgrade" .. key) then
		local info = placedUpgrade.readKind(key)
		notifyError(
			if info and info.before
				then ("Unlock the %s first!"):format(string.lower(info.before))
				else "That can't be upgraded right now!"
		)
	end
end

-- The barracks' next level, bought through their panel as if pressed there:
-- its checks, its refusals, its answer (TycoonController)
function BarracksViewController:_upgradeBarracks()
	if not TycoonController:Buy(BARRACKS_PANEL) then
		notifyError("The barracks can't be upgraded right now!")
	end
end

--[=[
	The barracks' upgrade under the board's near edge (-X, the foot of the
	screen): where the camera has it once there, or -- given the camera's
	`cframe` and `fov` -- where it has it now, zoomed; `glide` eases it over.
]=]
function BarracksViewController:_placeBarracks(view, glide: boolean?, cframe: CFrame?, fov: number?)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local grid = view.grid
	local edge = Vector3.new(grid.centre.X - grid.sizeX / 2, grid.centre.Y, grid.centre.Z)
	local at = cframe or view.camera:target()
	local point = projected(at, fov or BarracksViewCamera.FOV, camera.ViewportSize, edge)
	view.screen:placeBarracks(point, glide)
end

--[=[
	The map zoomed, or panned with it: the barracks' upgrade kept under the
	board's edge, and what follows the pointer -- being put down, or dragged --
	kept under it, though the pointer has not moved.
]=]
function BarracksViewController:_cameraMoved(view, cframe: CFrame, fov: number)
	if self._view ~= view then
		return
	end
	self:_placeBarracks(view, false, cframe, fov)
	if not UserInputService.MouseEnabled then
		return
	end
	local pointer = self:_pointer(view)
	if view.drag then
		if pointer then
			self:_dragTo(pointer)
		end
	elseif view.mode then
		view.placer:point(pointer)
	end
end

--[=[
	The band of the design the board is framed in on this screen: the camera's
	own on a 16:9 screen or a wider one, which shows all of it; on a narrower
	one -- a tablet -- or one whose card has grown into it -- a small phone --
	only what the screen shows, left of the card (the mobile integration,
	11-20). The same band, field for field, wherever nothing is cut.
]=]
local function bandFor()
	local camera = workspace.CurrentCamera
	local band = BarracksViewCamera.BAND
	if not camera then
		return band
	end
	local viewport = camera.ViewportSize
	local design = BarracksViewCamera.DESIGN
	-- Design pixels show at this many screen pixels, about the screen's middle
	local scale = viewport.Y / design.Y
	if scale <= 0 or viewport.X <= 0 then
		return band
	end
	local shownLeft = design.X / 2 - viewport.X / scale / 2
	local cardLeft = design.X / 2 + (BarracksViewScreen.cardLeft(viewport) - viewport.X / 2) / scale
	local left = math.max(band.left, shownLeft + band.left)
	local right = math.min(band.right, cardLeft - BAND_CARD_GAP)
	-- Low enough to leave the barracks' upgrade room over the hint: the board
	-- fills FILL of the band about its middle, its edge that far down at most
	local fill = BarracksViewCamera.FILL
	local floor = BarracksViewScreen.boardFloor(viewport)
	local bottom = math.min(band.bottom, (floor - band.top * (1 - fill) / 2) / ((1 + fill) / 2))
	-- Never thinner than this, however little a screen leaves free (a phone
	-- held upright)
	right = math.max(right, left + BAND_MIN)
	bottom = math.max(bottom, band.top + BAND_MIN)
	return { left = left, top = band.top, right = right, bottom = bottom }
end

-- Whether two bands are the same, to the design pixel
local function sameBand(a, b): boolean
	return a ~= nil
		and b ~= nil
		and math.abs(a.left - b.left) < 0.5
		and math.abs(a.right - b.right) < 0.5
		and math.abs(a.top - b.top) < 0.5
		and math.abs(a.bottom - b.bottom) < 0.5
end

-- ---------------------------------------------------------------------------- touch

--[=[
	A finger coming down on the map. Alone: on a kind's card, a row starts
	under it at once (_startRow) -- a tap puts one down, a drag the row, as it
	is let go -- but on a placed defence it waits: held still MOVE_HOLD, that
	one is picked up to be moved (_touchStep), dragged first, the row starts
	from it. Off a card, on a defence it picks it -- dragged, moves it -- and
	on nothing a drag moves the map. A second finger drops whatever the first
	was doing, and the two pinch the map closer or back out, and drag it
	about. A third does nothing.
]=]
function BarracksViewController:_touchBegan(view, input: InputObject)
	local point = pointOf(input)
	if view.screen:covers(point) then
		return
	end
	local others = {}
	for finger in view.fingers do
		table.insert(others, finger)
	end
	view.fingers[input] = true
	if #others == 0 then
		if view.drag then
			return
		end
		local now = os.clock()
		if view.kindCard then
			-- On a placed defence, held still it is picked up to be moved
			-- (_touchStep, _holdToMove); anywhere else, the row starts now
			local part = self:_under(point)
			local defence = if part and draggable(part) then part else nil
			view.touch = {
				input = input,
				from = point,
				last = point,
				at = now,
				phase = "waiting",
				placing = true,
				defence = defence,
			}
			if not defence then
				self:_startRow(view, view.touch, point)
			end
			return
		end
		local part = self:_under(point)
		if part then
			self:_stopMode()
			self:_pick(part)
			if not waiting(view) then
				view.press = { part = part, at = point }
			end
			view.touch = { input = input, phase = "defence" }
		else
			view.touch = { input = input, from = point, last = point, at = now, phase = "waiting", placing = false }
		end
		return
	end
	if #others == 1 and not view.pinch then
		self:_dropTouch(view)
		local other = others[1]
		local a = pointOf(other)
		view.pinch = { a = other, b = input, distance = math.max((a - point).Magnitude, 1) }
		view.camera:pinchStart((a + point) / 2)
	end
end

function BarracksViewController:_touchMoved(view, input: InputObject)
	if not view.fingers[input] then
		return
	end
	local point = pointOf(input)
	local pinch = view.pinch
	if pinch then
		if input == pinch.a or input == pinch.b then
			local a, b = pointOf(pinch.a), pointOf(pinch.b)
			view.camera:pinchTo((a + b) / 2, (a - b).Magnitude / pinch.distance)
		end
		return
	end
	local touch = view.touch
	if not touch or touch.input ~= input then
		return
	end
	local over = if view.screen:covers(point) then nil else point
	if touch.phase == "waiting" then
		if (point - touch.from).Magnitude > TAP_SLOP then
			if touch.placing then
				-- Dragged off a placed defence before it was held: the row, from
				-- where the finger came down
				self:_startRow(view, touch, touch.from)
				if touch.phase == "row" then
					view.placer:point(over)
				end
			else
				-- Far enough to be a drag: the map, caught up with it
				touch.phase = "pan"
				view.camera:panBy(point - touch.from)
				touch.last = point
			end
		end
	elseif touch.phase == "pan" then
		view.camera:panBy(point - touch.last)
		touch.last = point
	elseif touch.phase == "row" then
		view.placer:point(over)
	elseif touch.phase == "defence" then
		if view.drag then
			self:_dragTo(over)
		elseif view.press and (point - view.press.at).Magnitude >= DRAG_START_TOUCH then
			local part = view.press.part
			view.press = nil
			self:_beginDrag(part, point)
		end
	end
end

function BarracksViewController:_touchEnded(view, input: InputObject)
	if not view.fingers[input] then
		return
	end
	view.fingers[input] = nil
	local point = pointOf(input)
	local over = if view.screen:covers(point) then nil else point
	local pinch = view.pinch
	if pinch then
		if input == pinch.a or input == pinch.b then
			view.pinch = nil
			view.camera:pinchEnd()
			-- The one still down does nothing more until it is let go too
			local other = if input == pinch.a then pinch.b else pinch.a
			if view.fingers[other] then
				view.touch = { input = other, phase = "spent" }
			end
		end
		return
	end
	local touch = view.touch
	if not touch or touch.input ~= input then
		return
	end
	view.touch = nil
	if touch.phase == "waiting" and touch.placing then
		-- A tap on one of the kind being placed, at the very level it would be
		-- placed at: nothing to put over it -- its own card instead, to upgrade
		-- or remove it (the user, 11-21: "on mobile if its same level defence
		-- and i click on it, oppen the defence ui that lets me delete that
		-- defence")
		local part = touch.defence
		if part and part.Parent and self:_sameAsPlacing(view, part) then
			-- Remembered, so a tap back on an empty spot goes on placing it
			view.lastKind = view.kindCard
			self:_stopMode()
			self:_pick(part)
			return
		end
		-- A tap: one put down where it was
		self:_tapPlace(view, point, over)
	elseif touch.phase == "waiting" and view.lastKind and not view.kindCard then
		-- A tap on an empty spot, a defence's card up after one was tapped while
		-- placing: back to placing the kind it was, one put down there (the
		-- user, 11-21: "if i move back to an empty space, i should be able to
		-- continue puttin the last selected defence")
		local key = view.lastKind
		self:_pickKind(key)
		self:_tapPlace(view, point, over)
	elseif touch.phase == "row" then
		view.pressed = false
		self:_act(view.placer:release(over))
		view.placer:point(nil)
	elseif touch.phase == "defence" then
		view.press = nil
		if view.drag then
			self:_drop(over)
		end
	end
end

-- Each frame: a finger held still MOVE_HOLD on a placed defence, a kind's card
-- up, picks that up to be moved (_holdToMove)
function BarracksViewController:_touchStep(view)
	local touch = view.touch
	if not touch or touch.phase ~= "waiting" or not touch.defence or os.clock() - touch.at < MOVE_HOLD then
		return
	end
	self:_holdToMove(view, touch)
end

-- Whether `part` is what the kind's card up would put down: its kind, at the
-- level that kind is placed at now
function BarracksViewController:_sameAsPlacing(view, part: BasePart): boolean
	local key = view.kindCard
	if not key or part:GetAttribute("Defence") ~= key then
		return false
	end
	local level = view.placingLevel
	if level == nil then
		local info = placedUpgrade.readKind(key)
		level = info and info.level
	end
	return level ~= nil and part:GetAttribute("Level") == level
end

-- A finger's row on a kind's card, started from `point`: shown from there at
-- once, put down as it is let go (_touchEnded) -- as the mouse's press starts
-- one. Nothing more for that finger if placing cannot start (not unlocked).
function BarracksViewController:_startRow(view, touch, point: Vector2)
	self:_pressPlacing(point)
	touch.phase = if view.pressed then "row" else "spent"
end

-- One put down where a finger tapped, on a kind's card: pressed and let go in
-- the one place (_pressPlacing, the placer's release)
function BarracksViewController:_tapPlace(view, point: Vector2, over: Vector2?)
	self:_pressPlacing(point)
	if view.pressed then
		view.pressed = false
		self:_act(view.placer:release(over))
		view.placer:point(nil)
	end
end

--[=[
	A finger held still on a placed defence while a kind's card is up: that
	defence picked up to be moved, as it would be off a card (the user, 11-21:
	"on mobile if i hold an already placed defence, i should be able to move
	it, no matter the fact that i have a defence ui opened"). The card stays
	up: its placing stops while the defence is carried, and starts again once
	it is let go of (_endDrag).
]=]
function BarracksViewController:_holdToMove(view, touch)
	local part = touch.defence
	touch.phase = "spent"
	if not part.Parent or waiting(view) or view.drag then
		return
	end
	local key = view.kindCard
	self:_stopMode()
	self:_beginDrag(part, pointOf(touch.input))
	if not view.drag then
		-- It could not be picked up: placing again, as before
		self:_resumePlacing(view, key)
		return
	end
	view.drag.resume = key
	touch.phase = "defence"
	SoundController:Play(PICK_SOUND, nil, { gap = 0.05 })
end

-- Placing `key` again, its card still up and nothing else under way
function BarracksViewController:_resumePlacing(view, key: string?)
	if not key or self._view ~= view or view.kindCard ~= key or view.mode or view.drag then
		return
	end
	local info = placedUpgrade.readKind(key)
	if info and info.level >= 1 then
		self:_startPlacing(key, info)
	end
end

-- The one finger's doing dropped: a row not laid, a dragged defence back
-- where it stood, the map left where it is
function BarracksViewController:_dropTouch(view)
	local touch = view.touch
	view.touch = nil
	view.press = nil
	if not touch then
		return
	end
	if touch.phase == "row" then
		view.pressed = false
		view.placer:cancel()
	elseif touch.phase == "defence" and view.drag and not view.drag.dropped then
		self:_endDrag()
	end
end

-- Fingers gone without being let go -- the menu opened over them, the window
-- left -- forgotten, and what they were doing with them
function BarracksViewController:_forgetFingers(view)
	self:_dropTouch(view)
	table.clear(view.fingers)
	if view.pinch then
		view.pinch = nil
		view.camera:pinchEnd()
	end
end

--[=[
	The grid grown under the map -- the barracks upgraded, from here or at
	their panel (growBarracksGround): the board drawn again at its new size,
	there at once, with the light across it to say so; the camera eased out to
	frame it; placing measured against it; the upgrade under its edge again.
]=]
function BarracksViewController:_regrid()
	local view = self._view
	if not view or self._closing then
		return
	end
	local old = view.grid
	local grid = BarracksViewGrid.new(view.surface, view.folder)
	if not grid then
		return
	end
	if
		math.abs(grid.sizeX - old.sizeX) < 0.01
		and math.abs(grid.sizeZ - old.sizeZ) < 0.01
		and (grid.centre - old.centre).Magnitude < 0.01
	then
		return
	end
	view.grid = grid
	if view.gridIn then
		-- The old one goes once the new one's tiles are down, not before
		grid:enter(true, function()
			old:destroy()
		end)
		if view.drag and view.drag.selling then
			grid:redden(true)
		end
	else
		old:destroy()
	end
	view.camera:retarget(grid.centre, grid.sizeX, grid.sizeZ, view.band)
	view.placer:refresh()
	self:_placeBarracks(view, true)
end

function BarracksViewController:_remove(part: BasePart, _info)
	local view = self._view
	if not view or waiting(view) or view.mode or not part or not part.Parent then
		return
	end
	-- Burst apart on this screen as it goes, heard as this player's sale
	PlacedDefenceController:MarkSold(part)
	view.busy = true
	setBusy(view, true)
	removePlacedDefence
		:Request(part)
		:andThen(function(ok, why)
			if self._view == view then
				view.busy = false
				setBusy(view, false)
			end
			if ok ~= true then
				PlacedDefenceController:MarkSold(part, false)
				notifyError(REFUSALS[why] or "Couldn't remove it right now!")
			end
		end)
		:catch(function(err)
			PlacedDefenceController:MarkSold(part, false)
			if self._view == view then
				view.busy = false
				setBusy(view, false)
			end
			warn("[Barracks] remove request failed:", err)
			notifyError(FAILED)
		end)
end

-- ---------------------------------------------------------------------------- open and close

function BarracksViewController:Open()
	if self._view or self._closing then
		return
	end
	-- Held back till the tutorial is finished (TutorialLockMap, TutorialService;
	-- BarracksController offers no prompt for it meanwhile)
	if workspace:GetAttribute("TutorialLockMap") == true then
		return
	end
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	-- Hands full would leave something being carried, or aimed for placing,
	-- under a click meant for the map
	if LocalPlayer:GetAttribute("Carry") then
		notifyError("Put down what you're carrying first!")
		return
	end
	local surface = gridSurface()
	if not surface then
		warn("[Barracks] no Placeble surface: there is no defence grid to show")
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = "BarracksView"
	folder.Parent = workspace
	local grid = BarracksViewGrid.new(surface, folder)
	if not grid then
		folder:Destroy()
		warn("[Barracks] the defence grid has no cells to show")
		return
	end

	humanoid:UnequipTools()
	local view = {
		folder = folder,
		grid = grid,
		surface = surface,
		humanoid = humanoid,
		connections = {},
		picked = nil,
		busy = false,
		mode = nil,
		-- Fingers on the map now (a touch screen: _touchBegan)
		fingers = {},
		-- The band of the screen the board is framed in (bandFor)
		band = bandFor(),
	}
	self._view = view

	local playerControls = controls()
	if playerControls then
		playerControls:Disable()
		view.controls = playerControls
	end

	view.camera = BarracksViewCamera.new(grid.centre, grid.sizeX, grid.sizeZ, view.band)
	-- Left as they are: the defences (their parts and the models drawn over
	-- them share the folder) and the grid's own surface
	local keep: { Instance } = { surface }
	local placed = workspace:FindFirstChild(PLACED_FOLDER)
	if placed then
		table.insert(keep, placed)
	end
	view.world = BarracksViewWorld.new(keep, grid.centre)
	view.markers = BarracksViewMarkers.new(folder, grid.centre)
	view.markers.onGone = function(part)
		self:_gone(part)
	end
	view.placer = BarracksViewPlacer.new(surface, folder, view.markers)
	view.screen = BarracksViewScreen.new({
		onClose = function()
			self:Close()
		end,
		onBack = function()
			self:_leaveKind()
		end,
		onKind = function(key)
			self:_pickKind(key)
		end,
		onUpgrade = function(part, info)
			self:_upgrade(part, info)
		end,
		onRemove = function(part, info)
			self:_remove(part, info)
		end,
		onUpgradeKind = function(key)
			self:_upgradeKind(key)
		end,
		onUpgradeBarracks = function()
			self:_upgradeBarracks()
		end,
		onPreview = function(info)
			if info and info.nextStats then
				view.markers:preview(info.nextStats.radius, info.nextStats.deadrange)
			else
				view.markers:preview(nil)
			end
		end,
	})

	self:_placeBarracks(view)
	view.camera.onMoved = function(cframe, fov)
		self:_cameraMoved(view, cframe, fov)
	end

	self:_hideHud(view)
	SoundController:Play(OPEN_SOUND, nil, { gap = 0.1 })
	SoundController:Play(WHOOSH_SOUND, nil, { gap = 0.5 })
	view.camera:enter()
	view.world:enter(folder)
	view.screen:enter()
	task.delay(GRID_AT, function()
		if self._view == view then
			-- (A new one, if the grid grew meanwhile: _regrid)
			view.grid:enter()
			view.gridIn = true
		end
	end)
	task.delay(MARKERS_AT, function()
		if self._view == view then
			view.markers:enter()
		end
	end)

	self:_listen(view)
end

function BarracksViewController:_listen(view)
	local function on(signal: RBXScriptSignal, handler)
		table.insert(view.connections, signal:Connect(handler))
	end

	-- The pointer over the map: the map itself follows it while dragged about;
	-- what is being put down or dragged follows it; a press on a defence
	-- becomes a drag once it has gone far enough; otherwise the defence under
	-- the mouse is outlined
	on(UserInputService.InputChanged, function(input: InputObject)
		if self._view ~= view then
			return
		end
		local kind = input.UserInputType
		-- A finger: its own ways (_touchMoved)
		if kind == Enum.UserInputType.Touch then
			self:_touchMoved(view, input)
			return
		end
		if kind ~= Enum.UserInputType.MouseMovement then
			return
		end
		local point = pointOf(input)
		local pan = view.pan
		if pan then
			if pan.moving then
				view.camera:panBy(point - pan.last)
				pan.last = point
			elseif (point - pan.at).Magnitude >= DRAG_START_MOUSE then
				-- Far enough to be a drag: the map caught up with the pointer
				pan.moving = true
				view.camera:panBy(point - pan.at)
				pan.last = point
			end
		end
		local over = if view.screen:covers(point) then nil else point
		if view.drag then
			self:_dragTo(over)
		elseif view.mode then
			view.placer:point(over)
		elseif view.press then
			if (point - view.press.at).Magnitude >= DRAG_START_MOUSE then
				local part = view.press.part
				view.press = nil
				self:_beginDrag(part, point)
			end
		elseif kind == Enum.UserInputType.MouseMovement then
			view.markers:hover(self:_under(point))
		end
	end)
	-- Pressed on the map. Nothing on it takes the card back to the list: only
	-- BACK does (the user, 11-20: "only the back button acts as a back
	-- button"). On a kind's card the map is for placing it, so a press puts
	-- one down -- or starts a row -- wherever it lands, on a defence or not.
	-- Otherwise the defence under it is picked -- and held, a drag may follow
	-- -- and on nothing, the card stays as it is, and held, the map is dragged
	-- about (zoomed in: the user, 11-20, "i cannot drag to move camera when
	-- zoomed"). The right or middle button held drags the map about too,
	-- placing or not; a right-click drops a defence's drag where it started.
	on(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		if processed or self._view ~= view then
			return
		end
		local kind = input.UserInputType
		-- A finger: its own ways (_touchBegan)
		if kind == Enum.UserInputType.Touch then
			self:_touchBegan(view, input)
			return
		end
		if kind == Enum.UserInputType.MouseButton2 or kind == Enum.UserInputType.MouseButton3 then
			if kind == Enum.UserInputType.MouseButton2 and view.drag and not view.drag.dropped then
				self:_endDrag()
				return
			end
			local point = pointOf(input)
			if not view.screen:covers(point) then
				view.pan = { input = kind, at = point, last = point, moving = false }
			end
			return
		end
		if kind ~= Enum.UserInputType.MouseButton1 then
			return
		end
		local point = pointOf(input)
		if view.screen:covers(point) or view.drag then
			return
		end
		if view.kindCard then
			self:_pressPlacing(point)
			return
		end
		local part = self:_under(point)
		if not part then
			view.pan = { input = kind, at = point, last = point, moving = false }
			return
		end
		self:_stopMode()
		self:_pick(part)
		if not waiting(view) then
			view.press = { part = part, at = point }
		end
	end)
	-- Let go: the map left where it was dragged to; what was being put down
	-- goes down; what was dragged, moved
	on(UserInputService.InputEnded, function(input: InputObject)
		if self._view ~= view then
			return
		end
		local kind = input.UserInputType
		-- A finger: its own ways (_touchEnded)
		if kind == Enum.UserInputType.Touch then
			self:_touchEnded(view, input)
			return
		end
		if view.pan and view.pan.input == kind then
			view.pan = nil
		end
		if kind ~= Enum.UserInputType.MouseButton1 then
			return
		end
		local point = pointOf(input)
		local over = if view.screen:covers(point) then nil else point
		view.press = nil
		if view.drag then
			self:_drop(over)
			return
		end
		if not view.mode or not view.pressed then
			return
		end
		view.pressed = false
		self:_act(view.placer:release(over))
	end)

	-- The card kept true: the money, what is unlocked, what stands on the grid
	local function refresh()
		if self._view == view then
			view.screen:refresh()
		end
	end
	on(workspace:GetAttributeChangedSignal("Dollars"), refresh)
	for key, kind in placedUpgrade.Kinds do
		on(workspace:GetAttributeChangedSignal(kind.unlocked), function()
			refresh()
			if self._view ~= view then
				return
			end
			-- Placing this kind as it was upgraded: new ones at the new level
			if view.mode == "place" and view.placing == key then
				local info = placedUpgrade.readKind(key)
				if info and info.level ~= view.placingLevel then
					local stats = info.stats or {}
					if view.placer:place(key, info.level, info.placePrice, stats.radius, stats.deadrange) then
						view.placingLevel = info.level
						view.placer:point(self:_pointer(view))
					end
				end
			-- Its card up as it was unlocked: placing it, from now
			elseif not view.mode and view.kindCard == key and not view.drag then
				local info = placedUpgrade.readKind(key)
				if info and info.level >= 1 then
					self:_startPlacing(key, info)
				end
			end
		end)
	end
	on(CollectionService:GetInstanceAddedSignal(PLACED_TAG), function()
		if not view.picked then
			task.defer(refresh)
		end
	end)
	on(CollectionService:GetInstanceRemovedSignal(PLACED_TAG), function()
		if not view.picked then
			task.defer(refresh)
		end
	end)

	-- The grid grown under the map, the barracks upgraded here or at their
	-- panel: once a frame, however many of its changes arrive (_regrid)
	local function grown()
		if self._view ~= view or view.regridding then
			return
		end
		view.regridding = true
		task.defer(function()
			view.regridding = false
			if self._view == view then
				self:_regrid()
			end
		end)
	end
	local pad = padOf(view.surface)
	if pad then
		on(pad:GetPropertyChangedSignal("Size"), grown)
		on(pad:GetPropertyChangedSignal("CFrame"), grown)
	end
	on(workspace:GetAttributeChangedSignal(GRID_LINES_ATTRIBUTE), grown)
	-- The screen's shape changed -- a tablet turned, a window resized: the board
	-- framed again in what it leaves free, if that moved; and the upgrade under
	-- the board again, where the camera has it now if it is up there
	local camera = workspace.CurrentCamera
	if camera then
		on(camera:GetPropertyChangedSignal("ViewportSize"), function()
			if self._view ~= view or self._closing then
				return
			end
			local band = bandFor()
			if not sameBand(band, view.band) then
				view.band = band
				local grid = view.grid
				view.camera:retarget(grid.centre, grid.sizeX, grid.sizeZ, band)
				self:_placeBarracks(view, true)
			elseif view.camera:settled() then
				self:_placeBarracks(view, false, camera.CFrame, camera.FieldOfView)
			else
				self:_placeBarracks(view)
			end
		end)
	end

	-- A touch screen: a finger held still on a kind's card starts a row
	-- (_touchStep); and fingers gone without being let go are forgotten
	on(RunService.RenderStepped, function()
		if self._view == view then
			self:_touchStep(view)
		end
	end)
	local function forget()
		if self._view == view then
			self:_forgetFingers(view)
		end
	end
	on(GuiService.MenuOpened, forget)
	on(UserInputService.WindowFocusReleased, forget)

	-- The wheel zooms the map about the pointer (the user, 11-20: "i want to be
	-- able to scroll to zoom in and out") -- not over the panels -- and is sunk
	-- either way, so the character's camera doesn't zoom under the map
	ContextActionService:BindActionAtPriority(ZOOM_ACTION, function(_, state, input: InputObject)
		if state == Enum.UserInputState.Change and self._view == view then
			local point = UserInputService:GetMouseLocation()
			if not view.screen:covers(point) then
				view.camera:zoomAt(point, input.Position.Z)
			end
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value, Enum.UserInputType.MouseWheel)
	view.boundZoom = true

	-- Hurt or killed: out of the map at once, to see what is happening
	local humanoid = view.humanoid
	local health = humanoid.Health
	on(humanoid.HealthChanged, function(now: number)
		if now < health - 0.01 then
			self:Close()
		end
		health = now
	end)
	on(humanoid.Died, function()
		self:_destroy()
	end)
	on(LocalPlayer.CharacterRemoving, function()
		self:_destroy()
	end)

	ContextActionService:BindActionAtPriority(LEAVE_ACTION, function(_, state)
		if state == Enum.UserInputState.Begin then
			self:Close()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value, LEAVE_KEY)
	view.boundLeave = true
end

-- Everything it holds let go of
function BarracksViewController:_release(view)
	-- A defence mid-drag back as it was where it stands
	self:_endDrag()
	view.press = nil
	view.pan = nil
	self:_forgetFingers(view)
	for _, connection in view.connections do
		connection:Disconnect()
	end
	table.clear(view.connections)
	if view.pickedWatch then
		view.pickedWatch:Disconnect()
		view.pickedWatch = nil
	end
	if view.boundLeave then
		ContextActionService:UnbindAction(LEAVE_ACTION)
		view.boundLeave = false
	end
	if view.boundTurn then
		ContextActionService:UnbindAction(TURN_ACTION)
		view.boundTurn = false
	end
	if view.boundZoom then
		ContextActionService:UnbindAction(ZOOM_ACTION)
		view.boundZoom = false
	end
	view.camera.onMoved = nil
	view.mode = nil
	if view.placer then
		view.placer:stop()
	end
	view.markers.onGone = nil
end

--[=[
	Out of the map: the panels slide away, the board and the chips go, the
	world comes back as the camera flies back down to the character, and the
	HUD returns as it lands.
]=]
function BarracksViewController:Close()
	local view = self._view
	if not view or self._closing then
		return
	end
	self._closing = true
	self:_release(view)
	SoundController:Play(CLOSE_SOUND, nil, { gap = 0.1 })
	view.markers:leave()
	view.grid:leave()
	view.screen:leave()
	view.world:leave()
	view.camera:leave(function()
		if self._view ~= view then
			return
		end
		self:_finish(view)
	end)
end

-- Put away at once, no animation: the character is gone or dead
function BarracksViewController:_destroy()
	local view = self._view
	if not view then
		return
	end
	self:_release(view)
	view.camera:destroy()
	self:_finish(view)
end

function BarracksViewController:_finish(view)
	self._view = nil
	self._closing = false
	if view.placer then
		view.placer:destroy()
	end
	view.markers:destroy()
	view.grid:destroy()
	view.world:destroy()
	view.screen:destroy()
	view.folder:Destroy()
	if view.controls then
		view.controls:Enable()
	end
	self:_showHud(view)
end

function BarracksViewController:onInit() end

function BarracksViewController:onStart() end

return BarracksViewController
