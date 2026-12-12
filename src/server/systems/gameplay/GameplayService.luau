local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")

local LobbyConfig = shared("LobbyConfig")
local DayNight = shared("DayNight")
local DayNightLighting = shared("DayNightLighting")
local TrainService = shared("TrainService")
local NPCService = shared("NPCService")
local PetrolService = shared("PetrolService")
local Net = shared("Net")
local toPlayer = shared("toPlayer")
local settleDeadBody = shared("settleDeadBody")
local DifficultyConfig = shared("DifficultyConfig")

local ns = Net.Server("Gameplay")
local stateChanged = ns:Event("StateChanged")
local gameplayStarted = ns:Event("GameplayStarted")

-- The Day/Night button (DayNightController): by day it starts the night, by
-- night it calls Day -- which comes once the wave on the field is wiped out --
-- and pressed again it takes that back. Everyone is told who pressed it and
-- what it did, as (userId, name, action): "Night", "Day" or "Cancel" -- or
-- "Skip", for the SkipWave button.
local requestSwitch = ns:Rpc("RequestDayNight")
local switchPressed = ns:Event("DayNightPressed")
-- The SkipWave button: the next wave now, on top of what is left of this one
local requestSkip = ns:Rpc("SkipWave")

-- Told when the run is over, so clients can show it ending
local runEnded = ns:Event("RunEnded")

-- Puts up the respawn screen: for one player when they die ("Died"), for
-- everyone when the tank falls ("TankDestroyed"). Nobody is moved anywhere
-- until they choose to be -- the screen's Lobby button asks for that.
local showRespawn = ns:Event("ShowRespawn")
local hideRespawn = ns:Event("HideRespawn")
local returnToLobby = ns:Rpc("ReturnToLobby")
-- The teleport to the lobby fell through after it had started, so the
-- respawn screen's Lobby button can be pressed again
local returnFailed = ns:Event("ReturnFailed")

-- The respawn screen's PlayAgain button: a vote to start a new game together.
-- Toggles this player's vote; everyone is told the new count as (n, m) --
-- n agreed, m still here -- and when n reaches m they all go together.
local votePlayAgain = ns:Rpc("VotePlayAgain")
local playAgainCount = ns:Event("PlayAgainCount")

-- Seconds a respawned player takes no damage
local RESPAWN_IMMUNITY = 5
-- Seconds a rebuilt tank takes no damage
local REBUILD_TANK_IMMUNITY = 10


-- The starting area, inside the base
local StartModel = workspace:WaitForChild("Base"):WaitForChild("StartModel")

local GameplayService = {
	_dayNight = nil,
	_ended = false,
	-- Day has been called for: it comes once the wave on the field is wiped
	-- out, and no other wave follows it
	_dayRequested = false,

	-- Players already on their way out, so nothing tries to send them twice.
	-- Weak-keyed: a player who leaves takes their entry with them.
	_returning = setmetatable({}, { __mode = "k" }),
	-- Players looking at the respawn screen right now
	_screenUp = setmetatable({}, { __mode = "k" }),
	-- Who has agreed to play again with the same teammates
	_playAgain = setmetatable({}, { __mode = "k" }),
	-- Set once everyone agreed and the teleport to a new game is under way
	_playingAgain = false,
	-- This game's difficulty, a DifficultyConfig name (_setDifficulty)
	_difficulty = DifficultyConfig.Default,
	_players = {}
}



