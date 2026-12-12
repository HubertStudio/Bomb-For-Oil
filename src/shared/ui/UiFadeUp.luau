--!nonstrict

--[=[
	A gain or a spend said on the number that changed (the user, 11-20: "ui
	fade-up for when i recieve or pay dollars/bones ... the textlabel colored
	red when loosing money, and green when recieving money"): "+$12" in green,
	"−$40" in red, popping up off the number, rising and fading.

	  UiFadeUp.show(amount, delta, kind, options?)

	`amount` is the number's kit label (UiBuild.text's Frame). The words go in
	it, so they grow and shrink with its screen (UiPixelScale) and swell with
	its pulse. `delta` is what it changed by; `kind` is "cash" or "bones", how
	the words are written -- shortened as the wallet shortens long numbers
	(1.2K: the user, 11-11). options:
	  size     the words' design size (SIZE)
	  beside   { labels }: start right of these labels' words, not over the
	           number (a touch screen's wallet lines, stacked under the top
	           bar, have room only to the right)

	A change the same way within MERGE seconds of the last one on the same
	number is added to it, so a run of pickups reads as one number counting
	up, and its rise starts again from there. Nothing is shown for a number
	whose screen is not up.
]=]

local TweenService = game:GetService("TweenService")

local UiDraw = shared("UiDraw")
local UiPixelScale = shared("UiPixelScale")

local C = UiDraw.Colors
local F = UiDraw.Fonts

local UiFadeUp = {}

-- The words: this design size, gains in the kit's green, spends in its red
local SIZE = 20
local GAIN, SPEND = C.Green, C.Red
local MINUS = "\u{2212}"
local OUTLINE = 1.5
local SHADOW_SEE = 0.45

-- Its life: popping in from POP_FROM of its size, rising RISE of the number's
-- height over LIFE, solid for HOLD of that, then fading
local POP = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local POP_FROM = 0.55
local LIFE = 1.15
local HOLD = 0.5
local RISE = 1.25
-- Over the number, it starts this far up its height, clear of its words
local ABOVE = 0.55
-- Beside the words: this far right of them, a share of the number's height,
-- and rising less
local BESIDE_GAP = 0.3
local BESIDE_RISE = 0.45

-- Added to the last one the same way within this long of its start
local MERGE = 0.6
-- The most on one number at once: the oldest goes first
local MOST = 3

-- [amount] = its live ones, oldest first. A plain table, let go of with the
-- number: a weak one can forget a label that is still there (11-20)
local live = {}

-- "+$12.5", "−$1,250", "+$12.5K"; bones the same without the dollar
local function written(delta: number, kind: string): string
	local amount = math.abs(delta)
	local number
	if amount >= 1e4 then
		number = UiDraw.short(amount)
	elseif amount >= 1e3 then
		number = UiDraw.commas(amount)
	else
		number = UiDraw.amount(math.floor(amount * 100 + 0.5) / 100)
	end
	local sign = if delta < 0 then MINUS else "+"
	return sign .. (if kind == "cash" then UiDraw.Currency else "") .. number
end

local function label(name: string, holder: Frame, color: Color3, size: number, z: number): (TextLabel, UIStroke)
	local text = Instance.new("TextLabel")
	text.Name = name
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(1, 1)
	text.FontFace = F.Label
	text.TextColor3 = color
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.TextYAlignment = Enum.TextYAlignment.Center
	text.TextWrapped = false
	text.ZIndex = z
	text:SetAttribute("PxTextSize", size)
	text.TextSize = size
	local stroke = Instance.new("UIStroke")
	stroke.Color = C.Ink
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke:SetAttribute("PxThickness", OUTLINE)
	stroke.Thickness = OUTLINE
	stroke.Parent = text
	text.Parent = holder
	return text, stroke
end

-- Whether `amount` can be seen at all: its screen up
local function shown(amount: GuiObject): boolean
	local gui = amount:FindFirstAncestorWhichIsA("LayerCollector")
	return gui ~= nil and gui.Enabled
end

