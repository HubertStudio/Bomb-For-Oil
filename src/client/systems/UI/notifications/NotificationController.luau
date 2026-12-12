-- Authors: DevCrut
-- April 07, 2025

--[=[
	The game's messages, shown as the HUD's toasts (GameHud.Toasts): each one
	a little wooden plate over the hotbar, with a mark and a colour for its
	kind, popping in and fading out after it has been read. Up to four at a
	time; a fifth pushes the oldest out.

	  error        red, a cross, and the error sound (notifyError)
	  alert        lamp yellow, a star (notifyAlert)
	  info         cream, a tick (notifyInfo)
	  achievement  gold on a gold-rimmed plate, a sparkle (notifyAchievement)
	  boss         red on a gold-rimmed plate, a skull (the boss coming out)

	They are drawn over every other screen -- the upgrade tree included -- in
	a screen of their own, so a message is never hidden under the very window
	that caused it.
]=]

--// Services //--
local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")

--// Imports //--
local GameHud = shared("GameHud")
local SoundCatalog = shared("SoundCatalog")
local SoundController = shared("SoundController")

--// Controller //--

-- How long a message stays: long enough to read, never a blink
local MIN_SHOWN = 2.4
local MAX_SHOWN = 6
--[=[
	The error sound (SoundCatalog), one Sound made once, fetched ahead and
	played again for every error, as the equip sounds are: a new copy each time
	is a moment loading before it is heard, and an error answers a click.
]=]
local ERROR_SOUND = "UIError"
local errorSound: Sound? = nil

local GET_READING_TIME = function(text: string): number
	local characters = #(text:gsub("<[^>]+>", ""))
	local charsPerMinute = 1000
	local readingTimeMinutes = characters / charsPerMinute
	return readingTimeMinutes * 60
end

local NotificationController = {}

-- The error sound, made the first time it is asked for
local function getErrorSound(): Sound?
	if errorSound then
		return errorSound
	end
	local entry = SoundCatalog[ERROR_SOUND]
	if not entry then
		return nil
	end
	local variant = entry.Variants[1]
	local sound = Instance.new("Sound")
	sound.Name = ERROR_SOUND
	sound.SoundId = variant.Id
	sound.Volume = variant.Volume
	sound.SoundGroup = SoundController:GetGroup(entry.Category)
	sound.Parent = SoundService
	errorSound = sound
	return sound
end

function NotificationController:playErrorSound()
	local sound = getErrorSound()
	if sound then
		sound.TimePosition = 0
		sound:Play()
	end
end

--[=[
	Shows `message` for `decayTime` seconds (long enough to read it, by
	default), drawn as `kind`: "error", "alert", "info", "achievement" or
	"boss" ("info" by default).
]=]
function NotificationController:notify(message: string, decayTime: number?, kind: string?)
	local hud = GameHud.get()
	if not hud or not hud.Toasts then
		return
	end

	if decayTime == nil then
		decayTime = math.clamp(GET_READING_TIME(message) + 1.2, MIN_SHOWN, MAX_SHOWN)
	end

	hud.Toasts.push(kind or "info", message, decayTime)
end

function NotificationController:onStart()
	-- Built now, so the first message has its screen ready
	GameHud.get()

	-- The error sound made and fetched now, so even the first error is heard
	-- at once
	local sound = getErrorSound()
	if sound then
		task.spawn(ContentProvider.PreloadAsync, ContentProvider, { sound })
	end
end

function NotificationController:onInit()
end


return NotificationController
