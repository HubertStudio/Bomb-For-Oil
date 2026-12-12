-- Module: AnimationClassic
-- Date: 2024-10-15
-- Author: DevCrut

local Import = shared("Import")
local SoundController = shared("SoundController")
local Utils = shared("Utils")

local CAMERA = Import.Workspace.CurrentCamera

local AnimationClassic = {
	OnSelect = function(ui)
		local relativeSize = ui.AbsoluteSize / CAMERA.ViewportSize
		local maxSize = math.max(relativeSize.X, relativeSize.Y)
		
		local scaleIncrease = 0.1
		if maxSize <= 0.05 then
			scaleIncrease = 0.3
		end
		
		SoundController:GetSound("ButtonHover"):Play():DestroyOnFinish()
		Import.TweenService:Create(ui.Move, 
			TweenInfo.new(0.3, Enum.EasingStyle.Quint),
			{Size = UDim2.new(1 + scaleIncrease, 0, 1 + scaleIncrease, 0)}
		):Play()
	end,
	OnDeselect = function(ui)
		Import.TweenService:Create(ui.Move, 
			TweenInfo.new(0.3, Enum.EasingStyle.Quint),
			{Size = UDim2.new(1, 0, 1, 0)}
		):Play()
	end,
	OnMouseButton1Down = function(ui)
		local relativeSize = ui.AbsoluteSize / CAMERA.ViewportSize
		local maxSize = math.max(relativeSize.X, relativeSize.Y)

		local scaleDecrease = 0.2
		if maxSize <= 0.05 then
			scaleDecrease = 0.4
		end
		
		Import.TweenService:Create(ui.Move, 
			TweenInfo.new(0.3, Enum.EasingStyle.Quint),
			{Size = UDim2.new(1 - scaleDecrease, 0, 1 - scaleDecrease, 0)}
		):Play()
		SoundController:GetSound(Utils:PickClickSound()):Play():DestroyOnFinish()
	end,
	OnMouseButton1Up = function(ui)
		Import.TweenService:Create(ui.Move, 
			TweenInfo.new(0.3, Enum.EasingStyle.Quint),
			{Size = UDim2.new(1, 0, 1, 0)}
		):Play()
	end,
}

return AnimationClassic