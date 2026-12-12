--!nonstrict

--[=[
	The aiming dot: the Frame tagged "Dot", held in the exact middle of the
	screen, and hidden while a blaster is equipped -- the blaster has a
	crosshair of its own. Except in third person with the mouse on a button:
	the blaster's crosshair follows the mouse there, and gives way to the dot
	while it is over something to click (ThirdPersonAimController).

	In third person the mouse is free, and the dot is its pointer: it follows
	the mouse, in place of the mouse's own arrow (hidden by MouseController),
	and what is under it is what is looked at (PromptHighlightController). Not
	on a touch screen, which has no mouse: in first person the dot stays in the
	middle there, and in third person there is none (the user, 11-23).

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
local PromptHighlightController = shared("PromptHighlightController")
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

	local position
	if isThirdPerson() and UserInputService.MouseEnabled then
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
-- button, where the dot is the pointer again -- while a prompt is being held,
-- and while a bomb reloads -- the hold ring or the reload ring takes its place,
-- wherever the dot is. Shown in first person and third alike -- but for a
-- touch screen in third person, which has none at all (the user, 11-23: "we
-- dont need that"): there a finger is held on the thing itself
-- (PromptHighlightController.touchThird).
function DotController:_refreshVisible(dot: GuiObject)
	local blaster = RealismHelper:IsBlasterEquipped(LocalPlayer.Character)
	local visible = not PromptHighlightController.touchThird()
		and (not blaster or (isThirdPerson() and isPointerOverButton()))
		and not PromptHighlightController:IsInteracting()
		and not PromptHighlightController:IsReloading()
	if dot.Visible ~= visible then
		dot.Visible = visible
	end
end

function DotController:onStart()
	-- The HUD's own (GameHud): a small cream dot with an ink rim, so it reads
	-- on sky and sand alike, in a screen of its own that ignores the top bar
	local dot = shared("GameHud").get().Dot or UIController:GetUI("Dot")
	if not dot then
		warn("[Dot] no UI tagged Dot")
		return
	end

	dot.Size = UDim2.fromOffset(DOT_SIZE, DOT_SIZE)
	dot.BackgroundTransparency = 0
	dot.BorderSizePixel = 0

	local corner = dot:FindFirstChildOfClass("UICorner") or Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = dot

	self:_place(dot)
	self:_refreshVisible(dot)

	-- Every frame: the mouse moving it in third person, zooming in and out,
	-- the top bar changing size, equipping, putting away, a hold starting or
	-- ending, and the view being kicked about all change it. Once the camera
	-- is where it will be drawn from this frame -- after FpsCamera (1000) --
	-- so the dot never trails a kick by a frame.
	RunService:BindToRenderStep(DOT_BIND, DOT_PRIORITY, Profiler.wrap("UI.Dot", function()
		self:_place(dot)
		self:_refreshVisible(dot)
	end))
end

return DotController
