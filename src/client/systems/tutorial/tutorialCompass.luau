--!nonstrict

--[=[
	A compass on the screen, for when the tutorial's path along the ground is
	out of view (TutorialController): a round badge in the HUD's look -- dark
	wood, a gold rim, the HUD's gold chevron in it -- going round a ring about
	the middle of the screen, the chevron pointing the way the path goes from
	where the player stands: up for straight on, round to the side for a turn,
	down for behind them, the way a compass needle keeps to the north
	whichever way it is turned. The chevron nudges on the way it points, and
	it all fades in and out. Real time, as the rest of the interface, in slow
	motion too.

	Drawn crisp at any turn: the lobby's own chevron glyph (g_chevron, the
	train board's trend arrow) turned as an image, round a round frame -- not
	bars in a CanvasGroup, which draws to a texture and blurs and steps as it
	turns. Laid out in design pixels like the rest of the HUD, so it scales
	with the screen.

	  tutorialCompass.point(angle)   radians off straight on, clockwise: it
	                                 turns there, fading in if it was away
	  tutorialCompass.hide()         fades it away
]=]

local RunService = game:GetService("RunService")

local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")

local C = UiDraw.Colors

-- Over the HUD, under the panel and the slow motion's dark (as the gesture)
local DISPLAY_ORDER = 8
-- How far out from the middle of the screen it goes round, as a share of the
-- screen's short side, and never nearer or further than this, in pixels
local RADIUS_SHARE = 0.2
local RADIUS_MIN = 80
local RADIUS_MAX = 150

-- In design pixels: the whole of it; the badge, its rim; the chevron in it,
-- and how far on it nudges; the shadow under the badge, and how far down
local DESIGN = Vector2.new(64, 64)
local BADGE = 52
local RIM = 3
local CHEVRON = 30
local NUDGE = 3
local SHADOW_DROP = 3
-- The badge's dark wood and the shadow's ink, as see-through as these when it
-- is all the way in
local BADGE_COLOR = Color3.fromRGB(46, 30, 16)
local BADGE_TRANSPARENCY = 0.08
local SHADOW_TRANSPARENCY = 0.55
-- The chevron glyph points down as drawn (TrainBoard turns it 180 for up):
-- this much more turns it to point straight on
local GLYPH_UP = 180

-- How fast it turns round and fades: the share of the way covered a second;
-- and how many times a second the chevron nudges on
local TURN_SPEED = 12
local FADE_SPEED = 8
local NUDGE_SPEED = 1.4

local tutorialCompass = {}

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

-- A round frame in the middle of the badge's box, `size` across, `drop` down
local function disc(name: string, size: number, drop: number, color: Color3): Frame
	local frame = UiBuild.box(
		cluster,
		{ x = DESIGN.X / 2, y = DESIGN.Y / 2 + drop, w = size, h = size, ax = 0.5, ay = 0.5 },
		name
	)
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = 1
	UiBuild.corner(frame)
	return frame
end

-- Made the first time it is shown
local function build()
	local screen = UiBuild.screen("TutorialCompass", DISPLAY_ORDER, true)
	-- The whole screen, so its middle is the screen's own
	screen.ScreenInsets = Enum.ScreenInsets.None
	screen.Enabled = false
	cluster = UiBuild.cluster(screen, "Compass", DESIGN, Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5))

	-- Under the badge, not turned with anything: a shadow keeps to the ground
	shadow = disc("Shadow", BADGE, SHADOW_DROP, C.Ink)
	shadow.ZIndex = 1
	badge = disc("Badge", BADGE, 0, BADGE_COLOR)
	badge.ZIndex = 2
	rim = UiBuild.stroke(badge, RIM, C.Gold, 1)

	arrow = UiBuild.glyph(
		cluster,
		{ x = DESIGN.X / 2, y = DESIGN.Y / 2, w = CHEVRON, h = CHEVRON, ax = 0.5, ay = 0.5 },
		"g_chevron",
		C.Gold
	)
	arrow.Name = "Chevron"
	arrow.ZIndex = 3
	arrow.ImageTransparency = 1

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
	arrow.Position = UDim2.fromScale(0.5 + way.X * nudge / DESIGN.X, 0.5 + way.Y * nudge / DESIGN.Y)

	-- Faded in as far as it has come, each piece from its own see-through
	local fade = 1 - shown
	badge.BackgroundTransparency = BADGE_TRANSPARENCY + (1 - BADGE_TRANSPARENCY) * fade
	shadow.BackgroundTransparency = SHADOW_TRANSPARENCY + (1 - SHADOW_TRANSPARENCY) * fade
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

function tutorialCompass.point(towards: number)
	-- Coming back from away: straight there, rather than swinging round
	if shown == 0 and goal == 0 then
		angle = towards
	end
	goalAngle = towards
	goal = 1
	run()
end

function tutorialCompass.hide()
	if goal == 0 then
		return
	end
	goal = 0
end

return tutorialCompass
