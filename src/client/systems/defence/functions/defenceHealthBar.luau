--!nonstrict

--[=[
	The health bar over a placed defence (PlacedDefenceController): the HUD's
	slim bar (UiBuild.bar, as the oil tank card's health), small and without
	numbers. Green, gold once worn, red once low, with a pale trail showing
	what a hit took. It fades in as the defence is hit and out a moment after
	the last hit (the user, 11-21: "this is shit! find something subtle and
	better looking" -- it was the oil tank's big "100/100" bar).

	The same size on the screen however far off the defence is -- a share of
	the screen, as the HUD is, a touch bigger on a small one -- and not drawn
	past MAX_DISTANCE.

	  local bar = defenceHealthBar.new(part)  over `part`, hidden
	  defenceHealthBar.new(part, options)     the oil tank's (tankHealthBar), with
	                                          options.above  studs straight up from
	                                                         its middle instead
	                                          options.size   its shape, design pixels
	                                          options.studs  how wide it is in the
	                                                         world: the same size there
	                                                         however far off, as its
	                                                         part is, not on the screen
	                                          options.onTop  drawn over everything:
	                                                         its own part never hides it
	  bar.set(ratio, instant?)                its fill, 0 to 1
	  bar.flash()                             shown now, gone LINGER after the last
	  bar.destroy()
]=]

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local UiBuild = shared("UiBuild")
local UiKit = shared("UiKit")
local UiPixelScale = shared("UiPixelScale")
local BAR = shared("GameHud").BarColors

-- Its size in design pixels (the HUD's 1600 x 900): a slim pill
local DESIGN = Vector2.new(66, 10)
-- Studs between the top of a defence and its bar
local CLEARANCE = 1.5
-- Not drawn further off than this, in studs
local MAX_DISTANCE = 100
-- Gold below this share of its hitpoints, red below this: as the oil tank
-- card's bar (GameHud)
local WORN, LOW = 0.6, 0.3
-- The pale trail a hit leaves behind the fill, as the oil tank card's
local TRAIL = Color3.fromRGB(255, 226, 190)
-- How long it stays up after the last hit landed: long enough to read, short
-- enough that a defence being chewed on stands out from the ones that are not
local LINGER = 2
local FADE_IN = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FADE_OUT = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

-- Every bar there is, and its size in design pixels: sized again when the
-- screen is
local live: { [BillboardGui]: Vector2 } = {}

-- Screen pixels a design pixel is drawn as, as a HUD cluster is (UiBuild)
local function pixelScale(): number
	local camera = Workspace.CurrentCamera
	local size = if camera then camera.ViewportSize else UiBuild.CANVAS
	local fit = math.min(size.X / UiBuild.CANVAS.X, size.Y / UiBuild.CANVAS.Y)
	return UiBuild.boost() * (if fit > 0 then fit else 1)
end

local function fit(billboard: BillboardGui, design: Vector2)
	local k = pixelScale()
	billboard.Size = UDim2.fromOffset(math.round(design.X * k), math.round(design.Y * k))
end

local watching = false
local function watchScreen()
	if watching then
		return
	end
	watching = true
	local function refit()
		for billboard, design in live do
			fit(billboard, design)
		end
	end
	local function hook()
		local camera = Workspace.CurrentCamera
		if camera then
			camera:GetPropertyChangedSignal("ViewportSize"):Connect(refit)
		end
		refit()
	end
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(hook)
	hook()
end

local defenceHealthBar = {}

function defenceHealthBar.new(
	part: BasePart,
	options: { above: number?, size: Vector2?, studs: number?, onTop: boolean? }?
)
	watchScreen()
	local above = options and options.above
	local design = options and options.size or DESIGN
	local studs = options and options.studs

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "HealthBar"
	-- Set rather than left to the parent: a BillboardGui adorns its parent
	-- only while it has no Adornee
	billboard.Adornee = part
	if above then
		-- Up the part rather than up the screen: a tall thing's bar stays over
		-- its top even looked up at from right under it
		billboard.StudsOffsetWorldSpace = Vector3.new(0, above, 0)
	else
		billboard.StudsOffset = Vector3.new(0, part.Size.Y / 2 + CLEARANCE, 0)
	end
	billboard.MaxDistance = MAX_DISTANCE
	billboard.AlwaysOnTop = options ~= nil and options.onTop == true
	-- The kit's colours, not the world's light on them
	billboard.LightInfluence = 0
	billboard.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	-- Hidden until something hits the defence: a bar over every defence all
	-- the time says nothing, one that comes up is the whole signal
	billboard.Enabled = false
	if studs then
		-- In studs (a billboard's scale is): the world's size, nearer bigger
		-- and further smaller, as its part; its outlines and round ends follow
		-- it (UiPixelScale)
		billboard.Size = UDim2.fromScale(studs, studs * design.Y / design.X)
	else
		fit(billboard, design)
		live[billboard] = design
	end

	-- Faded in and out as one
	local fade = Instance.new("CanvasGroup")
	fade.Name = "Fade"
	fade.BackgroundTransparency = 1
	fade.Size = UDim2.fromScale(1, 1)
	fade.GroupTransparency = 1
	fade.Parent = billboard

	local board = UiBuild.board(fade, "Board", design)
	local bar = UiBuild.bar(board, { x = 0, y = 0, w = design.X, h = design.Y }, {
		colors = BAR.Tank,
		trail = TRAIL,
		name = "Bar",
	})
	local setFill = UiKit.bindBar(bar)
	-- Its outlines and the track's round ends in proportion to its size
	UiPixelScale.watch(billboard)
	billboard.Parent = part

	local alive = true
	local tone = BAR.Tank
	local fading: Tween? = nil
	-- Bumped by every hit, so a hit while one is still up keeps it up rather
	-- than the first hit's wait putting it away under the second
	local shownFor = 0

	local function fadeTo(transparency: number, info: TweenInfo): Tween
		if fading then
			fading:Cancel()
		end
		fading = TweenService:Create(fade, info, { GroupTransparency = transparency })
		fading:Play()
		return fading
	end

	local self = {}

	function self.set(ratio: number, instant: boolean?)
		if not alive then
			return
		end
		setFill(ratio, instant)
		local colors = if ratio < LOW then BAR.Health elseif ratio < WORN then BAR.Gold else BAR.Tank
		if colors ~= tone then
			tone = colors
			UiBuild.setBarColors(bar, colors)
		end
	end

	function self.flash()
		if not alive then
			return
		end
		billboard.Enabled = true
		fadeTo(0, FADE_IN)

		shownFor += 1
		local hit = shownFor
		task.delay(LINGER, function()
			if not alive or hit ~= shownFor then
				return
			end
			fadeTo(1, FADE_OUT).Completed:Connect(function(state)
				if state == Enum.PlaybackState.Completed and alive and hit == shownFor then
					billboard.Enabled = false
				end
			end)
		end)
	end

	function self.destroy()
		alive = false
		live[billboard] = nil
		if fading then
			fading:Cancel()
		end
		billboard:Destroy()
	end

	return self
end

return defenceHealthBar
