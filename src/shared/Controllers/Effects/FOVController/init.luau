-- Module: FOVController
-- Date: 2024-10-15
-- Author: DevCrut

local Import = shared("Import")

local FOVHandler = shared("FOVHandler")


local Camera = Import.Workspace.CurrentCamera

local FOVController = {
	-- The field of view the effects multiply: the view's own, set by
	-- CameraFovController every frame (60 looking from the head, 70 zoomed
	-- out), and 70 until it has
	Base = 70,
	-- The effects running now. Made here rather than only in Init, which not
	-- every place calls (the gameplay place's first user is the blaster's
	-- zoom aiming down the sights), so the first effect never finds it missing
	_handlers = {},
}

-- What every effect running now multiplies the field of view by, together
function FOVController:GetMultiplier(): number
	local value = 1
	for _, handler in self._handlers or {} do
		value *= handler.Value.Value
	end
	return value
end

function FOVController:CreateFOV()
	return FOVHandler:new(self)
end

function FOVController:_CreatedHandler(handler)
	self._handlers[#self._handlers + 1] = handler
	self:_RenderFOV()
end

function FOVController:_DestroyedHandler(handler)
	for i, v in pairs(self._handlers) do
		if v == handler then
			table.remove(self._handlers, i)
			self:_RenderFOV()
		end
	end
end

function FOVController:_RenderFOV()
	Camera.FieldOfView = self.Base * self:GetMultiplier()
end

function FOVController:Init()
	self._handlers = {}
end

function FOVController:Start()
end

return FOVController