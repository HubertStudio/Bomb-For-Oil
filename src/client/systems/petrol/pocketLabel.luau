--!nonstrict
--!native

--[=[
	A petrol pocket's units, painted on its ball (the user, 11-17: "it should
	be like pasted on the mesh, folowing its fluctuations"): a texture of the
	oil's drop and the units, in Luckiest Guy (pocketLabelGlyphs: the user's
	pick of six painted on a ball side by side), gold with a thin dark paint
	edge on the oil's black -- mapped onto the front of the ball by UVs the
	ball's mesh carries (PocketLiquidController's buildBall), so the waves
	that push the ball's surface about carry the writing with them.

	The mapping: straight on from the ball's front (its -Z), the label's
	rectangle HALF_W by HALF_H either side of its middle on a ball of radius 1,
	the texture across it -- its left on the ball's +X, as seen from the front,
	and its top up. Outside the rectangle, and on the back, the ball takes the
	texture's black edge. Turned to face the eye (PocketLiquidController), the
	ball reads flat on.

	  pocketLabel.SIZE              the texture's size, pixels
	  pocketLabel.uv(point)         a point of the ball of radius 1, its UV
	  pocketLabel.blank             the UV of the black edge
	  pocketLabel.isFront(a, b, c)  whether a triangle of the ball is on its front
	  pocketLabel.amountOf(units)   the units as the label counts them, whole
	  pocketLabel.textOf(units)     the units as the label writes them
	  pocketLabel.prepare()         true once ready to draw; else one more
	                                piece made ready, and false -- to spread
	                                the making ready over frames
	  pocketLabel.render(units, b)  the label for `units` into buffer `b`
	                                (SIZE.X * SIZE.Y * 4 bytes, RGBA); what
	                                it wrote
	  pocketLabel.render(units, b, true)
	                                the same on nothing: the writing alone,
	                                see-through round it (the oil tank's, on
	                                its glass: tankOilLabel)
	  pocketLabel.newBuffer()       a buffer that size
]=]

local UiDraw = shared("UiDraw")
local glyphFont = shared("pocketLabelGlyphs")

local pocketLabel = {}

local TEX_W, TEX_H = 512, 192
pocketLabel.SIZE = Vector2.new(TEX_W, TEX_H)

-- The label's rectangle on a ball of radius 1, half its width and height:
-- wide enough to be read, held off the ball's rim where a flat-on mapping
-- stretches
local HALF_W = 0.78
local HALF_H = HALF_W * TEX_H / TEX_W

