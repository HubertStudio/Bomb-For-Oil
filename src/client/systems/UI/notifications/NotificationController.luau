-- Authors: DevCrut
-- April 07, 2025

--[=[
	The game's messages, shown as the gameplay place shows them (the user,
	11-23: "bring the error notification from gameplay branch"): toasts, each
	one a little wooden plate over the hotbar, with a mark and a colour for
	its kind, popping in and fading out after it has been read. Up to four at
	a time; a fifth pushes the oldest out. Drawn by the UI's Toasts
	(ReplicatedStorage.UI.Components.Toasts), in a screen of their own over
	every other one, so a message is never hidden under the very window that
	caused it.

	  error        red, a cross, and the error sound (notifyError)
	  alert        lamp yellow, a star, and the alert chime (notifyAlert)
	  info         cream, a tick (notifyInfo)
	  achievement  gold on a gold-rimmed plate, a sparkle
	  boss         red on a gold-rimmed plate, a skull

	The screens' own refusals (a buy without the tickets: Toasts.error) come
	here too, through notifyError, so they sound and repeat as every other.

	(Lobby) Its sounds are played by their ids, as the gameplay place's
	SoundCatalog has them: the lobby's SoundController has no catalog to find
	them by.
]=]

--// Services //--
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

--// Imports //--
local Toasts = require(ReplicatedStorage:WaitForChild("UI"):WaitForChild("Components"):WaitForChild("Toasts"))

--// Controller //--

-- How long a message stays: long enough to read, never a blink
local MIN_SHOWN = 2.4
local MAX_SHOWN = 6
-- The gameplay place's "UIError" and "UIAlert" (its SoundCatalog)
local ERROR_SOUND = { Id = "rbxassetid://121454663030926", Volume = 0.34 }
local ALERT_SOUND = { Id = "rbxassetid://92086082548526", Volume = 0.59 }
-- Seconds within which more alerts make no more sound
local ALERT_GAP = 1

local GET_READING_TIME = function(text: string): number
	local characters = #(text:gsub("<[^>]+>", ""))
	local charsPerMinute = 1000
	local readingTimeMinutes = characters / charsPerMinute
	return readingTimeMinutes * 60
end

-- A UI sound, played on this client only, fetched as the lobby loads so the
-- first message is not silent
local function uiSound(name: string, entry): Sound
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = entry.Id
	sound.Volume = entry.Volume
	sound.Parent = SoundService
	task.spawn(function()
		ContentProvider:PreloadAsync({ sound })
	end)
	return sound
end

local errorSound = uiSound("NotificationError", ERROR_SOUND)
local alertSound = uiSound("NotificationAlert", ALERT_SOUND)
local lastAlert = -math.huge

local NotificationController = {}

function NotificationController:playErrorSound()
	SoundService:PlayLocalSound(errorSound)
end

-- The alert chime: once, however many alerts come within ALERT_GAP
function NotificationController:playAlertSound()
	local now = os.clock()
	if now - lastAlert < ALERT_GAP then
		return
	end
	lastAlert = now
	SoundService:PlayLocalSound(alertSound)
end

--[=[
	Shows `message` for `decayTime` seconds (long enough to read it, by
	default), drawn as `kind`: "error", "alert", "info", "achievement" or
	"boss" ("info" by default).
]=]
function NotificationController:notify(message: string, decayTime: number?, kind: string?)
	if decayTime == nil then
		decayTime = math.clamp(GET_READING_TIME(message) + 1.2, MIN_SHOWN, MAX_SHOWN)
	end
	Toasts.push(kind or "info", message, decayTime)
end

function NotificationController:onStart()
	-- The screens' refusals, shown as every other error: the error sound, and
	-- the same one again within a second only once
	local notifyError = shared("notifyError")
	Toasts.onError(function(message: string)
		notifyError(message)
	end)
end

function NotificationController:onInit()
end


return NotificationController
