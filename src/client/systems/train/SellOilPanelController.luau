--!nonstrict

--[=[
	The SELL OIL panel over the sell spot: the BillboardGui in the model tagged
	SellOilPanel, drawn as the user's picture has it (12-02: "now i want
	exactly this + something that shows the actual price on red to green bar,
	and put the min price and max price on extremities, and also i want to get
	the button for resetting"):

	  SELL OIL                       big, white, thick dark outline
	  Current Price : $4.50          what the train pays a unit now (TrainPrice)
	  Min [red -----|----- green] Max
	$3.00                       $6.00
	                                 the price's range, lowest to highest
	                                 (TrainPriceRange), each at its end of the
	                                 bar, a red triangle over it pointing at
	                                 the price -- sliding there when it
	                                 changes
	          Resets in 45sec        the seconds to the next price
	                                 (TrainPriceAt +
	                                 TrainConfig.priceRefreshInterval)

	Prices in dollars, not the picture's "Oil Multiplier : x4.5" (the user,
	12-02: "not multiplier, i want the min price, max price, and current
	price ... was just an example").
	       [ RESET NOW (R) 25 ]      (R: the Robux icon, g_robux)
	                                 the New Price product: a fresh price at
	                                 once, its countdown started over -- only
	                                 with the train in, as the server has it
	                                 (TrainService:NewPrice); grey, and saying
	                                 so when pressed, while it is away

	All in Merriweather, as the picture is, white with a dark outline that
	keeps its weight however near or far the panel is drawn.

	The model's BillboardGui is the user's: its size, offset, distance and the
	rest kept as they are. A copy of it is drawn, in the PlayerGui on the same
	part -- a billboard's button is only pressed there -- and the model's own
	put out of sight on this client. The place streams parts in
	(StreamingEnabled): the panel is built once its BillboardGui is here.
]=]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Observers = shared("Observers")
local Store = shared("Store")
local TrainConfig = shared("TrainConfig")
local UiAssets = shared("UiAssets")
local notifyError = shared("notifyError")

local LocalPlayer = Players.LocalPlayer

local TAG = "SellOilPanel"

-- The New Price product (TrainController's board sells the same): a fresh
-- price at the train now
local NEW_PRICE_PRODUCT = 3733892158

-- The picture's type and colours
local FAMILY = "rbxasset://fonts/families/Merriweather.json"
local TITLE_FONT = Font.new(FAMILY, Enum.FontWeight.Heavy)
local BOLD_FONT = Font.new(FAMILY, Enum.FontWeight.Bold)
local SMALL_FONT = Font.new(FAMILY, Enum.FontWeight.Regular)
local WHITE = Color3.fromRGB(255, 255, 255)
local INK = Color3.fromRGB(38, 20, 12)
-- The bar, red to green, as sampled off the picture
local BAR_COLORS = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(243, 76, 5)),
	ColorSequenceKeypoint.new(0.25, Color3.fromRGB(213, 140, 9)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(179, 182, 11)),
	ColorSequenceKeypoint.new(0.75, Color3.fromRGB(135, 216, 14)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(69, 245, 15)),
})
local BAR_EDGE = Color3.fromRGB(0, 0, 0)
-- The button: green while it can be bought, grey while the train is away
local BUTTON_TOP, BUTTON_BOTTOM = Color3.fromRGB(122, 214, 86), Color3.fromRGB(44, 140, 40)
local BUTTON_OFF_TOP, BUTTON_OFF_BOTTOM = Color3.fromRGB(150, 140, 132), Color3.fromRGB(96, 88, 82)

