--!nonstrict

--[=[
	Buying one perk, for every perk.

	Each family differs only in which config holds its prices and which RPC
	applies it, so the flow itself lives here once. It was copied per family
	before, which is how the client came to read its price from the tree button
	while the server read it from the config -- two copies of a rule drift.

	The client's part is a courtesy check and the animation. The server charges
	and can still refuse: nothing here is trusted with a balance.
]=]

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local markPerkOwned = shared("markPerkOwned")
local Meteor = shared("Meteor")
local notifyError = shared("notifyError")
local SoundCatalog = shared("SoundCatalog")
local SoundFades = shared("SoundFades")

--[=[
	A perk bought: one Sound, made once, fetched ahead and played again every
	time, as EquipSoundsController plays its own -- a new copy for every play,
	what SoundController makes, is a moment loading before it is heard, half a
	second behind the click. Its volume, group, start and swell are the
	catalog's and SoundFades', as SoundController would give it.
]=]
local UNLOCK_SOUND = "PerkUnlock"
-- Past its end: SoundFades' From runs on to the end
local REGION_END = 3600
local unlockSound: Sound? = nil
local unlockVolume = 1
local unlockSwell: TweenInfo? = nil

local function getUnlockSound(): Sound?
	if unlockSound then
		return unlockSound
	end
	local entry = SoundCatalog[UNLOCK_SOUND]
	if not entry then
		return nil
	end
	local variant = entry.Variants[1]
	local sound = Instance.new("Sound")
	sound.Name = UNLOCK_SOUND
	sound.SoundId = variant.Id
	sound.Volume = variant.Volume
	sound.SoundGroup = shared("SoundController"):GetGroup(entry.Category)
	local fades = SoundFades[UNLOCK_SOUND]
	if fades and fades.From then
		sound.PlaybackRegionsEnabled = true
		sound.PlaybackRegion = NumberRange.new(fades.From, REGION_END)
	end
	if fades and fades.In then
		unlockSwell = TweenInfo.new(fades.In, Enum.EasingStyle.Linear)
	end
	sound.Parent = SoundService
	unlockVolume = variant.Volume
	unlockSound = sound
	return sound
end

local function playUnlockSound()
	local sound = getUnlockSound()
	if not sound then
		return
	end
	sound.TimePosition = if sound.PlaybackRegionsEnabled then sound.PlaybackRegion.Min else 0
	if unlockSwell then
		sound.Volume = 0
		TweenService:Create(sound, unlockSwell, { Volume = unlockVolume }):Play()
	end
	sound:Play()
end

-- Made and fetched as the game starts, so even the first perk is heard at once
task.defer(function()
	local sound = getUnlockSound()
	if sound then
		ContentProvider:PreloadAsync({ sound })
	end
end)

export type PerkSpec = {
	config: any, -- the family's config module: Dictionary, Capacity, MaxLevel
	request: any, -- the Net Rpc that applies it server-side
	label: string, -- what to call it in messages
}

return function(spec: PerkSpec, id: string, element: any, onSuccess: ((any) -> ())?)
	local config = spec.config

	-- The price comes from the config, keyed by the perk id -- the same lookup
	-- the server charges by, so the two cannot disagree about what this costs
	local level = config.Dictionary[id]
	local tier = level and config.Capacity[level]

	if not tier then
		warn(("[%s] perk %q has no entry in the config -- perklist and the config disagree")
			:format(spec.label, tostring(id)))
		return
	end

	-- Bought already: the button says so (markPerkOwned marks it)
	local instance = element and element._button and element._button._instance
	if instance and instance:GetAttribute("Owned") then
		notifyError("You already own this perk!")
		return
	end

	-- Bones, and this player's own: the tree is paid for out of what you picked
	-- up off dead zombies, not the shared money the tycoon pads run on
	local bones = Players.LocalPlayer:GetAttribute("Bones") or 0

	if bones < tier.price then
		notifyError(("Not enough bones! It costs %d bones, you have %d."):format(tier.price, bones))
		return
	end

	spec.request:Request(id)
		:andThen(function(success)
			if not success then
				-- Bones were checked above, so what is left is the order: a perk
				-- is bought only straight after the one before it
				notifyError("You can't buy this perk yet! Buy the one before it first.")
				return
			end

			markPerkOwned(element, spec.label)
			playUnlockSound()

			-- For anything keeping count of levels this side, the upgrade alert
			-- among them: not every family publishes its level anywhere else
			Meteor:Fire("PerkBought", spec.label, level)

			if onSuccess then
				onSuccess(success)
			end
		end)
		:catch(function(err)
			warn(("[%s] request failed:"):format(spec.label), err)
		end)
end
