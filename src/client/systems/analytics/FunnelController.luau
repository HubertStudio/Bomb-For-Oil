--!nonstrict

--[=[
	The Cutscene place's analytics, from the client (FunnelClient, then
	FunnelService on the server): the device the player is on, the moment the
	game has loaded for them, the cinematic starting and finishing
	(CutsceneRunning, CutsceneClient's), and the tutorial's wake-up over
	(SpawnIntroController). The blinking's start is told from
	SpawnIntroController itself; the To Base and Grid 2D buttons from theirs.
	Only in a place with a cutscene or a tutorial (OnboardingPhase).
]=]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local OnboardingPhase = shared("OnboardingPhase")
local SpawnIntroController = shared("SpawnIntroController")
local FunnelClient = shared("FunnelClient")

local RUNNING_ATTRIBUTE = "CutsceneRunning"

local LocalPlayer = Players.LocalPlayer

local FunnelController = {}

-- Touch, Gamepad or Computer: what the player plays with
local function device(): string
	local ok, preferred = pcall(function()
		return UserInputService.PreferredInput
	end)
	if ok and preferred == Enum.PreferredInput.Touch then
		return "Touch"
	elseif ok and preferred == Enum.PreferredInput.Gamepad then
		return "Gamepad"
	elseif ok and preferred ~= nil then
		return "Computer"
	end
	if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		return "Touch"
	end
	return "Computer"
end

function FunnelController:onInit() end

function FunnelController:onStart()
	if OnboardingPhase.get() == nil then
		return
	end

	task.spawn(function()
		if not game:IsLoaded() then
			game.Loaded:Wait()
		end
		FunnelClient.track("Loaded", device())

		-- The cinematic: true while it plays, false once it is over
		local told = {}
		local function cinematic()
			if not OnboardingPhase.isCutscene() then
				return
			end
			local running = LocalPlayer:GetAttribute(RUNNING_ATTRIBUTE)
			local what = if running == true then "CinematicStarted" elseif running == false then "CinematicFinished" else nil
			if what and not told[what] then
				told[what] = true
				FunnelClient.track(what)
			end
		end
		LocalPlayer:GetAttributeChangedSignal(RUNNING_ATTRIBUTE):Connect(cinematic)
		cinematic()

		-- The tutorial's wake-up over: the camera and the character theirs
		SpawnIntroController:OnDone(function()
			FunnelClient.track("WakeDone")
		end)
	end)
end

return FunnelController