-- Also hands back the difficulty the lobby sent with the teleport, if any
local function waitForAllPlayers(timeout: number)
	local expectedCount = nil
	local difficulty = nil
	local elapsed = 0

	local function readData(player)
		local joinData = player:GetJoinData()
		local data = joinData and joinData.TeleportData
		if type(data) ~= "table" then
			return
		end
		if expectedCount == nil and data.expectedCount then
			expectedCount = data.expectedCount
		end
		if difficulty == nil and type(data.difficulty) == "string" then
			difficulty = data.difficulty
		end
	end

	local conn = Players.PlayerAdded:Connect(readData)
	for _, player in Players:GetPlayers() do
		readData(player)
	end

	while expectedCount == nil and elapsed < timeout do
		task.wait(1)
		elapsed += 1
		workspace:SetAttribute("WaitingTime", elapsed)
	end

	expectedCount = expectedCount or 1

	while #Players:GetPlayers() < expectedCount and elapsed < timeout do
		task.wait(1)
		elapsed += 1
		workspace:SetAttribute("WaitingTime", elapsed)
	end

	conn:Disconnect()
	return Players:GetPlayers(), difficulty
end

--[=[
	Sends players back to the place they came from.

	One call for the whole group rather than a call each, so a party arrives
	together rather than in whatever order the loop reached them.
]=]
local function sendToLobby(players: { Player }): boolean
	if #players == 0 then
		return false
	end

	if LobbyConfig.Place_Id == 0 then
		warn("[Gameplay] LobbyConfig.Place_Id is not set -- nobody can be sent back")
		return false
	end

	local ok, err = pcall(function()
		TeleportService:TeleportAsync(LobbyConfig.Place_Id, players)
	end)

	if not ok then
		warn(("[Gameplay] could not return players to the lobby: %s"):format(tostring(err)))
	end
	return ok
end

--[=[
	Sends one player back to the lobby, when they ask to from the respawn
	screen. Once only: a second press while the teleport is under way would be
	an error rather than a no-op.
]=]
function GameplayService:ReturnPlayer(player: Player): boolean
	if self._returning[player] then
		return true
	end
	self._returning[player] = true

	-- Off to the lobby: no longer one of the m, and no longer agreeing
	self._playAgain[player] = nil
	self:_updatePlayAgain()

	-- Refused outright: no longer leaving, so they can try again and a
	-- Rebuild treats them like anyone else
	if not sendToLobby({ player }) then
		self._returning[player] = nil
		self:_updatePlayAgain()
		return false
	end
	return true
end

--[=[
	Ends the run.

	The tank falling is the loss condition: there is nothing left to defend and
	nothing left to sell, so the round is over rather than merely going badly.
	The world stops and everyone gets the respawn screen -- nobody is sent
	anywhere until they press its Lobby button.

	Guarded, because the tank can take its last several hits on the same tick.
	The day/night cycle is frozen with it, so nobody can switch a lost run.
]=]
function GameplayService:EndRun()
	if self._ended then
		return
	end
	self._ended = true

	-- Stop the world before moving anyone: a wave still spawning into a place
	-- the players are leaving is work nobody will ever see. Lost to that wave,
	-- so a Rebuild's next night starts with it again.
	NPCService:StopNight(true)
	TrainService:StopTrains()

	if self._dayNight then
		self._dayNight:stop()
	end

	runEnded:FireAll()
	for _, player in Players:GetPlayers() do
		self:_showScreen(player, "TankDestroyed")
	end
	self:_updatePlayAgain()
end

local function isDead(player: Player): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid == nil or humanoid.Health <= 0
end

function GameplayService:_showScreen(player: Player, reason: string)
	self._screenUp[player] = true
	showRespawn:Fire(player, reason)
end

function GameplayService:_hideScreen(player: Player)
	if self._screenUp[player] then
		self._screenUp[player] = nil
		hideRespawn:Fire(player)
	end
end

--[=[
	Brings a dead player back, untouchable for `immunity` seconds: a visible
	ForceField, which Humanoid:TakeDamage -- the way every hit on a player
	lands -- already respects.
]=]
function GameplayService:_spawnPlayer(player: Player, immunity: number)
	player:LoadCharacter()

	local character = player.Character
	if character then
		local shield = Instance.new("ForceField")
		shield.Visible = true
		shield.Parent = character
		task.delay(immunity, function()
			shield:Destroy()
		end)
	end
end

