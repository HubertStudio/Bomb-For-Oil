--!nonstrict

--[=[
	Publishes who owns the game pass `passId` on each Player as `attribute`,
	true once owned. Roblox is asked as each player joins, a failed ask tried
	again a few times, and it is set the moment one buys the pass in this
	game. Only the server writes it, so a client setting it on its own copy
	gets nothing the server decides.

	Kept for the session only, never saved, so a free trial of the pass works
	for as long as Roblox says it is owned. `label` names the pass in the
	warning when asking keeps failing.

	Shared by the passes that are a Player attribute and nothing more: the
	Tier V Pass (GunTierPassService), the Magnet (MagnetPassService), Infinite
	Ammo (InfiniteAmmoPassService), 2x Speed (SpeedPassService), No Barrel
	Fill (NoBarrelFillPassService) and 2x Bullet Damage
	(DoubleDamagePassService).
]=]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

-- Ownership is asked of Roblox over the web: a failed ask is tried again this
-- many times, this many seconds apart, before the pass is taken as not owned
local LOOKUP_TRIES = 3
local LOOKUP_RETRY = 5

return function(passId: number, attribute: string, label: string)
	local function lookUp(player: Player)
		for try = 1, LOOKUP_TRIES do
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
			end)
			if ok then
				if owns and player.Parent then
					player:SetAttribute(attribute, true)
				end
				return
			end
			if try < LOOKUP_TRIES then
				task.wait(LOOKUP_RETRY)
			else
				warn(("[%s] could not look up %s's pass: %s"):format(label, player.Name, tostring(owns)))
			end
		end
	end

	Players.PlayerAdded:Connect(function(player)
		task.spawn(lookUp, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(lookUp, player)
	end

	-- Bought in this game: theirs from now on
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, boughtId, purchased)
		if purchased and boughtId == passId then
			player:SetAttribute(attribute, true)
		end
	end)
end
