--!nonstrict

--[=[
	Armour: the damage a player soaks before it reaches their health.

	A pool, not a discount. A hit spends armour first and only what is left over
	comes off health, so armour is worth exactly its number in hit points -- and
	it comes back, which health does not. That is what makes it a different thing
	to buy rather than a smaller Health perk.

	The ceiling is the Armour perk's value, published by UpgradeTreeService as an
	attribute. What is left of it is published here as ArmourCurrent, which is
	what the armour bar draws.

	Regeneration is on a quiet timer rather than a cooldown from the last regen:
	being hit pushes the timer out, so armour comes back for a player who has
	broken off and not for one who is still standing in the fight.
]=]

local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")

local ArmourConfig = shared("ArmourConfig")

local CEILING_ATTRIBUTE = "Armour"
local CURRENT_ATTRIBUTE = "ArmourCurrent"

local ArmourService = {
	-- [player] = armour remaining
	_current = {},
	-- [player] = os.clock() when they were last hit
	_lastHit = {},
}

--[=[
	The most armour this player can hold: whatever their perk level grants.
]=]
function ArmourService:GetCeiling(player: Player): number
	local published = player:GetAttribute(CEILING_ATTRIBUTE)

	return if type(published) == "number" then published else 0
end

function ArmourService:GetCurrent(player: Player): number
	return self._current[player] or 0
end

function ArmourService:_publish(player: Player, value: number)
	self._current[player] = value

	if player.Parent then
		player:SetAttribute(CURRENT_ATTRIBUTE, value)
	end
end

--[=[
	Fills a player's armour to their ceiling.

	Used when they spawn and when they buy a tier -- a fresh set of plates,
	rather than making them wait out the regen delay for armour they just paid
	for.
]=]
function ArmourService:Refill(player: Player)
	self:_publish(player, self:GetCeiling(player))
end

--[=[
	Spends armour on a hit and reports what still has to come off health.

	@return the damage left over once armour has taken its share
]=]
function ArmourService:Absorb(player: Player, damage: number): number
	if damage <= 0 then
		return damage
	end

	-- Any hit resets the quiet timer, including one armour soaks entirely: being
	-- shot at is being in the fight, whether or not it got through
	self._lastHit[player] = os.clock()

	local armour = self:GetCurrent(player)
	if armour <= 0 then
		return damage
	end

	local absorbed = math.min(armour, damage)
	self:_publish(player, armour - absorbed)

	return damage - absorbed
end

--[=[
	Gives armour back to anyone who has been left alone long enough.
]=]
function ArmourService:_regenerate(dt: number)
	local now = os.clock()

	for _, player in Players:GetPlayers() do
		local ceiling = self:GetCeiling(player)
		local current = self._current[player]

		if current and current < ceiling then
			local quietFor = now - (self._lastHit[player] or 0)

			if quietFor >= ArmourConfig.RegenDelay then
				self:_publish(player, math.min(ceiling, current + ArmourConfig.RegenRate * dt))
			end
		end
	end
end

function ArmourService:onInit()
	local function track(player: Player)
		self:Refill(player)

		-- Nothing carried over from the last life: a fresh character gets a
		-- fresh set of plates
		player.CharacterAdded:Connect(function()
			self._lastHit[player] = nil
			self:Refill(player)
		end)

		-- Buying a tier raises the ceiling; give the new plates on the spot
		player:GetAttributeChangedSignal(CEILING_ATTRIBUTE):Connect(function()
			self:Refill(player)
		end)
	end

	for _, player in Players:GetPlayers() do
		track(player)
	end

	Players.PlayerAdded:Connect(track)

	Players.PlayerRemoving:Connect(function(player)
		self._current[player] = nil
		self._lastHit[player] = nil
	end)
end

function ArmourService:onStart()
	RunService.Heartbeat:Connect(Profiler.wrap("Armour", function(dt)
		self:_regenerate(dt)
	end))
end

return ArmourService
