local playSoundFromSource = shared("playSoundFromSource")

--[=[
	Plays one sound picked at random from `folder`, through `target`.

	For repetitive sounds -- shooting above all -- where hearing the same clip on
	every shot is what makes a weapon sound cheap.
]=]
local function playRandomSoundFromSource(folder: Instance, target: Instance)
	local sounds = folder:GetChildren()
	if #sounds == 0 then
		return
	end

	playSoundFromSource(sounds[math.random(#sounds)], target)
end

return playRandomSoundFromSource
