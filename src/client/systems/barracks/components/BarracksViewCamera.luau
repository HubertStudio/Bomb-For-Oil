--!nonstrict

--[=[
	The barracks' defence map's camera (BarracksViewController): high over the
	defence grid, looking straight down, with +X -- the side the zombies come
	from -- at the top of the screen and +Z to the right. Flown up to from
	wherever the camera was, and back down to it.

	Its spot is worked out from the 16:9 design layout (1600 x 900), never from
	the screen it is shown on (the user, 11-12: one fixed spot): the board fits
	the band the screen's panels leave free (BAND), its middle on the band's
	middle. A narrow field of view from far up, so the map reads flat, as a
	plan rather than a view.

	  local camera = BarracksViewCamera.new(centre, sizeX, sizeZ)
	  camera:enter()          fly up to it, and hold the camera there
	  camera:retarget(centre, sizeX, sizeZ)   over to frame a grown board
	  camera:zoomAt(point, steps)   the wheel turned over a screen point:
	                          closer or back out, about what is under it
	  camera:panBy(delta)     dragged that many screen pixels, zoomed in
	  camera:pinchStart(mid), camera:pinchTo(mid, scale), camera:pinchEnd()
	                          two fingers on a touch screen: zoom and drag
	  camera.onMoved          (cframe, fov), each frame it moves while up there
	  camera:leave(onDone?)   fly back down to where the camera was, and let go
	  camera:destroy()        let go at once, no flight (a character gone)
	  camera:target()         where it is held; BarracksViewCamera.FOV its view

	`centre` is the middle of the board's top face, sizeX and sizeZ its extent
	in studs along the world's axes, rim included.

	Bound last of everything on the render step, so the game's own camera
	scripts -- the field of view's ease (CameraFovController), the recoil, a
	throw's kick -- can't move it while it is up.
]=]

local RunService = game:GetService("RunService")

local BarracksViewCamera = {}
BarracksViewCamera.__index = BarracksViewCamera

-- The design layout, and the band of it the screen's panels leave free: under
-- the title plate, over the hint, left of the defence card (BarracksViewScreen)
local DESIGN = Vector2.new(1600, 900)
local BAND = { left = 48, top = 112, right = 1150, bottom = 818 }
-- The most of the band the board takes, so it never touches the panels
local FILL = 0.86

-- Narrow, so the map reads as a plan
local FOV = 20

-- The flight up and back down, in seconds; and over to a grown board's spot
local UP_TIME = 1.25
local DOWN_TIME = 0.95
local REFRAME_TIME = 0.8

