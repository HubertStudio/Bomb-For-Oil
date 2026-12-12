--!nonstrict

--[=[
	The barrel stacker by the track: barrels put down on it, as many as anyone
	likes (the user, 12-02: "let the player stack as many barrel on it"), to
	be sold onto the train by its SELL board.

	The Stacker model stands in the map, tagged Stacker (the user, 12-02: "now
	the Stacker model is on the map and has Stacker tag") -- no longer cloned
	out of Assets.TrainPanel. The map streams, so it is set up once its parts
	are in, and again as more come. Its prompt, usable with a barrel in hand,
	puts the barrels on it (PetrolController:StackBarrel): the sale's throw,
	onto the next free places (BarrelSell.stack), landing there to stay.

	The stack is the server's, one for everybody as the tank and the dollars
	are (BarrelService): StackedBarrels and StackedPetrol on workspace. This
	draws it. A barrel thrown onto it is caught where it lands (Catch); one
	the server says is there with no throw bringing it -- someone out of
	sight, a player joining -- is put straight on its place.

	Sold by its own SELL board, and only by that (the user, 12-02: "The train
	stacker should have a Sell button visible once the barrel stacker has at
	least 1 barrel in it, and all this selling, animation should happen only
	after the button is pressed"): a plain green button in the HUD's kit
	(ModelUpgradePanel, upgradeBoardFace's button-only board; the user,
	12-03: the tycoon board's look replaced, "i want something simpler") over
	the back of the stacker, there while a barrel is on it, saying SELL and
	what they would pay -- dark while the train is away, when pressing it
	says so. Sold, they go onto the train: each
	sinks into the ground where it stands and comes up spinning into its slot
	there (TrainCargoController:Rise) -- or, with no slot free, turns to coins
	where it stands (BarrelSell.sellLoose).

	The board is drawn on the stacker's own part named SellPanel, when it has
	one (placed in Studio: its Face attribute says which side, as the drill's
	boards); otherwise on one stood over the long side of it nearest the
	track, its bottom over the barrels' tops, facing away from the track.

	Where they stand: the first layer a barrel's bottom on each of Slot1,
	Slot2... if the model has those attachments; otherwise as many as fit on
	its top, in rows along its longer side, centred, a barrel's width and a
	gap apart at the closest. Each layer after stands on the one under it, as
	high as they are stacked.

	  StackerController:Catch(player, carried, first)  a player's barrels
	                                                   thrown onto it, from
	                                                   place `first` on
]=]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BarrelSell = shared("BarrelSell")
local ModelUpgradePanel = shared("ModelUpgradePanel")
local Observers = shared("Observers")
local PetrolController = shared("PetrolController")
local PromptSetup = shared("PromptSetup")
local notifyError = shared("notifyError")
local trainPayout = shared("trainPayout")
local trainMarkers = shared("trainMarkers")

local LocalPlayer = Players.LocalPlayer

-- The stacker in the map
local MAP_TAG = "Stacker"
-- Set up again this long after more of its parts streamed in -- once, for a
-- run of them
local REBUILD_WAIT = 0.25
-- Not set up this long in: what there is is said in the Output, and a model
-- named Stacker used if nothing is tagged
local FALLBACK_WAIT = 8
-- Studs more than it would reach: its prompt and its look highlight both (the
-- user, 12-02: "increase the raycast distance for proximity/highlight by 5
-- studs") -- a ProximityAdder on the model, over whatever it has already
local REACH_ADDED = 5

-- On the workspace while the tutorial holds the stacker back (TutorialService):
-- no Stack prompt then, its barrels going straight onto the train (the user,
-- 12-02: "no more stack barrels on tutorial")
local STACK_LOCK_ATTRIBUTE = "TutorialLockStack"

local function stackHeld(): boolean
	return workspace:GetAttribute(STACK_LOCK_ATTRIBUTE) == true
end

-- The SELL board: what its part is called, the tag put on the stacker on
-- this client for its panel to find it by, and what it says
local SELL_PANEL_NAME = "SellPanel"
local STACKER_TAG = "TrainStacker"
local SELL_INFO = { title = "SELL BARRELS", word = "SELL", buttonOnly = true }
-- The parts the button is drawn on when the stacker has no SellPanel of its
-- own: studs across, up and thick -- the button's shape, as it fills the
-- face; bigger than the first 5 x 1.5 (the user, 12-03: "make it bigger") --
-- at most this much of the side it stands over, so never wider than the
-- stacker, and how far its bottom is over the barrels' tops. Unseen itself:
-- only the button shows, no plank round it (12-03). (The 12-02 board on an
-- unseen part that "never showed" was the stacker not being set up at all.)
local BOARD_SIZE = Vector3.new(8, 2.4, 0.2)
local BOARD_FILL = 0.8
local BOARD_GAP = 0.6
-- How often the board's price and state are brought up to date, seconds
local BOARD_REFRESH = 0.2

-- The gap between two barrels side by side, at the closest
local GAP = 0.35

-- A barrel the server says is on the stacker, with no throw bringing it, is
-- put straight on its place this long after: time for the throw to start
local SPAWN_GRACE = 0.4

-- A place a throw is bringing a barrel to is held for it this long at most --
-- a throw that never lands there is filled in anyway after it
local INCOMING_HOLD = 4

-- The barrel as players carry it (PetrolController)
local function barrelTemplate(): Model?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild("Barrel")
	local template = folder and folder:FindFirstChild("Barrel")
	return if template and template:IsA("Model") then template else nil
end

--[=[
	What of `stacker` barrels stand on: its parts that are seen, less the SELL
	board's -- a board standing up off it is not its top. Its level frame
	(turned as its pivot is, flat), and their box in it.
]=]
local function bodyOf(stacker: Model): ({ BasePart }, CFrame, Vector3, Vector3)
	local parts = {}
	for _, part in stacker:GetDescendants() do
		if part:IsA("BasePart") and part.Name ~= SELL_PANEL_NAME and part.Transparency < 1 then
			table.insert(parts, part)
		end
	end

	local pivot = stacker:GetPivot()
	local look = Vector3.new(pivot.LookVector.X, 0, pivot.LookVector.Z)
	if look.Magnitude < 1e-3 then
		look = Vector3.new(pivot.RightVector.X, 0, pivot.RightVector.Z)
	end
	local frame = CFrame.lookAt(pivot.Position, pivot.Position + look.Unit)

	local low = Vector3.new(math.huge, math.huge, math.huge)
	local high = -low
	for _, part in parts do
		local half = part.Size * 0.5
		for _, corner in
			{
				Vector3.new(-1, -1, -1),
				Vector3.new(-1, -1, 1),
				Vector3.new(-1, 1, -1),
				Vector3.new(-1, 1, 1),
				Vector3.new(1, -1, -1),
				Vector3.new(1, -1, 1),
				Vector3.new(1, 1, -1),
				Vector3.new(1, 1, 1),
			}
		do
			local at = frame:PointToObjectSpace(part.CFrame:PointToWorldSpace(half * corner))
			low, high = low:Min(at), high:Max(at)
		end
	end
	if #parts == 0 then
		low, high = Vector3.zero, Vector3.zero
	end
	return parts, frame, low, high
end

--[=[
	Where the first layer of barrels stands on `stacker`, each its middle,
	upright -- every layer after stands on the one under it (slotAt). On its
	Slot1, Slot2... attachments, as many as it has from 1 on; else as many as
	fit on its top, a barrel's width and GAP apart at the closest, spread
	along its longer side and centred, in as many rows across it as fit --
	each on what is under it there (a ray dropped onto it).
]=]
local function baseSlotsOf(stacker: Model, barrelSize: Vector3): { CFrame }
	local half = barrelSize.Y * 0.5

	-- Placed by hand: a barrel's bottom on each, turned as the attachment is
	local slots = {}
	local index = 1
	while true do
		local mark = stacker:FindFirstChild("Slot" .. index, true)
		if not (mark and mark:IsA("Attachment")) then
			break
		end
		local at = mark.WorldCFrame
		local look = Vector3.new(at.LookVector.X, 0, at.LookVector.Z)
		local turn = if look.Magnitude > 1e-3 then CFrame.lookAt(Vector3.zero, look) else CFrame.identity
		slots[index] = CFrame.new(at.Position + Vector3.yAxis * half) * turn
		index += 1
	end
	if #slots > 0 then
		return slots
	end

	-- In rows along its longer side, standing on its top
	local parts, frame, low, high = bodyOf(stacker)
	local size = high - low
	local alongX = size.X >= size.Z
	local length = if alongX then size.X else size.Z
	local depth = if alongX then size.Z else size.X
	local width = math.max(barrelSize.X, barrelSize.Z)
	local countAlong = math.max(1, math.floor((length + GAP) / (width + GAP)))
	local countAcross = math.max(1, math.floor((depth + GAP) / (width + GAP)))
	local spacingAlong = math.max(width + GAP, length / countAlong)
	local spacingAcross = math.max(width + GAP, depth / countAcross)
	local middle = (low + high) * 0.5
	local turn = if alongX then CFrame.identity else CFrame.Angles(0, math.pi / 2, 0)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = parts
	local drop = Vector3.new(0, -(size.Y + 4), 0)
	for row = 1, countAcross do
		for column = 1, countAlong do
			local along = (column - (countAlong + 1) * 0.5) * spacingAlong
			local across = (row - (countAcross + 1) * 0.5) * spacingAcross
			local x = middle.X + (if alongX then along else across)
			local z = middle.Z + (if alongX then across else along)
			local from = frame:PointToWorldSpace(Vector3.new(x, high.Y + 2, z))
			local hit = workspace:Raycast(from, drop, params)
			local top = if hit then frame:PointToObjectSpace(hit.Position).Y else high.Y
			table.insert(slots, frame * CFrame.new(x, top + half, z) * turn)
		end
	end
	return slots
end

local StackerController = {
	-- The map's Stacker model (MAP_TAG), from when it is seen; the same once
	-- it is set up, and the folder its barrels are drawn in
	_source = nil :: Model?,
	_stacker = nil :: Model?,
	-- The model its reach was stretched on (REACH_ADDED), once
	_reachOn = nil :: Model?,
	_folder = nil :: Folder?,
	-- The first layer's places, each where a barrel stands there, its middle;
	-- and how far up each layer after is from the one under it
	_slots = nil :: { CFrame }?,
	_layerHeight = 0,
	-- A barrel's pivot from its middle, upright (the template's)
	_toPivot = CFrame.identity,
	-- [place] = the barrel standing there
	_shown = {} :: { [number]: Model },
	-- [place] = os.clock() a throw set off for it
	_incoming = {} :: { [number]: number },
	-- Barrels on it, as the server last said
	_count = 0,
	_prompt = nil :: ProximityPrompt?,
	-- The SELL board (ModelUpgradePanel), the parts it is drawn on when they
	-- were made here, whether it is showing, and a sale asked for and not yet
	-- answered
	_panel = nil,
	_boardsMade = {} :: { [BasePart]: true },
	_boardShown = false,
	_selling = false,
}

-- Where the train stops, when the map says (trainMarkers): the side of the
-- stacker the board stands on is the one toward it. Nil before it has
-- streamed in; the stacker is set up again when it does (onStart).
local function stationPosition(): Vector3?
	local station = trainMarkers.find("TrainStation")
	return if station then station.Position else nil
end

-- A barrel to stand on the stacker: the carried one's look, fixed in place
local function newBarrel(): Model?
	local template = barrelTemplate()
	if not template then
		return nil
	end
	local model = template:Clone()
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
		end
	end
	return model
end

-- Where the barrel on `place` stands, its middle: on the first layer's place
-- under it, as many layers up as it is -- there is always one more
function StackerController:_slotAt(place: number): CFrame?
	local slots = self._slots
	if not slots or #slots == 0 or place < 1 then
		return nil
	end
	local layer = (place - 1) // #slots
	return slots[(place - 1) % #slots + 1] + Vector3.yAxis * (layer * self._layerHeight)
end

-- "Stacker: 12 barrels" on the prompt
function StackerController:_refreshPrompt()
	local prompt = self._prompt
	if not (prompt and prompt.Parent) then
		return
	end
	local text = ("Stacker: %d barrel%s"):format(self._count, if self._count == 1 then "" else "s")
	if prompt.ObjectText ~= text then
		prompt.ObjectText = text
	end
end

-- Every place the server says has a barrel, drawn -- unless a throw is still
-- bringing it there
function StackerController:_fill()
	local slots, folder = self._slots, self._folder
	if not (slots and folder and folder.Parent) then
		return
	end
	local now = os.clock()
	for place = 1, self._count do
		local since = self._incoming[place]
		if since and now - since > INCOMING_HOLD then
			self._incoming[place] = nil
			since = nil
		end
		if not self._shown[place] and not since then
			local model = newBarrel()
			if model then
				model:PivotTo((self:_slotAt(place) :: CFrame) * self._toPivot)
				model.Parent = folder
				self._shown[place] = model
			end
		end
	end
end

-- A thrown barrel down on `place`: it stays there -- unless the place went
-- meanwhile (sold) or is taken
function StackerController:_land(place: number, model: Model)
	self._incoming[place] = nil
	local folder = self._folder
	if not (folder and folder.Parent) or place > self._count or self._shown[place] then
		model:Destroy()
		return
	end
	model.Parent = folder
	self._shown[place] = model
end

--[=[
	The stack as the server has it now. Fewer: those above the count went --
	sold while the train is in (the only way they go): onto the train's slots
	from StackSoldTo on, down into the ground and up into them
	(TrainCargoController:Rise), else each turning to coins where it stands;
	otherwise simply gone. More: drawn on their places, once a throw has had
	its moment to claim them.
]=]
function StackerController:_sync()
	local count = workspace:GetAttribute("StackedBarrels")
	count = if type(count) == "number" then count else 0
	local previous = self._count
	self._count = count

	if count < previous then
		-- From the top down: the last put on goes first, a layer at a time
		-- (the user, 12-02: "start the animation from the upper layers of the
		-- stacks, and once you finished a top layer of barrels, you can go for
		-- the one under it") -- each with the layer it was on
		local places = {}
		for place in self._shown do
			if place > count then
				table.insert(places, place)
			end
		end
		table.sort(places, function(a, b)
			return a > b
		end)
		local perLayer = if self._slots then math.max(#self._slots, 1) else 1
		local leaving, layers = {}, {}
		for _, place in places do
			table.insert(leaving, self._shown[place])
			table.insert(layers, (place - 1) // perLayer + 1)
			self._shown[place] = nil
		end
		for place in self._incoming do
			if place > count then
				self._incoming[place] = nil
			end
		end

		if #leaving > 0 then
			local seller = Players:GetPlayerByUserId(tonumber(workspace:GetAttribute("StackSoldBy")) or 0)
			local sold = workspace:GetAttribute("TrainState") == "AtStation"
			local soldTo = workspace:GetAttribute("StackSoldTo")
			local handled = false
			if sold and type(soldTo) == "number" then
				-- Looked up here, not at load: it needs BarrelSell, as this does
				handled = shared("TrainCargoController"):Rise(seller, leaving, soldTo, layers)
			end
			if not handled and sold then
				handled = BarrelSell.sellLoose(seller, leaving)
			end
			if not handled then
				for _, model in leaving do
					model:Destroy()
				end
			end
		end
	elseif count > previous then
		task.delay(SPAWN_GRACE, function()
			self:_fill()
		end)
	end

	self:_refreshPrompt()
	self:_refreshBoard()
end

--[=[
	`player`'s barrels thrown onto the stacker: `carried`, the models over
	their head bottom first, onto places `first` on, as the server put them
	(BarrelStackedTo). Takes the models over and returns true; false, leaving
	them alone, when the stacker is not here to throw them at.
]=]
function StackerController:Catch(player: Player, carried: { Model }, first: number): boolean
	local slots, stacker = self._slots, self._stacker
	if not (slots and stacker and stacker.Parent) or #carried == 0 then
		return false
	end

	local targets = {}
	for index = 1, #carried do
		local place = first + index - 1
		local slot = self:_slotAt(place)
		if not slot or self._shown[place] then
			return false
		end
		targets[index] = slot
	end

	local now = os.clock()
	for index = 1, #carried do
		self._incoming[first + index - 1] = now
	end

	local ok = BarrelSell.stack(player, carried, targets, function(index, model)
		self:_land(first + index - 1, model)
	end)
	if not ok then
		for index = 1, #carried do
			self._incoming[first + index - 1] = nil
		end
		return false
	end

	-- A barrel the throw never brings is put there anyway, once held long enough
	task.delay(INCOMING_HOLD + 0.1, function()
		self:_fill()
	end)
	return true
end

-- The prompt pressed: the barrels in hand onto it -- there is always room
function StackerController:_stack()
	if stackHeld() then
		return
	end
	if LocalPlayer:GetAttribute("Barrel") ~= true then
		notifyError("You have no barrel to stack! Fill one at the tank.")
		return
	end
	PetrolController:StackBarrel(LocalPlayer)
end

-- The button's size over a side `side` studs long: BOARD_SIZE, narrowed to
-- BOARD_FILL of the side when that is shorter, its shape kept
local function boardSizeFor(side: number): Vector3
	local wide = math.min(BOARD_SIZE.X, side * BOARD_FILL)
	return Vector3.new(wide, BOARD_SIZE.Y * wide / BOARD_SIZE.X, BOARD_SIZE.Z)
end

--[=[
	The board's parts on `stacker`: its own SellPanels, if it has any; else
	two made here, each the button pressed to sell all its barrels:

	  - over the side away from the track (the train's station) -- it was
	    over the near one (the user, 12-02: "move the sell button on the other
	    side") -- its front facing out, away from the track;
	  - over its right side, as seen from the track (the user, 12-03: "ad 1
	    more on the right side of the model"), its front facing out to the
	    right.

	Each in the middle of its side, its bottom BOARD_GAP over the first layer
	of barrels' top. Unseen, the button drawn on both their faces; nothing on
	them while the stacker is empty or it is night (_refreshBoard). Where they
	stand is printed, once.
]=]
function StackerController:_boardParts(stacker: Model, barrelSize: Vector3)
	local own = stacker:FindFirstChild(SELL_PANEL_NAME, true)
	if own and own:IsA("BasePart") then
		return
	end

	local _, frame, low, high = bodyOf(stacker)
	local size = high - low
	local middle = frame:PointToWorldSpace((low + high) * 0.5)
	local alongX = size.X >= size.Z
	-- Level already, as the frame is; square to it (up crossed with it)
	local along = if alongX then frame.RightVector else frame.LookVector
	local across = Vector3.new(along.Z, 0, -along.X)
	local length = if alongX then size.X else size.Z
	local depth = if alongX then size.Z else size.X
	local station = stationPosition()
	if station and (station - middle):Dot(across) < 0 then
		across = -across
	end
	-- Right of one at the track looking across it, away from the track
	local right = (-across):Cross(Vector3.yAxis)

	local top = middle.Y + size.Y * 0.5
	local sides = {
		-- `across` points to the track: the far side spans the length
		{ word = "away from the track", out = -across, reach = depth * 0.5, span = length },
		{ word = "on the right", out = right, reach = length * 0.5, span = depth },
	}
	for _, side in sides do
		local boardSize = boardSizeFor(side.span)
		local lift = barrelSize.Y + BOARD_GAP + boardSize.Y * 0.5
		local centre = Vector3.new(middle.X, top + lift, middle.Z) + side.out * side.reach

		local part = Instance.new("Part")
		part.Name = SELL_PANEL_NAME
		part.Size = boardSize
		-- Its front facing out from the stacker
		part.CFrame = CFrame.lookAt(centre, centre + side.out)
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		-- Only the button drawn on it shows
		part.Transparency = 1
		-- Known as this one's before it is in it: a part of the stacker's own
		-- coming in sets it up again (onStart), this must not
		self._boardsMade[part] = true
		part.Parent = stacker
	end
end

-- The board up to date: there while a barrel is on the stacker, by day only
-- (the user, 12-02: "in the night, the sell button shouldnt be visible"),
-- with what they would pay; green while the train is in, dark while it is
-- away; an hourglass while a sale is asked for
function StackerController:_refreshBoard()
	local panel = self._panel
	if not panel then
		return
	end
	local show = self._count > 0 and workspace:GetAttribute("DayNight") ~= "Night"
	if show ~= self._boardShown then
		self._boardShown = show
		panel:SetInfo(if show then SELL_INFO else nil)
	end
	if show then
		panel:SetPrice(trainPayout(workspace:GetAttribute("StackedPetrol")))
		panel:SetState(workspace:GetAttribute("TrainState") == "AtStation", self._selling)
	end
end

-- The board pressed: the stacker's barrels sold onto the train
function StackerController:_sell()
	if self._count <= 0 or self._selling then
		return
	end
	if workspace:GetAttribute("TrainState") ~= "AtStation" then
		notifyError("The train is not at the station!")
		return
	end
	self._selling = true
	self:_refreshBoard()
	PetrolController:SellStack(LocalPlayer, function()
		self._selling = false
		self:_refreshBoard()
	end)
end

function StackerController:_teardown()
	if self._prompt then
		self._prompt:Destroy()
		self._prompt = nil
	end
	if self._panel then
		self._panel:Destroy()
		self._panel = nil
	end
	self._boardShown = false
	for part in self._boardsMade do
		part:Destroy()
	end
	table.clear(self._boardsMade)
	if self._folder then
		self._folder:Destroy()
		self._folder = nil
	end
	table.clear(self._shown)
	table.clear(self._incoming)
	self._stacker = nil
	self._slots = nil
end

-- Set up on `stacker`: its places, its prompt, and the barrels already on it
function StackerController:_build(stacker: Model)
	self:_teardown()

	local template = barrelTemplate()
	if not template then
		warn("StackerController: no Assets.Barrel.Barrel to draw stacked barrels with")
		return
	end
	local box, size = template:GetBoundingBox()
	self._toPivot = box:ToObjectSpace(template:GetPivot())

	-- Measured before anything is put on it
	self._stacker = stacker
	self._slots = baseSlotsOf(stacker, size)
	self._layerHeight = size.Y

	-- Known as this one's before it is in it, as the boards (_boardParts)
	local folder = Instance.new("Folder")
	folder.Name = "StackedBarrels"
	self._folder = folder
	folder.Parent = stacker

	-- Reached REACH_ADDED further: on the model, where the look ray reads it
	-- off what it looks at (PromptSetup.targetAdder) and the prompt off the
	-- model it is in -- set before the prompt is in it, once for this model
	if self._reachOn ~= stacker then
		self._reachOn = stacker
		local own = stacker:GetAttribute("ProximityAdder")
		stacker:SetAttribute("ProximityAdder", (if type(own) == "number" then own else 0) + REACH_ADDED)
	end

	-- On its biggest part, nearest its middle: it is made of many (the user,
	-- 12-02: "is made out of more parts")
	local part = stacker.PrimaryPart
	if not part then
		local most = 0
		for _, piece in bodyOf(stacker) do
			local volume = piece.Size.X * piece.Size.Y * piece.Size.Z
			if volume > most then
				part, most = piece, volume
			end
		end
	end
	if part then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "StackPrompt"
		prompt.ActionText = "Stack barrel"
		prompt.ObjectText = "Stacker"
		prompt.RequiresLineOfSight = false
		prompt.MaxActivationDistance = shared("PromptConfig").MaxDistance
		-- Not through the tutorial (stackHeld)
		prompt.Enabled = not stackHeld()
		-- Used with a barrel in hand, which otherwise rules out every prompt
		prompt:SetAttribute("UsableWithBarrel", true)
		-- Looked at and away from with a whoosh (PromptHighlightController)
		prompt:SetAttribute("ProximitySounds", true)
		-- Pressed by the click itself, no hold, as the tank's Fill Barrel and
		-- the train's Sell are (PromptHighlightController's PressOnClick; the
		-- user, 12-08: "make stack barrel pressing mechanic the same way as for
		-- sell or fill barrel (1 click to interact, and hold if you have an
		-- item equiped)"): a tool in hand keeps the hold, and is put away first
		prompt:SetAttribute("PressOnClick", true)
		-- Looked at anywhere on it, whichever of its parts the look ray meets
		-- (PromptHighlightController's HitTarget)
		local hitTarget = Instance.new("ObjectValue")
		hitTarget.Name = "HitTarget"
		hitTarget.Value = stacker
		hitTarget.Parent = prompt
		PromptSetup.apply(prompt)
		prompt.Triggered:Connect(function()
			self:_stack()
		end)
		prompt.Parent = part
		self._prompt = prompt
	else
		warn(("StackerController: '%s' has no part to put the prompt on"):format(stacker:GetFullName()))
	end

	-- The SELL board: found by the tag put on the stacker here, drawn on each
	-- of its parts, pressed to sell. No arrow over it, nothing rising out of it.
	self:_boardParts(stacker, size)
	CollectionService:AddTag(stacker, STACKER_TAG)
	self._panel = ModelUpgradePanel.new({ tag = STACKER_TAG }, function()
		self:_sell()
	end, nil, { partName = SELL_PANEL_NAME, arrow = false, card = false })

	self:_refreshPrompt()
	self:_fill()
	self:_refreshBoard()
end

function StackerController:onStart()
	Observers.observeAttribute(workspace, "StackedBarrels", function()
		self:_sync()
		return function() end
	end)

	-- Its prompt back once the tutorial lets go of the stacker
	workspace:GetAttributeChangedSignal(STACK_LOCK_ATTRIBUTE):Connect(function()
		local prompt = self._prompt
		if prompt and prompt.Parent then
			prompt.Enabled = not stackHeld()
		end
	end)

	-- The station streamed in after the stacker was set up: set up again, so
	-- the boards stand on the sides away from the track and right of it
	-- (_boardParts)
	trainMarkers.onAdded(function(name)
		local stacker = self._source
		if name == "TrainStation" and stacker and stacker:IsDescendantOf(workspace) and #bodyOf(stacker) > 0 then
			self:_build(stacker)
		end
	end)

	-- The SELL board's price and state follow the train's price and whether it
	-- is in, the class and the totems as well as the stack
	task.spawn(function()
		while true do
			task.wait(BOARD_REFRESH)
			self:_refreshBoard()
		end
	end)

	-- The stacker in the map, tagged MAP_TAG -- one only named so while there
	-- is none tagged (_fallBack), given up for a tagged one
	local stopNamed: (() -> ())? = nil
	Observers.observeTag(MAP_TAG, function(stacker: Instance)
		if not stacker:IsA("Model") then
			warn(("StackerController: '%s' is tagged %s but is not a model"):format(stacker:GetFullName(), MAP_TAG))
			return nil
		end
		if stopNamed then
			stopNamed()
			stopNamed = nil
		end
		if self._source and self._source ~= stacker then
			warn(
				("StackerController: more than one %s in the map -- '%s' is used, '%s' left alone"):format(
					MAP_TAG,
					self._source:GetFullName(),
					stacker:GetFullName()
				)
			)
			return nil
		end
		return self:_watch(stacker)
	end, { workspace })

	-- Nothing set up by now: a model named Stacker used if nothing is tagged
	task.delay(FALLBACK_WAIT, function()
		if self._stacker then
			return
		end
		local named = self:_namedStacker()
		if not self._source and named then
			stopNamed = self:_watch(named)
		end
	end)
end

--[=[
	Watches `stacker`, the map's: set up once its parts are in, and again,
	REBUILD_WAIT after, each time more of them stream in -- the map streams,
	and a model is here before its parts are. What this puts on it (the
	barrels' folder, the board it makes) is not its own. Hands back what stops
	watching it.
]=]
function StackerController:_watch(stacker: Model): () -> ()
	self._source = stacker

	local alive, pending = true, false
	local function rebuild()
		if pending then
			return
		end
		pending = true
		task.delay(REBUILD_WAIT, function()
			pending = false
			if alive and stacker:IsDescendantOf(workspace) and #bodyOf(stacker) > 0 then
				self:_build(stacker)
			end
		end)
	end
	local added = stacker.DescendantAdded:Connect(function(descendant)
		if not descendant:IsA("BasePart") or self._boardsMade[descendant] then
			return
		end
		if self._folder and descendant:IsDescendantOf(self._folder) then
			return
		end
		rebuild()
	end)
	rebuild()

	return function()
		alive = false
		added:Disconnect()
		if self._stacker == stacker then
			self:_teardown()
		end
		if self._source == stacker then
			self._source = nil
		end
	end
end

-- The first model in the map named Stacker (MAP_TAG), if any
function StackerController:_namedStacker(): Model?
	for _, instance in workspace:GetDescendants() do
		if instance.Name == MAP_TAG and instance:IsA("Model") then
			return instance
		end
	end
	return nil
end

return StackerController
