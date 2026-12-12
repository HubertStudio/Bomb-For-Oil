--!nonstrict

--[=[
	The magnet over a Magnet pass owner's head (MagnetPassConfig) while bones
	are being pulled in to them, on every client, not only the owner's (the
	user, 11-21: "this magnet above head should be replicated to all
	clients"). RewardsController calls `pull` for every pulled bone it draws
	flying in: the owner's own, and the ones the server says another player
	took.

	It fades up into place over the head, rising into it and swelling a little
	past its size before settling. While the bones keep coming it bobs and
	rocks there, with a little thump as each one lands. A moment after the
	last one lands it fades down out of it the same way, sinking and
	shrinking as it goes. Another pull while it is going brings it back up
	from wherever it had got to.

	It is a BillboardGui in the character's head, so it goes wherever the
	character does, and whatever hides the world's billboards hides it too
	(the spawn intro, the barracks map).

	  MagnetOverhead.pull(player, landsAt)   a bone flying in to `player`,
	                                         landing at `landsAt`
	                                         (worldClock.now)

	In the Tutorial it keeps the world's clock, as the bones' flight does
	(RewardsController): slowed in slow motion, so each thump comes as its
	bone lands.
]=]

local ContentProvider = game:GetService("ContentProvider")
local RunService = game:GetService("RunService")

local Profiler = shared("Profiler")
local worldClock = shared("worldClock")

-- The magnet: a horseshoe drawn in the lobby art's Wild West materials (worn
-- red paint over forged iron, brass straps with rivets, worn steel tips;
-- UIforBomb/v1 iconkit) and uploaded 11-21 as decal 140450581448355. Shown
-- through its thumbnail, because the image id behind a decal cannot be read
-- back.
local ICON = "rbxthumb://type=Asset&id=140450581448355&w=420&h=420"

-- How big it is drawn: studs, plus a few pixels so it never shrinks to
-- nothing far off
local SIZE_STUDS = 2
local SIZE_PIXELS = 12

-- Where it rests, in studs above the middle of the head: clear of the name
-- Roblox draws over it. Without a head, from the middle of the body.
local REST_HEIGHT = 3
local BODY_TO_HEAD = 1.5

-- Fading up it rises this many studs into place, growing from this share of
-- its size; fading down it sinks and shrinks back the same way
local TRAVEL = 1.3
local START_SIZE = 0.45

-- Seconds to fade up, and to fade down
local FADE_UP_TIME = 0.32
local FADE_DOWN_TIME = 0.4

-- Seconds it stays up after the last bone lands
local LINGER = 0.45

-- Up there it bobs (studs, times a second) and rocks (degrees, times a second)
local BOB = 0.12
local BOB_RATE = 1.6
local ROCK = 7
local ROCK_RATE = 1.15

-- The thump as a bone lands: how much bigger it gets, and how many seconds
-- that takes to die away
local THUMP = 0.12
local THUMP_TIME = 0.1

-- The billboard leaves room round the magnet for it to swell and rock in
-- without being clipped: it is drawn at this share of the billboard
local ROOM = 1.45
local FILL = 1 / ROOM

local MagnetOverhead = {}

-- [Player] = { level, holdUntil, landings, thumpAt?, since, gui?, image?, anchor? }.
-- A plain table, not a weak one: an entry goes when its magnet has faded out.
local shown = {}

local connection = nil

-- 0 at 0 and 1 at 1, going a little past 1 just before the end: rising into
-- place and settling (the "out back" ease)
local function settle(t: number): number
	local c = 1.6
	local u = t - 1
	return 1 + (c + 1) * u * u * u + c * u * u
end

-- The part it sits over for `player`, and how high above it it rests
local function anchorOf(player: Player): (BasePart?, number)
	local character = player.Character
	if not character then
		return nil, 0
	end
	local head = character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		return head, REST_HEIGHT
	end
	local root = character.PrimaryPart
	if root then
		return root, REST_HEIGHT + BODY_TO_HEAD
	end
	return nil, 0