-- Where it starts and where it ends up, in `amount`: over its words, or right
-- of the words of `beside`
local function course(amount: GuiObject, beside): (UDim2, UDim2)
	if beside then
		local height = amount.AbsoluteSize.Y
		local right = nil
		for _, other in beside do
			local words = typeof(other) == "Instance" and other:FindFirstChild("Text")
			if words and words:IsA("TextLabel") and other.Visible and words.Text ~= "" then
				local edge = words.AbsolutePosition.X + words.TextBounds.X
				right = if right then math.max(right, edge) else edge
			end
		end
		if right and height > 0 then
			local x = right - amount.AbsolutePosition.X + height * BESIDE_GAP
			return UDim2.new(0, x, 0.5, 0), UDim2.new(0, x, 0.5 - BESIDE_RISE, 0)
		end
	end
	return UDim2.fromScale(0, 0.5 - ABOVE), UDim2.fromScale(0, 0.5 - ABOVE - RISE)
end

local function finish(entry)
	local list = live[entry.amount]
	if list then
		local index = table.find(list, entry)
		if index then
			table.remove(list, index)
		end
	end
	for _, tween in entry.tweens do
		tween:Cancel()
	end
	table.clear(entry.tweens)
	entry.holder:Destroy()
end

-- From the start: popping in where it starts, rising, solid a while, fading
local function play(entry)
	for _, tween in entry.tweens do
		tween:Cancel()
	end
	table.clear(entry.tweens)
	entry.bornAt = os.clock()
	entry.from, entry.to = course(entry.amount, entry.beside)
	entry.holder.Position = entry.from
	entry.scale.Scale = POP_FROM
	entry.text.TextTransparency = 0
	entry.stroke.Transparency = 0
	entry.shadow.TextTransparency = SHADOW_SEE
	entry.shadowStroke.Transparency = SHADOW_SEE

	local fade = TweenInfo.new(LIFE - HOLD, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, HOLD)
	local rise = TweenService:Create(
		entry.holder,
		TweenInfo.new(LIFE, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
		{ Position = entry.to }
	)
	local tweens = {
		rise,
		TweenService:Create(entry.scale, POP, { Scale = 1 }),
		TweenService:Create(entry.text, fade, { TextTransparency = 1 }),
		TweenService:Create(entry.stroke, fade, { Transparency = 1 }),
		TweenService:Create(entry.shadow, fade, { TextTransparency = 1 }),
		TweenService:Create(entry.shadowStroke, fade, { Transparency = 1 }),
	}
	entry.tweens = tweens
	rise.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed and entry.tweens == tweens then
			finish(entry)
		end
	end)
	for _, tween in tweens do
		tween:Play()
	end
end

function UiFadeUp.show(amount: GuiObject, delta: number, kind: string, options)
	if type(delta) ~= "number" or delta ~= delta or math.abs(delta) < 0.005 then
		return
	end
	if not (amount and amount.Parent) or not shown(amount) then
		return
	end
	options = options or {}
	local spend = delta < 0

	local list = live[amount]
	if not list then
		list = {}
		live[amount] = list
		amount.Destroying:Once(function()
			live[amount] = nil
		end)
	end

	-- The same way, lately, on the same number: added to it
	local last = list[#list]
	if last and last.spend == spend and os.clock() - last.bornAt < MERGE and last.holder.Parent then
		last.total += delta
		UiDraw.setText(last.holder, written(last.total, kind))
		play(last)
		return
	end

	while #list >= MOST do
		finish(list[1])
	end

	local size = options.size or SIZE
	local color = if spend then SPEND else GAIN
	local holder = Instance.new("Frame")
	holder.Name = "FadeUp"
	holder.BackgroundTransparency = 1
	-- Held at its left middle, where its words start, so it pops from there
	holder.AnchorPoint = Vector2.new(0, 0.5)
	holder.Size = UDim2.fromScale(1, 1)
	holder.ZIndex = amount.ZIndex + 2
	local scale = Instance.new("UIScale")
	scale.Parent = holder
	-- A soft ink copy a touch under the words, as the kit's labels have
	local shadow, shadowStroke = label("Shadow", holder, C.Ink, size, holder.ZIndex)
	shadow.Position = UDim2.fromScale(0, 0.06)
	local text, stroke = label("Text", holder, color, size, holder.ZIndex + 1)
	holder.Parent = amount
	for _, item in { shadow, shadowStroke, text, stroke } do
		UiPixelScale.refresh(item)
	end

	local entry = {
		amount = amount,
		holder = holder,
		scale = scale,
		text = text,
		stroke = stroke,
		shadow = shadow,
		shadowStroke = shadowStroke,
		beside = options.beside,
		spend = spend,
		total = delta,
		tweens = {},
		bornAt = 0,
	}
	UiDraw.setText(holder, written(delta, kind))
	table.insert(list, entry)
	play(entry)
end

return UiFadeUp
