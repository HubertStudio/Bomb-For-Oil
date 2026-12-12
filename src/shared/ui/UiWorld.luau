--!nonstrict

--[=[
	The lobby's look for the UI out in the world: the signs and bars the game
	clones from its templates (ReplicatedStorage.Assets) and fills in by name.
	Each is restyled in place right after it is cloned -- fonts, colours,
	outlines -- and keeps every name and layout the code fills in, so nothing
	else changes. (A placed defence's health bar is drawn whole instead:
	defenceHealthBar.)

	  UiWorld.dressSign(display)                   a tycoon button's price sign:
	                                                Holder.Frame.Title + Cost
	  UiWorld.dressFloat(label, color?)            a number floating up off something
]=]

local UiDraw = require(script.Parent.UiDraw)

local UiWorld = {}

local C = UiDraw.Colors
local F = UiDraw.Fonts

local function inkOutline(label: Instance, thickness: number?)
	local stroke = label:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = C.Ink
		stroke.LineJoinMode = Enum.LineJoinMode.Round
		if thickness then
			stroke.Thickness = thickness
		end
	end
	return stroke
end

function UiWorld.dressSign(display: Instance)
	local holder = display:FindFirstChild("Holder")
	local frame = holder and holder:FindFirstChild("Frame")
	local title = frame and frame:FindFirstChild("Title")
	local cost = frame and frame:FindFirstChild("Cost")

	if title and title:IsA("TextLabel") then
		title.FontFace = F.Title
		title.TextColor3 = C.Title
		inkOutline(title)
	end
	if cost and cost:IsA("TextLabel") then
		cost.FontFace = F.Label
		-- Solid green, the lobby's colour for in-game money: no shine across it
		local gradient = cost:FindFirstChildOfClass("UIGradient")
		if gradient then
			gradient:Destroy()
		end
		cost.TextColor3 = C.Green
		inkOutline(cost)
	end
end

function UiWorld.dressFloat(label: TextLabel, color: Color3?)
	label.FontFace = F.Label
	if color then
		label.TextColor3 = color
	end
	inkOutline(label)
end

return UiWorld
