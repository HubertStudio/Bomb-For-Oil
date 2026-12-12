--!nonstrict
-- Settings popup (StarterGui > Settings), opened over the HUD, with two tabs.
--   Settings: Music and SFX volume sliders, and the Overhead switch (Axel, 2026-12-04: the same three rows as
--             the gameplay place's Settings). A switch slides a knob across a track that turns green when on.
--   Stats:    three headline stats (play time, cash earned, kills), then a list of the rest.
-- Settings are kept as attributes on the LocalPlayer, the same names as in the gameplay place, so client scripts
-- can read them and listen for changes (not saved: they start again on every join):
--   SettingMusicVolume  0..1, the lobby music (MusicController)
--   SettingSfxVolume    0..1, every other sound, UI sounds included (the SFX SoundGroup, UI.Sound + MusicController)
--   SettingOverhead     false hides every player's nametag on this screen (NametagController)
-- Stats are read from Player attributes named Stat<Key> (StatCashEarned, StatKills, ...), which the server sets,
-- or from the attribute in STAT_ATTRIBUTES; play time counts from when the player joined. Each stat's plate in
-- the screen is named by its key.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local UI = script.Parent.Parent
local Draw = require(UI.Draw)
local Sound = require(UI.Sound)
local GameButton = require(UI.Components.GameButton)
local Kit = require(UI.Components.Kit)
local WaveRanksConfig = require(ReplicatedStorage.Shared.configs.WaveRanksConfig)

local Settings = { Name = "Settings", Overlay = true }

-- { attribute, row, default }
local SWITCHES = {
	{ "SettingOverhead", "Overhead", true },
}

-- { attribute, row }: volume sliders from 0 to 1, starting at Sound.DefaultVolume (67%)
local SLIDERS = {
	{ "SettingMusicVolume", "MusicRow" },
	{ "SettingSfxVolume", "SfxRow" },
}

-- { key, how to show it }
local STATS = {
	{ "PlayTime", "time" },
	{ "CashEarned", "cash" },
	{ "Kills", "count" },
	{ "WavesSurvived", "count" },
	{ "CashSpent", "cash" },
	{ "DynamiteThrown", "count" },
	{ "TotemsPlaced", "count" },
}

-- Stats read from another attribute than Stat<Key>: Waves survived = the best wave reached (the server's
-- BestWave, the number on the nametag)
local STAT_ATTRIBUTES = {
	WavesSurvived = WaveRanksConfig.Attribute,
}

function Settings.Bind(manager, gui: ScreenGui)
	local player = Players.LocalPlayer
	local joined = os.clock()
	local window = gui.Fade.Root.Holder.Window
	local content = window.Content
	local settingsPage, statsPage = content.SettingsPage, content.StatsPage

	-------------------------------------------------------------------------------- Switches

	for _, def in SWITCHES do
		local attribute, rowName, default = def[1], def[2], def[3]
		if typeof(player:GetAttribute(attribute)) ~= "boolean" then
			player:SetAttribute(attribute, default)
		end
		local show
		show = Kit.bindToggle(settingsPage[rowName][rowName .. "Switch"], function()
			local on = player:GetAttribute(attribute) ~= true
			player:SetAttribute(attribute, on)
			show(on)
			print(string.format("%s: %s", rowName, if on then "ON" else "OFF"))
		end)
		show(player:GetAttribute(attribute) == true, true)
	end

	-------------------------------------------------------------------------------- Volume sliders

	local dragging = nil -- the setFrom of the slider being dragged
	for _, def in SLIDERS do
		local attribute, rowName = def[1], def[2]
		if typeof(player:GetAttribute(attribute)) ~= "number" then
			player:SetAttribute(attribute, Sound.DefaultVolume)
		end
		local row = settingsPage[rowName]
		local track = row.Volume
		local knob = track.Knob
		local setBar = Kit.bindBar(track.Bar)

		local function show()
			local volume = player:GetAttribute(attribute) :: number
			setBar(volume, true)
			knob.Position = UDim2.fromScale(volume, knob.Position.Y.Scale)
			Draw.setText(row.Percent, string.format("%d%%", math.round(volume * 100)))
		end
		show()
		-- Redrawn whenever the value changes, whoever changes it
		player:GetAttributeChangedSignal(attribute):Connect(show)

		local function setFrom(x: number)
			local ratio = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
			local before = player:GetAttribute(attribute) :: number
			player:SetAttribute(attribute, math.round(ratio * 100) / 100)
			show()
			-- A tick at every 5% step (an SFX sound, so the SFX slider is heard at the level you set)
			if math.floor(ratio * 20) ~= math.floor(before * 20) then
				Sound.play("tick")
			end
		end
		track.MouseButton1Down:Connect(function(x: number)
			dragging = setFrom
			setFrom(x)
		end)
	end
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			dragging(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = nil
		end
	end)

	-------------------------------------------------------------------------------- Stats

	local function format(kind: string, value: number): string
		if kind == "time" then
			return string.format("%02d:%02d:%02d", value // 3600, value % 3600 // 60, value % 60)
		elseif kind == "cash" then
			return "$" .. Draw.commas(value)
		end
		return Draw.commas(value)
	end
	local function stat(key: string): number
		if key == "PlayTime" then
			return math.floor(os.clock() - joined)
		end
		local value = player:GetAttribute(STAT_ATTRIBUTES[key] or ("Stat" .. key))
		return if typeof(value) == "number" then value else 0
	end

	local function refreshStats()
		for _, def in STATS do
			Draw.setText(statsPage[def[1]].Value, format(def[2], stat(def[1])))
		end
	end
	refreshStats()
	player.AttributeChanged:Connect(refreshStats)
	task.spawn(function()
		while gui.Parent do
			if statsPage.Visible then
				Draw.setText(statsPage.PlayTime.Value, format("time", stat("PlayTime")))
			end
			task.wait(1)
		end
	end)

	-------------------------------------------------------------------------------- Tabs

	local tabs = { Settings = content.SettingsTab, Stats = content.StatsTab }
	local function select(name: string)
		settingsPage.Visible = name == "Settings"
		statsPage.Visible = name == "Stats"
		for each, tab in tabs do
			GameButton.setStyle(tab, if each == name then "Gold" else "Dark")
		end
		if name == "Stats" then
			refreshStats()
		end
	end
	for name, tab in tabs do
		GameButton.bind(tab, function()
			select(name)
		end)
	end
	GameButton.bind(window.Close, function()
		manager:Close()
	end)

	select("Settings")
end

return Settings
