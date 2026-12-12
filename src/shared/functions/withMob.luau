local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RIGS_FOLDER_NAME = "Rigs"
local WAIT_TIMEOUT = 10

-- Hands `callback` the prefab model named `mobName` from ReplicatedStorage.Rigs.
-- The callback stays un-cloned; callers clone it themselves.
--
-- Resolves synchronously when the rig is already replicated, which is the normal
-- case and keeps NPCSystem:_CreateNPC's entity bookkeeping in the same frame as
-- the spawn. Only falls back to waiting off-thread when it is not there yet, and
-- gives up with a warning rather than yielding forever on a missing rig.
local function withMob(mobName: string, callback: (Model) -> ())
	local rigs = ReplicatedStorage:FindFirstChild(RIGS_FOLDER_NAME)
	local prefab = rigs and rigs:FindFirstChild(mobName)

	if prefab then
		callback(prefab)
		return
	end

	task.spawn(function()
		local folder = ReplicatedStorage:WaitForChild(RIGS_FOLDER_NAME, WAIT_TIMEOUT)
		if not folder then
			warn(("withMob: no %s folder in ReplicatedStorage"):format(RIGS_FOLDER_NAME))
			return
		end

		local model = folder:WaitForChild(mobName, WAIT_TIMEOUT)
		if not model then
			warn(("withMob: no rig named '%s' in %s"):format(mobName, RIGS_FOLDER_NAME))
			return
		end

		callback(model)
	end)
end

return withMob
