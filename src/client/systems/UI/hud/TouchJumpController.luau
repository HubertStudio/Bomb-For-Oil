--!nonstrict

--[=[
	Roblox's jump button on a touch screen, in the HUD's wood (the user's phone
	mock, 11-14): the round wooden disc of the touch buttons (UiTouchButton),
	and on it a pale arrow pointing up, a stripe under its shaft. Pressed, it
	sinks a little and springs back.

	Drawn on Roblox's own button (PlayerGui.TouchGui.TouchControlFrame.
	JumpButton, its own art put out), as a child of it: so it stands where
	Roblox puts it, as big, and shows when Roblox shows it -- and every touch
	still lands on Roblox's button, which does the jumping. A button made again
	(the touch controls rebuilt for a new screen size) is drawn on again.
]=]

local Players = game:GetService("Players")

local UiTouchButton = shared("UiTouchButton")
local UIController = shared("UIController")

local LocalPlayer = Players.LocalPlayer

-- The arrow, as shares of the disc's width: the head's width (a right angle at
-- the point, so half as tall), the shaft's width and height, then a gap and a
-- stripe as wide as the shaft; the whole of it in the middle of the disc
local HEAD_W = 0.36
local SHAFT_W, SHAFT_H = 0.13, 0.08
local STRIPE_GAP, STRIPE_H = 0.025, 0.03
-- How far the shaft starts into the head, so no seam shows between them
local OVERLAP = 0.004

-- The drawing's name on the button (UiTouchButton.skin's holder)
local SKIN = "HudSkin"

local TouchJumpController = {}

-- A pale frame of the arrow: centred across at `x`, its top at `y`, all as
-- shares of what holds it
local function part(parent: Instance, name: string, x: number, y: number, w: number, h: number, z: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = UDim2.fromScale(x, y)
	frame.Size = UDim2.fromScale(w, h)
	frame.BackgroundColor3 = UiTouchButton.PALE
	frame.BorderSizePixel = 0
	frame.ZIndex = z
	frame.Parent = parent
	return frame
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

	local holder, scale = UiTouchButton.skin(button)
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

	-- Sinks for a touch that starts on it, as Roblox's own button reads one,
	-- until that touch ends wherever it has got to
	UiTouchButton.pressable(button, scale)
end

function TouchJumpController:onStart()
	task.spawn(function()
		-- The touch buttons' screen (a bomb's THROW) hidden with the HUD's:
		-- under the upgrade tree, behind the respawn screen
		UIController:Register("TouchActions", UiTouchButton.box())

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
