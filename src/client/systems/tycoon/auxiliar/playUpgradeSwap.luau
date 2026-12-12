--!nonstrict

--[=[
	The level-up of a tycoon model: the old one goes, the new one arrives.

	  1. Wind-up   the old model pops a little bigger and glows white, then
	               spins away into nothing
	  2. Burst     where it stood: a gold shockwave ring across the ground, a
	               column of light, a spray of sparks, a flash, and LEVEL UP
	               with the new level number rising off it
	  3. Arrival   the new model spins in from nothing and springs up past its
	               full size before settling, glowing white and fading back

	Every one of the tycoon's level-ups plays this, so they all read the same.
	The caller says how to build the new model, and is told when it has fully
	settled -- which is when its upgrade button may be pressed again.

	Sizes come from the old model's own bounding box, so a fence and the oil
	tank both get a burst that fits them.
]=]

local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")

local Spr = shared("Spr")
local upgradeEffects = shared("upgradeEffects")

-- Wind-up: how much bigger the old model pops before it goes, and for how long
local POP_SCALE = 1.12
-- Set on the new model while it grows in: the scale it grows to
local GROWING_TO_ATTRIBUTE = "GrowingTo"
local POP_TIME = 0.12

-- The old model shrinking away. Critically damped: it goes, and does not
-- bounce back up on its way out.
local SHRINK_DAMPING = 1
local SHRINK_FREQUENCY = 4.5

-- The new model growing in. Underdamped, so it overshoots its size and
-- settles back -- the bounce is what makes it land.
local GROW_DAMPING = 0.42
local GROW_FREQUENCY = 2.6

-- Turns, in radians, the old model spins through on its way out and the new
-- one on its way in
local SPIN_OUT = math.pi * 2
local SPIN_IN = math.pi * 2
local SPIN_IN_TIME = 0.7

--[=[
	Turns `model` about its own vertical axis from `from` to `to` radians over
	`time`, easing out, while whatever else is animating it -- its scale --
	carries on. Stops by itself if the model goes.
]=]
local function spin(model: Model, from: number, to: number, time: number, easeIn: boolean?)
	-- Measured from where it ends, so it always finishes facing exactly the way
	-- it was built, whatever the angles
	local base = model:GetPivot() * CFrame.Angles(0, -to, 0)
	local started = os.clock()

	local connection
	connection = RunService.RenderStepped:Connect(Profiler.wrap("Tycoon.UpgradeSwap", function()
		if not model.Parent then
			connection:Disconnect()
			return
		end

		local alpha = math.clamp((os.clock() - started) / time, 0, 1)
		local eased = if easeIn then alpha * alpha * alpha else 1 - (1 - alpha) ^ 3

		-- Re-read the position each frame and only replace the turn, so the
		-- spin never fights a scale change moving the pivot
		local position = model:GetPivot().Position
		local rotation = base.Rotation * CFrame.Angles(0, from + (to - from) * eased, 0)
		model:PivotTo(rotation + position)

		if alpha >= 1 then
			connection:Disconnect()
		end
	end))
end

export type Options = {
	-- Spin the models as they swap. Off for anything that moves itself every
	-- frame -- the train follows its station, and a spin would fight it.
	spin: boolean?,
	-- The level just reached, for the label; "LEVEL UP!" without one
	level: number?,
}

--[=[
	Swaps `oldModel` for whatever `spawnNew` builds, with the full level-up.

	`spawnNew` builds the new model, puts it in the world and returns it.
	`onDone` runs once the new model has settled at its full size -- or at once
	if there turned out to be nothing to animate.
]=]
return function(oldModel: Model, spawnNew: () -> Model?, options: Options?, onDone: (() -> ())?)
	options = options or {}
	local spinning = options.spin ~= false

	local function finish()
		if onDone then
			onDone()
		end
	end

	-- Measured before anything moves: where the burst goes and how big it is
	local center, size = oldModel:GetBoundingBox()
	local startScale = oldModel:GetScale()

	-- 1. Wind-up
	local unglowOld = upgradeEffects.glow(oldModel)
	Spr.target(oldModel, 0.5, 8, { Scale = startScale * POP_SCALE })

	task.delay(POP_TIME, function()
		if not oldModel.Parent then
			unglowOld()
			return
		end

		Spr.target(oldModel, SHRINK_DAMPING, SHRINK_FREQUENCY, { Scale = startScale * 0.001 })
		if spinning then
			spin(oldModel, 0, SPIN_OUT, 0.5, true)
		end

		Spr.completed(oldModel, function()
			-- 2. Burst, the instant it is gone
			upgradeEffects.burst(
				center.Position,
				size,
				if options.level then ("LEVEL %d!"):format(options.level) else "LEVEL UP!"
			)
			shared("SoundController"):Play("TycoonUpgrade", nil, { gap = 0.3 })
			oldModel:Destroy()

			-- 3. Arrival
			local newModel = spawnNew()
			if not newModel or not newModel.Parent then
				finish()
				return
			end

			local fullScale = newModel:GetScale()
			-- The size it is growing to, while it grows: what is measured off it
			-- meanwhile (standLabel) is measured at that, not at the speck
			newModel:SetAttribute(GROWING_TO_ATTRIBUTE, fullScale)
			newModel:ScaleTo(fullScale * 0.01)

			local unglowNew = upgradeEffects.glow(newModel)
			Spr.target(newModel, GROW_DAMPING, GROW_FREQUENCY, { Scale = fullScale })
			if spinning then
				spin(newModel, -SPIN_IN, 0, SPIN_IN_TIME)
			end

			-- The glow fades as it lands, rather than when it has fully settled
			task.delay(SPIN_IN_TIME * 0.6, unglowNew)

			Spr.completed(newModel, function()
				newModel:SetAttribute(GROWING_TO_ATTRIBUTE, nil)
				finish()
			end)
		end)
	end)
end
