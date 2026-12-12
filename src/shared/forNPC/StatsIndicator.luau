--local ReplicatedStorage = game:GetService("ReplicatedStorage")

--local TEMPLATE = ReplicatedStorage.Assets.Interface.StatsIndicator
--local Spr = shared("Spr")

local StatsIndicator = {}
StatsIndicator.__index = StatsIndicator

-- Constructor
function StatsIndicator.new(...)
	local self = setmetatable({}, StatsIndicator)
	self:_init(...)
	return self
end

function StatsIndicator:_init(root:Model,data)
	--self._screen = TEMPLATE:Clone()
	--self._screen.Parent = root:FindFirstChild("neck",true)
	
	--self._hpLabel = self._screen:FindFirstChild("HealthLabel",true)
	--self._hpBar = self._screen:FindFirstChild("HPBar",true)
end

function StatsIndicator:UpdateHealth(healthValue:number)
	--healthValue = math.clamp(healthValue, 0, 100)
	--self._hpLabel.Text = `{healthValue}/100` -- todo: change this out from testing
	
	--local formattedHealth = math.clamp(healthValue/100, 0, 1)
	--Spr.target(self._hpBar,0.6,3,{
	--	Size = UDim2.fromScale(formattedHealth,1),
	--	BackgroundColor3 =  Color3.new(1 - formattedHealth, formattedHealth, 0)
	--})
end

function StatsIndicator:Disable()
	self._screen.Enabled = false
end

function StatsIndicator:Destroy()
end

return StatsIndicator
