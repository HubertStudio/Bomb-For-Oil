-- Module: SoundHandler
-- Date: 2024-11-21
-- Author: DevCrut

local Import = shared("Import")

local Janitor = shared("Janitor")

--------------------------------------------------------------------------------
--// Binder //--
--------------------------------------------------------------------------------

local SoundHandler = {}

function SoundHandler:new(soundObject: Sound)
	local self = setmetatable({
		Janitor = Janitor:new()
	}, {__index = SoundHandler})
	

	local baseSoundOrigin = Import.Workspace

	self.Source = nil
	self.Sound = soundObject
	self.PitchEffect = Instance.new("PitchShiftSoundEffect")
	self.PitchEffect.Parent = self.Sound
	self.PitchEffect.Octave = 1
	self:_updateSource()

	return self
end

function SoundHandler:_updateSource()
	self.Sound.Parent = self.Source
end

function SoundHandler:SetLooped(bool: boolean)
	if bool == true then
		self.Sound.Looped = true
	else
		self.Sound.Looped = false
	end
	return self
end

function SoundHandler:SetSource(source: Instance | PlayerGui)
	self.Source = source
	self:_updateSource()
	return self
end

function SoundHandler:SetVolume(volume:number)
	self.Sound.Volume = volume
	return self
end

function SoundHandler:SetPlaybackSpeed(speed: number)
	self.Sound.PlaybackSpeed = speed
	return self
end

function SoundHandler:SetPitch(pitch: number)
	self.PitchEffect.Octave = pitch
	return self
end

function SoundHandler:Play()
	if self.Source == nil then
		self:SetSource(Import.Workspace)
	end
	self.Sound:Play()
	return self
end


function SoundHandler:DestroyOnFinish()
	local conn1 = self.Sound.Ended:Connect(function()
		if self.Sound.Looped == true then
			return
		end

		self:Destroy()
	end)

	self.Janitor:Add(function()
		conn1:Disconnect()
	end, nil, "Destroyer")

	return self
end

function SoundHandler:DestroyIn(deltaTime: number)
	local task = task.delay(deltaTime, function()
		self:Destroy()
	end)

	self.Janitor:Add(task, nil, "Destroyer")
	return self
end

function SoundHandler:Destroy()
	if self.Sound then
		self.Sound:Destroy()
	end
	self.Janitor:Destroy()
end

return SoundHandler