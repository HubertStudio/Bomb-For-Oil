-- Module: BlurHandler
-- Date: 2024-10-15
-- Author: DevCrut

local Import = shared("Import")

local Janitor = shared("Janitor")

local BlurHandler = {}

function BlurHandler:new(super: {})
	local val = Instance.new("NumberValue")
	val.Value = 0
	val.Changed:Connect(function()
		super:_RenderBlur()
	end)
	
	local self = setmetatable({
		Super = super,
		Value = val,
		
		Janitor = Janitor:new(),
	}, {__index = BlurHandler})
	
	self.Janitor:Add(self.Value)
	self.Janitor:Add(function()
		self.Value.Value = 0
		self.Super:_RenderBlur()
	end)
	self.Super:_CreatedHandler(self)
	
	return self
end

function BlurHandler:SetBlur(value: number, tweenTime: number?)
	Import.TweenService:Create(self.Value, TweenInfo.new(tweenTime), {Value = value}):Play()
	return self
end

function BlurHandler:Destroy()
	self.Super:_DestroyedHandler(self)
	self.Janitor:Destroy()
end

return BlurHandler