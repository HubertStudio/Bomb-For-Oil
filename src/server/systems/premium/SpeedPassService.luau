--!nonstrict

--[=[
	The 2x Speed pass (SpeedPassConfig) in the lobby too (the user, 11-22: "2x speed and infinite ammo gamepasses
	should work also here in lobby"): who owns it, published on the Player as SpeedPassConfig.Attribute -- true once
	owned (publishGamePass) -- and an owner walks at twice the lobby's speed: StarterPlayer's CharacterWalkSpeed
	(default.project.json), 22, becomes 44. Put on each character as it spawns, and on the one they have the moment
	they buy the pass.

	Owns and BaseBonus are the gameplay place's own (its SpeedPassService). There BaseBonus goes on the speed its
	Speed perk sets (its UpgradeTreeService); the lobby has no perks, so here it goes on the lobby's own speed.
]=]

local Players = game:GetService("Players")
local StarterPlayer = game:GetService("StarterPlayer")

local SpeedPassConfig = shared("SpeedPassConfig")
local publishGamePass = shared("publishGamePass")

local SpeedPassService = {}

-- Whether `player` owns the 2x Speed pass, as far as this server knows
function SpeedPassService:Owns(player: Player): boolean
	return player:GetAttribute(SpeedPassConfig.Attribute) == true
end

-- Studs a second the pass adds to `player`'s walk speed: for an owner, the lobby's speed once more, so it doubles;
-- nothing for anyone else
function SpeedPassService:BaseBonus(player: Player): number
	if not self:Owns(player) then
		return 0
	end
	return StarterPlayer.CharacterWalkSpeed * (SpeedPassConfig.BaseMultiplier - 1)
end

-- `player`'s character walking at the lobby's speed, with the pass's bonus on top
local function applySpeed(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = StarterPlayer.CharacterWalkSpeed + SpeedPassService:BaseBonus(player)
	end
end

function SpeedPassService:onInit() end

function SpeedPassService:onStart()
	publishGamePass(SpeedPassConfig.PassId, SpeedPassConfig.Attribute, "SpeedPass")

	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character)
			character:WaitForChild("Humanoid", 10)
			applySpeed(player)
		end)
		-- Owned as they join (looked up then), or bought here: at once, on the character they have
		player:GetAttributeChangedSignal(SpeedPassConfig.Attribute):Connect(function()
			applySpeed(player)
		end)
		if player.Character then
			applySpeed(player)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

return SpeedPassService
