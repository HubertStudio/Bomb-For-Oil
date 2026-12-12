--!nonstrict

--[=[
	Everyone's nametag (the user, 11-22, in the lobby; brought here 12-04: "look at lobby branch, and bring from
	there the nametag overhead with your rank"): their name, and over it their best wave -- one simple icon
	and the number, in the colour of its rank: bronze, silver, gold, platinum, diamond (WaveRanksConfig,
	waveNametag). In place of Roblox's own name over the head, which is put away.

	The best wave is the server's word: WaveRanksConfig.Attribute on each Player (NametagService), followed as it
	changes. Our own tag shows too -- but not in first person, where it would hang in front of the camera.

	The settings' Overhead switch (SettingsController; the user, 12-04: "1 toggle button for overhead (visible on
	invisible, for start should be visible)") puts every tag away on this screen while it is off, our own with
	them, and brings them back as it is turned on.

	In the Cutscene place every tag is away while its cutscene plays, and back as it ends (CUTSCENE_RUNNING).
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Observers = shared("Observers")
local isThirdPerson = shared("isThirdPerson")
local WaveRanksConfig = shared("WaveRanksConfig")
local waveNametag = shared("waveNametag")

-- How long a new character's head and humanoid are waited for
local PARTS_WAIT = 10

-- The settings' Overhead switch, on the LocalPlayer (SettingsController): the tags shown unless it is false
local OVERHEAD_SETTING = "SettingOverhead"
-- The Cutscene place's cutscene, playing while this is true on the LocalPlayer: from the join until it is over
-- (ReplicatedFirst.Cutscene, CutsceneClient). It makes our own character see-through and has actors of its
-- own, but a tag would still hang over each real head in its shots: every tag is away till then
local CUTSCENE_RUNNING = "CutsceneRunning"

local LocalPlayer = Players.LocalPlayer

local NametagController = {}

-- The wave `player`'s tag shows, or nil before the server has said
local function waveOf(player: Player): number?
	local wave = player:GetAttribute(WaveRanksConfig.Attribute)
	return if type(wave) == "number" then wave else nil
end

function NametagController:onInit() end

function NametagController:onStart()
	local own = nil -- our own character's tag
	-- Every other player's tag there is now, kept until its character goes
	local others = {}
	-- Whether the tags show at all (OVERHEAD_SETTING), and not while the cutscene plays (CUTSCENE_RUNNING)
	local function showing(): boolean
		return LocalPlayer:GetAttribute(OVERHEAD_SETTING) ~= false and LocalPlayer:GetAttribute(CUTSCENE_RUNNING) ~= true
	end
	local shown = showing()

	local function follow()
		shown = showing()
		for tag in others do
			tag:setVisible(shown)
		end
	end
	LocalPlayer:GetAttributeChangedSignal(OVERHEAD_SETTING):Connect(follow)
	LocalPlayer:GetAttributeChangedSignal(CUTSCENE_RUNNING):Connect(follow)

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

	-- Our own: away in first person, back zoomed out -- and away with the rest
	-- while the setting has them off
	RunService.Heartbeat:Connect(function()
		if own then
			own:setVisible(shown and isThirdPerson())
		end
	end)
end

return NametagController
