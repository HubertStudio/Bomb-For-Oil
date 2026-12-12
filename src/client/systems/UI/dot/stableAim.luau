--!nonstrict

--[=[
	The aim as the player means it, steadied against what the animations do to
	the camera. Placing a defence in first person throws it (playThrow), and the
	throw kicks the view up and down and leans the body the camera sits on --
	so a ray through the dot moves about the grid on its own while the player
	holds still, and the cell under it jumps.

	What moves the camera says so here:

	  tilt     how far it has pitched the view, in radians (up positive) -- the
	           ray is turned back down by it, about the view's level right
	  holdEye  that it has the body, so the head and the eye on it are moving
	           -- the ray starts from where the eye sat the last time nothing
	           held it, relative to the character's root, instead

	Each is kept under a key of the caller's own and cleared with nil (tilt)
	or false (holdEye). A roll does not move the middle of the screen, nor does
	the field of view, so neither is asked for.

	The dot shows it too (screenPoint): while anything steadies the aim, it is
	drawn where the steadied aim lands rather than in the middle, so it stays
	on the cell being aimed at as the view kicks about it.
]=]

local Players = game:GetService("Players")

local isThirdPerson = shared("isThirdPerson")

local LocalPlayer = Players.LocalPlayer

local stableAim = {}

-- [key] = radians each has pitched the view by, right now
local tilts = {}
-- [key] = true for each that has the body
local holders = {}

-- Where the eye sits relative to the root while nothing holds the body:
-- measured whenever a ray is asked for and nothing does
local restEye: Vector3? = nil

-- How far along the steadied aim it last hit something (landed), and when:
-- the dot is put that far along it, so it sits on what is aimed at. Older
-- than LANDED_FOR, or never told, it goes FAR_AIM along.
local landedDistance: number? = nil
local landedAt = 0
local LANDED_FOR = 0.25
local FAR_AIM = 100

function stableAim.tilt(key: any, pitch: number?)
	tilts[key] = if pitch ~= nil and pitch ~= 0 then pitch else nil
end

function stableAim.holdEye(key: any, on: boolean)
	holders[key] = if on then true else nil
end

local function rootPart(): BasePart?
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

--[=[
	The ray through viewport point `x`, `y` of `camera` as it would be without
	the animations: from the steady eye, turned back by whatever pitch they
	have laid on.
]=]
function stableAim.ray(camera: Camera, x: number, y: number): Ray
	local ray = camera:ViewportPointToRay(x, y)
	local origin, direction = ray.Origin, ray.Direction

	-- The eye: measured while the body is the animations' own, stood in for
	-- while something else has it. Only in first person, where the camera is
	-- the eye.
	local root = rootPart()
	if root and not isThirdPerson() then
		if next(holders) == nil then
			restEye = root.CFrame:PointToObjectSpace(origin)
		elseif restEye then
			origin = root.CFrame * restEye
		end
	end

	local pitch = 0
	for _, tilt in tilts do
		pitch += tilt
	end
	if pitch ~= 0 then
		local _, yaw = camera.CFrame:ToOrientation()
		local right = CFrame.fromOrientation(0, yaw, 0).RightVector
		direction = CFrame.fromAxisAngle(right, -pitch) * direction
	end

	return Ray.new(origin, direction)
end

-- Whether anything is steadying the aim right now, as seen from first person
function stableAim.active(): boolean
	return (next(tilts) ~= nil or next(holders) ~= nil) and not isThirdPerson()
end

-- The steadied aim from `origin` just hit `point` -- or nothing, for nil
function stableAim.landed(origin: Vector3, point: Vector3?)
	landedDistance = if point then (point - origin).Magnitude else nil
	landedAt = os.clock()
end

--[=[
	Where the dot belongs on `camera`'s viewport, in pixels from the top left
	of the whole screen: where the steadied aim through the middle lands, while
	anything steadies it in first person. Nil when nothing does (the middle),
	or when it is off the screen.
]=]
function stableAim.screenPoint(camera: Camera): Vector2?
	if not stableAim.active() then
		return nil
	end
	local size = camera.ViewportSize
	local ray = stableAim.ray(camera, size.X * 0.5, size.Y * 0.5)
	local distance = if landedDistance and os.clock() - landedAt < LANDED_FOR then landedDistance else FAR_AIM
	local point, onScreen = camera:WorldToViewportPoint(ray.Origin + ray.Direction.Unit * distance)
	if not onScreen then
		return nil
	end
	return Vector2.new(point.X, point.Y)
end

return stableAim
