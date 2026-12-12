--!nonstrict

--[=[
	A compass on the screen, for when the guide's path along the ground is out
	of view (guidePath) -- the tutorial's own (the tutorial branch's
	tutorialCompass), drawn with the lobby's UI: a round badge in the HUD's look
	-- dark wood, a gold rim, the screens' gold chevron in it (g_chevron) --
	going round a ring about the middle of the screen, the chevron pointing the
	way the path goes from where the player stands: up for straight on, round
	to the side for a turn, down for behind them, the way a compass needle
	keeps to the north whichever way it is turned. The chevron nudges on the
	way it points, and it all fades in and out.

	Sized by the screen's height, so it is the same on every screen.

	  guideCompass.point(angle)   radians off straight on, clockwise: it turns
	                              there, fading in if it was away
	  guideCompass.hide()         fades it away
]=]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

-- Over the HUD (the menus it gives way to put the path away first)
local DISPLAY_ORDER = 5
-- How far out from the middle of the screen it goes round, as a share of the
-- screen's short side, and never nearer or further than this, in pixels
local RADIUS_SHARE = 0.2
local RADIUS_MIN = 80
local RADIUS_MAX = 150

-- The whole of it, as a share of the screen's height; then, as shares of
-- that: the badge, its rim, the chevron in it and how far on it nudges, and
-- how far down the shadow under the badge is
local SIZE = 0.075
local BADGE = 52 / 64
local RIM = 3 / 64
local CHEVRON = 30 / 64
local NUDGE = 3 / 64
local SHADOW_DROP = 3 / 64
-- The badge's dark wood and the shadow's ink, as see-through as these when it
-- is all the way in
local BADGE_COLOR = Color3.fromRGB(46, 30, 16)
local GOLD = Color3.fromRGB(246, 200, 100)
local INK = Color3.fromRGB(14, 8, 4)
local BADGE_TRANSPARENCY = 0.08
local SHADOW_TRANSPARENCY = 0.55
-- The chevron glyph points down as drawn: this much more turns it to point
-- straight on
local GLYPH_UP = 180

-- How fast it turns round and fades: the share of the way covered a second;
-- and how many times a second the chevron nudges on
local TURN_SPEED = 12
local FADE_SPEED = 8
local NUDGE_SPEED = 1.4

local guideCompass = {}

local gui: ScreenGui? = nil
local cluster: Frame
local shadow: Frame
local badge: Frame
local rim: UIStroke
local arrow: ImageLabel

-- Where it points, and is turning to; how far faded in, and is going
local angle = 0
local goalAngle = 0
local shown = 0
local goal = 0
local clock = 0
local connection: RBXScriptConnection? = nil

-- A round frame in the middle of the cluster, `size` across, `drop` down (shares of it)
local function disc(name: string, size: number, drop: number, color: Color3, z: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.5 + drop)
	frame.Size = UDim2.fromScale(size, size)
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.ZIndex = z
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = frame
	frame.Parent = cluster
	return frame
end

-- Made the first time it is shown
local function build()
	local screen = Instance.new("ScreenGui")
	screen.Name = "GuideCompass"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = true
	-- The whole screen, so its middle is the screen's own
	screen.ScreenInsets = Enum.ScreenInsets.None
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.DisplayOrder = DISPLAY_ORDER
	screen.Enabled = false

	cluster = Instance.new("Frame")
	cluster.Name = "Compass"
	cluster.BackgroundTransparency = 1
	cluster.AnchorPoint = Vector2.new(0.5, 0.5)
	cluster.Position = UDim2.fromScale(0.5, 0.5)
	cluster.Size = UDim2.fromScale(SIZE, SIZE)
	cluster.SizeConstraint = Enum.SizeConstraint.RelativeYY
	cluster.Parent = screen

	-- Under the badge, not turned with anything: a shadow keeps to the ground
	shadow = disc("Shadow", BADGE, SHADOW_DROP, INK, 1)
	badge = disc("Badge", BADGE, 0, BADGE_COLOR, 2)
	rim = Instance.new("UIStroke")
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Color = GOLD
	rim.Transparency = 1
	rim.Parent = badge

	arrow = Instance.new("ImageLabel")
	arrow.Name = "Chevron"
	arrow.BackgroundTransparency = 1
	arrow.AnchorPoint = Vector2.new(0.5, 0.5)
	arrow.Position = UDim2.fromScale(0.5, 0.5)
	arrow.Size = UDim2.fromScale(CHEVRON, CHEVRON)
	arrow.ScaleType = Enum.ScaleType.Fit
	arrow.ImageColor3 = GOLD
	arrow.ImageTransparency = 1
	arrow.ZIndex = 3
	local UI = ReplicatedStorage:FindFirstChild("UI")
	local Art = UI and UI:FindFirstChild("Art")
	if Art then
		pcall(require(Art).swap, arrow, "g_chevron")
	end
	arrow.Parent = cluster

	screen.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	gui = screen
end

local function step(dt: number)
	local screen = gui
	if not screen then
		return
	end

	shown += (goal - shown) * math.min(dt * FADE_SPEED, 1)
	if goal == 0 and shown < 0.01 then
		shown = 0
		screen.Enabled = false
		if connection then
			connection:Disconnect()
			connection = nil
		end
		return
	end

	-- The short way round to where it is going
	local turn = (goalAngle - angle + math.pi) % (2 * math.pi) - math.pi
	angle += turn * (1 - math.exp(-dt * TURN_SPEED))
	clock += dt

	-- Round the ring, the way it points
	local camera = workspace.CurrentCamera
	local viewport = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	local radius = math.clamp(math.min(viewport.X, viewport.Y) * RADIUS_SHARE, RADIUS_MIN, RADIUS_MAX)
	local way = Vector2.new(math.sin(angle), -math.cos(angle))
	cluster.Position = UDim2.new(0.5, way.X * radius, 0.5, way.Y * radius)

	-- The chevron turned to point it, nudging on that way and back
	local nudge = NUDGE * (0.5 + 0.5 * math.sin(clock * NUDGE_SPEED * math.pi * 2))
	arrow.Rotation = GLYPH_UP + math.deg(angle)
	arrow.Position = UDim2.fromScale(0.5 + way.X * nudge, 0.5 + way.Y * nudge)

	-- Faded in as far as it has come, each piece from its own see-through; the
	-- rim as thick as the badge is big
	local fade = 1 - shown
	badge.BackgroundTransparency = BADGE_TRANSPARENCY + (1 - BADGE_TRANSPARENCY) * fade
	shadow.BackgroundTransparency = SHADOW_TRANSPARENCY + (1 - SHADOW_TRANSPARENCY) * fade
	rim.Thickness = math.max(1, cluster.AbsoluteSize.X * RIM)
	rim.Transparency = fade
	arrow.ImageTransparency = fade
end

local function run()
	if not gui then
		build()
	end
	if gui then
		gui.Enabled = true
	end
	if not connection then
		connection = RunService.RenderStepped:Connect(step)
	end
end

function guideCompass.point(towards: number)
	-- Coming back from away: straight there, rather than swinging round
	if shown == 0 and goal == 0 then
		angle = towards
	end
	goalAngle = towards
	goal = 1
	run()
end

function guideCompass.hide()
	if goal == 0 then
		return
	end
	goal = 0
end

return guideCompass
