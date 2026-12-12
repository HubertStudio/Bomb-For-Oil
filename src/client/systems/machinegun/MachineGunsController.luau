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

local ns = Net.Client("MachineGunsIncrease")
local increaseMachineGunModel = ns:Event("IncreaseMachineGunModel")

-- Spring settings for the old machine gun model shrinking away before the new
-- one spawns

local MachineGunsController = {
	_model = nil,
	_serverModel = nil,
	_level = 0,
	_trove = nil,
}

-- Clones and positions the level's machine gun model, then wires it up as
-- self._model. Split out of IncreaseMachineGun so it can run either immediately
-- (first spawn) or after the old model has finished its shrink-away animation.
function MachineGunsController:_spawnMachineGunModel()
	local marker = self._serverModel

	-- A level with no model of its own shows the highest one below it
	-- (levelTemplate) rather than the building vanishing
	local template = levelTemplate("MachineGuns", self._level, "MachineGunModel")
	if not template then
		self._model = nil
		return
	end
	local newModel = template:Clone()
	-- Only the appearance: players walk through it, and nothing in it falls
	ignorePlayerCollisions(newModel)

	-- Stood on the marker, facing the way the marker faces. The template's own
	-- rotation is not used: rotate the tagged model in the map and the gun turns
	-- with it, which is one place to tune rather than one per level asset.
	-- Bigger than it is built and up off the spot (placeDefenceStand), still
	if not placeDefenceStand(newModel, marker) then
		warn("MachineGunsController: missing Attachment on MachineGunModel template or machine gun marker")
	end
	newModel.Parent = marker
	self._model = newModel

	if self._trove then
		self._trove:Add(newModel)
	end
end

function MachineGunsController:IncreaseMachineGun()
	if not self._serverModel then
		return
	end

	local oldModel = self._model
	if not oldModel then
		self:_spawnMachineGunModel()
		return
	end

	-- The button stays grey from here until the new model is standing, so
	-- it cannot be pressed again while this level-up is still playing
	local release = UpgradeLock.hold("UpgradeMachineGun")

	playUpgradeSwap(oldModel, function()
		self:_spawnMachineGunModel()
		return self._model
	end, { level = self._level }, release)
end

function MachineGunsController:onInit() end

function MachineGunsController:onStart()
	Observers.observeTag("MachineGun", function(model)
		self._serverModel = model
		self._trove = Trove.new()

		-- The event only fires on an upgrade, so a player joining midway would
		-- otherwise build level 0. The server writes this attribute on every
		-- upgrade, so it is the current level for everyone.
		self._level = workspace:GetAttribute("MachineGunLevel") or self._level

		self:_spawnMachineGunModel()

		return function()
			if self._trove then
				self._trove:Destroy()
			end
		end
	end)

	increaseMachineGunModel:On(function(level)
		self._level = level
		self:IncreaseMachineGun()
	end)
end

return MachineGunsController
