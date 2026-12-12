--!nonstrict

--[=[
	Puts the camera `distance` studs back from the character, held there for
	`hold` seconds, and returns the distance it went to.

	There is no property for "zoom to here", so the player's two zoom limits
	are closed onto it for a moment, which Roblox's camera obeys, then opened
	back to what the game allows.

	Every closing of the limits goes through here: each life's start in third
	person (RealismHelper), the joining intro handing the camera back
	(SpawnIntroController) and an aim let go (BlasterController, the Tesla
	gun's too). When each did this alone, two at once broke it. Each read the
	other's closed limits as the ones to open back to, so whichever opened
	last left them shut, and the scroll could not zoom in or out again. Dying
	with the Tesla gun out did it, back when it held the camera in first
	person: it was put away as the revive's new life started. Here, the limits
	the game allows are remembered from the first closing until the latest
	one opens them again.

	(Lobby: the gameplay place's own. The closings here are each life's start
	in third person (RealismHelper) and an aim let go (BlasterController).)
]=]

local Players = game:GetService("Players")

-- The limits the game allows, while they are held closed, and which closing
-- is the latest
local openLimits: { min: number, max: number }? = nil
local latest = 0

local function zoomCameraTo(distance: number, hold: number): number
	local player = Players.LocalPlayer
	local limits = openLimits or { min = player.CameraMinZoomDistance, max = player.CameraMaxZoomDistance }
	openLimits = limits
	distance = math.clamp(distance, limits.min, limits.max)

	latest += 1
	local mine = latest
	-- Never the least above the most on the way, which the camera scripts'
	-- clamp refuses
	if distance > player.CameraMaxZoomDistance then
		player.CameraMaxZoomDistance = distance
		player.CameraMinZoomDistance = distance
	else
		player.CameraMinZoomDistance = distance
		player.CameraMaxZoomDistance = distance
	end

	task.delay(hold, function()
		if latest ~= mine then
			return
		end
		openLimits = nil
		player.CameraMinZoomDistance = limits.min
		player.CameraMaxZoomDistance = limits.max
	end)
	return distance
end

return zoomCameraTo
