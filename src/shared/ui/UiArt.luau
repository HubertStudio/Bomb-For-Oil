--!nonstrict

--[=[
	The lobby's art at runtime (UiAssets), and the gameplay's own icons
	(UiIcons, the ic_ names): swaps the image of an existing ImageLabel or
	ImageButton for another of the same kind -- a 9-slice frame keeps its
	slice centre and scale -- and stamps the Art attribute every image in the
	screens carries, so tools can find its source.

	  UiArt.swap(label, name)
	  UiArt.id(name)            the image id alone
]=]

local UiAssets = require(script.Parent.UiAssets)
local UiIcons = require(script.Parent.UiIcons)
local UiPixelScale = require(script.Parent.UiPixelScale)

local UiArt = {}

local function infoOf(name: string)
	local info = UiAssets[name] or UiIcons[name]
	assert(info, "No UI image named " .. tostring(name) .. " (see UiAssets and UiIcons)")
	return info
end

function UiArt.id(name: string): string
	return infoOf(name).Id
end

function UiArt.swap(label: ImageLabel | ImageButton, name: string)
	local info = infoOf(name)
	if label:GetAttribute("Art") == name then
		return
	end
	label.Image = info.Id
	if info.Slice then
		label.ScaleType = Enum.ScaleType.Slice
		label.SliceCenter = info.Slice
		local designScale = label:GetAttribute("PxSliceScale")
		-- Keeps a frame's own border size if it set one, else the art's
		if type(designScale) ~= "number" then
			label:SetAttribute("PxSliceScale", info.SliceScale)
		end
		UiPixelScale.refresh(label)
	end
	label:SetAttribute("Art", name)
end

return UiArt
