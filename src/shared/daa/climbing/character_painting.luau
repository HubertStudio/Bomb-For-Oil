--!nocheck
--
-- Server half of the character painting. Drop this in a Script.
--
-- Clients send the dots they painted -- a surface position, the face it landed
-- on, and a colour. They deliberately do NOT send pixels: every client has the
-- same mesh and runs the same deterministic brush, so a dot is all anyone needs
-- to reproduce the identical texels. That keeps a stroke at tens of bytes
-- instead of kilobytes of RGBA.
--
-- This file owns the authoritative history so someone joining midway can be
-- caught up, and fans new dots out to everyone except whoever painted them
-- (they already drew it locally).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Instance names are case sensitive, and this package is named "pigeon" in
-- some places and "Pigeon" in others. Getting it wrong yields forever here,
-- and because only the server creates the PigeonRefs folder, that also hangs
-- every client on WaitForChild("PigeonRefs") -- which looks like broken
-- replication rather than a bad require.
local packages = ReplicatedStorage:WaitForChild("Packages")

local pigeonModule = packages:FindFirstChild("Pigeon")
	or packages:FindFirstChild("pigeon")

assert(
	pigeonModule ~= nil,
	"[Paint] no Pigeon module under ReplicatedStorage.Packages"
)

local Pigeon = require(pigeonModule)

-- Shared with the client painter so the wire layout can't drift between them
local PaintCodec = require(ReplicatedStorage:WaitForChild("CharacterPaintCodec"))

local CARRIER_NAME = "CharacterPaint"

-- A client batches a frame's worth of dots into one message. The gap-filling
-- in the brush can emit up to MAX_STEPS+1 in a frame, so this needs headroom
-- above that -- but not so much that one message can flood everyone.
local MAX_DOTS_PER_MESSAGE = 64

-- Oldest dots are dropped past this. A late joiner then misses the very
-- beginning of the painting, which is a fair trade against unbounded memory.
local MAX_HISTORY = 8000

-- Budget in dots per second per player, refilled continuously. The previous
-- limiter capped *messages* per second and dropped any batch that arrived too
-- soon -- with the client sending one batch per frame, that silently threw
-- away half the painting at 60fps. Limiting the dots themselves, and trimming
-- rather than discarding, means a legitimate stroke always survives intact.
local MAX_DOTS_PER_SECOND = 600

local carrier = Pigeon.new(CARRIER_NAME)

local history = {}
local historyCount = 0

-- What the character was last filled with. Every dot in the history was
-- painted on top of this, so the two together describe the current state.
local baseColour = Color3.fromRGB(255, 255, 255)

-- player -> { tokens, at }. A refilling allowance of dots, so bursts from a
-- fast stroke pass through while a client spamming flat out is still capped.
local budgets = {}

local function takeBudget(player, wanted)
	local now = os.clock()
	local budget = budgets[player]

	if budget == nil then
		budget = { tokens = MAX_DOTS_PER_SECOND, at = now }
		budgets[player] = budget
	end

	budget.tokens = math.min(
		MAX_DOTS_PER_SECOND,
		budget.tokens + (now - budget.at) * MAX_DOTS_PER_SECOND
	)
	budget.at = now

	local granted = math.min(wanted, math.floor(budget.tokens))
	budget.tokens -= granted

	return granted
end

-- The codec already guarantees shape, length, finite positions and a bounded
-- radius -- a malformed payload never decodes at all. Only the face index is
-- left to check, and its real bound is the client's mesh, which the server has
-- no knowledge of; each client range-checks it again before painting.
local function isValidDot(dot)
	local face = dot.face

	return face == math.floor(face) and face >= 1 and dot.radius > 0
end

local function remember(dot)
	historyCount += 1
	history[historyCount] = dot

	if historyCount <= MAX_HISTORY then
		return
	end

	-- Compact by half rather than shifting on every insert
	local kept = {}
	local keptCount = 0

	for index = math.floor(MAX_HISTORY / 2), historyCount do
		keptCount += 1
		kept[keptCount] = history[index]
	end

	history = kept
	historyCount = keptCount
end

carrier:On("Dots", function(player, encoded)
	local dots = PaintCodec.decode(encoded)

	-- decode returns nil for anything malformed, so a hand-crafted payload is
	-- rejected here rather than being inspected field by field
	if dots == nil then
		return
	end

	local count = math.min(#dots, MAX_DOTS_PER_MESSAGE)

	-- Trim to what the budget allows instead of rejecting the batch. Dropping
	-- the whole frame's worth was what made strokes come out full of holes.
	count = takeBudget(player, count)

	if count == 0 then
		return
	end

	local clean = {}
	local cleanCount = 0

	for index = 1, count do
		local dot = dots[index]

		if isValidDot(dot) then
			cleanCount += 1
			clean[cleanCount] = dot
			remember(dot)
		end
	end

	if cleanCount == 0 then
		return
	end

	-- Re-encode rather than forwarding the client's buffer verbatim: the batch
	-- may have been trimmed by the budget, and this way nothing the client sent
	-- reaches anyone else without having gone through decode first.
	local outgoing = PaintCodec.encode(clean)

	if outgoing == nil then
		return
	end

	-- The sender already painted these locally
	carrier:BroadcastExcept({ player }, "Dots", outgoing)
end)

carrier:On("Fill", function(player, colour)
	if typeof(colour) ~= "Color3" then
		return
	end

	-- A fill covers everything before it, so the dots it painted over are dead
	-- weight -- dropping them keeps the history from growing forever and makes
	-- a joining client's catch-up cheap
	baseColour = colour
	history = {}
	historyCount = 0

	carrier:BroadcastExcept({ player }, "Fill", colour)
end)

-- Answered via Call, so a joining client can rebuild the current state: the
-- last fill, then every dot painted since. Dots go as one buffer -- at 21
-- bytes each a full history is well under a megabyte.
carrier:On("History", function(player)
	if historyCount == 0 then
		return baseColour, nil
	end

	return baseColour, PaintCodec.encode(history)
end)

Players.PlayerRemoving:Connect(function(player)
	budgets[player] = nil
end)
