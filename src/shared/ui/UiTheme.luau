--!nonstrict

--[=[
	Animation speeds shared by every screen, the lobby's (src/ui/Theme.luau),
	plus the few the HUD adds.
]=]

local UiTheme = {}

UiTheme.Tween = {
	Fast = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Screen = TweenInfo.new(0.25, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
	-- A HUD part coming into view, and going
	Show = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	Hide = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
	-- A number or a colour changing
	Value = TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
}

return UiTheme
