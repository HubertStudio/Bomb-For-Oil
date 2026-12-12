--!nonstrict

--[=[
	Over everything from the first moment of joining the Lobby until the world
	has loaded and this player's character is in it -- in ReplicatedFirst, so
	it is up before anything else is, in place of Roblox's own loading screen:
	the game's loading screen (LoadingScreen, beside this), on black.

	A returning player sees it for as long as the Lobby takes to load, MIN_SHOW
	at least, then the bar fills and it fades away with the old intro's whoosh
	(client.intro, switched off: this took its place -- the user, 12-11: "lets
	also change the loading screen of the lobby, make a really cool one"). A
	new one, sent straight on to the Cutscene (LobbyOnboarding), never sees
	anything else: it is also what shows through the teleport (SetTeleportGui),
	standing still, and what the Cutscene place puts up on arrival
	(GetArrivingTeleportGui) and sets going again, till its cutscene's first
	shot.
]=]

local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local SoundService = game:GetService("SoundService")
local TeleportService = game:GetService("TeleportService")

local LoadingScreen = require(ReplicatedFirst:WaitForChild("LoadingScreen"))

-- Up this long at least, so it never just flashes; and how long it takes to fade
local MIN_SHOW = 2.5
local LIFT = 0.6

local cover = Instance.new("ScreenGui")
cover.Name = "LobbyCover"
cover.IgnoreGuiInset = true
cover.ScreenInsets = Enum.ScreenInsets.None
cover.ResetOnSpawn = false
cover.DisplayOrder = 10000

local black = Instance.new("Frame")
black.Name = "Black"
black.Size = UDim2.fromScale(1, 1)
black.BackgroundColor3 = Color3.new(0, 0, 0)
black.BorderSizePixel = 0
black.Parent = cover

LoadingScreen.build(cover)

local player = Players.LocalPlayer
cover.Parent = player:WaitForChild("PlayerGui")
ReplicatedFirst:RemoveDefaultLoadingScreen()
TeleportService:SetTeleportGui(cover)
local screen = LoadingScreen.run(cover)
local shownAt = os.clock()

if not game:IsLoaded() then
	game.Loaded:Wait()
end
if not player.Character then
	player.CharacterAdded:Wait()
end

local left = MIN_SHOW - (os.clock() - shownAt)
if left > 0 then
	task.wait(left)
end

-- The old intro's whoosh as it goes
local intro = ReplicatedFirst:FindFirstChild("client.intro")
local introUi = intro and intro:FindFirstChild("IntroUI")
local whoosh = introUi and introUi:FindFirstChild("FadeOut")
if whoosh and whoosh:IsA("Sound") then
	local sound = whoosh:Clone()
	sound.Parent = SoundService
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
end

if screen then
	screen.finish()
	screen.fadeOut(LIFT)
end
cover:Destroy()