-- The oil's black, the texture's ground: as near the ball's own colour
-- (PocketLiquidController's LIQUID_COLOR) as can be
local GROUND = { 14, 13, 12 }
-- The writing: gold, lighter at the top of the digits and deeper at their
-- foot, as the HUD's oil bar runs -- bright, for the mine's dark -- over a
-- thin dark brown edge, as paint has
local TOP = { 255, 228, 150 }
local BOTTOM = { 244, 172, 64 }
local EDGE = { 60, 32, 8 }
-- Between the drop and the units, pixels
local DROP_GAP = 18

-- One texel in from the edge: where the clamped edge of the mapping lands
local EDGE_U, EDGE_V = 1 / TEX_W, 1 / TEX_H
pocketLabel.blank = Vector2.new(EDGE_U, EDGE_V)

--[=[
	The UV of `point`, a point of the ball of radius 1 at rest: straight on
	from the front, the label's rectangle across the texture, held to its edge
	outside it. Seen from the front (the ball's -Z to the eye), the eye's right
	is the ball's -X, so the texture's left is the ball's +X; its top is up, a
	texture's rows running downwards.
]=]
function pocketLabel.uv(point: Vector3): Vector2
	local u = 0.5 - point.X / (2 * HALF_W)
	local v = 0.5 - point.Y / (2 * HALF_H)
	return Vector2.new(math.clamp(u, EDGE_U, 1 - EDGE_U), math.clamp(v, EDGE_V, 1 - EDGE_V))
end

-- Whether the triangle of the ball through `a`, `b`, `c` (at rest) is on its
-- front, the side the label is mapped onto
function pocketLabel.isFront(a: Vector3, b: Vector3, c: Vector3): boolean
	return a.Z + b.Z + c.Z <= 0
end

-- ---------------------------------------------------------------------------- the glyphs

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local b64Value = {}
for i = 1, 64 do
	b64Value[string.byte(B64, i)] = i - 1
end

-- `data`'s bytes, from base64
local function fromBase64(data: string): buffer
	local n = #data
	local pad = 0
	if string.byte(data, n) == 61 then
		pad += 1
	end
	if string.byte(data, n - 1) == 61 then
		pad += 1
	end
	local out = buffer.create(n // 4 * 3 - pad)
	local o = 0
	for i = 1, n, 4 do
		local a = b64Value[string.byte(data, i)] or 0
		local b = b64Value[string.byte(data, i + 1)] or 0
		local c = b64Value[string.byte(data, i + 2)] or 0
		local d = b64Value[string.byte(data, i + 3)] or 0
		local triple = a * 262144 + b * 4096 + c * 64 + d
		if o < buffer.len(out) then
			buffer.writeu8(out, o, triple // 65536)
		end
		if o + 1 < buffer.len(out) then
			buffer.writeu8(out, o + 1, triple // 256 % 256)
		end
		if o + 2 < buffer.len(out) then
			buffer.writeu8(out, o + 2, triple % 256)
		end
		o += 3
	end
	return out
end

-- Numbers 0..255 as the bytes of a buffer
local function bytesOf(values: { number }): buffer
	local out = buffer.create(#values)
	for i, value in values do
		buffer.writeu8(out, i - 1, value)
	end
	return out
end

--[=[
	One layer of a glyph -- its gold or its paint edge -- from its coded
	coverage (pocketLabelGlyphs; the glyph `w` texels wide), made ready to lay
	down fast: the texels it covers fully, as runs along its rows (`solid`,
	three bytes a run: its row, its first column, its length), and those it
	covers in part, one by one (`soft`, three bytes a texel: its row, its
	column, its coverage 0..255). A label is mostly the solid insides of its
	letters, copied whole a run at a time; only the soft rims blend.
]=]
local function layerOf(data: string, w: number)
	local codes = fromBase64(data)
	local solid, soft = {}, {}
	local solidN, softN = 0, 0
	local x, y = 0, 0
	-- Where the run open along this row began; nil, none is
	local runFrom = nil

	local function endRun()
		if runFrom then
			solid[solidN + 1], solid[solidN + 2], solid[solidN + 3] = y, runFrom, x - runFrom
			solidN += 3
			runFrom = nil
		end
	end

	for i = 0, buffer.len(codes) - 1 do
		local code = buffer.readu8(codes, i)
		local level = code // 16
		local left = code % 16 + 1
		-- A code's texels can run on past the end of a row: row by row
		while left > 0 do
			local n = math.min(left, w - x)
			if level == 15 then
				runFrom = runFrom or x
			else
				endRun()
				if level > 0 then
					for k = 0, n - 1 do
						soft[softN + 1], soft[softN + 2], soft[softN + 3] = y, x + k, level * 17
						softN += 3
					end
				end
			end
			x += n
			left -= n
			if x == w then
				endRun()
				x, y = 0, y + 1
			end
		end
	end
	return { solid = bytesOf(solid), soft = bytesOf(soft) }
end

-- An opaque pixel of `r`, `g`, `b`: the texture's four bytes of it, read as one
local function opaque(r: number, g: number, b: number): number
	return r + g * 256 + b * 65536 + 255 * 16777216
end

-- `count` bytes of `b` from `offset` (a whole number of pixels) laid with the
-- opaque pixel `pixel`: one written, then all written so far copied on after
-- itself, doubling -- a handful of copies, not a write a pixel
local function fillPixels(b: buffer, offset: number, count: number, pixel: number)
	buffer.writeu32(b, offset, pixel)
	local filled = 4
	while filled < count do
		local n = math.min(filled, count - filled)
		buffer.copy(b, offset + filled, b, offset, n)
		filled += n
	end
end

-- [key] = { x, advance, gold, edge: its two layers (layerOf) }: made ready a
-- glyph at a time (pocketLabel.prepare), with the colours below last
local glyphs = {}
-- The glyphs' keys, in the order they are made ready, and how many are
local glyphKeys = {}
for key in glyphFont.glyphs do
	table.insert(glyphKeys, key)
end
local unpacked = 0
local ready = false
-- The gold on each row of the line box, [row + 1] -- lighter at the top of the
-- digits, deeper at their foot -- for the soft texels to blend
local goldR, goldG, goldB = {}, {}, {}
-- Solid colour the runs are copied from, as wide as the widest glyph: a strip
-- of the edge's brown, and one of the gold for each row of the line box
local edgeStrip, goldStrips, stripBytes = nil, nil, 0

-- The texture's ground, laid ready once, to copy under every label
local ground = nil

local function groundOf(): buffer
	if not ground then
		ground = buffer.create(TEX_W * TEX_H * 4)
		fillPixels(ground, 0, buffer.len(ground), opaque(GROUND[1], GROUND[2], GROUND[3]))
	end
	return ground
end

-- The see-through ground of a clear label, laid ready once: nothing -- in the
-- paint edge's brown, so the writing's rims fade out through that colour as
-- the texture is drawn, not through black
local clearGround = nil

local function clearGroundOf(): buffer
	if not clearGround then
		clearGround = buffer.create(TEX_W * TEX_H * 4)
		fillPixels(clearGround, 0, buffer.len(clearGround), EDGE[1] + EDGE[2] * 256 + EDGE[3] * 65536)
	end
	return clearGround
end

--[=[
	The label made ready to draw a piece at a time -- a glyph's two layers, or
	the colours and the ground last -- so that work is spread over frames
	(PocketLiquidController), not all of it on the frame of the first label:
	true once it is all ready; else one more piece done, and false.
]=]
function pocketLabel.prepare(): boolean
	if ready then
		return true
	end
	if unpacked < #glyphKeys then
		unpacked += 1
		local key = glyphKeys[unpacked]
		local glyph = glyphFont.glyphs[key]
		glyphs[key] = {
			x = glyph.x,
			advance = glyph.advance,
			gold = layerOf(glyph.data, glyph.w),
			edge = layerOf(glyph.edge, glyph.w),
		}
		return false
	end

	local widest = 0
	for _, glyph in glyphFont.glyphs do
		widest = math.max(widest, glyph.w)
	end
	stripBytes = widest * 4
	edgeStrip = buffer.create(stripBytes)
	fillPixels(edgeStrip, 0, stripBytes, opaque(EDGE[1], EDGE[2], EDGE[3]))
	local digitTop = glyphFont.baseline - glyphFont.digitHeight
	goldStrips = buffer.create(glyphFont.lineHeight * stripBytes)
	for y = 0, glyphFont.lineHeight - 1 do
		local t = math.clamp((y - digitTop) / glyphFont.digitHeight, 0, 1)
		local r = TOP[1] + (BOTTOM[1] - TOP[1]) * t
		local g = TOP[2] + (BOTTOM[2] - TOP[2]) * t
		local b = TOP[3] + (BOTTOM[3] - TOP[3]) * t
		goldR[y + 1], goldG[y + 1], goldB[y + 1] = r, g, b
		fillPixels(goldStrips, y * stripBytes, stripBytes, opaque(math.round(r), math.round(g), math.round(b)))
	end
	groundOf()
	ready = true
	return false
end

function pocketLabel.newBuffer(): buffer
	return buffer.create(TEX_W * TEX_H * 4)
end

--[=[
	A glyph's `layer` (layerOf) laid onto `out`, the glyph's line box's left
	at `left` and its top at `top`, in the gold (`gold`) or the edge's brown:
	its solid runs copied whole from the strips, its soft texels blended over
	whatever is there -- on a `clear` label, over how see-through it is there
	too. A label never reaches past the texture; it is held to it all the same.
]=]
local function lay(out: buffer, layer, left: number, top: number, gold: boolean, clear: boolean)
	local solid, soft = layer.solid, layer.soft
	local strips = if gold then goldStrips else edgeStrip
	for i = 0, buffer.len(solid) - 3, 3 do
		local y = buffer.readu8(solid, i)
		local ty = top + y
		local from = left + buffer.readu8(solid, i + 1)
		local to = math.min(from + buffer.readu8(solid, i + 2), TEX_W)
		from = math.max(from, 0)
		if from < to and ty >= 0 and ty < TEX_H then
			local strip = if gold then y * stripBytes else 0
			buffer.copy(out, (ty * TEX_W + from) * 4, strips, strip, (to - from) * 4)
		end
	end

	local r, g, b = EDGE[1], EDGE[2], EDGE[3]
	for i = 0, buffer.len(soft) - 3, 3 do
		local y = buffer.readu8(soft, i)
		local ty = top + y
		local tx = left + buffer.readu8(soft, i + 1)
		if tx >= 0 and tx < TEX_W and ty >= 0 and ty < TEX_H then
			if gold then
				r, g, b = goldR[y + 1], goldG[y + 1], goldB[y + 1]
			end
			local k = buffer.readu8(soft, i + 2) / 255
			local o = (ty * TEX_W + tx) * 4
			local was1, was2, was3 = buffer.readu8(out, o), buffer.readu8(out, o + 1), buffer.readu8(out, o + 2)
			if clear then
				-- Laid over what is there as far as that shows: a rim on
				-- nothing takes its own colour, as see-through as it is thin
				local wasA = buffer.readu8(out, o + 3) / 255
				local kept = wasA * (1 - k)
				local a = k + kept
				buffer.writeu8(out, o, math.round((r * k + was1 * kept) / a))
				buffer.writeu8(out, o + 1, math.round((g * k + was2 * kept) / a))
				buffer.writeu8(out, o + 2, math.round((b * k + was3 * kept) / a))
				buffer.writeu8(out, o + 3, math.round(a * 255))
			else
				buffer.writeu8(out, o, math.round(was1 + (r - was1) * k))
				buffer.writeu8(out, o + 1, math.round(was2 + (g - was2) * k))
				buffer.writeu8(out, o + 2, math.round(was3 + (b - was3) * k))
			end
		end
	end
end

-- The units as the label counts them: whole, never down to nothing while any
-- is left
function pocketLabel.amountOf(units: number): number
	return math.max(0, math.ceil(units - 1e-6))
end

-- The units as the label writes them (amountOf), shortened past ten thousand
-- (UiDraw.short: 31.5K)
function pocketLabel.textOf(units: number): string
	return UiDraw.short(pocketLabel.amountOf(units))
end

--[=[
	The label for `units` into `out`: the oil's drop and the units after it
	(textOf), the two together in the middle -- on the oil's black, or with
	`clear` on nothing. Returns what it wrote.
]=]
function pocketLabel.render(units: number, out: buffer, clear: boolean?): string
	-- Asked for before it was made ready over frames (prepare): all of it now
	local done = pocketLabel.prepare()
	while not done do
		done = pocketLabel.prepare()
	end
	local onNothing = clear == true
	buffer.copy(out, 0, if onNothing then clearGroundOf() else groundOf())

	local text = pocketLabel.textOf(units)
	local drop = glyphs.drop
	local width = drop.advance + DROP_GAP
	for i = 1, #text do
		local glyph = glyphs[string.sub(text, i, i)]
		if glyph then
			width += glyph.advance
		end
	end

	local top = (TEX_H - glyphFont.lineHeight) // 2
	local start = (TEX_W - width) / 2
	-- The edges first, all of them, then the gold over them: one glyph's edge
	-- never lies over the next one's gold
	for _, gold in { false, true } do
		local layer = if gold then "gold" else "edge"
		local pen = start
		lay(out, drop[layer], math.round(pen + drop.x), top, gold, onNothing)
		pen += drop.advance + DROP_GAP
		for i = 1, #text do
			local glyph = glyphs[string.sub(text, i, i)]
			if glyph then
				lay(out, glyph[layer], math.round(pen + glyph.x), top, gold, onNothing)
				pen += glyph.advance
			end
		end
	end
	return text
end

return pocketLabel
