-- Module: SoundController
-- Date: 2024-11-21
-- Author: DevCrut

local Import = shared("Import")
local SoundHandler = shared("SoundHandler")

--------------------------------------------------------------------------------
--// Controller //--
--------------------------------------------------------------------------------

local Assets = Import.ReplicatedStorage.Assets
local Sounds = Assets.Sounds

local SoundController = {}


function SoundController:GetSound(soundName: string)
	local currentSound = Sounds:FindFirstChild(soundName, true)
	if currentSound == nil then
		warn(`UNKNOWN SOUND ID AS {soundName}`)
		return self:GetSound("_DEFAULT_SOUND_")
	end

	return SoundHandler:new(currentSound:Clone())
end

function SoundController:_SetupSounds()
	for i, v in ipairs(Sounds:GetDescendants()) do
		if v.ClassName == "Sound" then
			v.Name = string.upper(v.Name)
		end
	end
end

function SoundController:Preload()
	self:_SetupSounds()
end

function SoundController:Init()
end

function SoundController:Start()
end

return SoundController