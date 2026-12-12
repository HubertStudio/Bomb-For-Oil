--!strict
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local QuickZone = require(ReplicatedStorage.mylittlepackage.QuickZone)

local DEBUG = true

local BOUNDS_TAG = "PlayBounds" -- tag every part that makes up the legal play area with this
local HACKER_PART_TAG = "HackerPart" -- tag the single part out-of-bounds players get sent to

local OutOfBoundsService = {}

-- Zone.fromTag keeps one Zone per tagged part in sync as parts are added or
-- removed, and bundles them into a single Zones collection. Attaching that
-- collection (rather than each Zone separately) matters: Observer:onExit only
-- fires once an entity has left every zone attached to it, so a player
-- crossing between two adjacent bounds parts is still "inside" the union and
-- won't falsely trip out-of-bounds.
local boundsZones = QuickZone.Zone.fromTag(BOUNDS_TAG)

-- Group.players() tracks each player's HumanoidRootPart automatically,
-- including PlayerAdded/Removing and CharacterAdded -- nothing to wire up here.
local playerGroup = QuickZone.Group.players()

local boundsObserver = QuickZone.Observer.new({
	groups = { playerGroup },
	zones = { boundsZones },
})

-- Only the first tagged part is used; HackerPart is meant to be a single
-- fixed destination, not a pool of spots.
local function getHackerPart(): BasePart?
	local tagged = CollectionService:GetTagged(HACKER_PART_TAG)
	return tagged[1] :: BasePart?
end

local function teleportToHackerPart(player: Player)
	local character = player.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return
	end

	local hackerPart = getHackerPart()
	if not hackerPart then
		warn("[OutOfBounds] no part tagged '" .. HACKER_PART_TAG .. "' -- can't relocate", player.Name)
		return
	end

	-- Stand on top of the part rather than inside it
	hrp.CFrame = CFrame.new(hackerPart.Position + Vector3.new(0, hackerPart.Size.Y / 2 + 3, 0))
end

function onInit()
	-- print(boundsObserver)
	boundsObserver:onPlayerExit(function(player: Player)
		if DEBUG then
			-- print("[OutOfBounds]", player.Name, "left the play area")
		end
		teleportToHackerPart(player)
	end)

	if DEBUG then
		boundsObserver:onPlayerEnter(function(player: Player)
			-- print("[OutOfBounds]", player.Name, "entered the play area")
		end)

		if #CollectionService:GetTagged(BOUNDS_TAG) == 0 then
			warn("[OutOfBounds] no parts tagged '" .. BOUNDS_TAG .. "' -- every player will register as out of bounds")
		end
	end
end

-- print("server")

onInit()

function onStart() end

return OutOfBoundsService
