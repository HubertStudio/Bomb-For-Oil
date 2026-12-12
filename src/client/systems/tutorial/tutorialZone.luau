--!nonstrict

--[=[
	A zone to walk into, shown in the world for the tutorial (TutorialConfig's
	Zone, TutorialController): the Calculator's, which opens the upgrade tree
	stood in, whatever is in hand (UpgradeTreeController; the user, 12-02:
	"you have to enter that zone, also put into the ui the fact that you have
	to enter the zone").

	Its box drawn in the path's gold, as the fences' blueprints are
	(tutorialBuildSpot): walls glowing up out of the ground and fading out
	towards the top, seen from either side, a light rising up them over and
	over; and its outline on the ground, breathing. Nothing in it is hit,
	found or aimed at.

	  tutorialZone.show(cframe, size)  the box at `cframe`, `size` big; drawn
	                                   again only when that changes
	  tutorialZone.hide()
]=]

local TweenService = game:GetService("TweenService")

-- The path's gold (TutorialController, tutorialBuildSpot)
local GOLD = Color3.fromRGB(255, 206, 92)

-- The walls: this see-through at the ground, gone by WALL_FADE of the way up;
-- this thin, and drawn at this many pixels a stud
local WALL_FOOT = 0.45
local WALL_FADE = 0.8
local WALL_THICK = 0.05
local PIXELS_PER_STUD = 16
-- The light rising up them: this much of a wall tall, this see-through at
-- its middle at the ground and gone by the top, a climb this long
local SCAN_SHARE = 0.14
local SCAN_TRANSPARENCY = 0.3
local SCAN_TIME = 1.6
-- The outline on the ground: bars this wide and this thin, this far over the
-- foot of the box, breathing between these see-throughs every PULSE seconds
local EDGE_WIDTH = 0.3
local EDGE_THICK = 0.08
local EDGE_LIFT = 0.06
local EDGE_FAINT, EDGE_STRONG = 0.45, 0
local PULSE = 0.9

-- Drawn again only past these: a box measured again to the same place
local SAME_PLACE = 0.05

local SCAN_INFO = TweenInfo.new(SCAN_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, -1)
local PULSE_INFO = TweenInfo.new(PULSE, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)

local tutorialZone = {}

-- What is drawn, its tweens, and the box it was drawn for
local folder: Folder? = nil
local tweens: { Tween } = {}
local shownCFrame: CFrame? = nil
local shownSize: Vector3? = nil

local function makePart(name: string, size: Vector3, cframe: CFrame): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = GOLD
	part.Material = Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

local function play(instance: Instance, info: TweenInfo, goal: { [string]: any })
	local tween = TweenService:Create(instance, info, goal)
	tween:Play()
	table.insert(tweens, tween)
end

-- One face of a wall: its glow fading upwards, and the light rising up it
local function drawFace(wall: Part, face: Enum.NormalId)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Glow"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = PIXELS_PER_STUD
	gui.LightInfluence = 0
	gui.AlwaysOnTop = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Active = false
	gui.Parent = wall

	local glow = Instance.new("Frame")
	glow.Name = "Glow"
	glow.Size = UDim2.fromScale(1, 1)
	glow.BackgroundColor3 = GOLD
	glow.BorderSizePixel = 0
	glow.ClipsDescendants = true
	glow.Parent = gui
	-- Strongest at the ground (the gradient's start turned to the bottom)
	local fade = Instance.new("UIGradient")
	fade.Rotation = -90
	fade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, WALL_FOOT),
		NumberSequenceKeypoint.new(WALL_FADE, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	fade.Parent = glow

	-- A band soft at both edges, up from under the ground to over the top,
	-- fading out as it goes
	local scan = Instance.new("Frame")
	scan.Name = "Scan"
	scan.Size = UDim2.fromScale(1, SCAN_SHARE)
	scan.Position = UDim2.fromScale(0, 1)
	scan.BackgroundColor3 = Color3.new(1, 1, 1)
	scan.BackgroundTransparency = SCAN_TRANSPARENCY
	scan.BorderSizePixel = 0
	scan.ZIndex = 2
	scan.Parent = glow
	local soft = Instance.new("UIGradient")
	soft.Rotation = 90
	soft.Color = ColorSequence.new(GOLD)
	soft.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	soft.Parent = scan
	play(scan, SCAN_INFO, { Position = UDim2.fromScale(0, -SCAN_SHARE), BackgroundTransparency = 1 })
end

-- The box drawn into a fresh folder
local function draw(cframe: CFrame, size: Vector3)
	local made = Instance.new("Folder")
	made.Name = "TutorialZone"

	local half = size / 2
	local foot = -half.Y

	-- The four walls, each a thin part lit on both its faces: the far ones are
	-- seen through the near ones
	local walls = {
		{ Vector3.new(0, 0, -half.Z), size.X, 0 },
		{ Vector3.new(0, 0, half.Z), size.X, 0 },
		{ Vector3.new(-half.X, 0, 0), size.Z, 90 },
		{ Vector3.new(half.X, 0, 0), size.Z, 90 },
	}
	for index, wall in walls do
		local at = cframe * CFrame.new(wall[1]) * CFrame.Angles(0, math.rad(wall[3]), 0)
		local part = makePart("Wall" .. index, Vector3.new(wall[2], size.Y, WALL_THICK), at)
		part.Transparency = 1
		drawFace(part, Enum.NormalId.Front)
		drawFace(part, Enum.NormalId.Back)
		part.Parent = made
	end

	-- The outline on the ground, its corners closed
	local y = foot + EDGE_THICK / 2 + EDGE_LIFT
	local edges = {
		{ Vector3.new(0, y, -half.Z), Vector3.new(size.X + EDGE_WIDTH, EDGE_THICK, EDGE_WIDTH) },
		{ Vector3.new(0, y, half.Z), Vector3.new(size.X + EDGE_WIDTH, EDGE_THICK, EDGE_WIDTH) },
		{ Vector3.new(-half.X, y, 0), Vector3.new(EDGE_WIDTH, EDGE_THICK, size.Z + EDGE_WIDTH) },
		{ Vector3.new(half.X, y, 0), Vector3.new(EDGE_WIDTH, EDGE_THICK, size.Z + EDGE_WIDTH) },
	}
	for index, edge in edges do
		local part = makePart("Edge" .. index, edge[2], cframe * CFrame.new(edge[1]))
		part.Transparency = EDGE_FAINT
		part.Parent = made
		play(part, PULSE_INFO, { Transparency = EDGE_STRONG })
	end

	made.Parent = workspace
	folder = made
end

function tutorialZone.hide()
	for _, tween in tweens do
		tween:Cancel()
	end
	table.clear(tweens)
	if folder then
		folder:Destroy()
		folder = nil
	end
	shownCFrame, shownSize = nil, nil
end

function tutorialZone.show(cframe: CFrame, size: Vector3)
	if
		folder
		and folder.Parent
		and shownCFrame
		and shownSize
		and (shownCFrame.Position - cframe.Position).Magnitude < SAME_PLACE
		and (shownSize - size).Magnitude < SAME_PLACE
		and shownCFrame.LookVector:Dot(cframe.LookVector) > 0.999
	then
		return
	end
	tutorialZone.hide()
	draw(cframe, size)
	shownCFrame, shownSize = cframe, size
end

return tutorialZone
