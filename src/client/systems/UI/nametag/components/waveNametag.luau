--!nonstrict

--[=[
	One player's nametag (NametagController): their name, and over it their best wave -- their rank's emblem
	(WaveRanksConfig) and the number by it, in the rank's colour, light at the top and the rank's own at the
	bottom. A rank whose emblem isn't uploaded yet shows the config's Icon glyph in its colours instead.

	A BillboardGui on the head, sized in studs, so it shrinks with distance as the head does. Every piece has its
	size in shares of it worked out from studs, so nothing waits on a constraint to size it; the outlines, which
	are in pixels, are kept in proportion as it shrinks (_scaleLines).

	Ported from the Lobby (12-04: "look at lobby branch, and bring from there the nametag overhead with your
	rank"). Two changes for this place: the stand-in glyph comes from its UiAssets (the Lobby's comes from
	ReplicatedStorage.UI.Art), and setVisible shows and hides a frame inside the gui, not the gui's Enabled --
	the barracks map turns every character's BillboardGui off by Enabled while it is open (BarracksViewWorld),
	and our own tag's first-person check would turn it back on every frame.

	  local tag = waveNametag.new(head, name)
	  tag:setWave(wave)      the emblem and number for `wave` (0 too); nil, not known yet: just the name
	  tag:setVisible(shown)
	  tag:destroy()
]=]

local UiAssets = shared("UiAssets")
local WaveRanksConfig = shared("WaveRanksConfig")

-- The whole tag, in studs, and how far over the middle of the head its middle is: the name's bottom just over
-- the head, where Roblox's own name was
local WIDTH, HEIGHT, LIFT = 6, 2.6, 2.55
-- The wave's row on top and the name at the bottom, as shares of the height
local WAVE_SHARE, NAME_SHARE = 0.6, 0.36
-- The number's height, as a share of the row's; how wide a character of it is, as a share of its height; the gap
-- between emblem and number, as a share of the row's height
local NUMBER_SHARE, CHAR_WIDTH, GAP = 0.62, 0.62, 0.06
-- The emblem: its slot in the row as wide as this many of the row's height, so its wings clear the number, and
-- the emblem itself this many of the row's height across, spilling over the row's top and bottom -- its image
-- has room round the crest for the glow, so it is drawn bigger than its slot
local ICON_SLOT, EMBLEM_SIZE = 1.3, 1.5
-- Outlines, as shares of the tag's height in pixels; the stand-in glyph's outline, as how much bigger its dark
-- copy is
local TEXT_LINE, ICON_LINE = 0.026, 1.2
local INK = Color3.fromRGB(14, 8, 4)
local FONT = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)

-- One of the screens' images (UiAssets), when there is one by that name
local function setArt(label: ImageLabel, name: string)
	local asset = UiAssets[name]
	if type(asset) == "table" and type(asset.Id) == "string" then
		label.Image = asset.Id
	end
end

-- The rank `wave` is of: the last one whose From it reaches
local function rankOf(wave: number)
	local found = WaveRanksConfig.Ranks[1]
	for _, rank in WaveRanksConfig.Ranks do
		if wave >= rank.From then
			found = rank
		end
	end
	return found
end

