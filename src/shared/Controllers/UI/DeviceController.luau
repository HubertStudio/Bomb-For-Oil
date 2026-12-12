-- Module: DeviceController
-- Date: 2025-01-12
-- Author: DevCrut

local Import = shared("Import")
local Signal = shared("Signal")

--------------------------------------------------------------------------------
--// Controller //--
--------------------------------------------------------------------------------

local DeviceController = {
	Device = "PC",
	Signals = {
		DeviceChanged = Signal:new(),
	},
}

DeviceController.Signals.DeviceChanged.Observe = function(_, callback: (string) -> any)
	local con = DeviceController.Signals.DeviceChanged:Connect(callback)

	task.spawn(function()
		callback(DeviceController.Device)
	end)

	return con
end


function DeviceController:_updateSignal()
	DeviceController.Signals.DeviceChanged:Fire(self.Device)
end

function DeviceController:_tryUpdateNewDevice(newDevice: string)
	if newDevice == self.Device then
		return
	end
	
	self.Device = newDevice
	self:_updateSignal()
end

function DeviceController:IsMobile()
	return self.Device == "Mobile"
end

function DeviceController:IsPC()
	return self.Device == "PC"
end

function DeviceController:IsConsole()
	return self.Device == "Console"
end

function DeviceController:Preload()
	if Import.UserInputService.GamepadEnabled == true then
		self:_tryUpdateNewDevice("Console")
	elseif Import.UserInputService.TouchEnabled == true and Import.UserInputService.KeyboardEnabled == false then
		self:_tryUpdateNewDevice("Mobile")
	else
		self:_tryUpdateNewDevice("PC")
	end
	
	Import.UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if gameProcessedEvent then
			return
		end
		
		if input.UserInputType == Enum.UserInputType.Touch then
			self:_tryUpdateNewDevice("Mobile")
		elseif input.UserInputType == Enum.UserInputType.Keyboard then
			self:_tryUpdateNewDevice("PC")
		elseif input.UserInputType == Enum.UserInputType.Gamepad1 then
			self:_tryUpdateNewDevice("Console")
		end
	end)
	
	Import.UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if gameProcessedEvent then
			return
		end

		if input.UserInputType == Enum.UserInputType.Touch then
			self:_tryUpdateNewDevice("Mobile")
		elseif input.UserInputType == Enum.UserInputType.Keyboard then
			self:_tryUpdateNewDevice("PC")
		elseif input.UserInputType == Enum.UserInputType.Gamepad1 then
			self:_tryUpdateNewDevice("Console")
		end
	end)
	
	Import.UserInputService.InputEnded:Connect(function(input: InputObject, gameProcessedEvent: boolean)
		if gameProcessedEvent then
			return
		end

		if input.UserInputType == Enum.UserInputType.Touch then
			self:_tryUpdateNewDevice("Mobile")
		elseif input.UserInputType == Enum.UserInputType.Keyboard then
			self:_tryUpdateNewDevice("PC")
		elseif input.UserInputType == Enum.UserInputType.Gamepad1 then
			self:_tryUpdateNewDevice("Console")
		end
	end)
end

function DeviceController:Init()
end

function DeviceController:Start()
end

return DeviceController