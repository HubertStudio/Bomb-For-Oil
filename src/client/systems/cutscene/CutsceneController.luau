--!nonstrict

--[=[
	The Cutscene place, on the client.

	The cutscene itself is CutsceneClient's (the Moon Animator one, played with
	CutscenePlayer): it plays while the player's CutsceneRunning attribute is
	true -- which the Cutscene place's ReplicatedFirst script sets as the black
	the player arrives under lifts -- and sets it false once it is over. This
	keeps the game's side of it, and tells the server (CutsceneService) as it
	goes. A few seconds before the end (CutsceneClient's CutsceneEnding): the
	first zombies may come out, held where they stand (PlaceholderEnding) --
	lifted out of the shots here with the props (propLift, NPCSystem), so the
	spawn is not left empty the moment they would take to come. As the props
	come back down, under the cutscene's black: they may go
	(PlaceholderStarted). Once it is over: the night (PlaceholderDone). So
	none of them walks into the shots, or reaches the player while they can't
	move.

	No hotbar, the whole time: the one gun -- the cutscene's own -- is always
	in hand (CutsceneService), and there is nothing to swap it for. Roblox's
	own is switched off, and Satchel's screen (BackpackGui) is kept off.

	No Reset Character in Roblox's menu, the whole cutscene: nobody respawns
	themselves from there (noReset). The tutorial after it holds it back
	itself until its last step (tutorialReset).

	No notifications and no sound until then: both held back from the very
	start -- the black the player arrives under included -- and let through
	once the cutscene is over, the sound fading back in over HUSH_FADE
	(NotificationController:Hold, SoundController:Hush). Notifications that
	came meanwhile are dropped.

	Every prop is only to be looked at: no prompt anywhere -- the tank, the
	barrels, the train, the drill and its hoses, the grinder, the barracks,
	the Tesla tower. With none shown, nothing is highlighted or
	held either (PromptHighlightController).

	All of it only while the place is in its cutscene (OnboardingPhase). The
	night after it ends in the switch to the tutorial, on the same server
	(CutsceneService:ToTutorial): under its black, everything held back here
	is given back (LetGo) -- by the tutorial's intro, before it puts the
	screens away for itself (SpawnIntroController), or as the phase moves on.
	A server that starts in the tutorial (Studio's StartPhase) has none of it.

	  CutsceneController:LetGo()   -- the prompts, the hotbar, the sound back
]=]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local StarterGui = game:GetService("StarterGui")

local NotificationController = shared("NotificationController")
local SoundController = shared("SoundController")
local OnboardingPhase = shared("OnboardingPhase")
local propLift = shared("propLift")
local Net = shared("Net")

local placeholderEnding = Net.Client("Cutscene"):Event("PlaceholderEnding")
local placeholderStarted = Net.Client("Cutscene"):Event("PlaceholderStarted")
local placeholderDone = Net.Client("Cutscene"):Event("PlaceholderDone")

local RUNNING_ATTRIBUTE = "CutsceneRunning"
-- Set true by CutsceneClient a few seconds before the cutscene's end
local ENDING_ATTRIBUTE = "CutsceneEnding"

-- Seconds the sound takes to come back in once the cutscene is over
local HUSH_FADE = 1

-- Satchel's screen: the hotbar some places have in place of Roblox's
local SATCHEL_GUI = "BackpackGui"

local LocalPlayer = Players.LocalPlayer

local CutsceneController = {
	-- Whether the server has been told: the first zombies out (held), let go, the night
	_toldEnding = false,
	_toldStarted = false,
	_told = false,
	-- Whether the sound is still held back
	_hushed = false,
	-- Whether this is the cutscene's at all (onInit), and whether it has let go (LetGo)
	_holding = false,
	_letGo = false,
	-- What keeps Satchel's screen off, till LetGo
	_keepOff = {},
}

--[=[
	Switches Roblox's hotbar off. Retried rather than called once:
	SetCoreGuiEnabled throws while the CoreGui is still starting up, and this
	runs early enough to hit that (as HealthController's does). Left off after
	the cutscene too: Satchel's is the game's hotbar, and Satchel keeps
	Roblox's off itself.
]=]
function CutsceneController:_hideHotbar()
	task.spawn(function()
		for _ = 1, 10 do
			local ok = pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, false)
			if ok then
				return
			end
			task.wait(0.5)
		end
		warn("[Cutscene] could not hide the Roblox hotbar")
	end)

	-- Satchel's: its screen kept off whatever turns it back on, till LetGo
	task.spawn(function()
		local playerGui = LocalPlayer:WaitForChild("PlayerGui")
		local function keepOff(gui: Instance)
			if self._letGo or gui.Name ~= SATCHEL_GUI or not gui:IsA("LayerCollector") then
				return
			end
			gui.Enabled = false
			table.insert(
				self._keepOff,
				gui:GetPropertyChangedSignal("Enabled"):Connect(function()
					if gui.Enabled and not self._letGo then
						gui.Enabled = false
					end
				end)
			)
		end
		if self._letGo then
			return
		end
		table.insert(self._keepOff, playerGui.ChildAdded:Connect(keepOff))
		for _, gui in playerGui:GetChildren() do
			keepOff(gui)
		end
	end)
end

--[=[
	Takes Reset Character out of Roblox's menu (Escape, or the menu button at
	the top left), so the player cannot respawn themselves from there.
	Retried like _hideHotbar: SetCore throws until Roblox's CoreScripts have
	registered ResetButtonCallback, and this runs early enough to hit that.
	And again with each new character, should the menu ever forget it -- in
	the cutscene: the tutorial's characters are tutorialReset's.
]=]
local function noReset()
	local function apply()
		task.spawn(function()
			for _ = 1, 60 do
				if not OnboardingPhase.isCutscene() then
					return
				end
				if pcall(StarterGui.SetCore, StarterGui, "ResetButtonCallback", false) then
					return
				end
				task.wait(0.5)
			end
			warn("[Cutscene] could not take Reset Character out of the Roblox menu")
		end)
	end
	apply()
	LocalPlayer.CharacterAdded:Connect(apply)
