--!nonstrict

--[=[
	The bar that fills while a player stands at the tank filling a barrel:
	"FILLING BARREL", among the actions over the hotbar (GameHud.Bottom).

	Purely a readout. The wait itself is the server's: it holds the player still
	and only answers the pickup request when the fill is done, so this bar is
	timed to the same duration but never decides anything. If the server refuses
	the pickup the bar is cleared without filling, which is the honest picture --
	nothing was filled.
]=]

local Players = game:GetService("Players")

local GameHud = shared("GameHud")
local Meteor = shared("Meteor")
local BarrelReloadConfig = shared("BarrelReloadConfig")
local NoBarrelFillPassConfig = shared("NoBarrelFillPassConfig")

local BarrelReloadController = {}

--[=[
	How long this player's fill will take: their own Barrel Reload, which the
	server publishes on them (BarrelService), so the bar matches what they have
	bought. Zero is a real length -- the last upgrade fills instantly, and the
	No Barrel Fill pass fills nothing at all.
]=]
function BarrelReloadController:_duration(): number
	if Players.LocalPlayer:GetAttribute(NoBarrelFillPassConfig.Attribute) == true then
		return 0
	end

	local published = Players.LocalPlayer:GetAttribute("BarrelReload")

	if type(published) == "number" and published >= 0 then
		return published
	end

	return BarrelReloadConfig.Init
end

function BarrelReloadController:onStart()
	local bottom = GameHud.get().Bottom

	Meteor:Subscribe("BarrelFillStarted", function()
		local duration = self:_duration()
		-- An instant fill has nothing to wait for: no bar
		if duration > 0 then
			bottom.showReload(duration, "FILLING BARREL")
		end
	end)

	Meteor:Subscribe("BarrelFillEnded", function()
		bottom.showReload(nil)
	end)
end

return BarrelReloadController
