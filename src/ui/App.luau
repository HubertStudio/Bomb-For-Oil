-- The running UI, for game code. Main starts the screens (ScreenManager) when the player joins; game scripts that
-- open screens or listen to them get the manager from here, waiting for Main if it hasn't started yet:
--   local manager = require(ReplicatedStorage.UI.App).await()
--   manager:Show("Weapons")

local App = {}

App.Manager = nil
local waiting = {}

-- Called once by Main, with the manager it made.
function App.start(manager)
	App.Manager = manager
	for _, thread in waiting do
		task.spawn(thread, manager)
	end
	table.clear(waiting)
end

-- The manager, once Main has made it (waits until then).
function App.await()
	if App.Manager then
		return App.Manager
	end
	table.insert(waiting, coroutine.running())
	return coroutine.yield()
end

return App
