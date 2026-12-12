--!nonstrict
-- The Barracks (StarterGui > Barracks): where the player boosts their defences for tickets, over the shops' podium
-- where the picked defence stands (BarracksController opens it through gearShop, as the totems' shop opens). Laid
-- out as the user drew it (12-08): the BARRACKS plate at the top with its X; on the left the defence on the podium:
-- its name, a pip for each boost level (the ones it has in gold) and its boost as n/7, its damage and health now and
-- after one more boost (now -> next, the next in green; the user: "dont forget to put the damage, not just the
-- health"), and what a boost gives; the DEFENCES list on the right, each defence's picture and its boost, the one on
-- the podium ringed in gold; and at the foot "Drag to preview" (gearShop turns the podium by dragging) over the
-- button, a ticket and the next boost's price, grey while the player is short of it, MAX BOOST at the last level
-- (the user: "swap the tickets button with the label for dragging"). The defences, prices and what a boost does are
-- BarracksBoostConfig's.
--
--   Barracks.Panel                 what gearShop asks of a shop's screen: :Load() (nothing to load), :Refresh()
--   Barracks.setBoosts(boosts)     the player's boost for each defence: { [defence id] = level } (their saved
--                                  BarracksBoost)
--   Barracks.setTickets(amount)    the player's tickets
--   Barracks.showList()            the shop opening: the defence on the podium shown (the first one, before any)
--   Barracks.setOnStand(id)        the defence standing on the podium: shown on the left, its row ringed in gold
--   Barracks.onPick(fn)            a defence picked in the list: fn(defenceId) (game code stands it on the podium)
--   Barracks.onBoost(fn)           the button pressed for a defence the player can pay for: fn(defenceId) (game code
--                                  asks the server)
--   Barracks.boosted(id, quiet?)   the server said yes: the sound, and a word to say so unless `quiet` (the podium
--                                  says it instead)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UI = script.Parent.Parent
local Draw = require(UI.Draw)
local Art = require(UI.Art)
local Sound = require(UI.Sound)
local GameButton = require(UI.Components.GameButton)
local Toasts = require(UI.Components.Toasts)
local BarracksBoostConfig = require(ReplicatedStorage.Shared.configs.BarracksBoostConfig)

local Barracks = { Name = "Barracks", Overlay = true, Blur = false, HideBehind = true, KeepBehind = { "Wallet" } }

local C = Draw.Colors
local MAX = BarracksBoostConfig.MaxBoost

-- The pips on the left, in its design pixels (Info's DesignSize): a pill for each boost level, then the n/7
local PIP_W, PIP_H, PIP_GAP, COUNT_GAP = 38, 18, 8, 14
local PIP_EMPTY = Color3.fromRGB(42, 24, 12)
local PIP_DIM = Color3.fromRGB(96, 70, 50)
-- The list: a row every KIND_PITCH design pixels, lit this much at rest, under the mouse, and while its defence
-- stands on the podium (ringed in gold too)
local KIND_PITCH = 96
local ROW_REST, ROW_HOVER, ROW_ON = 0.94, 0.88, 0.8
-- The list's pictures: seen from ANGLE round, with ICON_ROOM the room left round each
local MODEL_FOV = 30
local ICON_ROOM = 0.72
local ANGLE = math.rad(35)
-- A short touch screen (a phone): each part grows this much, by its size (so PixelScale grows its words with it);
-- the list no lower than FOOT of the way down
local TOUCH_HEIGHT = 560
local TOUCH_GROW = { Header = 1.25, Info = 1.2, Buy = 1.2, Holder = 1.16 }
local FOOT = 0.975
local POP = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

-- Over the button: gearShop turns the podium by dragging
local HINT = "Drag to preview"

-- How each stat reads: its name, and its picture -- a glyph, tinted, or a picture as it is (Picture an Art name,
-- Image an image). Only the ones a boost raises show (BarracksBoostConfig's GAIN: damage and health).
local STATS = {
	damage = { Name = "DAMAGE", Glyph = "g_fire", Tint = Color3.fromRGB(255, 150, 70) },
	hitpoints = { Name = "HEALTH", Picture = "heart_full" },
	firerate = { Name = "FIRE RATE", Glyph = "g_clock" },
	-- RANGE for what shoots, RADIUS for what doesn't (a trap)
	radius = { Name = "RANGE", Still = "RADIUS", Glyph = "g_pin" },
	blast = { Name = "BLAST", Picture = "bomb" },
}

local boosts = {}
local tickets = 0
local onStand: string? = nil
local pickListeners, boostListeners = {}, {}
-- Drawn once the screen is bound (Bind)
local redraw = function() end
local show = function(_id: string?) end
local showList = function() end

Barracks.Panel = {
	Load = function() end,
	Refresh = function()
		redraw()
	end,
}

local function touchOnly(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

-- 40 -> "40", 1200 -> "1,200", 22.9167 -> "22.9", 0.1667 -> "0.17"
local function number(value: number): string
	local rounded = math.round(value)
	if math.abs(value - rounded) < 0.05 then
		return Draw.commas(rounded)
	elseif value < 1 then
		return (string.gsub(string.format("%.2f", value), "0$", ""))
	end
	return string.format("%.1f", value)
end

local function shown(stat, value: number): string
	return number(value) .. (stat.Unit or "")
end

local function levelOf(id: string): number
	local level = boosts[id]
	return if type(level) == "number" then math.clamp(level, 0, MAX) else 0
end

-- A boost raises this stat (BarracksBoostConfig's GAIN)
local function raised(key: string): boolean
	return BarracksBoostConfig.multiplier(key, 1) > 1 + 1e-6
end

-- The defence's model in ReplicatedStorage.Assets (BarracksBoostConfig's Model path), or nil
local function modelOf(defence): Instance?
	local node: Instance? = ReplicatedStorage:FindFirstChild("Assets")
	for _, step in string.split(defence.Model or "", "/") do
		node = node and node:FindFirstChild(step)
	end
	return node
end

-- A copy of `defence`'s model in `viewport` (anything else there goes), the camera looking at it from `angle` round
-- with `room` round it, as the gameplay place's card draws them
local function stage(viewport: ViewportFrame, defence, angle: number, room: number)
	for _, child in viewport:GetChildren() do
		if not child:IsA("Camera") then
			child:Destroy()
		end
	end
	local source = defence and modelOf(defence)
	if not (source and source:IsA("Model")) then
		return
	end
	local copy = source:Clone()
	for _, d in copy:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("ProximityPrompt") or d:IsA("Sound") or d:IsA("ParticleEmitter") then
			d:Destroy()
		end
	end
	copy:PivotTo(CFrame.new())
	copy.Parent = viewport
	local camera = viewport:FindFirstChildOfClass("Camera") or Instance.new("Camera")
	camera.FieldOfView = MODEL_FOV
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	local boxCFrame, size = copy:GetBoundingBox()
	local centre = boxCFrame.Position
	local distance = size.Magnitude / 2 / math.sin(math.rad(MODEL_FOV) / 2) * room
	local eye = centre + Vector3.new(math.cos(angle), 0.62, math.sin(angle)).Unit * distance
	camera.CFrame = CFrame.lookAt(eye, centre)
end

-- What a boost gives defence `id`, in a line: "+50% damage and health per boost" (the stats it has that a boost
-- raises)
local function gainLine(id: string): string
	local base = BarracksBoostConfig.stats(id, 0)
	local byPercent, order = {}, {}
	for _, stat in BarracksBoostConfig.Stats do
		local percent = math.round((BarracksBoostConfig.multiplier(stat.Key, 1) - 1) * 100)
		if percent > 0 and (base[stat.Key] or 0) > 0 then
			if not byPercent[percent] then
				byPercent[percent] = {}
				table.insert(order, percent)
			end
			local look = STATS[stat.Key]
			table.insert(byPercent[percent], string.lower(if look then look.Name else stat.Name))
		end
	end
	local parts = {}
	for _, percent in order do
		local names = byPercent[percent]
		local last = table.remove(names)
		local said = if #names > 0 then table.concat(names, ", ") .. " and " .. last else last
		table.insert(parts, ("+%d%% %s"):format(percent, said))
	end
	return if #parts > 0 then table.concat(parts, ", ") .. " per boost" else ""
end

function Barracks.setBoosts(value)
	boosts = if type(value) == "table" then value else {}
	redraw()
end

function Barracks.setTickets(value)
	tickets = if type(value) == "number" then value else 0
	redraw()
end

function Barracks.showList()
	showList()
end

function Barracks.setOnStand(id: string?)
	onStand = id
	show(id)
end

function Barracks.onPick(callback: (defenceId: string) -> ())
	table.insert(pickListeners, callback)
end

function Barracks.onBoost(callback: (defenceId: string) -> ())
	table.insert(boostListeners, callback)
end

function Barracks.boosted(id: string, quiet: boolean?)
	Sound.play("buy")
	local defence = BarracksBoostConfig.get(id)
	if defence and not quiet then
		Toasts.push("achievement", defence.Name .. " boosted!")
	end
end

-- A button in `style`, with its glyph and its price in the colour its word takes
local function restyle(button: GuiObject, style: string)
	GameButton.setStyle(button, style)
	local look = GameButton.Styles[style]
	local content = button:FindFirstChild("Content", true)
	local word = content and content:FindFirstChild("Word")
	if not (content and word) then
		return
	end
	for _, item in content:GetDescendants() do
		if item:IsA("ImageLabel") and item:GetAttribute("Glyph") then
			item.ImageColor3 = look.Text
		elseif item:IsA("TextLabel") and item.Name == "Price" then
			item.TextColor3 = word.TextColor3
			local outline, wordOutline = item:FindFirstChildOfClass("UIStroke"), word:FindFirstChildOfClass("UIStroke")
			if outline and wordOutline then
				outline.Transparency = wordOutline.Transparency
			end
		end
	end
end

function Barracks.Bind(manager, gui: ScreenGui)
	local root = gui.Fade.Root
	local plate, info, buy, holder = root.Header, root.Info, root.Buy, root.Holder
	local body = info.Body
	local nameLabel, gainLabel, pop = body.Title, body.Gain, body.Pop
	local levelRow = body.Level
	local pipsBox, count = levelRow.Pips, levelRow.Count
	local statTemplate = body.StatTemplate
	local button, hint = buy.Button, buy.Hint
	local content = button.Cap.Face.Content
	local iconSlot, boostWord = content.IconSlot, content.Word
	local ticketSlot, boostPrice = content.TicketSlot, content.Price
	local kinds = holder.Window.Summary.Kinds
	local infoSize = info:GetAttribute("DesignSize")
	local levelHeight = infoSize.Y * levelRow.Size.Y.Scale
	local kindsHeight = holder:GetAttribute("DesignSize").Y * kinds.Size.Y.Scale
	-- Each part's size and place as built, grown and moved from on a phone (fit)
	local built, at = {}, {}
	for _, group in { plate, info, buy, holder } do
		built[group] = group.Size
		at[group] = group.Position
	end

	local shownId: string? = nil -- the defence on the left: the one on the podium, or the one just picked
	local hovered: string? = nil -- the list's row under the mouse
	local kindRows, statRows, pips = {}, {}, {}

	-- A pip for each boost level, the n/7 after them
	local width = MAX * PIP_W + (MAX - 1) * PIP_GAP
	pipsBox.Size = UDim2.fromScale(width / infoSize.X, 1)
	count.Position = UDim2.fromScale((width + COUNT_GAP) / infoSize.X, count.Position.Y.Scale)
	for n = 1, MAX do
		local pip = Instance.new("Frame")
		pip.Name = "Pip" .. n
		pip.BorderSizePixel = 0
		pip.BackgroundColor3 = PIP_EMPTY
		pip.AnchorPoint = Vector2.new(0, 0.5)
		pip.Position = UDim2.fromScale((n - 1) * (PIP_W + PIP_GAP) / width, 0.5)
		pip.Size = UDim2.fromScale(PIP_W / width, PIP_H / levelHeight)
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = pip
		local ring = Instance.new("UIStroke")
		ring.Thickness = 2
		ring:SetAttribute("PxThickness", 2)
		ring.Color = PIP_DIM
		ring.Parent = pip
		pip.Parent = pipsBox
		pips[n] = pip
	end

	-- A row for each stat, shown for the defences that have it when a boost raises it
	for i, stat in BarracksBoostConfig.Stats do
		local row = statTemplate:Clone()
		row.Name = stat.Key
		row.Visible = false
		row.LayoutOrder = statTemplate.LayoutOrder + i
		local look = STATS[stat.Key]
		local icon = row.Icon
		if look and look.Glyph then
			Art.swap(icon, look.Glyph)
			icon.ImageColor3 = look.Tint or C.Muted
		elseif look and look.Picture then
			Art.swap(icon, look.Picture)
			icon:SetAttribute("Glyph", nil)
			icon.ImageColor3 = Color3.new(1, 1, 1)
		elseif look and look.Image then
			icon.Image = look.Image
			icon:SetAttribute("Art", nil)
			icon:SetAttribute("Glyph", nil)
			icon.ImageColor3 = Color3.new(1, 1, 1)
		end
		row.Caption.Text = if look then look.Name else string.upper(stat.Name)
		row.Parent = body
		statRows[stat.Key] = row
	end

	-- The list's rows lit: the one on the podium ringed in gold, the one under the mouse
	local function light()
		for id, row in kindRows do
			local on = id == shownId
			row.BackgroundTransparency = if on then ROW_ON elseif id == hovered then ROW_HOVER else ROW_REST
			row.Ring.Enabled = on
		end
	end

	show = function(id: string?)
		local defence = (id and BarracksBoostConfig.get(id)) or BarracksBoostConfig.Defences[1]
		if not defence then
			return
		end
		if defence.Id ~= shownId then
			shownId = defence.Id
			-- A little pop as a defence comes in
			pop.Scale = 0.96
			TweenService:Create(pop, POP, { Scale = 1 }):Play()
		end
		redraw()
	end

	showList = function()
		hovered = nil
		show(onStand)
	end

	-- A row for each defence: its picture (not its name, as the gameplay place's) and its boost
	local kindTemplate = kinds.KindTemplate
	for i, defence in BarracksBoostConfig.Defences do
		local row = kindTemplate:Clone()
		row.Name = defence.Id
		row.Visible = true
		row.Position = UDim2.fromScale(
			kindTemplate.Position.X.Scale,
			kindTemplate.Position.Y.Scale + (i - 1) * KIND_PITCH / kindsHeight
		)
		stage(row.Icon, defence, ANGLE, ICON_ROOM)
		row.MouseEnter:Connect(function()
			hovered = defence.Id
			light()
		end)
		row.MouseLeave:Connect(function()
			if hovered == defence.Id then
				hovered = nil
				light()
			end
		end)
		row.Activated:Connect(function()
			Sound.play("press")
			show(defence.Id)
			for _, callback in pickListeners do
				task.spawn(callback, defence.Id)
			end
		end)
		row.Parent = kinds
		kindRows[defence.Id] = row
	end

	redraw = function()
		-- The list: each defence's boost
		for id, row in kindRows do
			local level = levelOf(id)
			local maxed = level >= MAX
			Draw.setText(row.Chip.Word, if maxed then "MAX" else ("%d/%d"):format(level, MAX))
			Draw.setColor(row.Chip.Word, if maxed then C.Green else C.Gold)
		end
		light()

		local defence = shownId and BarracksBoostConfig.get(shownId)
		if not defence then
			return
		end
		-- The left: its name, its pips and its boost
		local id = defence.Id
		local level = levelOf(id)
		local maxed = level >= MAX
		Draw.setText(nameLabel, string.upper(defence.Name))
		Draw.setText(count, if maxed then "MAX" else ("%d/%d"):format(level, MAX))
		Draw.setColor(count, if maxed then C.Green else C.Gold)
		for n, pip in pips do
			local on = n <= level
			pip.BackgroundColor3 = if on then C.Gold else PIP_EMPTY
			local ring = pip:FindFirstChildOfClass("UIStroke")
			if ring then
				ring.Color = if on then C.Gold else PIP_DIM
			end
		end

		-- What a boost raises, now and after one more boost
		local now = BarracksBoostConfig.stats(id, level)
		local after = if maxed then nil else BarracksBoostConfig.stats(id, level + 1)
		local shoots = (now.firerate or 0) > 0
		for _, stat in BarracksBoostConfig.Stats do
			local row = statRows[stat.Key]
			local value = now[stat.Key]
			local visible = raised(stat.Key) and type(value) == "number" and value > 0
			row.Visible = visible
			if visible then
				local look = STATS[stat.Key]
				if look and look.Still then
					row.Caption.Text = if shoots then look.Name else look.Still
				end
				local next = after and after[stat.Key]
				local changes = type(next) == "number" and math.abs(next - value) > 1e-6
				row.Values.Now.Text = shown(stat, value)
				row.Values.Arrow.Visible = changes
				row.Values.Next.Visible = changes
				if changes then
					row.Values.Next.Text = shown(stat, next)
				end
			end
		end
		Draw.setText(gainLabel, if maxed then "As strong as it gets" else gainLine(id))

		-- The button: a ticket and the next boost's price, grey while the player is short of it (as the shops'
		-- buttons, the user, 11-22); MAX BOOST at the last level
		local price = if maxed then nil else BarracksBoostConfig.price(id, level + 1)
		local short = price ~= nil and tickets < price
		iconSlot.Visible = maxed
		boostWord.Visible = maxed
		ticketSlot.Visible = not maxed
		boostPrice.Visible = not maxed
		if maxed then
			Art.swap(iconSlot.Icon, "g_star")
			iconSlot.Icon.Rotation = 0
			boostWord.Text = "MAX BOOST"
			restyle(button, "Dark")
		else
			boostPrice.Text = Draw.commas(price or 0)
			restyle(button, if short then "Gray" else "Green")
		end
	end

	GameButton.bind(button, function()
		local id = shownId
		if not id then
			return
		end
		local level = levelOf(id)
		if level >= MAX then
			Sound.play("denied")
			return
		end
		-- Not enough tickets: said on screen, with the error sound (Toasts, as the shops do)
		local price = BarracksBoostConfig.price(id, level + 1) or math.huge
		if tickets < price then
			Toasts.cantAfford()
			return
		end
		for _, callback in boostListeners do
			task.spawn(callback, id)
		end
	end)
	GameButton.bind(plate.Close, function()
		manager:Close()
	end)

	-- The device's safe area, clear of a phone's notch, rounded corners and home bar: a frame filling a ScreenGui
	-- inset to it (as Toasts' screen is). This screen spans the whole screen, for its shade; its parts keep inside.
	local safeGui = Instance.new("ScreenGui")
	safeGui.Name = "BarracksSafeArea"
	safeGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	safeGui.IgnoreGuiInset = true
	safeGui.ResetOnSpawn = false
	local safe = Instance.new("Frame")
	safe.Name = "Area"
	safe.BackgroundTransparency = 1
	safe.Size = UDim2.fromScale(1, 1)
	safe.Parent = safeGui
	safeGui.Parent = gui.Parent

	-- On a phone each part grows, by its size: a UIScale would grow its words twice over (PixelScale reads the
	-- grown size, then the UIScale grows them again). And each keeps to the safe area.
	local function fit()
		local camera = workspace.CurrentCamera
		local viewport = if camera then camera.ViewportSize else Vector2.new(1600, 900)
		local small = touchOnly() and viewport.Y < TOUCH_HEIGHT
		local full, origin = gui.AbsoluteSize, gui.AbsolutePosition
		local area, corner = safe.AbsoluteSize, safe.AbsolutePosition
		local left, top, right, bottom = 0, 0, 0, 0
		if full.X > 0 and full.Y > 0 and area.X > 0 and area.Y > 0 then
			left = math.max(0, corner.X - origin.X) / full.X
			top = math.max(0, corner.Y - origin.Y) / full.Y
			right = math.max(0, origin.X + full.X - corner.X - area.X) / full.X
			bottom = math.max(0, origin.Y + full.Y - corner.Y - area.Y) / full.Y
		end
		for group, base in built do
			local grow = if small then TOUCH_GROW[group.Name] or 1 else 1
			if group == holder then
				-- (no lower than the foot)
				grow = math.min(grow, (FOOT - bottom - at[holder].Y.Scale - top) / base.Y.Scale)
			end
			group.Size = UDim2.fromScale(base.X.Scale * grow, base.Y.Scale * grow)
		end
		info.Position = UDim2.fromScale(at[info].X.Scale + left, at[info].Y.Scale + top)
		holder.Position = UDim2.fromScale(at[holder].X.Scale - right, at[holder].Y.Scale + top)
		plate.Position = UDim2.fromScale(at[plate].X.Scale, at[plate].Y.Scale + top)
		buy.Position = UDim2.fromScale(at[buy].X.Scale, at[buy].Y.Scale - bottom)
	end
	fit()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	safe:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	safe:GetPropertyChangedSignal("AbsolutePosition"):Connect(fit)
	manager:Watch(Barracks.Name, function(isOpen)
		if isOpen then
			fit()
		end
	end)

	Draw.setText(hint.Text, HINT)
	showList()
end

return Barracks
