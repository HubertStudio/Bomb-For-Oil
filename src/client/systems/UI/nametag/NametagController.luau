--!nonstrict

--[=[
	Everyone's nametag in the lobby (the user, 11-22): their name, and over it their best wave -- one simple icon
	and the number, in the colour of its rank: bronze, silver, gold, platinum, diamond (WaveRanksConfig,
	waveNametag). In place of Roblox's own name over the head, which is put away.

	The best wave is the server's word: WaveRanksConfig.Attribute on each Player (NametagService), followed as it
	changes. Our own tag shows too -- but not in first person, where it would hang in front of the camera.

	The Settings screen's Overhead switch (SettingOverhead on the LocalPlayer; Axel, 2026-12-04: shown by
	default) puts every tag away on this screen while it is off, our own with them, and brings them back as it
	is turned on. The same as the gameplay place's NametagController.
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Observers = shared("Observers")
local isThirdPerson = shared("isThirdPerson")
local WaveRanksConfig = shared("WaveRanksConfig")
local waveNametag = shared("waveNametag")

-- In Studio only: every tag shows this wave, to see a rank from any account (12, 64, 120, 175, 230 show each of
-- them). Live servers ignore it.
local PREVIEW_WAVE: number? = nil

-- How long a new character's head and humanoid are waited for
local PARTS_WAIT = 10

-- The Settings screen's Overhead switch, on the LocalPlayer: the tags shown unless it is false
local OVERHEAD_SETTING = "SettingOverhead"

local LocalPlayer = Players.LocalPlayer

local NametagController = {}

-- The wave `player`'s tag shows, or nil before the server has said
local function waveOf(player: Player): number?
	if PREVIEW_WAVE and RunService:IsStudio() then
		return PREVIEW_WAVE
	end
	local wave = player:GetAttribute(WaveRanksConfig.Attribute)
	return if type(wave) == "number" then wave else nil
end

function NametagController:onInit() end

function NametagController:onStart()
	local own = nil -- our own character's tag
	-- Every other player's tag there is now, kept until its character goes
	local others = {}
	-- Whether the tags show at all (OVERHEAD_SETTING)
	local shown = LocalPlayer:GetAttribute(OVERHEAD_SETTING) ~= false

	LocalPlayer:GetAttributeChangedSignal(OVERHEAD_SETTING):Connect(function()
		shown = LocalPlayer:GetAttribute(OVERHEAD_SETTING) ~= false
		for tag in others do
			tag:setVisible(shown)
		end
	end)

	Observers.observeCharacter(function(player, character)
		local head = character:WaitForChild("Head", PARTS_WAIT)
		local humanoid = character:WaitForChild("Humanoid", PARTS_WAIT)
		if not (head and humanoid and character.Parent) then
			return nil
		end
		-- Roblox's own name over the head: ours says it now
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None

		local tag = waveNametag.new(head, player.DisplayName)
		tag:setWave(waveOf(player))
		local changed = player:GetAttributeChangedSignal(WaveRanksConfig.Attribute):Connect(function()
			tag:setWave(waveOf(player))
		end)
		if player == LocalPlayer then
			own = tag
		else
			others[tag] = true
			tag:setVisible(shown)
		end
		return function()
			changed:Disconnect()
			if own == tag then
				own = nil
			end
			others[tag] = nil
			tag:destroy()
		end
	end)

	-- Our own: away in first person, back zoomed out -- and away with the rest while the setting has them off
	RunService.Heartbeat:Connect(function()
		if own then
			own:setVisible(shown and isThirdPerson())
		end
	end)
end

return NametagController
