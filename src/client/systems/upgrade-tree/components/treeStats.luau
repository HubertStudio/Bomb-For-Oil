--!nonstrict

--[=[
	The upgrade tree's stats, down the left of its screen: every stat the tree
	upgrades and its value now, bought or not -- Speed 22 before any Speed perk
	(the user, 11-11: "on the left side ... my upgrade tree stats (even if i
	dont have them unlocked) ... pretty subtle and good looking").

	A soft panel (the kit's plate, partly see-through) with YOUR STATS over a
	thin gold rule, and a row a stat: its family's medallion in small, its
	name, its value as the perks' info cards write it (treeSkin.family) -- in
	gold once a tier of it is bought. In the HUD's kit (UiBuild), at the HUD's
	scale, sliding in from the left with the tree. Not on a phone-sized touch
	screen, where it would cover the tree (as GameHud's oil tank card).

	The values are what the server publishes on the Player, as attributes
	(UpgradeTreeService; MiningService the bomb tier and reload; BarrelService
	the barrel's size and wait), the config's Init until it has. Every perk in
	the tree is the player's own.

	A stat whose perks a pass of this player's takes out of their tree has no
	row either, the panel as much shorter (passHiddenPerks): Barrel Reload,
	with the No Barrel Fill pass.

	  treeStats.attach(service)   once the tree is dressed; returns the panel
]=]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local UiPixelScale = shared("UiPixelScale")
local treeSkin = shared("treeSkin")
local passHiddenPerks = shared("passHiddenPerks")

local LocalPlayer = Players.LocalPlayer
local C = UiDraw.Colors

-- The stats, top to bottom: the player's body, the guns, the bombs, the oil,
-- the boosts. Each with the attribute it is published as on the Player (one
-- with none would be read off the tree's own bought perks).
local STATS = {
	{ family = "Health", attribute = "Health" },
	{ family = "Armour", attribute = "Armour" },
	{ family = "Speed", attribute = "Speed" },
	{ family = "Jump", attribute = "Jump" },
	{ family = "GunTier", attribute = "GunTier" },
	{ family = "BulletPower", attribute = "BulletPower" },
	{ family = "BombPower", attribute = "BombTier" },
	{ family = "BombReload", attribute = "BombReload" },
	{ family = "BarrelSize", attribute = "BarrelSize" },
	{ family = "BarrelReload", attribute = "BarrelReload" },
	{ family = "ClassBoost", attribute = "ClassBoost" },
	{ family = "TothemBoost", attribute = "TothemBoost" },
}

-- The panel, in design pixels (UiBuild's 1600 x 900): its width and padding
local W, PAD = 232, 18
-- YOUR STATS, and the rule under it
local HEADER_Y, HEADER_H, HEADER_SIZE = 14, 20, 14
local RULE_Y, RULE_H = 42, 1.5
-- A row a stat, from ROWS_Y; and under the last
local ROWS_Y, ROW_H, BOTTOM = 50, 30, 14
-- In a row: the medallion's centre, its ring, wood face and picture; the name;
-- the value, against the right
local MEDALLION_X = PAD + 11
local RING, FACE, ICON = 22, 16, 12
local NAME_X, NAME_SIZE = 48, 14
local VALUE_W, VALUE_SIZE = 90, 16

-- Its left edge, as a share of the screen's width, and how see-through it is
local LEFT = 0.0125
local SEE_THROUGH = 0.3
-- Off the screen's left while the tree is shut
local HIDDEN = UDim2.new(-0.3, 0, 0.5, 0)
-- A touch screen this short is phone-sized: no panel
local SMALL_TOUCH = 520

-- In and out with the tree's header and hint (treeSkin's SHOW and HIDE)
local SHOW = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local HIDE = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

local function gradient(frame: GuiObject, colors: ColorSequence)
	local shade = Instance.new("UIGradient")
	shade.Color = colors
	shade.Rotation = 90
	shade.Parent = frame
end

local function disc(parent: Instance, name: string, x: number, y: number, size: number, color: Color3, z: number): Frame
	local frame = UiBuild.box(parent, { x = x, y = y, w = size, h = size, ax = 0.5, ay = 0.5 }, name)
	frame.BackgroundTransparency = 0
	frame.BackgroundColor3 = color
	frame.ZIndex = z
	UiBuild.corner(frame)
	return frame
end

local function phoneSized(): boolean
	local camera = workspace.CurrentCamera
	return UserInputService.TouchEnabled
		and not UserInputService.KeyboardEnabled
		and camera ~= nil
		and camera.ViewportSize.Y < SMALL_TOUCH
end

local treeStats = {}

function treeStats.attach(service): Frame?
	local gui = treeSkin.screen()
	if not gui then
		warn("[Tree] no tree screen to show the stats on")
		return nil
	end
	local look = treeSkin.Look

	-- The buttons the package drew the perks as: a bought one is marked Owned
	-- (markPerkOwned)
	local nodes: { [string]: GuiObject } = {}
	for perkId in service.getPerks() do
		local element = service.returnElement(perkId)
		if element and element._instance then
			nodes[perkId] = element._instance
		end
	end

	local rows = {}
	for _, stat in STATS do
		local family = treeSkin.family(stat.family)
		if family and family.config and family.config.Capacity then
			table.insert(rows, { stat = stat, family = family })
		end
	end
	if #rows == 0 then
		warn("[Tree] no stats to show")
		return nil
	end

	-- Its height, for so many rows
	local function heightFor(count: number): number
		return ROWS_Y + count * ROW_H + BOTTOM
	end

	local h = heightFor(#rows)
	local panel = UiBuild.cluster(gui, "Stats", Vector2.new(W, h), Vector2.new(0, 0.5), HIDDEN)
	-- Over the perks and their backdrop (the tree's screen layers siblings)
	panel.ZIndex = 10

	local plate = UiBuild.slice(panel, { x = 0, y = 0, w = W, h = h }, "plate")
	plate.ImageTransparency = SEE_THROUGH
	plate.ZIndex = 1
	local headerRect = { x = PAD, y = HEADER_Y, w = W - PAD * 2, h = HEADER_H }
	local header = UiBuild.text(panel, headerRect, {
		text = "YOUR STATS",
		size = HEADER_SIZE,
		color = C.Muted,
		align = "left",
		outline = 1.5,
		name = "Header",
		z = 2,
	})
	local ruleRect = { x = PAD, y = RULE_Y, w = W - PAD * 2, h = RULE_H }
	local rule = UiBuild.box(panel, ruleRect, "Rule")
	rule.BackgroundTransparency = 0.55
	rule.BackgroundColor3 = C.Gold
	rule.ZIndex = 2

	-- A row's parts in a frame of their own, put in its place by layout
	for _, row in rows do
		local family = row.family
		local middle = ROW_H / 2
		local frame = UiBuild.box(panel, { x = 0, y = 0, w = W, h = ROW_H }, "Row")
		frame.ZIndex = 2
		row.frame = frame

		local ring = disc(frame, "Ring", MEDALLION_X, middle, RING, family.color, 2)
		gradient(ring, look.RingShade)
		UiBuild.stroke(ring, 1.5, C.Ink)
		local face = disc(frame, "Face", MEDALLION_X, middle, FACE, Color3.new(1, 1, 1), 3)
		gradient(face, look.FaceWood)
		UiBuild.stroke(face, 1, look.FaceLine)
		local icon = UiBuild.image(frame, { x = MEDALLION_X, y = middle, w = ICON, h = ICON, ax = 0.5, ay = 0.5 }, family.art)
		icon.ImageColor3 = family.tint
		icon.Rotation = family.rotation
		icon.ZIndex = 4

		UiBuild.text(frame, { x = NAME_X, y = 0, w = W - NAME_X - PAD, h = ROW_H }, {
			text = family.name,
			size = NAME_SIZE,
			color = C.Body,
			align = "left",
			outline = 1.2,
			name = "Name",
			z = 4,
		})
		row.value = UiBuild.text(frame, { x = W - PAD - VALUE_W, y = 0, w = VALUE_W, h = ROW_H }, {
			text = "",
			size = VALUE_SIZE,
			color = C.Title,
			align = "right",
			outline = 1.5,
			name = "Value",
			z = 4,
		})
	end

	-- The rows this player's tree has, one under another, and the panel as
	-- tall as they are: none for a stat a pass of theirs takes out of it
	-- (passHiddenPerks). Everything in the panel is laid out in shares of its
	-- height, so all of it is placed again with it.
	local function layout()
		local shown = {}
		for _, row in rows do
			local hidden = passHiddenPerks.isHidden(row.stat.family)
			row.frame.Visible = not hidden
			if not hidden then
				table.insert(shown, row)
			end
		end
		local height = heightFor(#shown)
		UiBuild.resizeCluster(panel, Vector2.new(W, height))
		UiBuild.place(plate, panel, { x = 0, y = 0, w = W, h = height })
		UiBuild.place(header, panel, headerRect)
		UiBuild.place(rule, panel, ruleRect)
		for i, row in shown do
			UiBuild.place(row.frame, panel, { x = 0, y = ROWS_Y + (i - 1) * ROW_H, w = W, h = ROW_H })
		end
	end
	layout()
	passHiddenPerks.watch(layout)

	-- Its text and outlines kept in proportion, whether or not the tree's
	-- screen is watched already (dressScreen watches it with TreeChrome)
	UiPixelScale.watchGroup(panel)

	-- The highest tier of a family this player has bought here
	local function boughtLevel(config): number
		local level = 0
		for perkId, tier in config.Dictionary or {} do
			local node = nodes[perkId]
			if node and node:GetAttribute("Owned") == true and tier > level then
				level = tier
			end
		end
		return level
	end

	-- A stat's value now, and the tier it is at (0 for none bought)
	local function valueOf(row): (number, number)
		local stat, config = row.stat, row.family.config
		if not stat.attribute then
			local level = boughtLevel(config)
			local tier = config.Capacity[level]
			return if tier then tier.amount else config.Init, level
		end
		local holder = if stat.onWorkspace then workspace else LocalPlayer
		local published = holder:GetAttribute(stat.attribute)
		local amount = if type(published) == "number" then published else config.Init
		-- The tier whose amount it is, as AlertsController reads levels
		local level = 0
		for tier, capacity in config.Capacity do
			if capacity.amount == amount and tier > level then
				level = tier
			end
		end
		return amount, level
	end

	local function refresh()
		for _, row in rows do
			local amount, level = valueOf(row)
			UiDraw.setText(row.value, if type(amount) == "number" then row.family.value(amount) else "-")
			UiDraw.setColor(row.value, if level > 0 then C.Gold else C.Title)
		end
	end

	for _, row in rows do
		local stat = row.stat
		if stat.attribute then
			local holder = if stat.onWorkspace then workspace else LocalPlayer
			holder:GetAttributeChangedSignal(stat.attribute):Connect(refresh)
		else
			for perkId in row.family.config.Dictionary or {} do
				local node = nodes[perkId]
				if node then
					node:GetAttributeChangedSignal("Owned"):Connect(refresh)
				end
			end
		end
	end
	refresh()

	local shown = UDim2.fromScale(LEFT, 0.5)
	service.visibilityChanged:Connect(function(visible: boolean)
		if visible then
			panel.Visible = not phoneSized()
			refresh()
		end
		TweenService:Create(panel, if visible then SHOW else HIDE, {
			Position = if visible then shown else HIDDEN,
		}):Play()
	end)

	return panel
end

return treeStats
