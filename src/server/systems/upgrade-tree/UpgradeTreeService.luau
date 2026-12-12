--!nonstrict

--[=[
	The perk tree: what each player has bought, and what it does for them.

	Levels live here rather than in each system because a perk is a property of
	the player, not of the thing it affects -- and because the tree needs one
	place to answer "what level is this player's Armour" without asking eight
	different services.

	Every value is also published as an attribute on the Player. That is the
	integration point for everything else: the blaster reads BulletPower off the
	shooter rather than calling in here, damage reads Armour off the victim, and
	the client can show either without a request. Three of them additionally set
	a Humanoid property, since Roblox owns those.
]=]

local Players = game:GetService("Players")
local ClassService = shared("ClassService")
local SpeedPassService = shared("SpeedPassService")
local SpeedPassConfig = shared("SpeedPassConfig")

local BarrelService = shared("BarrelService")
local MiningService = shared("MiningService")

local increaseBulletPower = shared("increaseBulletPower")
local increaseGunTier = shared("increaseGunTier")
local increaseArmour = shared("increaseArmour")
local increaseTothemBoost = shared("increaseTothemBoost")
local increaseClassBoost = shared("increaseClassBoost")
local increaseSpeed = shared("increaseSpeed")
local increaseHealth = shared("increaseHealth")
local increaseJump = shared("increaseJump")

local BulletPowerConfig = shared("BulletPowerConfig")
local GunTierConfig = shared("GunTierConfig")
local ArmourConfig = shared("ArmourConfig")
local TothemBoostConfig = shared("TothemBoostConfig")
local ClassBoostConfig = shared("ClassBoostConfig")
local SpeedConfig = shared("SpeedConfig")
local HealthConfig = shared("HealthConfig")
local JumpConfig = shared("JumpConfig")

-- The unupgraded value of each perk, seeded on join so nothing ever reads one
-- of these attributes as nil
local PERK_CONFIGS = {
	BulletPower = BulletPowerConfig,
	GunTier = GunTierConfig,
	Armour = ArmourConfig,
	TothemBoost = TothemBoostConfig,
	ClassBoost = ClassBoostConfig,
	Speed = SpeedConfig,
	Health = HealthConfig,
	Jump = JumpConfig,
}

-- Perks Roblox owns the state for. The rest are numbers other systems read.
local HUMANOID_PROPERTY = {
	Speed = "WalkSpeed",
	Health = "MaxHealth",
	Jump = "JumpPower",
}

local UpgradeTreeService = {
	-- [player] = { [perk] = level }
	_levels = {},
	-- [player] = { [perk] = amount }
	_values = {},
}

--[=[
	This player's levels, created on first use.
]=]
function UpgradeTreeService:GetLevels(player)
	local levels = self._levels[player]

	if not levels then
		levels = {}
		self._levels[player] = levels
	end

	return levels
end

function UpgradeTreeService:GetLevel(player, perk: string): number
	return self:GetLevels(player)[perk] or 0
end

--[=[
	What a perk is currently worth for this player, upgraded or not.
]=]
function UpgradeTreeService:GetValue(player, perk: string): number
	local values = self._values[player]
	local value = values and values[perk]

	if value ~= nil then
		return value
	end

	local config = PERK_CONFIGS[perk]

	return config and config.Init or 0
end

--[=[
	Records a value and puts it where the rest of the game can see it.
]=]
function UpgradeTreeService:SetValue(player, perk: string, amount: number)
	local values = self._values[player]

	if not values then
		values = {}
		self._values[player] = values
	end

	values[perk] = amount

	if player.Parent then
		player:SetAttribute(perk, amount)
	end

	self:_applyToCharacter(player, perk, amount)
end

--[=[
	Pushes the perks Roblox owns onto the live character.

	Health raises the ceiling and gives the difference, rather than refilling: an
	upgrade bought mid-fight should not double as a heal, but it should not leave
	the player at the same health with a longer bar either.
]=]
function UpgradeTreeService:_applyToCharacter(player, perk: string, amount: number)
	local property = HUMANOID_PROPERTY[perk]
	if not property then
		return
	end

	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	if perk == "Health" then
		-- The tank class multiplies the ceiling the perk sets
		local base = amount
		amount *= ClassService:GetMultiplier(player, "Health")

		-- What the class added, for the health bar to show. Nil when it added
		-- nothing, so only a tank sees it.
		local bonus = math.floor(amount - base + 0.5)
		player:SetAttribute("ClassHealthBonus", if bonus > 0 then bonus else nil)

		local gained = amount - humanoid.MaxHealth

		humanoid.MaxHealth = amount

		if gained > 0 then
			humanoid.Health += gained
		end
	elseif perk == "Jump" then
		-- JumpPower is ignored unless the humanoid is using it rather than
		-- JumpHeight, which is the default on newer rigs
		humanoid.UseJumpPower = true
		humanoid.JumpPower = amount
	else
		-- The 2x Speed pass doubles the base under the perk's speed, and the
		-- athletic class multiplies the speed the two make
		if perk == "Speed" then
			amount = (amount + SpeedPassService:BaseBonus(player)) * ClassService:GetMultiplier(player, "Speed")
		end

		humanoid[property] = amount
	end
end

--[=[
	Re-applies everything to a freshly spawned character.

	A new character is a new Humanoid with default WalkSpeed, MaxHealth and
	JumpPower, so without this a player loses every stat perk the moment they
	respawn -- bought and paid for, and gone.
]=]
function UpgradeTreeService:_restore(player)
	for perk in PERK_CONFIGS do
		local value = self:GetValue(player, perk)

		if player.Parent then
			player:SetAttribute(perk, value)
		end

		self:_applyToCharacter(player, perk, value)
	end
end

function UpgradeTreeService:onInit()
	local function track(player: Player)
		self:_restore(player)
		player.CharacterAdded:Connect(function()
			-- The Humanoid is not always there on the same frame the character is
			task.defer(function()
				self:_restore(player)
			end)
		end)

		-- The 2x Speed pass, bought while playing: faster from that moment
		player:GetAttributeChangedSignal(SpeedPassConfig.Attribute):Connect(function()
			self:_applyToCharacter(player, "Speed", self:GetValue(player, "Speed"))
		end)
	end

	for _, player in Players:GetPlayers() do
		track(player)
	end

	Players.PlayerAdded:Connect(track)

	-- A class only becomes known once data loads, after the perks were first
	-- applied on join -- so apply them again with the class bonus included
	ClassService.ClassChanged:Connect(function(player)
		self:_restore(player)
	end)

	Players.PlayerRemoving:Connect(function(player)
		self._levels[player] = nil
		self._values[player] = nil
	end)
end

function UpgradeTreeService:onStart()
	-- Site equipment: shared by everyone, upgraded from the tree
	BarrelService:IncreaseBarrels()
	BarrelService:IncreaseBarrelReload()
	MiningService:IncreasePower()
	MiningService:IncreaseReload()

	-- Carried by the player
	increaseBulletPower(self)
	increaseGunTier(self)
	increaseArmour(self)
	increaseTothemBoost(self)
	increaseClassBoost(self)
	increaseSpeed(self)
	increaseHealth(self)
	increaseJump(self)
end

return UpgradeTreeService
