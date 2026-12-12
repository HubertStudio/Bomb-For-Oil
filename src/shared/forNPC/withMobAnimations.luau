local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AnimDir: Folder = ReplicatedStorage.Assets.Anims.Mobs

return function(mobId: string?, callback)
	if not mobId then
		warn("mobId is nil in withMobAnimations")
		return
	end

	local anims = {}
	for _, child in AnimDir:GetChildren() do
		if not child:IsA("Animation") then
			continue
		end
		anims[child.Name] = child
	end

	callback(anims)
end
