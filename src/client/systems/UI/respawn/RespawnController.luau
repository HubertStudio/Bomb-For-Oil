--!nonstrict

--[=[
	The respawn screen: what a player sees when they die, or when the oil tank
	is destroyed and the run is over. Built in code in the lobby's style
	(UiBuild), as the ScreenGui "RespawnGui".

	Nothing happens on its own -- no teleport, no respawn. The server says when
	to show this, and the game's own screens (every ScreenGui UIController
	runs, the HUD among them) are switched off while it is up. Two faces:

	  Died     a dock along the bottom, out of the way of the teammate the
	           camera follows (SpectateController): YOU DIED, who you are
	           watching, and RESPAWN -- this player back on their feet (5s
	           immune). Offered when they died, the tank is still standing,
	           and someone else in the server is still alive to come back
	           next to.
	  Rebuild  a window in the middle, the game behind it dimmed: the tank
	           has fallen, or everyone in the server is dead -- alone, that
	           is any death. REBUILD for the tank -- rebuilt (10s immune),
	           everyone dead brought back, and the day back, the next night
	           starting again from the wave it fell to
	           -- or, everyone down with the tank still standing, RESPAWN as
	           on the dock: meanwhile the zombies only wander, attacking
	           nothing (GameplayService). And PLAY AGAIN, a vote to start a
	           new game with the same teammates ("PLAY AGAIN 1/3": 1 agreed,
	           3 still in the server; pressed again it takes the vote back;
	           when everyone agrees the server sends them all), or LOBBY.
	           In the Cutscene place LOBBY alone, the words saying so: no
	           playing again there, its one way out the Lobby (ONBOARDING).

	A dock turns into the window the moment the last teammate falls, and
	back the moment one of them is on their feet again.

	A death has its moment first (DeathMomentController): the game's screens
	go at once, then about two seconds of grey, the camera over the body and
	YOU DIED big, and only then this screen -- the cut to a teammate to watch
	under a quick black. The tank falling has one too, for everyone
	(TankFallController): the camera on the tank as it comes down, and only
	then the window -- for one dead already, what was up put away meanwhile,
	and no teammate watched from then on.
	A death's own sting (DEATH_KEY) is heard as its moment starts, as the
	server says it (Show); the tank's explosion as it breaks
	(TankFallController).
	The server's grant does the work, and tells this screen to close.

	Each way back is three developer products, bought in turn: the button
	buys the next one, as the server last counted (RespawnProducts). With
	all three used the button is gone (the user, 11-21: "just remove the
	button of respawn and rebuild if i dont have any left").

	The window also shows the Tickets the game has earned so far, counting
	up to them as it opens (_revealTickets). They are paid as the player
	leaves the game (TicketRewardService).

	The weapons go with the game's screens (the user, 12-04: "hide Weapons
	HUD (hotbar inventory) when player is spectating ... once he is
	respawned, you give it back to him (no matter how he is respawned, by
	dev product or by day)"): Satchel's hotbar, which UIController does not
	run, is off while this is up (ALSO_HIDDEN) and back as this closes -- or
	as a new character arrives, whichever comes first, so a way back that
	never closed this still brings it back. And a gun in the dead body's
	hands is put away (_putGunAway), so its own screens go with it.
]=]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UIController = shared("UIController")
local UiBuild = shared("UiBuild")
local UiDraw = shared("UiDraw")
local UiTheme = shared("UiTheme")
local UiKit = shared("UiKit")
local notifyError = shared("notifyError")
local Net = shared("Net")
local Store = shared("Store")
local SpectateController = shared("SpectateController")
local DeathMomentController = shared("DeathMomentController")
local SoundController = shared("SoundController")
local RespawnProducts = shared("RespawnProducts")
local TicketRewardConfig = shared("TicketRewardConfig")
local isGunTool = shared("isGunTool")
local OnboardingPhase = shared("OnboardingPhase")

