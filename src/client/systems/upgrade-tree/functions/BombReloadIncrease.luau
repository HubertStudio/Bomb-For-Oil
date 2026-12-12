--!nonstrict

-- BombReload upgrades from the tree. The flow is shared -- see purchasePerk -- so this
-- is only which prices to read and which RPC applies them.

local Players = game:GetService("Players")

local Net = shared("Net")
local Meteor = shared("Meteor")
local bombReload = shared("bombReload")
local purchasePerk = shared("purchasePerk")
local BombReloadConfig = shared("BombReloadConfig")

local ns = Net.Client("BombsIncrease")

local spec = {
	config = BombReloadConfig,
	request = ns:Rpc("IncreaseReload"),
	label = "BombReload",
}

return function(id, element)
	purchasePerk(spec, id, element, function(reduction)
		-- The finished wait in seconds, not the percentage: the bomb code wants
		-- a cadence, and working it out here means one place applies the floor
		-- and the clamp rather than every listener repeating them.
		--
		-- Measured against the bomb in hand, and using the reduction the server
		-- just returned rather than the attribute -- the reply beats the
		-- attribute's replication often enough to announce the old value.
		local seconds = bombReload(Players.LocalPlayer, nil, reduction)

		-- (player, seconds), matching what the server fires on its own bus, so a
		-- listener written once works on either side
		Meteor:Fire("BombReload", Players.LocalPlayer, seconds)
	end)
end
