local ReplicatedStorage = shared("ReplicatedStorage")

local EffectsController = {}

function EffectsController:onStart()
    local assets = ReplicatedStorage:WaitForChild("Assets")
    local effects = assets:WaitForChild("Effects")
    local licurici =  effects:WaitForChild("Licurici") :: any
    if licurici then 
        licurici.Position  = Vector3.new(-14.407, -65.663, 120.275)
        licurici.Parent = workspace
    end

end

return EffectsController