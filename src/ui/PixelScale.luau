-- The screens (src/gui) are laid out entirely in scale, so they stretch with any screen. A few Roblox properties
-- are always in pixels, though, and would stay the same size on every screen: TextSize, UIStroke.Thickness,
-- a 9-slice image's SliceScale, and ScrollBarThickness. PixelScale keeps those in proportion too.
--
-- Each scaled group (a window, a HUD cluster) carries a DesignSize attribute: its size in the 1600 x 900 design
-- layout. Inside it, every element that has one of these properties keeps its design value in an attribute:
--   PxTextSize -> TextSize      PxThickness -> Thickness      PxSliceScale -> SliceScale
--   PxScrollBar -> ScrollBarThickness
-- PixelScale sets each property to its design value times the group's current size over its design size, and
-- does it again whenever the group resizes. Elements added later (rows cloned from a template) are scaled as
-- they arrive. Give anything new you add in Studio a Px attribute and it scales the same way.
--
--   PixelScale.watch(screenGui)    keep everything in this ScreenGui in proportion
--   PixelScale.refresh(instance)   scale one element again (after changing its design value)

local PixelScale = {}

local PROPERTIES = {
	PxTextSize = "TextSize",
	PxThickness = "Thickness",
	PxSliceScale = "SliceScale",
	PxScrollBar = "ScrollBarThickness",
}

local factors: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any

-- The scaled group an instance sits in, if any.
local function groupOf(instance: Instance): Instance?
	local node: Instance? = instance
	while node do
		if node:GetAttribute("DesignSize") ~= nil then
			return node
		end
		node = node.Parent
	end
	return nil
end

local function apply(instance: Instance, factor: number)
	for attribute, property in PROPERTIES do
		local value = instance:GetAttribute(attribute)
		if type(value) == "number" then
			if property == "ScrollBarThickness" then
				(instance :: any)[property] = math.max(1, math.round(value * factor))
			else
				(instance :: any)[property] = value * factor
			end
		end
	end
end

function PixelScale.refresh(instance: Instance)
	local group = groupOf(instance)
	local factor = group and factors[group]
	if factor then
		apply(instance, factor)
	end
end

local function watchGroup(group: GuiObject)
	local design = group:GetAttribute("DesignSize") :: Vector2
	local function update()
		local factor = group.AbsoluteSize.X / design.X
		if factor <= 0 then
			return -- not laid out yet
		end
		factors[group] = factor
		for _, d in group:GetDescendants() do
			apply(d, factor)
		end
	end
	group:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
	group.DescendantAdded:Connect(function(d)
		local factor = factors[group]
		if factor then
			apply(d, factor)
		end
	end)
	update()
end

function PixelScale.watch(screenGui: Instance)
	for _, d in screenGui:GetDescendants() do
		if d:IsA("GuiObject") and d:GetAttribute("DesignSize") ~= nil then
			watchGroup(d)
		end
	end
end

return PixelScale