end

-- The server told, once, that the first zombies may go -- or come out and go,
-- should they not be out yet
function CutsceneController:_tellStarted()
	if not self._toldStarted then
		self._toldStarted = true
		placeholderStarted:Fire()
	end
end

--[=[
	The cutscene's holds given back, for the tutorial after it: the prompts,
	Satchel's hotbar, the notifications and the sound, the props down. Once;
	nothing to give back outside the cutscene.
]=]
function CutsceneController:LetGo()
	if self._letGo or not self._holding then
		return
	end
	self._letGo = true

	ProximityPromptService.Enabled = true

	for _, connection in self._keepOff do
		connection:Disconnect()
	end
	table.clear(self._keepOff)
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	local satchel = playerGui and playerGui:FindFirstChild(SATCHEL_GUI)
	if satchel and satchel:IsA("LayerCollector") then
		satchel.Enabled = true
	end

	NotificationController:Hold(false)
	if self._hushed then
		self._hushed = false
		SoundController:Hush(false, HUSH_FADE)
	end
	propLift.set(Vector3.zero)
end

function CutsceneController:onInit()
	if not OnboardingPhase.isCutscene() then
		return
	end
	self._holding = true

	ProximityPromptService.Enabled = false
	self:_hideHotbar()
	noReset()
	-- Before anything has started, so nothing gets a notification out, or a
	-- sound, first
	NotificationController:Hold(true)
	SoundController:Hush(true)
	self._hushed = true
	-- The drill, its hoses and the petrol tank lifted out of the cutscene's
	-- way before any of them is built (propLift) -- brought back down as it
	-- ends, under its black (CutsceneClient), or should it never play, once
	-- it is over (refresh)
	if LocalPlayer:GetAttribute(RUNNING_ATTRIBUTE) ~= false then
		propLift.set(propLift.LIFT)
	end
end

function CutsceneController:onStart()
	if not self._holding then
		return
	end

	local function refresh()
		if self._letGo then
			return
		end
		local running = LocalPlayer:GetAttribute(RUNNING_ATTRIBUTE)
		-- Not yet started (nil) or playing (true): held. Over (false): through.
		NotificationController:Hold(running ~= false)
		if running == false then
			propLift.set(Vector3.zero)
		end
		if running == false and self._hushed then
			self._hushed = false
			SoundController:Hush(false, HUSH_FADE)
		end

		-- Over: the first zombies let go, if they were not already, then the
		-- night
		if running == false then
			self:_tellStarted()
		end
		if running == false and not self._told then
			self._told = true
			placeholderDone:Fire()
		end
	end
	LocalPlayer:GetAttributeChangedSignal(RUNNING_ATTRIBUTE):Connect(refresh)
	refresh()

	-- Nearly over: the first zombies out, held where they stand
	local function ending()
		if self._letGo then
			return
		end
		if LocalPlayer:GetAttribute(ENDING_ATTRIBUTE) == true and not self._toldEnding then
			self._toldEnding = true
			placeholderEnding:Fire()
		end
	end
	LocalPlayer:GetAttributeChangedSignal(ENDING_ATTRIBUTE):Connect(ending)
	ending()

	-- The props back down, under the cutscene's black (CutsceneClient), and the
	-- first zombies with them (NPCSystem): they may go
	propLift.changed:Connect(function()
		if propLift.offset == Vector3.zero and not self._letGo then
			self:_tellStarted()
		end
	end)

	-- On to the tutorial: everything given back, should the intro not have
	-- done it first
	OnboardingPhase.changed(function(phase)
		if phase ~= OnboardingPhase.CUTSCENE then
			self:LetGo()
		end
	end)
end

return CutsceneController
