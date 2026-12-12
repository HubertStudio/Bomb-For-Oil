--!nonstrict

--[=[
	Watching the others while dead.

	The camera follows a random teammate who is still alive. When they die or
	leave, it moves on to another one still standing; with nobody left alive it
	stays where it is.

	Also the one place that knows who else is alive, which the respawn screen
	asks before it offers a respawn: AliveChanged fires whenever that may have
	changed.
]=]

local Players = game:GetService("Players")

local Signal = shared("Signal")

local LocalPlayer = Players.LocalPlayer

local SpectateController = {
	-- Fired when someone may have died, come back, joined or left
	AliveChanged = nil,

	_active = false,
	_target = nil :: Player?,
	-- Called with the player being watched, or nil with nobody to watch
	_onTarget = nil :: ((Player?) -> ())?,
}

local function aliveHumanoid(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 then
		return humanoid
	end
	return nil
end

-- Everyone else in the server who is alive right now
function SpectateController:GetAliveOthers(): { Player }
	local alive = {}
	for _, player in Players:GetPlayers() do
		if player ~= LocalPlayer and player.Parent == Players and aliveHumanoid(player) then
			table.insert(alive, player)
		end
	end
	return alive
end

function SpectateController:_setSubject(humanoid: Humanoid?)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	if humanoid then
		camera.CameraType = Enum.CameraType.Custom
		camera.CameraSubject = humanoid
	end
end

-- Points the camera at a random teammate still alive, other than the one it
-- was on. Nobody left: the camera stays put.
function SpectateController:_pickTarget()
	if not self._active then
		return
	end

	local alive = self:GetAliveOthers()
	local candidates = {}
	for _, player in alive do
		if player ~= self._target then
			table.insert(candidates, player)
		end
	end
	-- The one it was on is the only one left, and still alive: stay on them
	if #candidates == 0 and self._target and table.find(alive, self._target) then
		return
	end

	local target = if #candidates > 0 then candidates[math.random(#candidates)] else nil
	self._target = target
	self:_setSubject(target and aliveHumanoid(target))

	if self._onTarget then
		self._onTarget(target)
	end
end

--[=[
	Starts following someone. `onTarget` is told who, every time it changes.
]=]
function SpectateController:Start(onTarget: ((Player?) -> ())?)
	self._active = true
	self._onTarget = onTarget
	self._target = nil
	self:_pickTarget()
end

-- Back to this player's own character, if they have one
function SpectateController:Stop()
	if not self._active then
		return
	end
	self._active = false
	self._target = nil
	self._onTarget = nil

	local character = LocalPlayer.Character
	self:_setSubject(character and character:FindFirstChildOfClass("Humanoid"))
end

--[=[
	Someone's alive-ness may have changed. If it was the one being watched
	and they are gone, the camera moves on.
]=]
function SpectateController:_changed(player: Player)
	self.AliveChanged:Fire()

	local gone = player.Parent ~= Players or not aliveHumanoid(player)
	if self._active and player == self._target and gone then
		self:_pickTarget()
	elseif self._active and self._target == nil then
		-- Watching nobody, and someone may just have come back
		self:_pickTarget()
	end
end

function SpectateController:_watchPlayer(player: Player)
	local function watchCharacter(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid then
			return
		end
		self:_changed(player)

		humanoid.Died:Connect(function()
			self:_changed(player)
		end)
		humanoid.HealthChanged:Connect(function(health)
			if health <= 0 then
				self:_changed(player)
			end
		end)
	end

	player.CharacterAdded:Connect(watchCharacter)
	player.CharacterRemoving:Connect(function()
		task.defer(function()
			self:_changed(player)
		end)
	end)
	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end
end

function SpectateController:onInit()
	self.AliveChanged = Signal.new()
end

function SpectateController:onStart()
	for _, player in Players:GetPlayers() do
		if player ~= LocalPlayer then
			self:_watchPlayer(player)
		end
	end
	Players.PlayerAdded:Connect(function(player)
		self:_watchPlayer(player)
		self.AliveChanged:Fire()
	end)
	Players.PlayerRemoving:Connect(function(player)
		-- Once they are actually gone from the list
		task.defer(function()
			self:_changed(player)
		end)
	end)

	-- Back on their feet: the camera is theirs again
	LocalPlayer.CharacterAdded:Connect(function()
		self:Stop()
	end)
end

return SpectateController
