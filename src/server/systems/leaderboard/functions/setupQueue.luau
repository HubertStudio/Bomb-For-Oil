local ReplicatedStorage = shared("ReplicatedStorage")

-- Libraries
local Queue = shared("Queue")

-- Root

-- Constants
local UPDATE_INTERVAL = 1

return function()
	local updateQueue = Queue.new()

	task.spawn(function()
		while task.wait(UPDATE_INTERVAL) do
			if not updateQueue:isEmpty() then
				local updateCallback = updateQueue:dequeue()
				if updateCallback and typeof(updateCallback) == "function" then
					updateCallback()
				end
			end
		end
	end)

	local function _update(updateCallback: () -> ())
		updateQueue:enqueue(updateCallback)
	end

	local updateHooks = {
		Global = shared("updateGlobal"),
	}

	return function(leaderboardType: string)
		local leaderboardHook = updateHooks[leaderboardType]
		if not leaderboardHook then
			error("Invalid leaderboard type: " .. leaderboardType)
		end

		return function() end
	end
end
