--!nonstrict
--[=[
	The lobby's music (the user, 11-23: "add in a loop night music 7 in the
	lobby"): the gameplay place's night music 7 (its SoundCatalog's
	MusicNight, at the volume it plays there), looped, faded in as the lobby
	loads.

	It follows the Settings screen's Music slider (SettingMusicVolume on the
	LocalPlayer): as loud as in the gameplay place at the slider's default,
	the UI's Sound.DefaultVolume, louder or quieter with it; at 0% it fades
	out and pauses, and fades back in where it was when raised.

	It also keeps the SFX slider (SettingSfxVolume, Axel 2026-12-04: "SFX
	sets every other game sound"): every Sound but the music, in the
	Workspace, SoundService and PlayerGui, is put in the SFX SoundGroup
	(UI's Sound.sfxGroup), whose volume follows the slider (1 at its
	default). A sound already in another group is left there.
]=]

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

-- Night music 7.mp3
local TRACK = { Id = "rbxassetid://71307048080605", Volume = 0.33 }
-- Seconds it fades in over as the lobby loads; quick as the Music slider moves
local FADE_IN = 3
local FADE_VOLUME = 0.2
-- The Settings screen's sliders, on the LocalPlayer
local MUSIC_SETTING = "SettingMusicVolume"
local SFX_SETTING = "SettingSfxVolume"

local MusicController = {}

function MusicController:onInit() end

function MusicController:onStart()
	local player = Players.LocalPlayer
	local UiSound = require(ReplicatedStorage:WaitForChild("UI"):WaitForChild("Sound"))

	local sound = Instance.new("Sound")
	sound.Name = "LobbyMusic"
	sound.SoundId = TRACK.Id
	sound.Looped = true
	sound.Volume = 0
	sound.Parent = SoundService
	task.spawn(function()
		ContentProvider:PreloadAsync({ sound })
	end)

	-- A slider's value, or its default before the Settings screen has set it
	local function setting(attribute: string): number
		local volume = player:GetAttribute(attribute)
		return if typeof(volume) == "number" then volume else UiSound.DefaultVolume
	end

	-- How loud the music should be now: nothing at 0%
	local function level(): number
		return TRACK.Volume * setting(MUSIC_SETTING) / UiSound.DefaultVolume
	end

	local fade: Tween? = nil
	local function apply(seconds: number)
		local target = level()
		if fade then
			fade:Cancel()
		end
		if target > 0 then
			if sound.IsPaused then
				sound:Resume()
			elseif not sound.IsPlaying then
				sound:Play()
			end
		end
		local tween = TweenService:Create(sound, TweenInfo.new(seconds, Enum.EasingStyle.Sine), { Volume = target })
		tween.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed and target == 0 and sound.IsPlaying then
				sound:Pause()
			end
		end)
		fade = tween
		tween:Play()
	end

	player:GetAttributeChangedSignal(MUSIC_SETTING):Connect(function()
		apply(FADE_VOLUME)
	end)
	apply(FADE_IN)

	-------------------------------------------------------------------- SFX

	local sfx = UiSound.sfxGroup()
	local function applySfx()
		sfx.Volume = setting(SFX_SETTING) / UiSound.DefaultVolume
	end
	player:GetAttributeChangedSignal(SFX_SETTING):Connect(applySfx)
	applySfx()

	-- Every sound but the music into the SFX group, now and as they come
	local function adopt(instance: Instance)
		if instance:IsA("Sound") and instance ~= sound and instance.SoundGroup == nil then
			instance.SoundGroup = sfx
		end
	end
	local function watch(root: Instance)
		root.DescendantAdded:Connect(adopt)
		for _, instance in root:GetDescendants() do
			adopt(instance)
		end
	end
	watch(workspace)
	watch(SoundService)
	task.spawn(function()
		watch(player:WaitForChild("PlayerGui"))
	end)
end

return MusicController
