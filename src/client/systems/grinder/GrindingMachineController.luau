--!nonstrict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Player = game:GetService("Players")
local BoneGrind = shared("BoneGrind")
local Observers = shared("Observers")
local notifyError = shared("notifyError")
local Spr = shared("Spr")
local UpgradeLock = shared("UpgradeLock")
local playUpgradeSwap = shared("playUpgradeSwap")
local Net = shared("Net")
local Trove = shared("Trove")
local PromptSetup = shared("PromptSetup")
local GameHud = shared("GameHud")
local ignorePlayerCollisions = shared("ignorePlayerCollisions")
local modelYawCorrection = shared("modelYawCorrection")

local ns = Net.Client("GrindingMachines")
local increaseGrindingMachineModel = ns:Event("IncreaseGrindingMachineModel")
local grind = ns:Rpc("Grind")
local player = Player.LocalPlayer

-- The machine only exists from level 1 on, so there is nothing to interact with at level 0
local PROMPT_MIN_LEVEL = 1
local PROMPT_ACTION_TEXT = "Grind"
local PROMPT_OBJECT_TEXT = "Grinding Machine"
local PROMPT_HOLD_DURATION = 0
local PROMPT_MAX_DISTANCE = shared("PromptConfig").MaxDistance

-- A grind spends all of a player's bones but what is too little to pay a cent
-- for (under a hundredth of the exchange rate). Anyone's bones falling from
-- at least one to under this, near the machine, was them grinding there.
local GROUND_LEFT = 0.15

-- A grind asked for is not asked for again until the server has answered it,
-- or this long has gone by without an answer
local ANSWER_WAIT = 3

local GrindingMachineController = {
	_model = nil,
	_serverModel = nil,
	_level = 0,
	_trove = nil,
	_troveExtend = nil,
	_prompt = nil,
	-- When the grind still waiting on the server was asked for
	_askedAt = nil,
}

-- What a grind throws at: the machine standing now (BoneGrind finds its
-- BoneAtt), or the marker while there is none
function GrindingMachineController:_machine(): Instance?
	return self._model or self._serverModel
end

-- The prompt lives on the marker rather than the visual model, so a level swap
-- destroying and rebuilding the model leaves it untouched.
function GrindingMachineController:_updatePrompt()
	local marker = self._serverModel
	if not marker or self._level < PROMPT_MIN_LEVEL then
		return
	end

	if self._troveExtend then
		self._troveExtend:Clean()
	end

	local parent = marker.PrimaryPart or marker:FindFirstChildWhichIsA("BasePart", true)
	if not parent then
		warn("GrindingMachineController: no BasePart on the grinding machine marker to hold the prompt")
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = PROMPT_ACTION_TEXT
	prompt.ObjectText = PROMPT_OBJECT_TEXT
	prompt.HoldDuration = PROMPT_HOLD_DURATION
	prompt.MaxActivationDistance = PROMPT_MAX_DISTANCE
	prompt.RequiresLineOfSight = false
	PromptSetup.apply(prompt)
	prompt.Parent = parent

	self._troveExtend:Connect(prompt.Triggered, function()
		-- Bones are this player's own and on show, so having none is said here
		-- rather than asked about
		local bones = tonumber(player:GetAttribute("Bones")) or 0
		if bones < 1 then
			notifyError("You have no bones to grind! Collect them from zombies.")
			return
		end
		-- Pressed again before the server has answered the first: that one is
		-- already grinding them all
		if self._askedAt and os.clock() - self._askedAt < ANSWER_WAIT then
			return
		end
		local askedAt = os.clock()
		self._askedAt = askedAt
		local function answered()
			if self._askedAt == askedAt then
				self._askedAt = nil
			end
		end

		-- The sack comes out now, and goes into the machine once the server
		-- agrees (BoneGrind)
		local sack = BoneGrind.windUp(player, function()
			return self:_machine()
		end)

		grind
			:Request()
			:andThen(function(success)
				answered()
				if success then
					-- The server answers with what it paid
					if sack then
						sack:confirm(tonumber(success))
					end
				else
					if sack then
						sack:refuse()
					end
					notifyError("You can't grind your bones right now!")
				end
			end)
			:catch(function(err)
				answered()
				if sack then
					sack:refuse()
				end
				warn("Request failed:", err)
			end)
	end)

	if self._troveExtend then
		self._troveExtend:Add(prompt)
	end
end

