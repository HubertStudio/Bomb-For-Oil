--!nonstrict

--[=[
	Bones dropped by dead zombies, and who has picked them up.

	The drop exists only as a record here. Nothing is built in the world: the
	bone a player walks over is drawn by their own client, and this never sees
	it. What the server owns is the arithmetic -- how much a drop is worth, and
	who got there first.

	One zombie makes one bone, and one player takes it. Every client draws that
	drop, but the first claim to arrive here wins it: the drop is struck from the
	record, everyone else is told who took it so they can watch it go, and a
	later claim for the same id finds nothing and is paid nothing.

	Up to a point: with RewardConfig.MaxOnMap bones already lying about, a kill
	makes no bone of its own. What it is worth goes onto the bone lying nearest
	to where it died, and whoever takes that bone is paid for both. Nothing is
	sent for it -- there is nothing new to draw -- and a pickup still pays out
	exactly what went into that bone, never more than was dropped.

	The client is trusted to say "I walked over drop 41" and not to say how much
	that is worth, or to say it after someone else already has. Both of those are
	decided here.

	A client asks for every bone it has taken at once (CollectRewards, at most
	MAX_BATCH ids a request): a pile the Magnet pass pulls in is one request,
	not one a bone -- each player has 30 requests a second for everything they
	send, their gun's shots included (Aether.Guards), and a bone a request ran
	through them (the user's log, 12-04). CollectReward, one id, still answers.

	How far off a bone is is measured across the ground, as _nearest does: the
	height a drop has here is the one its zombie spawned at (spawn-pad height,
	NPCSystem), not the floor it lies on, which only each client finds -- so a
	bone at the tank, 16 studs over the pads, measured with height in it was
	refused from in front of the player (the user's log, 12-04: "claimed a bone
	38 studs away, limit is 37").
]=]

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local BonesService = shared("BonesService")
local NPCService = shared("NPCService")
local RewardConfig = shared("RewardConfig")
local TotemsService = shared("TotemsService")
local MagnetPassConfig = shared("MagnetPassConfig")
local MagnetPassService = shared("MagnetPassService")

local ns = Net.Server("Rewards")
local rewardDropped = ns:Event("RewardDropped")
local rewardExpired = ns:Event("RewardExpired")
local rewardCollected = ns:Event("RewardCollected")
local collectReward = ns:Rpc("CollectReward")
local collectRewards = ns:Rpc("CollectRewards")

-- Slack on the pickup range when the server checks it.
--
-- The client decides it is close enough and says so, and by the time that
-- arrives the player has moved -- at full sprint, several studs of it. Checking
-- the exact same number the client used would reject honest pickups on latency
-- alone; this is loose enough to allow for the trip and tight enough that a
-- claim from across the map is still refused.
local RANGE_SLACK = 12

-- The most bones one CollectRewards request may claim: the rest of a longer
-- list is not looked at
local MAX_BATCH = 64

local RewardsService = {
	-- [id] = { amount, position, expiresAt }. A drop leaves the table the moment
	-- it is taken, so being in here is what "still available" means.
	_drops = {},
	_nextId = 0,

	-- How many drops are in _drops, against RewardConfig.MaxOnMap
	_count = 0,

	-- Every drop kept on the map till it is taken, none written off (KeepDrops)
	_keep = false,
}

-- How many drops are lying on the map, not yet taken
function RewardsService:GetDropCount(): number
	return self._count
end

--[=[
	The drop lying nearest to `position`, across the ground. Height is left out:
	a drop's is the height its zombie spawned at, not the floor it died on (see
	RewardsController).
]=]
function RewardsService:_nearest(position: Vector3)
	local nearest, nearestDistSq = nil, math.huge

	for _, drop in self._drops do
		local dx, dz = drop.position.X - position.X, drop.position.Z - position.Z
		local distSq = dx * dx + dz * dz
		if distSq < nearestDistSq then
			nearest, nearestDistSq = drop, distSq
		end
	end

	return nearest
end

--[=[
	Records a drop and tells every client to show one -- or, with the map
	already holding RewardConfig.MaxOnMap of them, adds it to the nearest.
]=]
function RewardsService:Drop(position: Vector3, amount: number)
	if amount <= 0 then
		return
	end

	if self._count >= RewardConfig.MaxOnMap then
		local nearest = self:_nearest(position)
		if nearest then
			nearest.amount += amount

			-- It holds this kill now too, so it lasts as long as this kill's own
			-- bone would have
			nearest.expiresAt = os.clock() + RewardConfig.Lifetime
			return
		end
	end

	self._nextId += 1
	local id = self._nextId

	self._drops[id] = {
		amount = amount,
		position = position,

		-- Written off rather than removed on a timer of its own: one sweep over
		-- a handful of records costs less than a task per bone on a night that
		-- drops four hundred of them.
		expiresAt = os.clock() + RewardConfig.Lifetime,
	}
	self._count += 1

	rewardDropped:FireAll(id, position, amount)
end

--[=[
	Drops kept on the map till they are taken, never written off, for as long
	as `keep` holds -- through the tutorial, which waits on the player picking
	its bones up. Let go, those still lying there last a RewardConfig.Lifetime
	from then, as if new.
]=]
function RewardsService:KeepDrops(keep: boolean)
	self._keep = keep
	if keep then
		return
	end
	local expiresAt = os.clock() + RewardConfig.Lifetime
	for _, drop in self._drops do
		drop.expiresAt = expiresAt
	end
end

--[=[
	Clears out drops nobody came for.
]=]
function RewardsService:_sweep()
	if self._keep then
		return
	end
	local now = os.clock()

	for id, drop in self._drops do
		if now >= drop.expiresAt then
			self._drops[id] = nil
			self._count -= 1
			rewardExpired:FireAll(id)
		end
	end
end

function RewardsService:onInit() end

function RewardsService:onStart()
	local npcSystem = NPCService:GetSystem()

	if npcSystem and npcSystem.EnemyDefeated then
		npcSystem.EnemyDefeated:Connect(function(_netId, info)
			local reward = info and info.Reward or 0
			local cframe = info and info.CFrame

			if reward > 0 and typeof(cframe) == "CFrame" then
				-- Where it fell, not where it spawned
				self:Drop(cframe.Position, reward)
			end
		end)
	else
		warn("[Rewards] no NPC system to listen to -- nothing will ever drop")
	end

	-- Where `player` is, and how far off across the ground they may claim a bone
	-- from: near enough to have walked over it -- or, with the Magnet pass, to
	-- have pulled it in (MagnetPassConfig.Range). The client already decided
	-- this; the point of checking again is that the client is the one saying so.
	local function reachOf(player: Player): (BasePart?, number)
		local character = player.Character
		local root = character and character.PrimaryPart
		local range = RewardConfig.PickupRange
		if MagnetPassService:Owns(player) then
			range = math.max(range, MagnetPassConfig.Range)
		end
		return root, range + RANGE_SLACK
	end

	-- Pays `player` for drop `id` if it is still lying there and within `reach`
	-- of `root`, across the ground. Whether it paid, and how far off it was if
	-- that is why not.
	local function claim(player: Player, id: unknown, root: BasePart, reach: number): (boolean, number?)
		local dropId = tonumber(id)
		local drop = dropId and self._drops[dropId]

		if not drop then
			-- Taken by someone else, expired, or never existed. Not worth
			-- complaining about: a client can honestly reach a bone on the same
			-- frame it is written off or claimed by a player standing next to
			-- them, and it has already cleared the bone off its own screen.
			return false
		end

		-- Across the ground: the drop's height is its zombie's spawn height
		local dx = root.Position.X - drop.position.X
		local dz = root.Position.Z - drop.position.Z
		local distance = math.sqrt(dx * dx + dz * dz)
		if distance > reach then
			return false, distance
		end

		-- Struck from the record before anything else, so a second claim landing
		-- in the same frame finds it gone rather than being paid for it too
		self._drops[dropId] = nil
		self._count -= 1

		-- Placed totems add their Bones percent to every pickup. Rounded to the
		-- cent the balance is kept in.
		BonesService:AddBones(player, math.floor(TotemsService:Apply("Bones", drop.amount) * 100) / 100)

		-- Everyone else watches it fly to whoever got it. Not the collector:
		-- their own client took the bone off the ground the moment they touched
		-- it, and is already flying it into them.
		rewardCollected:FireExcept(player, dropId, player)

		return true
	end

	-- One bone
	collectReward:OnRequest(function(user, id)
		local player = toPlayer(user)
		if not player then
			return false
		end
		local root, reach = reachOf(player)
		if not root then
			return false
		end

		local paid = claim(player, id, root, reach)
		return paid
	end)

	-- Every bone a client has taken since it last asked, in one request: how
	-- many were paid for
	collectRewards:OnRequest(function(user, ids)
		local player = toPlayer(user)
		if not player or type(ids) ~= "table" then
			return 0
		end
		local root, reach = reachOf(player)
		if not root then
			return 0
		end

		local paid = 0
		for index = 1, math.min(#ids, MAX_BATCH) do
			if claim(player, ids[index], root, reach) then
				paid += 1
			end
		end
		return paid
	end)

	-- One sweep a second is plenty for something that lives most of a minute
	task.spawn(function()
		while true do
			task.wait(1)
			self:_sweep()
		end
	end)
end

return RewardsService
