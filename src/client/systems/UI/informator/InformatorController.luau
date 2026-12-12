--!nonstrict

--[=[
	The Informator: what you are looking at, and how much health it has left.

	The HUD's informator (GameHud.Informator), level with the world bar,
	between it and the buttons' column, has a card for each kind of thing it
	can show:

	  ForZombie   its name, a health bar with "health / max", and a portrait
	  ForPlayer   the same, plus an armour bar; the portrait is their avatar's
	              headshot

	Whatever is under the cursor is the target -- the crosshair, in first person
	or shift lock, where the cursor is locked to the middle of the screen. A
	card drops in from the top, fading in, as it opens. The cursor leaves its
	target, it stays up LINGER seconds longer before closing -- so it does not
	flicker while fighting, as the crosshair slips off the zombie between
	shots -- and then goes back up, fading out (the cards' open and close,
	GameHud).

	The bar eases to health / max health, a hit leaving a pale trail behind it
	for a moment. The health is the zombie's real one, from the server -- sent
	with the spawn, and again with every hit it takes.

	A zombie's portrait is the skull until it has an image of its own: zombie
	images are to come, and ZOMBIE_ICONS below is where they go. A player's is their headshot,
	fetched once for everyone in the server as the game starts, and for anyone
	joining after -- never while the frame is up.

	Armour is read the way ArmourController reads it, off the player's own
	attributes: Armour is the ceiling, ArmourCurrent what is left of it -- and
	until something spends armour, current is the ceiling and the bar is full.
]=]

local Players = game:GetService("Players")
local Profiler = shared("Profiler")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local GameHud = shared("GameHud")
local UiDraw = shared("UiDraw")
local UiArt = shared("UiArt")
local NPCController = shared("NPCController")
local Constants = shared("Constants")
local taggedNpcFromRay = shared("taggedNpcFromRay")
local ArmourConfig = shared("ArmourConfig")

-- The armour attributes ArmourController reads, on the Player
local ARMOUR_ATTRIBUTE = "Armour"
local ARMOUR_CURRENT_ATTRIBUTE = "ArmourCurrent"

-- How far the cursor reaches, in studs
local RANGE = 500

-- How long the frame stays up after the cursor leaves its target
local LINGER = 1

-- Image per zombie name, for the Icon. Empty until there are images: a zombie
-- not listed keeps whatever image the UI was saved with.
local ZOMBIE_ICONS: { [string]: string } = {
	-- Bambalau = "rbxassetid://0",
}

local LocalPlayer = Players.LocalPlayer

-- How often what is under the cursor is looked up: 20 times a second
local PICK_INTERVAL = 1 / 20

local InformatorController = {}

--[=[
	One card of the HUD's informator (GameHud.Informator: ForZombie, ForPlayer):
	what it shows things in, and its open and close (sliding in and out).
]=]
local function bindCard(card)
	if not card then
		return nil
	end
	return {
		frame = card.frame,
		name = card.name,
		icon = card.icon,
		setHealth = card.setHealth,
		healthValue = card.healthBar:FindFirstChild("Value"),
		setArmour = card.setArmour,
		armourValue = card.armourBar and card.armourBar:FindFirstChild("Value"),
		open = card.open,
		close = card.close,
		isOpen = card.isOpen,
	}
end

--[=[
	What is under the cursor: the netId of a zombie, or another player, or
	nothing.
]=]
function InformatorController:_pick(): (number?, Player?)
	local camera = Workspace.CurrentCamera
	if not camera then
		return nil, nil
	end

	-- Under the dot: the mouse, or on a touch screen (no mouse, only where the
	-- last finger was) the middle, where the dot stands there
	local mouse = if UserInputService.MouseEnabled then UserInputService:GetMouseLocation() else camera.ViewportSize / 2
	local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)

	-- The same things the blaster's rays skip, and your own character. Only
	-- rebuilt when one of those changes (see onStart), not every pick.
	if self._excludeDirty then
		self._excludeDirty = false
		local exclude = CollectionService:GetTagged(Constants.RAY_EXCLUDE_TAG)
		if LocalPlayer.Character then
			table.insert(exclude, LocalPlayer.Character)
		end
		self._params.FilterDescendantsInstances = exclude
	end

	local result = Workspace:Raycast(ray.Origin, ray.Direction * RANGE, self._params)
	if not result then
		return nil, nil
	end

	local netId = taggedNpcFromRay(result.Instance)
	if netId then
		return netId, nil
	end

	local character = result.Instance:FindFirstAncestorOfClass("Model")
	while character do
		local player = Players:GetPlayerFromCharacter(character)
		if player then
			return nil, player
		end
		character = character:FindFirstAncestorOfClass("Model")
	end

	return nil, nil
