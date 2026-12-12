--!nonstrict

--[=[
	The archer tower's crossbow, worked as it shoots.

	The model holds it cocked: its string (`Coarda`) is a V drawn back from
	the bow's tips toward the nock, with a bolt (`Arrow`) laid on it. When the
	tower looses, the string snaps flat across the tips and twangs, pushing
	the bolt off -- the bolt on the bow goes, and the flying one (Projectile)
	leaves the muzzle in its place. Through the reload the string is drawn
	back again, and a fresh bolt slides on, ready before the next shot.

	Client only, like everything a tower draws. Projectile owns the rig: it
	places every part that turns from its rest pose, and folds in what this
	adds to the string and the bolt -- a slide along the way the bow shoots,
	in the model's own space (`shift`). The string is also squashed along that
	way (its Size), from the tips' side, which flattens its V; the bolt is
	hidden and shown through its own Transparency (the see-through of a
	defence in your line of aim, DefenceSeeThroughController, is the
	LocalTransparencyModifier layer, so the two never fight).

	  BowRig.find(mobile, home, restOf, muzzle)  a tower's bow, or nil without a string
	  BowRig.loose(bow, now, interval)           it has just shot; reloads over `interval`
	  BowRig.update(bow, now)                    this frame's string and bolt; true if
	                                             either moved (Projectile places them)
	  bow.parts, bow.shift[part]                 what moves, and its model-space slide
]=]

local BowRig = {}

-- Names in the archer models
local STRING_NAME = "Coarda"
local BOLT_NAME = "Arrow"

-- The string loosed: from drawn (1, its depth in the model) to this share of
-- its depth, across the tips, in SNAP seconds -- near enough flat
local FLAT = 0.06
local SNAP = 0.045

-- Then it twangs: springing back off flat by up to TWANG of its depth,
-- TWANG_RATE times a second, dying away at TWANG_DECAY
local TWANG = 0.16
local TWANG_RATE = 9
local TWANG_DECAY = 11

-- The reload, as shares of the tower's interval between shots and capped in
-- seconds, so a slow tower does not dawdle and a fast one still finishes in
-- time: a rest after the twang, the string drawn back, the next bolt slid on
local REST_AFTER, REST_SHARE = 0.28, 0.25
local DRAW_TIME, DRAW_SHARE = 0.35, 0.3
local LOAD_TIME, LOAD_SHARE = 0.14, 0.12

-- The next bolt slides on from this far behind where it rests, in studs
local LOAD_SLIDE = 1

-- Changes smaller than these are not written again
local EPSILON = 1e-3

local function easeOut(t: number): number
	return 1 - (1 - t) * (1 - t)
end

local function easeInOut(t: number): number
	return if t < 0.5 then 2 * t * t else 1 - 2 * (1 - t) * (1 - t)
end

-- The one of `cframe`'s axes nearest `direction`, by name, and how near
local function nearestAxis(cframe: CFrame, direction: Vector3): string
	local best, bestDot = "X", -1
	for name, vector in { X = cframe.XVector, Y = cframe.YVector, Z = cframe.ZVector } do
		local dot = math.abs(vector:Dot(direction))
		if dot > bestDot then
			best, bestDot = name, dot
		end
	end
	return best
end

local function withAxis(size: Vector3, axis: string, value: number): Vector3
	return Vector3.new(
		if axis == "X" then value else size.X,
		if axis == "Y" then value else size.Y,
		if axis == "Z" then value else size.Z
	)
end