local ns = Net.Client("Gameplay")
local showRespawn = ns:Event("ShowRespawn")
local hideRespawn = ns:Event("HideRespawn")
local returnToLobby = ns:Rpc("ReturnToLobby")
local returnFailed = ns:Event("ReturnFailed")
local votePlayAgain = ns:Rpc("VotePlayAgain")
local playAgainCount = ns:Event("PlayAgainCount")

local LocalPlayer = Players.LocalPlayer

local RESPAWN_GUI_NAME = "RespawnGui"

-- A death's sting (SoundCatalog), the user's own upload (12-04: "for when
-- you die"): a death bell. The tank's explosion is TankFallController's.
local DEATH_KEY = "PlayerDeath"

-- On a phone (a touch screen this short or shorter, in points) the window and
-- the dock a size up: their buttons were 32 to 41 points tall there, under a
-- thumb's 44 (both still fit on an 844 x 390 one)
local PHONE_HEIGHT, PHONE_SCALE = 520, 1.25

local function phoneSize(cluster: Frame)
	local camera = workspace.CurrentCamera
	local phone = UserInputService.TouchEnabled
		and not (UserInputService.KeyboardEnabled and UserInputService.MouseEnabled)
		and camera ~= nil
		and camera.ViewportSize.Y < PHONE_HEIGHT
	if phone then
		UiBuild.setClusterScale(cluster, PHONE_SCALE)
	end
end

-- How dark the game is behind the window (Shade), at rest
local SHADE = 0.4

-- What the window says: the tank down, or everyone, and with the way back
-- still on sale or all of it spent (%d: how many there were). Two lines at
-- most in the Body, measured in its font with a twentieth to spare.
local BODY_TANK = "The zombies destroyed the oil tank. Rebuild it and fight on, or start over."
local BODY_TANK_SPENT =
	"The zombies destroyed the oil tank, and all %d rebuilds are used. Start over, or go back to the lobby."
local BODY_DOWN = "Nobody is left standing. Respawn to fight on, or start over."
local BODY_DOWN_SPENT = "Nobody is left standing, and your %d respawns are used. Start over, or go back to the lobby."

-- The Cutscene place (OnboardingPhase): no PLAY AGAIN on its window, its one way out the Lobby (the user, 12-09:
-- "from cutscene place he can go only to lobby"; GameplayService refuses the vote there), and its words send the
-- player there rather than to start over
local ONBOARDING = OnboardingPhase.get() ~= nil
if ONBOARDING then
	BODY_TANK = "The zombies destroyed the oil tank. Rebuild it and fight on, or go back to the lobby."
	BODY_TANK_SPENT = "The zombies destroyed the oil tank, and all %d rebuilds are used. Go back to the lobby."
	BODY_DOWN = "Nobody is left standing. Respawn to fight on, or go back to the lobby."
	BODY_DOWN_SPENT = "Nobody is left standing, and your %d respawns are used. Go back to the lobby."
end

-- The window's Tickets line (the user, 11-21: "show the amount at the end, on
-- the end game frame, do some little cute animation on the number growing"):
-- what the game has earned so far (TicketsEarned, TicketRewardService),
-- counted up from nothing as the window opens -- quick at first, easing in,
-- the number growing to full size as it climbs -- then a little pop with a
-- wobble, and the bonus chime, as it lands
local TICKETS_ATTRIBUTE = "TicketsEarned"
local TICKETS_DELAY = 0.35 -- seconds after the window starts its own pop
local TICKETS_COUNT = NumberRange.new(0.9, 1.6) -- seconds of counting: nothing earned to the cap
local TICKETS_ROLL = 0.5 -- seconds of a rise after landing (a defence still killing)
local TICKETS_GROW_FROM = 0.85 -- how small the number starts
local TICKETS_POP = 1.15 -- how far past full size it pops on landing
local TICKETS_POP_UP, TICKETS_POP_DOWN = 0.08, 0.55 -- seconds up, and wobbling back down

local C = UiDraw.Colors
local F = UiDraw.Fonts

local RespawnController = {
	_shown = false,
	_sending = false,
	-- Waiting on the moment of dying to show the screen (bumped to call it
	-- off), and whether it still is
	_revealToken = 0,
	_revealing = false,
	-- Why the screen is up: "Died" or "TankDestroyed"
	_reason = nil,

	-- The play-again vote as the server last told it: n agreed, of m
	_agreed = 0,
	_staying = 0,
	_voting = false,

	-- The Tickets line: the count under way (bumped to call it off), the
	-- number on it, and whether the opening count has landed
	_ticketsToken = 0,
	_ticketsTween = nil,
	_ticketsShown = 0,
	_ticketsLanded = false,

	-- [screen] = { was = on before this hid it, connection } (ALSO_HIDDEN)
	_alsoHidden = {},
}

-- Who has the game's screens hidden, to UIController (HideScreens)
local SCREENS_OWNER = "Respawn"
-- Screens on show in play that UIController does not run, put away with its
-- screens while this is up, as the upgrade tree and the barracks map put them
-- away: Satchel's hotbar -- the weapons
local ALSO_HIDDEN = { "BackpackGui" }

--------------------------------------------------------------------------------
-- The screen
--------------------------------------------------------------------------------

function RespawnController:_build()
	local gui = UiBuild.screen(RESPAWN_GUI_NAME, 50, true)
	gui.ScreenInsets = Enum.ScreenInsets.None
	-- Shown only when called for: UIController:Start leaves it alone
	gui:SetAttribute("ManualEnable", true)
	gui.Enabled = false
	self._gui = gui

	-- The dimming behind the window
	local shade = Instance.new("Frame")
	shade.Name = "Shade"
	shade.Size = UDim2.fromScale(1, 1)
	shade.BackgroundColor3 = C.Shade
	shade.BackgroundTransparency = 1
	shade.BorderSizePixel = 0
	shade.Parent = gui
	self._shade = shade

	------------------------------------------------------------------ dock

	-- Over Satchel's hotbar (70 pixels), which stays on screen
	local dock = UiBuild.cluster(gui, "Dock", Vector2.new(720, 132), Vector2.new(0.5, 1), UDim2.new(0.5, 0, 1, -82))
	dock.Visible = false
	phoneSize(dock)
	local dockScale = Instance.new("UIScale")
	dockScale.Parent = dock
	local plate = UiBuild.slice(dock, { x = 0, y = 14, w = 720, h = 110 }, "frame_rivet")
	plate.Name = "Plate"
	plate.ZIndex = 2
	local skull = UiBuild.glyph(dock, { x = 66, y = 69, w = 64, h = 64, ax = 0.5, ay = 0.5 }, "g_skull", C.Red)
	skull.ZIndex = 4
	local dockTitle = UiBuild.text(plate, { x = 104, y = 14, w = 330, h = 44 }, {
		text = "YOU DIED",
		size = 34,
		font = F.Title,
		color = Color3.fromRGB(255, 150, 130),
		align = "left",
		name = "Title",
		z = 4,
	})
	local spectating = UiBuild.text(plate, { x = 104, y = 58, w = 330, h = 30 }, {
		text = "",
		size = 19,
		color = C.Body,
		align = "left",
		outline = 1.5,
		name = "Spectating",
		z = 4,
	})
	local respawn = UiBuild.button(plate, { x = 690, y = 55, w = 236, h = 70, ax = 1, ay = 0.5 }, {
		name = "Respawn",
		style = "Gold",
		text = "RESPAWN",
		size = 24,
		glyph = "g_robux",
		shine = true,
		onClick = function()
			self:_buyWayBack()
		end,
	})
	respawn.ZIndex = 5

	------------------------------------------------------------------ window

	-- 60 taller than it was, for the Tickets line between the words and the
	-- buttons
	local holder = UiBuild.cluster(gui, "Holder", Vector2.new(620, 460), Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.46))
	holder.Visible = false
	phoneSize(holder)
	local windowScale = Instance.new("UIScale")
	windowScale.Parent = holder
	local window, content = UiBuild.window(holder, { x = 0, y = 0, w = 620, h = 460 }, {
		title = "THE TANK HAS FALLEN",
		glyph = "g_skull",
		headerH = 70,
	})
	local cw = 620
	local art = UiBuild.image(content, { x = cw / 2, y = 64, w = 120, h = 104, ax = 0.5, ay = 0.5 }, "heart_low")
	art.Name = "Art"
	art.ZIndex = 5
	local body = UiBuild.text(content, { x = 40, y = 120, w = cw - 80, h = 64 }, {
		text = "",
		size = 20,
		font = F.Body,
		color = C.Body,
		align = "center",
		outline = 1.2,
		wrap = true,
		name = "Body",
		z = 5,
	})
	-- What the game has earned in Tickets, counted up to (_revealTickets)
	local tickets = UiBuild.text(content, { x = cw / 2, y = 218, w = cw - 80, h = 40, ax = 0.5, ay = 0.5 }, {
		text = "",
		size = 30,
		font = F.Title,
		color = C.Gold,
		align = "center",
		name = "Tickets",
		z = 5,
	})
	local ticketsScale = Instance.new("UIScale")
	ticketsScale.Parent = tickets
	local rebuild = UiBuild.button(content, { x = cw / 2, y = 282, w = 300, h = 66, ax = 0.5, ay = 0.5 }, {
		name = "Rebuild",
		style = "Gold",
		text = "REBUILD",
		size = 24,
		glyph = "g_robux",
		shine = true,
		onClick = function()
			self:_buyWayBack()
		end,
	})
	rebuild.ZIndex = 6
	-- Not in the Cutscene place (ONBOARDING): LOBBY alone there, in the middle
	local playAgain = if ONBOARDING
		then nil
		else UiBuild.button(content, { x = cw / 2 - 8, y = 352, w = 268, h = 54, ax = 1, ay = 0.5 }, {
			name = "PlayAgain",
			style = "Green",
			text = "PLAY AGAIN",
			size = 19,
			glyph = "g_user",
			onClick = function()
				self:_votePlayAgain()
			end,
		})
	if playAgain then
		playAgain.ZIndex = 6
	end
	local lobbyRect = if ONBOARDING
		then { x = cw / 2, y = 352, w = 210, h = 54, ax = 0.5, ay = 0.5 }
		else { x = cw / 2 + 8, y = 352, w = 210, h = 54, ax = 0, ay = 0.5 }
	local lobby = UiBuild.button(content, lobbyRect, {
		name = "Lobby",
		style = "Dark",
		text = "LOBBY",
		size = 19,
		glyph = "g_home",
		onClick = function()
			self:_toLobby()
		end,
	})
	lobby.ZIndex = 6

	UiKit.animate(gui)

	self._dock = { Frame = dock, Scale = dockScale, Title = dockTitle, Spectating = spectating, Respawn = respawn }
	self._window = {
		Frame = holder,
		Scale = windowScale,
		Title = window:FindFirstChild("Title", true),
		Body = body,
		Art = art,
		Tickets = tickets,
		TicketsScale = ticketsScale,
		Rebuild = rebuild,
		PlayAgain = playAgain,
		Lobby = lobby,
	}
