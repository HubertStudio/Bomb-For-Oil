--!nonstrict

--[=[
	The aiming dot: the Frame tagged "Dot" -- or, with none in the UI, one made
	here -- held in the exact middle of the screen, and hidden while a blaster
	is equipped: the blaster has a crosshair of its own. Except in third person
	with the mouse on a button: the blaster's crosshair follows the mouse there,
	and gives way to the dot while it is over something to click
	(ThirdPersonAimController). The gameplay place's, brought to the lobby.

	In third person the mouse is free, and the dot is its pointer: it follows
	the mouse, in place of the mouse's own arrow (hidden by MouseController).
	Not on a touch screen, which has no mouse: the dot stays in the middle there.

	(Lobby) The pointer in the menus too: while one is up the mouse is free
	(MouseController), even in first person, and the dot follows it there, the
	mouse's own arrow never showing. The gameplay place also hides it while a
	prompt is held or a bomb reloads, where rings of its own take its place; the
	lobby has no such rings, so the dot stays.

	"Exact" counts the top bar: unless its ScreenGui ignores the inset, a
	Frame at 50% sits half the top bar's height below the screen's true centre
	-- the point the first-person camera actually looks through. So it is
	pulled back up by that much, rather than the whole ScreenGui being changed
	under the other frames it may hold. The mouse is measured from the top of
	the whole screen, so it is pulled up by the inset as well.
]=]

local GuiService = game:GetService("GuiService")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local UIController = shared("UIController")
local RealismHelper = shared("RealismHelper")
local MouseController = shared("MouseController")
local isThirdPerson = shared("isThirdPerson")
local isPointerOverButton = shared("isPointerOverButton")
local stableAim = shared("stableAim")

local LocalPlayer = Players.LocalPlayer

-- Pixels across
local DOT_SIZE = 8

local DOT_BIND = "AimDot"
local DOT_PRIORITY = 1002

local DotController = {}

-- On the mouse in third person, else in the middle of the screen -- or, while
-- a placement's throw kicks the view about, on the steadied aim (stableAim)
function DotController:_place(dot: GuiObject)
	local gui = dot:FindFirstAncestorOfClass("ScreenGui")
	local inset = if gui and not gui.IgnoreGuiInset then GuiService:GetGuiInset() else Vector2.zero

	dot.AnchorPoint = Vector2.new(0.5, 0.5)

	local camera = workspace.CurrentCamera
	local steadied = camera and stableAim.screenPoint(camera)

	-- On the mouse wherever it is free: zoomed out, or a menu up
	local position
	if (isThirdPerson() or MouseController:IsFree()) and UserInputService.MouseEnabled then
		local mouse = UserInputService:GetMouseLocation()
		position = UDim2.fromOffset(math.floor(mouse.X) - inset.X, math.floor(mouse.Y) - inset.Y)
	elseif steadied then
		position = UDim2.fromOffset(steadied.X - inset.X, steadied.Y - inset.Y)
	else
		position = UDim2.new(0.5, -inset.X / 2, 0.5, -inset.Y / 2)
	end
	if dot.Position ~= position then
		dot.Position = position
	end
end

-- Hidden with a blaster out -- unless it is zoomed out with the mouse on a
-- button, or a menu is up, where the dot is the pointer again. Shown in first
-- person and third alike.
function DotController:_refreshVisible(dot: GuiObject)
	local blaster = RealismHelper:IsBlasterEquipped(LocalPlayer.Character)
	local visible = not blaster
		or MouseController:IsFree()
		or (isThirdPerson() and isPointerOverButton())
	if dot.Visible ~= visible then
		dot.Visible = visible
	end
end

-- The UI's own dot, or one made here in a screen of its own, over the rest
local function findOrMakeDot(): GuiObject
	local dot = UIController:GetUI("Dot")
	if dot then
		return dot
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "AimDot"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	-- Over every menu: it is their pointer too
	gui.DisplayOrder = 1000
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	local made = Instance.new("Frame")
	made.Name = "Dot"
	made.Parent = gui
	return made
end

function DotController:onInit() end

function DotController:onStart()
	local dot = findOrMakeDot()

	-- A small white dot
	dot.Size = UDim2.fromOffset(DOT_SIZE, DOT_SIZE)
	dot.BackgroundColor3 = Color3.new(1, 1, 1)
	dot.BackgroundTransparency = 0
	dot.BorderSizePixel = 0

	local corner = dot:FindFirstChildOfClass("UICorner") or Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = dot

	self:_place(dot)
	self:_refreshVisible(dot)

	-- Every frame: the mouse moving it in third person, zooming in and out,
	-- the top bar changing size, equipping, putting away, a menu opening and
	-- the view being kicked about all change it. Once the camera is where it
	-- will be drawn from this frame -- after FpsCamera (1000) -- so the dot
	-- never trails a kick by a frame.
	RunService:BindToRenderStep(DOT_BIND, DOT_PRIORITY, Profiler.wrap("UI.Dot", function()
		self:_place(dot)
		self:_refreshVisible(dot)
	end))
end

return DotController
