-- How much louder than its own Volume a gun's sound plays, by its name in the
-- gun's Sounds folder. Every gun's Equip is at 0.25 against the 0.5 of its
-- shots and magazine, and through the world bus's compressor it could barely
-- be heard taking the gun out.
local VOLUME_BOOST = {
	Equip = 4,
}

-- Each gun's shots a touch higher or lower than the others', so no two guns of
-- a tier sound quite alike: by its id (G<number>T<tier>, GunsService), one of
-- SHOT_PITCH_STEPS steps SHOT_PITCH_STEP apart, centred on the recording --
-- 0.96 to 1.04, under a semitone either way. 7 and 11 share nothing, so every
-- gun of a tier (ten at most) lands on a step of its own; the tier turns them
-- round, so the same number in the next tier is on another. A gun named
-- otherwise (the Tesla gun) shoots as recorded.
local SHOT_PITCH_STEP = 0.008
local SHOT_PITCH_STEPS = 11

local function shotPitch(gun: Instance?): number
	local number, tier = string.match(if gun then gun.Name else "", "^G(%d+)T(%d+)$")
	if not (number and tier) then
		return 1
	end
	local step = ((tonumber(number) :: number) * 7 + (tonumber(tier) :: number) * 3) % SHOT_PITCH_STEPS
	return 1 + (step - (SHOT_PITCH_STEPS - 1) / 2) * SHOT_PITCH_STEP
end

-- Fetched at the first sound, not at load: the blaster's libraries are loaded
-- where SoundController is not wanted
local soundController = nil

local function playSoundFromSource(playerTemplate: AudioPlayer, target: Instance)
	-- Every sound silenced (SoundController:Hush): these go through the Audio
	-- busses rather than a SoundGroup, so they are held back here instead
	soundController = soundController or shared("SoundController")
	if soundController and soundController.IsHushed and soundController:IsHushed() then
		return
	end

	local audioPlayer = playerTemplate:Clone()
	audioPlayer.Volume *= VOLUME_BOOST[playerTemplate.Name] or 1
	-- A shot (one of the gun's Sounds.Shoot), at its gun's own pitch
	local folder = playerTemplate.Parent
	if folder and folder.Name == "Shoot" then
		audioPlayer.PlaybackSpeed *= shotPitch(playerTemplate:FindFirstAncestorOfClass("Tool"))
	end
	audioPlayer.Parent = target

	local wire = Instance.new("Wire")
	wire.SourceInstance = audioPlayer
	wire.TargetInstance = target
	wire.Parent = audioPlayer

	audioPlayer:Play()
	audioPlayer.Ended:Once(function()
		audioPlayer:Destroy()
	end)
end

return playSoundFromSource
