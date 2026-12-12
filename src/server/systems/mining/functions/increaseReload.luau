--!nonstrict

-- BombReload upgrades from the tree.
--
-- Read BombPowerConfig before, and wrote the power tables: buying reload raised
-- the power level, charged power's price, and set the player's bomb power to
-- power's amount. The two upgrades could not both be levelled, because they were
-- the same number.

local toPlayer = shared("toPlayer")
local Net = shared("Net")
local nsBombs = Net.Server("BombsIncrease")
local increaseReload = nsBombs:Rpc("IncreaseReload")

local canUpgradeTree = shared("canUpgradeTree")
local BonesService = shared("BonesService")

local BombReloadConfig = shared("BombReloadConfig")
local Meteor = shared("Meteor")
local bombReload = shared("bombReload")

return function(self)
	increaseReload:OnRequest(function(user, id)
		-- The Player instance behind the request: Net hands the callback a
		-- wrapped user, and everything keyed by player uses the raw one
		local player = toPlayer(user)
		if not player then
			return false
		end

		local wanted = BombReloadConfig.Dictionary[id]
		if not wanted then
			warn(("[BombReload] no level for perk %q -- BombReloadConfig.Dictionary has no entry")
				:format(tostring(id)))
			return false
		end

		if not canUpgradeTree(self._playerReloadLevels[player] or 0, wanted, BombReloadConfig.MaxLevel) then
			return false
		end

		local tier = BombReloadConfig.Capacity[wanted]

		-- Charged before anything is applied, and by the same call that tests the
		-- balance, so two purchases in one moment cannot both go through on one payment
		if tier.price > 0 and not BonesService:SpendBones(player, tier.price) then
			return false
		end

		self._playerReloadLevels[player] = wanted
		self._playerReload[player] = tier.amount

		-- Published, so whatever times the throw can read it off the player
		if player.Parent then
			player:SetAttribute("BombReload", tier.amount)
		end

		-- Announced on the server as well as the client, because Meteor is a
		-- local bus on each side: a client Fire never reaches a server
		-- Subscribe. The bomb's own throttle lives server-side, so it has to be
		-- told here.
		--
		-- (player, seconds) on both sides, so one handler shape works wherever
		-- it is written. The seconds are the finished wait for the bomb this
		-- player is carrying, using the reduction just applied rather than the
		-- attribute, which may not have replicated yet.
		Meteor:Fire("BombReload", player, bombReload(player, nil, tier.amount))

		return self._playerReload[player]
	end)
end
