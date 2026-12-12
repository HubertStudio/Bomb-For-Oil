local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")
local Workspace = game:GetService("Workspace")

local Constants = shared("Constants")
local lerp = shared("lerp")
-- The field of view the game sets for the view it is in, which the zoom punch
-- goes on top of (first person is narrower than zoomed out)
local CameraFovController = shared("CameraFovController")
local isThirdPerson = shared("isThirdPerson")
-- The kick and its settling on the world's clock: slowed in slow motion
local worldClock = shared("worldClock")

local camera = Workspace.CurrentCamera

local recoil = Vector2.new()
local zoom = 0

--[=[
	Anti-recoil: bringing the camera back to where it was aimed before a burst's
	first shot.

	`offset` is how far the recoil has turned the camera this burst, in radians
	(X yaw, Y pitch, the same layout as `recoil`). `homePitch` / `homeYaw` are
	the camera's aim before the burst's first shot. Shots after the first only
	add to the offset; the home aim stays put until the recovery is done.

	The recovery aims at that home aim, not at undoing the whole offset: on each
	axis it brings the camera back by the smaller of what the recoil pushed it
	and how far it still is from home, in the direction the recoil pushed it. So
	a player who drags the mouse down to fight the recoil is helped only the
	rest of the way home -- and once they are back at, or past, the home aim on
	an axis, that axis is left alone rather than dragged further.

	How hard it pulls back is the gun's antiRecoil, in two ways at once:
	  all the while   a share of how far the camera still is from home, every
	                  moment -- shots and all -- so the higher the value, the
	                  less a burst climbs, while each shot's kick still shows
	                  (antiRecoilRate: antiRecoil / ANTI_RECOIL_SHARE a second)
	  once settled    and once the kick has died out, at least
	                  `antiRecoilSpeed` (antiRecoil degrees a second), so it
	                  gets home briskly rather than creeping the last of the way
	until there is nothing left to recover; the next shot then starts a new
	burst.

	Waiting for the kick to die out alone, as it used to, a gun that fires
	faster than its kick settles -- every automatic -- was never pulled back
	at all while the trigger was held, and every value climbed the same.
	Simulated on the guns' own recoil, a held burst of a T4 now climbs 7.3
	degrees at 5, 2.9 at 20, 0.8 at 80 (11.7 at every value before).
]=]
local offset = Vector2.new()
local homePitch, homeYaw = 0, 0
local antiRecoilSpeed = 0
local antiRecoilRate = 0

-- Below this kick speed (radians per second) the kick counts as finished and
-- the flat-speed part of the recovery may start
local KICK_SETTLED = 0.02

-- The share part of the recovery: each second it takes back antiRecoil /
-- this of how far the camera is from home (an exponential rate), so 20 takes
-- back two thirds of a held climb every half second
local ANTI_RECOIL_SHARE = 10

-- How far a camera angle `current` still is from `home`, wrapped into
-- [-pi, pi] so a yaw crossing the +-180 seam does not read as a full turn
local function angleBetween(current: number, home: number): number
	return (current - home + math.pi) % (2 * math.pi) - math.pi
end

--[=[
	How much of an axis is left to recover: back towards home, never further
	than the recoil pushed it, and nothing at all if the camera is already at
	or beyond home on the side the recoil pushed away from.
]=]
local function remaining(fromHome: number, pushed: number): number
	if pushed == 0 or fromHome * pushed <= 0 then
		return 0
	end
	return math.sign(pushed) * math.min(math.abs(fromHome), math.abs(pushed))
end

local function onRenderStepped(deltaTime: number)
	deltaTime *= worldClock.scale()

	-- Zoomed out, the camera is never kicked (CameraRecoiler.recoil), and a kick
	-- or recovery still under way when it zoomed out is dropped rather than
	-- carried on over the shoulder
	if isThirdPerson() then
		recoil = Vector2.zero
		offset = Vector2.zero
		zoom = 0
	end

	-- The kick, as before
	local kick = recoil * deltaTime
	camera.CFrame *= CFrame.Angles(kick.Y, kick.X, 0)
	offset += kick

	camera.FieldOfView = CameraFovController:Get() + zoom
	recoil = recoil:Lerp(Vector2.zero, math.min(deltaTime * Constants.RECOIL_STOP_SPEED, 1))
	zoom = lerp(zoom, 0, math.min(deltaTime * Constants.RECOIL_ZOOM_RETURN_SPEED, 1))

	-- The recovery, all the while (see antiRecoilRate and antiRecoilSpeed)
	if antiRecoilSpeed <= 0 or offset == Vector2.zero then
		return
	end

	local pitch, yaw, roll = camera.CFrame:ToOrientation()

	local left = Vector2.new(
		remaining(angleBetween(yaw, homeYaw), offset.X),
		remaining(pitch - homePitch, offset.Y)
	)

	-- Home, or the player took it there themselves: the burst is over
	if left.Magnitude < 1e-4 then
		offset = Vector2.zero
		return
	end

	-- A share of what is left, every frame; and, the kick settled, no less than
	-- the flat speed
	local step = left.Magnitude * (1 - math.exp(-antiRecoilRate * deltaTime))
	if recoil.Magnitude < KICK_SETTLED then
		step = math.max(step, antiRecoilSpeed * deltaTime)
	end
	local back = if left.Magnitude <= step then left else left.Unit * step

	-- Set as an orientation rather than turned in the camera's own frame, so the
	-- yaw goes back around the world's vertical whatever the pitch is
	camera.CFrame = CFrame.new(camera.CFrame.Position) * CFrame.fromOrientation(pitch - back.Y, yaw - back.X, roll)
	offset -= back
end

local CameraRecoiler = {}

--[=[
	Kicks the camera by `recoilAmount`, and arms the recovery at strength
	`antiRecoil` (see above: the higher, the less it climbs and the sooner it
	is home) -- 0 or nil for none, which leaves it wherever the recoil put it.

	The first shot of a burst records the camera's aim as home; later shots
	keep it until the recovery has brought the camera back.

	Nothing at all in third person, not even the zoom punch: the mouse aims
	there, not the camera (ThirdPersonAimController), so kicking the camera
	would only shake the view.
]=]
function CameraRecoiler.recoil(recoilAmount: Vector2, antiRecoil: number?)
	if isThirdPerson() then
		return
	end

	zoom = 1

	-- A new burst: this is where the camera goes home to
	if offset == Vector2.zero and recoil.Magnitude < KICK_SETTLED then
		local pitch, yaw = camera.CFrame:ToOrientation()
		homePitch, homeYaw = pitch, yaw
	end

	recoil += recoilAmount
	local strength = if type(antiRecoil) == "number" and antiRecoil > 0 then antiRecoil else 0
	antiRecoilSpeed = math.rad(strength)
	antiRecoilRate = strength / ANTI_RECOIL_SHARE
end

-- apply recoil after aim assist
RunService:BindToRenderStep(Constants.RECOIL_BIND_NAME, Enum.RenderPriority.Camera.Value + 2, Profiler.wrap("Blaster.Recoil", onRenderStepped))

return CameraRecoiler
