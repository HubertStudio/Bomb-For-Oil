local round: (number) -> number = math.round
local floor: (number) -> number = math.floor
local clamp: (number, number, number) -> number = math.clamp
local min: (number, number) -> number = math.min
local max: (number, number) -> number = math.max

local split: (string, string) -> { string } = string.split
local fmt: (string, ...any) -> string = string.format
local gsub: (string, string, string) -> string = string.gsub
local rep: (string, number) -> string = string.rep
local sub: (string, number, number?) -> string = string.sub

export type HSL = {
	H: number,
	S: number,
	L: number,
}

export type ColorForge = {
	toHSL: (color: Color3) -> HSL,
	fromHSL: (hsl: HSL, alpha: number?) -> Color3,
	hsvToHsl: (h: number, s: number, v: number) -> HSL,
	isHex: (str: string) -> string?,
	fromHex: (hex: string) -> Color3,
	toHex: (color: Color3) -> string,
	setSaturation: (color3: Color3, saturation: number) -> Color3,
	setHue: (color3: Color3, hue: number) -> Color3,
	setValue: (color3: Color3, value: number) -> Color3,
	setRed: (color3: Color3, red: number) -> Color3,
	setGreen: (color3: Color3, green: number) -> Color3,
	setBlue: (color3: Color3, blue: number) -> Color3,
	getRedValue: (color3: Color3) -> number,
	getGreenValue: (color3: Color3) -> number,
	getBlueValue: (color3: Color3) -> number,
	getRelativeLuminance: (color: Color3) -> number,
}

local HEX_EXCLUDE_PATTERN: string = "[^A-Fa-f0-9]"
local HEX_FORMAT_PATTERN: string = "%.2x%.2x%.2x"

local ColorForge: ColorForge = {} :: ColorForge

local function clampColor(color: Color3): Color3
	local red: number = clamp(color.R, 0, 1)
	local green: number = clamp(color.G, 0, 1)
	local blue: number = clamp(color.B, 0, 1)

	return Color3.new(red, green, blue)
end

local function hue2rgb(p: number, q: number, t: number): number
	if t < 0 then
		t += 1
	end
	if t > 1 then
		t -= 1
	end
	if t < 1 / 6 then
		return p + (q - p) * 6 * t
	end
	if t < 1 / 2 then
		return q
	end
	if t < 2 / 3 then
		return p + (q - p) * (2 / 3 - t) * 6
	end
	return p
end

function ColorForge.toHSL(color: Color3): HSL
	local r: number = color.R
	local g: number = color.G
	local b: number = color.B

	local minVal: number = min(r, g, b)
	local maxVal: number = max(r, g, b)
	local l: number = (maxVal + minVal) / 2

	local h: number = 0
	local s: number = 0

	if maxVal == minVal then
		s = 0
		h = 0
	else
		local delta: number = maxVal - minVal

		s = if l < 0.5 then delta / (maxVal + minVal) else delta / (2.0 - maxVal - minVal)

		if r == maxVal then
			h = (g - b) / delta
		elseif g == maxVal then
			h = 2 + (b - r) / delta
		else
			h = 4 + (r - g) / delta
		end

		h *= 60
		if h < 0 then
			h += 360
		end
	end

	return {
		H = h,
		S = s * 100,
		L = l * 100,
	}
end

function ColorForge.fromHSL(hsl: HSL, alpha: number?): Color3
	local h: number = hsl.H / 360
	local s: number = hsl.S / 100
	local l: number = hsl.L / 100

	local r: number
	local g: number
	local b: number

	if s == 0 then
		r = l
		g = l
		b = l
	else
		local q: number = if l < 0.5 then (l * (1 + s)) else (l + s - l * s)
		local p: number = 2 * l - q
		r = hue2rgb(p, q, h + 1 / 3)
		g = hue2rgb(p, q, h)
		b = hue2rgb(p, q, h - 1 / 3)
	end

	return Color3.new(r, g, b)
end

function ColorForge.hsvToHsl(h: number, s: number, v: number): HSL
	local l: number = v * (1 - s / 2)
	local sl: number = if l == 0 or l == 1 then 0 else (v - l) / math.min(l, 1 - l)

	return {
		H = round(h * 360),
		S = round(sl * 100),
		L = round(l * 100),
	}
end

function ColorForge.isHex(str: string): string?
	if str:sub(1, 1) == "#" then
		str = str:sub(2)
	end

	if #str ~= 6 then
		return nil
	end

	if str:match("^[0-9a-fA-F]+$") then
		return "#" .. str
	end

	return nil
end

function ColorForge.fromHex(hex: string): Color3
	hex = gsub(hex, HEX_EXCLUDE_PATTERN, "")

	if #hex == 3 then
		local characters: { string } = split(hex, "")
		local finalHex: string = ""

		for _, character: string in ipairs(characters) do
			finalHex ..= rep(character, 2)
		end

		hex = finalHex
	elseif #hex < 6 then
		hex = fmt("%s%s", hex, rep(hex, 6 - #hex))
	end

	local red: number = tonumber(sub(hex, 1, 2), 16) :: number
	local green: number = tonumber(sub(hex, 3, 4), 16) :: number
	local blue: number = tonumber(sub(hex, 5, 6), 16) :: number

	return clampColor(Color3.fromRGB(red, green, blue))
end

function ColorForge.toHex(color: Color3): string
	local red: number = color.R * 255
	local green: number = color.G * 255
	local blue: number = color.B * 255

	return fmt(HEX_FORMAT_PATTERN, red, green, blue)
end

function ColorForge.setSaturation(color3: Color3, saturation: number): Color3
	local h: number, _: number, v: number = color3:ToHSV()
	return Color3.fromHSV(h, saturation, v)
end

function ColorForge.setHue(color3: Color3, hue: number): Color3
	local _: number, s: number, v: number = color3:ToHSV()
	return Color3.fromHSV(hue, s, v)
end

function ColorForge.setValue(color3: Color3, value: number): Color3
	local h: number, s: number, _: number = color3:ToHSV()
	return Color3.fromHSV(h, s, value)
end

function ColorForge.setRed(color3: Color3, red: number): Color3
	return Color3.fromRGB(red, color3.G * 255, color3.B * 255)
end

function ColorForge.setGreen(color3: Color3, green: number): Color3
	return Color3.fromRGB(color3.R * 255, green, color3.B * 255)
end

function ColorForge.setBlue(color3: Color3, blue: number): Color3
	return Color3.fromRGB(color3.R * 255, color3.G * 255, blue)
end

function ColorForge.getRedValue(color3: Color3): number
	return floor(color3.R * 255 + 0.5)
end

function ColorForge.getGreenValue(color3: Color3): number
	return floor(color3.G * 255 + 0.5)
end

function ColorForge.getBlueValue(color3: Color3): number
	return floor(color3.B * 255 + 0.5)
end

function ColorForge.getRelativeLuminance(color: Color3): number
	local components: { number } = { color.R, color.G, color.B }
	local vals: { [number]: number } = {}

	for i: number, val: number in components do
		if val <= 0.03928 then
			vals[i] = val / 12.92
		else
			vals[i] = ((val + 0.055) / 1.055) ^ 2.4
		end
	end

	return 0.2126 * vals[1] + 0.7152 * vals[2] + 0.0722 * vals[3]
end

return ColorForge