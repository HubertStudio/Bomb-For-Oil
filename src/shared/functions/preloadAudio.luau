--!nonstrict
--[=[
	Fetches audio ahead, by its content ids.

	ContentProvider:PreloadAsync does not fetch audio from its id alone: given
	the string, it fails with "Asset type does not match requested type" and
	nothing comes down. So each id is given a Sound of its own to load, kept in
	SoundService's PreloadedSounds and never played: its audio stays loaded for
	every copy that plays it, and it is only ever asked for once. With `letGo`
	the Sound goes again once it has loaded -- a long music track, which only
	has to have come down ahead, not stay held.

	Yields until every one has loaded or failed to, as PreloadAsync does, and
	tells `onEach` how each went. Spawned, it fetches in the background.
]=]

local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")

local FOLDER_NAME = "PreloadedSounds"

-- [content id] = the Sound keeping its audio loaded
local kept: { [string]: Sound } = {}

local function folder(): Instance
	local found = SoundService:FindFirstChild(FOLDER_NAME)
	if not found then
		found = Instance.new("Folder")
		found.Name = FOLDER_NAME
		found.Parent = SoundService
	end
	return found
end

return function(ids: { string }, letGo: boolean?, onEach: ((string, Enum.AssetFetchStatus) -> ())?)
	local sounds = {}
	local passing = {}
	for _, id in ids do
		local sound = kept[id]
		if not sound then
			sound = Instance.new("Sound")
			sound.Name = string.match(id, "%d+") or id
			sound.SoundId = id
			-- Never played; silent should anything set it going
			sound.Volume = 0
			sound.Parent = folder()
			if letGo then
				table.insert(passing, sound)
			else
				kept[id] = sound
			end
		end
		table.insert(sounds, sound)
	end
	if #sounds == 0 then
		return
	end
	ContentProvider:PreloadAsync(sounds, onEach)
	for _, sound in passing do
		sound:Destroy()
	end
end