end

-- What the zombie frame shows, or nil once it is gone
local function zombieInfo(netId: number)
	local system = NPCController:GetSystem()
	local entity = system and system.entities and system.entities[netId]
	if not entity then
		return nil
	end
	return {
		name = entity.name,
		health = entity.health,
		maxHealth = entity.maxHealth,
	}
end

-- What the player frame shows, or nil once they have no character
local function playerInfo(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end

	-- As ArmourController works it out, for whoever this is rather than you
	local published = player:GetAttribute(ARMOUR_ATTRIBUTE)
	local maxArmour = if type(published) == "number" then published else ArmourConfig.Init
	local spent = player:GetAttribute(ARMOUR_CURRENT_ATTRIBUTE)
	local armour = if type(spent) == "number" then math.clamp(spent, 0, maxArmour) else maxArmour

	return {
		name = player.DisplayName,
		health = humanoid.Health,
		maxHealth = humanoid.MaxHealth,
		armour = armour,
		maxArmour = maxArmour,
		userId = player.UserId,
	}
end

-- Avatar headshots, by UserId. Loaded once per player -- everyone here when the
-- game starts, and each player who joins after -- and only ever read from here.
local thumbnails: { [number]: string } = {}

local function loadThumbnail(player: Player)
	local userId = player.UserId
	if thumbnails[userId] then
		return
	end

	task.spawn(function()
		local ok, image = pcall(
			Players.GetUserThumbnailAsync,
			Players,
			userId,
			Enum.ThumbnailType.HeadShot,
			Enum.ThumbnailSize.Size150x150
		)
		if ok then
			thumbnails[userId] = image
		else
			warn(("[Informator] could not load %s's thumbnail: %s"):format(player.Name, tostring(image)))
		end
	end)
end

--[=[
	Puts `value` of `maximum` on a bar and its words. `instant` for a new
	target, so moving from one to another snaps to its value instead of
	easing across from the last one's.

	A value not yet known -- a zombie that was already up when you joined, and
	has not been hit since -- reads as a full bar with "?" for the numbers.
]=]
local function fillBar(
	setBar: ((number, boolean?) -> ())?,
	label: Instance?,
	value: number?,
	maximum: number?,
	instant: boolean,
	emptyWhenUnknown: boolean?
)
	local known = type(value) == "number" and type(maximum) == "number" and maximum > 0
	local ratio = if known then math.clamp(value / maximum, 0, 1) elseif emptyWhenUnknown then 0 else 1

	if label then
		UiDraw.setText(label, if known
			then ("%s / %s"):format(UiDraw.commas(math.max(math.floor(value + 0.5), 0)), UiDraw.commas(math.floor(maximum + 0.5)))
			elseif emptyWhenUnknown then "0"
			else "?")
	end

	if setBar then
		setBar(ratio, instant)
	end
end

function InformatorController:_show(bound, info, isNew: boolean, instant: boolean?)
	if not bound then
		return
	end

	UiDraw.setText(bound.name, tostring(info.name or "?"))

	if isNew and bound.icon then
		-- A player's headshot from the cache; a zombie's image when it has one,
		-- else the skull. Neither ever fetches here.
		local image = if info.userId then thumbnails[info.userId] else ZOMBIE_ICONS[info.name]
		if image then
			bound.icon.Image = image
			bound.icon.ImageColor3 = Color3.new(1, 1, 1)
		else
			bound.icon.Image = UiArt.id("g_skull")
			bound.icon.ImageColor3 = UiDraw.Colors.Bone
		end
	end

	-- Only when it moved: easing toward the same value every frame would
	-- restart the ease and the bar would never get there
	local shown = self._shown
	if isNew or shown.health ~= info.health or shown.maxHealth ~= info.maxHealth then
		shown.health = info.health
		shown.maxHealth = info.maxHealth
		fillBar(bound.setHealth, bound.healthValue, info.health, info.maxHealth, isNew)
	end

	if info.maxArmour and (isNew or shown.armour ~= info.armour or shown.maxArmour ~= info.maxArmour) then
		shown.armour = info.armour
		shown.maxArmour = info.maxArmour
		-- No armour is a real amount, not a missing one: 0 and an empty bar
		fillBar(bound.setArmour, bound.armourValue, info.armour, info.maxArmour, isNew, true)
	end

	-- Slides in -- or back in, if it was on its way out -- or is put in place
	-- at once, taking over from the other card (`instant`)
	bound.open(instant)
end

--[=[
	Closes both cards: sliding out, or `instant` to hide them on the spot.
]=]
function InformatorController:_hideAll(instant: boolean?)
	for _, bound in { self._zombie, self._player } do
		bound.close(instant)
	end

	self._target = nil
end

function InformatorController:_step()
	local netId, player = self:_pick()
	local now = os.clock()

	local target = netId or player
	if target then
		self._lastSeen = now
	elseif self._target and now - self._lastSeen < LINGER then
		-- Off the cursor, but held a moment longer, still updating its health
		target = self._target
		if type(target) == "number" then
			netId = target
		else
			player = target
		end
	else
		if self._target then
			self:_hideAll()
		end
		return
	end

	local isNew = target ~= self._target

	local info = if netId then zombieInfo(netId) else playerInfo(player)

	-- Despawned, or the player left: nothing to show
	if not info then
		self:_hideAll()
		return
	end

	self._target = target

	local showing = if netId then self._zombie else self._player
	-- The other card out of the way at once: if it was out, this one takes its
	-- place where it stood, rather than sliding in all over again
	local other = if netId then self._player else self._zombie
	local swap = false
	if other then
		swap = other.isOpen()
		other.close(true)
	end

	self:_show(showing, info, isNew, swap)
end

function InformatorController:onStart()
	-- Every headshot this will ever show, loaded now rather than on first look
	for _, player in Players:GetPlayers() do
		if player ~= LocalPlayer then
			loadThumbnail(player)
		end
	end
	Players.PlayerAdded:Connect(loadThumbnail)
	Players.PlayerRemoving:Connect(function(player)
		thumbnails[player.UserId] = nil
	end)

	local informator = GameHud.get().Informator
	self._zombie = bindCard(informator.Zombie)
	self._player = bindCard(informator.Player)
	self._target = nil
	self._lastSeen = 0
	self._shown = {}

	self._params = RaycastParams.new()
	self._params.FilterType = Enum.RaycastFilterType.Exclude
	self._params.IgnoreWater = true

	-- What the ray skips, rebuilt on the next pick only when it has changed
	self._excludeDirty = true
	local function markExclude()
		self._excludeDirty = true
	end
	CollectionService:GetInstanceAddedSignal(Constants.RAY_EXCLUDE_TAG):Connect(markExclude)
	CollectionService:GetInstanceRemovedSignal(Constants.RAY_EXCLUDE_TAG):Connect(markExclude)
	LocalPlayer.CharacterAdded:Connect(markExclude)
	LocalPlayer.CharacterRemoving:Connect(markExclude)

	self:_hideAll(true)

	-- Picked PICK_INTERVAL apart rather than every frame: a raycast through the
	-- cursor is not worth a frame's budget, and the bars ease on their own
	-- in between
	local sincePick = PICK_INTERVAL
	RunService.RenderStepped:Connect(Profiler.wrap("UI.Informator", function(dt)
		sincePick += dt
		if sincePick < PICK_INTERVAL then
			return
		end
		sincePick = 0
		self:_step()
	end))
end

return InformatorController
