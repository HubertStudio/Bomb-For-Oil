local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")
-- The numbers rise and fade on the world's clock, slowed in slow motion. The
-- windows a hit is matched up in keep real time.
local worldClock = shared("worldClock")
-- The camera to judge a zombie by: the player's own, or the Tesla Tower
-- video's for its zombies (viewCamera)
local viewCamera = shared("viewCamera")

-- Damage feedback: a number that floats up off the model and fades out.
-- Invoked as task.spawn(RenderDamage, model, damage, critical), so it has to be
-- a real function -- task.spawn errors on a non-function.

local LIFETIME = 0.6
local RISE = 3 -- studs the number travels upward over its lifetime
local VERTICAL_OFFSET = 3 -- studs above the model's pivot to start at
local SPREAD = 1.2 -- horizontal jitter, so simultaneous hits do not overlap

-- One line to change if it still is not right. Alternatives worth trying, all
-- heavy enough to read at a glance over a lit map: FredokaOne (rounder),
-- Bangers (comic, tighter), Antonio (condensed, fits long numbers),
-- PermanentMarker (scrawled), GothamBlack (the plainest of these).
-- The lobby's numbers: Builder Sans ExtraBold
local FONT = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)

local TEXT_COLOR = Color3.fromRGB(255, 80, 80)
local STROKE_COLOR = Color3.fromRGB(0, 0, 0)

-- Headshots: the ordinary number in a deeper, fully saturated red. The shooter's
-- client marks the model when it fires (Constants.HEADSHOT_MARK_ATTRIBUTE); the
-- number arrives a round trip later off the health drop, so a mark younger than
-- this window colours the next number and is then spent.
local HEADSHOT_TEXT_COLOR = Color3.fromRGB(255, 0, 0)
local HEADSHOT_WINDOW = 0.5
local HEADSHOT_MARK_ATTRIBUTE = shared("Constants").HEADSHOT_MARK_ATTRIBUTE

-- Critical hits: the same number, louder. Gold instead of red, half again the
-- size, and it hangs longer and travels further -- a crit should be readable as
-- one at a glance, without having to compare it against a number that has gone.
local CRIT_TEXT_COLOR = Color3.fromRGB(255, 196, 40)
local CRIT_SCALE = 1.7
local CRIT_LIFETIME = 1
local CRIT_RISE = 4.5

-- A crit and the ordinary number for the same shot arrive by different routes:
-- the crit is sent to the shooter, the number is worked out from replicated
-- health. Within this window the ordinary one is dropped, so a crit reads as one
-- gold number rather than a gold and a red fighting for the same spot.
local CRIT_WINDOW = 0.35
local recentCrits = {}

-- A whole crowd taking damage at once would otherwise spawn hundreds of GUIs in
-- one frame. Past this many on screen the extra hits simply do not draw.
local MAX_CONCURRENT = 40
local active = 0

-- Hit further than this from the camera, no number is drawn
local MAX_DISTANCE = 150

local random = Random.new()

-- Big numbers are shortened past this, with one decimal: 1534 is 1.5K
local ABBREVIATIONS = {
	{ value = 1e9, suffix = "B" },
	{ value = 1e6, suffix = "M" },
	{ value = 1e3, suffix = "K" },
}

--[=[
	A damage number as it is drawn: a whole number under 1000, then one decimal
	and K, M or B -- 1534 is "1.5K", 2500000 is "2.5M".

	The decimal is rounded down, not to nearest, so a number never rounds up
	into the next unit: 999999 is "999.9K", not "1000.0K".
]=]
local function formatDamage(damage: number): string
	for _, unit in ABBREVIATIONS do
		if damage >= unit.value then
			local tenths = math.floor(damage / unit.value * 10)
			return ("%.1f%s"):format(tenths / 10, unit.suffix)
		end
	end

	return tostring(math.floor(damage + 0.5))
end


--[=[
	Numbers kept for reuse rather than built and destroyed per hit: each a
	free-standing anchor part -- the NPC is destroyed shortly after a killing
	blow, and the number should outlive it -- with its billboard, label and
	outline. A spare one is parked out of sight with its billboard switched off,
	still in the world, so reusing it is a move and a few properties.

	All of them rise and fade from one Heartbeat, rather than three tweens each.
]=]
local PARK_CFRAME = CFrame.new(0, 1e5, 0)

local spare = {}
local live = {}
local stepConnection: RBXScriptConnection? = nil

