-- A damped spring that moves one number toward a target, for motion that overshoots and settles like a real
-- spring (button presses). Tweens can't do that from wherever the value happens to be mid-motion; a spring
-- carries its speed into each new target.
--
--   local spring = Spring.new(0, function(value) ... end)    onStep is called each frame with the value
--   spring:To(target, frequency, damping)                     frequency: bounces per second (stiffness);
--                                                             damping: 1 settles without bouncing, lower bounces
-- It only runs while moving: it stops listening to Heartbeat once it has settled on its target.

local RunService = game:GetService("RunService")

local Spring = {}
Spring.__index = Spring

local STEP = 1 / 240 -- fixed sub-steps keep stiff springs stable at any frame rate

function Spring.new(value: number, onStep: (number) -> ())
	return setmetatable({
		Value = value,
		Velocity = 0,
		Target = value,
		Frequency = 6,
		Damping = 0.5,
		OnStep = onStep,
		Connection = nil :: RBXScriptConnection?,
	}, Spring)
end

function Spring:To(target: number, frequency: number?, damping: number?)
	self.Target = target
	self.Frequency = frequency or self.Frequency
	self.Damping = damping or self.Damping
	if not self.Connection then
		self.Connection = RunService.Heartbeat:Connect(function(dt: number)
			self:_advance(math.min(dt, 0.1))
		end)
	end
end

function Spring:_advance(dt: number)
	local w = self.Frequency * 2 * math.pi
	while dt > 0 do
		local h = math.min(dt, STEP)
		local accel = -w * w * (self.Value - self.Target) - 2 * self.Damping * w * self.Velocity
		self.Velocity += accel * h
		self.Value += self.Velocity * h
		dt -= h
	end
	if math.abs(self.Value - self.Target) < 0.01 and math.abs(self.Velocity) < 0.05 then
		self.Value, self.Velocity = self.Target, 0
		if self.Connection then
			self.Connection:Disconnect()
			self.Connection = nil
		end
	end
	self.OnStep(self.Value)
end

return Spring
