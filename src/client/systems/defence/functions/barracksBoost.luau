--!nonstrict

--[=[
	The Lobby's barracks boosts as they count in this round, for the
	defences' tycoon cards (upgradeBenefits, upgradeDetailCard; the user,
	12-06: "in the info tycoon panel put the thumbnail icon of the player
	that you use the boost from, with some short text that resembles that").

	Each kind of defence gets the highest boost any player in the server
	bought for it in the Lobby (the user, 12-06: "for multiplier take the
	biggest boost between of all players in the server for that specific
	defence"), and the server puts which on the workspace (BarracksService):
	BarracksBoost<Id> the level, 0 for none, and BarracksBoostBy<Id> the
	UserId of the player it comes from.

	  barracksBoost.of(id)                 level, userId: what every `id`
	                                       ("Canon") placed now gets, and
	                                       whose; 0, nil for none
	  barracksBoost.multiplier(id, stat)   what `stat` ("damage",
	                                       "hitpoints") is multiplied by now
	  barracksBoost.attributes(id)         the workspace attributes it reads,
	                                       for a panel to be drawn again on
	  barracksBoost.STRIP_H                the strip's height, design pixels
	  barracksBoost.strip(parent, rect, boost, z)
	                                       on a well: the booster's headshot,
	                                       BOOSTED BY <NAME> (YOUR BOOST for
	                                       this player's own), what it gives,
	                                       and its level as the Lobby shows
	                                       it (3/7); `boost` an Info's
	                                       ({ id, level, userId })
]=]

local Players = game:GetService("Players")

local BarracksBoostConfig = shared("BarracksBoostConfig")
local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")

local C = UiDraw.Colors

local LEVEL_ATTRIBUTE = "BarracksBoost"
local BY_ATTRIBUTE = "BarracksBoostBy"

-- The strip, in design pixels: how tall; the headshot's size and how far in;
-- where the words start; the level's chip, and how far in from the right;
-- the words' sizes
local STRIP_H = 54
local HEAD, HEAD_X = 42, 8
local WORDS_X = HEAD_X + HEAD + 12
local CHIP_W, CHIP_H, CHIP_IN = 84, 30, 10
local WHO_SIZE, GIVES_SIZE, LEVEL_SIZE = 19, 16, 18

local barracksBoost = {}

barracksBoost.STRIP_H = STRIP_H

function barracksBoost.of(id: string): (number, number?)
	if not BarracksBoostConfig.get(id) then
		return 0, nil
	end
	local level = math.floor(tonumber(workspace:GetAttribute(LEVEL_ATTRIBUTE .. id)) or 0)
	local by = tonumber(workspace:GetAttribute(BY_ATTRIBUTE .. id))
	if level <= 0 or not by or by <= 0 then
		return 0, nil
	end
	return math.min(level, BarracksBoostConfig.MaxBoost), by
end

function barracksBoost.multiplier(id: string, stat: string): number
	local level = barracksBoost.of(id)
	return BarracksBoostConfig.multiplier(stat, level)
end

function barracksBoost.attributes(id: string): { string }
	return { LEVEL_ATTRIBUTE .. id, BY_ATTRIBUTE .. id }
end

-- "BOOSTED BY VLAD", or "YOUR BOOST" for this player's own
local function whose(userId: number): string
	local me = Players.LocalPlayer
	if me and me.UserId == userId then
		return "YOUR BOOST"
	end
	local player = Players:GetPlayerByUserId(userId)
	return "BOOSTED BY " .. string.upper(if player then player.DisplayName else "A PLAYER")
end

-- What boost level `level` gives: "+30% DAMAGE & HEALTH"
local function gives(level: number): string
	local function percent(stat: string): number
		return math.floor((BarracksBoostConfig.multiplier(stat, level) - 1) * 100 + 0.5)
	end
	local damage, health = percent("damage"), percent("hitpoints")
	if damage == health then
		return ("+%d%% DAMAGE & HEALTH"):format(damage)
	end
	return ("+%d%% DAMAGE  +%d%% HEALTH"):format(damage, health)
end

function barracksBoost.strip(parent: Instance, rect, boost, z: number): Frame
	local strip = UiBuild.box(parent, rect, "BarracksBoost")
	strip.ZIndex = z
	local w, h = rect.w, rect.h
	UiBuild.slice(strip, { x = 0, y = 0, w = w, h = h }, "well").ZIndex = z

	-- Their headshot, round, in a gold ring: dark until the picture comes in
	local head = Instance.new("ImageLabel")
	head.Name = "Headshot"
	head.BackgroundColor3 = C.Ink
	head.BackgroundTransparency = 0.25
	head.BorderSizePixel = 0
	head.Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(boost.userId)
	head.ScaleType = Enum.ScaleType.Fit
	head.ZIndex = z + 1
	UiBuild.place(head, strip, { x = HEAD_X, y = h / 2, w = HEAD, h = HEAD, ax = 0, ay = 0.5 })
	UiBuild.corner(head)
	UiBuild.stroke(head, 2, C.Gold)

	-- Whose it is, and what it gives
	local wordsW = w - WORDS_X - CHIP_W - CHIP_IN * 2
	UiBuild.text(strip, { x = WORDS_X, y = 4, w = wordsW, h = 24 }, {
		text = whose(boost.userId),
		size = WHO_SIZE,
		color = C.Gold,
		align = "left",
		outline = 1.5,
		truncate = true,
		name = "Whose",
		z = z + 1,
	})
	UiBuild.text(strip, { x = WORDS_X, y = 27, w = wordsW, h = 22 }, {
		text = gives(boost.level),
		size = GIVES_SIZE,
		color = C.Green,
		align = "left",
		outline = 1.5,
		truncate = true,
		name = "Gives",
		z = z + 1,
	})

	-- Its level, as the Lobby's barracks shows it: 3/7
	local chip = UiBuild.slice(strip, { x = w - CHIP_IN, y = h / 2, w = CHIP_W, h = CHIP_H, ax = 1, ay = 0.5 }, "chip")
	chip.Name = "Level"
	chip.ZIndex = z + 1
	UiBuild.text(chip, { x = 0, y = 0, w = CHIP_W, h = CHIP_H }, {
		text = ("%d/%d"):format(boost.level, BarracksBoostConfig.MaxBoost),
		size = LEVEL_SIZE,
		color = C.Gold,
		outline = 1.5,
		name = "Boost",
		z = z + 2,
	})
	return strip
end

return barracksBoost
