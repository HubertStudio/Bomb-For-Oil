--!nonstrict

local Players = game:GetService("Players")

local Signal = shared("Signal")
local Users = shared("Data")

-- The balance, mirrored onto the Player so anything can read it without going
-- through this service -- the perk tree's own affordability check, a billboard,
-- any client UI. Written on every change, and present from the moment a player
-- joins so nothing ever reads it as nil.
local ATTRIBUTE = "Bones"

local BonesService = {
	_bones = {}, -- money made from selling petrol this session
}

BonesService.onBonesChanged = Signal.new()
BonesService.onBonesPlayerChanged = Signal.new()

function BonesService:GetBones()
	return self._bones
end

function BonesService:GetPlayerBones(player)
	return self._bones[player]
end

function BonesService:Observe(callback: (number) -> ())
	callback(self._bones)
	local connection = self.onBonesChanged:Connect(callback)
	return function()
		connection:Disconnect()
	end
end

function BonesService:ObservePlayerBones(player, callback: (number) -> ())
	callback(self._bones[player])
	local connection = self.onBonesPlayerChanged:Connect(function(changedPlayer, value)
		if changedPlayer == player then
			callback(value)
		end
	end)
	return function()
		connection:Disconnect()
	end
end

--[=[
	The one place a balance changes.

	Everything that moves bones goes through here, so mirroring the attribute
	here is what keeps it true: there is no path that changes the number without
	the attribute following it.
]=]
function BonesService:_setBones(player, value)
	local amount = math.floor(value * 100) / 100

	self._bones[player] = amount
	self.onBonesChanged:Fire(amount)
	self.onBonesPlayerChanged:Fire(player, amount)

	-- Not while they are on their way out: setting an attribute on a Player that
	-- has left throws, and a bone collected as someone leaves would take the
	-- payout down with it
	if player.Parent then
		player:SetAttribute(ATTRIBUTE, amount)
	end
end

function BonesService:AddBones(player, amount)
	if amount <= 0 then
		return
	end

	-- Defaulted, not assumed. A balance exists from onReady onward and is
	-- cleared on leaving, so a payout that lands in either gap -- a bone
	-- collected on the way out, a reward paid before data is ready -- would
	-- otherwise be arithmetic on nil, thrown from inside whatever was paying.
	self:_setBones(player, (self._bones[player] or 0) + amount)
end

function BonesService:SpendBones(player, amount)
	local balance = self._bones[player] or 0

	if amount <= 0 or amount > balance then
		return false
	end

	self:_setBones(player, balance - amount)
	return true
end

function BonesService:onInit()
	-- Present before anything can ask for it. onReady is a round trip away --
	-- data has to load first -- and a client that reads the attribute in that
	-- window would see nil and decide the player cannot afford anything.
	local function ensureAttribute(player: Player)
		if player:GetAttribute(ATTRIBUTE) == nil then
			player:SetAttribute(ATTRIBUTE, 0)
		end
	end

	for _, player in Players:GetPlayers() do
		ensureAttribute(player)
	end

	Players.PlayerAdded:Connect(ensureAttribute)

	Users:onReady(function(player)
		local rawPlayer = player:getInstance()
		-- Every run starts with none: bones are earned from zombies at night
		
		
		self:_setBones(rawPlayer, 0)
	
	end)

	Users:onLeaving(function(player)
		local rawPlayer = player:getInstance()
		self._bones[rawPlayer] = nil
	end)
end

function BonesService:onStart()
end

return BonesService
