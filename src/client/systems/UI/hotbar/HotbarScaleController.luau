--!nonstrict

--[=[
	Satchel's hotbar at the HUD's scale, as the gameplay place has it (its
	GameHud's scaleHotbar; the user, 11-11: "fixed size, like the rest of the
	ui"): every tile, rim and all, HOTBAR_TILE design pixels tall -- the same
	share of every screen as the HUD's own groups, on the 1600 x 900 design
	both places are laid out on (PixelScale's DesignSize), and a touch bigger
	on a small screen, as the gameplay HUD draws everything there
	(SMALL_SCREEN_*). Left at Satchel's own 60 pixels, the bar is small on a
	big screen and big on a small one.

	Satchel draws in pixels and is not ours to change, so its screen-filling
	frame -- "Backpack": the bar, the inventory, the gamepad hints -- gets a
	UIScale, and is made that much smaller, to fill the screen once scaled.
	Satchel sizes that frame once, as it makes it, and never again.
]=]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer

-- Satchel's screen and its screen-filling frame, and how long to wait for
-- them before going without
local SATCHEL_GUI = "BackpackGui"
local SATCHEL_FRAME = "Backpack"
local WAIT = 30

-- The design layout the HUD is drawn to
local CANVAS = Vector2.new(1600, 900)
-- On a small screen (a phone on its side) drawn bigger, as the gameplay HUD
-- is (its UiBuild.boost): not at all at SMALL_SCREEN_HEIGHT pixels tall and
-- up, SMALL_SCREEN_BOOST times at SMALL_SCREEN_FULL and below
local SMALL_SCREEN_HEIGHT = 720
local SMALL_SCREEN_FULL = 360
local SMALL_SCREEN_BOOST = 1.4

-- How tall a hotbar tile stands, rim and all, in design pixels: the gameplay
-- HUD's HOTBAR_TILE, about 100 pixels at 1080p
local HOTBAR_TILE = 84
-- Satchel's slot, in its own pixels (its ICON_SIZE_PIXELS), and the dark rim
-- round each tile, outside it (HotbarSkinController's RIM_THICKNESS)
local SATCHEL_SLOT, SLOT_RIM = 60, 2
-- The UIScale that sizes it, on Satchel's frame (named as the gameplay's is)
local SCALE_NAME = "HudScale"

local HotbarScaleController = {}

-- How much bigger than the design everything is drawn on this screen
local function boost(): number
	local camera = Workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else CANVAS.Y
	if height >= SMALL_SCREEN_HEIGHT or height <= 0 then
		return 1
	end
	local t = (SMALL_SCREEN_HEIGHT - height) / (SMALL_SCREEN_HEIGHT - SMALL_SCREEN_FULL)
	return 1 + math.clamp(t, 0, 1) * (SMALL_SCREEN_BOOST - 1)
end

-- Satchel's `frame` kept at the HUD's scale on `gui`, its screen -- which
-- fills the whole screen, the top bar's strip too -- as that changes size
local function keepScaled(gui: ScreenGui, frame: GuiObject)
	local scale = frame:FindFirstChild(SCALE_NAME)
	if not (scale and scale:IsA("UIScale")) then
		scale = Instance.new("UIScale")
		scale.Name = SCALE_NAME
		scale.Parent = frame
	end
	local function fit()
		local extent = gui.AbsoluteSize
		if extent.X <= 0 or extent.Y <= 0 then
			return
		end
		-- A design pixel on this screen, as the HUD's groups are sized
		local design = boost() * math.min(extent.X / CANVAS.X, extent.Y / CANVAS.Y)
		local value = HOTBAR_TILE * design / (SATCHEL_SLOT + 2 * SLOT_RIM)
		if math.abs(scale.Scale - value) > 1e-4 then
			scale.Scale = value
			frame.Size = UDim2.fromScale(1 / value, 1 / value)
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
end

function HotbarScaleController:onInit() end

function HotbarScaleController:onStart()
	task.spawn(function()
		local playerGui = LocalPlayer:WaitForChild("PlayerGui")
		local gui = playerGui:WaitForChild(SATCHEL_GUI, WAIT)
		local frame = gui and gui:WaitForChild(SATCHEL_FRAME, WAIT)
		if not (gui and gui:IsA("ScreenGui") and frame and frame:IsA("GuiObject")) then
			warn(("[Hotbar] no %s (Satchel) in PlayerGui: the hotbar keeps Satchel's own size"):format(SATCHEL_GUI))
			return
		end
		keepScaled(gui, frame)
	end)
end

return HotbarScaleController
