--!nonstrict

--[=[
	Satchel's hotbar standing in a column at the right edge of the screen, its
	slots one under another from top to bottom, slot 1 at the top (the user,
	11-23: "the hotbar inventory arrange it in vertical layout from top to
	bottom (keep the same size) for both pc and mobile"): the bottom centre is
	the HUD's play bar's now. The same slots, at the same size
	(HotbarScaleController's), in the same order.

	Satchel is not ours to change, and lays its bar out itself: the bar's frame
	once, as it makes it -- a row at the bottom centre -- and each slot again
	whenever the tools change (its Readjust: along the row, centred). So here
	the frame is made a column (again, should anything size it otherwise), and
	the slots are stacked down it every time Satchel places one, or shows or
	hides one -- centred as Satchel centres them, the column's middle at the
	screen's. A slot being dragged is left where the mouse has it: Satchel puts
	it back where it was as it's dropped, and the stack goes on from there.

	A tool's tooltip comes up beside its slot, on the left, rather than over
	it, where it would cover the slot above.
]=]

local Players = game:GetService("Players")

local LocalPlayer = Players.LocalPlayer

-- Satchel's screen, its screen-filling frame and the bar in it, and how long
-- to wait for them before going without
local SATCHEL_GUI = "BackpackGui"
local SATCHEL_FRAME = "Backpack"
local SATCHEL_BAR = "Hotbar"
local WAIT = 30

-- Satchel's slot and the gap round each, in its own pixels (its
-- ICON_SIZE_PIXELS and ICON_BUFFER_PIXELS), scaled with the rest of it
-- (HotbarScaleController)
local SLOT, GAP = 60, 5
-- The column in from the screen's right edge, and a tooltip out from its
-- slot, in the same pixels
local EDGE = 12
local TOOLTIP_GAP = 8

-- Satchel's slots draw this thick a border while one is dragged
local DRAG_BORDER = 2

local HotbarLayoutController = {}

-- The bar's slots, in order: Satchel's buttons named by their number
local function slotsOf(bar: Instance): { GuiObject }
	local slots = {}
	for _, child in bar:GetChildren() do
		if child:IsA("GuiObject") and tonumber(child.Name) then
			table.insert(slots, child)
		end
	end
	table.sort(slots, function(a, b)
		return tonumber(a.Name) < tonumber(b.Name)
	end)
	return slots
end

local function set(object: Instance, property: string, value: any)
	if (object :: any)[property] ~= value then
		(object :: any)[property] = value
	end
end

local function arrange(bar: GuiObject)
	local slots = slotsOf(bar)
	-- The column, as tall as every slot one under another, at the right edge,
	-- its middle at the screen's
	local width = GAP + SLOT + GAP
	local height = GAP + #slots * (SLOT + GAP)
	set(bar, "AnchorPoint", Vector2.zero)
	set(bar, "Size", UDim2.fromOffset(width, height))
	set(bar, "Position", UDim2.new(1, -width - EDGE, 0.5, -height / 2))

	-- The slots showing (those with a tool), stacked from the top down, centred
	local shown = {}
	for _, slot in slots do
		if slot.Visible then
			table.insert(shown, slot)
		end
	end
	local step = SLOT + GAP
	local top = (height - (#shown * step - GAP)) / 2
	for index, slot in shown do
		if slot.BorderSizePixel ~= DRAG_BORDER then
			set(slot, "Position", UDim2.fromOffset(GAP, top + (index - 1) * step))
		end
	end

	-- Each tooltip on the slot's left, its middle level with the slot's
	for _, slot in slots do
		local tip = slot:FindFirstChild("ToolTip")
		if tip and tip:IsA("GuiObject") then
			set(tip, "AnchorPoint", Vector2.new(1, 0.5))
			set(tip, "Position", UDim2.new(0, -TOOLTIP_GAP, 0.5, 0))
		end
	end
end

-- Arranged now, and again whenever Satchel moves the bar or a slot, shows or
-- hides one, or places a tooltip
local function keepArranged(bar: GuiObject)
	local arranging = false
	local function again()
		if arranging then
			return
		end
		arranging = true
		arrange(bar)
		arranging = false
	end
	-- A slot (the bar's child named by its number) or a slot's tooltip: whether it is one, watched if so (the
	-- items' viewports put many more parts in the slots, none of which matter here)
	local function watch(object: Instance): boolean
		if not object:IsA("GuiObject") then
			return false
		end
		if object.Parent == bar and tonumber(object.Name) then
			object:GetPropertyChangedSignal("Position"):Connect(again)
			object:GetPropertyChangedSignal("Visible"):Connect(again)
			return true
		elseif object.Name == "ToolTip" and object.Parent and object.Parent.Parent == bar then
			object:GetPropertyChangedSignal("Position"):Connect(again)
			object:GetPropertyChangedSignal("AnchorPoint"):Connect(again)
			return true
		end
		return false
	end
	for _, object in bar:GetDescendants() do
		watch(object)
	end
	bar.DescendantAdded:Connect(function(object)
		if watch(object) then
			again()
		end
	end)
	bar:GetPropertyChangedSignal("Size"):Connect(again)
	bar:GetPropertyChangedSignal("Position"):Connect(again)
	again()
end

function HotbarLayoutController:onInit() end

function HotbarLayoutController:onStart()
	task.spawn(function()
		local playerGui = LocalPlayer:WaitForChild("PlayerGui")
		local gui = playerGui:WaitForChild(SATCHEL_GUI, WAIT)
		local frame = gui and gui:WaitForChild(SATCHEL_FRAME, WAIT)
		local bar = frame and frame:WaitForChild(SATCHEL_BAR, WAIT)
		if not (bar and bar:IsA("GuiObject")) then
			warn(("[Hotbar] no %s (Satchel) hotbar in PlayerGui: it stays as Satchel lays it out"):format(SATCHEL_GUI))
			return
		end
		keepArranged(bar)
	end)
end

return HotbarLayoutController