end

-- One of the two faces up with a little pop, the other down
function RespawnController:_showFace(rebuild: boolean)
	local dock, window = self._dock, self._window
	local face = if rebuild then window else dock
	local other = if rebuild then dock else window
	other.Frame.Visible = false

	if not face.Frame.Visible then
		face.Frame.Visible = true
		face.Scale.Scale = if rebuild then 0.92 else 0.96
		TweenService:Create(face.Scale, UiTheme.Tween.Screen, { Scale = 1 }):Play()
		-- The window open: the Tickets the game has earned count up on it
		if rebuild then
			self:_revealTickets()
		end
	end
	if not rebuild then
		self:_stopTickets()
	end
	TweenService:Create(self._shade, UiTheme.Tween.Screen, {
		BackgroundTransparency = if rebuild then SHADE else 1,
	}):Play()
end

--------------------------------------------------------------------------------
-- The Tickets line
--------------------------------------------------------------------------------

local function ticketsText(amount: number): string
	return ("+%s TICKETS"):format(UiDraw.amount(amount))
end

-- What the server says the game has earned this player so far
local function earnedTickets(): number
	local earned = LocalPlayer:GetAttribute(TICKETS_ATTRIBUTE)
	return if type(earned) == "number" then earned else 0
end

-- Calls off whatever the Tickets line was counting
function RespawnController:_stopTickets()
	self._ticketsToken += 1
	if self._ticketsTween then
		self._ticketsTween:Cancel()
		self._ticketsTween = nil
	end
