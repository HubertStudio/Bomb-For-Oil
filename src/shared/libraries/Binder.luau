
local Import = shared("Import")
if Import.RunService:IsServer() then
	return shared("Binder_Server")
else
	return shared("Binder_Client")
end
