--!nonstrict

--[=[
	The player's health: the heart and its bar over the hotbar
	(GameHud.Bottom), the lobby's design for it.

	The bar eases to each new health, and a hit leaves a pale trail behind
	the fill that catches up a moment later, so a loss reads as a loss. The
	heart shows how much is left -- full, half, low -- and beats while it is
	low. A hit flashes the screen's edges red, and they beat red with the
	heartbeat while health is low (HurtVignette). Above the bar, in green: the max health the tank class adds, and the
	extra healing a medic in the server gives.

	MaxHealth is read every time rather than cached: the Health perk raises it
	mid-round, and a bar drawn against the old ceiling would show a player at
	full health as partly hurt.
]=]

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local GameHud = shared("GameHud")
local Trove = shared("Trove")
local SoundController = shared("SoundController")
local HurtVignette = shared("HurtVignette")

-- A heartbeat, looping, below LOW_HEALTH of the health bar, until it is back
-- up to LOW_HEALTH_CLEAR -- apart, so health hovering at the mark does not
-- start and stop it over and over
local HEARTBEAT_KEY = "LowHealthHeartbeat"
local HEARTBEAT_VOLUME = 0.8
local LOW_HEALTH = 0.3
local LOW_HEALTH_CLEAR = 0.4

local LocalPlayer = Players.LocalPlayer

local HealthController = {
	_trove = nil,
	-- Stops the heartbeat while it plays (_heartbeat)
	_stopHeartbeat = nil,
	-- The health last seen, so a drop reads as a hit
	_lastHealth = nil,
}

-- The heartbeat on, low, and off again once healed or dead
function HealthController:_heartbeat(humanoid: Humanoid)
	local maximum = humanoid.MaxHealth
	local share = if maximum > 0 then humanoid.Health / maximum else 1
	if humanoid.Health > 0 and share < LOW_HEALTH then
		if not self._stopHeartbeat then
			self._stopHeartbeat = SoundController:Loop(HEARTBEAT_KEY, game:GetService("SoundService"), {
				volume = HEARTBEAT_VOLUME,
			})
			HurtVignette.setLow(true)
		end
	elseif humanoid.Health <= 0 or share >= LOW_HEALTH_CLEAR then
		self:_endHeartbeat()
	end
end

function HealthController:_endHeartbeat()
	local stop = self._stopHeartbeat
	if stop then
		self._stopHeartbeat = nil
		stop()
		HurtVignette.setLow(false)
	end
end

-- What the class and a medic add, in a few words: "+20 HP · +2 regen"
local function bonusText(): string
	local parts = {}
	-- The max health the tank class adds, as UpgradeTreeService publishes it
	local healthBonus = LocalPlayer:GetAttribute("ClassHealthBonus")
	if type(healthBonus) == "number" and healthBonus > 0 then
		table.insert(parts, ("+%d HP"):format(healthBonus))
	end
	-- The extra healing a medic in the server gives, as ClassService publishes it
	local medicRegen = workspace:GetAttribute("MedicRegen")
	if type(medicRegen) == "number" and medicRegen > 0 then
		table.insert(parts, ("+%s regen"):format(tostring(medicRegen)))
	end
	return table.concat(parts, " · ")
end

-- Puts the bar where the humanoid is
function HealthController:_update(humanoid: Humanoid)
	-- A hit: less health than last time
	local health = humanoid.Health
	local last = self._lastHealth
	if last and health < last then
		HurtVignette.hurt(last - health, humanoid.MaxHealth, humanoid.Parent)
	end
	self._lastHealth = health

	self:_heartbeat(humanoid)
	-- Rounded, not truncated (in setHealth): 99.6 health reads as 100, and a
	-- player on the last sliver of a hit point does not see 0 while standing
	self._bottom.setHealth(humanoid.Health, humanoid.MaxHealth, bonusText())
end

-- Follows one character until it is replaced
function HealthController:_watch(character: Model)
	if self._trove then
		self._trove:Destroy()
	end
	-- The last one's heartbeat is not this one's
	self:_endHeartbeat()

	self._trove = Trove.new()

	local humanoid = character:FindFirstChildOfClass("Humanoid")
		or character:WaitForChild("Humanoid", 10)

	if not humanoid then
		warn("[Health] character has no Humanoid -- the bar will not track it")
		return
	end

	-- A fresh character starts at full: no drain from wherever the last one died,
	-- and no hit read off the change
	self._bottom.resetHealth()
	self._lastHealth = nil
	self._bottom.showVitals(true)
	self:_update(humanoid)

	self._trove:Connect(humanoid.HealthChanged, function()
		self:_update(humanoid)
	end)

	-- The perk moves the ceiling without touching Health, which HealthChanged
	-- does not report -- and the bar is a fraction of the ceiling
	self._trove:Connect(humanoid:GetPropertyChangedSignal("MaxHealth"), function()
		self:_update(humanoid)
	end)

	-- A medic joining or leaving changes the bonus without touching health
	self._trove:Connect(workspace:GetAttributeChangedSignal("MedicRegen"), function()
		self:_update(humanoid)
	end)

	self._trove:Connect(LocalPlayer:GetAttributeChangedSignal("ClassHealthBonus"), function()
		self:_update(humanoid)
	end)
end

--[=[
	Hides Roblox's own health display.

	Two health bars on one screen is one too many, and the built-in one appears
	unbidden the moment a player is hurt -- which is exactly when this bar is
	worth looking at.

	Retried rather than called once: SetCoreGuiEnabled throws while the CoreGui
	is still starting up, and this controller runs early enough to hit that.
]=]
function HealthController:_hideRobloxHealth()
	task.spawn(function()
		for _ = 1, 10 do
			local ok = pcall(function()
				StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
			end)

			if ok then
				return
			end

			task.wait(0.5)
		end

		warn("[Health] could not hide the Roblox health display")
	end)
end

function HealthController:onStart()
	self:_hideRobloxHealth()

	self._bottom = GameHud.get().Bottom

	if LocalPlayer.Character then
		self:_watch(LocalPlayer.Character)
	end

	LocalPlayer.CharacterAdded:Connect(function(character)
		self:_watch(character)
	end)
end

return HealthController
