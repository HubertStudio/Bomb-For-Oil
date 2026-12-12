-- Module: BlurController
-- Date: 2024-10-15
-- Author: DevCrut

local Import = shared("Import")

local BlurHandler = shared("BlurHandler")


local Camera = Import.Workspace.CurrentCamera

local BlurController = {}

function BlurController:CreateBlur()
	return BlurHandler:new(self)
end

function BlurController:_CreatedHandler(handler)
	self._handlers[#self._handlers + 1] = handler
	self:_RenderBlur()
end

function BlurController:_DestroyedHandler(handler)
	for i, v in pairs(self._handlers) do
		if v == handler then
			table.remove(self._handlers, i)
			self:_RenderBlur()
		end
	end
end

function BlurController:_RenderBlur()
	local value = 0
	for i, v in pairs(self._handlers) do
		value = math.max(v.Value.Value, value)
	end
	
	self.Blur.Size = value
end

function BlurController:Init()
	self._handlers = {}
	self.Blur = Instance.new("BlurEffect", Camera)
	self.Blur.Size = 0
end

function BlurController:Start()
end

return BlurController