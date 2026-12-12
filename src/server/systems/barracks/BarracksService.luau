--!nonstrict
--[[
	The Barracks' boosts (the user, 12-06; BarracksBoostConfig): a player raises one of their defences' boost by a
	level at a time, up to MaxBoost, for Tickets, saved in their data (BarracksBoost/<defence id>, Schema.luau).
	The client asks with the Barracks Rpc "Boost" and the defence's id (BarracksController); the server checks the
	defence, the level and the price itself, and takes the tickets and raises the level together or not at all.
]]

local Net = shared("Net")
local BarracksBoostConfig = shared("BarracksBoostConfig")

local ns = Net.Server("Barracks")
local boostRpc = ns:Rpc("Boost")

local BarracksService = {}

function BarracksService:onInit() end

function BarracksService:onStart()
	boostRpc:OnRequest(function(user, defenceId)
		-- Net hands over the player's data user (Aether's resolver), or the bare Player while their save is still
		-- loading: turned down then, as a request for anything but a known defence is
		if type(user) ~= "table" or type(defenceId) ~= "string" or not BarracksBoostConfig.get(defenceId) then
			return false
		end

		local key = BarracksBoostConfig.DataKey .. "/" .. defenceId
		local boost = user:get(key)
		if type(boost) ~= "number" or boost >= BarracksBoostConfig.MaxBoost then
			return false
		end

		local price = BarracksBoostConfig.price(defenceId, boost + 1)
		local tickets = user:get("Tickets")
		if not price or type(tickets) ~= "number" or tickets < price then
			return false
		end

		-- The tickets and the level together, or neither
		return user:transaction(function(tx)
			assert(tx:take("Tickets", price), "not enough tickets")
			assert(tx:set(key, boost + 1), "boost level refused")
		end)
	end)
end

return BarracksService
