local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

-- Gone after half a second of the world's: longer in slow motion
local worldClock = shared("worldClock")
local zombieHitEffect = shared("zombieHitEffect")

local blasterObjects = ReplicatedStorage.Assets.Blaster.Objects

local environmentImpactTemplate = blasterObjects.EnvironmentImpact

local function impactEffect(position: Vector3, normal: Vector3, isCharacter: boolean)
	-- A zombie hit has its own: a flash and sparks, nothing wet (zombieHitEffect)
	if isCharacter then
		zombieHitEffect(position, normal)
		return
	end

	local impact = environmentImpactTemplate:Clone()
	impact.CFrame = CFrame.lookAlong(position, normal)
	impact.Parent = Workspace

	--impact.SparkEmitter:Emit(10)
	--impact.CircleEmitter:Emit(2)

	worldClock.delay(0.5, function()
		impact:Destroy()
	end)
end

return impactEffect
