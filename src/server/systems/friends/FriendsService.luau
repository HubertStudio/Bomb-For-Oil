--!nonstrict

--[=[
	The friend boost: BOOST_PER_FRIEND percent more tickets (giveTickets) for
	every friend of a player's in the same server -- the lobby's, or a match's
	in the gameplay place (the same file in both) -- shown in the lobby HUD's
	wallet.

	Worked out afresh from the friends in the server whenever someone comes or
	goes -- set, never added onto what was there. It lives in the player's
	data (FriendBoost), which is saved, so it starts each session at nothing
	and goes back to nothing as they leave: added onto as it was, it kept
	whatever friends had once brought, session after session (a player alone
	showing +40%).
]=]

local Players = game:GetService("Players")

local Data = shared("Data")

local FriendsService = {}

local BOOST_PER_FRIEND = 10

-- userId -> { [friendUserId] = true }: the friends of theirs in this server
local _friends: { [number]: { [number]: boolean } } = {}

-- `userId`'s boost, from the friends of theirs in the server now
local function refresh(userId: number)
	local user = Data:get(userId)
	if not user then
		return
	end
	local count = 0
	for _ in _friends[userId] or {} do
		count += 1
	end
	user:set("FriendBoost", count * BOOST_PER_FRIEND)
end

function FriendsService:onUserReady(user)
	local userId = user.UserId
	local player = Players:GetPlayerByUserId(userId)
	if not player then
		return
	end
	-- Nothing carried over from a session before, while the friends here are
	-- looked up
	user:set("FriendBoost", 0)

	task.spawn(function()
		local mine: { [number]: boolean } = {}
		for _, other in Players:GetPlayers() do
			if other.UserId == userId then
				continue
			end
			local ok, isFriend = pcall(player.IsFriendsWith, player, other.UserId)
			if ok and isFriend then
				mine[other.UserId] = true
				-- They have one more friend here too
				if _friends[other.UserId] then
					_friends[other.UserId][userId] = true
					refresh(other.UserId)
				end
			end
		end

		-- Gone while they were looked up: they count for no one
		if not player.Parent then
			for friendId in mine do
				if _friends[friendId] then
					_friends[friendId][userId] = nil
					refresh(friendId)
				end
			end
			return
		end

		_friends[userId] = mine
		refresh(userId)
	end)
end

function FriendsService:onUserLeaving(user)
	local userId = user.UserId
	local mine = _friends[userId]
	_friends[userId] = nil
	-- Saved as nothing: the boost is this server's, not theirs to keep
	user:set("FriendBoost", 0)

	-- Their friends here have one fewer
	for friendId in mine or {} do
		if _friends[friendId] then
			_friends[friendId][userId] = nil
			refresh(friendId)
		end
	end
end

function FriendsService:onInit() end
function FriendsService:onStart() end

return FriendsService
