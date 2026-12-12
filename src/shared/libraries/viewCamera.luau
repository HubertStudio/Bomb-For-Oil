--!nonstrict

--[=[
	(Lobby) The camera the zombie renderers judge by -- how near a zombie is,
	so how much of it is animated, and which way "away from whoever is
	looking" is. The player's own camera, unless the zombies are being shown
	through another one: the Tesla panel's video (TeslaVideoFeed), whose
	viewport camera looks at its stage from close by, however far away the
	player is standing.

	The gameplay place reads workspace.CurrentCamera in all those places; the
	lobby's copies read this instead, each marked "(Lobby: viewCamera)".
]=]

local viewing: Camera? = nil

local viewCamera = {}

-- The camera to judge by right now
function viewCamera.get(): Camera?
	if viewing and viewing.Parent then
		return viewing
	end
	return workspace.CurrentCamera
end

-- Judged from `camera` from now on; nil goes back to the player's own
function viewCamera.set(camera: Camera?)
	viewing = camera
end

return viewCamera
