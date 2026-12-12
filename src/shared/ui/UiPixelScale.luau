--!nonstrict

--[=[
	The screens are laid out entirely in scale, so they stretch with any
	screen. A few Roblox properties are always in pixels, though, and would
	stay the same size on every screen: TextSize, UIStroke.Thickness, a
	9-slice image's SliceScale, and ScrollBarThickness. UiPixelScale keeps
	those in proportion too. (The lobby's src/ui/PixelScale.luau, the same
	rules, so a group built for the lobby scales the same here.)

	Each scaled group (a HUD cluster, a window, a message) carries a
	DesignSize attribute: its size in the 1600 x 900 design layout. Inside it,
	every element that has one of these properties keeps its design value in
	an attribute:

	  PxTextSize -> TextSize        PxThickness -> Thickness
	  PxSliceScale -> SliceScale    PxScrollBar -> ScrollBarThickness

	UiPixelScale sets each property to its design value times the group's
	current size over its design size, and does it again whenever the group
	resizes. Elements added later are scaled as they arrive, and so are whole
	groups added later to a watched ScreenGui (each message, each row).

	  UiPixelScale.watch(screenGui)    keep everything in this ScreenGui in proportion
	  UiPixelScale.watchGroup(frame)   one group, wherever it is
	  UiPixelScale.refresh(instance)   scale one element again (its design value changed)
]=]

local UiPixelScale = {}

local PROPERTIES = {
	PxTextSize = "TextSize",
	PxThickness = "Thickness",
	PxSliceScale = "SliceScale",
	PxScrollBar = "ScrollBarThickness",
}

-- Below this a stroke disappears on most screens; text strokes stay legible
local MIN_THICKNESS = 1

local factors: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any
local watched: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- The scaled group an instance sits in, if any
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
	local object = instance :: any
	for attribute, property in PROPERTIES do
		local value = instance:GetAttribute(attribute)
		if type(value) == "number" then
			if property == "ScrollBarThickness" then
				object[property] = math.max(1, math.round(value * factor))
			elseif property == "Thickness" then
				-- A stroke switched off by design (0.01) stays off
				local scaled = value * factor
				object[property] = if value < 0.1 then scaled else math.max(MIN_THICKNESS, scaled)
			else
				object[property] = value * factor
			end
		end
	end
end

function UiPixelScale.refresh(instance: Instance)
	local group = groupOf(instance)
	local factor = group and factors[group]
	if factor then
		apply(instance, factor)
	end
end

function UiPixelScale.watchGroup(group: GuiObject)
	if watched[group] then
		return
	end
	watched[group] = true
	local function update()
		local design = group:GetAttribute("DesignSize")
		if typeof(design) ~= "Vector2" or design.X <= 0 then
			return
		end
		local factor = group.AbsoluteSize.X / design.X
		if factor <= 0 then
			return -- not laid out yet
		end
		factors[group] = factor
		apply(group, factor)
		for _, d in group:GetDescendants() do
			-- A group inside this one scales by its own size
			if groupOf(d) == group then
				apply(d, factor)
			end
		end
	end
	group:GetPropertyChangedSignal("AbsoluteSize"):Connect(update)
	group.DescendantAdded:Connect(function(d)
		local factor = factors[group]
		if factor and groupOf(d) == group then
			apply(d, factor)
		end
	end)
	update()
end

function UiPixelScale.watch(screenGui: Instance)
	for _, d in screenGui:GetDescendants() do
		if d:IsA("GuiObject") and d:GetAttribute("DesignSize") ~= nil then
			UiPixelScale.watchGroup(d)
		end
	end
	screenGui.DescendantAdded:Connect(function(d)
		if d:IsA("GuiObject") and d:GetAttribute("DesignSize") ~= nil then
			UiPixelScale.watchGroup(d)
		end
	end)
end

return UiPixelScale
