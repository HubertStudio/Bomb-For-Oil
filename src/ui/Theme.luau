-- Animation speeds shared by every screen. (Colors live in Palette.luau and Draw.Colors; the look itself is in
-- the static screens in src/gui.)

local Theme = {}

Theme.Tween = {
	Fast = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Screen = TweenInfo.new(0.25, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
}

return Theme
