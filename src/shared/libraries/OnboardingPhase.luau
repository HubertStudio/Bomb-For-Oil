--!nonstrict

--[=[
	Where a new player's first game is: in its cutscene, or in the tutorial
	that comes after it. The Cutscene place plays both on the one server: the
	cutscene from the start, until the player dies or the tank falls, then
	the world put back as a fresh run's, under a black screen, and the
	tutorial (CutsceneService:ToTutorial). The Tutorial place plays the
	tutorial alone.

	On the workspace as OnboardingPhase, for the clients too: "Cutscene",
	"Tutorial", or nil in every other place, where neither is played.

	The server's phase is decided the first time this is required there: the
	place's own (Onboarding's place ids, from LobbyConfig) -- or, in Studio,
	the workspace's StartPhase attribute when it is set: "Tutorial" skips the
	cutscene, "Cutscene" plays it in a place saved to a file (PlaceId 0). It
	is moved on once, by CutsceneService. A client asking before the
	attribute has reached it works it out the same way.

	  OnboardingPhase.get()         -> "Cutscene" | "Tutorial" | nil
	  OnboardingPhase.isCutscene()  -> boolean
	  OnboardingPhase.isTutorial()  -> boolean
	  OnboardingPhase.set(phase)    -- server only (CutsceneService)
	  OnboardingPhase.changed(fn)   -> RBXScriptConnection; fn(phase) on a change
]=]

local RunService = game:GetService("RunService")

local LobbyConfig = shared("LobbyConfig")

local ATTRIBUTE = "OnboardingPhase"
-- Studio only, on the workspace: the phase to start in
local START_ATTRIBUTE = "StartPhase"

local CUTSCENE = "Cutscene"
local TUTORIAL = "Tutorial"

local CUTSCENE_PLACE = LobbyConfig.CutscenePlaceId or 0
local TUTORIAL_PLACE = LobbyConfig.TutorialPlaceId or 0

-- The phase this place starts in
local function startPhase(): string?
	if RunService:IsStudio() then
		local forced = workspace:GetAttribute(START_ATTRIBUTE)
		if forced == CUTSCENE or forced == TUTORIAL then
			return forced
		end
	end
	local placeId = game.PlaceId
	if placeId == 0 then
		return nil
	elseif placeId == TUTORIAL_PLACE then
		return TUTORIAL
	elseif placeId == CUTSCENE_PLACE then
		return CUTSCENE
	end
	return nil
end

local OnboardingPhase = {
	CUTSCENE = CUTSCENE,
	TUTORIAL = TUTORIAL,
}

function OnboardingPhase.get(): string?
	local phase = workspace:GetAttribute(ATTRIBUTE)
	if type(phase) == "string" then
		return phase
	end
	return startPhase()
end

function OnboardingPhase.isCutscene(): boolean
	return OnboardingPhase.get() == CUTSCENE
end

function OnboardingPhase.isTutorial(): boolean
	return OnboardingPhase.get() == TUTORIAL
end

-- The server moving the phase on: the tutorial's start, after the cutscene
function OnboardingPhase.set(phase: string?)
	assert(RunService:IsServer(), "OnboardingPhase.set is server-only")
	workspace:SetAttribute(ATTRIBUTE, phase)
end

function OnboardingPhase.changed(fn: (string?) -> ()): RBXScriptConnection
	return workspace:GetAttributeChangedSignal(ATTRIBUTE):Connect(function()
		fn(OnboardingPhase.get())
	end)
end

-- The server's phase, there for the clients from the start
if RunService:IsServer() and workspace:GetAttribute(ATTRIBUTE) == nil then
	local phase = startPhase()
	if phase then
		workspace:SetAttribute(ATTRIBUTE, phase)
	end
end

return OnboardingPhase
