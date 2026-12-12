--!nonstrict

--[=[
	The camera's way into a shop's podium view and back out of it, shared by
	every shop that shows the podium. A cut either way, dressed to read as one
	move rather than a jump:

	  in   the view the player had narrows a little as the world softens --
	       leaning in -- and at its softest the camera cuts to the shop's view,
	       which arrives a touch back, up and wide of its place and glides
	       into it as the world comes back into focus
	  out  the camera is back on the character, its view settling in from a
	       touch wide as the world comes back into focus

	The lean in is the view's field of view alone, not the camera moving: in
	first person the camera is in the head, and pushed forward it would show
	the inside of it.

	Played through BlurController and FOVController, so it lies over the
	camera's own field of view (CameraFovController) and anything else
	blurring or zooming it. One at a time: a new one carries on from wherever
	the last one had got to.

	  shopCamera.open(target)   -- the camera held, and taken to `target`
	  shopCamera.close()        -- once the camera is back on the character
]=]

local RunService = game:GetService("RunService")

local BlurController = shared("BlurController")
local FOVController = shared("FOVController")

-- How blurred the world is at the cut (a BlurEffect's Size; 56 is the most)
local BLUR = 18

-- In. The view the player had narrows to DIVE_ZOOM of its field of view over
-- DIVE_TIME seconds, and then the shop's view arrives ARRIVE_BACK studs behind
-- its place and ARRIVE_RISE above it, ARRIVE_ZOOM times as wide, gliding into
-- place over SETTLE_TIME -- the world in focus again after FOCUS_TIME
local DIVE_TIME = 0.14
local DIVE_ZOOM = 0.92
local ARRIVE_BACK = 1.2
local ARRIVE_RISE = 0.2
local ARRIVE_ZOOM = 1.08
local SETTLE_TIME = 0.7
local FOCUS_TIME = 0.4

-- Out. The character's view arrives LEAVE_ZOOM times as wide, settling in
-- and coming into focus over LEAVE_TIME
local LEAVE_ZOOM = 1.08
local LEAVE_TIME = 0.45

local BIND = "ShopCamera"
-- Just after the camera's own scripts and its field of view (CameraFovController)
local PRIORITY = Enum.RenderPriority.Camera.Value + 2

local function lerp(from: number, to: number, t: number): number
	return from + (to - from) * t
end

-- Slow off the mark, quickest at the end
local function easeIn(t: number): number
	return t * t * t
end

-- Quickest off the mark, landing softly
local function easeOut(t: number): number
	return 1 - (1 - t) ^ 3
end

-- As easeOut, landing softer still
local function glide(t: number): number
	return 1 - (1 - t) ^ 5
end

local shopCamera = {}

-- What the one playing now lays on the view: kept from one to the next, so
-- each carries on from where the last had got to
local blur = nil
local zoom = nil
local playing = false

local function stop()
	if playing then
		RunService:UnbindFromRenderStep(BIND)
		playing = false
	end
end

local function finish()
	stop()
	if blur then
		blur:Destroy()
		blur = nil
	end
	if zoom then
		zoom:Destroy()
		zoom = nil
	end
end

-- Steps `step` every frame, with the seconds since it started, until it says
-- it is done -- in place of whatever was playing
local function play(step: (number) -> boolean)
	stop()
	if not blur then
		blur = BlurController:CreateBlur()
		zoom = FOVController:CreateFOV()
	end
	local started = os.clock()
	playing = true
	RunService:BindToRenderStep(BIND, PRIORITY, function()
		if step(os.clock() - started) then
			finish()
		end
	end)
end

--[=[
	Into a shop: the camera held (Scriptable) from now on, and taken to
	`target` -- or, with none, kept where it is.
]=]
function shopCamera.open(target: CFrame?)
	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable

	local from = camera.CFrame
	local landing = target or from
	local arrival = landing * CFrame.new(0, ARRIVE_RISE, ARRIVE_BACK)
	local blurFrom = if blur then blur.Value.Value else 0
	local zoomFrom = if zoom then zoom.Value.Value else 1
	-- The view's own field of view as it leans in: held to, whatever that
	-- does meanwhile -- from the head's to the shop's, it widens
	local fovFrom = FOVController.Base

	play(function(elapsed: number): boolean
		if elapsed < DIVE_TIME then
			local t = easeIn(elapsed / DIVE_TIME)
			camera.CFrame = from
			blur.Value.Value = lerp(blurFrom, BLUR, t)
			zoom.Value.Value = lerp(zoomFrom, DIVE_ZOOM, t) * fovFrom / FOVController.Base
			return false
		end

		local since = elapsed - DIVE_TIME
		local settle = glide(math.min(since / SETTLE_TIME, 1))
		camera.CFrame = arrival:Lerp(landing, settle)
		zoom.Value.Value = lerp(ARRIVE_ZOOM, 1, settle)
		blur.Value.Value = BLUR * (1 - easeOut(math.min(since / FOCUS_TIME, 1)))
		return since >= SETTLE_TIME
	end)
end

-- Out of a shop, once the camera is back on the character: its view settling
-- in as the world comes back into focus
function shopCamera.close()
	play(function(elapsed: number): boolean
		local t = easeOut(math.min(elapsed / LEAVE_TIME, 1))
		blur.Value.Value = BLUR * (1 - t)
		zoom.Value.Value = lerp(LEAVE_ZOOM, 1, t)
		return elapsed >= LEAVE_TIME
	end)
end

return shopCamera
