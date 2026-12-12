--!nonstrict

--[=[
	The Cutscene place's screens, in ReplicatedFirst so the first is up before
	anything else is. The place plays its cutscene, then the tutorial after it
	on the same server: the workspace's OnboardingPhase, "Cutscene" and then
	"Tutorial" (CutsceneService).

	Arriving: the black the player comes in under -- the Lobby's, through the
	teleport (GetArrivingTeleportGui), or one of its own -- kept up, in place of
	Roblox's loading screen, until the place has loaded and their character is
	in it. Then, in the cutscene, it lifts: the cutscene is whatever happens to
	them here, until they die. In a server already in the tutorial (gone on to
	it, or started in it: Studio's StartPhase), it is kept up instead till the
	spawn intro's own black is (SpawnIntroController's INTRO_GUI screen),
	INTRO_WAIT at most, and the cutscene is not told to start.

	The arriving black holds the game's loading screen (LoadingScreen: the
	user, 12-11, a new player's first minute was nothing but black, and a lot
	of them left in it; "make a really cool one") -- built by the Lobby's
	LobbyCover, standing still through the teleport, set going again here;
	built here too should the player come in without it (Studio). Kept up
	whole till the cutscene's first shot (CutsceneClient's PLAYING_ATTRIBUTE),
	LOADING_HOLD at most, then its bar fills and it fades. The screen for
	the teleport back to the Lobby is one too, standing still.

	Running: the RUNNING_ATTRIBUTE attribute on the player true from the moment
	the arriving black is about to lift -- the cutscene plays on it
	(CutsceneClient), and the black lifts only once the cutscene's own screen,
	black till its first shot, is there to take over -- and false from the
	moment the cutscene is over, which CutsceneClient sets (CutsceneController
	tells the server, and the game goes on). Should the cutscene's screen never
	come up, the game goes on without it.

	The switch to the tutorial (CutsceneService:ToTutorial): black fading in
	as the player's SWITCH_ATTRIBUTE comes on, while the server puts the world
	back and gives them a new character, and kept up till the spawn intro's
	own black is there to take over -- or SWITCH_WAIT after the attribute goes
	again, should it never come.

	Leaving: black fading in while the server sends them on after dying in the
	tutorial or the game after it (the TeleportingOut attribute), and black
	through the teleport back to the Lobby (SetTeleportGui).
]=]

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local TeleportService = game:GetService("TeleportService")
local TweenService = game:GetService("TweenService")

-- Set on the player while the server sends them on, and how long the black
-- takes to come in (the server gives it a little longer)
local LEAVING_ATTRIBUTE = "TeleportingOut"
local LEAVE_FADE = 0.5
-- Set on the player while the cutscene plays (CutsceneClient sets it false
-- once it is over)
local RUNNING_ATTRIBUTE = "CutsceneRunning"
-- The cutscene's screen (CutsceneClient), and the longest the arriving black
-- waits for it to come up before lifting without it
local CUTSCENE_SCREEN = "CutsceneGui"
local CUTSCENE_WAIT = 20

-- The workspace's phase (the game's OnboardingPhase, which this runs too
-- early to require), what it is called, and the longest a player who has
-- loaded waits for it before taking it for the cutscene's
local PHASE_ATTRIBUTE = "OnboardingPhase"
local TUTORIAL = "Tutorial"
local PHASE_WAIT = 5
-- The spawn intro's screen (SpawnIntroController's GUI_NAME), and the
-- longest the arriving black waits for it in the tutorial
local INTRO_GUI = "SpawnIntro"
local INTRO_WAIT = 30
-- On the player while the screen is black for the switch to the tutorial
-- (CutsceneService), how long its black takes to come in (the server waits a
-- little longer), and the longest it stays once the attribute has gone again
-- without the intro's screen there to take over
local SWITCH_ATTRIBUTE = "TutorialSwitch"
local SWITCH_FADE = 0.6
local SWITCH_WAIT = 5

-- The game's loading screen (LoadingScreen, beside this: the Lobby's own,
-- keep the two alike)
local LoadingScreen = require(ReplicatedFirst:WaitForChild("LoadingScreen"))
-- Set on the player as the cutscene's first shot comes up (CutsceneClient):
-- the loading screen goes then -- its bar filled, LOADING_FADE to fade -- or
-- LOADING_HOLD after the place has loaded, whatever happens
local PLAYING_ATTRIBUTE = "CutscenePlaying"
local LOADING_FADE = 0.5
local LOADING_HOLD = 30

local function blackScreen(name: string): (ScreenGui, Frame)
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10000

	local black = Instance.new("Frame")
	black.Name = "Black"
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BorderSizePixel = 0
	black.Parent = gui
	return gui, black
