--!nonstrict
--[=[
	The sound of the local player taking a bomb or a totem out: played as the
	tool comes into their character's hands, whichever way it was taken -- the
	hotbar, its key. Guns sound their own (the blaster's Equip).

	Which a tool is goes by the attribute the server marks it with: IsBomb
	(BombsService), IsTotem (BarracksService).

	And putting away whatever is held, any of them, back into the hotbar
	(UNEQUIP_SOUND) -- the hands left empty: swapping one for another, it is
	what comes out that is heard.

	Each is one Sound, made once, fetched ahead and played again every time,
	as playPlacement plays its landing: a new copy for every play -- what
	SoundController makes -- is a moment loading before it is heard, and these
	answer a key press. Its volume, group and stretch are the catalog's and
	SoundFades', as SoundController would give it.
]=]

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")

local SoundCatalog = shared("SoundCatalog")
local SoundController = shared("SoundController")
local SoundFades = shared("SoundFades")

local LocalPlayer = Players.LocalPlayer

-- [attribute on the tool] = the sound of taking it out
local SOUNDS = {
	IsBomb = "BombEquip",
	IsTotem = "TotemEquip",
}
-- Put away: heard once the key press that did it is over and the hands are
-- still empty -- a swap has taken the next one out by then (Satchel puts one
-- away and takes the other out in the same moment)
local UNEQUIP_SOUND = "Unequip"

-- Past the end of any of them: the end of a stretch that has a start of its
-- own but runs on to the end (SoundFades' From)
local REGION_END = 3600

local EquipSoundsController = {
	-- [key] = its Sound, made once (_sound)
	_sounds = {},
}

-- The one Sound for `key`, made the first time it is asked for
function EquipSoundsController:_sound(key: string): Sound?
	local sound = self._sounds[key]
	if sound then
		return sound
	end
	local entry = SoundCatalog[key]
	if not entry then
		return nil
	end
	local variant = entry.Variants[1]
	sound = Instance.new("Sound")
	sound.Name = key
	sound.SoundId = variant.Id
	sound.Volume = variant.Volume
	sound.SoundGroup = SoundController:GetGroup(entry.Category)
	local fades = SoundFades[key]
	if fades and fades.From then
		sound.PlaybackRegionsEnabled = true
		sound.PlaybackRegion = NumberRange.new(fades.From, REGION_END)
	end
	sound.Parent = SoundService
	self._sounds[key] = sound
	return sound
end

-- `key` from the start of its stretch -- over itself, should it still be sounding
function EquipSoundsController:_play(key: string)
	local sound = self:_sound(key)
	if not sound then
		return
	end
	sound.TimePosition = if sound.PlaybackRegionsEnabled then sound.PlaybackRegion.Min else 0
	sound:Play()
end

-- The sound `tool` makes coming out: nil for anything not a bomb or a totem
local function soundOf(tool: Tool): string?
	for attribute, key in SOUNDS do
		if tool:GetAttribute(attribute) then
			return key
		end
	end
	return nil
end

-- A tool parented to the character is one in hand, and one going back to
-- the Backpack one put away
function EquipSoundsController:_watch(character: Model)
	character.ChildAdded:Connect(function(child)
		if not child:IsA("Tool") then
			return
		end
		local key = soundOf(child)
		if key then
			self:_play(key)
		end
	end)

	character.ChildRemoved:Connect(function(child)
		-- Back into the Backpack: put away, not used up, dropped or gone with
		-- the character
		if not (child:IsA("Tool") and child.Parent and child.Parent:IsA("Backpack")) then
			return
		end
		task.defer(function()
			if character.Parent and not character:FindFirstChildOfClass("Tool") then
				self:_play(UNEQUIP_SOUND)
			end
		end)
	end)
end

function EquipSoundsController:onInit() end

function EquipSoundsController:onStart()
	-- Made and fetched ahead, so even the first of each comes at once
	local sounds = {}
	for _, key in { SOUNDS.IsBomb, SOUNDS.IsTotem, UNEQUIP_SOUND } do
		table.insert(sounds, self:_sound(key))
	end
	task.spawn(function()
		ContentProvider:PreloadAsync(sounds)
	end)

	LocalPlayer.CharacterAdded:Connect(function(character)
		self:_watch(character)
	end)
	if LocalPlayer.Character then
		self:_watch(LocalPlayer.Character)
	end
end

return EquipSoundsController
