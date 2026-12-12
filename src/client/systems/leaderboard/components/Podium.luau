local Players: Players = game:GetService("Players")

local Podium = {}
Podium.__index = Podium

function Podium.new()
	local self = setmetatable({}, Podium)

	--local character = Players:CreateHumanoidModelFromUserId()

	return self
end

function Podium:Destroy() end

return Podium