--!nonstrict

--[=[
	Zombie kills, per player, for the leaderboard: every zombie that dies to a
	player's own gun -- the blaster or the Tesla gun -- or to a defence they
	placed is theirs.

	Who is owed a kill comes with the killing blow (NPCSystem:RegisterDamage's
	killer), as a UserId on EnemyDefeated. They are counted here as they come,
	and added to the Kills field of the player's data only once, as their
	session ends -- when they leave, or the server shuts down -- rather than
	written on every kill: a night is hundreds of them, and each write would be
	one more change sent down to the client.
]=]

local Players = game:GetService("Players")

local Data = shared("Data")
local NPCService = shared("NPCService")

-- The field in the player's data the kills go into
local KILLS_FIELD = "Kills"

-- Longest onStart waits for the NPC system to be up, in seconds
local SYSTEM_WAIT = 10

local KillsService = {
	-- [userId] = kills this session not yet added to the player's data
	_pending = {},
	-- [userId] = every kill this game, never cleared, so one back in the same
	-- game carries on from it: what the game's Tickets are worked out from
	-- (TicketRewardService)
	_gameKills = {},
}

-- What `user` is owed, added to their data and cleared
function KillsService:_save(user)
	local userId = user.UserId
	local count = self._pending[userId]
	self._pending[userId] = nil
	if count and count > 0 then
		user:add(KILLS_FIELD, count)
	end
end

-- How many zombies `player` has killed this session that are not in their data
-- yet: what a live count -- a leaderboard's -- adds to the saved one
function KillsService:GetPending(player: Player): number
	return self._pending[player.UserId] or 0
end

-- How many zombies the player `userId` has killed this game, all told
function KillsService:GetGameKills(userId: number): number
	return self._gameKills[userId] or 0
end

--[=[
	The player `userId`'s kills so far left out of the game's Tickets: the
	tutorial that follows the cutscene on the same server (CutsceneService) is
	where their game starts, as it did when the cutscene was a place of its
	own, paying no Tickets. Their kills still count for the leaderboard.
]=]
function KillsService:ClearGameKills(userId: number)
	self._gameKills[userId] = nil
end

function KillsService:onInit()
	-- Leaving: added while their data can still be written, before it is saved
	-- and let go
	Data:onLeaving(function(user)
		self:_save(user)
	end)

	-- Whatever is left of someone gone -- one whose data never loaded, so
	-- there was nothing to add it to -- once the leaving has run
	Players.PlayerRemoving:Connect(function(player)
		task.defer(function()
			self._pending[player.UserId] = nil
		end)
	end)

	-- The server shutting down: everyone's at once, at the very start, so it
	-- is in their data before the save on the way out reads it
	game:BindToClose(function()
		for userId in self._pending do
			local user = Data:get(userId)
			if user then
				self:_save(user)
			end
		end
		table.clear(self._pending)
	end)
end

function KillsService:onStart()
	-- NPCService puts its system in place as it starts
	local npcSystem = NPCService:GetSystem()
	local deadline = os.clock() + SYSTEM_WAIT
	while not (npcSystem and npcSystem.EnemyDefeated) and os.clock() < deadline do
		task.wait(0.1)
		npcSystem = NPCService:GetSystem()
	end
	if not (npcSystem and npcSystem.EnemyDefeated) then
		warn("[Kills] no NPC system to listen to -- no kill will be counted")
		return
	end

	npcSystem.EnemyDefeated:Connect(function(_netId, info)
		local killerId = info and info.KillerId
		-- Only for someone still here: one who has gone has nowhere to keep it
		if type(killerId) == "number" and Players:GetPlayerByUserId(killerId) then
			self._pending[killerId] = (self._pending[killerId] or 0) + 1
			self._gameKills[killerId] = (self._gameKills[killerId] or 0) + 1
		end
	end)
end

return KillsService
