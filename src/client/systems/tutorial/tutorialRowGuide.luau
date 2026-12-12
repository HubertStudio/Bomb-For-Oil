--!nonstrict

--[=[
	The row of fences to build, shown on the barracks map (the user, 12-10, on
	a phone: "you dont know that you have to place a row of fences and how to
	do it, i want to represent it visually"; then of a first try, flat gold
	squares and a dot: "it is the right direction but still looks like
	shit").

	Shown with the map's own look, on the board itself, so it lines up with
	the tiles however the map is dragged or zoomed: the hand (UiAssets'
	g_pointer) pressed on the row's first square and drawn along it, and
	behind it, square by square, the green see-through fences the map shows
	while a row is dragged (BarracksViewPlacer's ghosts) -- what the player
	will see doing it. Held at the end, then gone, and again. A dark plate
	over the row says it in words, with the count. Nothing of it while the
	player's own finger or button is down, nor a moment after: theirs to see.

	  tutorialRowGuide.show(source)
	      source() -> the row, or nil with nothing to show this frame:
	        cells    each square's CFrame, its middle on the grid's top (as
	                 PlacementGrid.toWorld gives it), in the order the hand
	                 goes
	        built    whether each is built on already
	        template the fence's model, for the ghosts
	        size     what a fence takes up (PlacementGrid.occupiedSize)
	        folder   where the ghosts go: the map's own
	        words    what the plate says
	  tutorialRowGuide.hide()
]=]

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local PlacementGrid = shared("PlacementGrid")
local BarracksViewPlacer = shared("BarracksViewPlacer")
local UiAssets = shared("UiAssets")

local CELL = PlacementGrid.CELL_SIZE
local GHOST = BarracksViewPlacer.GHOST

local BIND = "TutorialRowGuide"

-- The ghosts more see-through than the placer's own (0.45): a picture of
-- it, not the real thing
local GHOST_TRANSPARENCY = 0.6
local TILE_TRANSPARENCY = 0.5

-- The hand: this many studs across, its fingertip this far into the picture
-- from its top left, of its size -- the point put on the square
local HAND_STUDS = 4.2
local TIP = Vector2.new(0.36, 0.1)
-- How far a press sinks it, of its size
local PRESS_SINK = 0.08

-- Its round: pressed PRESS seconds, along the row at EACH a square, held
-- HOLD with the row shown, then gone for GONE
local PRESS = 0.45
local EACH = 0.14
local HOLD = 0.9
local GONE = 0.6
-- Nothing of it this long after the player's own press is let go
local AFTER_INPUT = 1.5

-- The plate: studs over the row's middle (up the screen), and its size in
-- studs
local PLATE_UP = 4.6
local PLATE = Vector2.new(30, 3.2)
local PLATE_COLOR = Color3.fromRGB(46, 28, 14)
local PLATE_RIM = Color3.fromRGB(226, 168, 67)
local WORDS_COLOR = Color3.fromRGB(252, 236, 200)

local tutorialRowGuide = {}

local source = nil
local bound = false
local started = 0
-- The player's own press: down now, or let go when
local pressing = 0
local letGo = -math.huge
local inputConnections: { RBXScriptConnection } = {}

-- What is drawn, made the first time it is wanted
local ghosts = {}
local ghostTemplate: Model? = nil
local anchor: Part? = nil
local hand: ImageLabel? = nil
local plateAnchor: Part? = nil
local words: TextLabel? = nil

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

local function anchorPart(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	return part
end

local function buildHand()
	local part = anchorPart("TutorialRowHand")
	local gui = Instance.new("BillboardGui")
	gui.Name = "Hand"
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Size = UDim2.fromScale(HAND_STUDS, HAND_STUDS)
	-- The fingertip on the point, not the picture's middle
	gui.StudsOffset = Vector3.new((0.5 - TIP.X) * HAND_STUDS, -(0.5 - TIP.Y) * HAND_STUDS, 0)
	gui.Adornee = part
	local image = Instance.new("ImageLabel")
	image.Name = "Pointer"
	image.BackgroundTransparency = 1
	image.Size = UDim2.fromScale(1, 1)
	image.Image = UiAssets.g_pointer.Id
	image.Parent = gui
	gui.Parent = part
	anchor, hand = part, image
end

local function buildPlate()
	local part = anchorPart("TutorialRowWords")
	local gui = Instance.new("BillboardGui")
	gui.Name = "Words"
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Size = UDim2.fromScale(PLATE.X, PLATE.Y)
	gui.StudsOffset = Vector3.new(0, PLATE_UP, 0)
	gui.Adornee = part
	local plate = Instance.new("Frame")
	plate.Name = "Plate"
	plate.AnchorPoint = Vector2.new(0.5, 0.5)
	plate.Position = UDim2.fromScale(0.5, 0.5)
	plate.Size = UDim2.fromScale(1, 1)
	plate.BackgroundColor3 = PLATE_COLOR
	plate.BackgroundTransparency = 0.12
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.3, 0)
	corner.Parent = plate
	local rim = Instance.new("UIStroke")
	rim.Color = PLATE_RIM
	rim.Thickness = 2
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Parent = plate
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(0.92, 0.66)
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextColor3 = WORDS_COLOR
	label.Text = ""
	label.Parent = plate
	plate.Parent = gui
	gui.Parent = part
	plateAnchor, words = part, label
end

-- The ghost on square `index`, made the first time, of `template`
local function ghost(index: number, template: Model, folder: Instance)
	if ghostTemplate ~= template then
		for _, old in ghosts do
			old.model:Destroy()
			old.tile:Destroy()
		end
		table.clear(ghosts)
		ghostTemplate = template
	end
	local made = ghosts[index]
	if not made then
		made = BarracksViewPlacer.ghostOf(template, folder)
		for _, part in made.parts do
			part.Transparency = math.max(part.Transparency, GHOST_TRANSPARENCY)
		end
		made.tile.Transparency = TILE_TRANSPARENCY
		BarracksViewPlacer.paint(made, GHOST.okColor)
		made.model.Name = "TutorialRowGhost"
		made.tile.Name = "TutorialRowTile"
		ghosts[index] = made
	end
	return made
end

local function putGhost(made, cell: CFrame, size: Vector3, folder: Instance?)
	if folder then
		local volume = PlacementGrid.volumeCFrame(cell, 0, size)
		made.model:PivotTo(volume * made.correction * made.relative:Inverse())
		made.tile.Size = Vector3.new(CELL - GHOST.tileMargin, GHOST.tileHeight, CELL - GHOST.tileMargin)
		made.tile.CFrame = cell * CFrame.new(0, GHOST.tileLift, 0)
	end
	if made.model.Parent ~= folder then
		made.model.Parent = folder
		made.tile.Parent = folder
	end
end

local function clearAll()
	for _, made in ghosts do
		made.model.Parent = nil
		made.tile.Parent = nil
	end
	if anchor then
		anchor.Parent = nil
	end
	if plateAnchor then
		plateAnchor.Parent = nil
	end
end

local function step()
	local row = source and source()
	if not (row and row.template and row.folder and #row.cells >= 2) then
		clearAll()
		return
	end
	if not anchor then
		buildHand()
		buildPlate()
	end
	local cells, built, folder = row.cells, row.built, row.folder
	local count = #cells

	-- The words over the row's middle
	local plateAt = cells[1].Position:Lerp(cells[count].Position, 0.5)
	local plateHolder = plateAnchor :: Part
	plateHolder.CFrame = CFrame.new(plateAt)
	local label = words :: TextLabel
	label.Text = row.words or ""
	if plateHolder.Parent ~= folder then
		plateHolder.Parent = folder
	end

	-- Not while the player's own press is down, nor just after
	local now = os.clock()
	if pressing > 0 or now - letGo < AFTER_INPUT then
		started = now
		for _, made in ghosts do
			putGhost(made, CFrame.identity, row.size, nil)
		end
		local holder = anchor :: Part
		holder.Parent = nil
		return
	end

	local move = EACH * (count - 1)
	local t = (now - started) % (PRESS + move + HOLD + GONE)
	local along, down, gone = 0, true, false
	if t < PRESS then
		along = 0
	elseif t < PRESS + move then
		along = smoothstep((t - PRESS) / move)
	elseif t < PRESS + move + HOLD then
		along, down = 1, false
	else
		along, down, gone = 1, false, true
	end

	-- The ghosts behind the hand: each once it has got there
	local reached = 1 + along * (count - 1)
	for index = 1, count do
		local made = ghost(index, row.template, folder)
		local shown = not gone and not built[index] and index <= reached + 0.5 and t >= PRESS * 0.6
		putGhost(made, cells[index], row.size, if shown then folder else nil)
	end
	for index = count + 1, #ghosts do
		putGhost(ghosts[index], CFrame.identity, row.size, nil)
	end

	-- The hand, between the squares it is going from and to, a little sunk
	-- while pressed
	local holder = anchor :: Part
	if gone then
		holder.Parent = nil
		return
	end
	local from = math.clamp(math.floor(reached), 1, count)
	local to = math.min(from + 1, count)
	local at = cells[from].Position:Lerp(cells[to].Position, reached - from)
	holder.CFrame = CFrame.new(at + Vector3.new(0, 0.2, 0))
	if holder.Parent ~= folder then
		holder.Parent = folder
	end
	local pointer = hand :: ImageLabel
	pointer.Position = UDim2.fromScale(0, if down then PRESS_SINK else 0)
	pointer.ImageColor3 = if down then Color3.fromRGB(255, 236, 190) else Color3.new(1, 1, 1)
end

local function isPress(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
end

function tutorialRowGuide.show(newSource)
	source = newSource
	if bound then
		return
	end
	bound = true
	started = os.clock()
	pressing = 0
	table.insert(
		inputConnections,
		UserInputService.InputBegan:Connect(function(input)
			if isPress(input) then
				pressing += 1
			end
		end)
	)
	table.insert(
		inputConnections,
		UserInputService.InputEnded:Connect(function(input)
			if isPress(input) then
				pressing = math.max(pressing - 1, 0)
				letGo = os.clock()
			end
		end)
	)
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Last.Value - 1, step)
end

function tutorialRowGuide.hide()
	source = nil
	if bound then
		bound = false
		RunService:UnbindFromRenderStep(BIND)
		for _, connection in inputConnections do
			connection:Disconnect()
		end
		table.clear(inputConnections)
	end
	clearAll()
end

return tutorialRowGuide
