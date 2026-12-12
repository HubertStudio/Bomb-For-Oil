-- The western screens' palette, taken from the game's map: which base color the panels, cards and rows use,
-- the frame around them, and the text colors that go with it. Green, red and cream are shared by every palette.
--   wood     the original dark browns in gold frames
--   station  the TRAIN STATION sign: forest green in tan wood frames, lamp-yellow buttons
--   timber   the buildings' dark red-brown wood in lit tan brick frames, lamp-yellow buttons
--   indigo   the market awnings' blue-violet in gold frames
--
-- To switch palettes, change Palette.Current, then run `node tools/art/build.js` (it reads this file, so the
-- art is redrawn in the same palette), upload the images and rebuild the place. The images and the colors the
-- screen scripts set (Draw.Colors) follow it; the text colors written into the static screens (src/gui) stay
-- as they are, so recolor those in Studio.

local rgb = Color3.fromRGB

local Palette = {}

Palette.Current = "timber"

-- Text colors per palette: Title (headings), Body (sentences), Muted (small caps labels), Shade (screen dimming).
Palette.Themes = {
	wood = { Title = rgb(242, 222, 174), Body = rgb(226, 212, 188), Muted = rgb(170, 146, 112), Shade = rgb(8, 5, 3) },
	station = { Title = rgb(248, 232, 196), Body = rgb(222, 236, 222), Muted = rgb(146, 184, 158), Shade = rgb(3, 10, 6) },
	timber = { Title = rgb(250, 222, 176), Body = rgb(238, 214, 192), Muted = rgb(190, 142, 108), Shade = rgb(10, 4, 2) },
	indigo = { Title = rgb(246, 226, 178), Body = rgb(220, 218, 244), Muted = rgb(150, 146, 200), Shade = rgb(4, 3, 14) },
}

return Palette