end

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local cover = TeleportService:GetArrivingTeleportGui() or blackScreen("Cover")
cover.Parent = playerGui
ReplicatedFirst:RemoveDefaultLoadingScreen()
if not cover:FindFirstChild(LoadingScreen.ROOT_NAME, true) then
	LoadingScreen.build(cover)
end
local screen = LoadingScreen.run(cover)

local outro = blackScreen("CutsceneOutro")
LoadingScreen.build(outro)
TeleportService:SetTeleportGui(outro)

local leaving, leavingBlack = blackScreen("CutsceneLeaving")
local fade: Tween? = nil

player:GetAttributeChangedSignal(LEAVING_ATTRIBUTE):Connect(function()
	if fade then
		fade:Cancel()
		fade = nil
	end
	if player:GetAttribute(LEAVING_ATTRIBUTE) then
		leavingBlack.BackgroundTransparency = 1
		leaving.Parent = playerGui
		local tween = TweenService:Create(leavingBlack, TweenInfo.new(LEAVE_FADE), { BackgroundTransparency = 0 })
		fade = tween
		tween:Play()
	else
		leaving.Parent = nil
	end
end)

-- The switch to the tutorial: its black over everything, the cutscene's
-- screens and the arriving black included
local switching, switchingBlack = blackScreen("CutsceneSwitch")
switching.DisplayOrder = 10001
-- Which switch black is the latest, so an older one's wait gives up
local switchToken = 0

local function onSwitch()
	if not player:GetAttribute(SWITCH_ATTRIBUTE) or switching.Parent then
		return
	end
	switchToken += 1
	local mine = switchToken
	switchingBlack.BackgroundTransparency = 1
	switching.Parent = playerGui
	TweenService:Create(switchingBlack, TweenInfo.new(SWITCH_FADE), { BackgroundTransparency = 0 }):Play()

	-- Up till the intro's black is, or SWITCH_WAIT after the attribute goes
	task.spawn(function()
		local goneAt = nil
		while mine == switchToken and not playerGui:FindFirstChild(INTRO_GUI) do
			if player:GetAttribute(SWITCH_ATTRIBUTE) then
				goneAt = nil
			else
				goneAt = goneAt or os.clock()
				if os.clock() - goneAt >= SWITCH_WAIT then
					warn("[Cutscene] the tutorial's intro never came up: its black lifts without it")
					break
				end
			end
			task.wait()
		end
		if mine == switchToken then
			switching.Parent = nil
		end
	end)
end
player:GetAttributeChangedSignal(SWITCH_ATTRIBUTE):Connect(onSwitch)
onSwitch()

if not game:IsLoaded() then
	game.Loaded:Wait()
end
if not player.Character then
	player.CharacterAdded:Wait()
end

-- The phase, there by now as a rule: the server sets it as it starts
local phaseDeadline = os.clock() + PHASE_WAIT
while workspace:GetAttribute(PHASE_ATTRIBUTE) == nil and os.clock() < phaseDeadline do
	task.wait()
end

if workspace:GetAttribute(PHASE_ATTRIBUTE) == TUTORIAL then
	-- The tutorial's already: no cutscene, and the black kept up till the
	-- intro's is
	playerGui:WaitForChild(INTRO_GUI, INTRO_WAIT)
	if screen then
		screen.fadeOut(LOADING_FADE)
	end
	cover:Destroy()
	return
end

-- The cutscene told it may start, and the black kept up till its screen is
-- there to take over -- or it has already ended, unable to start
player:SetAttribute(RUNNING_ATTRIBUTE, true)
local deadline = os.clock() + CUTSCENE_WAIT
while
	not playerGui:FindFirstChild(CUTSCENE_SCREEN)
	and player:GetAttribute(RUNNING_ATTRIBUTE) ~= false
	and os.clock() < deadline
do
	task.wait()
end
if player:GetAttribute(RUNNING_ATTRIBUTE) == true and not playerGui:FindFirstChild(CUTSCENE_SCREEN) then
	warn("[Cutscene] the cutscene's screen never came up: the game goes on without it")
	player:SetAttribute(RUNNING_ATTRIBUTE, false)
end

-- The loading screen kept up whole -- the cutscene's own black under it by
-- now -- till the cutscene's first shot, or till the cutscene has ended,
-- unable to start, or LOADING_HOLD; then its bar filled and all of it faded
local holdUntil = os.clock() + LOADING_HOLD
while
	not player:GetAttribute(PLAYING_ATTRIBUTE)
	and player:GetAttribute(RUNNING_ATTRIBUTE) ~= false
	and os.clock() < holdUntil
do
	task.wait()
end
if screen then
	screen.finish()
	screen.fadeOut(LOADING_FADE)
end
cover:Destroy()

-- Over when the cutscene is: CutsceneClient sets RUNNING_ATTRIBUTE false
