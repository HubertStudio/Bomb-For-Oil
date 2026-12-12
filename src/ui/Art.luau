-- The uploaded UI images (listed in Assets.luau, built by tools/art and uploaded by tools/upload-assets.luau).
-- The screens in src/gui already use them; this swaps one image for another at runtime.
--
--   Art.swap(label, name)   show a different image (of the same kind) in an existing ImageLabel or ImageButton
--
-- Every image in the screens has an "Art" attribute holding its name, so tools can find its source file. The
-- game's own uploaded icons (Icons.luau, the ic_ names) swap in the same way.

local Assets = require(script.Parent.Assets)
local Icons = require(script.Parent.Icons)
local PixelScale = require(script.Parent.PixelScale)

local Art = {}

-- What game code does after every swap (Art.onSwap): drawing its own way what an image is swapped to
local swapHooks: { (label: ImageLabel | ImageButton, name: string) -> () } = {}

function Art.swap(label: ImageLabel | ImageButton, name: string)
	local info = Assets[name] or Icons[name]
	assert(info, "No UI image named " .. name .. " (see Assets.luau and Icons.luau)")
	label.Image = info.Id
	if info.Slice then
		label.SliceCenter = info.Slice
		label:SetAttribute("PxSliceScale", info.SliceScale)
		label.SliceScale = info.SliceScale
		PixelScale.refresh(label)
	end
	label:SetAttribute("Art", name)
	for _, hook in swapHooks do
		task.spawn(hook, label, name)
	end
end

-- fn(label, name) after every swap from now on: a game drawing some images its own way (the lobby draws tickets
-- where the screens' banknotes would be, TicketsController)
function Art.onSwap(fn: (label: ImageLabel | ImageButton, name: string) -> ())
	table.insert(swapHooks, fn)
end

return Art
