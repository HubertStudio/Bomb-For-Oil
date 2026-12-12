--!nonstrict

local Players = game:GetService("Players")

local Data = shared("Data")

local FriendsService = {}

-- userId → { [friendUserId]: true }  — built on each join, cleared on leave
local _friends: { [number]: { [number]: boolean } } = {}

local BOOST_PER_FRIEND = 10

local function applyBoostDelta(userId: number, delta: number)
	local user = Data:get(userId)
	if not user then return end
	local current = user:get("FriendBoost") or 0
	user:set("FriendBoost", math.max(0, current + delta))
end

function FriendsService:onUserReady(user)
	local userId = user.UserId
	local player = Players:GetPlayerByUserId(userId)
	if not player then return end

	task.spawn(function()
		local myFriends: { [number]: boolean } = {}

		for _, other in Players:GetPlayers() do
			if other.UserId == userId then continue end

			local ok, isFriend = pcall(function()
				return player:IsFriendsWith(other.UserId)
			end)

			if ok and isFriend then
				myFriends[other.UserId] = true

				-- Also record the reverse so the friend knows about us
				if _friends[other.UserId] then
					_friends[other.UserId][userId] = true
				end

				-- Give the existing friend +10%
				applyBoostDelta(other.UserId, BOOST_PER_FRIEND)
			end
		end

		_friends[userId] = myFriends

		-- Set this player's own boost based on how many friends are already in
		local count = 0
		for _ in myFriends do count += 1 end
		local current = user:get("FriendBoost") or 0
		user:set("FriendBoost", current + count * BOOST_PER_FRIEND)
	end)
end

function FriendsService:onUserLeaving(user)
	local userId = user.UserId
	local myFriends = _friends[userId]
	if not myFriends then return end

	for friendId in myFriends do
		-- Remove the reverse entry
		if _friends[friendId] then
			_friends[friendId][userId] = nil
		end
		-- Give the friend -10%
		applyBoostDelta(friendId, -BOOST_PER_FRIEND)
	end

	_friends[userId] = nil
end

function FriendsService:onInit() end
function FriendsService:onStart() end

return FriendsService
