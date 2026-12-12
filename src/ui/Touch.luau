-- How the screens lay out on a touch screen -- a phone or a tablet -- as the gameplay place's HUD does (its touch
-- layout, the user's phone mock 11-14): the thumbs at the bottom corners -- Roblox's thumbstick on the left, its jump
-- button on the right -- and Roblox's top bar along the top, so what would sit in those corners goes up under it.
--   Touch.only()      a touch screen, unless it has both a keyboard and a mouse (a touch laptop: a computer)
--   Touch.barFoot()   how far down from the top of the screen the top bar reaches, in pixels (TopbarInset)
--   Touch.watch(fn)   fn() now, and again whenever either may have changed (a tablet's keyboard put on or taken
--                     off, the top bar laid out again)

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Touch = {}

-- The top bar's height when Roblox reports no room under it (hidden): its own
local TOP_BAR_H = 58

function Touch.only(): boolean
	return UserInputService.TouchEnabled and not (UserInputService.KeyboardEnabled and UserInputService.MouseEnabled)
end

function Touch.barFoot(): number
	local inset = GuiService.TopbarInset
	if inset.Max.Y - inset.Min.Y < 1 then
		return TOP_BAR_H
	end
	return inset.Max.Y
end

function Touch.watch(fn: () -> ())
	for _, property in { "TouchEnabled", "KeyboardEnabled", "MouseEnabled" } do
		UserInputService:GetPropertyChangedSignal(property):Connect(fn)
	end
	GuiService:GetPropertyChangedSignal("TopbarInset"):Connect(fn)
	fn()
end

return Touch
