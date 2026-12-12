local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")

return function(Interval: number, Callback: () -> ())
	local Time = 0
	local DropInterval = Interval * 10

	local Connection = RunService.Heartbeat:Connect(Profiler.wrap("Clock timers", function(DeltaTime)
		Time += DeltaTime

		if Time > DropInterval then
			Time = 0

			Callback()
		elseif Time > Interval then
			Time -= Interval

			Callback()
		end
	end))

	return function()
		Connection:Disconnect()
	end
end
