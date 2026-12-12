--!nonstrict

--[=[
	The camera the zombie renderers judge a zombie by -- how near it is, so how
	much of it is animated, and which way "away from whoever is looking" is.

	The player's own, unless zombies are being shown through another one: the
	Tesla Tower's video on its sign's card (TeslaTowerVideo, TeslaVideoFeed;
	brought over from the lobby's Tesla video, 12-03), whose viewport camera
	looks at its zombies from close by, however far off the player stands.
	Then each zombie is judged by whichever is nearest it -- the player's
	camera or a video's -- so the round's zombies are judged as ever and the
	video's are animated in full.

	With no video showing -- nearly always -- it is the player's own camera,
	for nothing more than a check.
]=]

-- The videos' cameras showing now
local showing: { Camera } = {}

local viewCamera = {}

-- Whether any video's camera is showing zombies now
function viewCamera.active(): boolean
	return #showing > 0
end

--[=[
	The camera to judge a zombie at `near` by: of the player's own and every
	video's showing, the nearest it. Not told where, the player's own.
]=]
function viewCamera.get(near: Vector3?): Camera?
	local own = workspace.CurrentCamera
	if #showing == 0 or not near then
		return own
	end
	local best = own
	local bestDistance = if own then (own.CFrame.Position - near).Magnitude else math.huge
	for _, camera in showing do
		if not camera.Parent then
			continue
		end
		local distance = (camera.CFrame.Position - near).Magnitude
		if distance < bestDistance then
			best, bestDistance = camera, distance
		end
	end
	return best
end

-- Where the camera to judge `near` by is (get), or nil if there is none
function viewCamera.position(near: Vector3?): Vector3?
	local camera = viewCamera.get(near)
	return if camera then camera.CFrame.Position else nil
end

-- `camera` showing zombies from now on, until `remove`
function viewCamera.add(camera: Camera)
	if not table.find(showing, camera) then
		table.insert(showing, camera)
	end
end

function viewCamera.remove(camera: Camera)
	local index = table.find(showing, camera)
	if index then
		table.remove(showing, index)
	end
end

return viewCamera