local function image(name: string, size: number): ImageLabel
	local label = Instance.new("ImageLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(size, size)
	label.ScaleType = Enum.ScaleType.Fit
	return label
end

local Tag = {}
Tag.__index = Tag

local waveNametag = {}

function waveNametag.new(head: BasePart, name: string)
	local gui = Instance.new("BillboardGui")
	gui.Name = "WaveNametag"
	gui.Adornee = head
	gui.Size = UDim2.fromScale(WIDTH, HEIGHT)
	gui.StudsOffset = Vector3.new(0, LIFT, 0)
	gui.LightInfluence = 0
	gui.MaxDistance = 110
	gui.ClipsDescendants = false
	-- Left out of any copy of the character: the shops' podium shows a copy of it (HudController), and so does the
	-- Tesla video (VideoShooter), and neither is to wear its nametag (the user, 11-22: "remove the nametag when on
	-- shops")
	gui.Archivable = false

	-- Everything on it, in one frame the whole gui's size: shown and hidden by setVisible
	local root = Instance.new("Frame")
	root.Name = "Tag"
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	root.Parent = gui

	local self = setmetatable({ gui = gui, root = root, strokes = {}, row = nil }, Tag)

	local label = self:_text("PlayerName", name)
	label.AnchorPoint = Vector2.new(0.5, 1)
	label.Position = UDim2.fromScale(0.5, 1)
	label.Size = UDim2.fromScale(1, NAME_SHARE)
	label.TextColor3 = Color3.fromRGB(255, 250, 240)
	label.Parent = root

	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		self:_scaleLines()
	end)
	gui.Parent = head
	return self
end

-- A text label outlined in ink, its outline kept in proportion (_scaleLines)
function Tag:_text(name: string, text: string): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.FontFace = FONT
	label.Text = text
	label.TextScaled = true
	local stroke = Instance.new("UIStroke")
	stroke.Color = INK
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Thickness = math.max(1, self.gui.AbsoluteSize.Y * TEXT_LINE)
	stroke.Parent = label
	table.insert(self.strokes, stroke)
	return label
end

-- Every outline in proportion to the tag, now it's this many pixels tall
function Tag:_scaleLines()
	local thickness = math.max(1, self.gui.AbsoluteSize.Y * TEXT_LINE)
	for i = #self.strokes, 1, -1 do
		local stroke = self.strokes[i]
		if stroke.Parent then
			stroke.Thickness = thickness
		else
			table.remove(self.strokes, i)
		end
	end
end

--[=[
	The wave's row, made the first time: the emblem and the number side by side, in the middle over the name. The
	emblem has a slot ICON_SLOT of the row's height wide, and the number is as wide as its characters, so the two
	stay together in the middle whatever its length (setWave sets the number's width).
]=]
function Tag:_makeRow()
	local rowH = WAVE_SHARE * HEIGHT -- studs
	local row = Instance.new("Frame")
	row.Name = "Wave"
	row.BackgroundTransparency = 1
	row.AnchorPoint = Vector2.new(0.5, 0)
	row.Position = UDim2.fromScale(0.5, 0)
	row.Size = UDim2.fromScale(1, WAVE_SHARE)
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(GAP * rowH / WIDTH, 0)
	list.Parent = row

	local icon = Instance.new("Frame")
	icon.Name = "Icon"
	icon.BackgroundTransparency = 1
	icon.LayoutOrder = 1
	icon.Size = UDim2.fromScale(ICON_SLOT * rowH / WIDTH, 1)
	-- The rank's emblem, when it has one uploaded: square, EMBLEM_SIZE of the row's height, in the slot's middle
	local emblem = image("Emblem", 1)
	emblem.Size = UDim2.fromScale(EMBLEM_SIZE / ICON_SLOT, EMBLEM_SIZE)
	emblem.Parent = icon
	-- Else the stand-in glyph, on a dark copy of itself a little bigger that outlines it against anything behind
	local outline = image("Outline", 0.62 * ICON_LINE)
	outline.ImageColor3 = INK
	setArt(outline, WaveRanksConfig.Icon)
	outline.Parent = icon
	local glyph = image("Glyph", 0.62)
	setArt(glyph, WaveRanksConfig.Icon)
	local glyphTint = Instance.new("UIGradient")
	glyphTint.Rotation = 90
	glyphTint.Parent = glyph
	glyph.Parent = icon
	icon.Parent = row

	local number = self:_text("Number", "0")
	number.LayoutOrder = 2
	number.TextColor3 = Color3.new(1, 1, 1)
	number.TextXAlignment = Enum.TextXAlignment.Left
	local numberTint = Instance.new("UIGradient")
	numberTint.Rotation = 90
	numberTint.Parent = number
	number.Parent = row

	row.Parent = self.root
	self.row = row
	self.number = number
	self.emblem, self.outline, self.glyph = emblem, outline, glyph
	self.tints = { glyphTint, numberTint }
	self:_scaleLines()
end

-- The emblem and number for `wave` (0 too: a player yet to clear one). nil, before the server has said: just the name.
function Tag:setWave(wave: number?)
	if type(wave) ~= "number" then
		if self.row then
			self.row.Visible = false
		end
		return
	end
	if not self.row then
		self:_makeRow()
	end
	wave = math.max(0, math.floor(wave))
	local rank = rankOf(wave)
	local text = tostring(wave)
	local rowH = WAVE_SHARE * HEIGHT
	self.number.Text = text
	-- As wide as its characters, so the emblem and it sit together in the middle
	self.number.Size = UDim2.fromScale(#text * CHAR_WIDTH * NUMBER_SHARE * rowH / WIDTH, NUMBER_SHARE)
	local colours = ColorSequence.new(rank.Light, rank.Color)
	for _, gradient in self.tints do
		gradient.Color = colours
	end
	-- Its emblem, or the stand-in glyph till it has one
	local emblem = rank.Emblem
	self.emblem.Image = emblem or ""
	self.emblem.Visible = emblem ~= nil
	self.outline.Visible = emblem == nil
	self.glyph.Visible = emblem == nil
	self.row.Visible = true
end

-- By its inner frame, so whatever turns the gui itself off (the barracks map) is left to
function Tag:setVisible(shown: boolean)
	if self.root.Visible ~= shown then
		self.root.Visible = shown
	end
end

function Tag:destroy()
	self.gui:Destroy()
end

return waveNametag
