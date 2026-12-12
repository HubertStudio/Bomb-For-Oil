--!nonstrict
local Net = shared("Net")
local Users = shared("Data")
local Guns = shared("Guns")

local ns = Net.Server("Guns")
local buyGunRpc = ns:Rpc("BuyGun")
local equipGunRpc = ns:Rpc("EquipGun")

local GunsService = {}

function GunsService:onInit() end

function GunsService:onStart()
	buyGunRpc:OnRequest(function(player, gunId)
		local user = Users:get(player.UserId)
		if not user then
			return false
		end

		local owned = user:get("OwnedGuns")
		for i, guns in owned do
			if table.find(guns, gunId) then
				return false -- already owns it
			end
		end

		local tier = string.sub(gunId, -2)
		local gunData = Guns[tier] and Guns[tier][gunId]
		if not gunData then
			return false
		end

		local tickets = user:get("Tickets")
		if tickets < gunData.Price then
			return false
		end

		user:take("Tickets", gunData.Price)
		user:push("OwnedGuns/" .. tier, gunId)
		return true
	end)

	equipGunRpc:OnRequest(function(player, gunId)
		-- player is the Aether wrapped user (Net resolves it via _userResolver)
		local user = player
		if not user then
			return false
		end

		local rawPlayer = player:getInstance()

		local owned = user:get("OwnedGuns")
		local ownsGun = false
		for _, guns in owned do
			if table.find(guns, gunId) then
				ownsGun = true
				break
			end
		end
		if not ownsGun then
			return false
		end

		local tier = string.sub(gunId, -2)

		-- Update equipped data regardless of whether a model exists yet
		user:set("EquippedGuns/" .. tier, gunId)

		-- Give tool if model exists in assets
		local weaponsFolder = game.ReplicatedStorage.Assets.Weapons
		local tierFolder = weaponsFolder:FindFirstChild(tier)
		local gunModel = tierFolder and tierFolder:FindFirstChild(gunId)

		if gunModel then
			local character = rawPlayer.Character
			if character then
				for _, tool in character:GetChildren() do
					if tool:IsA("Tool") and tool:GetAttribute("IsGun") then
						tool:Destroy()
					end
				end
			end
			for _, tool in rawPlayer.Backpack:GetChildren() do
				local tierTool = string.sub(tool.Name, -2)
				if tool:IsA("Tool") and tool:GetAttribute("IsGun") and tier == tierTool then
					tool:Destroy()
				end
			end
			local clone = gunModel:Clone()
			clone.Parent = rawPlayer.Backpack
		end

		return true
	end)

	Users:onReady(function(player)
		local rawPlayer = player:getInstance()

		local function giveEquippedGuns()
			local gunsId = player:get("EquippedGuns")
			local character = rawPlayer.Character
			if not character then return end

			for _, tool in character:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute("IsGun") then
					tool:Destroy()
				end
			end
			for _, tool in rawPlayer.Backpack:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute("IsGun") then
					tool:Destroy()
				end
			end

			local weaponsFolder = game.ReplicatedStorage.Assets.Weapons
			for tier, gunId in gunsId do
				if gunId and gunId ~= "" then
					local tierFolder = weaponsFolder:FindFirstChild(tier)
					local model = tierFolder and tierFolder:FindFirstChild(gunId)
					if model then
						local clone = model:Clone()
						clone.Parent = rawPlayer.Backpack
					end
				end
			end
		end

		giveEquippedGuns()
		rawPlayer.CharacterAdded:Connect(function()
			task.wait()
			giveEquippedGuns()
		end)
	end)
end

return GunsService
