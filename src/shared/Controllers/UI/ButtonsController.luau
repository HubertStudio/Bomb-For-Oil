-- Module: ButtonsController
-- Date: 2024-10-15
-- Author: DevCrut

local Import = shared("Import")
local ButtonTypes = shared("ButtonTypes")
local UIButtonBinder = shared("UIButtonBinder")



local ButtonsController = {}

function ButtonsController:AnimateUIButton(button, buttonType)
	UIButtonBinder:Bind(button):Start(buttonType)
end

function ButtonsController:DeanimateUIButton(button)
	UIButtonBinder:Bind(button):Stop()
end

function ButtonsController:Init()
end

function ButtonsController:Start()
end

return ButtonsController