-- Scrolled closer (the user, 11-20: "i want to be able to scroll to zoom in
-- and out"): at most this many times closer than the whole view, this much a
-- notch of the wheel, eased there at this rate. A narrower view, not a lower
-- camera, so the map stays a flat plan.
local ZOOM_MAX = 3
local ZOOM_STEP = 1.2
local ZOOM_RATE = 14

local BIND = "BarracksViewCamera"

local function easeInOutCubic(t: number): number
	return if t < 0.5 then 4 * t * t * t else 1 - (-2 * t + 2) ^ 3 / 2
end

local function easeInOutSine(t: number): number
	return -(math.cos(math.pi * t) - 1) / 2
end

--[=[
	Where the camera stands for a board: straight above the point that puts
	the board's middle on the free band's middle, as high as fits the board to
	the band at FOV. `band` is BAND unless the screen leaves less of it free
	(BarracksViewController's bandFor: a tablet, a phone's grown card).
]=]
local function spotFor(centre: Vector3, sizeX: number, sizeZ: number, band): CFrame
	band = band or BAND
	-- Design pixels a stud, the board fitted to the band either way: +X runs up
	-- the screen, +Z across it
	local bandW = band.right - band.left
	local bandH = band.bottom - band.top
	local k = math.min(bandH * FILL / math.max(sizeX, 1), bandW * FILL / math.max(sizeZ, 1))

	-- The band's middle, from the screen's middle, in design pixels: right and down
	local dx = (band.left + band.right) / 2 - DESIGN.X / 2
	local dy = (band.top + band.bottom) / 2 - DESIGN.Y / 2
	-- The point under the screen's middle: the board's middle shows that far
	-- right and down of it. Right is +Z, down is -X.
	local look = Vector3.new(centre.X + dy / k, centre.Y, centre.Z - dx / k)

	-- High enough that the whole screen's height is DESIGN.Y / k studs
	local height = (DESIGN.Y / k) / (2 * math.tan(math.rad(FOV) / 2))
	return CFrame.lookAt(look + Vector3.yAxis * height, look, Vector3.xAxis)
end

function BarracksViewCamera.new(centre: Vector3, sizeX: number, sizeZ: number, band)
	return setmetatable({
		_target = spotFor(centre, sizeX, sizeZ, band),
		_bound = false,
		_from = nil,
		_fromFov = 70,
		_flight = nil, -- { from, to, fromFov, toFov, start, duration, done }
		_saved = nil, -- the camera as it was: { cframe, fov, type }
		-- Zoomed (_hold): the board's top, how close now and where it eases to,
		-- the ground kept under the pointer meanwhile, and how far off the whole
		-- view's middle it looks
		_plane = centre.Y,
		_zoom = 1,
		_zoomGoal = 1,
		_anchor = nil, -- { ground, offset }
		_shift = Vector3.zero,
		_lastStep = nil,
		_lastView = nil,
		-- Told each frame the camera has moved while held up there (the map
		-- keeps what is drawn on the screen over the board with it)
		onMoved = nil, -- (cframe, fov) -> ()
	}, BarracksViewCamera)
end

function BarracksViewCamera:_bind()
	if self._bound then
		return
	end
	self._bound = true
	RunService:BindToRenderStep(BIND, Enum.RenderPriority.Last.Value, function()
		self:_step()
	end)
end

function BarracksViewCamera:_unbind()
	if not self._bound then
		return
	end
	self._bound = false
	RunService:UnbindFromRenderStep(BIND)
end

-- One frame of the flight, or the camera held where it ended up
function BarracksViewCamera:_step()
	local camera = workspace.CurrentCamera
	local flight = self._flight
	if not camera or not flight then
		return
	end
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end

	local now = os.clock()
	local dt = math.min(now - (self._lastStep or now), 0.1)
	self._lastStep = now
	local t = math.clamp((now - flight.start) / flight.duration, 0, 1)
	-- Up there: held over the board, as close as it has been scrolled
	if flight.up and t >= 1 then
		self:_hold(camera, dt)
		return
	end
	local move = easeInOutCubic(t)
	-- Turned to look down a little ahead of moving there, and back a little
	-- behind it, so it rises looking where it goes
	local turn = easeInOutSine(math.clamp(if flight.up then t * 1.2 else t * 1.2 - 0.2, 0, 1))

	-- Up, then over: the curve's middle point straight above where it starts
	-- (going up) or over where it lands (coming back), at the higher height
	local from, to = flight.from.Position, flight.to.Position
	local high = math.max(from.Y, to.Y)
	local middle = if flight.up then Vector3.new(from.X, high, from.Z) else Vector3.new(to.X, high, to.Z)
	local a = from:Lerp(middle, move)
	local b = middle:Lerp(to, move)
	local position = a:Lerp(b, move)

	local rotation = flight.from.Rotation:Lerp(flight.to.Rotation, turn)
	camera.CFrame = CFrame.new(position) * rotation
	camera.FieldOfView = flight.fromFov + (flight.toFov - flight.fromFov) * easeInOutSine(t)

	if t >= 1 and flight.done then
		local done = flight.done
		flight.done = nil
		task.spawn(done)
	end
end

--[=[
	Held over the board once up there: as close as scrolled, eased there; the
	ground that was under the pointer as the wheel turned kept under it; and
	never looking past what the whole view showed -- so all the way back out,
	it is the whole view again.
]=]
function BarracksViewCamera:_hold(camera: Camera, dt: number)
	self._zoom += (self._zoomGoal - self._zoom) * (1 - math.exp(-ZOOM_RATE * dt))
	if math.abs(self._zoomGoal - self._zoom) < 1e-3 then
		self._zoom = self._zoomGoal
	end
	local zoom = self._zoom
	local base = self._target.Position
	local height = base.Y - self._plane
	local look0 = Vector3.new(base.X, self._plane, base.Z)
	local tanHalf = math.tan(math.rad(FOV) / 2)
	local viewport = camera.ViewportSize
	-- The whole view's reach from its middle, in studs: up the screen (the
	-- world's X) and across it (its Z)
	local halfUp = height * tanHalf
	local halfAcross = halfUp * viewport.X / math.max(viewport.Y, 1)

	local shift = self._shift
	local anchor = self._anchor
	if anchor then
		-- The middle of the screen as far from that ground as the pointer is,
		-- at this zoom's pixels a stud: right is +Z, down is -X
		local perStud = viewport.Y / (2 * halfUp) * zoom
		local look = anchor.ground - Vector3.new(-anchor.offset.Y / perStud, 0, anchor.offset.X / perStud)
		shift = Vector3.new(look.X - look0.X, 0, look.Z - look0.Z)
		if zoom == self._zoomGoal then
			self._anchor = nil
		end
	end
	local free = 1 - 1 / zoom
	shift = Vector3.new(
		math.clamp(shift.X, -halfUp * free, halfUp * free),
		0,
		math.clamp(shift.Z, -halfAcross * free, halfAcross * free)
	)
	self._shift = shift

	local look = look0 + shift
	local cframe = CFrame.lookAt(look + Vector3.yAxis * height, look, Vector3.xAxis)
	local fov = math.deg(2 * math.atan(tanHalf / zoom))
	camera.CFrame = cframe
	camera.FieldOfView = fov
	local last = self._lastView
	if not last or last.zoom ~= zoom or last.shift ~= shift then
		self._lastView = { zoom = zoom, shift = shift }
		if self.onMoved then
			self.onMoved(cframe, fov)
		end
	end
end

--[=[
	The wheel turned `steps` notches over `point`, in viewport pixels: closer
	for up, back out for down, from the whole view to ZOOM_MAX times closer,
	what is under the pointer staying under it. Only once up there.
]=]
function BarracksViewCamera:zoomAt(point: Vector2, steps: number)
	local camera = workspace.CurrentCamera
	if not camera or not self:settled() then
		return
	end
	local goal = math.clamp(self._zoomGoal * ZOOM_STEP ^ steps, 1, ZOOM_MAX)
	if math.abs(goal - self._zoomGoal) < 1e-4 then
		return
	end
	self._zoomGoal = goal
	local ray = camera:ViewportPointToRay(point.X, point.Y)
	if math.abs(ray.Direction.Y) < 1e-4 then
		return
	end
	local ground = ray.Origin + ray.Direction * ((self._plane - ray.Origin.Y) / ray.Direction.Y)
	self._anchor = { ground = ground, offset = point - camera.ViewportSize / 2 }
end

--[=[
	The map dragged `delta` screen pixels while zoomed in (the user, 11-20: "i
	cannot drag to move camera when zoomed"): the ground under the pointer goes
	with it, one to one, as far as the whole view reaches (_hold).
]=]
function BarracksViewCamera:panBy(delta: Vector2)
	local camera = workspace.CurrentCamera
	if not camera or not self:settled() or self._zoom <= 1 then
		return
	end
	local halfUp = (self._target.Position.Y - self._plane) * math.tan(math.rad(FOV) / 2)
	local perStud = camera.ViewportSize.Y / (2 * halfUp) * self._zoom
	-- The view's middle goes the other way: right is +Z, down is -X. Dragged,
	-- the map no longer eases round where the wheel last turned
	self._anchor = nil
	self._shift += Vector3.new(delta.Y / perStud, 0, -delta.X / perStud)
end

--[=[
	Two fingers on the map (a touch screen): `pinchStart` as the second comes
	down, `mid` the point between them; `pinchTo` as they move -- as much
	closer as they have spread (`scale`: their distance over what it was), and
	the ground that was between them kept between them, so moving both drags
	the map about too. At once, with no easing: the map is in the hand.
]=]
function BarracksViewCamera:pinchStart(mid: Vector2)
	self._pinch = nil
	local camera = workspace.CurrentCamera
	if not camera or not self:settled() then
		return
	end
	local ray = camera:ViewportPointToRay(mid.X, mid.Y)
	if math.abs(ray.Direction.Y) < 1e-4 then
		return
	end
	local ground = ray.Origin + ray.Direction * ((self._plane - ray.Origin.Y) / ray.Direction.Y)
	self._pinch = { ground = ground, zoom = self._zoom }
end

function BarracksViewCamera:pinchTo(mid: Vector2, scale: number)
	local pinch = self._pinch
	local camera = workspace.CurrentCamera
	if not pinch or not camera or not self:settled() then
		return
	end
	local zoom = math.clamp(pinch.zoom * scale, 1, ZOOM_MAX)
	self._zoom, self._zoomGoal = zoom, zoom
	self._anchor = { ground = pinch.ground, offset = mid - camera.ViewportSize / 2 }
end

function BarracksViewCamera:pinchEnd()
	self._pinch = nil
end

-- Up there and held (zoomable), not flying up, over or back down
function BarracksViewCamera:settled(): boolean
	local flight = self._flight
	return flight ~= nil and flight.up == true and os.clock() - flight.start >= flight.duration
end

function BarracksViewCamera:enter()
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	self._saved = {
		cframe = camera.CFrame,
		fov = camera.FieldOfView,
		type = camera.CameraType,
	}
	self._flight = {
		up = true,
		from = camera.CFrame,
		to = self._target,
		fromFov = camera.FieldOfView,
		toFov = FOV,
		start = os.clock(),
		duration = UP_TIME,
	}
	camera.CameraType = Enum.CameraType.Scriptable
	self:_bind()
end

--[=[
	Back down to where the camera was when the map opened -- the player has not
	moved since -- then handed back to the game's camera.
]=]
function BarracksViewCamera:leave(onDone: (() -> ())?)
	local camera = workspace.CurrentCamera
	local saved = self._saved
	if not camera or not saved then
		self:destroy()
		if onDone then
			onDone()
		end
		return
	end
	self._flight = {
		up = false,
		from = camera.CFrame,
		to = saved.cframe,
		fromFov = camera.FieldOfView,
		toFov = saved.fov,
		start = os.clock(),
		duration = DOWN_TIME,
		done = function()
			self:destroy()
			if onDone then
				onDone()
			end
		end,
	}
	self:_bind()
end

function BarracksViewCamera:destroy()
	self:_unbind()
	self._flight = nil
	local camera = workspace.CurrentCamera
	local saved = self._saved
	self._saved = nil
	if camera and saved then
		camera.CameraType = if saved.type == Enum.CameraType.Scriptable then Enum.CameraType.Custom else saved.type
		camera.FieldOfView = saved.fov
	end
end

--[=[
	A new board to frame -- the grid grown while the map is up: the spot that
	fits it, eased over to if the camera is there already, or landed on instead
	of the old one if it is still flying up. Nothing while it flies back down.
]=]
function BarracksViewCamera:retarget(centre: Vector3, sizeX: number, sizeZ: number, band)
	self._target = spotFor(centre, sizeX, sizeZ, band)
	self._pinch = nil
	-- Out to the whole of the new board: no zoom carried over
	self._plane = centre.Y
	self._zoom, self._zoomGoal, self._anchor, self._shift = 1, 1, nil, Vector3.zero
	self._lastView = nil
	local flight = self._flight
	local camera = workspace.CurrentCamera
	if not flight or not flight.up or not camera then
		return
	end
	if os.clock() - flight.start < flight.duration then
		flight.to = self._target
		return
	end
	self._flight = {
		up = true,
		from = camera.CFrame,
		to = self._target,
		fromFov = camera.FieldOfView,
		toFov = FOV,
		start = os.clock(),
		duration = REFRAME_TIME,
	}
end

-- The camera's spot, for whatever has to know where the screen looks, and its
-- field of view there
function BarracksViewCamera:target(): CFrame
	return self._target
end

BarracksViewCamera.FOV = FOV
-- The free band and the design it is laid out on, for a screen that leaves
-- less of it free (BarracksViewController's bandFor)
BarracksViewCamera.BAND = BAND
BarracksViewCamera.DESIGN = DESIGN
BarracksViewCamera.FILL = FILL

return BarracksViewCamera
