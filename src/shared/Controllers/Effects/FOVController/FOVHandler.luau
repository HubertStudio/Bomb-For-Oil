-- Module: FOVHandler
-- Date: 2024-10-15
-- Author: DevCrut

local Import = shared("Import")

local Janitor = shared("Janitor")

local FOVHandler = {}

function FOVHandler:new(super: {})
	local val = Instance.new("NumberValue")
	val.Value = 1
	val.Changed:Connect(function()
		super:_RenderFOV()
	end)
	
	local self = setmetatable({
		Super = super,
		Value = val,
		
		Janitor = Janitor:new(),
	}, {__index = FOVHandler})
	
	self.Janitor:Add(self.Value)
	self.Janitor:Add(function()
		self.Value.Value = 1
		self.Super:_RenderFOV()
	end)
	self.Super:_CreatedHandler(self)
	
	return self
end

function FOVHandler:SetFOV(value: number, tweenTime: number?)
	Import.TweenService:Create(self.Value, TweenInfo.new(tweenTime), {Value = value}):Play()
	return self
end

function FOVHandler:Destroy()
	self.Super:_DestroyedHandler(self)
	self.Janitor:Destroy()
end

return FOVHandler