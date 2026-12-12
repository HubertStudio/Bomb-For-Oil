--!nonstrict
--[=[
	Sounds heard the moment what they are for happens: one Sound per catalog
	key, made the first time it is asked for, fetched ahead (preload) and
	played again every time.

	SoundController makes a new copy of a sound for every play, and a new copy
	is a moment loading before it is heard -- up to half a second behind a key
	press, a look or a hover, even with its audio already fetched. One kept and
	replayed has nothing left to load. Its volume, group, start and swell are
	the catalog's and SoundFades', as SoundController would give it.

	Flat (2D), and one at a time per key: played again while still sounding,
	it starts over -- or, made with `at`, out in the world on a part of its
	own. Client only.
]=]

local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local SoundCatalog = shared("SoundCatalog")
local SoundFades = shared("SoundFades")

-- Past the end of any of them: SoundFades' From runs on to the end
local REGION_END = 3600

-- [key] = { sound, volume, swell, heardAt, dying }
local held = {}

local InstantSound = {}

-- The one Sound for `key` and what it plays by, made the first time
local function get(key: string)
	local entry = held[key]
	if entry then
		return entry
	end
	local catalogEntry = SoundCatalog[key]
	if not catalogEntry then
		return nil
	end
	local variant = catalogEntry.Variants[1]
	local sound = Instance.new("Sound")
	sound.Name = key
	sound.SoundId = variant.Id
	sound.Volume = variant.Volume
	sound.SoundGroup = shared("SoundController"):GetGroup(catalogEntry.Category)
	local fades = SoundFades[key]
	if fades and fades.From then
		sound.PlaybackRegionsEnabled = true
		sound.PlaybackRegion = NumberRange.new(fades.From, REGION_END)
	end
	sound.Parent = SoundService
	entry = {
		sound = sound,
		volume = variant.Volume,
		swell = if fades and fades.In then TweenInfo.new(fades.In, Enum.EasingStyle.Linear) else nil,
		heardAt = -math.huge,
	}
	held[key] = entry
	return entry
end

-- Makes and fetches `keys` in the background, so even the first play of each
-- comes at once
function InstantSound.preload(keys: { string })
	local sounds = {}
	for _, key in keys do
		local entry = get(key)
		if entry then
			table.insert(sounds, entry.sound)
		end
	end
	task.spawn(function()
		ContentProvider:PreloadAsync(sounds)
	end)
end

-- How long `key` plays for, from the start of its stretch, in seconds: 0
-- until its audio has loaded
function InstantSound.length(key: string): number
	local entry = get(key)
	if not entry then
		return 0
	end
	local sound = entry.sound
	local from = if sound.PlaybackRegionsEnabled then sound.PlaybackRegion.Min else 0
	return math.max(sound.TimeLength - from, 0) / sound.PlaybackSpeed
end

--[=[
	Plays `key` from the start of its stretch:

	  volume  times its catalog volume (1)
	  gap     not again within this many seconds of the last time it was (0)
	  from    this many seconds further in, for one started late (0)

	False if it did not: no such key, or within the gap.
]=]
function InstantSound.play(key: string, options: { volume: number?, gap: number?, from: number? }?): boolean
	local entry = get(key)
	if not entry then
		return false
	end
	local now = os.clock()
	if now - entry.heardAt < (options and options.gap or 0) then
		return false
	end
	entry.heardAt = now
	-- Played again while dying away (stop): heard afresh instead
	if entry.dying then
		entry.dying:Cancel()
		entry.dying = nil
	end

	local volume = entry.volume * (options and options.volume or 1)
	local sound = entry.sound
	sound.TimePosition = (if sound.PlaybackRegionsEnabled then sound.PlaybackRegion.Min else 0)
		+ (options and options.from or 0)
	if entry.swell then
		sound.Volume = 0
		TweenService:Create(sound, entry.swell, { Volume = volume }):Play()
	else
		sound.Volume = volume
	end
	sound:Play()
	return true
end

-- Stops `key` if it is sounding, dying away over `fade` seconds rather than
-- cut dead (0)
function InstantSound.stop(key: string, fade: number?)
	local entry = held[key]
	if not (entry and entry.sound.IsPlaying) or entry.dying then
		return
	end
	local sound = entry.sound
	if not fade or fade <= 0 then
		sound:Stop()
		return
	end
	local dying = TweenService:Create(sound, TweenInfo.new(fade, Enum.EasingStyle.Linear), { Volume = 0 })
	entry.dying = dying
	dying.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed and entry.dying == dying then
			entry.dying = nil
			sound:Stop()
		end
	end)
	dying:Play()
end

export type Placed = {
	play: (options: { volume: number?, pitch: number?, heardMax: number? }?) -> boolean,
	stop: (fade: number?) -> (),
	destroy: () -> (),
}

-- [key] = those of its Sounds out in the world (at) started within earshot --
-- the camera inside the far end of their roll-off -- that may still be
-- sounding, for a key played with `heardMax`
local heard: { [string]: { [Sound]: boolean } } = {}

