local NPCSystem = shared("NPCSystem")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local NetworkSettings = shared("NetworkSettings")
local NETWORK_SYNC_REMOTE_FOLDER_NAME = NetworkSettings.NETWORK_SYNC_REMOTE_FOLDER_NAME

local NPCController = {
    _activeSystem = nil, 
    
}

function NPCController:onStart()

    self._activeSystem = NPCSystem.new()
	self._activeSystem:Start()
end

-- The live NPC system, for anything that needs where a zombie is being drawn --
-- the tower projectiles, which home onto the rendered position rather than the
-- last one the server sent. Nil until onStart has run.
function NPCController:GetSystem()
	return self._activeSystem
end

function NPCController:onInit()

end

return NPCController