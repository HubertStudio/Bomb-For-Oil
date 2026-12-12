-- Module: UIButtonBinder
-- Date: 2024-10-16
-- Author: DevCrut

local Import = shared("Import")

local Binder = shared("Binder")
local UIHoverSounds = shared("UIHoverSounds")

local UIButtonBinder = Binder({
	Tag = "ADD_COLLECTION_SERVICE_TAG_IF_NEEDED",
})

function UIButtonBinder:Start(buttonAnimation)
	local button = self.Instance :: TextButton
	-- Hovered and left, heard here rather than in the animation: OnDeselect
	-- also puts a button back when it is unbound, which is no leaving
	self.Janitor:Add(button.MouseEnter:Connect(function()
		UIHoverSounds.select()
		buttonAnimation.OnSelect(self.Instance)
	end))
	self.Janitor:Add(button.MouseLeave:Connect(function()
		UIHoverSounds.deselect(button)
		buttonAnimation.OnDeselect(self.Instance)
	end))
	self.Janitor:Add(button.MouseButton1Down:Connect(function()
		buttonAnimation.OnMouseButton1Down(self.Instance)
	end))
	self.Janitor:Add(button.MouseButton1Up:Connect(function()
		buttonAnimation.OnMouseButton1Up(self.Instance)
	end))
	
	self.Janitor:Add(function() -- return to original position
		if self.Instance.Parent ~= nil then
			buttonAnimation.OnDeselect(self.Instance)
		end
	end)
end

function UIButtonBinder:Stop()
end

return UIButtonBinder