end

--[=[
	Counts the Tickets line from what it shows to `to` over `duration`: quick
	at first, easing in to land. `onLanded` once it gets there, unless a new
	count or the window closing called it off first.
]=]
function RespawnController:_countTickets(to: number, duration: number, onLanded: (() -> ())?)
	self:_stopTickets()
	local token = self._ticketsToken
	local label = self._window.Tickets

	local value = Instance.new("NumberValue")
	value.Value = self._ticketsShown
	value.Changed:Connect(function(current)
		if self._ticketsToken == token then
			self._ticketsShown = current
			UiDraw.setText(label, ticketsText(math.floor(current + 0.5)))
		end
	end)

	local info = TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
	local tween = TweenService:Create(value, info, { Value = to })
	self._ticketsTween = tween
	tween.Completed:Connect(function(state)
		value:Destroy()
		if state == Enum.PlaybackState.Completed and self._ticketsToken == token then
			self._ticketsTween = nil
			if onLanded then
				onLanded()
			end
		end
	end)
	tween:Play()
end

-- The landing: a little pop past full size, wobbling back down, and the chime
function RespawnController:_popTickets()
	local scale = self._window.TicketsScale
	local up = TweenService:Create(scale, TweenInfo.new(TICKETS_POP_UP, Enum.EasingStyle.Quad), { Scale = TICKETS_POP })
	up.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed then
			local down = TweenInfo.new(TICKETS_POP_DOWN, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out)
			TweenService:Create(scale, down, { Scale = 1 }):Play()
		end
	end)
	up:Play()
	SoundController:Play("DollarBonus", nil, { gap = 0.3 })
