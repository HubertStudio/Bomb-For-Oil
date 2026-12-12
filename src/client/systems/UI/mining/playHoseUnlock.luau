--!nonstrict

--[=[
	A hose appearing, when a pipe upgrade unlocks it.

	A pipe upgrade does not replace anything: each level unlocks one more hose,
	which is already standing in Workspace.Hoses and only hidden. So rather than
	the tycoon's swap, this is an arrival, in one of a few styles -- STYLE picks
	which plays:

	  Rise   the hose comes up through the floor on a spring, glowing, and
	         lands with the gold burst and "+1 HOSE!"

	Whatever it does on the way, it ends with the hose exactly where it was
	built. Connecting a pipe reads where each hose is, so it is moved only for
	the length of the animation and snapped home after.
]=]

local Spr = shared("Spr")
local upgradeEffects = shared("upgradeEffects")

-- Which arrival plays
local STYLE = "Rise"

local LABEL = "+1 HOSE!"

-- Rise: how far below its spot it starts, past its own height, and the spring
-- that brings it up. Underdamped, so it overshoots and settles -- it lands
-- rather than arriving.
local RISE_EXTRA_DEPTH = 1
local RISE_DAMPING = 0.45
local RISE_FREQUENCY = 2.4

-- Where it is and how big, for a model or a single part alike
local function boundsOf(hose: PVInstance): (CFrame, Vector3)
	if hose:IsA("Model") then
		return hose:GetBoundingBox()
	end
	return (hose :: BasePart).CFrame, (hose :: BasePart).Size
end

-- The burst, and what is heard with it: the unlock, and the hose clamping on
local function burstAt(center: CFrame, size: Vector3)
	upgradeEffects.burst(center.Position, size, LABEL)
	local SoundController = shared("SoundController")
	SoundController:Play("BigUnlock", nil, { gap = 0.3 })
	SoundController:Play("HoseConnect", center.Position)
end

local styles = {}

function styles.Rise(hose: PVInstance, onDone: () -> ())
	local home = hose:GetPivot()
	local center, size = boundsOf(hose)

	-- Driven through a CFrameValue: Spr springs its Value, and the hose follows
	local driver = Instance.new("CFrameValue")
	driver.Value = home - Vector3.new(0, size.Y + RISE_EXTRA_DEPTH, 0)
	hose:PivotTo(driver.Value)

	local unglow = upgradeEffects.glow(hose)

	-- The burst goes off the moment it first reaches its spot, on the way up,
	-- not once the bounce has settled
	local burst = false
	local following = driver.Changed:Connect(function(cframe)
		if not hose.Parent then
			return
		end
		hose:PivotTo(cframe)

		if not burst and cframe.Position.Y >= home.Position.Y then
			burst = true
			burstAt(center, size)
			task.delay(0.25, unglow)
		end
	end)

	Spr.target(driver, RISE_DAMPING, RISE_FREQUENCY, { Value = home })
	Spr.completed(driver, function()
		following:Disconnect()
		driver:Destroy()

		-- Exactly home, whatever the spring finished a hair short of
		if hose.Parent then
			hose:PivotTo(home)
		end

		if not burst then
			burstAt(center, size)
			unglow()
		end

		onDone()
	end)
end

--[=[
	Plays the unlock on `hose`, and calls `onDone` once it has settled.
]=]
return function(hose: PVInstance, onDone: (() -> ())?)
	local done = onDone or function() end
	local play = styles[STYLE]

	if not play then
		warn(("playHoseUnlock: no style '%s'"):format(tostring(STYLE)))
		done()
		return
	end

	play(hose, done)
end
