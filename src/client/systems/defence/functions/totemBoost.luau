--!nonstrict

--[=[
	The placed totems' boosts, for the defences' own UI -- the barracks map's
	card and the defences' upgrade panels (the user, 11-23: "when totem is
	placed, you should show the boost ... on the ui of defences like in the
	panel or in barracks 2d ui").

	The server counts every totem standing on the grid and puts each buff's
	total on the workspace as Totem<Buff> (TotemsService): TotemDefences is
	what every defence's damage gets on top, in percent -- Totem8's +20%, and
	two of them +40%. A totem in hand counts for nothing.

	  totemBoost.defences()      the percent on every defence's damage, 0
	                             for none
	  totemBoost.watch(fn)       fn() each time it changes; the connection
	  totemBoost.gives(key)      what a placed totem `key` ("Totem8") gives,
	                             as the card's rows ({ name, art, now }), nil
	                             for anything that is not a totem
	  totemBoost.badge(parent, rect, percent, z)   the badge on a DAMAGE row:
	                             the totem's picture and "+20%" in green, its
	                             left middle at rect's x, y
]=]

local TotemConfig = shared("TotemConfig")
local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")

local C = UiDraw.Colors

local ATTRIBUTE = "TotemDefences"

-- The badge's picture: the lobby's totem (UiAssets)
local ART = "totem"

-- The badge, in design pixels: the picture's box, the gap after it, and the
-- words' size
local BADGE_ART_W, BADGE_ART_H = 22, 25
local BADGE_GAP = 4
local BADGE_TEXT = 18

-- What a totem can give, in the order its card lists them: the row's name,
-- its glyph (as the card's other rows have) and the buff's key in TotemConfig
local BUFFS = {
	{ key = "Defences", name = "DEFENCE DAMAGE", art = "g_fire" },
	{ key = "Petrol", name = "PETROL", art = "g_gear" },
	{ key = "Dollars", name = "MONEY", art = "g_bag" },
	{ key = "Bones", name = "BONES", art = "g_skull" },
	{ key = "CriticalChance", name = "CRIT CHANCE", art = "g_star" },
}

local totemBoost = {}

totemBoost.ART = ART

function totemBoost.defences(): number
	local value = tonumber(workspace:GetAttribute(ATTRIBUTE))
	return if value and value > 0 then value else 0
end

function totemBoost.watch(callback: () -> ()): RBXScriptConnection
	return workspace:GetAttributeChangedSignal(ATTRIBUTE):Connect(callback)
end

-- "+20%", "+12.5%"
local function percent(value: number): string
	return "+" .. tostring(math.floor(value * 10 + 0.5) / 10) .. "%"
end
totemBoost.percent = percent

function totemBoost.gives(key: string?): { { name: string, art: string, now: string } }?
	local buffs = key and TotemConfig[key]
	if type(buffs) ~= "table" then
		return nil
	end
	local rows = {}
	for _, buff in BUFFS do
		local value = buffs[buff.key]
		if type(value) == "number" and value > 0 then
			table.insert(rows, { name = buff.name, art = buff.art, now = percent(value) })
		end
	end
	return rows
end

function totemBoost.badge(parent: Instance, x: number, y: number, value: number, z: number): Frame
	local words = percent(value)
	-- As wide as its words, near enough: BuilderSans's figures are a little
	-- over half their size wide
	local textW = math.ceil(#words * BADGE_TEXT * 0.56)
	local w = BADGE_ART_W + BADGE_GAP + textW
	local badge = UiBuild.box(parent, { x = x, y = y, w = w, h = BADGE_ART_H, ax = 0, ay = 0.5 }, "TotemBoost")
	badge.ZIndex = z
	local artRect = { x = 0, y = BADGE_ART_H / 2, w = BADGE_ART_W, h = BADGE_ART_H, ax = 0, ay = 0.5 }
	local art = UiBuild.image(badge, artRect, ART)
	art.ZIndex = z + 1
	UiBuild.text(badge, { x = BADGE_ART_W + BADGE_GAP, y = 0, w = textW + 6, h = BADGE_ART_H }, {
		text = words,
		size = BADGE_TEXT,
		color = C.Green,
		align = "left",
		outline = 1.5,
		name = "Boost",
		z = z + 1,
	})
	return badge
end

return totemBoost