end

--[=[
	The window has just opened: its Tickets line starts at nothing, small,
	and once the window's own pop is over counts up to what the game has
	earned -- the longer the more there is -- growing to full size as it
	goes, and pops as it lands.
]=]
function RespawnController:_revealTickets()
	self:_stopTickets()
	local window = self._window
	self._ticketsShown = 0
	self._ticketsLanded = false
	UiDraw.setText(window.Tickets, ticketsText(0))
	window.TicketsScale.Scale = TICKETS_GROW_FROM

	local token = self._ticketsToken
	task.delay(TICKETS_DELAY, function()
		if self._ticketsToken ~= token or not window.Frame.Visible then
			return
		end
		local earned = earnedTickets()
		local share = math.clamp(earned / TicketRewardConfig.Cap, 0, 1)
		local duration = TICKETS_COUNT.Min + (TICKETS_COUNT.Max - TICKETS_COUNT.Min) * share
		local info = TweenInfo.new(duration, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		TweenService:Create(window.TicketsScale, info, { Scale = 1 }):Play()
		self:_countTickets(earned, duration, function()
			self._ticketsLanded = true
			self:_popTickets()
			-- Earned a little more while it counted: rolled on up to it
			self:_rollTickets()
		end)
	end)
end

-- Once the opening count has landed, a rise rolls the number on up to it,
-- without the pop
function RespawnController:_rollTickets()
	local earned = earnedTickets()
	if self._ticketsLanded and math.floor(self._ticketsShown + 0.5) ~= earned then
		self:_countTickets(earned, TICKETS_ROLL)
	end
end

--------------------------------------------------------------------------------
-- Behaviour
--------------------------------------------------------------------------------

--[=[
	The screens in ALSO_HIDDEN off, each kept off till _showAlso: Satchel shows
	its hotbar again as the Roblox menu closes. Wanted back on meanwhile, it is
	on once they are back.
]=]
function RespawnController:_hideAlso()
	local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return
	end
	for _, name in ALSO_HIDDEN do
		local screen = playerGui:FindFirstChild(name)
		if not (screen and screen:IsA("ScreenGui")) or self._alsoHidden[screen] then
			continue
		end
		local entry = { was = screen.Enabled }
		screen.Enabled = false
		entry.connection = screen:GetPropertyChangedSignal("Enabled"):Connect(function()
			if screen.Enabled then
				entry.was = true
				screen.Enabled = false
			end
		end)
		self._alsoHidden[screen] = entry
	end
end

-- Every screen _hideAlso put away back as it was
function RespawnController:_showAlso()
	for screen, entry in self._alsoHidden do
		entry.connection:Disconnect()
		if screen.Parent then
			screen.Enabled = entry.was
		end
	end
	table.clear(self._alsoHidden)
end

--[=[
	The gun in the dead body's hands put away, so its own code takes its
	screens down -- its ammo box, its crosshair, a phone's Shoot and Aim:
	nothing else puts it away at a death, as the body keeps what it held. Only
	a gun: holding a totem's tool is how a totem is carried, and a carry is kept
	through a death.
]=]
function RespawnController:_putGunAway()
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local tool = character and character:FindFirstChildOfClass("Tool")
	if humanoid and isGunTool(tool) then
		local ok, problem = pcall(humanoid.UnequipTools, humanoid)
		if not ok then
			warn("[Respawn] could not put the gun away:", problem)
		end
	end
end

-- Both faces down, and the shade off the game, while the tank's moment
-- plays over this screen (Show); _refreshRespawnButton brings one back
function RespawnController:_hideFaces()
	self._dock.Frame.Visible = false
	self._window.Frame.Visible = false
	self:_stopTickets()
	TweenService:Create(self._shade, UiTheme.Tween.Screen, { BackgroundTransparency = 1 }):Play()
end

--[=[
	Swaps the game's screens for the respawn screen. `reason` is what the server
	said happened: "Died" or "TankDestroyed".
]=]
function RespawnController:Show(reason: string?)
	-- The gun out of the hands: dead, the screen already up (the tank fell
	-- first) or not -- or held still by the tank's fall, the camera on the
	-- tank and nothing to shoot
	if reason == "Died" or reason == "TankDestroyed" then
		self:_putGunAway()
	end
	-- The tank's fall, as the server says it -- unless its hitpoints running
	-- out started it already: its moment, for everyone, comes first
	if reason == "TankDestroyed" then
		shared("TankFallController"):Begin()
	end

	if self._shown then
		-- Already dead when the tank fell: the way back is now a Rebuild
		if reason == "TankDestroyed" then
			self._reason = reason
			-- Still in the moment of dying, the screen it opens shows this.
			-- Else what is up goes while the tank comes down, and the window
			-- comes after it
			if not self._revealing then
				self._revealToken += 1
				local token = self._revealToken
				self._revealing = true
				self:_hideFaces()
				DeathMomentController:After(function()
					if self._revealToken ~= token or not self._shown then
						return
					end
					self._revealing = false
					self:_refreshRespawnButton()
				end)
			end
		end
		return
	end

	local gui = self._gui
	if not gui then
		return
	end
	self._shown = true
	self._reason = reason
	-- Dying: the death bell, as its moment starts (the tank's explosion is
	-- TankFallController's, as it breaks)
	if reason == "Died" then
		SoundController:Play(DEATH_KEY, nil, { gap = 2 })
	end

	UIController:HideScreens(SCREENS_OWNER, { [gui] = true })
	self:_hideAlso()

	-- The screen itself only once the moment is over (DeathMomentController):
	-- of dying, or of the tank falling (none, joined with it down already:
	-- at once)
	self._revealToken += 1
	local token = self._revealToken
	self._revealing = true

	local function open()
		if self._revealToken ~= token or not self._shown then
			return
		end
		self._revealing = false
		gui.Enabled = true
		self._shade.BackgroundTransparency = 1
		self:_refreshRespawnButton()

		-- A teammate watched -- not once the tank is down, when the camera
		-- stays on where it stood
		if self._reason == "Died" then
			SpectateController:Start(function(target)
				self:_showSpectating(target)
			end)
		end
	end

	local function reveal()
		if self._revealToken ~= token or not self._shown then
			return
		end
		-- Off the body to a teammate: under a quick black, not a jump
		if self._reason == "Died" and self:_othersAlive() then
			DeathMomentController:CoverCut(open)
		else
			open()
		end
	end

	if reason == "Died" then
		DeathMomentController:Begin(LocalPlayer.Character)
	end
	DeathMomentController:After(reveal)
end

function RespawnController:_showSpectating(target: Player?)
	local label = self._dock and self._dock.Spectating
	if not label then
		return
	end
	UiDraw.setText(label, if target then "Spectating " .. target.DisplayName else "")
end

-- Someone else in the server still alive, to watch and come back next to
function RespawnController:_othersAlive(): boolean
	return #SpectateController:GetAliveOthers() > 0
end

-- The way back is a Rebuild only once the oil tank has fallen (the user,
-- 11-21: alone and dead, "i should have revive"); a Respawn otherwise
function RespawnController:_tankDown(): boolean
	return self._reason == "TankDestroyed"
end

--[=[
	Which face applies: the window once the tank is down or everyone is dead
	-- PLAY AGAIN and LOBBY are there, with nobody left to watch -- and the
	dock for a death while someone else is still standing. Checked live, so
	the dock turns into the window the moment the last teammate falls.
]=]
function RespawnController:_wantsWindow(): boolean
	return self:_tankDown() or not self:_othersAlive()
end

-- What the button buys next: the server's next rebuild for a fallen tank,
-- this player's own next revive otherwise -- or nil, all three of it used
function RespawnController:_nextProduct(): number?
	if self:_tankDown() then
		return RespawnProducts.nextRebuild()
	end
	return RespawnProducts.nextRevive(LocalPlayer)
end

--[=[
	The face that applies right now: the dock with RESPAWN, or the window --
	REBUILD for a fallen tank, RESPAWN for everyone down -- with PLAY AGAIN
	and LOBBY, saying why. Either button gone once its three are used.
]=]
function RespawnController:_refreshRespawnButton()
	local inWindow = self:_wantsWindow()
	self:_showFace(inWindow)
	local available = self:_nextProduct() ~= nil

	if inWindow then
		local window = self._window
		local tankDown = self:_tankDown()
		if window.Title then
			UiDraw.setText(window.Title, if tankDown then "THE TANK HAS FALLEN" else "EVERYONE IS DOWN")
		end
		shared("UiArt").swap(window.Art, if tankDown then "petrol_tank" else "heart_low")
		local body
		if tankDown then
			body = if available then BODY_TANK else BODY_TANK_SPENT:format(#RespawnProducts.Rebuild)
		else
			body = if available then BODY_DOWN else BODY_DOWN_SPENT:format(#RespawnProducts.Revive)
		end
		UiDraw.setText(window.Body, body)
		UiBuild.setButtonText(window.Rebuild, if tankDown then "REBUILD" else "RESPAWN")
		window.Rebuild.Visible = available
		self:_refreshPlayAgain()
	else
		self._dock.Respawn.Visible = available
	end
end

function RespawnController:_refreshPlayAgain()
	local button = self._window and self._window.PlayAgain
	if not button then
		return
	end
	local staying = if self._staying > 0 then self._staying else #Players:GetPlayers()
	UiBuild.setButtonText(button, ("PLAY AGAIN %d/%d"):format(self._agreed, staying))
end

function RespawnController:_votePlayAgain()
	if self._voting then
		return
	end
	self._voting = true

	votePlayAgain
		:Request()
		:andThen(function(ok)
			self._voting = false
			if not ok then
				notifyError("You can't vote to play again right now!")
			end
		end)
		:catch(function(err)
			self._voting = false
			warn("[Respawn] play-again vote failed:", err)
		end)
end

-- The next of the three, from the dock or the window alike -- nothing once
-- all three are used, when the button is gone anyway
function RespawnController:_buyWayBack()
	local product = self:_nextProduct()
	if product then
		Store:promptProduct(product)
	end
end

--[=[
	Takes the respawn screen down and puts the game's screens back as they were.
]=]
function RespawnController:Hide()
	if not self._shown then
		return
	end
	self._shown = false
	self._revealToken += 1
	self._revealing = false
	SpectateController:Stop()
	self:_showSpectating(nil)
	self:_stopTickets()

	local gui = self._gui
	if gui then
		gui.Enabled = false
		self._dock.Frame.Visible = false
		self._window.Frame.Visible = false
	end

	UIController:ShowScreens(SCREENS_OWNER)
	self:_showAlso()
end

function RespawnController:_toLobby()
	if self._sending then
		return
	end
	self._sending = true

	returnToLobby
		:Request()
		:andThen(function(ok)
			if not ok then
				self._sending = false
				notifyError("Couldn't send you to the lobby! Try again.")
			end
		end)
		:catch(function(err)
			self._sending = false
			warn("[Respawn] lobby request failed:", err)
		end)
end

--[=[
	The old StarterGui RespawnGui of a place not yet updated: kept off, so it
	never shows over this one (GameHud takes it out of PlayerGui too).
]=]
function RespawnController:onInit()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")

	local function hideOnArrival(child: Instance)
		if child.Name ~= RESPAWN_GUI_NAME or not child:IsA("ScreenGui") or child:GetAttribute("UiBuild") then
			return
		end
		child:SetAttribute("ManualEnable", true)
		child.Enabled = false
	end

	for _, child in playerGui:GetChildren() do
		hideOnArrival(child)
	end
	playerGui.ChildAdded:Connect(hideOnArrival)
end

function RespawnController:onStart()
	self:_build()

	-- The mouse while this is up: MouseController

	-- Where the vote stands, whenever it changes
	playAgainCount:On(function(agreed, staying)
		self._agreed = agreed
		self._staying = staying
		self:_refreshPlayAgain()
	end)

	showRespawn:On(function(reason)
		self:Show(reason)
	end)

	-- Someone died, came back, joined or left: Respawn may come or go
	SpectateController.AliveChanged:Connect(function()
		-- (not while the moment of dying is on: the screen it opens is fresh)
		if self._shown and not self._revealing then
			self:_refreshRespawnButton()
		end
	end)

	-- One more of the three used: the button may have just gone dark
	local function countChanged()
		if self._shown and not self._revealing then
			self:_refreshRespawnButton()
		end
	end
	LocalPlayer:GetAttributeChangedSignal(RespawnProducts.RevivesUsed):Connect(countChanged)
	workspace:GetAttributeChangedSignal(RespawnProducts.RebuildsUsed):Connect(countChanged)

	-- The game earning more while the window is up -- a defence still killing
	-- -- rolls its Tickets line on up
	LocalPlayer:GetAttributeChangedSignal(TICKETS_ATTRIBUTE):Connect(function()
		if self._shown and self._window.Frame.Visible then
			self:_rollTickets()
		end
	end)

	-- A bought respawn or rebuild went through
	hideRespawn:On(function()
		self:Hide()
	end)

	-- On their feet again, whichever way -- a Respawn bought, the day bringing
	-- the fallen back, a Rebuild: the weapons are theirs again, should this
	-- screen's own closing (HideRespawn) never have come
	LocalPlayer.CharacterAdded:Connect(function()
		self:_showAlso()
	end)

	-- The teleport fell through after the server had started it: Lobby works again
	returnFailed:On(function()
		self._sending = false
		warn("[Respawn] could not reach the lobby -- press Lobby to try again")
	end)

	-- Joined with the tank down already (TankFallController): the server sent
	-- this screen to those there as it fell, and to nobody since
	if shared("TankFallController"):IsDown() then
		self:Show("TankDestroyed")
	end
end

return RespawnController
