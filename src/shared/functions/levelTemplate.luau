--!nonstrict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- How long a level that is not there yet is waited for -- it may still be
-- replicating as the game starts -- before a lower one stands in for it
local LEVEL_WAIT = 3

-- Missing levels already warned about, so each is said once
local warned = {}

--[=[
	The model a tycoon building is built from at `level`:
	ReplicatedStorage.Assets[folder][level][modelName].

	When that level has no model -- a level the server went past the assets
	for -- the highest level below it that has one stands in, with a warning
	naming what is missing, rather than the building vanishing: its old model
	is already gone by the time the new one is looked for, and waiting forever
	for a level that never comes left nothing standing at all.

	Nil only when there is no level of it at all.
]=]
return function(folder: string, level: number, modelName: string): Model?
	local levels = ReplicatedStorage:WaitForChild("Assets"):WaitForChild(folder)

	local holder = levels:WaitForChild(tostring(level), LEVEL_WAIT)
	local template = holder and holder:WaitForChild(modelName, LEVEL_WAIT)
	if template then
		return template
	end

	for lower = level - 1, 0, -1 do
		local stand = levels:FindFirstChild(tostring(lower))
		local model = stand and stand:FindFirstChild(modelName)
		if model then
			local key = folder .. "/" .. level
			if not warned[key] then
				warned[key] = true
				warn(("levelTemplate: Assets.%s has no level %d %s -- showing level %d instead"):format(
					folder, level, modelName, lower))
			end
			return model
		end
	end

	warn(("levelTemplate: Assets.%s has no %s at level %d or below"):format(folder, modelName, level))
	return nil
end
