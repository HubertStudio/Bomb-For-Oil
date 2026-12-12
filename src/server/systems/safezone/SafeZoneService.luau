--!nonstrict

--[=[
	Safe zones. A model tagged SAFE_ZONE holds a block, and that block is the
	zone: a player standing in it is left alone by the zombies -- not chased,
	not attacked, not caught in their blasts -- for as long as they stay
	inside. Out of it again, they are fair game.

	QuickZone works out who is inside, the way the lobby rooms do. A player
	inside carries InSafeZone = true: the zombies leave whoever has it out of
	the players they look at (NPCSystem), and every client sees it as well, so
	the zombies there do not turn to face them either (BaseRenderer).
]=]

local QuickZone = shared("QuickZone")
local Observers = shared("Observers")

local TAG = "SAFE_ZONE"
local ATTRIBUTE = "InSafeZone"

-- How often, a second, who is inside is checked, and how far a player has to
-- move before they are looked at again
local UPDATE_RATE = 20
local PRECISION = 0.5

local SafeZoneService = {}

--[=[
	The block a safe zone is measured by: its model's PrimaryPart, else the
	biggest part in it -- or the tagged instance itself, when that is the part
]=]
local function zonePart(instance: Instance): BasePart?
	if instance:IsA("BasePart") then
		return instance
	end
	if instance:IsA("Model") and instance.PrimaryPart then
		return instance.PrimaryPart
	end

	local biggest, biggestVolume = nil, 0
	for _, descendant in instance:GetDescendants() do
		if descendant:IsA("BasePart") then
			local size = descendant.Size
			local volume = size.X * size.Y * size.Z
			if volume > biggestVolume then
				biggest, biggestVolume = descendant, volume
			end
		end
	end
	return biggest
end

function SafeZoneService:onStart()
	-- One observer over every safe zone, so stepping from one into another
	-- that overlaps it never counts as having left
	local observer = QuickZone.Observer.new({
		groups = { QuickZone.Group.players() },
		zones = {},
		updateRate = UPDATE_RATE,
		precision = PRECISION,
	})

	-- A respawn is a way out and back in: QuickZone drops the old character
	-- (its exit) and picks up the new one where it stands
	observer:onPlayerEnter(function(player)
		player:SetAttribute(ATTRIBUTE, true)
	end)
	observer:onPlayerExit(function(player)
		player:SetAttribute(ATTRIBUTE, nil)
	end)

	Observers.observeTag(TAG, function(instance)
		local part = zonePart(instance)
		if not part then
			warn(("SafeZoneService: %s has no part to make a safe zone from"):format(instance:GetFullName()))
			return nil
		end

		local zone = QuickZone.Zone.fromPart(part)
		observer:attach(zone)

		return function()
			observer:detach(zone)
			zone:destroy()
		end
	end, { workspace })
end

return SafeZoneService
