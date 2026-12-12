return function(interval: number, callback: () -> ())
	task.spawn(function()
		while task.wait(interval) do
			callback()
		end
	end)
end
