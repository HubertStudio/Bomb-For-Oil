--!nonstrict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Observers = shared("Observers")
local alignModelToMarker = shared("alignModelToMarker")
local Spr = shared("Spr")
local UpgradeLock = shared("UpgradeLock")
local playUpgradeSwap = shared("playUpgradeSwap")
local Net = shared("Net")
local Trove = shared("Trove")
local PromptSetup = shared("PromptSetup")

local ns = Net.Client("BarracksIncrease")
local increaseBarrackModel = ns:Event("IncreaseBarrackModel")

local pickupDefence = shared("pickupDefence")
local ignorePlayerCollisions = shared("ignorePlayerCollisions")
local BarracksViewController = shared("BarracksViewController")
local GameHud = shared("GameHud")

-- On the workspace while the Tutorial holds the defence map back, till its
-- last step is over (TutorialService): no Manage Defences prompt meanwhile
local MAP_LOCK_ATTRIBUTE = "TutorialLockMap"

local function mapLocked(): boolean
	return workspace:GetAttribute(MAP_LOCK_ATTRIBUTE) == true
end


local BarracksController = {
	_model = nil,
	_serverModel = nil,
	_level = 0,
	_trove = nil,
}

-- Clones and positions the level's barrack model, then wires it up as self._model.
-- Split out of IncreaseBarrack so it can run either immediately (first spawn)
-- or after the old model has finished its shrink-away animation.
function BarracksController:_spawnBarrackModel()
	local marker = self._serverModel

	local template = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Barracks")
		:WaitForChild(tostring(self._level))
		:WaitForChild("BarrackModel")
	local newModel = template:Clone()
	-- Only the appearance: players walk through it, and nothing in it falls
	ignorePlayerCollisions(newModel)

	-- Stood on the marker, facing the way the marker faces, plus whatever the
	-- template's Orientation attribute says about how this asset was built. The
	-- map is where the facing is tuned; the attribute is a per-asset correction.
	if not alignModelToMarker(newModel, marker) then
		warn("BarracksController: missing Attachment on BarrackModel template or barrack marker")
	end
	newModel.Parent = marker
	self._model = newModel

	if self._trove then
		self._trove:Add(newModel)
	end
end


--[=[
	A "Manage Defences" prompt on the marker at every level, the first
	barracks (level 0) included (the user, 11-20) -- on the marker, so a level
	swap rebuilding the model leaves it where it is. It opens the defence map:
	the grid from above, to upgrade or remove what stands on it
	(BarracksViewController) -- as the HUD's barracks button does, from
	anywhere (onStart).
]=]
function BarracksController:_refreshStatsPrompt()
	local marker = self._serverModel
	local wanted = marker ~= nil

	if not wanted then
		if self._statsPrompt then
			self._statsPrompt:Destroy()
			self._statsPrompt = nil
		end
		return
	end
	if self._statsPrompt and self._statsPrompt.Parent then
		return
	end

	local parent = marker.PrimaryPart or marker:FindFirstChildWhichIsA("BasePart", true)
	if not parent then
		warn("BarracksController: no part on the marker to put the Manage Defences prompt on")
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "StatsPrompt"
	prompt.ActionText = "Manage Defences"
	prompt.ObjectText = "Barracks"
	prompt.RequiresLineOfSight = false
	PromptSetup.apply(prompt)
	-- Not offered at all while the tutorial holds the map back
	prompt.Enabled = not mapLocked()
	prompt.Triggered:Connect(function()
		BarracksViewController:Open()
	end)
	prompt.Parent = parent
	self._statsPrompt = prompt
end

function BarracksController:IncreaseBarrack()
	if not self._serverModel then
		return
	end

	local oldModel = self._model
	if not oldModel then
		self:_spawnBarrackModel()
		return
	end

	-- The button stays grey from here until the new model is standing, so
	-- it cannot be pressed again while this level-up is still playing
	local release = UpgradeLock.hold("UpgradeBarracks")

	playUpgradeSwap(oldModel, function()
		self:_spawnBarrackModel()
		return self._model
	end, { level = self._level }, release)
end

function BarracksController:onInit() end

function BarracksController:onStart()

	pickupDefence()

	-- The HUD's barracks button opens the defence map, wherever you are --
	-- nobody is taken anywhere (the user, 12-02: "it just opens the UI
	-- barrack"); the map works from anywhere (BarracksService)
	local hud = GameHud.get()
	local barracksButton = hud and hud.BarracksButton
	if barracksButton then
		barracksButton.onPress(function()
			-- The Cutscene place's analytics: the Grid 2D button pressed
			shared("FunnelClient").track("Button", "Grid2D")
			BarracksViewController:Open()
		end)
		-- Out of sight while the tutorial holds the map back, as the prompt is
		-- (MAP_LOCK_ATTRIBUTE): the button's own doing since it stands by the
		-- hotbar, shown and hidden with it (GameHud.buildGridSlot, 12-09)
	else
		warn("BarracksController: the HUD has no barracks button")
	end

	Observers.observeTag("Barrack", function(model)
		self._serverModel = model
		self._trove = Trove.new()

		-- The event only fires on an upgrade, so a player joining midway would
		-- otherwise build level 0. The server writes this attribute on every
		-- upgrade, so it is the current level for everyone.
		self._level = workspace:GetAttribute("BarrackLevel") or self._level

		self:_spawnBarrackModel()
		self:_refreshStatsPrompt()

		return function()
			if self._trove then
				self._trove:Destroy()
			end
			if self._statsPrompt then
				self._statsPrompt:Destroy()
				self._statsPrompt = nil
			end
		end
	end)

	increaseBarrackModel:On(function(level)
		local down = level < self._level
		self._level = level

		-- Down: the barracks the Cutscene place's cutscene showed at the top
		-- put back at their own level for the tutorial, under the switch's
		-- black (BarracksService:ShowLevel) -- the new one straight in, no
		-- level-up played
		if down then
			if self._serverModel then
				if self._model then
					self._model:Destroy()
					self._model = nil
				end
				self:_spawnBarrackModel()
			end
		else
			self:IncreaseBarrack()
		end
		self:_refreshStatsPrompt()
	end)

	-- The map let go once the tutorial is over (MAP_LOCK_ATTRIBUTE)
	workspace:GetAttributeChangedSignal(MAP_LOCK_ATTRIBUTE):Connect(function()
		local prompt = self._statsPrompt
		if prompt then
			prompt.Enabled = not mapLocked()
		end
		-- (the Grid button follows the attribute itself: GameHud.buildGridSlot)
	end)
end

return BarracksController
