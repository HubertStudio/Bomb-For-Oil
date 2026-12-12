--!nonstrict

--[=[
	How the lobby's leaderboards look (shared by the Leaderboard and RedisBoard components): our template,
	ReplicatedStorage.Assets.Primitives.Leaderboard (integration/to_replace/make-leaderboard.luau), dressed for the
	board it hangs on and filled in row by row.

	  LeaderboardLook.dress(gui, model, around)  the board drawn 800 px across, as designed, on whatever width of
	                                             part it hangs on (its Adornee, set first); and the header: icon and
	                                             title from the board's Domain, and the chip (GLOBAL, or YOUR RANK on
	                                             the board around the player)
	  LeaderboardLook.fill(entry, rank, score, isSelf)
	                                             a row: its rank (on a gold, silver or bronze medal for the top three;
	                                             a word such as "100k+" when it isn't a number), its score, and the
	                                             player's own row lit gold
	  LeaderboardLook.name(entry, name) / .face(entry, userId)
	  LeaderboardLook.number(n)                  1234567 as "1,234,567"

	A row's parts (Score, Username, Thumbnail, Rank) are found anywhere in it, and a label's words also go on a
	TextLabel inside it, so an older template -- its parts deeper in, its labels shadowed -- is filled in as well;
	a part a template doesn't have is left out (find, write). A long rank or score (#100,000, 12,345,678) is drawn
	smaller to fit its column: our template's Rank and Score scale their words down, never up past their usual size.
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Assets = require(ReplicatedStorage:WaitForChild("UI"):WaitForChild("Assets"))
local drawTickets = shared("drawTickets")

local LeaderboardLook = {}

-- Each board's title and icon, by its Domain. The tickets board's icon is tickets, drawn (drawTickets) where the
-- screens' own art would be banknotes
local DOMAINS = {
	TicketsLeaderboard = { Title = "TOP TICKETS", Around = "TICKETS", Tickets = true },
	KillsLeaderboard = { Title = "MOST KILLS", Around = "KILLS", Icon = "g_skull" },
	WavesLeaderboard = { Title = "BEST WAVES", Around = "WAVES", Icon = "moon" },
}
local DEFAULT = { Title = "LEADERBOARD", Around = "LEADERBOARD", Icon = "g_star" }

local CREAM = Color3.fromRGB(252, 236, 200)
local TAN = Color3.fromRGB(226, 190, 130)
local GOLD = Color3.fromRGB(255, 206, 84)
local DARK = Color3.fromRGB(52, 34, 18)
-- The top three's medals
local MEDALS = {
	Color3.fromRGB(255, 200, 60),
	Color3.fromRGB(205, 216, 230),
	Color3.fromRGB(214, 138, 76),
}

local HEADSHOT = "rbxthumb://type=AvatarHeadShot&id=%s&w=150&h=150"

-- A board is drawn as wide as it was designed, 800 px (the template's 800 x 600), whatever the width of the board
-- it hangs on, as the boards' signs are: at the template's 50 px a stud the boards, 11.5 and 14.4 studs wide, had
-- 576 and 718 px for the design's 800 and cut ranks and scores to "#..." (the user, 12-08)
local DESIGN_WIDTH = 800

-- How wide the face a SurfaceGui is drawn on is, in studs
local function faceWidth(gui: SurfaceGui, part: BasePart): number
	local face = gui.Face
	if face == Enum.NormalId.Left or face == Enum.NormalId.Right then
		return part.Size.Z
	end
	return part.Size.X
end

local function art(name: string): string
	local asset = Assets[name]
	return if asset then asset.Id else ""
end

-- A part of a row or the board by name: straight under it, as our template has each, or anywhere in it, as an
-- older template has them (the way the boards before these found them). Nil when it has none: that part of the
-- look is left out rather than the row not drawn.
local function find(holder: Instance, name: string): Instance?
	return holder:FindFirstChild(name) or holder:FindFirstChild(name, true)
end

-- The words on a label, and on a TextLabel in it: an older template's label carries a copy of itself inside (its
-- shadow), which shows the same
local function write(label: Instance?, text: string)
	if not label then
		return
	end
	if label:IsA("TextLabel") or label:IsA("TextButton") then
		label.Text = text
	end
	local inner = label:FindFirstChild("TextLabel", true)
	if inner and inner:IsA("TextLabel") then
		inner.Text = text
	end
end

-- A label's color, as `write` sets its words
local function tint(label: Instance?, color: Color3)
	if label and (label:IsA("TextLabel") or label:IsA("TextButton")) then
		label.TextColor3 = color
	end
end

function LeaderboardLook.number(value: number?): string
	local digits = tostring(math.floor(tonumber(value) or 0))
	local grouped = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (grouped:gsub("^,", ""))
end

function LeaderboardLook.dress(gui: SurfaceGui, model: Instance, around: boolean?)
	local part = gui.Adornee or gui.Parent
	if part and part:IsA("BasePart") then
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = DESIGN_WIDTH / math.max(faceWidth(gui, part), 0.1)
	end
	local look = DOMAINS[model:GetAttribute("Domain")] or DEFAULT
	local header = gui:FindFirstChild("Header")
	if not header then
		return
	end
	-- The same title on both boards (TOP TICKETS...); only the chip says which one it is
	write(header:FindFirstChild("Title"), look.Title)
	local icon = header:FindFirstChild("Icon")
	if icon and (icon:IsA("ImageLabel") or icon:IsA("ImageButton")) then
		if look.Tickets then
			drawTickets(icon, 2, 2)
		else
			drawTickets.clear(icon)
			icon.Image = art(look.Icon)
			-- Its Art named as well, as Art.swap does: left at the template's "cash", the screens drew their
			-- tickets over the skull and moon (TicketsController, on any image so named; the user, 12-08)
			icon:SetAttribute("Art", look.Icon)
		end
	end
	local chip = header:FindFirstChild("Chip")
	write(chip and chip:FindFirstChild("Text"), if around then "YOUR RANK" else "GLOBAL")
end

function LeaderboardLook.fill(entry: GuiObject, rank: number | string, score: number?, isSelf: boolean)
	local medal = entry:FindFirstChild("Medal")
	local rankLabel = find(entry, "Rank")
	local top = type(rank) == "number" and rank <= #MEDALS
	if medal and medal:IsA("GuiObject") then
		medal.Visible = top
		if top then
			medal.BackgroundColor3 = MEDALS[rank]
		end
	end
	write(rankLabel, if type(rank) == "number" then (if top then tostring(rank) else "#" .. LeaderboardLook.number(rank)) else rank)
	tint(rankLabel, if top then DARK else TAN)
	write(find(entry, "Score"), LeaderboardLook.number(score))
	local plate = entry:FindFirstChild("Plate")
	if plate and plate:IsA("ImageLabel") then
		plate.Image = art(if isSelf then "plate_on" else "plate")
	end
	tint(find(entry, "Username"), if isSelf then GOLD else CREAM)
	local thumbnail = find(entry, "Thumbnail")
	local ring = thumbnail and thumbnail:FindFirstChild("Ring")
	if ring and ring:IsA("UIStroke") then
		ring.Color = if isSelf then GOLD else TAN
	end
end

function LeaderboardLook.name(entry: GuiObject, name: string)
	write(find(entry, "Username"), name)
end

function LeaderboardLook.face(entry: GuiObject, userId: number | string)
	local thumbnail = find(entry, "Thumbnail")
	if thumbnail and (thumbnail:IsA("ImageLabel") or thumbnail:IsA("ImageButton")) then
		thumbnail.Image = HEADSHOT:format(tostring(userId))
	end
end

return LeaderboardLook