--[=[
	The bow inside a tower's turning part `mobile`, measured where it stands
	at rest -- `home` the model's pivot then, `restOf` every part's place
	against it (Projectile's) -- or nil if it has no string. `muzzle` (the
	Shooting attachment) says which end of the bolt is its head.
]=]
function BowRig.find(mobile: Instance, home: CFrame, restOf, muzzle: Attachment?)
	local bowString = mobile:FindFirstChild(STRING_NAME, true)
	if not (bowString and bowString:IsA("BasePart") and restOf[bowString]) then
		return nil
	end

	local bolts = {}
	local holder = mobile:FindFirstChild(BOLT_NAME, true)
	if holder then
		if holder:IsA("BasePart") then
			table.insert(bolts, holder)
		end
		for _, descendant in holder:GetDescendants() do
			if descendant:IsA("BasePart") and restOf[descendant] then
				table.insert(bolts, descendant)
			end
		end
	end

	-- The way it shoots: along the bolt's shaft (its biggest part's longest
	-- axis), toward the muzzle -- or from the string to the muzzle, with no bolt
	local forward = nil
	local shaft = nil
	for _, part in bolts do
		if not shaft or part.Size.Magnitude > shaft.Size.Magnitude then
			shaft = part
		end
	end
	local muzzleAt = if muzzle and muzzle.Parent then muzzle.WorldPosition else nil
	if shaft then
		local size = shaft.Size
		local along = if size.X >= size.Y and size.X >= size.Z
			then shaft.CFrame.XVector
			elseif size.Y >= size.Z then shaft.CFrame.YVector
			else shaft.CFrame.ZVector
		local toward = if muzzleAt then muzzleAt - shaft.Position else nil
		if not toward then
			-- No muzzle: the head is the smaller part, ahead of the shaft
			local head = nil
			for _, part in bolts do
				if part ~= shaft and (not head or part.Size.Magnitude < head.Size.Magnitude) then
					head = part
				end
			end
			toward = if head then head.Position - shaft.Position else along
		end
		forward = if along:Dot(toward) >= 0 then along else -along
	elseif muzzleAt and (muzzleAt - bowString.Position).Magnitude > 1e-3 then
		forward = (muzzleAt - bowString.Position).Unit
	end
	if not forward then
		return nil
	end

	local axis = nearestAxis(bowString.CFrame, forward)
	local restSize = bowString.Size
	local depth = if axis == "X" then restSize.X elseif axis == "Y" then restSize.Y else restSize.Z

	local restTransparency = {}
	for _, part in bolts do
		restTransparency[part] = part.Transparency
	end

	local parts = { bowString }
	for _, part in bolts do
		table.insert(parts, part)
	end

	return {
		string = bowString,
		bolts = bolts,
		parts = parts,
		-- In the model's own space, as the rest poses are
		forward = home:VectorToObjectSpace(forward),
		axis = axis,
		restSize = restSize,
		depth = depth,
		restTransparency = restTransparency,
		-- [part] = its slide this frame, model space; nil at rest
		shift = {},
		loosedAt = nil,
		interval = 1,
		-- What was last written: the string's share of its depth, the bolt's
		-- slide and how hidden it is
		drawn = 1,
		slide = 0,
		hidden = 0,
	}
end

-- It has just shot: the string snaps and the bolt goes, reloaded over `interval`
function BowRig.loose(bow, now: number, interval: number)
	bow.loosedAt = now
	bow.interval = math.max(interval, 0.1)
end

--[=[
	Where the string and the bolt are `now`, written if they have moved: the
	string's Size and both slides (bow.shift), the bolt's Transparency. True
	if a slide changed -- Projectile then places them, the string's resizing
	having moved its middle.
]=]
function BowRig.update(bow, now: number): boolean
	local drawn, slide, hidden = 1, 0, 0

	local since = bow.loosedAt and now - bow.loosedAt
	if since then
		local interval = bow.interval
		local rest = math.min(REST_AFTER, interval * REST_SHARE)
		local draw = math.min(DRAW_TIME, interval * DRAW_SHARE)
		local load = math.min(LOAD_TIME, interval * LOAD_SHARE)

		if since < rest then
			-- Snapped flat, then twanging back off it
			hidden = 1
			if since < SNAP then
				drawn = 1 - (1 - FLAT) * easeOut(since / SNAP)
			else
				local after = since - SNAP
				local ring = math.abs(math.sin(after * TWANG_RATE * math.pi * 2))
				drawn = FLAT + TWANG * math.exp(-after * TWANG_DECAY) * ring
			end
		elseif since < rest + draw then
			-- Drawn back again
			hidden = 1
			drawn = FLAT + (1 - FLAT) * easeInOut((since - rest) / draw)
		elseif since < rest + draw + load then
			-- The next bolt sliding on, coming into view as it does
			local t = (since - rest - draw) / load
			slide = -LOAD_SLIDE * (1 - easeOut(t))
			hidden = 1 - t
		else
			-- Loaded: back as the model has it, and left alone until it shoots
			bow.loosedAt = nil
		end
	end

	local moved = false

	if math.abs(drawn - bow.drawn) > EPSILON then
		bow.drawn = drawn
		local bowString = bow.string
		if bowString.Parent then
			bowString.Size = withAxis(bow.restSize, bow.axis, bow.depth * drawn)
		end
		-- Squashed from the tips' side, which stay where they are: its middle
		-- comes forward by half of what it lost
		local forward = bow.depth * (1 - drawn) / 2
		bow.shift[bowString] = if drawn < 1 then CFrame.new(bow.forward * forward) else nil
		moved = true
	end

	if math.abs(slide - bow.slide) > EPSILON then
		bow.slide = slide
		local shift = if slide ~= 0 then CFrame.new(bow.forward * slide) else nil
		for _, part in bow.bolts do
			bow.shift[part] = shift
		end
		moved = true
	end

	if math.abs(hidden - bow.hidden) > EPSILON then
		bow.hidden = hidden
		for _, part in bow.bolts do
			if part.Parent then
				local rest = bow.restTransparency[part] or 0
				part.Transparency = rest + (1 - rest) * hidden
			end
		end
	end

	return moved
end

return BowRig
