local RunService = game:GetService("RunService")

if RunService:IsServer() then
	return require(script.context.Server)
end

return require(script.context.Client)