-- How many of `key`'s are sounding within earshot now
local function countHeard(key: string): number
	local playing = heard[key]
	if not playing then
		return 0
	end
	local count = 0
	for sound in playing do
		if sound.IsPlaying and sound.Parent then
			count += 1
		else
			playing[sound] = nil
		end
	end
	return count
end

--[=[
	The same, out in the world, for a sound that has to come with something
	seen there -- a mortar's report with its shell: `key` kept ready on
	`source`, a part or an attachment, each of its variants a Sound of its own
	made now and fetched ahead, carrying as far as the catalog says --
	`copies` of each (1), for one played again before it has died away (a
	canon's, two or three times a second).

	`play` sounds its variants in turn, 1, 2, 1 ..., each from where SoundFades
	starts it, and their copies in turn after them: `volume` times its catalog
	volume (1), `pitch` a random speed up to that share either side of normal
	(0), and `heardMax`: not at all while this many of the key, from wherever,
	are sounding within earshot already -- a row of canons firing together --
	nor from out of earshot, where there is nothing to hear. A copy played
	again while still sounding starts over. False if it did not play.
	`stop` stops those of them sounding, dying away over `fade` seconds rather
	than cut dead (0) -- a machine gun's burst, its gun gone quiet. `destroy`
	lets them go. Nil for no such key.
]=]
function InstantSound.at(key: string, source: Instance, copies: number?): Placed?
	local catalogEntry = SoundCatalog[key]
	if not catalogEntry then
		return nil
	end
	local fades = SoundFades[key]
	-- In the order they play: each variant's first copy, then each one's
	-- second ...
	local sounds = {}
	local variantOf = {}
	for _ = 1, math.max(copies or 1, 1) do
		for index, variant in catalogEntry.Variants do
			local sound = Instance.new("Sound")
			sound.Name = key
			sound.SoundId = variant.Id
			sound.Volume = variant.Volume
			sound.SoundGroup = shared("SoundController"):GetGroup(catalogEntry.Category)
			if catalogEntry.RollOff then
				sound.RollOffMinDistance = catalogEntry.RollOff[1]
				sound.RollOffMaxDistance = catalogEntry.RollOff[2]
			end
			if catalogEntry.RollOffMode then
				sound.RollOffMode = (Enum.RollOffMode :: any)[catalogEntry.RollOffMode]
			end
			-- Its variant's own start where the key's variants differ, as
			-- SoundController gives it
			local start = fades and ((fades.Variants and fades.Variants[index]) or fades).From
			if start then
				sound.PlaybackRegionsEnabled = true
				sound.PlaybackRegion = NumberRange.new(start, REGION_END)
			end
			sound.Parent = source
			table.insert(sounds, sound)
			table.insert(variantOf, variant)
		end
	end
	task.spawn(function()
		ContentProvider:PreloadAsync(sounds)
	end)

	local turn = 0
	-- [sound] = its fade, while it is dying away (stop)
	local dying: { [Sound]: Tween } = {}
	return {
		play = function(options)
			local heardMax = options and options.heardMax
			if heardMax then
				local camera = workspace.CurrentCamera
				local far = if catalogEntry.RollOff then catalogEntry.RollOff[2] else math.huge
				local position = if source:IsA("Attachment")
					then (source :: Attachment).WorldPosition
					else (source :: BasePart).Position
				-- Out of earshot it would not be heard; within it, one more
				-- than that many would only pile onto the others
				if camera and (camera.CFrame.Position - position).Magnitude > far then
					return false
				end
				if countHeard(key) >= heardMax then
					return false
				end
			end

			turn = turn % #sounds + 1
			local sound = sounds[turn]
			-- Played again while dying away (stop): heard afresh instead
			if dying[sound] then
				dying[sound]:Cancel()
				dying[sound] = nil
			end
			local pitch = options and options.pitch or 0
			sound.Volume = variantOf[turn].Volume * (options and options.volume or 1)
			sound.PlaybackSpeed = 1 + (math.random() * 2 - 1) * pitch
			sound.TimePosition = if sound.PlaybackRegionsEnabled then sound.PlaybackRegion.Min else 0
			sound:Play()
			if heardMax then
				local playing = heard[key] or {}
				heard[key] = playing
				playing[sound] = true
			end
			return true
		end,
		stop = function(fade)
			for _, sound in sounds do
				if not sound.IsPlaying or dying[sound] then
					continue
				end
				if not fade or fade <= 0 then
					sound:Stop()
					continue
				end
				local tween = TweenService:Create(sound, TweenInfo.new(fade, Enum.EasingStyle.Linear), { Volume = 0 })
				dying[sound] = tween
				tween.Completed:Connect(function(state)
					if state == Enum.PlaybackState.Completed and dying[sound] == tween then
						dying[sound] = nil
						sound:Stop()
					end
				end)
				tween:Play()
			end
		end,
		destroy = function()
			for _, tween in dying do
				tween:Cancel()
			end
			table.clear(dying)
			for _, sound in sounds do
				sound:Destroy()
			end
		end,
	}
end

return InstantSound