end

local function build(state, anchor: BasePart)
	local gui = Instance.new("BillboardGui")
	gui.Name = "MagnetOverhead"
	gui.Size = UDim2.new(SIZE_STUDS * ROOM, SIZE_PIXELS * ROOM, SIZE_STUDS * ROOM, SIZE_PIXELS * ROOM)
	gui.LightInfluence = 0
	gui.MaxDistance = 250
	gui.ClipsDescendants = false
	gui.Adornee = anchor

	local image = Instance.new("ImageLabel")
	image.Name = "Magnet"
	image.BackgroundTransparency = 1
	image.Image = ICON
	image.ScaleType = Enum.ScaleType.Fit
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.Position = UDim2.fromScale(0.5, 0.5)
	image.ImageTransparency = 1
	image.Parent = gui

	gui.Parent = anchor
	state.gui, state.image, state.anchor = gui, image, anchor
end

local function unbuild(state)
	if state.gui then
		state.gui:Destroy()
	end
	state.gui, state.image, state.anchor = nil, nil, nil
end

local function step(dt: number)
	local now = worldClock.now()

	for player, state in shown do
		-- Up while bones are coming, and a moment after; down after that
		local up = now < state.holdUntil
		if up then
			state.level = math.min(1, state.level + dt / FADE_UP_TIME)
		else
			state.level = math.max(0, state.level - dt / FADE_DOWN_TIME)
		end

		if not up and state.level <= 0 then
			unbuild(state)
			shown[player] = nil
			continue
		end

		-- A thump for every bone that has landed since the last frame
		local landings = state.landings
		for index = #landings, 1, -1 do
			if landings[index] <= now then
				table.remove(landings, index)
				state.thumpAt = now
			end
		end

		-- On whichever body they have now: none while they are between
		-- lives or too far off to be streamed in
		local anchor, height = anchorOf(player)
		if not anchor then
			unbuild(state)
			continue
		end
		if state.anchor ~= anchor or not (state.gui and state.gui.Parent) then
			unbuild(state)
			build(state, anchor)
		end

		local level = state.level
		local rise = settle(level)
		local t = now - state.since
		local thump = if state.thumpAt then THUMP * math.exp(-(now - state.thumpAt) / THUMP_TIME) else 0
		local size = (START_SIZE + (1 - START_SIZE) * rise) * (1 + thump) * FILL

		local bob = BOB * math.sin(t * BOB_RATE * 2 * math.pi) * level
		state.gui.StudsOffsetWorldSpace = Vector3.new(0, height - TRAVEL * (1 - rise) + bob, 0)
		state.image.Size = UDim2.fromScale(size, size)
		state.image.Rotation = ROCK * math.sin(t * ROCK_RATE * 2 * math.pi) * level
		-- Solid once two thirds of the way up, so it fades in fast and out
		-- late, sinking a little before it starts to go
		state.image.ImageTransparency = 1 - math.clamp(level * 1.5, 0, 1)
	end

	if next(shown) == nil and connection then
		connection:Disconnect()
		connection = nil
	end
end

--[=[
	A bone flying in to `player`, landing at `landsAt` (worldClock.now): the magnet
	is up over their head until a moment after it lands, and thumps as it does.
]=]
function MagnetOverhead.pull(player: Player, landsAt: number)
	local state = shown[player]
	if not state then
		state = { level = 0, holdUntil = 0, landings = {}, since = worldClock.now() }
		shown[player] = state
	end

	state.holdUntil = math.max(state.holdUntil, landsAt + LINGER)
	table.insert(state.landings, landsAt)

	if not connection then
		connection = RunService.Heartbeat:Connect(Profiler.wrap("MagnetOverhead", step))
	end
end

-- Loaded ahead, so the first magnet does not fade up as an empty square
task.spawn(function()
	local probe = Instance.new("ImageLabel")
	probe.Image = ICON
	pcall(function()
		ContentProvider:PreloadAsync({ probe })
	end)
	probe:Destroy()
end)

return MagnetOverhead