-- Where everything goes, in shares of the billboard: x, y, w, h
-- (spaced so the price's triangle, standing on the bar, clears the line over
-- it)
local TITLE = { 0, 0, 1, 0.28 }
local CURRENT = { 0, 0.28, 1, 0.13 }
local BAR = { 0.2, 0.55, 0.6, 0.08 }
-- The lowest price at the bar's red end, the highest at its green end, each
-- in two lines (Min over $3.00); the countdown alone under the bar
local LOWEST = { 0, 0.52, 0.19, 0.14 }
local HIGHEST = { 0.81, 0.52, 0.19, 0.14 }
local TIMER = { 0.2, 0.645, 0.6, 0.08 }
-- The button by its middle (the user, 12-02: "make the button less width,
-- anchor point in the middle"): where its middle is, and how wide and tall
local BUTTON = { 0.5, 0.86, 0.3, 0.19 }

-- Outlines, as a share of each line's height: the picture's are thick
local TITLE_OUTLINE, LINE_OUTLINE, SMALL_OUTLINE = 0.09, 0.1, 0.12
--[=[
	The price on the bar: a red triangle over it, pointing down at it (the
	user, 12-02: "lets go for red triangle, pointing toweards the bar" -- a
	white needle first, then a bigger one, was barely seen). The kit's play
	glyph (UiAssets g_play: white, the kit's dark outline round it) tinted
	MARKER_RED and turned to point down. Its picture is MARKER_SIZE bar
	heights square, the triangle filling about two thirds of it across; its
	tip, measured off the art, MARKER_TIP of the way down once turned -- set
	on the bar's top edge.
]=]
local MARKER_RED = Color3.fromRGB(232, 42, 38)
-- (half as big again as it first was: the user, 12-02, "bigger")
local MARKER_SIZE = 3
local MARKER_TIP = 0.82
-- How far down into the bar the tip reaches, as a share of the bar's height
-- (the user, 12-02: "lower it a bit" -- it stood on the bar's top edge)
local MARKER_DROP = 0.4
local MARKER_SLIDE = TweenInfo.new(0.6, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
-- The button's row (RESET NOW, the Robux icon, the price): the words' size
-- as a share of the row's height, the icon's side and the gaps between them
-- as shares of the words' size, and their outline
local ROW_TEXT, ROW_ICON, ROW_GAP, ROW_OUTLINE = 0.8, 1.05, 0.2, 0.1
-- How often the words and the marker are brought up to date, seconds
local REFRESH = 0.2

local function rect(spec): (UDim2, UDim2)
	return UDim2.fromScale(spec[1], spec[2]), UDim2.fromScale(spec[3], spec[4])
end

-- A dark outline that keeps `share` of `holder`'s height, however near or far
local function outline(target: GuiObject, holder: GuiObject, share: number, mode: Enum.ApplyStrokeMode?)
	local stroke = Instance.new("UIStroke")
	stroke.Color = INK
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.ApplyStrokeMode = mode or Enum.ApplyStrokeMode.Contextual
	stroke.Parent = target
	local function fit()
		stroke.Thickness = math.clamp(holder.AbsoluteSize.Y * share, 1, 14)
	end
	holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	return stroke
end

-- A line of white words, scaled to its box
local function words(parent: Instance, name: string, spec, font: Font, share: number, align: Enum.TextXAlignment?)
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Position, label.Size = rect(spec)
	label.FontFace = font
	label.TextColor3 = WHITE
	label.TextScaled = true
	label.TextXAlignment = align or Enum.TextXAlignment.Center
	label.Text = ""
	label.ZIndex = 5
	label.Parent = parent
	outline(label, label, share)
	return label
end

-- "$4.50": a price, in dollars and cents, as the train pays it
local function priceText(value: number): string
	return ("$%.2f"):format(value)
end

-- The lowest and highest price the train pays now (TrainService's range)
local function range(): (number, number)
	local published = workspace:GetAttribute("TrainPriceRange")
	if typeof(published) == "NumberRange" then
		return published.Min, published.Max
	end
	local best = workspace:GetAttribute("TrainBestPrice")
	return TrainConfig.Init.Min, if type(best) == "number" then best else TrainConfig.Init.Max
end

-- Seconds to the next price, or nil before there is one
local function untilNextPrice(): number?
	local at = workspace:GetAttribute("TrainPriceAt")
	if type(at) ~= "number" then
		return nil
	end
	local elapsed = workspace:GetServerTimeNow() - at
	return math.clamp(TrainConfig.priceRefreshInterval - elapsed, 0, TrainConfig.priceRefreshInterval)
end

-- The New Price product's price in Robux, asked for once
local robux: number? = nil
local askingRobux = false
local function fetchRobux()
	if robux or askingRobux then
		return
	end
	askingRobux = true
	task.spawn(function()
		local ok, info =
			pcall(MarketplaceService.GetProductInfo, MarketplaceService, NEW_PRICE_PRODUCT, Enum.InfoType.Product)
		if ok and info and type(info.PriceInRobux) == "number" then
			robux = info.PriceInRobux
		else
			askingRobux = false
		end
	end)
end

local function pressReset()
	if workspace:GetAttribute("TrainState") ~= "AtStation" then
		notifyError("The train is not at the station!")
		return
	end
	-- Nothing is decided here: Roblox owns the purchase, and the server's grant
	-- prices the oil again (ShopService, TrainService:NewPrice)
	Store:promptProduct(NEW_PRICE_PRODUCT)
end

--[=[
	The panel drawn on `billboard`, the copy in the PlayerGui: its own
	children cleared and everything built afresh. Returns its refresh and
	what to clean up.
]=]
local function build(billboard: BillboardGui): (() -> (), () -> ())
	billboard:ClearAllChildren()
	billboard.Active = true

	words(billboard, "Title", TITLE, TITLE_FONT, TITLE_OUTLINE).Text = "SELL OIL"
	local current = words(billboard, "Current", CURRENT, BOLD_FONT, LINE_OUTLINE)

	-- The bar: its colours, a black edge, the red triangle on the price
	local holder = Instance.new("Frame")
	holder.Name = "Bar"
	holder.BackgroundTransparency = 1
	holder.Position, holder.Size = rect(BAR)
	holder.ZIndex = 4
	holder.Parent = billboard
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = WHITE
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(1, 1)
	fill.ZIndex = 4
	fill.Parent = holder
	local gradient = Instance.new("UIGradient")
	gradient.Color = BAR_COLORS
	gradient.Parent = fill
	local edge = Instance.new("UIStroke")
	edge.Color = BAR_EDGE
	edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	edge.Parent = fill
	local marker = Instance.new("ImageLabel")
	marker.Name = "Marker"
	marker.BackgroundTransparency = 1
	marker.Image = UiAssets.g_play.Id
	marker.ImageColor3 = MARKER_RED
	-- The play glyph points right: a quarter turn round points it down
	marker.Rotation = 90
	-- By its tip, a little way down into the bar
	marker.AnchorPoint = Vector2.new(0.5, MARKER_TIP)
	marker.Position = UDim2.fromScale(0.5, MARKER_DROP)
	marker.ZIndex = 6
	marker.Parent = holder
	local function fitBar()
		local h = holder.AbsoluteSize.Y
		edge.Thickness = math.clamp(h * 0.12, 1, 4)
		marker.Size = UDim2.fromOffset(h * MARKER_SIZE, h * MARKER_SIZE)
	end
	holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitBar)
	fitBar()

	-- The lowest price at the bar's red end, the highest at its green end, and
	-- the countdown under it
	local low = words(billboard, "Lowest", LOWEST, BOLD_FONT, SMALL_OUTLINE / 2)
	local timer = words(billboard, "Resets", TIMER, SMALL_FONT, SMALL_OUTLINE)
	local high = words(billboard, "Highest", HIGHEST, BOLD_FONT, SMALL_OUTLINE / 2)

	-- The button: a green pill, dark edged, its words over it
	local button = Instance.new("TextButton")
	button.Name = "Reset"
	button.AutoButtonColor = false
	button.Text = ""
	button.BackgroundColor3 = WHITE
	button.BorderSizePixel = 0
	button.AnchorPoint = Vector2.new(0.5, 0.5)
	button.Position, button.Size = rect(BUTTON)
	button.ZIndex = 5
	button.Parent = billboard
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.35, 0)
	corner.Parent = button
	local face = Instance.new("UIGradient")
	face.Rotation = 90
	face.Parent = button
	outline(button, button, 0.07, Enum.ApplyStrokeMode.Border)
	local press = Instance.new("UIScale")
	press.Parent = button
	--[=[
		Its words, the Robux icon and the price, in a row in its middle (the
		user, 12-02: "use the robux icon instead of R$"), all one size: as big
		as the row's height takes, smaller should the row not fit across. The
		row's width grows with the text's size, so the size it fits at is
		worked out from the width it has now.
	]=]
	local row = Instance.new("Frame")
	row.Name = "Row"
	row.BackgroundTransparency = 1
	row.Position, row.Size = rect({ 0.06, 0.12, 0.88, 0.76 })
	row.ZIndex = 6
	row.Parent = button
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = row
	local function rowWords(name: string, order: number): (TextLabel, UIStroke)
		local label = Instance.new("TextLabel")
		label.Name = name
		label.BackgroundTransparency = 1
		label.FontFace = BOLD_FONT
		label.TextColor3 = WHITE
		label.AutomaticSize = Enum.AutomaticSize.XY
		label.Size = UDim2.new()
		label.Text = ""
		label.LayoutOrder = order
		label.ZIndex = 7
		label.Parent = row
		local stroke = Instance.new("UIStroke")
		stroke.Color = INK
		stroke.LineJoinMode = Enum.LineJoinMode.Round
		stroke.Parent = label
		return label, stroke
	end
	local resetWords, resetStroke = rowWords("Words", 1)
	resetWords.Text = "RESET NOW"
	local robuxIcon = Instance.new("ImageLabel")
	robuxIcon.Name = "Robux"
	robuxIcon.BackgroundTransparency = 1
	robuxIcon.Image = UiAssets.g_robux.Id
	robuxIcon.LayoutOrder = 2
	robuxIcon.ZIndex = 7
	robuxIcon.Visible = false
	robuxIcon.Parent = row
	local cost, costStroke = rowWords("Price", 3)
	cost.Visible = false
	local rowSize = 0
	-- Told by its own contents' size, it only ever shrinks: text widths are
	-- not quite in step with the size, so a size that fits can measure too
	-- wide one size up and too narrow one down -- and re-fitting from that
	-- went back and forth for good (12-02: "Maximum event re-entrancy depth
	-- exceeded for AbsoluteContentSizeChanged")
	local function fitRow(fromContents: boolean?)
		local height, width = row.AbsoluteSize.Y, row.AbsoluteSize.X
		if height <= 0 or width <= 0 then
			return
		end
		local wanted = height * ROW_TEXT
		local perPoint = list.AbsoluteContentSize.X / math.max(resetWords.TextSize, 1)
		if perPoint > 0 and wanted * perPoint > width then
			wanted = width / perPoint
		end
		wanted = math.max(math.floor(wanted), 1)
		if wanted == rowSize or (fromContents and rowSize > 0 and wanted > rowSize) then
			return
		end
		rowSize = wanted
		resetWords.TextSize = wanted
		cost.TextSize = wanted
		robuxIcon.Size = UDim2.fromOffset(wanted * ROW_ICON, wanted * ROW_ICON)
		list.Padding = UDim.new(0, wanted * ROW_GAP)
		resetStroke.Thickness = math.clamp(wanted * ROW_OUTLINE, 1, 8)
		costStroke.Thickness = resetStroke.Thickness
	end
	row:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		fitRow()
	end)
	list:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
		fitRow(true)
	end)
	fitRow()
	button.MouseButton1Down:Connect(function()
		TweenService:Create(press, TweenInfo.new(0.06), { Scale = 0.94 }):Play()
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(press, TweenInfo.new(0.1), { Scale = 1 }):Play()
	end)
	button.Activated:Connect(function()
		TweenService:Create(press, TweenInfo.new(0.1), { Scale = 1 }):Play()
		pressReset()
	end)

	local shownPrice: number? = nil
	local function refresh()
		local price = workspace:GetAttribute("TrainPrice")
		local lowest, highest = range()
		if type(price) == "number" then
			current.Text = "Current Price : " .. priceText(price)
			local share = if highest > lowest then math.clamp((price - lowest) / (highest - lowest), 0, 1) else 1
			-- Along the bar, its tip MARKER_DROP down into it
			local wanted = UDim2.fromScale(share, MARKER_DROP)
			marker.Visible = true
			if shownPrice == nil then
				marker.Position = wanted
			elseif shownPrice ~= price then
				TweenService:Create(marker, MARKER_SLIDE, { Position = wanted }):Play()
			end
			shownPrice = price
		else
			current.Text = "Current Price : -"
			marker.Visible = false
		end
		low.Text = "Min\n" .. priceText(lowest)
		high.Text = "Max\n" .. priceText(highest)

		local left = untilNextPrice()
		timer.Text = if left then ("Resets in %dsec"):format(math.ceil(left)) else ""

		fetchRobux()
		local open = workspace:GetAttribute("TrainState") == "AtStation"
		face.Color = if open
			then ColorSequence.new(BUTTON_TOP, BUTTON_BOTTOM)
			else ColorSequence.new(BUTTON_OFF_TOP, BUTTON_OFF_BOTTOM)
		-- The Robux icon and the price beside the words, once the price is known
		robuxIcon.Visible = robux ~= nil
		cost.Visible = robux ~= nil
		cost.Text = if robux then tostring(robux) else ""
	end
	refresh()

	local alive = true
	task.spawn(function()
		while alive and billboard.Parent do
			task.wait(REFRESH)
			if alive and billboard.Parent then
				refresh()
			end
		end
	end)
	return refresh, function()
		alive = false
	end
end

local SellOilPanelController = {}

function SellOilPanelController:onStart()
	Observers.observeTag(TAG, function(model: Instance)
		local copy: BillboardGui? = nil
		local original: BillboardGui? = nil
		local stop: (() -> ())? = nil
		local connections = {}

		-- Built once its BillboardGui is here, on the part that holds it
		local function tryBuild()
			if copy then
				return
			end
			local found = model:FindFirstChildWhichIsA("BillboardGui", true)
			if not found then
				return
			end
			local part = found.Adornee or found:FindFirstAncestorWhichIsA("BasePart")
			if not part then
				return
			end
			original = found
			copy = found:Clone()
			copy.Name = "SellOilPanel"
			copy.Adornee = part
			copy.ResetOnSpawn = false
			copy.Enabled = true
			copy.Parent = LocalPlayer:WaitForChild("PlayerGui")
			found.Enabled = false
			local _, cleanup = build(copy)
			stop = cleanup
		end
		table.insert(
			connections,
			model.DescendantAdded:Connect(function(descendant)
				if descendant:IsA("BillboardGui") or descendant:IsA("BasePart") then
					task.defer(tryBuild)
				end
			end)
		)
		-- Its part streamed out: the copy goes with it, and comes back with it
		table.insert(
			connections,
			model.DescendantRemoving:Connect(function(descendant)
				if copy and (descendant == original or descendant == copy.Adornee) then
					if stop then
						stop()
						stop = nil
					end
					copy:Destroy()
					copy = nil
					original = nil
				end
			end)
		)
		tryBuild()

		return function()
			for _, connection in connections do
				connection:Disconnect()
			end
			if stop then
				stop()
			end
			if copy then
				copy:Destroy()
			end
			if original and original.Parent then
				original.Enabled = true
			end
		end
	end, { workspace })
end

return SellOilPanelController
