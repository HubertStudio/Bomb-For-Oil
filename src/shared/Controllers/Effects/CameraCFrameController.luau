-- Module: CameraCFrameController
-- Date: 2026-03-18
-- Author: DevCrut

local Import = shared("Import")
local Profiler = shared("Profiler")

--------------------------------------------------------------------------------
--// Controller //--
--------------------------------------------------------------------------------

local CameraCFrameController = {
	_cameraHandlers = {}
}

function CameraCFrameController:OverwriteCameraCFrame(callback: () -> CFrame)
	local camera = Import.Workspace.CurrentCamera
	if not camera then
		return
	end

	local struct = {
		_andThenParams = {},
		_stopped = false,
		_initialCall = true,
	}
	
	local id = Import.HttpService:GenerateGUID()
	Import.RunService:BindToRenderStep(id, Enum.RenderPriority.Camera.Value, Profiler.wrap("Camera.Effects", function(dt)
		local cframe, status = callback(struct._initialCall)
		camera.CFrame = cframe

		struct._initialCall = false
		if status == true then
			struct:Disconnect()
			
			local args = struct._andThenParams[1]
			if args ~= nil then
				table.remove(struct._andThenParams, 1)
				local handler = CameraCFrameController:OverwriteCameraCFrame(unpack(args))
				
				for _, params in ipairs(struct._andThenParams) do
					handler:AndThen(table.unpack(params))
				end
			end
		end
	end))

	function struct:AndThen(...)
		if struct._stopped == true then
			return struct
		end

		struct._andThenParams[#struct._andThenParams + 1] = {...}
		return struct
	end
	function struct:Disconnect()
		if struct._stopped == true then
			return
		end

		struct._stopped = true
		Import.RunService:UnbindFromRenderStep(id)
	end
	function struct:Destroy()
		struct:Disconnect()
	end

	return struct
end

function CameraCFrameController:Init()
	--local added = function(chr)
	--	Import.Workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable
	--end
	
	--if Import.Players.LocalPlayer.Character then
	--	added()
	--end
	--Import.Players.LocalPlayer.CharacterAdded:Connect(function()
	--	added()
	--end)
end

function CameraCFrameController:Start()
end

return CameraCFrameController