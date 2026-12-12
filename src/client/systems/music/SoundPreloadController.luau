--!nonstrict
--[=[
	Every sound effect fetched as the game starts, in the background, and kept
	loaded for as long as it runs, so none is heard late -- the first time it
	plays or any other: a sound not fetched yet only starts once it has
	downloaded, a good fraction of a second after what it is for, and one whose
	audio nothing holds any more is loaded again by the next copy of it.

	  SoundCatalog  every take of every key but the Music's, each kept loaded
	                by a Sound of its own (preloadAudio) for every copy that
	                plays it (SoundController, InstantSound)
	  the place's   the Sounds under ReplicatedStorage.Assets -- the blasters'
	                hit marker and the like -- and of its Sounds folder, which
	                SoundController plays the place's own from, the ones still
	                played (PLACE_SOUNDS)
	  the backpack  a gun's own Sounds -- its shots, its reload -- as it is
	                handed out, before it is first fired

	All but the Music: those tracks are a hundred megabytes between them, too
	much to pull down on joining, and the ones that must come in on a cue are
	fetched by what plays them (MusicController, SpawnIntroController). Those
	ask for theirs in onInit, ahead of this.

	A sound that will not load is named in the Output, once.
]=]

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SoundCatalog = shared("SoundCatalog")
local preloadAudio = shared("preloadAudio")

local SKIP_CATEGORY = "Music"

-- What the game still plays by name from ReplicatedStorage.Assets.Sounds
-- (SoundController:GetSound): the rest of that folder is left from before the
-- catalog, and some of it is not allowed in this experience -- asked for, it
-- only fills the Output with "not authorized" errors
local PLACE_SOUNDS_FOLDER = "Sounds"
local PLACE_SOUNDS = { "BOMBEXPLOSION", "Shoot", "_DEFAULT_SOUND_" }

local SoundPreloadController = {}

-- [content id] = true, once named for not loading
local warned = {}

-- How each one went: named in the Output, once, if it did not load
local function report(contentId: string, status: Enum.AssetFetchStatus)
	if status ~= Enum.AssetFetchStatus.Success and not warned[contentId] then
		warned[contentId] = true
		warn(("SoundPreloadController: %s did not load (%s)"):format(contentId, status.Name))
	end
end

-- Fetches `sounds` in the background
local function fetch(sounds: { Sound })
	if #sounds == 0 then
		return
	end
	task.spawn(function()
		ContentProvider:PreloadAsync(sounds, report)
	end)
end

-- The Sounds under `root`
local function soundsIn(root: Instance): { Sound }
	local found = {}
	for _, descendant in root:GetDescendants() do
		if descendant:IsA("Sound") then
			table.insert(found, descendant)
		end
	end
	return found
end

-- Sounds come in to the backpack a frame's worth at a time: fetched together
local arriving = {}
local fetchQueued = false

local function fetchSoon(sound: Sound)
	table.insert(arriving, sound)
	if fetchQueued then
		return
	end
	fetchQueued = true
	task.defer(function()
		fetchQueued = false
		local batch = arriving
		arriving = {}
		fetch(batch)
	end)
end

-- A backpack's Sounds, those in it now and those that come
local function watchBackpack(backpack: Instance)
	for _, sound in soundsIn(backpack) do
		fetchSoon(sound)
	end
	backpack.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("Sound") then
			fetchSoon(descendant)
		end
	end)
end

function SoundPreloadController:onInit() end

function SoundPreloadController:onStart()
	-- The catalog's, by their uploads
	local ids = {}
	for _, entry in SoundCatalog do
		if entry.Category ~= SKIP_CATEGORY then
			for _, variant in entry.Variants do
				table.insert(ids, variant.Id)
			end
		end
	end
	task.spawn(preloadAudio, ids, false, report)

	local sounds = {}
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	if assets then
		local placeSounds = assets:FindFirstChild(PLACE_SOUNDS_FOLDER)
		for _, sound in soundsIn(assets) do
			if not (placeSounds and sound:IsDescendantOf(placeSounds)) then
				table.insert(sounds, sound)
			end
		end
		if placeSounds then
			for _, name in PLACE_SOUNDS do
				local sound = placeSounds:FindFirstChild(name, true)
				if sound and sound:IsA("Sound") then
					table.insert(sounds, sound)
				end
			end
		end
	end
	fetch(sounds)

	-- A new backpack with every life
	local player = Players.LocalPlayer
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		watchBackpack(backpack)
	end
	player.ChildAdded:Connect(function(child)
		if child:IsA("Backpack") then
			watchBackpack(child)
		end
	end)
end

return SoundPreloadController
