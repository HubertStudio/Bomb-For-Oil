local Users = shared("Data")
local OnboardingPhase = shared("OnboardingPhase")
local Observers = shared("Observers")
local TotemConfig = shared("TotemConfig")

-- The tag BarracksService puts on everything standing on the grid. A totem is
-- placed through the same path, so its part carries it too.
local PLACED_TAG = "PlacedDefence"

-- Every buff a totem can give, published on workspace as Totem<Name> so any
-- client UI can read the server-wide total
local BUFFS = { "Dollars", "Bones", "Petrol", "CriticalChance", "Defences" }

local TotemsService = {
	-- [placed part] = the totem's buffs, only while it stands on the ground
	_placed = {},
}

--[=[
	The total percent every placed totem adds to `buff`, for everyone. Totems
	stack: two +2% Dollars totems are 4.
]=]
function TotemsService:GetBonus(buff: string): number
	local total = 0

	for _, buffs in self._placed do
		total += buffs[buff] or 0
	end

	return total
end

--[=[
	`amount` with the placed totems' percent for `buff` added on top.
]=]
function TotemsService:Apply(buff: string, amount: number): number
	return amount * (1 + self:GetBonus(buff) / 100)
end

function TotemsService:_publish()
	for _, buff in BUFFS do
		local bonus = self:GetBonus(buff)
		workspace:SetAttribute("Totem" .. buff, if bonus > 0 then bonus else nil)
	end
end

function TotemsService:onInit()

end

function TotemsService:onStart()
	-- Globally buffing only while on the ground: a placed totem counts from the
	-- moment its part exists until the part is gone
	Observers.observeTag(PLACED_TAG, function(part)
		local buffs = TotemConfig[part:GetAttribute("Defence")]
		if not buffs then
			return function() end
		end

		self._placed[part] = buffs
		self:_publish()

		return function()
			self._placed[part] = nil
			self:_publish()
		end
	end)

	Users:onReady(function(player)
		local rawPlayer = player:getInstance()

		local function giveEquippedTotem()
			-- None while the Cutscene place's cutscene plays: nothing is placed
			-- there, and the gun is all a player carries (CutsceneService)
			if OnboardingPhase.isCutscene() then
				return
			end
			local totemId = player:get("EquippedTotem")
			local character = rawPlayer.Character
			if not character then return end

			for _, tool in character:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute("IsTotem") then
					tool:Destroy()
				end
			end
			for _, tool in rawPlayer.Backpack:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute("IsTotem") then
					tool:Destroy()
				end
			end

			-- None equipped: a new player has no totem until they buy one in the lobby (Schema)
			if type(totemId) ~= "string" or totemId == "" then
				return
			end

			local totems = game.ReplicatedStorage.Assets:FindFirstChild("Totems")
			if not totems then
				warn("[Totems] no ReplicatedStorage.Assets.Totems folder")
				return
			end

			local totemModel = totems:FindFirstChild(totemId)
			if totemModel then
				local clone = totemModel:Clone()
				-- Marked here rather than trusted to be set on the asset, so the
				-- cleanup above always finds it
				clone:SetAttribute("IsTotem", true)
				clone.Parent = rawPlayer.Backpack
			else
				warn("[Totems] no totem tool named", totemId, "in Assets.Totems")
			end
		end

		giveEquippedTotem()
		rawPlayer.CharacterAdded:Connect(function()
			task.wait()
			giveEquippedTotem()
		end)
	end)
end

return TotemsService
