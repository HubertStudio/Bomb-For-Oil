--!nonstrict

--[=[
	The Tickets a game pays: the player's own kills this game -- their guns'
	and their defences' (KillsService) -- and the wave the game got to, on a
	gentle log curve, capped at a thousand (TicketRewardConfig).

	What the game is worth to a player so far is on their Player as
	TicketsEarned, kept up to date as it goes, for the respawn window to count
	up to once the game is over (RespawnController).

	It is paid into their Tickets as they leave -- for the lobby, for a new
	game, or closing the game -- while their data can still be written
	(Data:onLeaving), so a Rebuild that carries the game on only makes it
	more. Paid once: what was paid is kept by UserId, so one back in the same
	game and leaving again is paid only what they earned since.
]=]

local Players = game:GetService("Players")

local Data = shared("Data")
local KillsService = shared("KillsService")
local TicketRewardConfig = shared("TicketRewardConfig")

-- Where the saved Tickets are, and where the running amount is shown
local TICKETS_FIELD = "Tickets"
local EARNED_ATTRIBUTE = "TicketsEarned"

-- How often TicketsEarned is brought up to date, in seconds
local REFRESH_INTERVAL = 1

local TicketRewardService = {
	-- [userId] = what has been paid into their Tickets this game
	_paid = {},
}

-- What `kills` and getting to wave `wave` are worth (TicketRewardConfig)
function TicketRewardService.rewardFor(kills: number, wave: number): number
	local config = TicketRewardConfig
	local raw = config.KillsWeight * math.log(1 + math.max(kills, 0) / config.KillsScale)
		+ config.WaveWeight * math.log(1 + math.max(wave, 0) / config.WaveScale)
	return math.clamp(math.floor(raw + 0.5), 0, config.Cap)
end

-- What the player `userId` has earned this game so far
function TicketRewardService:EarnedBy(userId: number): number
	-- The wave on the field, or the last there was: it only ever goes up
	local wave = tonumber(workspace:GetAttribute("Wave")) or 0
	return self.rewardFor(KillsService:GetGameKills(userId), wave)
end

-- Pays `user` what they have earned this game and not been paid yet
function TicketRewardService:_pay(user)
	local userId = user.UserId
	local earned = self:EarnedBy(userId)
	local owed = earned - (self._paid[userId] or 0)
	if owed > 0 and user:add(TICKETS_FIELD, owed) then
		self._paid[userId] = earned
	end
end

function TicketRewardService:onInit()
	-- Leaving: paid while their data can still be written, before it is saved
	Data:onLeaving(function(user)
		self:_pay(user)
	end)

	-- The server shutting down: everyone at once, at the very start, so it is
	-- in their data before the save on the way out reads it (as KillsService)
	game:BindToClose(function()
		for _, player in Players:GetPlayers() do
			local user = Data:get(player.UserId)
			if user then
				self:_pay(user)
			end
		end
	end)
end

function TicketRewardService:onStart()
	task.spawn(function()
		while true do
			for _, player in Players:GetPlayers() do
				local earned = self:EarnedBy(player.UserId)
				if player:GetAttribute(EARNED_ATTRIBUTE) ~= earned then
					player:SetAttribute(EARNED_ATTRIBUTE, earned)
				end
			end
			task.wait(REFRESH_INTERVAL)
		end
	end)
end

return TicketRewardService
