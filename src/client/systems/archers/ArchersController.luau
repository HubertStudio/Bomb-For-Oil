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

local ns = Net.Client("ArchersIncrease")
local increaseArcherModel = ns:Event("IncreaseArcherModel")


local ArchersController = {
	_model = nil,
	_serverModel = nil,
	_level = 0,
	_trove = nil,
}
 
-- Clones and positions the level's archer model, then wires it up as self._model.
-- Split out of IncreaseArcher so it can run either immediately (first spawn)
-- or after the old model has finished its shrink-away animation.
-- How big the tycoon's archer tower stands, against the size it was built at
local TYCOON_SCALE = 0.5
-- Set on a model shown at other than its real size, holding the share it was
-- scaled by (DefenceController undoes it on pickup)
local DISPLAY_SCALE_ATTRIBUTE = "DisplayScale"

function ArchersController:_spawnArcherModel()
	local marker = self._serverModel

	-- A level with no model of its own shows the highest one below it
	-- (levelTemplate) rather than the building vanishing
	local template = levelTemplate("ArcherTowers", self._level, "ArcherModel")
	if not template then
		self._model = nil
		return
	end
	local newModel = template:Clone()
	-- Only the appearance: players walk through it, and nothing in it falls
	ignorePlayerCollisions(newModel)

	-- Shown at a share of the size it was built at -- the tycoon's tower stood
	-- too big. Before it is placed: scaling moves its Attachment with it, and
	-- placing measures from where that ends up.
	--
	-- Marked with the share, because this tower is also what a player picks an
	-- archer tower up from: DefenceController puts a copy back to full size
	-- before it is carried and placed, or the placement measured a half-size
	-- tower and the full-size one stood half sunk in the ground.
	newModel:ScaleTo(newModel:GetScale() * TYCOON_SCALE)
	newModel:SetAttribute(DISPLAY_SCALE_ATTRIBUTE, TYCOON_SCALE)

	-- Stood on the marker, facing the way the marker faces, plus whatever the
	-- template's Orientation attribute says about how this asset was built. The
	-- map is where the facing is tuned; the attribute is a per-asset correction.
	-- Bigger than it is built and up off the spot (placeDefenceStand), still
	if not placeDefenceStand(newModel, marker) then
		warn("ArchersController: missing Attachment on ArcherModel template or archer marker")
	end
	newModel.Parent = marker
	self._model = newModel

	if self._trove then
		self._trove:Add(newModel)
	end
end

function ArchersController:IncreaseArcher()
	if not self._serverModel then
		return
	end

	local oldModel = self._model
	if not oldModel then
		self:_spawnArcherModel()
		return
	end

	-- The button stays grey from here until the new model is standing, so
	-- it cannot be pressed again while this level-up is still playing
	local release = UpgradeLock.hold("UpgradeArcherTower")

	playUpgradeSwap(oldModel, function()
		self:_spawnArcherModel()
		return self._model
	end, { level = self._level }, release)
end

function ArchersController:onInit() end

function ArchersController:onStart()
	Observers.observeTag("ArcherTower", function(model)
		self._serverModel = model
		self._trove = Trove.new()

		-- The event only fires on an upgrade, so a player joining midway would
		-- otherwise build level 0. The server writes this attribute on every
		-- upgrade, so it is the current level for everyone.
		self._level = workspace:GetAttribute("ArcherTowerLevel") or self._level

		self:_spawnArcherModel()

		return function()
			if self._trove then
				self._trove:Destroy()
			end
		end
	end)

	increaseArcherModel:On(function(level)
		self._level = level
		self:IncreaseArcher()
	end)
end

return ArchersController
