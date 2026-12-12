--!nonstrict

local AnimPilot = {}
AnimPilot.__index = AnimPilot

local function loadTrack(animator, animation)
	local track:AnimationTrack = animator:LoadAnimation(animation)
	if animation:GetAttribute("Looped") then
		track.Looped = true
	else
		track.Looped = false
	end
	return track
end

function AnimPilot.new(animator, animationsConfig)
	local self = setmetatable({}, AnimPilot)

	self.Animator = animator
	self._animations = {}
	self._currentName = nil
	self._currentTrack = nil
	self._endedConn = nil
	self._baseName = nil

	for name, value in pairs(animationsConfig or {}) do
		if typeof(value) == "Instance" then
			local track = loadTrack(animator, value)
			self._animations[name] = {
				type = "single",
				tracks = { track },
			}
		elseif typeof(value) == "table" then
			local tracks = {}
			for _, anim in ipairs(value) do
				table.insert(tracks, loadTrack(animator, anim))
			end
			self._animations[name] = {
				type = "group",
				tracks = tracks,
				index = 1,
			}
		end
	end

	return self
end

function AnimPilot:_disconnectEnded()
	if self._endedConn then
		self._endedConn:Disconnect()
		self._endedConn = nil
	end
end

-- Play(name, isBase, fadeTime, weight, speed)
function AnimPilot:Play(name, isBase, fadeTime, weight, speed)
	local entry = self._animations[name]
	if not entry then return end

	if isBase then
		self._baseName = name
	end

	if self._currentTrack then
		self._currentTrack:Stop(fadeTime or 0.1)
	end

	self:_disconnectEnded()

	local track

	if entry.type == "single" then
		track = entry.tracks[1]
	else
		local idx = entry.index or 1
		local tracks = entry.tracks
		if idx > #tracks then
			idx = 1
		end
		track = tracks[idx]
		entry.index = idx + 1
		if entry.index > #tracks then
			entry.index = 1
		end
	end

	self._currentName = name
	self._currentTrack = track

	track:Play(fadeTime or 0.1, weight or 1, speed or 1)

	self._endedConn = track.Stopped:Connect(function()
		local finishedName = self._currentName
		self._currentName = nil
		self._currentTrack = nil
		self:_disconnectEnded()

		if self._baseName and finishedName ~= self._baseName then
			self:Play(self._baseName, true, fadeTime)
		end
	end)
end

function AnimPilot:Stop(fadeTime)
	if self._currentTrack then
		self._currentTrack:Stop(fadeTime or 0.1)
	end
	self:_disconnectEnded()
	self._currentName = nil
	self._currentTrack = nil
end

function AnimPilot:GetCurrent()
	return self._currentName, self._currentTrack
end

return AnimPilot
