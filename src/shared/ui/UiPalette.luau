--!nonstrict

--[=[
	The colours of the western screens, the lobby's own (Lobby branch,
	src/ui/Palette.luau, "timber": the buildings' dark red-brown wood in lit
	tan frames, lamp-yellow buttons), so the game and the lobby read as one.

	  Title  headings: warm cream          Body   sentences on dark
	  Muted  small caps labels on dark     Shade  the dimming behind a popup

	The rest -- ink, white, gold, green, red -- are the same in every palette
	and live in UiDraw.Colors.
]=]

local rgb = Color3.fromRGB

local UiPalette = {}

UiPalette.Current = "timber"

UiPalette.Themes = {
	wood = { Title = rgb(242, 222, 174), Body = rgb(226, 212, 188), Muted = rgb(170, 146, 112), Shade = rgb(8, 5, 3) },
	station = { Title = rgb(248, 232, 196), Body = rgb(222, 236, 222), Muted = rgb(146, 184, 158), Shade = rgb(3, 10, 6) },
	timber = { Title = rgb(250, 222, 176), Body = rgb(238, 214, 192), Muted = rgb(190, 142, 108), Shade = rgb(10, 4, 2) },
	indigo = { Title = rgb(246, 226, 178), Body = rgb(220, 218, 244), Muted = rgb(150, 146, 200), Shade = rgb(4, 3, 14) },
}

return UiPalette
