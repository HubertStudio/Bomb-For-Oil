local Users = shared("Data")
local OnboardingPhase = shared("OnboardingPhase")

local BombsService = {}

function BombsService:onInit()

end

function BombsService:onStart()
	Users:onReady(function(player)
		local rawPlayer = player:getInstance()

		local function giveEquippedBomb()
			-- None while the Cutscene place's cutscene plays: the gun is all a
			-- player carries there (CutsceneService)
			if OnboardingPhase.isCutscene() then
				return
			end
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