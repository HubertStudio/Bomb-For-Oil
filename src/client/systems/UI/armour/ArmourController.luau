--!nonstrict

--[=[
	The player's armour: the shield and its bar beside the health
	bar, over the hotbar (GameHud.Bottom).

	The bar is measured against the player's own level, not against the last
	tier in the config: at level one it reads 5/5 and sits full, not 5/15. Full
	means the armour you have is intact, which is the thing worth watching -- a
	bar measured against a tier you never bought would sit near-empty all game
	and tell you nothing.

	The ceiling comes off the player's Armour attribute, which
	UpgradeTreeService publishes on join and on every purchase, so this needs
	no request of its own and moves the moment a tier is bought.
]=]

local Players = game:GetService("Players")

local GameHud = shared("GameHud")
local ArmourConfig = shared("ArmourConfig")

local ATTRIBUTE = "Armour"

-- Armour a player is carrying beyond their level's ceiling, if anything ever
-- spends it. Absent today, so the bar reads full at whatever level you own.
local CURRENT_ATTRIBUTE = "ArmourCurrent"

local LocalPlayer = Players.LocalPlayer

local ArmourController = {}

--[=[
	Draws the bar against the player's own ceiling.

	Nothing spends armour yet, so current falls back to the maximum and the bar
	reads full. When something does deplete it, publish ArmourCurrent and this
	starts showing it with no further change.
]=]
function ArmourController:_update()
	local published = LocalPlayer:GetAttribute(ATTRIBUTE)
	local ceiling = if type(published) == "number" then published else ArmourConfig.Init

	local spent = LocalPlayer:GetAttribute(CURRENT_ATTRIBUTE)
	local current = if type(spent) == "number" then math.clamp(spent, 0, ceiling) else ceiling

	self._bottom.setArmour(current, ceiling)
end

function ArmourController:onStart()
	self._bottom = GameHud.get().Bottom
	self:_update()

	-- Set by UpgradeTreeService: seeded on join, rewritten on each purchase
	LocalPlayer:GetAttributeChangedSignal(ATTRIBUTE):Connect(function()
		self:_update()
	end)

	LocalPlayer:GetAttributeChangedSignal(CURRENT_ATTRIBUTE):Connect(function()
		self:_update()
	end)
end

return ArmourController