-- Nobody in the server on their feet, `leaving` not counted: a player on
-- their way out is still in Players while PlayerRemoving runs
function GameplayService:_nobodyAlive(leaving: Player?): boolean
	for _, player in Players:GetPlayers() do
		if player ~= leaving and not isDead(player) then
			return false
		end
	end
	return true
end

--[=[
	Whether the respawn screen offers Lobby and PlayAgain: the tank is down --
	the way back is a Rebuild -- or nobody is alive, each of them coming back
	with a Respawn.
]=]
function GameplayService:_playAgainOffered(): boolean
	return self._ended or self:_nobodyAlive()
end

--[=[
	While nobody in the server is on their feet, the zombies only wander (the
	user, 11-21: "just free roam"): nothing attacks the tank or the defences
	until someone comes back with RESPAWN. Set again on every spawn, death
	and leaving.
]=]
function GameplayService:_updateRoaming(leaving: Player?)
	NPCService:SetRoaming(self:_nobodyAlive(leaving))
end

-- Everyone still in the server and not on their way to the lobby
function GameplayService:_stayingPlayers(): { Player }
	local staying = {}
	for _, player in Players:GetPlayers() do
		if not self._returning[player] then
			table.insert(staying, player)
		end
	end
	return staying
end

--[=[
	Tells everyone the vote as it stands -- n agreed out of m still here --
	and starts the new game once nobody is missing.
]=]
function GameplayService:_updatePlayAgain()
	if self._playingAgain then
		return
	end

	local staying = self:_stayingPlayers()
	local agreed = 0
	for _, player in staying do
		if self._playAgain[player] then
			agreed += 1
		end
	end

	playAgainCount:FireAll(agreed, #staying)

	if agreed > 0 and agreed == #staying and self:_playAgainOffered() then
		self:_startNewGame(staying)
	end
end

-- The vote is over, without a new game: a Rebuild was bought, or the night
-- brought everyone back
function GameplayService:_clearPlayAgain()
	table.clear(self._playAgain)
	self:_updatePlayAgain()
end

--[=[
	Everyone agreed: they all go to a fresh server of this game, together. A
	reserved one, so nobody else is matched in with them, and told how many
	are coming so it waits for the whole group before it starts.
]=]
function GameplayService:_startNewGame(players: { Player })
	self._playingAgain = true
	-- print(("[Gameplay] everyone agreed -- %d players off to a new game"):format(#players))

	local ok, err = pcall(function()
		local options = Instance.new("TeleportOptions")
		options.ShouldReserveServer = true
		-- The same flat keys the lobby sends, the difficulty kept for the new game
		options:SetTeleportData({ expectedCount = #players, difficulty = self._difficulty })
		TeleportService:TeleportAsync(game.PlaceId, players, options)
	end)

	if not ok then
		warn(("[Gameplay] could not start a new game: %s"):format(tostring(err)))
		self:_playAgainFailed()
	end
end

-- The new game fell through: the vote starts over, so they can try again
function GameplayService:_playAgainFailed()
	self._playingAgain = false
	self:_clearPlayAgain()
end

--[=[
	Everyone dead back on their feet, with the respawn shield, and every
	respawn screen closed.

	Not anyone on their way to the lobby: they chose to go, so they are left
	on the respawn screen rather than pulled back in seconds before they leave.
]=]
function GameplayService:_reviveEveryone()
	self:_clearPlayAgain()

	for _, player in Players:GetPlayers() do
		if self._returning[player] then
			continue
		end

		self:_hideScreen(player)
		if isDead(player) then
			self:_spawnPlayer(player, RESPAWN_IMMUNITY)
		end
	end
end

--[=[
	The night is over. If anyone made it through, the ones who fell come back
	for free; with nobody left standing, it takes a Respawn each.
]=]
function GameplayService:_reviveSurvivedNight()
	local anyoneAlive = false
	for _, player in Players:GetPlayers() do
		if not isDead(player) then
			anyoneAlive = true
			break
		end
	end

	if anyoneAlive then
		self:_reviveEveryone()
	end
end

--[=[
	A Revive product (any of the three): one dead player back into a run that
	is still going -- next to a teammate, or alone into a field of zombies
	that only wandered while nobody was alive (_updateRoaming). If the tank
	fell while the purchase was going through, it is honoured as a Rebuild
	instead, so nobody pays for a respawn they cannot use.

	Whether it brought them back, either way. Not when they were already on
	their feet -- brought back for free while buying -- so that revive is not
	counted as used (ShopService).
]=]
function GameplayService:RespawnPlayer(player: Player): boolean
	if not isDead(player) then
		warn(("[Gameplay] %s bought a respawn but is not dead"):format(player.Name))
		return false
	end
	-- The tank fell while the purchase was going through: a respawn alone
	-- would put them back into a lost run, so what they paid for counts as a
	-- Rebuild -- which brings them back too
	if self._ended then
		-- print(("[Gameplay] %s's respawn landed after the tank fell -- rebuilding instead"):format(player.Name))
		self:Rebuild(player)
		return true
	end

	self:_hideScreen(player)
	self:_spawnPlayer(player, RESPAWN_IMMUNITY)
	return true
end

--[=[
	The Rebuild product, for when the tank is down: the oil tank back at full
	hitpoints and untouchable for a while, everyone who is dead back on their
	feet, and the day back (the user, 11-21: "rebuild should start from the
	same last wave, but should be daytime"). The sun burns what is left of the
	wave, as at any dawn, and the next night starts again from the wave that
	brought the tank down (NPCService:StartNight). Bought during the day, the
	day just carries on.
]=]
function GameplayService:Rebuild(buyer: Player)
	PetrolService:RebuildTank(REBUILD_TANK_IMMUNITY)

	local dayNight = self._dayNight
	if dayNight then
		if self._ended then
			-- The cycle was frozen when the run was lost; it picks up where it
			-- was, finishing a fade the end cut off
			self._ended = false
			dayNight:resume()
		end
		-- Lost at night, which is where it always is: the fade to Day, and with
		-- it the trains and everything else a dawn brings. Already day, the
		-- trains the loss stopped come back now rather than at the next dawn.
		local state = dayNight:getState()
		if state == "Night" then
			dayNight:switchTo("Day")
		elseif state == "Day" then
			TrainService:StartTrains()
		end
	end

	self:_reviveEveryone()

	-- print(("[Gameplay] %s rebuilt the oil tank"):format(buyer.Name))
end

--[=[
	Whether Day has been called for. Told to the waves -- the one on the field
	is the night's last -- and to the clients, as the DayRequested attribute.
]=]
function GameplayService:_setDayRequested(requested: boolean)
	self._dayRequested = requested
	NPCService:SetFinalWave(requested)
	workspace:SetAttribute("DayRequested", if requested then true else nil)
end

--[=[
	The Day/Night button, pressed by `player`. By day the night starts, at
	once. By night it calls Day, which comes as soon as the wave on the field
	is wiped out -- straight away when the night is between waves -- and
	pressed again before then, takes that back.

	Refused while the sky is still fading from one to the other, once the run
	is lost, and from a dead player.
]=]
function GameplayService:RequestSwitch(player: Player): boolean
	local dayNight = self._dayNight
	if not dayNight or self._ended or isDead(player) then
		return false
	end

	local state = dayNight:getState()
	if state == "Day" then
		if not dayNight:switchTo("Night") then
			return false
		end
		switchPressed:FireAll(player.UserId, player.DisplayName, "Night")
		return true
	end

	if state ~= "Night" then
		return false
	end

	self:_setDayRequested(not self._dayRequested)
	switchPressed:FireAll(player.UserId, player.DisplayName, if self._dayRequested then "Day" else "Cancel")

	-- Nothing left on the field to wait for
	if self._dayRequested and NPCService:IsBetweenWaves() then
		dayNight:switchTo("Day")
	end
	return true
end

--[=[
	The SkipWave button, pressed by `player`: the next wave comes now, on top
	of whatever is still alive of this one (NPCService:SkipWave says when that
	is allowed). Refused by day, once the run is lost, and from a dead player.
]=]
function GameplayService:SkipWave(player: Player): boolean
	local dayNight = self._dayNight
	if not dayNight or self._ended or isDead(player) or dayNight:getState() ~= "Night" then
		return false
	end
	if not NPCService:SkipWave() then
		return false
	end
	switchPressed:FireAll(player.UserId, player.DisplayName, "Skip")
	return true
end

--[=[
	This game's difficulty: the one the lobby sent with the teleport, or with
	none -- Studio, or a server joined straight -- the Difficulty attribute
	set on the place's workspace, else Easy (DifficultyConfig). Kept on the
	workspace as Difficulty, and handed to the waves, whose zombies come out
	that much tougher (NPCService:SetDifficulty).
]=]
function GameplayService:_setDifficulty(sent: string?)
	local name = sent or workspace:GetAttribute("Difficulty")
	if type(name) ~= "string" or DifficultyConfig.Zombies[name] == nil then
		if name ~= nil then
			warn(("[Gameplay] unknown difficulty %s -- playing %s"):format(tostring(name), DifficultyConfig.Default))
		end
		name = DifficultyConfig.Default
	end
	self._difficulty = name
	workspace:SetAttribute("Difficulty", name)
	NPCService:SetDifficulty(name)
end

function GameplayService:StartGameplay()
	self._dayNight = DayNight.new()
	gameplayStarted:FireAll()
	-- The starting area is gone once the game is running, not merely invisible
	-- and walked through: hiding it left every part in the world for the rest of
	-- the round, still replicated, still in every spatial query the NPCs and the
	-- placement grid run against the map.
	StartModel:Destroy()

	self._dayNight:onChange(function(state, nextState)
		-- On the workspace as well as told, for a player joining later: a day
		-- lasts as long as the players want it to, and with no event in all
		-- that time they would have nothing to go on. Where a fade is heading
		-- first, so whatever reacts to the state finds it already written.
		workspace:SetAttribute("DayNightNext", if state == "Transitioning" then nextState else nil)
		workspace:SetAttribute("DayNight", state)

		if state == "Transitioning" then
			-- The lighting fade is starting; tell clients so their UI can
			-- animate the transition in step with it. The train goes with the
			-- fade: off as the day ends, coming in as the next one dawns.
			stateChanged:FireAll(state, nextState)
			if nextState == "Day" then
				TrainService:StartTrains()
			elseif nextState == "Night" then
				TrainService:StopTrains()
			end
			return
		end

		stateChanged:FireAll(state)
		if state == "Day" then
			-- Day came; the next night starts uncalled
			self:_setDayRequested(false)
			TrainService:StartTrains()
			NPCService:StopNight()
			-- Whoever fell in the night comes back, as long as someone held on
			self:_reviveSurvivedNight()
		elseif state == "Night" then
			TrainService:StopTrains()
			NPCService:StartNight()
		end
	end)

	self._dayNight:start()

	-- A wave wiped out with Day called for: the night is over. Checked against
	-- the state, so a late signal cannot start a fade from anywhere else.
	NPCService.WaveCleared:Connect(function()
		if self._dayRequested and self._dayNight and self._dayNight:getState() == "Night" then
			self._dayNight:switchTo("Day")
		end
	end)

	-- The run's one losing end. Connected here rather than at onStart so it can
	-- only fire against a round that actually began.
	PetrolService.TankDestroyed:Connect(function()
		self:EndRun()
	end)
end

--[=[
	Watches a player for the death that ends their run.
]=]
function GameplayService:_watchPlayer(player: Player)
	local function watchCharacter(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid then
			return
		end

		-- The body stays in one piece when it dies, so the client can play the
		-- death pose on it (DeathPoseController) until the respawn. Left on,
		-- the joints come apart and there is nothing left to animate.
		humanoid.BreakJointsOnDeath = false

		-- On their feet: if the zombies were only wandering, they fight again
		self:_updateRoaming()

		-- No automatic way out, and no automatic respawn: the respawn screen
		-- decides what happens next
		humanoid.Died:Connect(function()
			-- Stood up and pinned where it fell, for the death pose to lay it
			-- down flat and still (settleDeadBody)
			settleDeadBody(character)

			self:_showScreen(player, "Died")
			-- Maybe the last one standing: the vote opens, and the zombies
			-- only wander until someone is back
			self:_updatePlayAgain()
			self:_updateRoaming()
		end)
	end

	player.CharacterAdded:Connect(watchCharacter)

	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end
end

function GameplayService:onInit()
	-- Characters are spawned by hand: once on joining, and after that only when
	-- the respawn screen asks. Left on, Roblox would bring a dead player
	-- straight back a few seconds later, whatever the screen says.
	Players.CharacterAutoLoads = false

	local function spawnOnJoin(player: Player)
		if not player.Character then
			player:LoadCharacter()
		end
	end
	Players.PlayerAdded:Connect(spawnOnJoin)
	for _, player in Players:GetPlayers() do
		task.spawn(spawnOnJoin, player)
	end
end

function GameplayService:onStart()
	-- The day's lighting from the start, the lobby's too, before any cycle
	-- runs (Day_LightingSetup, DayNightLighting)
	DayNightLighting.set("Day")

	-- The Day/Night button
	requestSwitch:OnRequest(function(user)
		local player = toPlayer(user)
		if not player then
			return false
		end
		return self:RequestSwitch(player)
	end)

	-- The SkipWave button
	requestSkip:OnRequest(function(user)
		local player = toPlayer(user)
		if not player then
			return false
		end
		return self:SkipWave(player)
	end)

	-- The respawn screen's Lobby button
	returnToLobby:OnRequest(function(user)
		local player = toPlayer(user)
		if not player then
			return false
		end
		return self:ReturnPlayer(player)
	end)

	-- TeleportAsync can accept a teleport and have it fail afterwards. The
	-- player is still here, so they are no longer leaving.
	-- The respawn screen's PlayAgain button. Only while a Rebuild is what is on
	-- offer; returns the vote as it now stands.
	votePlayAgain:OnRequest(function(user)
		local player = toPlayer(user)
		if not player or self._returning[player] or self._playingAgain or not self:_playAgainOffered() then
			return false
		end

		self._playAgain[player] = not self._playAgain[player] or nil
		self:_updatePlayAgain()
		return true
	end)

	-- Closing the game is leaving too: one fewer to wait for -- and, the last
	-- one standing gone, the zombies only wander
	Players.PlayerRemoving:Connect(function(player)
		self._playAgain[player] = nil
		self:_updateRoaming(player)
		task.defer(function()
			self:_updatePlayAgain()
		end)
	end)

	TeleportService.TeleportInitFailed:Connect(function(player, result, message)
		if self._playingAgain then
			warn(("[Gameplay] %s could not get to the new game (%s): %s"):format(player.Name, tostring(result), tostring(message)))
			self:_playAgainFailed()
			return
		end

		if not self._returning[player] then
			return
		end
		self._returning[player] = nil
		self:_updatePlayAgain()
		warn(("[Gameplay] %s's teleport to the lobby failed (%s): %s"):format(player.Name, tostring(result), tostring(message)))
		returnFailed:Fire(player)
	end)

	-- Death is a one-way trip out of the run, so this watches from the start
	-- rather than from the first night
	Players.PlayerAdded:Connect(function(player)
		self:_watchPlayer(player)
	end)

	for _, player in Players:GetPlayers() do
		self:_watchPlayer(player)
	end

	
	local players, difficulty = waitForAllPlayers(LobbyConfig.WaitTime)
	self:_setDifficulty(difficulty)
	-- print("All players ready:", #players)
	workspace:SetAttribute("WaitingTime", LobbyConfig.WaitTime)
	 self:StartGameplay() 
end





return GameplayService