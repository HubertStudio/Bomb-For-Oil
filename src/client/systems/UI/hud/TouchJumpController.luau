--!nonstrict

--[=[
	Roblox's jump button on a touch screen, in the HUD's wood, as the gameplay
	place draws it (its TouchJumpController and UiTouchButton, the user's phone
	mock, 11-14): a round dark wooden disc with the floor a little through it,
	a pale ring just inside its edge, and on it a pale arrow pointing up, a
	stripe under its shaft. Pressed, it sinks a little and springs back.

	Drawn on Roblox's own button (PlayerGui.TouchGui.TouchControlFrame.
	JumpButton, its own art put out), as a child of it: so it stands where
	Roblox puts it, as big, and shows when Roblox shows it -- and every touch
	still lands on Roblox's button, which does the jumping. A button made again
	(the touch controls rebuilt for a new screen size) is drawn on again.
]=]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer

-- The colours, from the mock: the disc's dark wood, the floor a little
-- through it, and the pale wood of the ring and of the arrow
local DISC = Color3.fromRGB(78, 44, 26)
local DISC_TRANSPARENCY = 0.2
local PALE = Color3.fromRGB(222, 148, 108)

-- The ring, as shares of the disc's width: its inside edge, and how thick it
-- is out from there
local RING_INSIDE, RING_THICKNESS = 0.875, 0.039

-- Pressed: drawn this much of its size, quickly; let go, back with a bounce
local PRESSED = 0.9
local PRESS = TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local RELEASE = TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

-- The arrow, as shares of the disc's width: the head's width (a right angle at
-- the point, so half as tall), the shaft's width and height, then a gap and a
-- stripe as wide as the shaft; the whole of it in the middle of the disc
local HEAD_W = 0.36
local SHAFT_W, SHAFT_H = 0.13, 0.08
local STRIPE_GAP, STRIPE_H = 0.025, 0.03
-- How far the shaft starts into the head, so no seam shows between them
local OVERLAP = 0.004

-- The drawing's name on the button
local SKIN = "HudSkin"

local TouchJumpController = {}

local function round(frame: GuiObject)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = frame
end

-- A pale frame of the arrow: centred across at `x`, its top at `y`, all as
-- shares of what holds it
local function part(parent: Instance, name: string, x: number, y: number, w: number, h: number, z: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = UDim2.fromScale(x, y)
	frame.Size = UDim2.fromScale(w, h)
	frame.BackgroundColor3 = PALE
	frame.BorderSizePixel = 0
	frame.ZIndex = z
	frame.Parent = parent
	return frame
end

-- The disc and its ring on `button`, filling it: the holder to draw on, and
-- the holder's UIScale (the press)
local function disc(button: GuiObject): (Frame, UIScale)
	-- (each part over the one before, whichever way its screen stacks them)
	local z = button.ZIndex
	local holder = Instance.new("Frame")
	holder.Name = SKIN
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromScale(0.5, 0.5)
	holder.Size = UDim2.fromScale(1, 1)
	holder.BackgroundTransparency = 1
	holder.ZIndex = z + 1
	holder.Parent = button
	local scale = Instance.new("UIScale")
	scale.Parent = holder

	local wood = Instance.new("Frame")
	wood.Name = "Disc"
	wood.Size = UDim2.fromScale(1, 1)
	wood.BackgroundColor3 = DISC
	wood.BackgroundTransparency = DISC_TRANSPARENCY
	wood.BorderSizePixel = 0
	wood.ZIndex = z + 1
	wood.Parent = holder
	round(wood)

	-- The ring: a stroke round a circle as wide as its inside, as thick as its
	-- share of the disc in pixels
	local ring = Instance.new("Frame")
	ring.Name = "Ring"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(RING_INSIDE, RING_INSIDE)
	ring.BackgroundTransparency = 1
	ring.ZIndex = z + 2
	ring.Parent = holder
	round(ring)
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = PALE
	stroke.Parent = ring
	local function thicken()
		stroke.Thickness = RING_THICKNESS * holder.AbsoluteSize.X
	end
	holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(thicken)
	thicken()

	return holder, scale
end

-- Sinks for a touch that starts on `button`, as Roblox's own button reads one,
-- until that touch ends wherever it has got to
local function pressable(button: GuiObject, scale: UIScale)
	local held: InputObject? = nil
	local function sink(down: boolean)
		TweenService:Create(scale, if down then PRESS else RELEASE, { Scale = if down then PRESSED else 1 }):Play()
	end
	button.InputBegan:Connect(function(input: InputObject)
		if held or input.UserInputState ~= Enum.UserInputState.Begin then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.Touch and input.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end
		held = input
		sink(true)
	end)
	local function release(input: InputObject)
		if input == held then
			held = nil
			sink(false)
		end
	end
	button.InputEnded:Connect(release)
	local ended = UserInputService.InputEnded:Connect(release)
	button.Destroying:Connect(function()
		ended:Disconnect()
	end)
end

local function skin(button: ImageButton)
	if button:FindFirstChild(SKIN) then
		return
	end
	-- Roblox's own art out, for good; the button stays, and does the jumping
	button.ImageTransparency = 1
	button:GetPropertyChangedSignal("ImageTransparency"):Connect(function()
		if button.ImageTransparency ~= 1 then
			button.ImageTransparency = 1
		end
	end)

	local holder, scale = disc(button)
	local z = holder.ZIndex + 1

	-- The arrow, from the point down. The head: the top half of a square
	-- turned onto its corner, the rest cut off by the box it stands in.
	local height = HEAD_W / 2 + SHAFT_H + STRIPE_GAP + STRIPE_H
	local top = 0.5 - height / 2
	local head = part(holder, "Head", 0.5, top, HEAD_W, HEAD_W / 2, z)
	head.BackgroundTransparency = 1
	head.ClipsDescendants = true
	local side = HEAD_W / math.sqrt(2)
	local point = part(head, "Point", 0.5, 1, side / HEAD_W, side / (HEAD_W / 2), z + 1)
	point.AnchorPoint = Vector2.new(0.5, 0.5)
	point.Rotation = 45
	local soft = Instance.new("UICorner")
	soft.CornerRadius = UDim.new(0.1, 0)
	soft.Parent = point
	local shaftTop = top + HEAD_W / 2
	part(holder, "Shaft", 0.5, shaftTop - OVERLAP, SHAFT_W, SHAFT_H + OVERLAP, z)
	part(holder, "Stripe", 0.5, shaftTop + SHAFT_H + STRIPE_GAP, SHAFT_W, STRIPE_H, z)

	pressable(button, scale)
end

function TouchJumpController:onStart()
	task.spawn(function()
		local playerGui = LocalPlayer:WaitForChild("PlayerGui")
		-- Roblox's touch controls, made once touch is in use; the jump button in
		-- them once there is a character to jump
		local function watch(gui: Instance)
			if gui.Name ~= "TouchGui" then
				return
			end
			local function check(item: Instance)
				if item.Name == "JumpButton" and item:IsA("ImageButton") then
					skin(item)
				end
			end
			for _, item in gui:GetDescendants() do
				check(item)
			end
			gui.DescendantAdded:Connect(check)
		end
		for _, child in playerGui:GetChildren() do
			watch(child)
		end
		playerGui.ChildAdded:Connect(watch)
	end)
end

return TouchJumpController
