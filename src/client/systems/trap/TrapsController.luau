--!nonstrict

local Observers = shared("Observers")
local placeDefenceStand = shared("placeDefenceStand")
local Spr = shared("Spr")
local UpgradeLock = shared("UpgradeLock")
local playUpgradeSwap = shared("playUpgradeSwap")
local levelTemplate = shared("levelTemplate")
local Net = shared("Net")
local Trove = shared("Trove")
local ignorePlayerCollisions = shared("ignorePlayerCollisions")

local ns = Net.Client("TrapsIncrease")
local increaseTrapModel = ns:Event("IncreaseTrapModel")


local TrapsController = {
	_model = nil,
	_serverModel = nil,
	_level = 0,
	_trove = nil,
}

-- Clones and positions the level's trap model, then wires it up as self._model.
-- Split out of IncreaseTrap so it can run either immediately (first spawn)
-- or after the old model has finished its shrink-away animation.
function TrapsController:_spawnTrapModel()
	local marker = self._serverModel

	-- A level with no model of its own shows the highest one below it
	-- (levelTemplate) rather than the building vanishing
	local template = levelTemplate("Traps", self._level, "TrapModel")
	if not template then
		self._model = nil
		return
	end
	local newModel = template:Clone()
	-- Only the appearance: players walk through it, and nothing in it falls
	ignorePlayerCollisions(newModel)

	-- Stood on the marker, facing the way the marker faces, plus whatever the
	-- template's Orientation attribute says about how this asset was built. The
	-- map is where the facing is tuned; the attribute is a per-asset correction.
	-- Bigger than it is built and up off the spot (placeDefenceStand), still
	if not placeDefenceStand(newModel, marker) then
		warn("TrapsController: missing Attachment on TrapModel template or trap marker")
	end
	newModel.Parent = marker
	self._model = newModel

	if self._trove then
		self._trove:Add(newModel)
	end
end

function TrapsController:IncreaseTrap()
	if not self._serverModel then
		return
	end

	local oldModel = self._model
	if not oldModel then
		self:_spawnTrapModel()
		return
	end

	-- The button stays grey from here until the new model is standing, so
	-- it cannot be pressed again while this level-up is still playing
	local release = UpgradeLock.hold("UpgradeTrap")

	playUpgradeSwap(oldModel, function()
		self:_spawnTrapModel()
		return self._model
	end, { level = self._level }, release)
end

function TrapsController:onInit() end

function TrapsController:onStart()
	Observers.observeTag("Trap", function(model)
		self._serverModel = model
		self._trove = Trove.new()

		-- The event only fires on an upgrade, so a player joining midway would
		-- otherwise build level 0. The server writes this attribute on every
		-- upgrade, so it is the current level for everyone.
		self._level = workspace:GetAttribute("TrapLevel") or self._level

		self:_spawnTrapModel()

		return function()
			if self._trove then
				self._trove:Destroy()
			end
		end
	end)

	increaseTrapModel:On(function(level)
		self._level = level
		self:IncreaseTrap()
	end)
end

return TrapsController
