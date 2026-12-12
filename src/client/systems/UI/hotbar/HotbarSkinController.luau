--!nonstrict

--[=[
	The hotbar in the HUD's look: every slot of Satchel's bar and inventory
	(its BackpackGui) is a wooden tile with a dark rim, like the HUD's plates,
	and the one in hand is lit warmer under Satchel's gold ring.

	Satchel is not ours to change, so its colours come from the attributes it
	reads (set on its module in the place: wood, cream text, a gold ring round
	the tool in hand) and the rest is laid on from outside, as
	HotbarViewportController does for the items: a slot is the button holding
	an "Icon" image and a "ToolName" label.

	Only properties Satchel never writes after it has made a slot are touched
	-- the tile's colour, a gradient and a rim of our own -- so nothing here is
	undone by it, and nothing it does is undone here. Its ring is the UIStroke
	called "Border" it parents to the slot while the tool is in hand: that
	coming and going is how the tile knows to light up.
]=]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer

-- Satchel's screen, and how long to wait for it before going without
local SATCHEL_GUI = "BackpackGui"
local WAIT = 30

-- The tile: wood, lighter at the top, with a dark rim. Warmer in hand
local WOOD = Color3.fromRGB(84, 54, 32)
local WOOD_HELD = Color3.fromRGB(132, 84, 40)
local SHADE = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(140, 132, 126))
local RIM = Color3.fromRGB(20, 11, 6)
local RIM_THICKNESS = 2

local LIGHT = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local RIM_NAME = "SkinRim"
local SHADE_NAME = "SkinShade"

local HotbarSkinController = {}

-- Whether Satchel's ring is on the slot: its tool is the one in hand
local function isHeld(slot: GuiObject): boolean
	local border = slot:FindFirstChild("Border")
	return border ~= nil and border:IsA("UIStroke")
end

local function light(slot: GuiObject, instant: boolean?)
	local colour = if isHeld(slot) then WOOD_HELD else WOOD
	if instant then
		slot.BackgroundColor3 = colour
	else
		TweenService:Create(slot, LIGHT, { BackgroundColor3 = colour }):Play()
	end
end

-- A slot: the button with Satchel's Icon and ToolName in it
local function dress(slot: GuiObject)
	if slot:FindFirstChild(RIM_NAME) then
		return
	end

	local shade = Instance.new("UIGradient")
	shade.Name = SHADE_NAME
	shade.Color = SHADE
	shade.Rotation = 90
	shade.Parent = slot

	local rim = Instance.new("UIStroke")
	rim.Name = RIM_NAME
	rim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	rim.Color = RIM
	rim.Thickness = RIM_THICKNESS
	rim.Transparency = 0.15
	-- (kept as it is on phones: UIController thins every other outline there)
	rim:SetAttribute("PxThickness", RIM_THICKNESS)
	rim.Parent = slot

	light(slot, true)
	slot.ChildAdded:Connect(function(child)
		if child.Name == "Border" then
			light(slot)
		end
	end)
	slot.ChildRemoved:Connect(function(child)
		if child.Name == "Border" then
			light(slot)
		end
	end)
end

function HotbarSkinController:onInit() end

function HotbarSkinController:onStart()
	task.spawn(function()
		local playerGui = LocalPlayer:WaitForChild("PlayerGui")
		local gui = playerGui:WaitForChild(SATCHEL_GUI, WAIT)
		if not gui then
			warn(("[Hotbar] no %s (Satchel) in PlayerGui: the hotbar keeps its own look"):format(SATCHEL_GUI))
			return
		end

		local function consider(icon: Instance)
			if icon.Name == "Icon" and icon:IsA("ImageLabel") then
				local slot = icon.Parent
				if slot and slot:IsA("GuiButton") and slot:FindFirstChild("ToolName") then
					dress(slot)
				end
			end
		end
		for _, descendant in gui:GetDescendants() do
			consider(descendant)
		end
		gui.DescendantAdded:Connect(function(descendant)
			-- (a slot's Icon arrives before its ToolName: looked at once both are in)
			task.defer(consider, descendant)
		end)
	end)
end

return HotbarSkinController
