-- Module: SoundHandler
-- Date: 2024-11-21
-- Author: DevCrut

local Import = shared("Import")

local Janitor = shared("Janitor")

-- The same sound is not started again within this many seconds of the last
-- time (canPlaySound)
local MIN_GAP = 0.08

-- [SoundId] = when that sound last started (os.clock)
local lastStarted = {}

--[=[
	Whether a sound may start now: not if the exact same sound -- the same
	SoundId, whatever name it was asked for by -- started less than MIN_GAP
	seconds ago. Copies of one sound a frame or two apart are heard as one,
	only louder -- a crowd dying to one mortar shell -- and each is another
	instance put in the world to play and clean up.
]=]
local function canPlaySound(soundId: string): boolean
	if soundId == "" then
		return true
	end

	local now = os.clock()
	local last = lastStarted[soundId]
	if last and now - last < MIN_GAP then
		return false
	end

	lastStarted[soundId] = now
	return true
end

--------------------------------------------------------------------------------
--// Binder //--
--------------------------------------------------------------------------------

local SoundHandler = {}

-- The same rule, for a sound started some other way (SoundController:CanPlay)
SoundHandler.CanPlay = canPlaySound

function SoundHandler:new(soundObject: Sound)
	local self = setmetatable({
		Janitor = Janitor:new(),
		-- Not played after all: the same sound had only just started (Play)
		Skipped = false,
	}, {__index = SoundHandler})
	

	local baseSoundOrigin = Import.Workspace

	self.Source = nil
	self.Sound = soundObject
	-- Only made once a pitch is asked for (SetPitch). Left on every sound at
	-- an octave of 1 it changed nothing, and a pitch shifter holds back what
	-- it plays by the window it works over: every sound came out late.
	self.PitchEffect = nil
	self:_updateSource()

	return self
end

function SoundHandler:_updateSource()
	-- Skipped by Play: the sound is gone and goes nowhere
	if self.Skipped then
		return
	end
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
	if not self.PitchEffect then
		self.PitchEffect = Instance.new("PitchShiftSoundEffect")
		self.PitchEffect.Parent = self.Sound
	end
	self.PitchEffect.Octave = pitch
	return self
end

function SoundHandler:Play(stack: boolean?)
	-- The exact same sound started a moment ago (canPlaySound): this copy is
	-- neither played nor put in the world, and is let go at once. What is
	-- chained after this -- DestroyOnFinish, DestroyIn -- finds nothing to do.
	-- Not asked at all for one that may `stack` on it: that one always plays,
	-- and holds back no other.
	if not stack and not canPlaySound(self.Sound.SoundId) then
		self.Skipped = true
		self.Sound:Destroy()
		return self
	end

	if self.Source == nil then
		self:SetSource(Import.Workspace)
	end
	self.Sound:Play()
	return self
end


function SoundHandler:DestroyOnFinish()
	if self.Skipped then
		return self
	end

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
	if self.Skipped then
		return self
	end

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