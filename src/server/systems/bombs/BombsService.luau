local Users = shared("Data")

local BombsService = {}

function BombsService:onInit()

end

function BombsService:onStart()
	Users:onReady(function(player)
		local rawPlayer = player:getInstance()

		local function giveEquippedBomb()
			local bombId = player:get("EquippedBomb")
			local character = rawPlayer.Character
			if not character then return end

			for _, tool in character:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute("IsBomb") then
					tool:Destroy()
				end
			end
			for _, tool in rawPlayer.Backpack:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute("IsBomb") then
					tool:Destroy()
				end
			end

			local bombModel = game.ReplicatedStorage.Assets.Bombs:FindFirstChild(bombId)
			if bombModel then
				local clone = bombModel:Clone()
				clone.Parent = rawPlayer.Backpack
			end
		end

		giveEquippedBomb()
		rawPlayer.CharacterAdded:Connect(function()
			task.wait()
			giveEquippedBomb()
		end)
	end)
end

return BombsService