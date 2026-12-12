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

local ns = Net.Client("CanonsIncrease")
local increaseCanonModel = ns:Event("IncreaseCanonModel")


local CanonsController = {
	_model = nil,
	_serverModel = nil,
	_level = 0,
	_trove = nil,
}

-- Clones and positions the level's canon model, then wires it up as self._model.
-- Split out of IncreaseCanon so it can run either immediately (first spawn)
-- or after the old model has finished its shrink-away animation.
function CanonsController:_spawnCanonModel()
	local marker = self._serverModel

	-- A level with no model of its own shows the highest one below it
	-- (levelTemplate) rather than the building vanishing
	local template = levelTemplate("Canons", self._level, "CanonModel")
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
		warn("CanonsController: missing Attachment on CanonModel template or canon marker")
	end
	newModel.Parent = marker
	self._model = newModel

	if self._trove then
		self._trove:Add(newModel)
	end
end

function CanonsController:IncreaseCanon()
	if not self._serverModel then
		return
	end

	local oldModel = self._model
	if not oldModel then
		self:_spawnCanonModel()
		return
	end

	-- The button stays grey from here until the new model is standing, so
	-- it cannot be pressed again while this level-up is still playing
	local release = UpgradeLock.hold("UpgradeCanon")

	playUpgradeSwap(oldModel, function()
		self:_spawnCanonModel()
		return self._model
	end, { level = self._level }, release)
end

function CanonsController:onInit() end

function CanonsController:onStart()
	Observers.observeTag("Canon", function(model)
		self._serverModel = model
		self._trove = Trove.new()

		-- The event only fires on an upgrade, so a player joining midway would
		-- otherwise build level 0. The server writes this attribute on every
		-- upgrade, so it is the current level for everyone.
		self._level = workspace:GetAttribute("CanonLevel") or self._level

		self:_spawnCanonModel()

		return function()
			if self._trove then
				self._trove:Destroy()
			end
		end
	end)

	increaseCanonModel:On(function(level)
		self._level = level
		self:IncreaseCanon()
	end)
end

return CanonsController
