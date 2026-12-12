--!nonstrict

--[=[
	The world's clock: seconds that run slow while the game is in slow motion.

	Slow motion is the workspace's TimeScale attribute -- how fast the world
	runs, under 1; none is full speed -- set by the server (the tutorial's,
	TutorialService). The clock is carried to it on a spring, the same way on
	the server and on every client: into slow motion it drops, dips past it
	almost to a stop and settles back; out of it, it springs back up to full
	speed and no further. With TimeScaleSnap set too, it goes into slow
	motion all at once instead: not a moment at full speed on the way.

	What moves with the world is timed by it: the zombies' steps on the server
	(NPCSystem), and how they are drawn on the client -- walking, swinging,
	flinching, climbing out (the renderers). What has to keep real time does
	not: the budgets, and following the server's updates as they come in.
	Until the first slow motion it keeps os.clock()'s time.

	  worldClock.now()     its seconds, as os.clock()'s
	  worldClock.scale()   how fast it runs now: 1 at full speed
	  worldClock.target()  how fast it is going to run: the attribute's,
	                       before the spring has got there
	  worldClock.wait(s)   task.wait, for `s` of its seconds: the world's
	                       seconds waited, as task.wait gives the real ones
	  worldClock.delay(s, fn, ...)  task.delay, likewise: the thread, for
	                       task.cancel
	  worldClock.slowTracks(animator, skip?)  the animations playing on
	                       `animator` at the world's speed; for a client
	                       stepping it every frame
]=]

local RunService = game:GetService("RunService")

local ATTRIBUTE = "TimeScale"
local SNAP_ATTRIBUTE = "TimeScaleSnap"
-- The spring: how many times a second it swings, and how damped it is --
-- under 1, so it overshoots and settles
local FREQUENCY = 1.6
local DAMPING = 0.55
-- Never slower than this, however far the spring dips: the world all but
-- stopped, never stopped or turned back
local LEAST = 0.02
-- Close enough, in place and in speed, to settle
local SNAP = 0.001
-- Off by less than this, an animation's speed is the one set here
local SPEED_SLACK = 1e-3

local worldClock = {}

-- It read `base` at os.clock()'s `since`, and has run `rate` times as fast
-- since
local rate = 1
local since = os.clock()
local base = since
-- Where the spring is, and how fast it is going: the rate, before it is held
-- between LEAST and full speed
local position = 1
local velocity = 0
-- [track] = { own = its speed as its own code left it, set = the speed given
-- it here } -- the animations slowed (slowTracks)
local slowed = setmetatable({}, { __mode = "k" })

-- How fast the world is to run, by the attribute
local function wanted(): number
	local value = workspace:GetAttribute(ATTRIBUTE)
	return if type(value) == "number" and value > 0 then math.min(value, 1) else 1
end

--[=[
	The spring at `x` going `v`, after `goal`, `dt` on: where it is and how
	fast it is going then -- worked out whole, as Spr steps its springs, so a
	long frame cannot throw it off.
]=]
local function spring(x: number, v: number, goal: number, dt: number): (number, number)
	local f = FREQUENCY * 2 * math.pi
	local d = DAMPING
	local offset = x - goal
	local decay = math.exp(-d * f * dt)
	local c = math.sqrt(1 - d * d)
	local i = math.cos(f * c * dt)
	local j = math.sin(f * c * dt)
	local z = j / c
	local y = j / (f * c)
	return (offset * (i + d * z) + v * y) * decay + goal, (v * (i - z * d) - offset * (z * f)) * decay
end

function worldClock.now(): number
	return base + (os.clock() - since) * rate
end

function worldClock.scale(): number
	return rate
end

function worldClock.target(): number
	return wanted()
end

-- Waits a frame at a time till `seconds` of the world's have gone
function worldClock.wait(seconds: number?): number
	local from = worldClock.now()
	local untilAt = from + (seconds or 0)
	repeat
		task.wait()
	until worldClock.now() >= untilAt
	return worldClock.now() - from
end

function worldClock.delay(seconds: number?, callback: (...any) -> ...any, ...: any): thread
	local args = table.pack(...)
	return task.spawn(function()
		worldClock.wait(seconds)
		callback(table.unpack(args, 1, args.n))
	end)
end

--[=[
	The animations playing on `animator` -- but those `skip` says to leave --
	each at its own speed times the world's: its own taken again whenever its
	code sets it anew, and given back as the world comes back to full speed.
]=]
function worldClock.slowTracks(animator: Animator, skip: ((AnimationTrack) -> boolean)?)
	if rate == 1 and next(slowed) == nil then
		return
	end
	for _, track in animator:GetPlayingAnimationTracks() do
		if skip and skip(track) then
			continue
		end
		local entry = slowed[track]
		if not entry then
			if rate == 1 then
				continue
			end
			entry = { own = track.Speed, set = track.Speed }
			slowed[track] = entry
		elseif math.abs(track.Speed - entry.set) > SPEED_SLACK then
			entry.own = track.Speed
		end
		local want = entry.own * rate
		if math.abs(track.Speed - want) > SPEED_SLACK then
			track:AdjustSpeed(want)
		end
		entry.set = want
		if rate == 1 then
			slowed[track] = nil
		end
	end
end

-- At `new` from here on, carrying on from what it reads now, so it never jumps
local function setRate(new: number)
	base = worldClock.now()
	since = os.clock()
	rate = new
end

RunService.Heartbeat:Connect(function(dt: number)
	local want = wanted()
	if position == want and velocity == 0 then
		return
	end
	-- Slowed all at once (TimeScaleSnap): there at once, the spring at rest
	if want < position and workspace:GetAttribute(SNAP_ATTRIBUTE) == true then
		position, velocity = want, 0
		setRate(math.clamp(want, LEAST, 1))
		return
	end
	position, velocity = spring(position, velocity, want, dt)
	if math.abs(position - want) < SNAP and math.abs(velocity) < SNAP then
		position, velocity = want, 0
	end
	setRate(math.clamp(position, LEAST, 1))
end)

return worldClock