-- Clones and positions the level's grinding machine model, then wires it up as
-- self._model. Split out of IncreaseGrindingMachine so it can run either
-- immediately (first spawn) or after the old model has finished its
-- shrink-away animation.
function GrindingMachineController:_spawnGrindingMachineModel()
	local marker = self._serverModel

	local template = ReplicatedStorage:WaitForChild("Assets")
		:WaitForChild("GrindingMachine")
		:WaitForChild(tostring(self._level))
		:WaitForChild("GrindingMachineModel")
	local newModel = template:Clone()
	-- Only the appearance: players walk through it, and nothing in it falls
	ignorePlayerCollisions(newModel)

	-- Turned first by the template's own Orientation attribute, if it has one
	-- -- yaw only, about where it stands, the same correction the defences and
	-- drills take -- and only then moved, since turning it moves its
	-- Attachment. No attribute is no turn: it faces the way it was built.
	local pivot = newModel:GetPivot()
	newModel:PivotTo(CFrame.new(pivot.Position) * modelYawCorrection(newModel) * pivot.Rotation)

	-- Align the new clone's Attachment to the marker's PrimaryPart.Attachment
	local targetAttachment = marker.PrimaryPart and marker.PrimaryPart:FindFirstChild("Attachment")
	local modelAttachment = newModel:FindFirstChild("Attachment", true)
	if targetAttachment and modelAttachment then
		local delta = targetAttachment.WorldPosition - modelAttachment.WorldPosition
		newModel:PivotTo(newModel:GetPivot() + delta)
	else
		warn(
			"GrindingMachineController: missing Attachment on GrindingMachineModel template or grinding machine marker"
		)
	end
	newModel.Parent = marker
	self._model = newModel

	if self._trove then
		self._trove:Add(newModel)
	end
end

function GrindingMachineController:IncreaseGrindingMachine()
	if not self._serverModel then
		return
	end

	local oldModel = self._model
	if not oldModel then
		-- Nothing to shrink away, so the machine is there immediately
		self:_spawnGrindingMachineModel()
		self:_updatePrompt()
		return
	end

	-- The button stays grey from here until the new model is standing, so
	-- it cannot be pressed again while this level-up is still playing
	local release = UpgradeLock.hold("UpgradeGrindingMachine")

	-- The prompt is rebuilt here rather than by the caller, once the old machine
	-- has finished shrinking and the new one is standing. Doing it as the upgrade
	-- arrives puts the new level's prompt on a machine that is still visibly
	-- disappearing, and for a moment on no machine at all.
	playUpgradeSwap(oldModel, function()
		self:_spawnGrindingMachineModel()
		self:_updatePrompt()
		return self._model
	end, { level = self._level }, release)
end

function GrindingMachineController:onInit() end

function GrindingMachineController:onStart()

    local wallet = GameHud.get().Wallet

    -- The wallet's bones: "50", and "+7%" beside it while placed totems buff
    -- bones. TotemsService publishes the total of every placed totem on
    -- workspace.
    local function refreshBones()
        local bones = tonumber(player:GetAttribute("Bones")) or 0
        local bonus = workspace:GetAttribute("TotemBones")
        wallet.setBones(bones, if type(bonus) == "number" then bonus else nil)
    end
    refreshBones()

    Observers.observeAttribute(player, "Bones", function()
        refreshBones()
    end)

    -- A totem placed or removed changes the buff without touching the balance
    Observers.observeAttribute(workspace, "TotemBones", function()
        refreshBones()
    end)

	Observers.observeTag("GrindingMachine", function(model)
		self._serverModel = model
		self._trove = Trove.new()
		self._troveExtend = self._trove:Extend()
		-- The event only fires on an upgrade, so a player joining midway would
		-- otherwise build level 0. The server writes this attribute on every
		-- upgrade, so it is the current level for everyone.
		self._level = workspace:GetAttribute("GrindingMachineLevel") or self._level

		self:_spawnGrindingMachineModel()
		self:_updatePrompt()

		return function()
			if self._trove then
				self._trove:Destroy()
			end
			self._prompt = nil
		end
	end)

	-- Everyone else's grinds, as this screen can tell them: their bones all
	-- going at once while they stand at the machine. This player's own play
	-- from the prompt.
	Observers.observePlayer(function(other)
		if other == player then
			return
		end
		local last = tonumber(other:GetAttribute("Bones")) or 0
		local connection = other:GetAttributeChangedSignal("Bones"):Connect(function()
			local was = last
			last = tonumber(other:GetAttribute("Bones")) or 0
			if was < 1 or last >= GROUND_LEFT or self._level < PROMPT_MIN_LEVEL then
				return
			end
			if BoneGrind.near(other, self:_machine()) then
				BoneGrind.play(other, function()
					return self:_machine()
				end)
			end
		end)
		return function()
			connection:Disconnect()
		end
	end)

	increaseGrindingMachineModel:On(function(level)
		local down = level < self._level
		self._level = level

		-- Down a level: the Cutscene place's top grinder put back for the
		-- tutorial, under the switch's black
		-- (GrindingMachineService:ResetForTutorial) -- the new one straight
		-- in, no level-up played
		if down then
			if self._serverModel then
				if self._model then
					self._model:Destroy()
					self._model = nil
				end
				self:_spawnGrindingMachineModel()
				self:_updatePrompt()
			end
			return
		end

		-- The prompt follows the model inside here, after the swap animation --
		-- calling it from this side would land while the old machine is still
		-- shrinking
		self:IncreaseGrindingMachine()
	end)
end

return GrindingMachineController
