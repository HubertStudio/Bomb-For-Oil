-- UI sounds. Sound.play(name) plays one of the sounds below at its own volume. Every one plays through the SFX
-- SoundGroup (Sound.sfxGroup), which follows the Settings screen's SFX slider (SettingSfxVolume; its volume is
-- set by MusicController, which also puts every other non-music sound in it). Speed changes the pitch, so one
-- sound can do two jobs: the switch clicks higher turning on than off.
--
-- The sounds are the .wav files in assets/sounds (from the Game Menu & UI pack), uploaded by
-- tools/upload-sounds.luau, which writes their ids to SoundIds.luau. To swap one, replace its .wav, keeping the
-- name, and upload again. Volumes start out evening up the files' different loudness; tune them by ear here.
--
-- The buttons and windows sound as the gameplay place's do (the user, 11-23), one sound each (GAME, from its
-- SoundCatalog) instead of the pack's:
--   press    a button going down     its button click 3 (the one that clicks at once and is over quickly)
--   switch   a toggle flipped        the same click, pitched by speed
--   open     a window opening        MenuOpen
--   close    a window closing        MenuClose, from 0.3 s in (the user: "the close button should sound 0.3 s
--                                    earlier")
--   denied   not allowed             its error sound (UIError)
-- Gameplay plays them at their own volumes; here they follow the SFX slider, as loud as there at its default
-- (DefaultVolume). Nothing sounds on hovering a button (the user: "i dont want the whoosh sound when i hover").
--
-- Every sound is one Sound, made once, fetched ahead (Sound.preload) and played again each time: a new copy is a
-- moment loading before it's heard -- up to half a second behind the press it answers, even with its audio
-- fetched (the gameplay place's InstantSound). Played again while still sounding, it starts over.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")

local SoundIds = require(script.Parent.SoundIds)

local Sound = {}

-- The Music and SFX sliders until the player moves them (the Settings screen starts them here). At this value
-- the SFX group is at 1, the game as it is mixed.
Sound.DefaultVolume = 0.67

-- The SoundGroup every sound but the music plays through, in SoundService
local SFX_GROUP = "SFX"

-- The SFX SoundGroup, made the first time it is asked for
function Sound.sfxGroup(): SoundGroup
	local group = SoundService:FindFirstChild(SFX_GROUP)
	if not (group and group:IsA("SoundGroup")) then
		group = Instance.new("SoundGroup")
		group.Name = SFX_GROUP
		group.Parent = SoundService
	end
	return group
end

-- name = { Volume, Speed (optional) } -- source file in the pack, and where it plays
Sound.List = {
	press = { Volume = 0.3 }, -- Buttons 6: a button going down
	tick = { Volume = 0.25 }, -- Click 6: the volume slider's steps
	switch = { Volume = 0.3 }, -- Click 28: a settings switch flipping
	open = { Volume = 0.9 }, -- Wooshes 7, rising: a popup opening
	close = { Volume = 0.6 }, -- Wooshes 9, falling: a popup closing
	claim = { Volume = 0.75 }, -- Musical 8: claiming the daily reward
	sparkle = { Volume = 1.2 }, -- Chimes 7: the sparkle laid over the claim
	buy = { Volume = 0.45 }, -- Layered 10: buying gear or opening a crate with cash
	equip = { Volume = 0.6 }, -- Buttons 20: equipping gear
	teleport = { Volume = 0.5 }, -- Layered 35, rising: teleporting
	denied = { Volume = 0.75 }, -- Notif & Pop up 18: can't afford it
	night = { Volume = 0.7 }, -- Musical 16, falling: night starts
	day = { Volume = 0.3 }, -- Musical 11, rising: day starts
}

-- The gameplay place's own (its SoundCatalog's id and volume), played instead of the pack's under these names:
-- From, seconds into it that it starts; Gap, seconds within which it plays no more (a double click is one)
local CLICK = { Id = "rbxassetid://127998673422910", Volume = 0.77, Gap = 0.03 } -- ButtonClick3
local GAME = {
	press = CLICK,
	switch = CLICK,
	open = { Id = "rbxassetid://86938256071752", Volume = 0.15, Gap = 0.1 }, -- MenuOpen
	close = { Id = "rbxassetid://96635093853604", Volume = 0.4, Gap = 0.1, From = 0.3 }, -- MenuClose
	denied = { Id = "rbxassetid://121454663030926", Volume = 0.34, Gap = 0 }, -- UIError
}
Sound.Game = GAME

-- [id] = its one Sound
local held: { [string]: Sound } = {}

local function soundFor(id: string?): Sound?
	if not id or id == "" then
		return nil
	end
	local sound = held[id]
	if not sound then
		sound = Instance.new("Sound")
		sound.Name = "UI_" .. (id:match("%d+$") or "sound")
		sound.SoundId = id
		sound.SoundGroup = Sound.sfxGroup()
		sound.Parent = SoundService
		held[id] = sound
	end
	return sound
end

-- What a name plays: its Sound, volume (before the setting), speed, start and gap; nil for nothing
local function resolve(name: string): (Sound?, number, number, number, number)
	local ours = GAME[name]
	if ours then
		return soundFor(ours.Id), ours.Volume, 1, ours.From or 0, ours.Gap
	end
	local def = Sound.List[name]
	if not def then
		return nil, 0, 1, 0, 0
	end
	return soundFor(SoundIds[name]), def.Volume, def.Speed or 1, 0, 0
end

-- [name] = os.clock() it last played
local lastPlayed: { [string]: number } = {}

function Sound.play(name: string, speed: number?)
	local sound, volume, ownSpeed, from, gap = resolve(name)
	if not sound then
		return
	end
	local now = os.clock()
	if now - (lastPlayed[name] or -math.huge) < gap then
		return
	end
	lastPlayed[name] = now
	-- The SFX group scales them all by the slider. The gameplay place's sounds play at their own volume (as loud as
	-- there at the default), the pack's at DefaultVolume times theirs (as loud as before the SFX slider)
	if not GAME[name] then
		volume *= Sound.DefaultVolume
	end
	sound.Volume = volume
	sound.PlaybackSpeed = speed or ownSpeed
	sound.TimePosition = from
	sound:Play()
end

function Sound.preload()
	local sounds = {}
	for name in Sound.List do
		local sound = resolve(name)
		if sound and not table.find(sounds, sound) then
			table.insert(sounds, sound)
		end
	end
	task.spawn(function()
		ContentProvider:PreloadAsync(sounds)
	end)
end

return Sound
