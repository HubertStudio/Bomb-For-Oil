--!nonstrict

--[=[
	Brings up the HUD (GameHud) and, until the game starts, the waiting
	banner in the world bar's place: "WAITING FOR PLAYERS", counting down
	once enough have joined.

	The game under way -- the GameplayStarted event, or the WaitingTime
	attribute reaching LobbyConfig.WaitTime for a client that joins late --
	swaps the banner for the world bar and shows the base card.
]=]

local UIController = shared("UIController")
local GameHud = shared("GameHud")

local Observers = shared("Observers")

local LobbyConfig = shared("LobbyConfig")

local Net = shared("Net")
local ns = Net.Client("Gameplay")
local gameplayStarted = ns:Event("GameplayStarted")

local HudController = {
	_character = nil,
}

function HudController:onInit() end

function HudController:onStart()
	local hud = GameHud.get()

	UIController:Preload()
	UIController:Init()
	UIController:Start()

	local started = false

	-- Lobby state first, so a game already running when we get here overrides it
	hud.Waiting.setText("WAITING FOR PLAYERS", "The night is coming...")
	hud.Waiting.show(true)
	hud.Base.show(false)

	local function onGameplayStarted()
		if started then
			return
		end
		started = true
		hud.Waiting.show(false)
		hud.World.show(true)
		hud.Base.show(true)
	end

	Observers.observeAttribute(workspace, "WaitingTime", function(value)
		if value == LobbyConfig.WaitTime then
			-- The server sets this right before StartGameplay. Unlike the
			-- GameplayStarted event, an attribute is still there for a client
			-- that joins late, so a missed event doesn't leave the lobby HUD up.
			hud.Waiting.setText("GET READY", "The game is starting!")
			onGameplayStarted()
		elseif not started then
			local elapsed = tonumber(value) or 0
			local left = math.max(math.ceil(LobbyConfig.WaitTime - elapsed), 0)
			hud.Waiting.setText("WAITING FOR PLAYERS", ("Starting in %ds"):format(left))
		end
	end)

	gameplayStarted:On(onGameplayStarted)
end

return HudController