local function acquireNumber()
	local number = table.remove(spare)
	if number and number.anchor.Parent then
		return number
	end

	local anchor = Instance.new("Part")
	anchor.Name = "DamageNumber"
	anchor.Size = Vector3.one
	anchor.Transparency = 1
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.CFrame = PARK_CFRAME

	local billboard = Instance.new("BillboardGui")
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.Enabled = false
	billboard.Parent = anchor

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.FontFace = FONT
	label.TextScaled = true
	label.Parent = billboard

	local stroke = Instance.new("UIStroke")
	stroke.Color = STROKE_COLOR
	stroke.Parent = label

	anchor.Parent = workspace

	return {
		anchor = anchor,
		billboard = billboard,
		label = label,
		stroke = stroke,
		-- Set each time it is shown
		start = 0,
		lifetime = LIFETIME,
		rise = RISE,
	}
end

local function stepNumbers()
	local now = worldClock.now()

	for index = #live, 1, -1 do
		local number = live[index]
		local t = math.min((now - number.start) / number.lifetime, 1)

		if t >= 1 then
			number.billboard.Enabled = false
			number.anchor.CFrame = PARK_CFRAME
			table.insert(spare, number)
			live[index] = live[#live]
			live[#live] = nil
			active -= 1
			continue
		end

		-- Quad out, as the tweens were: fast off the hit, slowing as it goes
		local eased = 1 - (1 - t) * (1 - t)
		number.billboard.StudsOffsetWorldSpace = Vector3.new(0, number.rise * eased, 0)
		number.label.TextTransparency = eased
		number.stroke.Transparency = eased
	end

	if #live == 0 and stepConnection then
		stepConnection:Disconnect()
		stepConnection = nil
	end
end

local function RenderDamage(model: Model?, damage: number?, critical: boolean?)
	-- Infinite (a bomber spending itself) or NaN is not a number worth drawing
	if not model or not damage or damage <= 0 or damage == math.huge or damage ~= damage then
		return
	end

	if not model:IsDescendantOf(workspace) then
		return
	end

	local now = os.clock()

	if critical then
		recentCrits[model] = now
	else
		local crit = recentCrits[model]

		if crit and now - crit < CRIT_WINDOW then
			-- The crit number is already saying this
			return
		end
	end

	-- Swept here rather than on a timer: entries are only ever added by a hit,
	-- so the table cannot grow while nothing is being shot
	for hit, at in recentCrits do
		if now - at >= CRIT_WINDOW then
			recentCrits[hit] = nil
		end
	end

	-- Spent whether or not this number goes on to draw, so a mark cannot linger
	-- and colour some later body shot
	local headshot = false
	local mark = model:GetAttribute(HEADSHOT_MARK_ATTRIBUTE)
	if type(mark) == "number" then
		model:SetAttribute(HEADSHOT_MARK_ATTRIBUTE, nil)
		headshot = now - mark < HEADSHOT_WINDOW
	end

	if active >= MAX_CONCURRENT then
		return
	end

	-- Too far off to read: not drawn
	local pivot = model:GetPivot().Position
	local camera = viewCamera.get(pivot)
	if camera and (pivot - camera.CFrame.Position).Magnitude > MAX_DISTANCE then
		return
	end

	active += 1

	local origin = pivot
		+ Vector3.new(
			random:NextNumber(-SPREAD, SPREAD),
			VERTICAL_OFFSET,
			random:NextNumber(-SPREAD, SPREAD)
		)

	local scale = if critical then CRIT_SCALE else 1

	-- A spare number moved into place and switched back on; only what differs
	-- between hits is set
	local number = acquireNumber()
	number.anchor.CFrame = CFrame.new(origin)
	number.billboard.Size = UDim2.fromScale(4 * scale, 2 * scale)
	number.billboard.StudsOffsetWorldSpace = Vector3.zero

	local label = number.label
	label.TextColor3 = if critical
		then CRIT_TEXT_COLOR
		elseif headshot then HEADSHOT_TEXT_COLOR
		else TEXT_COLOR
	label.Text = if critical
		then ("%s  CRIT!"):format(formatDamage(damage))
		else formatDamage(damage)
	label.TextTransparency = 0

	-- Thicker on a crit: the outline has to keep up with the larger text or the
	-- number reads as softer than the ordinary one it is meant to beat
	number.stroke.Thickness = if critical then 3 else 2
	number.stroke.Transparency = 0

	number.billboard.Enabled = true

	number.start = worldClock.now()
	number.lifetime = if critical then CRIT_LIFETIME else LIFETIME
	number.rise = if critical then CRIT_RISE else RISE
	table.insert(live, number)

	if not stepConnection then
		stepConnection = RunService.Heartbeat:Connect(Profiler.wrap("FX.DamageNumbers", stepNumbers))
	end
end

return RenderDamage
